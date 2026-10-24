extends "res://addons/godot-xr-tools/objects/pickable.gd"
## A real physics object (Jolt): grab with either hand (XR Tools; second hand = two-handed grab),
## throw, stack, knock over. Mass comes from VOLUME × material DENSITY (the BONELAB way), so a cup
## is light and a stone block is heavy — and heavy things feel heavy in the hand (collision hands
## carry held weight). Multiplayer ownership is handled by the Props autoload.

const DENSITY := {"wood": 600.0, "stone": 2400.0, "metal": 7800.0, "glass": 2500.0,
	"ceramic": 2000.0, "plastic": 950.0, "rubber": 1100.0, "foam": 30.0, "bouncy": 1100.0}
const FRICTION := {"wood": 0.6, "stone": 0.7, "metal": 0.4, "glass": 0.3, "ceramic": 0.5,
	"plastic": 0.45, "rubber": 0.95, "foam": 0.8, "bouncy": 0.9}
const BOUNCE := {"rubber": 0.75, "foam": 0.2, "plastic": 0.45, "bouncy": 0.93, "metal": 0.15, "stone": 0.08}

var prop_id := ""
var material_name := "wood"
var shape_kind := "box"                  # box | sphere | cylinder
var size := Vector3(0.2, 0.2, 0.2)       # box: full extents; sphere: x = radius; cylinder: x = radius, y = height
var color := Color(0.6, 0.45, 0.3)
var hollow := 0.0                        # 0 = solid; else the fraction of the solid volume that's material (mug ~0.35, ball shell ~0.07)
var parts: Array = []                    # BUILT pieces (Build): [{k, s:Vector3, c:Color, m, o:Transform3D}] glued into one body
var fixed := false                       # BUILT pieces: anchored in place (can't be grabbed until unfixed)
# sync state (Props)
var owner_peer := 1
var desktop_held := false
var _net_target: Transform3D
var _has_net_target := false

func _ready() -> void:
	super._ready()
	second_hand_grab = SecondHandGrab.SECOND          # two-handed grabs
	release_mode = ReleaseMode.UNFROZEN
	collision_layer = Layers.PROPS
	collision_mask = Layers.PROP_MASK
	# XR Tools captured its "original" layers in @onready BEFORE this ran (= the RigidBody defaults 1/1) and restores
	# them on every drop ⇒ VR could grab each prop only ONCE (bug sweep 10-23). Make them the real ones.
	original_collision_layer = collision_layer; original_collision_mask = collision_mask
	picked_up_layer = Layers.HELD
	continuous_cd = true                              # thrown things don't tunnel through walls
	can_sleep = true
	if not parts.is_empty():
		_build_parts(); return
	var mi := MeshInstance3D.new()
	var cs := CollisionShape3D.new()
	var vol := 0.0
	match shape_kind:
		"sphere":
			var m := SphereMesh.new(); m.radius = size.x; m.height = size.x * 2.0
			var s := SphereShape3D.new(); s.radius = size.x
			mi.mesh = m; cs.shape = s; vol = 4.0 / 3.0 * PI * pow(size.x, 3)
		"cylinder":
			var m := CylinderMesh.new(); m.top_radius = size.x; m.bottom_radius = size.x; m.height = size.y
			var s := CylinderShape3D.new(); s.radius = size.x; s.height = size.y
			mi.mesh = m; cs.shape = s; vol = PI * size.x * size.x * size.y
		_:
			var m := BoxMesh.new(); m.size = size
			var s := BoxShape3D.new(); s.size = size
			mi.mesh = m; cs.shape = s; vol = size.x * size.y * size.z
	_small_margin(cs.shape, size if shape_kind != "sphere" else Vector3(size.x, 0, 0), shape_kind)
	if hollow > 0.0: vol *= hollow
	mass = max(vol * DENSITY.get(material_name, 1000.0), 0.02)
	var pm := PhysicsMaterial.new()
	pm.friction = FRICTION.get(material_name, 0.6); pm.bounce = BOUNCE.get(material_name, 0.05)
	physics_material_override = pm
	var mat := StandardMaterial3D.new(); mat.albedo_color = color
	mat.roughness = 0.2 if material_name in ["metal", "glass", "ceramic"] else 0.75
	mat.metallic = 0.85 if material_name == "metal" else 0.0
	if material_name == "glass":
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; mat.albedo_color.a = 0.45
	mi.material_override = mat
	mi.visibility_range_end = 50.0; mi.visibility_range_end_margin = 5.0   # performance (research §5): small things vanish far off
	add_child(mi); add_child(cs)
	Solid.decor(mi)      # the rigid body itself is the solid thing
	picked_up.connect(func(_p): Props.local_grabbed(self))
	dropped.connect(func(_p): Props.local_dropped(self))
	grabbed.connect(func(_p, _by): _weigh_grab.call_deferred())

## VR grab vs your strength: past two hands' capacity it slips out of your grip; past one hand's it needs
## your second hand on it within a moment (BONELAB-style). Desktop holds are force-limited instead.
func _weigh_grab() -> void:
	var pl = Net.world.player if Net.world else null
	if pl == null or pl.get("rig_kind") != "vr" or not is_picked_up(): return
	if mass > Strength.capacity(pl, 2) * 1.3:
		drop(); pl.show_notice("%.0f kg — too heavy to lift" % mass); return
	if mass > Strength.capacity(pl, 1) * 1.3:
		await get_tree().create_timer(0.8).timeout
		if is_picked_up() and not (_grab_driver and _grab_driver.secondary):
			drop(); pl.show_notice("%.0f kg — use both hands" % mass)

## the same throw-speed cap for VR as desktop (crossplay fairness): no 40 m/s flicks
const MAX_THROW := 16.0
func let_go(by: Node3D, p_linear_velocity: Vector3, p_angular_velocity: Vector3) -> void:
	super.let_go(by, p_linear_velocity.limit_length(MAX_THROW), p_angular_velocity.limit_length(30.0))

## A built piece: one rigid body, one mesh + collider per part, mass + centre of mass from the parts.
func _build_parts() -> void:
	var total := 0.0; var com := Vector3.ZERO
	var fr := 0.0; var bo := 0.0
	for pt in parts:
		var mi := MeshInstance3D.new(); var cs := CollisionShape3D.new()
		var sz: Vector3 = pt.s; var vol := 0.0
		match str(pt.k):
			"ball":
				var m := SphereMesh.new(); m.radius = sz.x; m.height = sz.x * 2.0
				var sh := SphereShape3D.new(); sh.radius = sz.x; mi.mesh = m; cs.shape = sh; vol = 4.0 / 3.0 * PI * pow(sz.x, 3)
			"cylinder":
				var m := CylinderMesh.new(); m.top_radius = sz.x; m.bottom_radius = sz.x; m.height = sz.y
				var sh := CylinderShape3D.new(); sh.radius = sz.x; sh.height = sz.y; mi.mesh = m; cs.shape = sh; vol = PI * sz.x * sz.x * sz.y
			_:
				var m := BoxMesh.new(); m.size = sz
				var sh := BoxShape3D.new(); sh.size = sz; mi.mesh = m; cs.shape = sh; vol = sz.x * sz.y * sz.z
		_small_margin(cs.shape, sz, str(pt.k))
		var mname := str(pt.m)
		var mat: StandardMaterial3D = Build.piece_mat(mname, pt.c)
		mi.material_override = mat
		mi.visibility_range_end = 80.0; mi.visibility_range_end_margin = 8.0
		mi.transform = pt.o; cs.transform = pt.o
		add_child(mi); add_child(cs); Solid.decor(mi)
		var kg: float = vol * DENSITY.get(mname, 800.0)
		total += kg; com += pt.o.origin * kg
		fr += FRICTION.get(mname, 0.6) * kg; bo += BOUNCE.get(mname, 0.05) * kg
	mass = max(total, 0.02)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = com / max(total, 0.0001)
	var pm := PhysicsMaterial.new(); pm.friction = fr / max(total, 0.0001); pm.bounce = bo / max(total, 0.0001)
	physics_material_override = pm
	material_name = str(parts[0].m)
	enabled = not fixed
	picked_up.connect(func(_p): Props.local_grabbed(self))
	dropped.connect(func(_p): Props.local_dropped(self))
	grabbed.connect(func(_p, _by): _weigh_grab.call_deferred())

## Jolt rounds every convex shape by its margin (default 0.04 m): a 1.2 cm chess-piece base became a rocking
## puck and every piece stood 15–36° crooked (10-23). Small shapes get a margin that fits them.
static func _small_margin(sh: Shape3D, sz: Vector3, kind: String) -> void:
	var smallest: float
	match kind:
		"ball", "sphere": smallest = sz.x * 2.0
		"cylinder": smallest = min(sz.x * 2.0, sz.y)
		_: smallest = min(sz.x, min(sz.y, sz.z))
	if smallest < 0.4: sh.margin = clamp(smallest * 0.05, 0.0005, 0.01)

## Network follow (non-owners): SNAPSHOT INTERPOLATION like the players (research §4.1) — the owner's states
## carry its clock; I play them back 100 ms behind its newest, so a thrown thing flies at true speed instead
## of rubber-banding after each packet. Old exp-smoothing stays as the fallback (no timestamps).
const NET_DELAY := 0.1
var _pb := []                     ## [[t, xf], …]
var _play_t := -1.0
func net_set(xf: Transform3D, lv: Vector3, av: Vector3, t := -1.0) -> void:
	_net_target = xf; _has_net_target = true
	linear_velocity = lv; angular_velocity = av
	if t < 0.0: _pb.clear(); return
	if not _pb.is_empty() and t <= _pb.back()[0]:
		if t < _pb.back()[0] - 1.0: _pb.clear()          # a new owner with a different clock
		else: return
	_pb.append([t, xf])
	while _pb.size() > 16: _pb.pop_front()

func _physics_process(delta: float) -> void:
	if not (_has_net_target and owner_peer != Props.my_id() and not is_picked_up()): _play_t = -1.0; return
	if _pb.size() >= 2:
		var newest: float = _pb.back()[0]
		var target: float = newest - NET_DELAY
		if _play_t < 0.0 or abs(target - _play_t) > 0.25: _play_t = target
		else: _play_t += delta * (0.5 if _play_t > newest - NET_DELAY * 0.3 else 1.0) + (target - _play_t) * clamp(delta * 2.0, 0.0, 0.2)
		_play_t = min(_play_t, newest)
		while _pb.size() > 2 and _pb[1][0] <= _play_t: _pb.pop_front()
		var a: Array = _pb[0]; var b: Array = _pb[1]
		var f: float = clamp((_play_t - a[0]) / max(b[0] - a[0], 0.001), 0.0, 1.0)
		global_transform = (a[1] as Transform3D).interpolate_with(b[1], f)
		return
	var k := 1.0 - exp(-18.0 * delta)
	global_transform = global_transform.interpolate_with(_net_target, k)

extends Node3D
## A real push-button. VR: press it with any part of your hand (fingertip, palm, fist) — every
## hand carries a "hand_presser" capsule, and the cap is physically pushed down by however far
## that capsule sinks into it, springing back when you let go. It only fires when pushed from
## ABOVE (a hand that sweeps in from the side doesn't count) and past ~75% of its travel.
## Desktop: walk up, look at it, press E (desktop_press). Emits `pressed`.

signal pressed

@export var color := Color(0.9, 0.06, 0.05)
var cap_r := 0.07
var bare := false                # no housing: a flush cap on something that already has its own look (the DJ controller's pads)
var flush := false               ## (11-01) cap top FLUSH with the surface it's set into (pedestal.flush_cap cuts the hole): nothing
                                 ## for a ball to roll off or a glass to topple from — the water bar's REFILL. Set before _ready.
var cap_h := 0.04
## (deployfix-1106) drawn to this far (m); < 0 = by size: 600 × the cap radius, ≥ 25 m (a 4.4 cm lift button ≈ 0.1° at 25 m).
## Was unlimited: Lumen Tower's 16 lift buttons were 32 draws from the avenue 314 m away (xr/renderbudget RB2).
var vis_range := -1.0
var travel := 0.025
var rest_y := 0.045              # cap centre at rest (housing top is 0.03)
const HOLE_GAP := 0.003          # flush: the hole's clearance round the cap
const HOLE_DEPTH := 0.035        # flush: the hole's depth (cap 2 cm + 1.2 cm travel + room)
const FIRE_AT := 0.75
const RELEASE_AT := 0.3
const COOLDOWN := 0.8

var _cap: MeshInstance3D
var _cap_mat: StandardMaterial3D
var _depress := 0.0
var _latched := false
var _cool := 0.0
var _armed := {}                 # presser -> true once it entered the cap column from above
var _anim := 0.0                 # desktop press animation timer
var _cap_body: StaticBody3D = null   ## (10-31) the cap, solid for props (PROP_SOLID)
const PROP_PRESS_N := 2.5            ## a thing resting on the cap with this much weight presses it
var prop_presser = null              ## (tests) the thing pressing it now
var ignore_bodies: Array = []        ## (claw-flake-1109) bodies that may rest on the cap WITHOUT pressing it — the robot arm's own
                                     ## segments: a long swing laid the CLAW on its own button ⇒ it opened itself mid-swing (round3a A8/A9)

func _ready() -> void:
	add_to_group("pressable")
	if flush:                                  # a 2 cm cap, top level with the stone, 1.2 cm travel down into its hole
		cap_h = 0.02; travel = 0.012; rest_y = -cap_h * 0.5
	var housing := MeshInstance3D.new()
	var hc := CylinderMesh.new(); hc.top_radius = cap_r + 0.025; hc.bottom_radius = cap_r + 0.03; hc.height = 0.03
	housing.mesh = hc; housing.position.y = 0.015
	if flush:                                  # just a low dark bezel ring round the hole (~1 mm proud, rounded)
		var tr := TorusMesh.new(); tr.inner_radius = cap_r + HOLE_GAP; tr.outer_radius = cap_r + 0.018
		housing.mesh = tr; housing.position.y = 0.0; housing.scale.y = 0.14
	var hm := StandardMaterial3D.new(); hm.albedo_color = Color(0.12, 0.12, 0.13); hm.metallic = 0.7; hm.roughness = 0.35
	housing.material_override = hm
	housing.visible = not bare
	add_child(housing)
	Solid.decor(housing)            # sits on the pedestal top, which is already solid
	_cap = MeshInstance3D.new()
	var cc := CylinderMesh.new(); cc.top_radius = cap_r - 0.004; cc.bottom_radius = cap_r; cc.height = cap_h
	_cap.mesh = cc; _cap.position.y = rest_y
	_cap_mat = StandardMaterial3D.new(); _cap_mat.albedo_color = color; _cap_mat.roughness = 0.25
	_cap_mat.emission_enabled = true; _cap_mat.emission = color; _cap_mat.emission_energy_multiplier = 0.4
	_cap.material_override = _cap_mat
	add_child(_cap)
	Solid.decor(_cap)               # must NOT be solid: your hand has to sink into it
	var vr := vis_range if vis_range >= 0.0 else maxf(25.0, cap_r * 600.0)
	for mi in [housing, _cap]:
		(mi as GeometryInstance3D).visibility_range_end = vr; (mi as GeometryInstance3D).visibility_range_end_margin = 2.0
	# (10-31, Zeke+Vale spec §3 P1 "the beaker passes through the refill button" → "physical prop contact where applicable"):
	# for THINGS the cap + housing are solid (layer PROP_SOLID — props scan it, hands and bodies don't, so a hand still sinks
	# into the cap and presses it as before). A thing resting on the cap with ≥ PROP_PRESS_N of weight presses it, like a
	# real push-button (≈ 2–5 N to actuate): set the beaker down on REFILL and it refills.
	if not bare:
		_cap_body = StaticBody3D.new(); _cap_body.collision_layer = Layers.PROP_SOLID; _cap_body.collision_mask = 0
		var ccs := CollisionShape3D.new(); var cyl := CylinderShape3D.new(); cyl.radius = cap_r; cyl.height = cap_h
		ccs.shape = cyl; _cap_body.add_child(ccs); _cap_body.position.y = rest_y; add_child(_cap_body)
	if not bare and not flush:                 # (flush: the stone round the hole is the housing)
		var hb := StaticBody3D.new(); hb.collision_layer = Layers.PROP_SOLID; hb.collision_mask = 0
		var hcs := CollisionShape3D.new(); var hcy := CylinderShape3D.new(); hcy.radius = cap_r + 0.03; hcy.height = 0.03
		hcs.shape = hcy; hb.add_child(hcs); hb.position.y = 0.015; add_child(hb)

func desktop_press() -> void:
	if _cool > 0.0: return
	_anim = 0.25
	_fire(null)

func _physics_process(delta: float) -> void:
	_cool = max(_cool - delta, 0.0)
	var target := 0.0
	var who: Node = null
	var top_rest := rest_y + cap_h * 0.5
	for p in get_tree().get_nodes_in_group("hand_presser"):
		var seg: Array = p.get_segment()
		var r: float = p.radius
		var lowest := INF
		for i in 7:
			var g: Vector3 = (seg[0] as Vector3).lerp(seg[1], i / 6.0)
			var l := to_local(g)
			if Vector2(l.x, l.z).length() < cap_r + r * 0.6:
				lowest = min(lowest, l.y - r)
		_held_pass(p, lowest != INF)
		if lowest == INF:
			_armed.erase(p); continue                      # left the column: disarm
		if lowest > top_rest + 0.004:
			_armed[p] = true                               # hovering above: armed
		if _armed.get(p, false):
			var d: float = clamp(top_rest - lowest, 0.0, travel)
			if d > target: target = d; who = p
	prop_presser = null
	if _cap_body:                                          # things resting ON the cap (just above its top, within its radius)
		# flush: up to the REST top too — a thing wider than the hole stays on the stone while the cap goes down under it
		var lo := top_rest - _depress - 0.002; var hi := (top_rest if flush else top_rest - _depress) + 0.010
		var q := PhysicsShapeQueryParameters3D.new(); var sl := CylinderShape3D.new(); sl.radius = cap_r * 0.95; sl.height = hi - lo
		q.shape = sl; q.transform = Transform3D(global_basis.orthonormalized(), to_global(Vector3(0, (lo + hi) * 0.5, 0)))
		q.collision_mask = Layers.PROPS
		for hit in get_world_3d().direct_space_state.intersect_shape(q, 4):
			var b = hit.collider
			if b is RigidBody3D and not (b in ignore_bodies) and not (b as RigidBody3D).freeze and (b as RigidBody3D).mass * 9.80665 >= PROP_PRESS_N:
				target = travel; prop_presser = b
	if _anim > 0.0:
		_anim -= delta
		target = max(target, travel * sin(PI * clamp(1.0 - _anim / 0.25, 0.0, 1.0)))
	# pushed = follow the hand instantly; released = spring back
	_depress = target if target > _depress else lerp(_depress, target, 1.0 - exp(-25.0 * delta))
	_cap.position.y = rest_y - _depress
	if _cap_body: _cap_body.position.y = rest_y - _depress
	_cap_mat.emission_energy_multiplier = 0.4 + 3.0 * (_depress / travel)
	if not _latched and _depress >= travel * FIRE_AT and _cool <= 0.0 and (who != null or prop_presser != null):
		_fire(who if who != null else prop_presser)
	elif _latched and _depress <= travel * RELEASE_AT:
		_latched = false

## (guns8d-1121, DK-8D-0 item 7) a HELD thing's presser (held_presser.gd: a gun's barrel) in my column passes through the CAP like a
## finger (the cap is PROP_SOLID, which a held body hits — it would rest on top at depth 0 and never press); the housing still stops it
var _passing := {}                   ## held presser → its item (collision exception with my cap on)
func _held_pass(p, in_col: bool) -> void:
	if _cap_body == null or not p.is_in_group("held_presser"): return
	var it = p.get("item")
	if in_col and not _passing.has(p) and it is PhysicsBody3D and is_instance_valid(it):
		(it as PhysicsBody3D).add_collision_exception_with(_cap_body); _passing[p] = it
	elif not in_col and _passing.has(p):
		var it2 = _passing[p]; _passing.erase(p)
		if is_instance_valid(it2): (it2 as PhysicsBody3D).remove_collision_exception_with(_cap_body)

var last_who: Node                    ## (solid9b, diagnostics) the presser that fired last (null = a prop / desktop)
func _fire(who: Node) -> void:
	last_who = who
	_latched = who != null
	_cool = COOLDOWN
	if who and who.has_method("buzz"): who.buzz()
	pressed.emit()

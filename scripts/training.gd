extends Node3D
## TRAINING CORNER (Zeke's Meshy weapons, 10-24 round 2; his physics notes in world_objects/incoming/WTWC/notes.txt):
##   DAGGER  0.33 m, 0.3 kg, one grip on the hilt; compound slab colliders along hilt + blade; CCD (every prop has it).
##   MACE    two-handed, 1.1 m, 3.0 kg; TWO grips (by the pommel + higher on the leather wrap); centre of mass 0.80 m up
##           (toward the flanged head) — swings with real momentum, sags when held at the butt.
##   SHIELD  0.75 m round, 5.5 kg, ONE thin convex hull, ZERO bounce; grip on the back handle; hangs on a wall peg (socket.gd).
##   DUMMY   wing-chun style post: the feet are fixed to the floor, the post (25 kg, incl. its coil) sits on a 6-DOF joint
##           (tilt ±25°, no twist) with an angular SPRING (k 1500 N·m/rad, light damping) — strike a peg and it whips back
##           and snaps forward, ringing down in about a second.
## All are synced Props. Layout faces +Z (toward the spawn).
const P := "res://props/"
const DUMMY_AT := Vector3(2.4, 0, -0.2)
const DUMMY_PIVOT := 0.288            ## build meta: top of the stem under the coil
const SPRING_K := 1500.0
const SPRING_C := 60.0
const TILT_DEG := 25.0
var props := {}
var sockets := {}
var dummy_post: RigidBody3D

func _block(size: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = at; mi.material_override = m; add_child(mi); Solid.box(mi)
	return mi

func _prop(id: String, glb: String, xf: Transform3D, mat_name: String, kg: float) -> RigidBody3D:
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = id; p.model_path = P + glb; p.material_name = mat_name; p.mass_kg = kg; p.transform = xf
	return p

func _ready() -> void:
	var wood := PBR.mat("wood", 1.0, Color(0.55, 0.42, 0.3))
	var stone := PBR.mat("sandstone", 1.5, Color(0.72, 0.68, 0.62))
	var sign := Label3D.new(); sign.text = "TRAINING"; sign.font_size = 80; sign.pixel_size = 0.005; sign.outline_size = 14; TextBoard.board(sign)
	sign.modulate = Color(1.0, 0.85, 0.55); sign.position = Vector3(0, 2.55, -1.15); add_child(sign)
	# the weapon wall: a plank board on two posts, a peg for the shield
	_block(Vector3(2.4, 1.7, 0.08), Vector3(-0.3, 1.15, -1.1), wood)
	for sx in [-1.45, 0.85]: _block(Vector3(0.12, 2.1, 0.12), Vector3(sx, 1.05, -1.1), wood)
	var peg := Vector3(-0.9, 1.35, -1.06)
	var s := Node3D.new(); s.set_script(load("res://scripts/socket.gd")); s.name = "ShieldPeg"
	s.tag = "shield"; s.snap_r = 0.15; s.pull_n = 20.0
	s.transform = Transform3D(Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN), peg)        # +Y out of the board (+Z)
	add_child(s); sockets["peg"] = s
	var pm := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.015; cm.bottom_radius = 0.015; cm.height = 0.1
	pm.mesh = cm; pm.rotation_degrees = Vector3(90, 0, 0); pm.position = peg + Vector3(0, 0, 0.0); pm.material_override = wood; add_child(pm); Solid.decor(pm)
	# SHIELD on its peg, face out (+Z). Plug = the back handle, pointing into the wall (−Z).
	var grip := Vector3(0, 0.008, -0.09)
	var plug := Vector3(0, 0.008, -0.118)                                 # just behind the rim, so the shield hangs clear of the board
	var sh := _prop("train_shield", "shield/shield.glb", Transform3D(Basis(), peg - plug), "wood", 5.5)
	sh.bounce = 0.0; sh.set("material_why", "shield: ZERO bounce (Zeke's training notes 10-24: a shield deadens a blow)")
	sh.grips = [{"at": grip, "curl": Vector2(0.95, 0.85), "reach": 0.14}]
	sh.set_meta("plug_tag", "shield"); sh.set_meta("plugs", [{"at": plug, "dir": Vector3.FORWARD}])
	add_child(sh); Props.register(sh); props["shield"] = sh
	# the weapon table: mace + dagger lying on it
	var t := Vector3(0.2, 0, 0.05)
	_block(Vector3(1.35, 0.06, 0.55), t + Vector3(0, 0.77, 0), wood)
	for sx in [-0.55, 0.55]: _block(Vector3(0.1, 0.74, 0.45), t + Vector3(sx, 0.37, 0), stone)
	var flat := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))             # length (model Y) along +X, flat face up
	var mace := _prop("train_mace", "mace/mace.glb", Transform3D(Basis(Vector3.BACK, -PI * 0.5), t + Vector3(-0.55, 0.8 + 0.115, -0.08)), "metal", 3.0)   # (propguard-1112) 11.5 cm = its 11 cm head flange flush on the top (at 4.5 cm the head was 6 cm INSIDE the table: PS1); it then tips onto its pommel — a round-ish thing rolling is fine (Zeke 11-12)
	mace.set("mass_why", "Zeke's mace spec 3.0 kg (shaft 1 kg + flanged head 2 kg): a wooden shaft, not solid steel")
	mace.com_local = Vector3(0, 0.80, 0)                                 # toward the flanged head (shaft 1 kg + head 2 kg)
	mace.set_meta("weapon", true)                                        # (co-op step 6 R2: no sharp part, still a weapon — disarm 2×)
	mace.set_meta("blunt", "mace")                                       # (damage6a-1114) a MELEE weapon ×2 (damage.gd BLUNT)
	# (melee6b-1114) B&S MECHANICS (melee.gd): the flanged HEAD is a Mace damager (×2.4, the blunt push table), the HAFT a Handle
	mace.set_meta("melee", "mace")
	mace.set_meta("melee_zones", [{"cls": "mace", "from": Vector3(0, 0.62, 0), "to": Vector3(0, 1.0, 0), "r": 0.09},
		{"cls": "handle", "from": Vector3(0, -0.05, 0), "to": Vector3(0, 0.62, 0), "r": 0.04}])
	mace.grips = [{"at": Vector3(0, 0.12, 0), "curl": Vector2(0.95, 0.85)}, {"at": Vector3(0, 0.55, 0), "curl": Vector2(0.95, 0.85)}]
	add_child(mace); Props.register(mace); props["mace"] = mace
	var dg := _prop("train_dagger", "dagger/dagger.glb", Transform3D(flat.rotated(Vector3.UP, 0.2), t + Vector3(0.25, 0.8 + 0.02, 0.15)), "metal", 0.3)
	# (10-27, spec §7 P1 "dagger grab should default to the hilt"): ANY grab on it (blade, guard, pommel — the whole 33 cm)
	# goes to the hilt, handle in the fist, blade out of the thumb side or reversed (an ice-pick grip if you took it that
	# way), edges to the knuckles. Real mass distribution (prop.gd mass_model): blade 0.15 kg tapering, cross 0.05,
	# grip 0.04, pommel 0.06 = 0.30 kg (a 20 cm rondel/dirk-sized blade), balance 1.6 cm before the cross.
	dg.mass_model = [{"from": Vector3(0, -0.005, 0), "to": Vector3(0, -0.207, 0), "kg": 0.15, "taper": 0.7, "w": 0.012},
		{"at": Vector3(0, 0.003, 0), "kg": 0.05, "w": 0.045}, {"from": Vector3(0, 0.012, 0), "to": Vector3(0, 0.089, 0), "kg": 0.04, "w": 0.014},
		{"at": Vector3(0, 0.105, 0), "kg": 0.06, "w": 0.016}]
	dg.grips = [{"at": Vector3(0, 0.05, 0), "curl": Vector2(0.95, 0.85), "axis": Vector3(0, -1, 0), "edge": Vector3(1, 0, 0), "len": 0.07, "reach": 0.30}]
	dg.continuous_cd = true
	dg.set_meta("blunt", "blade")                                        # (damage6a-1114) its blunt side only (stabs: pierce.gd)
	# (melee6b-1114) B&S: DaggerPierce point (≈1 mm² tip), DaggerSlash edges (≈4 mm² of edge in contact), the hilt a Handle
	dg.set_meta("melee", "handle")
	dg.set_meta("melee_zones", [{"cls": "handle", "from": Vector3(0, -0.005, 0), "to": Vector3(0, 0.11, 0), "r": 0.03}])
	# SHARP (pierce.gd): the point goes in up to the guard; both edges cut shallow and drag (B&S DaggerPierce/Slash dampers)
	var PC = load("res://scripts/pierce.gd")
	PC.add(dg, {"mode": "point", "tip_local": Vector3(-0.005, -0.207, 0), "axis_local": Vector3(0, -1, 0), "max_depth": 0.205, "short_depth": 0.03,
		"s_tip": 1.0, "damp_held": Vector2(500, 250), "damp_free": 500.0, "lock_s": 1.0, "tip_mm2": 1.0, "melee_cls": "dagger_pierce"}, "Pierce")
	for e in [["EdgeL", -0.0115, Vector3.LEFT], ["EdgeR", 0.0101, Vector3.RIGHT]]:   # (edges measured on the model)
		PC.add(dg, {"mode": "edge", "tip_local": Vector3(e[1], -0.105, 0), "axis_local": Vector3(0, -1, 0), "edge_out_local": e[2], "edge_len": 0.18,
			"max_depth": 0.01, "short_depth": 0.1, "s_tip": 2.5, "slide": true, "damp_held": Vector2(10000, 100), "damp_free": 100.0, "lock_s": 0.5, "tip_mm2": 4.0, "melee_cls": "dagger_slash"}, e[0])
	add_child(dg); Props.register(dg); props["dagger"] = dg
	_hatchet(t)
	_dummy()
	# (integ5-1108, renderbudget temple_centre_n) the corner is the ARMORY's front-left now (armory-1108 moved it in front of
	# the temple centre): its hand weapons follow the armory's rule — no sun shadow, drawn within Armory.WEAPON_RANGE (the
	# dummy keeps its shadow + range: it's the corner's landmark)
	for k in props:
		if k == "dummy": continue
		for m in (props[k] as Node).find_children("*", "GeometryInstance3D", true, false):
			var g := m as GeometryInstance3D
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if g.visibility_range_end <= 0.0 or g.visibility_range_end > 15.0: g.visibility_range_end = 15.0; g.visibility_range_end_margin = 1.0
	small_no_shadow(self)
	# …and the corner's stands/posts/table (the static decor under them) share that range: they appear WITH their weapons
	# (an empty stand at 20 m is a draw nobody reads). The dummy + the TRAINING sign keep theirs (the corner's landmarks).
	for c in get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).visibility_range_end <= 0.0:
			(c as MeshInstance3D).visibility_range_end = 15.0; (c as MeshInstance3D).visibility_range_end_margin = 1.0

## HATCHET (10-27, Zeke+Vale spec §7 P1 "axe chopping differs"): no axe model exists yet, so a simple built one — a 36 cm
## (14") oak handle and a forged steel head (eye/poll block + a wedge bit 75 mm tall), ≈ 0.82 kg (a 1¼ lb head on a 14"
## handle — the common camp-hatchet size; B&S's AxeShortHatchet item is 1.1 kg). ONE edge (the bit), B&S AxeSlash1H shape:
## it bites up to 8 cm, never slides along its edge (a sword cut drags; a hatchet stays where it bit), bluntness 3,
## held damper in 0 / out 10000 N·s/m, free 5000, a thrown bite locks 1 s. Handle grip like the weapons (prop.gd HANDLE
## GRIPS): in the fist, the bit toward the knuckles. Mass model: the head is steel, the handle wood (one density over
## the hulls would make the handle the heavy end).
func _hatchet(t: Vector3) -> void:
	var steel := Color(0.55, 0.56, 0.6); var oak := Color(0.62, 0.45, 0.28)
	var ax := RigidBody3D.new(); ax.set_script(load("res://scripts/prop.gd")); ax.prop_id = "train_hatchet"
	ax.parts = [{"k": "cylinder", "s": Vector3(0.016, 0.36, 0), "c": oak, "m": "wood_oak", "o": Transform3D(Basis(), Vector3(0, 0.18, 0))},
		{"k": "box", "s": Vector3(0.045, 0.055, 0.03), "c": steel, "m": "metal", "o": Transform3D(Basis(), Vector3(0, 0.335, 0)), "h": 0.55},
		{"k": "box", "s": Vector3(0.085, 0.075, 0.01), "c": steel, "m": "metal", "o": Transform3D(Basis(), Vector3(0.0625, 0.335, 0)), "h": 0.6}]
	ax.mass_model = [{"from": Vector3(0, 0.0, 0), "to": Vector3(0, 0.36, 0), "kg": 0.20, "w": 0.016},
		{"at": Vector3(0.0, 0.335, 0), "kg": 0.32, "w": 0.025}, {"from": Vector3(0.02, 0.335, 0), "to": Vector3(0.105, 0.335, 0), "kg": 0.30, "taper": 0.8, "w": 0.035}]
	ax.grips = [{"at": Vector3(0, 0.10, 0), "curl": Vector2(0.95, 0.85), "axis": Vector3(0, 1, 0), "edge": Vector3(1, 0, 0), "len": 0.20, "reach": 0.30}]
	ax.continuous_cd = true
	var flat := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))          # handle (local Y) along +X, the bit toward +Z
	ax.transform = Transform3D(flat, t + Vector3(-0.45, 0.8 + 0.016, 0.12))   # (propguard-1112) 30 cm left: at −0.15 its head lay INSIDE the dagger (PS1, both shoved)
	var PC = load("res://scripts/pierce.gd")
	PC.add(ax, {"mode": "edge", "tip_local": Vector3(0.105, 0.335, 0), "axis_local": Vector3(0, 1, 0), "edge_out_local": Vector3(1, 0, 0), "edge_len": 0.075,
		"max_depth": 0.08, "short_depth": 0.12, "s_tip": 3.0, "slide": false, "damp_held": Vector2(0, 10000), "damp_free": 5000.0, "lock_s": 1.0, "tip_mm2": 20.0, "melee_cls": "axe_slash"}, "EdgeBit")
	ax.set_meta("melee", "handle")                                       # (melee6b-1114) B&S AxeSlash1H bit + a Handle haft
	ax.set_meta("melee_zones", [{"cls": "handle", "from": Vector3(0, 0.0, 0), "to": Vector3(0, 0.30, 0), "r": 0.03}])
	add_child(ax); Props.register(ax); props["hatchet"] = ax

func _dummy() -> void:
	var base := StaticBody3D.new(); base.name = "DummyBase"; base.position = DUMMY_AT; add_child(base)
	var inst: Node3D = load(P + "training_dummy/training_dummy.glb").instantiate(); base.add_child(inst)
	for c in inst.get_children():
		if c.name == "dummy_post": inst.remove_child(c); c.free()
		elif str(c.name).begins_with("COL_dummy_base") and c is MeshInstance3D:
			var cs := CollisionShape3D.new(); cs.shape = (c as MeshInstance3D).mesh.create_convex_shape(true, true); cs.transform = c.transform; base.add_child(cs)
			inst.remove_child(c); c.free()
		elif c is MeshInstance3D: Solid.decor(c)
	base.set_meta("surface", "wood")
	var pivot := DUMMY_AT + Vector3(0, DUMMY_PIVOT, 0)
	dummy_post = _prop("train_dummy_post", "training_dummy/training_dummy.glb", Transform3D(Basis(Vector3.UP, 0.4), pivot), "wood", 25.0)
	dummy_post.set("mass_why", "the post + its steel coil as tuned with the spring (SPRING_K 1500): 25 kg, ~30 % under a solid pine post of its drawn size")
	dummy_post.model_part = "dummy_post"; dummy_post.jointed = true
	dummy_post.com_local = Vector3(0, 0.6, 0)        # on its axis: the hull-derived COM sat off-centre (lopsided pegs) and held it 0.7° over
	add_child(dummy_post); Props.register(dummy_post); props["dummy"] = dummy_post
	dummy_post.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; dummy_post.angular_damp = 0.0   # the spring's own damping does it
	var j := Generic6DOFJoint3D.new(); j.position = pivot; add_child(j)
	j.node_a = j.get_path_to(base); j.node_b = j.get_path_to(dummy_post)
	var lim := deg_to_rad(TILT_DEG)
	for ax in ["x", "z"]:
		j.call("set_flag_" + ax, Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
		j.call("set_param_" + ax, Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -lim)
		j.call("set_param_" + ax, Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, lim)
	j.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
	j.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, 0.0); j.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, 0.0)

## how far the post leans (deg)
## (integ5-1108, renderbudget temple_centre_n — armory-1108 moved this in front of the temple centre) pieces < 0.5 m in
## BOTH smaller dimensions cast no sun shadow (aurspacefix-1107's rule for Aurelion's trim): each caster costs one draw per
## shadow split, and a post / peg / finger's shadow isn't missed
static func small_no_shadow(top: Node) -> void:
	for m in top.find_children("*", "GeometryInstance3D", true, false):
		var g := m as GeometryInstance3D
		if g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or g is Label3D: continue
		var s: Vector3 = g.get_aabb().size * g.global_transform.basis.get_scale().abs() if g.is_inside_tree() else g.get_aabb().size
		var d := [s.x, s.y, s.z]; d.sort()
		if d[0] < 0.5 and d[1] < 0.5: g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func dummy_tilt() -> float:
	return rad_to_deg(dummy_post.global_basis.y.normalized().angle_to(global_basis.y.normalized())) if dummy_post else 0.0

## the spring: on whoever simulates the post (everyone else follows its synced pose)
func _physics_process(_delta: float) -> void:
	var p := dummy_post
	if p == null or p.freeze or (Net.online() and p.owner_peer != Props.my_id()): return
	var u: Vector3 = p.global_basis.y.normalized(); var up: Vector3 = global_basis.y.normalized()
	var ang: float = u.angle_to(up)
	var w: Vector3 = p.angular_velocity
	if ang < 0.012 and w.length() < 0.05: return                         # upright (< 0.7°) and still: hands off, let it SLEEP
	                                                                     # (a 0.002 dead-band kept it awake + streaming forever)
	var ax := u.cross(up)
	var t := Vector3.ZERO
	if ax.length() > 1e-6: t = ax.normalized() * SPRING_K * ang
	var w_tilt: Vector3 = w - up * w.dot(up)
	PhysSafe.torque(p, t - w_tilt * SPRING_C, "training.gd:_physics_process")

func state() -> Dictionary:
	var out := {"dummy_tilt_deg": snappedf(dummy_tilt(), 0.1), "dummy_w": snappedf(dummy_post.angular_velocity.length(), 0.01),
		"dummy_drift_m": snappedf(dummy_post.global_position.distance_to(to_global(DUMMY_AT + Vector3(0, DUMMY_PIVOT, 0))), 0.0001),
		"socket_peg": sockets["peg"].state()}
	for k in props:
		var p = props[k]
		out[k] = {"id": p.prop_id, "kg": snappedf(p.mass, 0.001), "bounce": snappedf(p.physics_material_override.bounce, 0.01) if p.physics_material_override else -1.0,
			"grips": p.grips.size(), "ccd": p.continuous_cd, "docked": p.docked, "shapes": p.get_children().filter(func(c): return c is CollisionShape3D).size(),
			"com_world": _v(p.global_transform * (p.center_of_mass if p.center_of_mass_mode == RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM else Vector3.ZERO))}
	return out

static func _v(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]

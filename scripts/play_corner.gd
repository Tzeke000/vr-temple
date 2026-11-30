extends Node3D
## PLAY CORNER beside the physics playground (Zeke's Meshy props, 10-24 round 2; his notes in world_objects/incoming/LIHP/notes.txt):
##   HEAVY BAG   45 kg, 0.35 × 0.91 m body on its chains, hanging from a steel gallows by a 6-DOF joint at the hook: swings
##               freely on X/Z (±45°), barely twists, angular + linear damping = the heavy, quickly-settling boxing-bag swing. Collider = the
##               bag body only (a round convex hull, capsule-like); the chains don't collide.
##   BEACH BALL  0.5 m, 0.05 kg, a primitive SPHERE collider, bounce 0.8; prop._air's real quadratic drag (+ Magnus) makes it
##               float: terminal speed ≈ 3 m/s, a slapped ball drifts and curves.
##   FOOTBALL    0.28 m, 0.41 kg, ONE convex hull (true prolate shape: it bounces unpredictably), bounce 0.5, low nose-first drag
##               (Cd 0.2). Spin about the LONG axis keeps going (a spiral holds), wobble about the short axes is damped out.
##   DICE        3 × 30 mm, 32 g ACRYLIC (PMMA, materials.json — 10-27), BOX colliders with a 3 mm convex radius (= the bevel),
##               uniform density: they tumble, roll and settle on a face.
const P := "res://props/"
const BAG_AT := Vector3(0, 0, -0.6)
const HOOK_H := 2.0
const PITCH_AT := TempleSite.AT + Vector3(7.0, 0, 21.2)   ## (props-1108) the soccer pitch, WORLD spot: an in-engine scan of 664 candidate spots
                                           ## (soccer_pitch.gd test_op scan) found this one clear of every collider, south of the
                                           ## SONIC-1 station and OFF its range, inside the colonnade; long axis along world X.
                                           ## (z 21.2, not 18: the beach ball's kick lane from this corner crossed the +X goal there —
                                           ## playcorner BB5 flew 4.0 m instead of 5.8; the dock bench reaches z ≈ 15)
var props := {}
var bag_joint: Generic6DOFJoint3D

func _block(size: Vector3, at: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = at; mi.material_override = m; add_child(mi); Solid.box(mi)
	return mi

func _prop(id: String, glb: String, xf: Transform3D, mat_name: String, kg: float) -> RigidBody3D:
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = id; p.model_path = P + glb; p.material_name = mat_name; p.mass_kg = kg; p.transform = xf
	return p

func _add(k: String, p: RigidBody3D) -> RigidBody3D:
	add_child(p); Props.register(p); props[k] = p
	return p

func _ready() -> void:
	var steel := StandardMaterial3D.new(); steel.albedo_color = Color(0.2, 0.21, 0.23); steel.metallic = 0.8; steel.roughness = 0.4
	var wood := PBR.mat("wood", 1.0, Color(0.55, 0.42, 0.3))
	var sign := Label3D.new(); sign.text = "BALLS · BAG · DICE"; sign.font_size = 64; sign.pixel_size = 0.005; sign.outline_size = 12; TextBoard.board(sign)
	sign.modulate = Color(1.0, 0.85, 0.55); sign.position = Vector3(0, 2.75, -0.6); add_child(sign)
	# the gallows: two steel posts + a beam, the bag on its hook
	for sx in [-0.8, 0.8]: _block(Vector3(0.08, HOOK_H + 0.2, 0.08), BAG_AT + Vector3(sx, (HOOK_H + 0.2) * 0.5, 0), steel)
	var beam := _block(Vector3(1.7, 0.1, 0.1), BAG_AT + Vector3(0, HOOK_H + 0.15, 0), steel)
	for sx in [-0.8, 0.8]: _block(Vector3(0.5, 0.05, 0.5), BAG_AT + Vector3(sx, 0.025, 0), steel)          # feet
	var hook := BAG_AT + Vector3(0, HOOK_H, 0)
	var bag := _add("bag", _prop("play_bag", "punching_bag/punching_bag.glb", Transform3D(Basis(), hook), "rubber", 45.0))
	bag.jointed = true
	bag.set("mass_why", "a 45 kg heavy bag: canvas/leather filled with rags + sand, not solid rubber")
	bag.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; bag.angular_damp = 1.5
	bag.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; bag.linear_damp = 0.5     # the SWING is mostly the body moving on its
	                                                                                # chains — angular damping alone barely slowed it
	bag.grips = [{"at": Vector3(0, -0.5, 0.18), "curl": Vector2(0.6, 0.5), "reach": 0.25}]
	bag_joint = Generic6DOFJoint3D.new(); bag_joint.position = hook; add_child(bag_joint)
	bag_joint.node_a = bag_joint.get_path_to(beam.get_child(0)); bag_joint.node_b = bag_joint.get_path_to(bag)
	for ax in ["x", "z"]:
		bag_joint.call("set_param_" + ax, Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, deg_to_rad(-45.0))
		bag_joint.call("set_param_" + ax, Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, deg_to_rad(45.0))
	bag_joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, deg_to_rad(-8.0))
	bag_joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, deg_to_rad(8.0))
	# BEACH BALL on the floor, FOOTBALL + DICE on a low table
	# (10-31, Zeke 10-29 "kicking the beach ball — WAY TOO MUCH air resistance, it dies in the air; a real one still flies a few
	# metres"): it was 50 g — half a real one (a 51 cm vinyl beach ball: 102 g, Bestway 31021 spec) — and its drag acted on the
	# shell alone, while the ~83 g of air inside (and the air it pushes aside) are carried along too. Shell 0.10 kg + inflated.
	var bb := _prop("play_beachball", "beach_ball/beach_ball.glb", Transform3D(Basis(), Vector3(1.6, 0.252, 0.6)), "plastic", 0.10)
	bb.set("mass_why", "a 51 cm vinyl beach ball (Bestway 31021: 102 g shell) — inflated"); bb.set("material_why", "an inflated ball bounces by its air, not its vinyl")
	bb.model_collider = "sphere"; bb.bounce = 0.8; bb.hollow = 0.02                  # a thin vinyl shell: I = ⅔·m·r²
	bb.inflated = 4.0 / 3.0 * PI * pow(0.252, 3)
	_add("beachball", bb)
	# (props-1108, VR-154) the SOCCER pitch (soccer_pitch.gd: size-5 ball, 2 goals, score)
	var pitch := Node3D.new(); pitch.set_script(load("res://scripts/soccer_pitch.gd")); pitch.name = "SoccerPitch"
	pitch.transform = global_transform.affine_inverse() * Transform3D(Basis(), PITCH_AT); add_child(pitch)
	var t := Vector3(-1.5, 0, 0.5)
	_block(Vector3(0.9, 0.05, 0.6), t + Vector3(0, 0.725, 0), wood)
	for sx in [-0.38, 0.38]: _block(Vector3(0.08, 0.7, 0.5), t + Vector3(sx, 0.35, 0), wood)
	var fb := _prop("play_football", "football/football.glb", Transform3D(Basis(Vector3.UP, 0.4) * Basis(Vector3.RIGHT, deg_to_rad(61.3)), t + Vector3(-0.15, 0.75 + 0.083 - 0.002, 0)), "rubber", 0.41)   # (propguard-1112) in its REST pose: spawned 15 mm INTO the table it was shoved out (PS1); clear but rolled 61° about its long axis it dropped 18 mm + rolled 10 cm (PS2) — its measured rest roll
	fb.bounce = 0.5; fb.air_cd = 0.2
	fb.set("mass_why", "an American football (≈410 g): an inflated shell"); fb.set("material_why", "an inflated ball bounces by its air, not its rubber")
	fb.axis_damp = Vector3(0.05, 1.5, 1.5)                              # long axis = local X: the spiral lasts, the wobble dies
	fb.grips = []
	_add("football", fb)
	for i in 3:
		# (10-27, Zeke+Vale spec §7 P2 "dice slide more than tumble"): they were generic ABS (μ 0.45) with a hand-set bounce.
		# Dice are cast ACRYLIC (PMMA) or cellulose acetate — and 32 g for a 30 mm cube IS acrylic's 1.18 g/cm³ — so they're
		# PMMA from the materials database now: μ 0.65 self-mated (0.55 against the wooden table, the slicker partner wins),
		# restitution 0.70 (Materials: bounce = e − 0.34). More grip at an edge strike = more tripping over (Kapitaniak et
		# al. 2012, "The three-dimensional dynamics of the die throw", Chaos 22: the throw's outcome is decided by edge/corner
		# impacts and friction there). Measured: face changes per throw 6.2 → 7+ (stations.py DICE).
		var d := _prop("play_die_%d" % (i + 1), "dice/die.glb", Transform3D(Basis.from_euler(Vector3(0, 0.6 * i, 0)), t + Vector3(0.15 + i * 0.07, 0.75 + 0.0155, 0.1 - i * 0.05)), "pmma", 0.032)
		d.model_collider = "box"
		_add("die%d" % (i + 1), d)

## which face is up on a die: 1..6 by the model's pips (the local axis pointing up; "settled" = within 5°)
func die_face_up(p) -> Dictionary:
	var b: Basis = p.global_basis.orthonormalized()
	var best := ""; var bd := -2.0
	for k in {"+x": b.x, "-x": -b.x, "+y": b.y, "-y": -b.y, "+z": b.z, "-z": -b.z}.keys():
		var v: Vector3 = {"+x": b.x, "-x": -b.x, "+y": b.y, "-y": -b.y, "+z": b.z, "-z": -b.z}[k]
		if v.dot(Vector3.UP) > bd: bd = v.dot(Vector3.UP); best = k
	return {"axis": best, "flat_deg": snappedf(rad_to_deg(acos(clamp(bd, -1.0, 1.0))), 0.1)}

func state() -> Dictionary:
	var out := {}
	var bag = props.get("bag")
	if bag:
		out["bag_swing_deg"] = snappedf(rad_to_deg(bag.global_basis.y.normalized().angle_to(Vector3.UP)), 0.1)
		out["bag_hook_drift_m"] = snappedf(bag.global_position.distance_to(to_global(BAG_AT + Vector3(0, HOOK_H, 0))), 0.0001)
	for k in props:
		var p = props[k]
		var e := {"id": p.prop_id, "kg": snappedf(p.mass, 0.001), "shape": p.shape_kind, "bounce": snappedf(p.physics_material_override.bounce, 0.01),
			"at": [snappedf(p.global_position.x, 0.001), snappedf(p.global_position.y, 0.001), snappedf(p.global_position.z, 0.001)],
			"v": snappedf(p.linear_velocity.length(), 0.01), "w": snappedf(p.angular_velocity.length(), 0.01), "sleeping": p.sleeping,
			"shapes": p.get_children().filter(func(c): return c is CollisionShape3D).size()}
		if k.begins_with("die"): e["face"] = die_face_up(p)
		out[k] = e
	return out

## (tests) A/B a die's contact: bevel (convex radius, m), friction, bounce — on all three dice
func tune_dice(bevel: float, fric: float, bnc: float) -> Dictionary:
	for k in ["die1", "die2", "die3"]:
		var p = props[k]
		for cs in p.get_children():
			if cs is CollisionShape3D and cs.shape is BoxShape3D: (cs.shape as BoxShape3D).margin = bevel
		var pm: PhysicsMaterial = p.physics_material_override.duplicate(); pm.friction = fric; pm.bounce = bnc; p.physics_material_override = pm
	return {"ok": true}

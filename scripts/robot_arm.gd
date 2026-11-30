extends Node3D
## ROBOT ARM (Zeke's Meshy "articulated robot arm with claw", 10-24 round 3) — a static installation you POSE BY HAND.
## Mesh split in Blender (world_objects/robot_arm/build_robot_arm.py): BASE (fixed) → TURRET (turns about the vertical) →
## LOWER arm (pitches at the hip) → UPPER arm (pitches at the elbow) → CLAW (pitches at the wrist), + 3 FINGERS.
## Each moving segment is a synced, jointed prop on a Jolt hinge with limits. They're WEIGHTLESS (gravity_scale 0) and heavily
## damped — joint FRICTION: grab any segment and push/pull it, let go and it HOLDS that pose (nothing sags, nothing coasts).
## The CLAW: the button on the post beside it toggles open/closed (server-authoritative, synced to everyone). Closing it on a
## small prop (≤ 3 kg, its centre within GRIP_R of the claw's grip point) GRIPS it: the prop rides the claw until it opens
## (or someone pulls it out of the claw). Whoever moves any segment simulates the whole chain (MP, like the gyroscope).
const GLB := "res://props/robot_arm/robot_arm.glb"
## pivots in my frame (build meta, Blender (x, y, z) → Godot (x, z, −y))
const P_TURRET := Vector3(0.0, 0.271, 0.0)
const P_HIP := Vector3(0.0589, 0.5485, 0.0)
const P_ELBOW := Vector3(0.370, 1.490, 0.0)
const P_WRIST := Vector3(0.858, 0.969, 0.0)
const FINGERS := [[Vector3(0.834, 0.733, 0.0187), Vector2(-0.833, 0.553)], [Vector3(0.883, 0.733, -0.079), Vector2(-0.064, -0.998)],
	[Vector3(0.943, 0.733, 0.012), Vector2(0.894, 0.447)]]                 ## [pivot, outward direction (x, z)]
const GRIP_LOCAL := Vector3(0.029, -0.37, -0.016)                     ## the claw's grip point, in the claw's frame
const GRIP_R := 0.10
const OPEN_DEG := 22.0
const SHUT_DEG := -6.0
## part, pivot, hinge axis, limit (deg), mass
const SEGS := [["arm_turret", P_TURRET, Vector3.UP, 160.0, 30.0], ["arm_lower", P_HIP, Vector3.BACK, 40.0, 20.0],
	["arm_upper", P_ELBOW, Vector3.BACK, 60.0, 10.0], ["arm_claw", P_WRIST, Vector3.BACK, 70.0, 4.0]]
const FRICTION := 6.0                   ## 1/s angular damping: the joints' friction
var id_prefix := "robo_"
var segs := {}                          ## part → prop
var claw_closed := false
var gripped = null
var _grip_rel := Transform3D()
var _fingers: Array[Node3D] = []
var _finger_rest: Array[Transform3D] = []
var _finger_ax: Array[Vector3] = []
var _f_ang := OPEN_DEG
var base: StaticBody3D
var button: Node3D

func _ready() -> void:
	base = StaticBody3D.new(); base.name = "ArmBase"; add_child(base)
	var inst: Node3D = load(GLB).instantiate(); base.add_child(inst)
	for c in inst.get_children():
		if c.name == "arm_base": Solid.decor(c); continue
		if str(c.name).begins_with("COL_arm_base") and c is MeshInstance3D:
			var cs := CollisionShape3D.new(); cs.shape = (c as MeshInstance3D).mesh.create_convex_shape(true, true); cs.transform = c.transform; base.add_child(cs)
		inst.remove_child(c); c.free()
	base.set_meta("surface", "metal")
	var parent: Node3D = base
	for sg in SEGS:
		var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
		p.prop_id = id_prefix + str(sg[0]).trim_prefix("arm_"); p.model_path = GLB; p.model_part = sg[0]
		p.material_name = "metal"; p.mass_kg = sg[4]; p.set("mass_why", "a hollow cast/sheet robot-arm segment (real arm segment masses)"); p.jointed = true
		p.transform = Transform3D(Basis(), sg[1])
		add_child(p); Props.register(p)
		p.gravity_scale = 0.0                                   # weightless: it holds any pose you leave it in
		p.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; p.angular_damp = FRICTION
		p.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; p.linear_damp = 2.0
		_hinge(parent, p, sg[1], sg[2], sg[3])
		segs[sg[0]] = p; parent = p
	for a in segs.values():
		a.add_collision_exception_with(base)
		for b in segs.values(): if a != b: a.add_collision_exception_with(b)
	# the 3 fingers: visual + solid, children of the claw, swung open/shut about their own pivots
	var claw: RigidBody3D = segs["arm_claw"]
	var fi: Node3D = load(GLB).instantiate()
	for j in 3:
		var f: Node3D = fi.get_node_or_null("arm_finger%d" % j)
		if f == null: continue
		fi.remove_child(f); f.owner = null                       # (night-1103) else add_child warns: owner 'robot_arm' inconsistent
		for c in f.find_children("COL_*", "MeshInstance3D", true, false):
			var cs := CollisionShape3D.new(); cs.shape = (c as MeshInstance3D).mesh.create_convex_shape(true, true)
			cs.transform = Transform3D(Basis(), FINGERS[j][0] - P_WRIST) * c.transform; claw.add_child(cs); c.get_parent().remove_child(c); c.free()
		claw.add_child(f); Solid.decor(f)
		f.transform = Transform3D(Basis(), FINGERS[j][0] - P_WRIST)
		_fingers.append(f); _finger_rest.append(f.transform)
		var r := Vector3(FINGERS[j][1].x, 0, FINGERS[j][1].y).normalized()
		_finger_ax.append(r.cross(Vector3.UP).normalized())
	fi.free()
	_pose_fingers(OPEN_DEG)
	# the CLAW button on a post beside the base
	var post := MeshInstance3D.new(); var pm := CylinderMesh.new(); pm.top_radius = 0.07; pm.bottom_radius = 0.09; pm.height = 0.9
	post.mesh = pm; post.position = Vector3(-0.6, 0.45, 0.55)
	var pmat := StandardMaterial3D.new(); pmat.albedo_color = Color(0.12, 0.12, 0.13); pmat.metallic = 0.7; post.material_override = pmat
	add_child(post); Solid.box(post)
	button = Node3D.new(); button.set_script(load("res://scripts/press_button.gd")); button.name = "ClawButton"
	button.color = Color(1.0, 0.75, 0.05); button.position = Vector3(-0.6, 0.9, 0.55); add_child(button)
	button.pressed.connect(func(): request_toggle())
	button.ignore_bodies = segs.values()   # (claw-flake-1109) my own arm resting on the cap must not toggle my claw
	var l := Label3D.new(); l.text = "CLAW"; l.font_size = 36; l.pixel_size = 0.002; l.outline_size = 8; TextBoard.board(l)
	l.position = Vector3(-0.6, 1.08, 0.55); l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(l)
	l.visibility_range_end = 6.0; l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # (integ5-1108) the armory's label rule (renderbudget temple_centre_n)
	for bm in button.find_children("*", "GeometryInstance3D", true, false): (bm as GeometryInstance3D).visibility_range_end = 15.0   # (integ5-1108) the armory's WEAPON_RANGE (was 42 m)
	load("res://scripts/training.gd").small_no_shadow(self)   # (integ5-1108) fingers + the button: no sun shadow
	if Net.online() and not Net.is_server: _ask.rpc_id.call_deferred(1)

func _hinge(a: Node3D, b: RigidBody3D, pivot: Vector3, axis: Vector3, lim_deg: float) -> HingeJoint3D:
	var j := HingeJoint3D.new()
	var z := axis.normalized()
	var x := (Vector3.UP if abs(z.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT).cross(z).normalized()
	j.transform = Transform3D(Basis(x, z.cross(x), z), pivot)
	add_child(j)
	j.node_a = j.get_path_to(a); j.node_b = j.get_path_to(b)
	j.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	j.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(-lim_deg)); j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(lim_deg))
	return j

func _pose_fingers(deg: float) -> void:
	for j in _fingers.size():
		_fingers[j].transform = Transform3D(Basis(_finger_ax[j], deg_to_rad(deg)) * _finger_rest[j].basis, _finger_rest[j].origin)

# ---------- the claw: server-authoritative toggle ----------
func request_toggle() -> void:
	if not Net.online() or Net.is_server: set_claw(not claw_closed)
	else: _toggle_up.rpc_id(1)

@rpc("any_peer", "reliable")
func _toggle_up() -> void:
	var id := multiplayer.get_remote_sender_id()
	if not Net.is_server or not Net.names.has(id) or not Net._rate_ok(id, "grab"): return     # (audit M2) joined players only
	set_claw(not claw_closed)

@rpc("any_peer", "reliable")
func _ask() -> void:
	var id := multiplayer.get_remote_sender_id()
	if Net.is_server and Net.names.has(id): _claw_down.rpc_id(id, claw_closed)

@rpc("authority", "reliable")
func _claw_down(closed: bool) -> void:
	_apply_claw(closed)

func set_claw(closed: bool) -> void:
	_apply_claw(closed)
	if Net.online() and Net.is_server: _claw_down.rpc(closed)

func _apply_claw(closed: bool) -> void:
	if closed == claw_closed: return
	claw_closed = closed
	Impacts.play(grip_point(), "metal", 1.5, 0.3, 0.05)
	if closed: _try_grip()
	else: _release()

func grip_point() -> Vector3:
	return segs["arm_claw"].global_transform * GRIP_LOCAL

func _try_grip() -> void:
	var gp := grip_point(); var best = null; var bd := GRIP_R
	for p in Props._props.values():
		if p in segs.values() or p.get_meta("broken", false) or p.docked or p.mass > 3.0: continue
		if p.is_picked_up() or p.desktop_held: continue
		var d: float = p.global_position.distance_to(gp)
		if d < bd: bd = d; best = p
	if best == null: return
	gripped = best; best.docked = true
	best.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; best.freeze = true
	best.linear_velocity = Vector3.ZERO; best.angular_velocity = Vector3.ZERO
	_grip_rel = segs["arm_claw"].global_transform.affine_inverse() * best.global_transform

func _release() -> void:
	var p = gripped
	gripped = null
	if p == null or not is_instance_valid(p): return
	p.docked = false
	# it sits INSIDE the fingers' colliders: unfrozen there, Jolt's depenetration fired a 32 g die 30 m into the sky — let it
	# fall clear of the claw first (no contact with it for a moment), from rest
	var claw: RigidBody3D = segs["arm_claw"]
	p.add_collision_exception_with(claw)
	get_tree().create_timer(0.6).timeout.connect(func(): if is_instance_valid(p): p.remove_collision_exception_with(claw))
	p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
	if not p.is_picked_up() and not p.desktop_held: Props._apply_owner(p, p.owner_peer)
	p.sleeping = false

## (gfhang-1123, DK-GF-14) hang #5: "[blackbox] NON-FINITE body robo_upper / robo_claw" 26 s before the temple server hung. Measured
## (unit/phys_guard_unit G2/G2b, probes in the gfhang report): a NaN segment turns every DYNAMIC segment it is hinged to NaN within 2
## ticks, for good — and NaN bodies held by HINGES keep re-entering Jolt's broad phase, where a NaN box overlaps EVERYTHING: every
## ~0.5 s a step tests both NaN segments' 32–35 hulls against EVERY triangle of every double-sided trimesh in the world (one 28.8k-
## triangle mesh 500 m away: ~150–290 ms a step; the live world has whole districts of them ⇒ the hang). So whoever simulates the arm
## re-poses each NaN segment ON ITS PARENT's current pose with the rest-pose offset (hinge-consistent even when the parent is a
## frozen copy following another player's stream), zero velocity, before the step. Runs before the world's PhysGuard (priority 0 <
## 100000), so the guard never has to part the chain.
var nan_resets := 0                     ## (tests)
static func _seg_ok(p: RigidBody3D) -> bool:
	var x: Transform3D = p.global_transform
	return (x.origin + x.basis.x + x.basis.y + x.basis.z + p.linear_velocity + p.angular_velocity).is_finite()

func _chain_finite() -> bool:
	for p in segs.values(): if not _seg_ok(p): return false
	return true

## put every non-finite segment back on its parent (root → tip); `all` = the whole arm on its rest pose
func reset_pose(why := "", all := false) -> Array:
	nan_resets += 1
	if gripped != null: _release()
	var prev_xf := global_transform; var prev_pivot := Vector3.ZERO
	var done: Array = []
	for sg in SEGS:
		var p: RigidBody3D = segs[sg[0]]
		if all or not _seg_ok(p):
			var xf := prev_xf * Transform3D(Basis(), (sg[1] as Vector3) - prev_pivot)
			p.global_transform = xf; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
			PhysicsServer3D.body_set_state(p.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, xf)
			PhysicsServer3D.body_set_state(p.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
			PhysicsServer3D.body_set_state(p.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
			done.append(p.prop_id)
		prev_xf = p.global_transform; prev_pivot = sg[1]
	print("[robot_arm] %s → %s back on their parents' poses (reset #%d)" % [why, done, nan_resets])
	return done

func _physics_process(delta: float) -> void:
	if not _chain_finite(): reset_pose("NON-FINITE segment(s)")
	# fingers glide to open/shut
	var want := SHUT_DEG if claw_closed else OPEN_DEG
	if abs(_f_ang - want) > 0.05:
		_f_ang = move_toward(_f_ang, want, 90.0 * delta); _pose_fingers(_f_ang)
	# a gripped prop rides the claw (its simulator moves it; everyone else follows its stream)
	if gripped != null:
		if not is_instance_valid(gripped) or gripped.is_picked_up() or gripped.desktop_held: _release()
		elif not Net.online() or gripped.owner_peer == Props.my_id():
			var t: Transform3D = segs["arm_claw"].global_transform * _grip_rel
			if not t.is_equal_approx(gripped.global_transform): gripped.global_transform = t
	# MP: whoever owns any segment claims the rest (a segment hinged to frozen copies would be locked)
	if Net.online() and not Net.is_server:
		var me := Props.my_id(); var mine := false
		for r in segs.values(): if r.owner_peer == me: mine = true
		if mine:
			for r in segs.values(): if r.owner_peer == 1: Props.claim_now(r)

## joint angles (deg) relative to the rest pose, claw state, what it holds — tests + my senses
func state() -> Dictionary:
	var out := {"claw_closed": claw_closed, "gripped": gripped.prop_id if gripped != null and is_instance_valid(gripped) else "",
		"finger_deg": snappedf(_f_ang, 0.1), "grip_point": [snappedf(grip_point().x, 0.001), snappedf(grip_point().y, 0.001), snappedf(grip_point().z, 0.001)]}
	var prev: Basis = global_basis.orthonormalized()
	for sg in SEGS:
		var p = segs[sg[0]]
		var rel: Basis = prev.inverse() * p.global_basis.orthonormalized()
		var e: Vector3 = rel.get_euler()
		out[sg[0]] = {"deg": snappedf(rad_to_deg(e.y if sg[2] == Vector3.UP else e.z), 0.1), "w": snappedf(p.angular_velocity.length(), 0.01),
			"drift_m": snappedf(p.global_position.distance_to(to_global(sg[1])), 0.0001), "sleeping": p.sleeping}
		prev = p.global_basis.orthonormalized()
	return out

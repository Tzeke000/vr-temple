extends SceneTree
# (handjoint-1102) what a Generic6DOF "hand joint" does under Godot's Jolt: one can held by a kinematic anchor at the hand,
# linear + angular springs (k = m ω², c = 2ζ m ω), force limit FMAX, torque limit FMAX × 0.12, gravity fed forward at the grip.
# The hand sweeps a circle (radius 0.3 m, SPEED m/s) while twisting (TWIST rad/s) → RESULT lag p50/max, angle error, height sag.
# env MASS (0.0936) FMAX (250) JF/AF (Hz, 10) JZ (1) SPEED (2) TWIST (3) SECS (6) HZ (90) NOFF=1 (no gravity feed-forward)
var r: RigidBody3D; var anc: RID; var j: RID
var n := 0; var hz := 90.0; var lags := []; var angs := []; var sag := []
var lp := Vector3(-0.05, 0, 0)
var motor := false; var sgn := 1.0
func env(k, d): return OS.get_environment(k) if OS.get_environment(k) != "" else d
func _initialize():
	motor = env("MOTOR", "") != ""; sgn = float(env("SGN", "1"))
	hz = float(env("HZ", "90")); Engine.physics_ticks_per_second = int(hz)
	r = RigidBody3D.new(); var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = Vector3(0.1, 0.12, 0.1)
	cs.shape = sh; r.add_child(cs); r.mass = float(env("MASS", "0.0936")); r.can_sleep = false
	r.position = Vector3(0, 1, 0) - lp; root.add_child(r)
	physics_frame.connect(_tick)
func hand_at(t: float) -> Transform3D:
	var sp := float(env("SPEED", "2")); var a := t * sp / 0.3
	return Transform3D(Basis(Vector3.UP, t * float(env("TWIST", "3"))), Vector3(0.3 * cos(a) - 0.3, 1.0, 0.3 * sin(a)))
func rv(bs: Basis) -> Vector3:
	var q := bs.get_rotation_quaternion()
	if q.w < 0.0: q = -q
	var v := Vector3(q.x, q.y, q.z); var l := v.length()
	return Vector3.ZERO if l < 1e-7 else v / l * (2.0 * atan2(l, q.w))
func _tick():
	n += 1
	var ps := PhysicsServer3D; var t := n / hz
	var want := hand_at(t)
	if n == 1:
		anc = ps.body_create(); ps.body_set_mode(anc, PhysicsServer3D.BODY_MODE_KINEMATIC)
		ps.body_set_space(anc, r.get_world_3d().space); ps.body_set_collision_layer(anc, 0); ps.body_set_collision_mask(anc, 0)
		ps.body_set_state(anc, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(r.global_basis, r.global_transform * lp))
		j = ps.joint_create(); ps.joint_make_generic_6dof(j, anc, Transform3D(), r.get_rid(), Transform3D(Basis(), lp))
		var m := r.mass; var st := ps.body_get_direct_state(r.get_rid())
		var I: Basis = st.inverse_inertia_tensor.inverse(); var Ia := (I.x.x + I.y.y + I.z.z) / 3.0
		var w := TAU * float(env("JF", "10")); var wa := TAU * float(env("AF", "10")); var z := float(env("JZ", "1"))
		var fmax := float(env("FMAX", "250"))
		for ax in [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]:
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, false)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, false)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_SPRING, not motor)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_SPRING, not motor)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_MOTOR, motor)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_MOTOR, motor)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_STIFFNESS, m * w * w)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_DAMPING, 2.0 * z * m * w)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_STIFFNESS, Ia * wa * wa)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_DAMPING, 2.0 * z * Ia * wa)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_MOTOR_FORCE_LIMIT, fmax)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_FORCE_LIMIT, fmax * 0.12)
	var aim := Transform3D(want.basis, want.origin)
	if env("LEAD", "") != "" and n > 1:              # the anchor ends the step where the hand will be NEXT tick (springs act on
		var pw := hand_at((n - 1) / hz)              # the start-of-step error ⇒ without a lead the thing trails one tick)
		aim = Transform3D((want.basis * pw.basis.inverse()) * want.basis, want.origin + (want.origin - pw.origin))
	ps.body_set_state(anc, PhysicsServer3D.BODY_STATE_TRANSFORM, aim)
	if motor:                                      # velocity motors: relative velocity = error × gain (anchor frame), force-limited
		var G := float(env("G", "30")); var GA := float(env("GA", "24"))
		var grip: Vector3 = r.global_transform * lp
		var e: Vector3 = want.basis.inverse() * (want.origin - grip) * G * sgn
		var we: Vector3 = -(r.global_basis.orthonormalized().inverse() * rv(want.basis.orthonormalized() * r.global_basis.orthonormalized().inverse())) * GA   # angular motors: body B's frame, negated (jolt_generic_6dof_joint_3d.cpp)
		for ax in 3:
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_MOTOR_TARGET_VELOCITY, e[ax])
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_TARGET_VELOCITY, we[ax])
	elif env("NOFF", "") == "":
		var g: Vector3 = ps.body_get_direct_state(r.get_rid()).total_gravity
		r.apply_force(-r.mass * g, r.global_basis * lp)
	if n > 60:
		var grip: Vector3 = r.global_transform * lp
		lags.append(grip.distance_to(want.origin)); sag.append(want.origin.y - grip.y)
		angs.append(rad_to_deg((want.basis.orthonormalized() * r.global_basis.orthonormalized().inverse()).get_rotation_quaternion().get_angle()))
	if n == 61 and env("VTRACE", "") != "":
		print("RESULT anchor v %s (want ≈ %.2f m/s)" % [ps.body_get_state(anc, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY), float(env("SPEED", "2"))])
	if n > float(env("SECS", "6")) * hz:
		var mean := func(a): var s := 0.0; for x in a: s += x
		lags.sort(); angs.sort()
		var ms := 0.0; for x in sag: ms += x
		print("RESULT m=%s fmax=%s speed=%s lag p50 %.1f max %.1f mm  ang p50 %.1f max %.1f deg  mean sag %.1f mm" % [env("MASS","0.0936"), env("FMAX","250"), env("SPEED","2"), lags[lags.size()/2]*1000, lags[-1]*1000, angs[angs.size()/2], angs[-1], ms / sag.size() * 1000])
		quit()

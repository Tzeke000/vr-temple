extends SceneTree
# (handjoint-1102) SWING: one box held by the old explicit law (default) or JOINT=game, the hand at rest then −z at SPEED m/s;
# RESULT = the box speed when the hand has moved 0.4 s, and the grip gap then. env MASS (8.9) BOX (0.42) LP (0.24, grip off-centre in −x) FMAX (204)
# (bug pass 7) two HELD 32-gon cans (prop.gd cyl_shape + _small_margin + the _hold_step law incl. wrist torque), both
# grips driven to the SAME point (xr_hold H2: two hands pushed into each other) — penetration every tick via collide_shape.
# env TILT (deg, each can rolled away from the other about z; default 12), SECS, HZ (72), FMAX (250), SEED, TRACE=1 (spike ticks),
#   LG/AG (hold gain ×), VG=com, MARGIN, LOCKROT=1, CONSTF=<N> (constant squeeze), NOTORQ=1, MASS. Run with the GAME's Jolt
#   JOINT=game (handjoint-1102): prop.gd's hand joint exactly (see ghold). JOINT=spring|motor (the design probes): the hold as a Generic6DOF joint to a kinematic anchor at the hand — springs (k = m ω²,
#   JF/AF Hz, JZ ζ; uncapped under Jolt) or force-limited VELOCITY MOTORS (v = err × G 30, ω = err × GA 24 — the game's law).
#   settings (slop 0.002, speculative 0.005 — `vr.sh probe` uses Jolt defaults!). Measured 10-28 (4 seeds, tilt 0, >5 mm of 2980
#   ticks): base 133 · LOCKROT 0 (max 2.0 mm) · CONSTF=2 0 · CONSTF=20 225 (max 236 mm) · NOTORQ 9 · LG/AG 0.25, VG=com,
#   MARGIN 0.5 mm, velocity_steps 20, position_steps 8, baumgarte 0.05 ≈ base · 288 Hz 0.7 % ⇒ known_flakes xr/hold H2.
var a: RigidBody3D; var b: RigidBody3D
var n := 0; var hz := 72.0; var pens := []; var secs := 12.0
var ga := Vector3(-0.0515, 0, 0); var gb := Vector3(0.0515, 0, 0)    # grip = the can's outer side (palm there)
var qa := Basis(); var qb := Basis()
var fmax := 250.0
var anc := {}; var jnt := {}                   # JOINT=spring|motor: kinematic anchor + Generic6DOF joint per can (the hand joint)
const R := 0.0515; const H := 0.119
func prism() -> Shape3D:
	var pts := PackedVector3Array()
	for i in 32:
		var an := TAU * (i + 0.5) / 32
		var rv := R / cos(PI / 32) * 0.5 + R * 0.5
		pts.append(Vector3(cos(an) * rv, H * 0.5, sin(an) * rv)); pts.append(Vector3(cos(an) * rv, -H * 0.5, sin(an) * rv))
	var sh := ConvexPolygonShape3D.new(); sh.points = pts; sh.margin = float(env("MARGIN", str(clamp(min(R * 2, H) * 0.05, 0.0005, 0.01))))
	return sh
func mk(x: float, bas: Basis) -> RigidBody3D:
	var r := RigidBody3D.new(); var cs := CollisionShape3D.new(); cs.shape = prism(); r.add_child(cs)
	r.mass = float(env("MASS", "0.0936")); r.can_sleep = false; r.contact_monitor = true; r.max_contacts_reported = 8; r.continuous_cd = true
	var pm := PhysicsMaterial.new(); pm.friction = float(env("FRIC", "0.4")); pm.bounce = float(env("BOUNCE", "0.05")); r.physics_material_override = pm
	r.transform = Transform3D(bas, Vector3(x, 1, 0))
	if env("LOCKROT", "") != "": r.axis_lock_angular_x = true; r.axis_lock_angular_y = true; r.axis_lock_angular_z = true
	root.add_child(r); return r
func env(k, d): return OS.get_environment(k) if OS.get_environment(k) != "" else d
func _initialize():
	Engine.physics_ticks_per_second = 90; hz = 90.0; fmax = float(env("FMAX", "204"))
	var r := RigidBody3D.new(); var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); var b := float(env("BOX", "0.42"))
	sh.size = Vector3(b, b, b); cs.shape = sh; r.add_child(cs); r.mass = float(env("MASS", "8.9")); r.can_sleep = false
	r.position = Vector3(0, 1, 0); root.add_child(r); a = r
	ga = Vector3(-float(env("LP", "0.24")), 0, 0)
	physics_frame.connect(_swing)
var vmax := 0.0
func _swing():
	n += 1
	var t := n / hz; var sp := float(env("SPEED", "3.5"))
	var z := -sp * maxf(t - 0.3, 0.0)
	var want := Transform3D(Basis(), Vector3(0, 1, z))
	hold(a, ga, want, 1.0 / hz)
	if t > 0.7:
		print("RESULT mode=%s m=%s v %.2f m/s (hand %.2f)  gap %.3f m  tilt %.1f deg" % [env("JOINT", "old"), env("MASS","8.9"), a.linear_velocity.length(), sp, (a.global_transform * ga).distance_to(want * ga), rad_to_deg(a.global_basis.y.angle_to(Vector3.UP))])
		quit()
func rotvec(bs: Basis) -> Vector3:
	var q := bs.get_rotation_quaternion()
	if q.w < 0.0: q = -q
	var s := Vector3(q.x, q.y, q.z); var sl := s.length()
	if sl < 1e-7: return Vector3.ZERO
	return s / sl * (2.0 * atan2(sl, q.w))
func hold(r: RigidBody3D, lp: Vector3, want: Transform3D, dt: float):
	if env("JOINT", "") == "game": return ghold(r, lp, want, dt)
	if env("JOINT", "") != "": return jhold(r, lp, want, dt)
	var st := PhysicsServer3D.body_get_direct_state(r.get_rid())
	var grav: Vector3 = st.total_gravity
	var grip_now: Vector3 = r.global_transform * lp; var grip_want: Vector3 = want * lp
	var com: Vector3 = r.global_position + st.center_of_mass
	var err := grip_want - grip_now
	var vg := r.linear_velocity + (r.angular_velocity.cross(grip_now - com) if env("VG", "") != "com" else Vector3.ZERO)
	var f := r.mass * ((err * 30.0 - vg) / dt * float(env("LG", "1")) - grav)
	if env("CONSTF", "") != "": f = r.mass * (-grav) + err.normalized() * float(env("CONSTF", "0"))
	r.apply_central_force(f.limit_length(fmax))
	var werr := rotvec(want.basis.orthonormalized() * r.global_basis.orthonormalized().inverse())
	var alpha := (werr * 24.0 - r.angular_velocity) / dt * float(env("AG", "1"))
	var tau: Vector3 = st.inverse_inertia_tensor.inverse() * alpha
	var tau_g := (com - grip_now).cross(r.mass * grav)
	if env("NOTORQ", "") == "": r.apply_torque((tau - tau_g).limit_length(fmax * 0.12) + tau_g)
## the hold as a SOLVER joint: anchor (kinematic, no collision) at the hand's grip pose, 6DOF springs to it, force-limited
func jhold(r: RigidBody3D, lp: Vector3, want: Transform3D, dt: float):
	var ps := PhysicsServer3D; var motor: bool = env("JOINT", "") == "motor"
	var gw := Transform3D(want.basis, want * lp)
	if not anc.has(r):
		var b := ps.body_create(); ps.body_set_mode(b, PhysicsServer3D.BODY_MODE_KINEMATIC)
		ps.body_set_space(b, r.get_world_3d().space); ps.body_set_collision_layer(b, 0); ps.body_set_collision_mask(b, 0)
		ps.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(r.global_basis, r.global_transform * lp))
		var j := ps.joint_create()
		ps.joint_make_generic_6dof(j, b, Transform3D(), r.get_rid(), Transform3D(Basis(), lp))
		var m := r.mass; var st := ps.body_get_direct_state(r.get_rid())
		var I: Basis = st.inverse_inertia_tensor.inverse(); var Ia := (I.x.x + I.y.y + I.z.z) / 3.0
		var w := TAU * float(env("JF", "10")); var wa := TAU * float(env("AF", "10")); var z := float(env("JZ", "1"))
		for ax in [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]:
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, false)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, false)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_SPRING, not motor)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_SPRING, not motor and env("NOANG", "") == "")
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_MOTOR, motor)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_MOTOR, motor)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_STIFFNESS, m * w * w)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_DAMPING, 2.0 * z * m * w)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_STIFFNESS, Ia * wa * wa)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_DAMPING, 2.0 * z * Ia * wa)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_MOTOR_FORCE_LIMIT, fmax)
			ps.generic_6dof_joint_set_param(j, ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_FORCE_LIMIT, fmax * 0.12)
		anc[r] = b; jnt[r] = j
		if env("JTRACE", "") != "": print("RESULT joint m=%.4f k=%.1f Ia=%.6f ka=%.4f" % [m, m * w * w, Ia, Ia * wa * wa])
	ps.body_set_state(anc[r], PhysicsServer3D.BODY_STATE_TRANSFORM, gw)
	if motor:                                         # velocity motors (force-limited): v = grip error × G in the anchor's frame,
		var e: Vector3 = gw.basis.inverse() * (gw.origin - r.global_transform * lp) * float(env("G", "30"))   # ω in the can's, negated
		var we: Vector3 = -(r.global_basis.orthonormalized().inverse() * rotvec(want.basis.orthonormalized() * r.global_basis.orthonormalized().inverse())) * float(env("GA", "24"))
		for ax in 3:
			ps.generic_6dof_joint_set_param(jnt[r], ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_MOTOR_TARGET_VELOCITY, e[ax])
			ps.generic_6dof_joint_set_param(jnt[r], ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_TARGET_VELOCITY, we[ax])
	elif env("NOFF", "") == "":                         # gravity feed-forward AT THE GRIP (the hand lifts there; the wrist fights the droop)
		var st2 := ps.body_get_direct_state(r.get_rid())
		r.apply_force(-r.mass * st2.total_gravity, r.global_transform * lp - r.global_position)
## JOINT=game: prop.gd's _hj_step line for line (15 Hz ζ 1 springs, one-tick lead, lift at the grip + wrist feed-forward,
## Strength cap by scaling this tick's spring gains) — the numbers that go in the main→branch table
var gs := {}                                         # r -> [aim, set, scale]
func ghold(r: RigidBody3D, lp: Vector3, want: Transform3D, dt: float):
	var ps := PhysicsServer3D; var st := ps.body_get_direct_state(r.get_rid())
	var grip_now: Vector3 = r.global_transform * lp
	var com: Vector3 = r.global_position + st.center_of_mass; var grav: Vector3 = st.total_gravity
	var bi := r.global_basis.orthonormalized(); var cl: Vector3 = bi.inverse() * (com - r.global_position)
	var aim := Transform3D(want.basis.orthonormalized(), want * cl)          # the joint at my CENTRE OF MASS (prop.gd)
	if not anc.has(r):
		var here := Transform3D(r.global_basis.orthonormalized(), com)
		var b := ps.body_create(); ps.body_set_mode(b, PhysicsServer3D.BODY_MODE_KINEMATIC)
		ps.body_set_collision_layer(b, 0); ps.body_set_collision_mask(b, 0)
		ps.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, here); ps.body_set_space(b, r.get_world_3d().space)
		var j := ps.joint_create(); ps.joint_make_generic_6dof(j, b, Transform3D(), r.get_rid(), Transform3D(Basis(), cl))
		for ax in [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]:
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, false)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, false)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_SPRING, true)
			ps.generic_6dof_joint_set_flag(j, ax, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_SPRING, true)
		anc[r] = b; jnt[r] = j; gs[r] = [aim, here, Vector2(-1, -1)]
	var hz := float(env("JF", "15")); var w := TAU * hz; var m := r.mass; var tmax := fmax * 0.12
	var g: Array = gs[r]
	var lead := Transform3D((aim.basis * g[0].basis.inverse()).orthonormalized() * aim.basis, aim.origin + (aim.origin - g[0].origin))
	var from: Transform3D = g[1]; g[0] = aim; g[1] = lead
	ps.body_set_state(anc[r], PhysicsServer3D.BODY_STATE_TRANSFORM, lead)
	var a_imp := 2.0 * w * dt + w * w * dt * dt                              # Jolt's implicit spring delivers explicit ÷ (1 + a)
	var f_s := m * (w * w * (from.origin - com) + 2.0 * w * ((lead.origin - from.origin) / dt - r.linear_velocity)) / (1.0 + a_imp)
	var ff := -m * grav; var f_want := f_s + ff
	var s_f := minf(1.0, fmax / maxf(f_want.length(), 1e-6))
	var il: Basis = bi.inverse() * st.inverse_inertia_tensor.inverse() * bi
	var ia := Vector3(maxf(il.x.x, 1e-7), maxf(il.y.y, 1e-7), maxf(il.z.z, 1e-7))
	var werr := rotvec(from.basis * bi.inverse()); var w_anc := rotvec(lead.basis * from.basis.inverse()) / dt
	var tau_s := bi * (ia * (bi.inverse() * (w * w * werr + 2.0 * w * (w_anc - r.angular_velocity)))) / (1.0 + a_imp)
	var tau_g := (com - grip_now).cross(m * grav) * s_f                   # gravity about the grip (droop) — the wrist fights it
	var s_t := minf(1.0, tmax / maxf((tau_s - tau_g).length(), 1e-6))
	var sc := Vector2(s_f / (1.0 + a_imp * (1.0 - s_f)), s_t / (1.0 + a_imp * (1.0 - s_t)))
	if g[2].x < 0.0 or absf(sc.x - g[2].x) > 0.01 * maxf(g[2].x, 0.01) or absf(sc.y - g[2].y) > 0.01 * maxf(g[2].y, 0.01):
		g[2] = sc
		for ax in [Vector3.AXIS_X, Vector3.AXIS_Y, Vector3.AXIS_Z]:
			ps.generic_6dof_joint_set_param(jnt[r], ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_STIFFNESS, sc.x * m * w * w)
			ps.generic_6dof_joint_set_param(jnt[r], ax, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_DAMPING, sc.x * 2.0 * m * w)
			ps.generic_6dof_joint_set_param(jnt[r], ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_STIFFNESS, sc.y * ia[ax] * w * w)
			ps.generic_6dof_joint_set_param(jnt[r], ax, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_DAMPING, sc.y * 2.0 * ia[ax] * w)
	r.apply_central_force(ff * s_f); r.apply_torque(tau_g - tau_g * s_t)
func pen() -> float:
	var space := a.get_world_3d().direct_space_state
	var cs: CollisionShape3D = a.get_child(0)
	var q := PhysicsShapeQueryParameters3D.new(); q.shape = cs.shape; q.transform = cs.global_transform
	q.exclude = [a.get_rid()]
	var pts := space.collide_shape(q, 16); var w := 0.0
	for k in range(0, pts.size() - 1, 2): w = max(w, (pts[k] as Vector3).distance_to(pts[k + 1]))
	return w
func _tick():
	n += 1
	var dt := 1.0 / hz
	var hand := Vector3(0, 1, 0)                      # both hands at the same point (from t = 0.3 s)
	var f := clampf((n - 20) / 30.0, 0.0, 1.0)
	var wa := Transform3D(qa, Vector3(-0.16, 1, 0).lerp(hand, f) - qa * ga)
	var wb := Transform3D(qb, Vector3(0.16, 1, 0).lerp(hand, f) - qb * gb)
	hold(a, ga, wa, dt); hold(b, gb, wb, dt)
	if n > 120:
		var pp := pen(); pens.append(pp)
		if env("TRACE", "") != "" and (pp > 0.005 or (pens.size() > 1 and pens[-2] > 0.005)):
			print("RESULT tr n=%d pen %.1f mm  d=%.4f va=%s vb=%s wa=%s ca=%d" % [n, pp*1000, a.global_position.distance_to(b.global_position), a.linear_velocity, b.linear_velocity, a.angular_velocity, PhysicsServer3D.body_get_direct_state(a.get_rid()).get_contact_count()])
	if env("NOTORQ", "") != "": pass
	if n > secs * hz:
		pens.sort(); var c5 := 0; var c10 := 0
		for p in pens: c5 += int(p > 0.005); c10 += int(p > 0.010)
		print("RESULT tilt=%s seed=%s n=%d >5mm %d >10mm %d p50 %.1f p99 %.1f max %.1f mm  centres %.3f" % [env("TILT","12"), env("SEED","1"), pens.size(), c5, c10, pens[pens.size()/2]*1000, pens[int(pens.size()*0.99)]*1000, pens[-1]*1000, a.global_position.distance_to(b.global_position)])
		quit()

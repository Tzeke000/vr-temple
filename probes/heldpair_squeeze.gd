extends SceneTree
# (bug pass 7) two HELD 32-gon cans (prop.gd cyl_shape + _small_margin + the _hold_step law incl. wrist torque), both
# grips driven to the SAME point (xr_hold H2: two hands pushed into each other) — penetration every tick via collide_shape.
# env TILT (deg, each can rolled away from the other about z; default 12), SECS, HZ (72), FMAX (250), SEED, TRACE=1 (spike ticks),
#   LG/AG (hold gain ×), VG=com, MARGIN, LOCKROT=1, CONSTF=<N> (constant squeeze), NOTORQ=1, MASS. Run with the GAME's Jolt
#   settings (slop 0.002, speculative 0.005 — `vr.sh probe` uses Jolt defaults!). Measured 10-28 (4 seeds, tilt 0, >5 mm of 2980
#   ticks): base 133 · LOCKROT 0 (max 2.0 mm) · CONSTF=2 0 · CONSTF=20 225 (max 236 mm) · NOTORQ 9 · LG/AG 0.25, VG=com,
#   MARGIN 0.5 mm, velocity_steps 20, position_steps 8, baumgarte 0.05 ≈ base · 288 Hz 0.7 % ⇒ known_flakes xr/hold H2.
var a: RigidBody3D; var b: RigidBody3D
var n := 0; var hz := 72.0; var pens := []; var secs := 12.0
var ga := Vector3(-0.0515, 0, 0); var gb := Vector3(0.0515, 0, 0)    # grip = the can's outer side (palm there)
var qa := Basis(); var qb := Basis()
var fmax := 250.0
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
	hz = float(env("HZ", "72")); secs = float(env("SECS", "12")); fmax = float(env("FMAX", "250"))
	Engine.physics_ticks_per_second = int(hz)
	seed(int(env("SEED", "1")))
	var t := deg_to_rad(float(env("TILT", "12")))
	var j := deg_to_rad(float(env("JIT", "4")))
	qa = Basis(Vector3(0, 0, 1), t + randf_range(-j, j)) * Basis(Vector3(1, 0, 0), randf_range(-j, j))
	qb = Basis(Vector3(0, 0, 1), -t + randf_range(-j, j)) * Basis(Vector3(1, 0, 0), randf_range(-j, j))
	a = mk(-0.16, qa); b = mk(0.16, qb)
	physics_frame.connect(_tick)
func rotvec(bs: Basis) -> Vector3:
	var q := bs.get_rotation_quaternion()
	if q.w < 0.0: q = -q
	var s := Vector3(q.x, q.y, q.z); var sl := s.length()
	if sl < 1e-7: return Vector3.ZERO
	return s / sl * (2.0 * atan2(sl, q.w))
func hold(r: RigidBody3D, lp: Vector3, want: Transform3D, dt: float):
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

extends SceneTree
# (bug pass 2 #1) Jolt CYLINDER vs CYLINDER side contact under a sustained push — run: vr.sh probe probes/cyl_contact.gd
# two "held" 10.3 cm cans driven by prop.gd's deadbeat hold law toward targets that close at 0.84 m/s (then overlap 6.6 cm).
# env SHAPE=cyl|hull|box|sphere (SHAPEB = the second body's), CONST=<N> constant push instead, STATIC=1 second body static,
# FMAX, YROT/XROT, CT=1 contact dump. Measured 10-27: cyl–cyl 9.6 cm deep (even CONST=1: 8.5 cm), hull–hull 2.9 mm,
# hull vs static cyl 2.4 mm, dynamic cyl vs static cyl 3.5 cm, box/sphere partners 0 ⇒ prop cylinders are 32-gon hulls.
var a: RigidBody3D; var b: RigidBody3D
var ta := Vector3(-0.3, 1, 0); var tb := Vector3(0.3, 1, 0)
var pa := Vector3.ZERO; var pb := Vector3.ZERO
var n := 0
var ccd := true
var cut := 0.0
func mk(x: float) -> RigidBody3D:
	var r := RigidBody3D.new(); var cs := CollisionShape3D.new(); var c: Shape3D
	var k := OS.get_environment("SHAPE")
	if x > 0 and OS.get_environment("SHAPEB") != "": k = OS.get_environment("SHAPEB")
	if k == "box": c = BoxShape3D.new(); (c as BoxShape3D).size = Vector3(0.103, 0.119, 0.103)
	elif k == "sphere": c = SphereShape3D.new(); (c as SphereShape3D).radius = 0.0515
	elif k == "hull":
		var pts := PackedVector3Array()
		for i in 24:
			var an := TAU * i / 24.0
			pts.append(Vector3(cos(an) * 0.0515, 0.0595, sin(an) * 0.0515)); pts.append(Vector3(cos(an) * 0.0515, -0.0595, sin(an) * 0.0515))
		c = ConvexPolygonShape3D.new(); (c as ConvexPolygonShape3D).points = pts
	else: c = CylinderShape3D.new(); (c as CylinderShape3D).radius = 0.0515; (c as CylinderShape3D).height = 0.119
	cs.shape = c; r.add_child(cs)
	if OS.get_environment("MARGIN") != "": c.margin = float(OS.get_environment("MARGIN"))
	r.mass = 0.0936; r.gravity_scale = 0.0; r.can_sleep = false; r.contact_monitor = true; r.max_contacts_reported = 8; r.continuous_cd = ccd
	if OS.get_environment("YROT") != "": r.rotation.y = deg_to_rad(float(OS.get_environment("YROT")))
	if OS.get_environment("XROT") != "": r.rotation.x = deg_to_rad(float(OS.get_environment("XROT")))
	r.position = Vector3(x, 1, 0); root.add_child(r); return r
func _initialize():
	ccd = OS.get_environment("CCD") != "0"
	cut = float(OS.get_environment("CUT")) if OS.get_environment("CUT") != "" else 0.0
	a = mk(-0.3); b = mk(0.3)
	if OS.get_environment("STATIC") != "": b.freeze = true; b.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC; b.position.x = 0.06
	pa = ta; pb = tb
	physics_frame.connect(_tick)
func pen() -> float:
	var d := a.global_position - b.global_position
	if absf(d.y) >= 0.119: return 0.0
	return maxf(0.0, 0.103 - Vector2(d.x, d.z).length())
func hold(r: RigidBody3D, t: Vector3, tp: Vector3, dt: float):
	var tv := (t - tp) / dt
	var err := t - r.global_position
	var f := r.mass * ((tv + err * 30.0 - r.linear_velocity) / dt)
	if OS.get_environment("CONST") != "": f = Vector3(signf(err.x) * float(OS.get_environment("CONST")), 0, 0)
	r.apply_central_force(f.limit_length(float(OS.get_environment("FMAX")) if OS.get_environment("FMAX") != "" else 200.0))
func _tick():
	n += 1
	var dt := 1.0 / 90.0
	var pta := ta; var ptb := tb
	if n > 10 and ta.x < 0.033: ta.x = minf(0.033, ta.x + 0.42 * dt); tb.x = maxf(-0.033, tb.x - 0.42 * dt)
	hold(a, ta, pta, dt); hold(b, tb, ptb, dt)
	if OS.get_environment("VERB") != "" and n % 5 == 0: print("  va=%s vb=%s cc=%d" % [a.linear_velocity, b.linear_velocity, a.get_contact_count()])
	if OS.get_environment("CT") != "" and n % 2 == 0 and n > 56 and n < 80:
		var st := PhysicsServer3D.body_get_direct_state(a.get_rid())
		for k in st.get_contact_count(): print("   ct n=%s imp=%s pos=%s" % [st.get_contact_local_normal(k), st.get_contact_impulse(k), st.get_contact_local_position(k)])
	if n % 5 == 0: print("n=%d pen=%.4f a=%s b=%s" % [n, pen(), a.global_position, b.global_position])
	if n > 150: quit()

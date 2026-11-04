extends SceneTree
# (bugpass-1104) S7b: a YAWED dinner plate keeps rocking on the table (sinks 2–4.5 mm, the low point hops rim to rim) while
# an un-yawed one rests at 0.0 mm (bugpass-1101 probes/s7b_settle.py, in game). Bare Jolt, the game's [physics]:
#   GAME_PHYS=1 vr.sh probe probes/s7b_yaw.gd
# The plate as plate_sink.gd builds it (the game's 33 CoACD pieces, margin 2 mm, 0.55 kg) set down at YAW (deg) on a box
# top; prints per sample: the lowest collider point under the top, the tilt of its up axis, |ω|, sleeping.
# env: YAWS="0,30,60" · HULLS · MARGIN · TMARGIN · DROP (0.05) · SECS (10) · ONLY=i,j · TYAW (deg: turn the TABLE instead)
#      MERGE=i,j,… (those pieces → ONE convex hull of their points)
var pts_all := []
func env(k, d): return OS.get_environment(k) if OS.get_environment(k) != "" else d
func _init() -> void:
	for ys in str(env("YAWS", "0,30,60")).split(","):
		await one(float(ys))
	quit()
func one(yaw: float) -> void:
	var table := StaticBody3D.new(); var tcs := CollisionShape3D.new(); var tb := BoxShape3D.new(); tb.size = Vector3(1.4, 0.08, 0.8)
	tb.margin = float(env("TMARGIN", "0.04")); tcs.shape = tb; table.add_child(tcs); table.position = Vector3(0, 0.72, 0)
	table.rotation.y = deg_to_rad(float(env("TYAW", "0"))); root.add_child(table)
	var j = JSON.parse_string(FileAccess.get_file_as_string(env("HULLS", "/data/projects/vr_iris/project/props/dinner_plate/dinner_plate.glb.hulls.json")))
	var hulls: Array = j.meshes.values()[0].hulls
	var only := []
	for s in str(env("ONLY", "")).split(",", false): only.append(int(s))
	var plate := RigidBody3D.new(); plate.mass = 0.55; plate.continuous_cd = true
	var pm := PhysicsMaterial.new(); pm.friction = 0.6; pm.bounce = 0.1; plate.physics_material_override = pm
	pts_all = []
	var merge := []
	for s in str(env("MERGE", "")).split(",", false): merge.append(int(s))
	var groups := []
	var merged := PackedVector3Array()
	for i in hulls.size():
		if not only.is_empty() and not i in only: continue
		var h: Array = hulls[i]; var pv := PackedVector3Array()
		for k in range(0, h.size(), 3): pv.append(Vector3(h[k], h[k + 1], h[k + 2]))
		if i in merge: merged.append_array(pv)
		else: groups.append([pv, str(i)])
	if merged.size() > 0: groups.append([merged, "M"])
	for gg in groups:
		var pv: PackedVector3Array = gg[0]
		var sh := ConvexPolygonShape3D.new(); sh.points = pv; sh.margin = float(env("MARGIN", "0.002"))
		var cs := CollisionShape3D.new(); cs.shape = sh; plate.add_child(cs); pts_all.append([cs, pv, gg[1]])
	plate.contact_monitor = true; plate.max_contacts_reported = 64
	plate.position = Vector3(0, 0.76 + float(env("DROP", "0.05")), 0)
	plate.rotation.y = deg_to_rad(yaw)
	root.add_child(plate)
	var t := 0.0; var marks := [1.0, 2.5, 5.0, 10.0]; var out := []
	var tail_lo := INF; var tail_hi := -INF
	var secs := float(env("SECS", "10"))
	while t < secs:
		await physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if t > 3.0: var d := low(); tail_lo = minf(tail_lo, d); tail_hi = maxf(tail_hi, d)
		if not marks.is_empty() and t >= marks[0]:
			marks.pop_front()
			out.append("%.1fs %+.1fmm tilt %.2f° ω %.3f%s" % [t, (low() - 0.76) * 1000.0, rad_to_deg(plate.global_transform.basis.y.angle_to(Vector3.UP)), plate.angular_velocity.length(), " zz" if plate.sleeping else ""])
	if env("DUMP", "") == "1":
		var st := PhysicsServer3D.body_get_direct_state(plate.get_rid())
		var idx := []
		for e in pts_all: idx.append(e[2])
		for c in st.get_contact_count():
			var lp := plate.global_transform.affine_inverse() * st.get_contact_local_position(c)
			print("   contact piece %s at r %.3f (x %+.3f z %+.3f) y %+.4f impulse %.4f" % [idx[st.get_contact_local_shape(c)], Vector2(lp.x, lp.z).length(), lp.x, lp.z, lp.y, st.get_contact_impulse(c).length()])
	print("YAW %3.0f° (table %s°): %s | after 3 s low %+.1f…%+.1f mm" % [yaw, env("TYAW", "0"), " · ".join(out), (tail_lo - 0.76) * 1000.0, (tail_hi - 0.76) * 1000.0])
	plate.queue_free(); table.queue_free()
	await physics_frame
func low() -> float:
	var lo := INF
	for e in pts_all:
		var xf: Transform3D = (e[0] as Node3D).global_transform
		for q in e[1]: lo = minf(lo, (xf * q).y)
	return lo

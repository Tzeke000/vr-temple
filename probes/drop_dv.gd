extends SceneTree
# (bugpass-1104) a compound prop dropped DROP m onto a box top: the per-tick velocity change at impact (what impacts.gd
# judges breakage on), with Jolt contact reports OFF (manifold reduction on) vs ON (off).   GAME_PHYS=1 vr.sh probe …
# env: HULLS (default the pint glass) · DROP (0.4) · MASS (0.25) · BOUNCE · FRICTION
func env(k, d): return OS.get_environment(k) if OS.get_environment(k) != "" else d
func _init() -> void:
	for rep in [0, 8]:
		for yaw in [0.0, 30.0, 60.0]:
			await one(rep, yaw)
	quit()
func one(rep: int, yaw: float) -> void:
	var table := StaticBody3D.new(); var tcs := CollisionShape3D.new(); var tb := BoxShape3D.new(); tb.size = Vector3(1.4, 0.08, 0.8)
	tcs.shape = tb; table.add_child(tcs); table.position = Vector3(0, 0.72, 0); root.add_child(table)
	var j = JSON.parse_string(FileAccess.get_file_as_string(env("HULLS", "/data/projects/vr_iris/project/props/pint_glass/pint_glass.glb.hulls.json")))
	var b := RigidBody3D.new(); b.mass = float(env("MASS", "0.25")); b.continuous_cd = true; b.max_contacts_reported = rep
	var pm := PhysicsMaterial.new(); pm.friction = float(env("FRICTION", "0.6")); pm.bounce = float(env("BOUNCE", "0.1")); b.physics_material_override = pm
	var lo := INF
	for m in j.meshes.values():
		for h in m.hulls:
			var pv := PackedVector3Array()
			for k in range(0, h.size(), 3): pv.append(Vector3(h[k], h[k + 1], h[k + 2])); lo = minf(lo, h[k + 1])
			var sh := ConvexPolygonShape3D.new(); sh.points = pv; sh.margin = 0.002
			var cs := CollisionShape3D.new(); cs.shape = sh; b.add_child(cs)
	b.position = Vector3(0, 0.76 - lo + float(env("DROP", "0.4")), 0); b.rotation.y = deg_to_rad(yaw)
	root.add_child(b)
	var pv := Vector3.ZERO; var worst := 0.0; var worst2 := 0.0; var ppv := Vector3.ZERO; var vmax := 0.0; var bounce_up := 0.0
	for i in 140:
		await physics_frame
		var v := b.linear_velocity
		worst = maxf(worst, (v - pv).length()); worst2 = maxf(worst2, (v - ppv).length()); vmax = maxf(vmax, -v.y); bounce_up = maxf(bounce_up, v.y)
		ppv = pv; pv = v
	print("reports %d yaw %2.0f: fell at %.2f m/s, worst Δv/tick %.2f, over 2 ticks %.2f, bounced up %.2f m/s, ω end %.3f" % [rep, yaw, vmax, worst, worst2, bounce_up, b.angular_velocity.length()])
	b.queue_free(); table.queue_free(); await physics_frame

extends RefCounted
## Z-FIGHT SPOTS PROBE (flicker3-1113, DK-116 — Zeke 11-12 23:09–23:11 in VR: "that little HOLOGRAM SIGN is INSIDE of [the
## panel] and it's GLITCHING — FLICKERING, almost SEIZURE-ISH" (Aurelion lobby, the divisions' plinths) + "the ground OF THE
## ELEVATOR" flickers while the car rides up). Driven from shot.gd (spot "zfight_spots"); graded by harness
## tools/zfight_spots_metric.py.
##   lore<i>_j<k>.png   the camera 1.3 m in front of division i's plinth lore sign, yawed k × ¼ px (the flicker_metric block-noise
##                      test) — a sign drawn coplanar with the plinth z-fights: its pixels flip between the two surfaces
##   lore<i>_m<k>.png   the same camera swayed k × 1.5 mm sideways (a VR head never holds still)
##   ride_f<k>.png      a camera riding INSIDE the express car (fixed in the car's own frame, eye 1.6 m, looking at the floor),
##                      one frame per rendered frame while the car cruises up; ride.jsonl = car y + time per frame. In the car's
##                      frame nothing on the floor should change: whatever does is drawn in WORLD space (or fights something).
## env: ZF_SPOTS (lore,ride) ZF_RIDE_FRAMES (48) ZF_PHASE (0.3 day)
static func run(host: Node, w: Node, cam: Camera3D, outdir: String) -> void:
	var tree := host.get_tree()
	var cy = w.get_node("City")
	var tw: Node3D = null
	for c in cy.get_children():
		if c.get_script() and str(c.get_script().resource_path).ends_with("stage_tower.gd"): tw = c
	if tw == null: print("ZFIGHT FAIL no stage tower"); return
	var big = cy.get("big")
	while big == null or not big.built:
		await tree.process_frame; big = cy.get("big")
	if w.daynight:
		w.daynight.set_phase(float(_env("ZF_PHASE", "0.3"))); w.daynight.set_process(false)
	w.player.velocity = Vector3.ZERO; w.player.set_physics_process(false)
	var anim := _animated(w)                       # holograms' scan lines etc. change on their own: hidden while measuring
	var spots: Array = Array(_env("ZF_SPOTS", "lore,ride").split(","))
	var f := FileAccess.open(outdir.path_join("ride.jsonl"), FileAccess.WRITE)
	var px_rad: float = deg_to_rad(cam.fov) / float(host.get_viewport().get_visible_rect().size.y)
	var L: float = tw.LOT; var zw: float = -L * 0.5 + 0.3; var pz: float = zw + 0.75; var y0: float = tw.LOBBY_Y
	if "lore" in spots:
		for i in mini(tw.divisions.size(), 2):
			var xc: float = tw.DIV_X[i]
			var sign_at: Vector3 = tw.to_global(Vector3(xc, y0 + 0.48, pz + 0.51))
			var eye: Vector3 = tw.to_global(Vector3(xc + 0.25, y0 + 1.25, pz + 0.51 + 1.3))
			w.player.global_position = eye - Vector3(0, 1.6, 0)
			cam.global_position = eye; cam.look_at(sign_at, Vector3.UP)
			for g in anim: (g as GeometryInstance3D).visible = false
			for k in 30: await tree.process_frame
			var base := cam.global_transform
			for k in 8:
				cam.global_transform = base; cam.rotate_object_local(Vector3.UP, px_rad * 0.25 * k)
				await tree.process_frame; await RenderingServer.frame_post_draw
				host.get_viewport().get_texture().get_image().save_png(outdir.path_join("lore%d_j%d.png" % [i, k]))
			for k in 8:
				cam.global_transform = base; cam.global_position += base.basis.x * 0.0015 * k
				await tree.process_frame; await RenderingServer.frame_post_draw
				host.get_viewport().get_texture().get_image().save_png(outdir.path_join("lore%d_m%d.png" % [i, k]))
			cam.global_transform = base
			for g in anim: (g as GeometryInstance3D).visible = true
	if "ride" in spots:
		var el = tw.elevator
		var car: Node3D = el.car
		var n := int(_env("ZF_RIDE_FRAMES", "48"))
		# the eye in the car's own frame: back by the glass, 1.6 m up, looking down at the floor toward the doors (−X)
		var local := Transform3D(Basis(), Vector3(1.2, 1.6, 0.6)).looking_at(Vector3(-0.6, 0.0, -0.2), Vector3.UP)
		w.player.global_position = car.global_position + Vector3(0, 0.05, 0)
		var cam_parent := cam.get_parent()
		cam.reparent(car, false); cam.transform = local      # riding WITH the car: never a tick behind it
		for k in 30: await tree.process_frame
		Lift.press("go1")
		var t0 := Time.get_ticks_msec(); var saved := 0; var started := false
		while saved < n and Time.get_ticks_msec() - t0 < 60000:
			w.player.global_position = car.global_position + Vector3(0, 0.05, 0)
			await tree.process_frame; await RenderingServer.frame_post_draw
			var v: float = float(el.car_v)
			if not started and absf(v) < 20.0: continue          # wait for the cruise (doors shut, ramp done)
			started = true
			host.get_viewport().get_texture().get_image().save_png(outdir.path_join("ride_f%d.png" % saved))
			f.store_line(JSON.stringify({"k": saved, "t": (Time.get_ticks_msec() - t0) / 1000.0, "car_y": float(el.car_y), "car_v": v}))
			saved += 1
		print("[zfight] ride: %d frames" % saved)
		cam.reparent(cam_parent, true)
	f.close()
	print("ZFIGHT DONE")

static func _animated(root: Node) -> Array:
	return load("res://tools/flicker_probe.gd")._animated(root)

static func _env(k: String, d: String) -> String:
	var v := OS.get_environment(k)
	return v if v != "" else d

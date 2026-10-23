extends Node
## Screenshot mode (dev): `VRIris.exe --xr-mode off -- --desktop --shot` with env SHOT_SPOTS / SHOT_DIR.
## world.gd adds this node when --shot is given (export templates can't override the main scene).
var w: Node
func _ready() -> void:
	var spots := OS.get_environment("SHOT_SPOTS").split(",") if OS.get_environment("SHOT_SPOTS") != "" else PackedStringArray(["temple", "playground", "mirror", "stage", "avatars", "gallery", "physics", "avatar_room", "avatar_room_out", "iris", "crystal"])
	await get_tree().process_frame
	var cam := Camera3D.new(); add_child(cam)
	cam.current = true; cam.fov = 70
	var outdir := OS.get_environment("SHOT_DIR")
	for spot in spots:
		match spot:
			"mirror":
				var m = w.get_node("Mirror")
				var n: Vector3 = m.global_transform.basis.z
				w.player.global_position = m._glass.global_position + n * 1.6 - Vector3(0, m._glass.global_position.y, 0)
				w.player._yaw = atan2(n.x, n.z); w.player._apply_look()          # face the glass
				m._on_panel("HIGH")                                               # turn it on for the picture
				cam.global_position = m._glass.global_position + n * 2.6 + Vector3(0, 0.2, 0) + m.global_transform.basis.x * 0.9
				cam.look_at(m._glass.global_position, Vector3.UP)
			"stage":
				w.set_stage(true, Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -13)))
				cam.global_position = Vector3(2.5, 2.2, -4.5); cam.look_at(Vector3(0, 1.8, -13), Vector3.UP)
			"playground":
				cam.global_position = Vector3(-3.6, 1.7, 10.4); cam.look_at(Vector3(-6.5, 0.7, 7.5), Vector3.UP)
			"physics":
				var pg = w.get_node("PhysicsPlayground")
				cam.global_position = pg.to_global(Vector3(0, 2.6, 6.5)); cam.look_at(pg.to_global(Vector3(0, 1.4, -1.5)), Vector3.UP)
			"avatar_room":
				var ar = w.get_node("AvatarRoom")
				cam.global_position = ar.to_global(Vector3(0, 2.0, 3.0)); cam.look_at(ar.to_global(Vector3(0, 1.2, -4.0)), Vector3.UP)
			"avatar_room_out":
				var ar2 = w.get_node("AvatarRoom")
				cam.global_position = ar2.to_global(Vector3(6.0, 3.0, 16.0)); cam.look_at(ar2.to_global(Vector3(0, 2.0, 2.0)), Vector3.UP)
			"iris":
				var me = Net._ensure_remote(950, "Iris"); me.set_look("iris_eye", 1.7)
				var hp := Vector3(1.5, 1.8, 6.0)
				var head := Transform3D(Basis.looking_at(Vector3(0, -0.15, 1).normalized(), Vector3.UP), hp)
				var lz := Vector3(0, 1, 0); var lx := Vector3(1, 0, 0)
				me.set_target(head, Transform3D(Basis(lx, lz.cross(lx), lz), hp + Vector3(-0.3, -0.45, 0.15)), Transform3D(Basis(lx, Vector3(0, 0, -1).cross(lx), Vector3(0, 0, -1)), hp + Vector3(0.38, 0.15, 0.3)))
				pass
				cam.global_position = hp + Vector3(0.2, 0.0, 2.4); cam.look_at(hp + Vector3(0, -0.15, 0), Vector3.UP)
			"crystal":
				cam.global_position = Vector3(2.6, 2.4, 5.0); cam.look_at(Vector3(0, 2.6, 0), Vector3.UP)
			"night":
				w.daynight.set_phase(0.74)
				cam.global_position = Vector3(6.0, 2.6, 12.0); cam.look_at(Vector3(0, 2.4, 0), Vector3.UP)
			"gallery":
				var gp: Vector3 = w.GALLERY_POS
				cam.global_position = gp + Vector3(1.6, 1.6, 0.6); cam.look_at(gp + Vector3(-0.6, 1.5, 4.9), Vector3.UP)
			"avatars":
				var ids := ["kyle", "anna", "bruno", "seed_san", "jennifer", "base_male"]
				var pf := func(fingers: Vector3, palm_n: Vector3, at: Vector3) -> Transform3D:
					var z := -fingers.normalized(); var x := (palm_n - z * palm_n.dot(z)).normalized()
					return Transform3D(Basis(x, z.cross(x), z), at)
				for i in ids.size():
					var ra = Net._ensure_remote(900 + i, ids[i])
					ra.set_look(ids[i], 1.74)
					var base := Vector3(-2.5 + i * 1.0, 0, 8.0)          # on flat floor (the dais slope is r 4.8 now)
					# facing +Z (toward the camera): THEIR left is +X; left arm relaxed, right waving / relaxed
					var lh: Transform3D = pf.call(Vector3.DOWN, Vector3.LEFT, base + Vector3(0.24, 0.92, 0.0))
					# RIGHT hand: OpenXR X = −palm normal ⇒ pass the negated palm normal
					var rh: Transform3D = pf.call(Vector3.UP, -Vector3.BACK, base + Vector3(-0.38, 1.72, 0.15)) if i % 2 == 0 else pf.call(Vector3.DOWN, -Vector3.RIGHT, base + Vector3(-0.24, 0.92, 0.0))
					ra.set_target(Transform3D(Basis(Vector3.UP, PI), base + Vector3(0, 1.62, 0)), lh, rh)
				cam.global_position = Vector3(0, 1.4, 11.4); cam.look_at(Vector3(0, 1.0, 8.0), Vector3.UP)
			_:
				cam.global_position = Vector3(20.0, 8.0, 40.0); cam.look_at(Vector3(0, 3.0, 0), Vector3.UP)
		for i in 45: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(outdir.path_join(spot + ".png"))
		print("SHOT SAVED ", spot)
	get_tree().quit()

extends Node
## Screenshot mode (dev): `VRIris.exe --xr-mode off -- --desktop --shot` with env SHOT_SPOTS / SHOT_DIR.
## world.gd adds this node when --shot is given (export templates can't override the main scene).
var w: Node
const FlyKit := preload("res://scripts/city_kit.gd")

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
			"stage", "stage_night":
				if spot == "stage_night" and w.daynight: w.daynight.set_phase(0.62)
				w.set_stage(true, Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -13)))
				for k in 90: await get_tree().process_frame          # let the show run a moment (lights moving, wall drawing)
				var shw = get_tree().get_first_node_in_group("stage_show")
				if shw and spot == "stage_night": shw.apply({"look": 3})
				for k in 30: await get_tree().process_frame
				cam.global_position = Vector3(1.5, 2.0, -26.5); cam.look_at(Vector3(0, 4.2, -13), Vector3.UP)   # from the crowd (stage faces −Z here)
			"playground":
				cam.global_position = Vector3(-3.6, 1.7, 10.4); cam.look_at(Vector3(-6.5, 0.7, 7.5), Vector3.UP)
			"joints", "joints_lamp":
				var jg = w.get_node("JointGarden")
				if spot == "joints_lamp":
					if w.daynight: w.daynight.set_phase(0.62)
					jg.lever.global_transform = Transform3D(jg.global_transform.basis * Basis(Vector3.RIGHT, deg_to_rad(30.0)), jg.lever.global_position)
					jg.get_node_or_null("../JointGarden")
				var d = Props._props.get("jg_door")
				if d: d.angular_velocity = jg.global_transform.basis.y * 1.5             # open the door a bit for the picture
				var sw = Props._props.get("jg_swing")
				if sw: sw.angular_velocity = jg.global_transform.basis.x * 1.2
				for k in 50: await get_tree().physics_frame
				cam.global_position = jg.to_global(Vector3(1.2, 2.6, 7.0)); cam.look_at(jg.to_global(Vector3(1.2, 1.0, 0.0)), Vector3.UP)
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
			"iris_eye", "iris_eye_night", "iris_eye_vr", "iris_eye_vr_night", "iris_eye_34", "iris_eye_vr_34", "iris_eye_side", "iris_eye_back":
				# 10-25 "people can actually look you in the eye": me, ~1 m away, facing the camera (…_vr = what a headset
				# renders: xr_session turns GLOW OFF for foveation; …_night = moonlight + torches; …_34 = a three-quarter view)
				if w.daynight: w.daynight.set_phase(0.74 if spot.ends_with("night") else 0.2)
				for we in get_tree().root.find_children("*", "WorldEnvironment", true, false):
					if we.environment: we.environment.glow_enabled = not spot.contains("_vr")
				var me2 = Net._ensure_remote(951, "Iris"); me2.set_look("iris_eye:" + OS.get_environment("SHOT_IRIS_COLOR") if OS.get_environment("SHOT_IRIS_COLOR") != "" else "iris_eye", 1.7)
				var hp2 := Vector3(-3.0, 1.7, 4.0)
				var camp := hp2 + (Vector3(0.55, 0.05, 0.85) if spot.ends_with("_34") else Vector3(0, 0.02, 1.0))
				var facing := (camp - hp2).normalized()
				# (10-27 spec P2 "eye ring back invisible"): the eye seen side-on and from behind-left, facing +Z
				if spot.ends_with("_side") or spot.ends_with("_back"):
					facing = Vector3(0, 0, 1)
					camp = hp2 + (Vector3(1.0, 0.05, 0.05) if spot.ends_with("_side") else Vector3(-0.55, 0.1, -0.85))
				var head2 := Transform3D(Basis.looking_at(facing, Vector3.UP), hp2)
				me2.set_target(head2, head2 * Transform3D(Basis(), Vector3(-0.32, -0.42, -0.12)), head2 * Transform3D(Basis(), Vector3(0.32, -0.42, -0.12)))
				cam.global_position = camp; cam.look_at(hp2, Vector3.UP); cam.fov = 32
			"iris_full", "iris_gun", "iris_gun_hot", "iris_beam":
				# my whole body (cables), my pistol out with its heat gauge (…_hot = overheated: red + steam), a shot down range
				if w.daynight: w.daynight.set_phase(0.2)
				var me3 = Net._ensure_remote(952, "Iris"); me3.set_look("iris_eye", 1.7)
				var hp3 := Vector3(-3.0, 1.7, 4.0)
				var fwd3 := Vector3(0.0, 0.0, -1.0) if spot == "iris_beam" else Vector3(0.35, 0.0, 1.0).normalized()
				var head3 := Transform3D(Basis.looking_at(fwd3, Vector3.UP), hp3)
				me3.set_target(head3, head3 * Transform3D(Basis(), Vector3(-0.32, -0.42, -0.12)), head3 * Transform3D(Basis(), Vector3(0.45, -0.05, -0.45)))
				cam.global_position = hp3 + (Vector3(1.3, 0.25, 1.5) if spot == "iris_full" else Vector3(0.75, 0.35, 0.95)); cam.look_at(hp3 + Vector3(0, 0.05, 0), Vector3.UP); cam.fov = 45 if spot == "iris_full" else 38
				if me3.get("_tag"): me3._tag.visible = false                   # (the name tag hid the gun)
				if spot != "iris_full":
					var gp3: Vector3 = head3 * Vector3(0, 0.30, -0.06)
					cam.global_position = head3 * Vector3(0.32, 0.52, 0.12); cam.look_at(gp3, Vector3.UP); cam.fov = 40
					await get_tree().process_frame
					me3.iris.set_gun(true)
					if spot == "iris_gun": me3.iris.remote_heat(72.0, false)
					if spot == "iris_gun_hot": me3.iris.remote_heat(100.0, true)
					if spot == "iris_beam":
						cam.global_position = hp3 + Vector3(0.9, 0.45, 1.6); cam.look_at(hp3 + Vector3(-0.3, 0.0, -8.0), Vector3.UP); cam.fov = 55
						for k in 30: await get_tree().process_frame
						var from3: Vector3 = me3.iris.muzzle_of(me3._head.global_transform)
						w.get_node("ShootingRange").show_beam(from3, from3 + Vector3(0, -0.02, -1).normalized() * 69.3, false, "iris")
			"build", "sit":
				# live building, done the way a player would: spawn → fix → resize → recolour → glue ⇒ a chair; then paint the canvas
				var base: Vector3 = w.TABLE_POS + Vector3(-1.3, 0, 1.4)
				var make := func(kind: String, at: Vector3, k: Vector3, hex: String, mat: String) -> String:
					var before := Build.pieces.keys()
					Build.color = Color(hex); Build.material = mat
					Build.spawn(kind, Transform3D(Basis(), base + at))
					var id := ""
					for x in Build.pieces.keys(): if not x in before: id = x
					Build.op("edit", {"id": id, "fixed": true})
					Build.op("edit", {"id": id, "scale": k})
					return id
				var seat: String = make.call("plank", Vector3(0, 0.47, 0), Vector3(0.75, 1.3, 2.25), "#c8955a", "wood")
				for c in [Vector3(-0.19, 0.225, -0.19), Vector3(0.19, 0.225, -0.19), Vector3(-0.19, 0.225, 0.19), Vector3(0.19, 0.225, 0.19)]:
					Build.op("glue", {"a": seat, "b": make.call("beam", c, Vector3(1, 0.75, 1), "#6b4423", "wood")})
				Build.op("glue", {"a": seat, "b": make.call("panel", Vector3(0, 0.72, 0.21), Vector3(0.75, 0.75, 1.5), "#d23c3c", "wood")})
				Build.op("edit", {"id": seat, "fixed": false})                 # let it stand on its own legs
				var cv: Node3D = w.get_node("Canvas")
				var cx := cv.global_transform
				var face := cx * Vector3(0, 0, 0.014) - cx.origin                # canvas front (+Z side)
				var heart := PackedVector3Array()
				for i in 60:
					var t := TAU * i / 59.0
					var hx := 16.0 * pow(sin(t), 3); var hy := 13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t)
					heart.append(cx * Vector3(hx * 0.012, hy * 0.012 + 0.03, 0.0) + face * 1.4)
				Build.color = Color("#d23c3c"); Build.pen_width = 0.012
				Build.pen_down(); for q in heart: Build.pen_move(q)
				Build.pen_up()
				var spiral := PackedVector3Array()
				for i in 120: spiral.append(base + Vector3(0.9 + 0.25 * cos(i * 0.2), 0.8 + i * 0.008, 0.25 * sin(i * 0.2)))
				Build.color = Color("#2e9bd6"); Build.pen_down(); for q in spiral: Build.pen_move(q)
				Build.pen_up()
				if spot == "sit":                       # someone sitting in the chair we just built
					await get_tree().create_timer(1.0).timeout
					var top: float = Build._nodes[seat].global_position.y + 0.03
					var ra = Net._ensure_remote(950, "kyle"); ra.set_look("kyle", 1.74)
					var sxf := Transform3D(Basis(), Vector3(Build._nodes[seat].global_position.x, top, Build._nodes[seat].global_position.z))
					ra.set_seat(true, sxf)
					var hp := sxf.origin + Vector3(0, 0.82, 0.05)
					var pf := func(fingers: Vector3, palm_n: Vector3, at: Vector3) -> Transform3D:
						var z := -fingers.normalized(); var x := (palm_n - z * palm_n.dot(z)).normalized()
						return Transform3D(Basis(x, z.cross(x), z), at)
					ra.set_target(Transform3D(Basis(), hp), pf.call(Vector3(0, -0.3, -1), Vector3.DOWN, sxf.origin + Vector3(-0.2, 0.18, -0.25)), pf.call(Vector3(0, -0.3, -1), Vector3.DOWN, sxf.origin + Vector3(0.2, 0.18, -0.25)))
					cam.global_position = base + Vector3(-1.7, 0.95, -0.3); cam.look_at(base + Vector3(0, 0.6, 0), Vector3.UP)
				else:
					cam.global_position = base + Vector3(1.9, 1.5, 2.0); cam.look_at(base + Vector3(-0.6, 0.7, -0.6), Vector3.UP)
			"barracks", "barracks_out":
				var br: Node3D = w.get_node("BarracksRoom")
				if spot == "barracks":     # from where my eye sits on his desk, looking at the far corner (like my camera)
					cam.global_position = br.to_global(br._p(0.83, 3.5, 1.23)); cam.look_at(br.to_global(br._p(0.3, 1.3, 0.8)), Vector3.UP)
					cam.fov = 78
				else:
					cam.global_position = br.to_global(Vector3(-0.4, 1.6, 6.0)); cam.look_at(br.to_global(Vector3(0, 1.0, 0)), Vector3.UP)
			"crystal":
				cam.global_position = Vector3(2.6, 2.4, 5.0); cam.look_at(Vector3(0, 2.6, 0), Vector3.UP)
			"night":
				w.daynight.set_phase(0.74)
				cam.global_position = Vector3(6.0, 2.6, 12.0); cam.look_at(Vector3(0, 2.4, 0), Vector3.UP)
			"gallery":
				var gp: Vector3 = w.GALLERY_POS
				cam.global_position = gp + Vector3(1.6, 1.6, 0.6); cam.look_at(gp + Vector3(-0.6, 1.5, 4.9), Vector3.UP)
			"hands":                     # finger curl close-up: left hand a fist, right hand open
				var pf2 := func(fingers: Vector3, palm_n: Vector3, at: Vector3) -> Transform3D:
					var z := -fingers.normalized(); var x := (palm_n - z * palm_n.dot(z)).normalized()
					return Transform3D(Basis(x, z.cross(x), z), at)
				for i in 2:
					var aid: String = ["kyle", "base_male"][i]
					var ra = Net._ensure_remote(960 + i, aid); ra.set_look(aid, 1.74)
					var base := Vector3(-0.5 + i * 1.0, 0, 8.0)
					ra.set_target(Transform3D(Basis(Vector3.UP, PI), base + Vector3(0, 1.62, 0)),
						pf2.call(Vector3.UP, Vector3.BACK, base + Vector3(0.3, 1.25, 0.25)),
						pf2.call(Vector3.UP, -Vector3.BACK, base + Vector3(-0.3, 1.25, 0.25)))
					ra.curl = Vector4(1.0, 1.0, 0.0, 0.0)
				cam.global_position = Vector3(0, 1.3, 9.6); cam.look_at(Vector3(0, 1.2, 8.0), Vector3.UP)
			"eyes":                      # faces turned away a little: do the eyes find the camera?
				for i in 2:
					var aid: String = ["base_male", "sendagaya_shino"][i]
					var ra = Net._ensure_remote(970 + i, aid); ra.set_look(aid, 1.74)
					var base := Vector3(-0.35 + i * 0.7, 0, 8.0)
					var hp := base + Vector3(0, 1.62, 0)
					ra.set_target(Transform3D(Basis(Vector3.UP, PI + (0.35 if i == 0 else -0.35)), hp), Transform3D(Basis(), base + Vector3(0.25, 0.9, 0)), Transform3D(Basis(), base + Vector3(-0.25, 0.9, 0)))
				cam.global_position = Vector3(0, 1.6, 9.3); cam.look_at(Vector3(0, 1.58, 8.0), Vector3.UP); cam.fov = 40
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
			"city_temple":                                       # POWERS 10-25: the skyline seen from the north yard
				cam.global_position = Vector3(6, 2.0, -40); cam.look_at(Vector3(0, 30, -170), Vector3.UP)
			"city_avenue", "city_web":                           # down the swing canyon (+ a player on a web)
				var cy = w.get_node("City")
				if spot == "city_web":
					Settings.set_value("powers", "power", "web")
					w.player.global_position = cy.to_global(Vector3(0, 20, 40)); w.player.velocity = Vector3.ZERO
					var to: Vector3 = cy.to_global(Vector3(0, 32.8, 28)) - w.player._cam.global_position
					w.player._yaw = atan2(-to.x, -to.z); w.player._pitch = atan2(to.y, Vector2(to.x, to.z).length()); w.player._apply_look()
					await get_tree().physics_frame
					w.player.web_shoot(1)
				cam.global_position = cy.to_global(Vector3(4, 12, 70)); cam.look_at(cy.to_global(Vector3(0, 22, 0)), Vector3.UP)
				if spot == "city_web": cam.global_position = w.player.global_position + Vector3(3.5, 2.5, 6.0); cam.look_at(cy.to_global(Vector3(0, 30, 28)), Vector3.UP)
			"web_close", "web_slack":                            # POWERS 10-25b: the braided strand up close (taut / slack)
				var cy3 = w.get_node("City")
				Settings.set_value("powers", "power", "web")
				w.player.global_position = cy3.to_global(Vector3(0, 0.05, 31)); w.player.velocity = Vector3.ZERO
				var to3: Vector3 = cy3.to_global(Vector3(0, 32.8, 28)) - w.player._cam.global_position
				w.player._yaw = atan2(-to3.x, -to3.z); w.player._pitch = atan2(to3.y, Vector2(to3.x, to3.z).length()); w.player._apply_look()
				await get_tree().physics_frame
				w.player.web_shoot(1, Vector3.ZERO, true)
				if spot == "web_slack": w.player._web.webs[1]["len"] = float(w.player._web.webs[1]["len"]) + 3.0
				w.player.set_physics_process(false)                # hold still for the picture
				var hp: Vector3 = w.player.get_pose()["right"].origin
				var up3: Vector3 = (cy3.to_global(Vector3(0, 32.8, 28)) - hp).normalized()
				cam.global_position = hp + up3 * 0.6 + Vector3(0.28, 0.0, 0.12) if spot == "web_close" else hp + Vector3(6.0, 6.0, 9.0)
				cam.look_at(hp + up3 * (1.6 if spot == "web_close" else 8.0), Vector3.UP)
			"web_glue":                                          # POWERS 10-25b: web blobs holding the car + crates on the tower
				var cy4 = w.get_node("City")
				var g = Net.powers.glue
				cy4.car_hoist()
				for k in 260: await get_tree().physics_frame
				var car = cy4.car; var ab: AABB = cy4._car_aabb(); var xf: Transform3D = car.global_transform
				for k in 12:
					g.add_blob(car, xf * Vector3(ab.end.x - 0.02, ab.end.y, lerp(ab.position.z + 0.25, ab.end.z - 0.25, (k + 0.5) / 12.0)), xf.basis.y)
				cy4._hoist_t = -1.0
				for k in 120: await get_tree().physics_frame
				cam.global_position = cy4.to_global(Vector3(cy4.wall_x - 7.5, 1.7, 19.0 + 6.5)); cam.look_at(car.global_position + Vector3(0.6, 0.6, 0), Vector3.UP)
			"car", "car_side", "car_kiosk", "car_night":          # CLIENT 10-31: the city car's look (paint/chrome/glass/rubber)
				var cy5 = w.get_node("City")
				if spot == "car_night" and w.daynight:
					w.daynight.set_phase(0.62)
					for k in 400: await get_tree().process_frame   # the probe re-captures the night street
				var cp: Vector3 = cy5.car.global_position + Vector3(0, 0.7, 0)
				var off: Vector3 = {"car": Vector3(-3.6, 0.3, -4.4), "car_side": Vector3(-5.2, 0.4, 0.3),
					"car_kiosk": Vector3(-9.5, 1.6, 9.5), "car_night": Vector3(-3.6, 0.3, -4.4)}[spot]
				cam.global_position = cp + off; cam.look_at(cp + (Vector3(-2.0, -0.3, 1.5) if spot == "car_kiosk" else Vector3.ZERO), Vector3.UP)
			"lumen_street", "lumen_swing", "lumen_rooftop", "lumen_night", "lumen_market", "lumen_car", "lumen_noon", "lumen_dusk_high", "lumen_holo", "lumen_garden":
				# LUMEN 11-01 (younger cyberpunk): [phase, cam (City-local), look (City-local), car lane + where it should be]
				var cy6 = w.get_node("City")
				var big6 = cy6.get("big")
				while big6 == null or not big6.built:
					await get_tree().process_frame; big6 = cy6.get("big")
				var sl6 = big6.skylanes
				var spec: Array = {"lumen_street": [0.18, Vector3(2.5, 1.7, 84), Vector3(0, 16, 20), 0, Vector3(3, 98, 40)],
					"lumen_swing": [0.47, Vector3(2, 32, 44), Vector3(-4, 46, -8), 0, Vector3(3, 98, -20)],
					"lumen_rooftop": [0.42, Vector3(0, 0, 0), Vector3(0, 0, 0), 1, Vector3.ZERO],
					"lumen_night": [0.72, Vector3(0, 62, 100), Vector3(0, 50, -120), 0, Vector3(-3, 98, 20)],
					"lumen_market": [0.53, Vector3(-312, 1.7, -256.5), Vector3(-240, 12, -256.5), -1, Vector3.ZERO],
					"lumen_car": [0.45, Vector3(0, 0, 0), Vector3(0, 0, 0), 0, Vector3(3, 98, -60)],
					"lumen_holo": [0.47, Vector3(2, 46, 30), Vector3(-7.46, 48.4, 17.7), -1, Vector3.ZERO],
					"lumen_garden": [0.4, Vector3.ZERO, Vector3.ZERO, -1, Vector3.ZERO],
					"lumen_noon": [0.25, Vector3(-60, 95, 110), Vector3(0, 10, -10), -1, Vector3.ZERO],
					"lumen_dusk_high": [0.5, Vector3(-60, 95, 110), Vector3(0, 10, -10), 0, Vector3(3, 98, 30)]}[spot]
				if w.daynight: w.daynight.set_phase(float(spec[0]))
				var cam_l: Vector3 = spec[1]; var look_l: Vector3 = spec[2]
				var li: int = spec[3]
				if li >= 0 and sl6 and not sl6.cars.is_empty():
					# (11-01 pad network) the car + moment nearest the wanted spot; rooftop = car 1 mid-dwell on its pad
					var kt: Array = [1, fposmod(float(sl6.starts[0]) + sl6.DWELL * 0.5 - float(sl6.cars[1].off), sl6.lap)] if spot == "lumen_rooftop" else _car_near(sl6, spec[4])
					sl6.hold_t = float(kt[1])                                           # (every car frozen at that moment)
					var cp: Vector3 = sl6.pose(int(kt[0]), float(kt[1])).origin
					if spot == "lumen_rooftop":
						cam_l = cp + Vector3(-11, 5.5, 9); look_l = cp + Vector3(0, 0.8, 0)
					elif spot == "lumen_car":
						cam_l = cp + Vector3(-6.0, 1.6, -7.0); look_l = cp + Vector3(0, 0.6, 0)
				if spot == "lumen_garden":                     # the first stepped tower's setback gardens
					for t in big6.towers:
						if t.shape == "stepped" and t.district == "north":
							var gy: float = t.s.y * 0.42
							cam_l = t.c + Vector3(-17, gy + 9, 15); look_l = t.c + Vector3(0, gy + 2, 0); break
				for k6 in 150: await get_tree().process_frame
				cam.global_position = cy6.to_global(cam_l); cam.look_at(cy6.to_global(look_l), Vector3.UP)
			"flycar_skyliner", "flycar_airspeeder", "flycar_atra", "flycar_glider", "flycar_raven", "flycar_wedge", "flycar_davis", \
					"flycar_landing", "flycar_skyline", "flycar_webbed":
				# FLYING CARS 11-01 (pad network): each model close on its pad, a landing, one crossing the skyline, me on a web on one
				var cy7 = w.get_node("City")
				var big7 = cy7.get("big")
				while big7 == null or not big7.built:
					await get_tree().process_frame; big7 = cy7.get("big")
				var sl7 = big7.skylanes
				while not sl7.dressed(): await get_tree().process_frame
				if w.daynight: w.daynight.set_phase(0.43 if spot != "flycar_skyline" else 0.5)
				var cam7: Vector3; var look7: Vector3
				if spot.begins_with("flycar_") and sl7.FLEET.has(spot.substr(7)):
					var k7: int = sl7.FLEET.find(spot.substr(7))
					var t7: float = fposmod(float(sl7.starts[2]) + sl7.DWELL * 0.85 - float(sl7.cars[k7].off), sl7.lap)     # parked on pad 2, turned to leave (hold_t < 0 = not held)
					sl7.hold_t = t7
					var cx7: Transform3D = sl7.car_world(k7, t7)
					cam7 = cx7 * Vector3(-3.3, 1.45, -4.1); look7 = cx7 * Vector3(0, 0.5, 0.3)
				elif spot == "flycar_landing":
					var k7 := 2; var li7 := 4
					var t_land: float = fposmod(float(sl7.starts[li7]) - float(sl7.cars[k7].off), sl7.lap) + sl7.lap   # touchdown on pad legs[4].from
					var top7: Vector3 = sl7.pads[sl7.legs[li7].from].top
					var t7 := t_land
					while sl7.pose(k7, t7).origin.y < top7.y + 4.0 and t7 > t_land - 30.0: t7 -= 0.05
					sl7.hold_t = t7
					var cx7: Transform3D = sl7.car_world(k7, t7)
					var tw: Vector3 = cy7.to_global(top7)
					cam7 = tw + Vector3(-5.2, 1.7, 4.4); look7 = cx7.origin + Vector3(0, -1.0, 0)
				elif spot == "flycar_skyline":
					var li7 := 6                                                                     # the long cross-town leg
					var lg7: Dictionary = sl7.legs[li7]
					var k7 := 4
					var t7: float = fposmod(float(sl7.starts[li7]) + sl7.DWELL + float(lg7.dur) * 0.5 - float(sl7.cars[k7].off), sl7.lap)
					sl7.hold_t = t7
					var cp7: Vector3 = sl7.pose(k7, t7).origin
					cam7 = cy7.to_global(cp7 + Vector3(-9, -11, 22)); look7 = cy7.to_global(cp7 + Vector3(0, -4, 0))
				else:                                                                                 # flycar_webbed: a real ride
					Settings.set_value("powers", "power", "web")
					sl7.hold_t = -1.0                                                                # (the cars run on the clock again)
					var k7 := 0
					var now7: float = FlyKit.now()
					var ph7: Array = sl7.phase_of(k7, now7)
					var want7: float = float(sl7.starts[(int(ph7[0]) + 1) % sl7.legs.size()]) + sl7.DWELL - 2.0
					FlyKit.t_add = fposmod(want7 - fposmod(now7 + float(sl7.cars[k7].off), sl7.lap), sl7.lap)
					for f7 in 3: await get_tree().physics_frame
					var pd7: Dictionary = sl7.pads[sl7.parked_on(k7, FlyKit.now())]
					var cx7: Transform3D = sl7.car_world(k7)
					w.player.global_position = cy7.to_global(pd7.top) + cx7.basis.x * 4.4 + Vector3(0, 0.05, 0); w.player.velocity = Vector3.ZERO
					for f7 in 3: await get_tree().physics_frame
					var aim7: Vector3 = sl7.car_world(k7) * Vector3(0, 1.2, 0) - w.player._cam.global_position
					w.player._yaw = atan2(-aim7.x, -aim7.z); w.player._pitch = atan2(aim7.y, Vector2(aim7.x, aim7.z).length()); w.player._apply_look()
					var hit7: Dictionary = w.player.web_shoot(1, aim7.normalized(), true)
					print("[flyshot] webbed: parked on %d, me at %s, car at %s, power %s, hit %s" % [sl7.parked_on(k7, FlyKit.now()), w.player.global_position.round(), sl7.car_world(k7).origin.round(), Settings.get_value("powers", "power"), (hit7.get("collider") as Node).name if not hit7.is_empty() else "none"])
					for f7 in 1150:                                                                  # ~12.8 s: off the pad, out at cruise
						await get_tree().physics_frame
						if w.player._web.webs[1] == null:
							print("[flyshot] web gone at step %d: stats %s, me %s v %.1f, car %s" % [f7, w.player._web.stats, w.player.global_position.round(), w.player.velocity.length(), sl7.car_world(k7).origin.round()]); break
					sl7.hold_t = FlyKit.now(); w.player.set_physics_process(false)
					var cxw: Transform3D = sl7.car_world(k7)
					var me7: Vector3 = w.player.global_position + Vector3(0, 1.0, 0)
					var ww7 = w.player._web.webs[1]
					print("[flyshot] webbed: web %s on the car %s, rope %.1f m, me %.1f m from the car, car at %s" % [ww7 != null, ww7 != null and ww7.body == sl7.cars[k7].body, float(ww7.len) if ww7 else -1.0, me7.distance_to(cxw.origin), cxw.origin.round()])
					var side7: Vector3 = cxw.basis.x.normalized()
					cam7 = me7 + side7 * 7.0 + Vector3(0, -1.5, 0) + cxw.basis.z * 2.0; look7 = me7.lerp(cxw.origin, 0.45)
				for k7 in 60: await get_tree().process_frame
				cam.global_position = cam7
				cam.look_at(look7, Vector3.UP)
				if spot == "flycar_webbed": FlyKit.t_add = 0.0
			"city_high":
				var cy2 = w.get_node("City")
				cam.global_position = cy2.to_global(Vector3(-60, 95, 110)); cam.look_at(cy2.to_global(Vector3(0, 10, -10)), Vector3.UP)
			_:
				cam.global_position = Vector3(20.0, 8.0, 40.0); cam.look_at(Vector3(0, 3.0, 0), Vector3.UP)
		for i in 45: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(outdir.path_join(spot + ".png"))
		print("SHOT SAVED ", spot)
	get_tree().quit()

## (11-01 pad network) [car, clock t] when some car is nearest `at` (City-local) over one lap
func _car_near(sl, at: Vector3) -> Array:
	var best := [0, 0.0]; var bd := INF
	for k in sl.cars.size():
		var tt := 0.0
		while tt < float(sl.lap):
			var d: float = sl.pose(k, tt).origin.distance_to(at)
			if d < bd: bd = d; best = [k, tt]
			tt += 0.25
	return best

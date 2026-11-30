extends Node
## Screenshot mode (dev): `LUMEN.exe --xr-mode off -- --desktop --shot` with env SHOT_SPOTS / SHOT_DIR.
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
		cam.fov = 70
		if spot == "flicker_run":                          # (flicker-1112) the window-flicker probe: tools/flicker_probe.gd
			await load("res://tools/flicker_probe.gd").run(self, w, cam, outdir); continue
		if spot == "zfight_spots":                         # (flicker3-1113, DK-116) the lobby lore sign + the riding car's floor
			await load("res://tools/zfight_spots_probe.gd").run(self, w, cam, outdir); continue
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
				w.set_stage(true, Transform3D(Basis(Vector3.UP, PI), TempleSite.AT + Vector3(0, 0, -13)))
				for k in 90: await get_tree().process_frame          # let the show run a moment (lights moving, wall drawing)
				var shw = get_tree().get_first_node_in_group("stage_show")
				if shw and spot == "stage_night": shw.apply({"look": 3})
				for k in 30: await get_tree().process_frame
				cam.global_position = TempleSite.AT + Vector3(1.5, 2.0, -26.5); cam.look_at(TempleSite.AT + Vector3(0, 4.2, -13), Vector3.UP)   # from the crowd (stage faces −Z here)
			"armory", "armory_medieval", "armory_modern", "armory_future", "armory_hold", "armory_hold_sonic":
				# (armory-1108) THE ARMORY: the whole room from its open side, each rack close, and avatars holding weapons
				var am = w.get_node("Armory")
				if w.daynight: w.daynight.set_phase(0.2)
				match spot:
					"armory": cam.global_position = am.to_global(Vector3(0, 2.6, 5.5)); cam.look_at(am.to_global(Vector3(0, 1.0, -1.5)), Vector3.UP); cam.fov = 66
					"armory_medieval": cam.global_position = am.to_global(Vector3(-1.4, 1.5, -0.4)); cam.look_at(am.to_global(Vector3(-5.0, 1.25, -0.4)), Vector3.UP); cam.fov = 52
					"armory_modern": cam.global_position = am.to_global(Vector3(0, 1.5, -1.0)); cam.look_at(am.to_global(Vector3(0, 1.25, -4.6)), Vector3.UP); cam.fov = 52
					"armory_future": cam.global_position = am.to_global(Vector3(1.4, 1.5, -0.4)); cam.look_at(am.to_global(Vector3(5.0, 1.25, -0.4)), Vector3.UP); cam.fov = 52
					"armory_hold", "armory_hold_sonic":
						# three weapons IN HAND: an avatar with the sword + shield, one with the rifle (two hands), one with the
						# sonic cannon (two hands) — each weapon taken off its hook and set on the hand by its GRIP (its origin)
						var holds := [[960, Vector3(-1.1, 1.7, 3.6), {"R": "sword"}], [961, Vector3(0.0, 1.7, 3.3), {"R": "rifle"}],
							[962, Vector3(1.1, 1.7, 3.6), {"R": "sonic_cannon"}]]
						for h in holds:
							var av = Net._ensure_remote(h[0], "Bot%d" % h[0])
							var hp: Vector3 = am.to_global(h[1])
							var head := Transform3D(Basis.looking_at(Vector3(0, 0, 1), Vector3.UP), hp)
							var lh := head * Transform3D(Basis(), Vector3(-0.28, -0.5, -0.32)); var rh := head * Transform3D(Basis(), Vector3(0.28, -0.5, -0.32))
							if (h[2] as Dictionary).has("L"): lh = head * Transform3D(Basis(), Vector3(-0.3, -0.35, -0.3))
							var gun := str(h[2]["R"]) != "sword"
							if gun: lh = head * Transform3D(Basis(), Vector3(0.24, -0.38, -0.62))          # the support hand on the fore-end
							av.set_target(head, lh, rh)
							for side in h[2]:
								var id: String = h[2][side]
								var p = am.props[id]; var sk = am.sockets[id]
								if sk.seated == p: sk._undock(p, true)
								p.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; p.freeze = true
								var hx: Transform3D = rh if side == "R" else lh
								var b := Basis()
								if id == "sword": b = Basis(Vector3.RIGHT, deg_to_rad(-60.0))                     # blade up + forward
								elif id == "shield": b = Basis(Vector3.UP, PI)                                     # face out, toward the camera
								else: b = Basis(Vector3.UP, 0.55)                                                  # muzzle out front, angled to show the side
								p.global_transform = Transform3D(head.basis * b, hx.origin)
								if id == "sonic_cannon" and not p.grips.is_empty():                                 # (sonic-1110) by its PISTOL GRIP, not its origin (bottom-centre)
									p.global_transform = Transform3D(head.basis * b, hx.origin - head.basis * b * (p.grips[0].at as Vector3))
								if id == "shield": p.global_position = hx.origin + head.basis * Vector3(0, 0, -0.05)
						for k in 30: await get_tree().process_frame
						cam.global_position = am.to_global(Vector3(-1.6, 1.75, 6.2)); cam.look_at(am.to_global(Vector3(0, 1.25, 3.4)), Vector3.UP); cam.fov = 45
						if spot == "armory_hold_sonic":                 # (sonic-1110) close on the SONIC-1 in the avatar's hand: its size vs a hand
							var sp = am.props["sonic_cannon"]
							cam.global_position = sp.global_position + am.global_basis * Vector3(0.15, 0.25, 0.9); cam.look_at(sp.global_position + Vector3(0, 0.1, 0), Vector3.UP); cam.fov = 40
			"playground":
				cam.global_position = TempleSite.AT + Vector3(-3.6, 1.7, 10.4); cam.look_at(TempleSite.AT + Vector3(-6.5, 0.7, 7.5), Vector3.UP)
			"chairs":                          # (kitdrip-1109) the two data-driven office chairs at the playground table (world.gd)
				for k in 60: await get_tree().physics_frame                   # let them settle
				cam.global_position = TempleSite.AT + Vector3(-5.2, 1.45, 10.0); cam.look_at(TempleSite.AT + Vector3(-6.5, 0.55, 8.3), Vector3.UP); cam.fov = 50
			"earth_temple_gate", "earth_temple_top", "earth_temple_disc", "earth_temple_hold", "earth_temple_side":
				# (earthE6-1114) THE EARTH MINI TEMPLE: from outside the gate, from above, and two stations from their pads (the
				# demo frozen on the finishing pose). I stand in the court's centre so the demos run.
				var et = w.get_node_or_null("EarthTemple")
				if et == null: continue
				if w.daynight: w.daynight.set_phase(0.3)
				Teleport.go(w.player, et.to_global(Vector3(0, 0.1, 2.0)), et.global_position, "shot")
				for k in 60: await get_tree().physics_frame
				match spot:
					"earth_temple_gate":
						cam.global_position = et.to_global(Vector3(-3.0, 2.4, et.D * 0.5 + 9.0)); cam.look_at(et.to_global(Vector3(0, 1.2, -3.0)), Vector3.UP)
					"earth_temple_top":
						cam.global_position = et.to_global(Vector3(0.01, 24.0, 12.0)); cam.look_at(et.to_global(Vector3(0, 0, -1.0)), Vector3.UP)
					"earth_temple_side":
						cam.global_position = et.to_global(Vector3(4.0, 1.7, 4.0)); cam.look_at(et.to_global(Vector3(-7.0, 1.3, -4.0)), Vector3.UP); cam.fov = 75
					_:
						var mv: String = "disc" if spot == "earth_temple_disc" else "hold_left"
						var st: Dictionary = {}
						for x in et.stations: if x.move == mv: st = x
						et.demo_on = false
						var acc := 0.0; var t_fin := 0.0
						for k in st.keys:
							if str(k[0]) != "rest" and str(k[0]) != "base": t_fin = acc + float(k[2]) * 0.5
							acc += float(k[2]) + et.MOVE_T
						et.pose_demo_at(st, t_fin)
						var xf: Transform3D = st.xf
						cam.global_position = et.to_global(xf * Vector3(0.1, 1.65, et.PAD_IN + 0.4)); cam.look_at(et.to_global(xf * Vector3(-0.15, 1.35, 0.6)), Vector3.UP); cam.fov = 66
				for k in 10: await get_tree().process_frame
			_ when spot.begins_with("etb_"):   # (kiosktext-1114) one earth-temple kiosk BOARD head-on (etb_<move>, e.g. etb_ball)
				var et = w.get_node_or_null("EarthTemple")
				if et == null: continue
				if w.daynight: w.daynight.set_phase(0.3)
				Teleport.go(w.player, et.to_global(Vector3(0, 0.1, 2.0)), et.global_position, "shot")
				for k in 30: await get_tree().physics_frame
				var lb: Label3D = null
				for x in et.stations: if x.move == spot.substr(4): lb = x.board
				if lb == null: continue
				var bk: Node3D = lb.get_meta("text_board", null)
				var c: Vector3 = lb.to_global(bk.get("offset") if bk else Vector3.ZERO)
				var n: Vector3 = lb.global_basis.z.normalized()
				cam.global_position = c + n * 1.25 + Vector3(0, 0.02, 0); cam.look_at(c, Vector3.UP); cam.fov = 50
			_ when spot.begins_with("hk_"):    # (kiosktext-1114) a HoloKiosk's panel head-on (hk_<kiosk node name>, e.g. hk_HoloKiosk_spleef_lobby)
				var hk: Node3D = null
				for n_ in w.find_children(spot.substr(3), "Node3D", true, false): hk = n_; break
				if hk == null: continue
				var pn: Node3D = hk.get_node_or_null("HoloPanel")
				if pn == null: continue
				Teleport.go(w.player, pn.to_global(Vector3(0, -1.5, 2.5)), pn.global_position, "shot")
				for k in 60: await get_tree().physics_frame
				cam.global_position = pn.to_global(Vector3(0, 0, 1.3)); cam.look_at(pn.global_position, pn.global_basis.y); cam.fov = 50
			"water_temple_gate", "water_temple_top", "water_temple_site", "water_temple_side", "water_temple_jet", "water_temple_coop", "water_temple_skate", "water_temple_pool", "water_temple_diag":
				# (water9-1114) THE WATER MINI TEMPLE: the site from high up (where it is, next to the big temple), from outside the
				# gate, from above, a side view, and stations from their pads with the demo frozen mid-press (the diagram lit)
				var wt = w.get_node_or_null("WaterTemple")
				if wt == null: continue
				if w.daynight: w.daynight.set_phase(0.3)
				Teleport.go(w.player, wt.to_global(Vector3(0, 0.1, 2.0)), wt.global_position, "shot")
				for k in 60: await get_tree().physics_frame
				match spot:
					"water_temple_site":
						cam.global_position = TempleSite.AT + Vector3(-12.0, 46.0, 62.0); cam.look_at(TempleSite.AT + Vector3(-18.0, 0.0, 14.0), Vector3.UP); cam.fov = 70
					"water_temple_gate":
						cam.global_position = wt.to_global(Vector3(3.0, 2.4, wt.D * 0.5 + 9.0)); cam.look_at(wt.to_global(Vector3(0, 1.2, -3.0)), Vector3.UP)
					"water_temple_top":
						cam.global_position = wt.to_global(Vector3(0.01, 24.0, 12.0)); cam.look_at(wt.to_global(Vector3(0, 0, -1.0)), Vector3.UP)
					"water_temple_side":
						cam.global_position = wt.to_global(Vector3(-4.0, 1.7, 4.0)); cam.look_at(wt.to_global(Vector3(7.0, 1.3, -4.0)), Vector3.UP); cam.fov = 75
					_:
						var mv: String = {"water_temple_jet": "jet", "water_temple_coop": "coop_mega", "water_temple_skate": "skating", "water_temple_pool": "punch", "water_temple_diag": "skating"}[spot]
						var st: Dictionary = wt.station(mv)
						wt.demo_on = false
						# the moment the most buttons are lit (the diagram shows the move's press)
						var L: float = wt.keys_length(st.keys); var best := 0.0; var bn := -1
						for k in 200:
							var tt := L * k / 200.0; var n := 0
							for p in st.presses: if tt >= float(p.t0) and tt < float(p.t1): n += 1
							if n > bn: bn = n; best = tt
						wt.pose_demo_at(st, best)
						var xf: Transform3D = st.xf
						cam.global_position = wt.to_global(xf * Vector3(-0.2, 1.75, wt.PAD_IN + 0.2)); cam.look_at(wt.to_global(xf * Vector3(-0.3, 1.2, 0.6)), Vector3.UP); cam.fov = 64
						if spot == "water_temple_diag":   # the plinth's controller diagram + board, close (where a visitor's eyes go)
							cam.global_position = wt.to_global(xf * Vector3(-0.7, 1.75, 1.75)); cam.look_at(wt.to_global(xf * Vector3(-0.7, 1.25, 0.45)), Vector3.UP); cam.fov = 55
				for k in 10: await get_tree().process_frame
			"gym_fire", "gym_fire_top", "gym_water", "gym_water_top", "gym_earth", "gym_earth_top", "gym_fire_flame", "gym_fountain", "gym_fountain_top", "gym_fire_statues", "gym_water_statues", "gym_earth_statues", "gym_earth_statues_hi":
				# (temples8d-1121, DK-8D-3) THE TEMPLE GYMS: from the entrance (inside), from high above the front, the great flame, the fountain
				for k in 150: await get_tree().physics_frame               # the earth stock rises (STATUE_RISE_S) + the world settles
				var TGs = load("res://scripts/temple_gym.gd")
				var el: String = spot.split("_")[1]
				var site: Vector3 = {"fire": TGs.SITES[0], "water": TGs.SITES[1], "earth": TGs.SITES[2], "fountain": TGs.SITES[1]}[el]
				var gx: Transform3D = TGs.xf_at(site)
				if spot.begins_with("gym_fountain"):
					var wt2: Node3D = w.get_node("WaterTemple")
					if spot == "gym_fountain": cam.global_position = wt2.to_global(Vector3(3.0, 2.3, 4.0)); cam.look_at(wt2.to_global(Vector3(0, 2.7, 0.5)), Vector3.UP); cam.fov = 62
					else: cam.global_position = wt2.to_global(Vector3(1.6, 6.8, 3.0)); cam.look_at(wt2.to_global(Vector3(0, 2.2, 0.5)), Vector3.UP); cam.fov = 60
				elif spot == "gym_fire_flame":
					cam.global_position = gx * Vector3(9.0, 2.2, 7.0); cam.look_at(gx * Vector3(0, 3.5, -2.0), Vector3.UP); cam.fov = 70
				elif spot.ends_with("_statues"):    # (int8dw-1121) the teaching rows from where you practise, looking at the front wall
					cam.global_position = gx * Vector3(0, 2.0, 5.5); cam.look_at(gx * Vector3(0, 1.1, 14.5), Vector3.UP); cam.fov = 80
				elif spot.ends_with("_statues_hi"):
					cam.global_position = gx * Vector3(-9.0, 7.0, -2.0); cam.look_at(gx * Vector3(1.0, 0.5, 12.0), Vector3.UP); cam.fov = 70
				elif spot.ends_with("_top"):
					cam.global_position = gx * Vector3(0, 26.0, 36.0); cam.look_at(gx * Vector3(0, 0, -3.0), Vector3.UP); cam.fov = 70
				else:
					cam.global_position = gx * Vector3(17.0, 1.7, 15.0); cam.look_at(gx * Vector3(-5.0, 2.5, -8.0), Vector3.UP); cam.fov = 82
				for k in 30: await get_tree().process_frame
			"temple_custom":                   # (kitdrip2-1109) any WORLD camera: SHOT_CAM / SHOT_LOOK = "Vector3(x, y, z)", SHOT_FOV
				if OS.get_environment("SHOT_PHASE") != "" and w.daynight: w.daynight.set_phase(float(OS.get_environment("SHOT_PHASE")))   # (skyguide-temple-1115) night stills
				for k in 30: await get_tree().physics_frame
				cam.global_position = str_to_var(OS.get_environment("SHOT_CAM")) if OS.get_environment("SHOT_CAM") != "" else TempleSite.AT + Vector3(8, 40, 12)
				cam.look_at(str_to_var(OS.get_environment("SHOT_LOOK")) if OS.get_environment("SHOT_LOOK") != "" else TempleSite.AT + Vector3(8, 0, 11.9), Vector3.UP)
				cam.fov = float(OS.get_environment("SHOT_FOV")) if OS.get_environment("SHOT_FOV") != "" else 70.0
			"lounge", "lounge_top":           # (kitdrip2-1109) the lounge set (world.gd LOUNGE_POS): from the dais side + from above
				for k in 90: await get_tree().physics_frame
				var lp: Vector3 = w.LOUNGE_POS
				if spot == "lounge":
					var lfw := Vector3(-lp.x, 0, -lp.z).normalized()
					cam.global_position = lp + lfw * 4.2 + Vector3(0, 1.7, 0); cam.look_at(lp + Vector3(0, 0.45, 0), Vector3.UP); cam.fov = 62
				else:
					cam.global_position = lp + Vector3(0.01, 7.5, 0); cam.look_at(lp, Vector3.UP); cam.fov = 60
			"furniture_all", "furniture_all_back":   # (kitdrip2-1109) EVERY data/furniture.json row by id, side by side on the floor at
				# SHOT_FURN_AT (world, default the empty yard SW outside the ring), fronts toward +Z, settled — the contact sheet of the set
				var FU = load("res://scripts/furniture.gd")
				var base: Vector3 = str_to_var(OS.get_environment("SHOT_FURN_AT")) if OS.get_environment("SHOT_FURN_AT") != "" else TempleSite.AT + Vector3(-36.0, 0.05, 30.0)
				var ids: Array = FU.rows().keys()
				var back: Array = ids.filter(func(k): return float(FU.row(k).size[0]) > 1.2)     # couches + the bench behind,
				var front: Array = ids.filter(func(k): return float(FU.row(k).size[0]) <= 1.2)   # the chairs + stool in front
				for row in [[back, -2.6], [front, 0.0]]:
					var widths := 0.0
					for k in row[0]: widths += float(FU.row(k).size[0]) + 0.35
					var x := base.x - widths * 0.5
					for k in row[0]:
						var wk := float(FU.row(k).size[0])
						if not Props._props.has("shot_" + k):      # (once: the _back spot reuses the same set)
							FU.spawn(w, k, Transform3D(Basis(), Vector3(x + wk * 0.5, base.y + 0.01, base.z + float(row[1]) - (float(FU.row(k).size[2]) * 0.5 if row[1] < 0.0 else 0.0))), "shot_" + k)
						x += wk + 0.35
				for k in 120: await get_tree().physics_frame
				if spot == "furniture_all":
					cam.global_position = base + Vector3(0, 2.4, 5.2); cam.look_at(base + Vector3(0, 0.35, -1.3), Vector3.UP); cam.fov = 72
				else:
					cam.global_position = base + Vector3(3.0, 2.2, -4.5); cam.look_at(base + Vector3(0, 0.45, 0), Vector3.UP); cam.fov = 70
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
			"sonic_gun_close":                          # (sonic-1110) the working SONIC-1 on its pedestal, close from its AURELION side (+Z):
				var sg = SonicCells.station(w)            # pistol size, the lettering, the cell's charge hoops (7 of 10 lit)
				sg.test_op("set_cell", [7])
				for k in 30: await get_tree().physics_frame
				var gp: Vector3 = sg.gun.global_position
				cam.global_position = gp + sg.gun.global_basis * Vector3(-0.05, 0.12, 0.55); cam.look_at(gp + sg.gun.global_basis * Vector3(0, 0.13, 0), Vector3.UP); cam.fov = 40
			"sonic_bench", "sonic_bench_close":         # (props-1108) the SONIC-1 + its charging bench (Zeke's cells + docks)
				var ss = SonicCells.station(w)
				if spot == "sonic_bench_close":                   # different charge levels, so the glass cores read
					for kv in [[0, "small", 2], [1, "small", 10], [2, "medium", 8], [3, "large", 20], [4, "xl", 50]]: ss.test_op("set_kind", kv)
				for k in 30: await get_tree().physics_frame
				if spot == "sonic_bench": cam.global_position = ss.to_global(Vector3(1.2, 1.7, 2.6)); cam.look_at(ss.to_global(Vector3(1.2, 0.95, 0)), Vector3.UP); cam.fov = 50
				else: cam.global_position = ss.to_global(Vector3(1.55, 1.25, 1.0)); cam.look_at(ss.to_global(Vector3(1.55, 0.9, 0)), Vector3.UP); cam.fov = 55
			"soccer":                                   # (props-1108) the soccer pitch beside the play corner
				var sp = w.get_node("PlayCorner/SoccerPitch")
				for k in 30: await get_tree().physics_frame
				cam.global_position = sp.to_global(Vector3(-1.0, 3.2, 6.0)); cam.look_at(sp.to_global(Vector3(0.6, 0.2, 0)), Vector3.UP); cam.fov = 60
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
				cam.global_position = TempleSite.AT + Vector3(2.6, 2.4, 5.0); cam.look_at(TempleSite.AT + Vector3(0, 2.6, 0), Vector3.UP)
			"night":
				w.daynight.set_phase(0.74)
				cam.global_position = TempleSite.AT + Vector3(6.0, 2.6, 12.0); cam.look_at(TempleSite.AT + Vector3(0, 2.4, 0), Vector3.UP)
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
				cam.global_position = TempleSite.AT + Vector3(0, 1.3, 9.6); cam.look_at(TempleSite.AT + Vector3(0, 1.2, 8.0), Vector3.UP)
			"eyes":                      # faces turned away a little: do the eyes find the camera?
				for i in 2:
					var aid: String = ["base_male", "sendagaya_shino"][i]
					var ra = Net._ensure_remote(970 + i, aid); ra.set_look(aid, 1.74)
					var base := Vector3(-0.35 + i * 0.7, 0, 8.0)
					var hp := base + Vector3(0, 1.62, 0)
					ra.set_target(Transform3D(Basis(Vector3.UP, PI + (0.35 if i == 0 else -0.35)), hp), Transform3D(Basis(), base + Vector3(0.25, 0.9, 0)), Transform3D(Basis(), base + Vector3(-0.25, 0.9, 0)))
				cam.global_position = TempleSite.AT + Vector3(0, 1.6, 9.3); cam.look_at(TempleSite.AT + Vector3(0, 1.58, 8.0), Vector3.UP); cam.fov = 40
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
				cam.global_position = TempleSite.AT + Vector3(0, 1.4, 11.4); cam.look_at(TempleSite.AT + Vector3(0, 1.0, 8.0), Vector3.UP)
			"city_temple":                                       # POWERS 10-25: the skyline seen from the north yard
				cam.global_position = TempleSite.AT + Vector3(6, 2.0, -40); cam.look_at(Vector3(0, 30, -170), Vector3.UP)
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
			"car", "car_side", "car_kiosk", "car_night", "car_window":          # CLIENT 10-31: the city car's look (paint/chrome/glass/rubber)
				var cy5 = w.get_node("City")
				if spot == "car_night" and w.daynight:
					w.daynight.set_phase(0.62)
					for k in 400: await get_tree().process_frame   # the probe re-captures the night street
				var cp: Vector3 = cy5.car.global_position + Vector3(0, 0.7, 0)
				var off: Vector3 = {"car": Vector3(-3.6, 0.3, -4.4), "car_side": Vector3(-5.2, 0.4, 0.3), "car_window": Vector3(-1.9, 0.85, 0.5),
					"car_kiosk": Vector3(-9.5, 1.6, 9.5), "car_night": Vector3(-3.6, 0.3, -4.4)}[spot]
				cam.global_position = cp + off; cam.look_at(cp + (Vector3(-2.0, -0.3, 1.5) if spot == "car_kiosk" else (Vector3(0.3, -0.05, 0.2) if spot == "car_window" else Vector3.ZERO)), Vector3.UP)
			"lumen_street", "lumen_swing", "lumen_rooftop", "lumen_night", "lumen_market", "lumen_car", "lumen_noon", "lumen_dusk_high", "lumen_holo", "lumen_garden", "lumen_custom", "city1_skyline_day", "city1_skyline_dusk", "city1_far_day", "city1_far_dusk", "city1_holo_tower", "city1_holo_tower_dusk", "city1_board", "city1_board_dusk", "city1_roofholo", "city1_roof_down", "wh_bank_city", "wh_bank_water", "wh_under", "wh_splash", "wh_bank_dusk", "wh_street_day", "lobby4_desk", "lobby4_desk34", "lobby4_div0", "lobby4_div1", "lobby4_div2", "lobby4_div3", "lobby4_wide", "lobby4_desk_night", "lobby4_desk34_night", "lobby4_div0_night", "lobby4_div1_night", "lobby4_div2_night", "lobby4_div3_night", "lobby4_wide_night", "holofix_ad_near", "holofix_ad_near_dusk", "holofix_ad_far", "holofix_ad_far_dusk", "holofix_ad_plaza", "holofix_ad_plaza_dusk", "holofix_board_close", "holofix_board_close_dusk", "adfix_plaza", "adfix_plaza_dusk", "adfix_avenue", "adfix_avenue_dusk", "adfix_far", "adfix_far_dusk", "adfix_cross", "adfix_cross_dusk", "aurspace_top", "aurspace_top2", "aurspace_street", "aurspace_street2", "aurspace_interstate", "aurspace_interstate_dusk", "bkit_wide_day", "bkit_wide_dusk", "bkit_23", "bkit_23_dusk", "bkit_lobby", "bkit_lobby_dusk", "kit_door", "kit_door_dusk", "bkit_valet", "bkit_valet_dusk", "bkit_arcade", "bkit_arcade_dusk", "bkit_crown", "bkit_holopad", "bkit_garden", "bkit_antenna", "bkit_terrace", "bkit_skywalk", "bkit_arrive", "bkit_sidewalk", "road_straight", "road_side", "road_cross", "road_tee", "road_turn", "road_top", "road_straight_dusk", "road_cross_dusk", "road_turn_dusk", "road_tee_dusk", "road_arrows", "road_precinct", "road_interstate", "road_kowloon", "donut_street", "donut_street_dusk", "donut_sky", "donut_sky_dusk", "donut_back", "donut_close", "lb5_wide", "lb5_center", "lb5_desk_front", "lb5_desk", "lb5_pc", "sm_door", "sm_desk", "sm_close", "ab_outside", "ab_outside_dusk", "ab_door", "ab_desk", "ab_stair", "ab_mezz", "ab_wide", "ad_door", "ad_desk", "ad_recept", "ad_back", "ad_lounge", "ad_wall", "sky_walk", "sky_walk_top", "sky_lobby", "sky_street_cab", "sky_lobby_door", "sky_couch":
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
					"lumen_dusk_high": [0.5, Vector3(-60, 95, 110), Vector3(0, 10, -10), 0, Vector3(3, 98, 30)],
					# (city1-1107) the graded skyline + the hologram boards, day (0.3) vs dusk (0.55) — Aurelion at City-local (18.75, −244)
					"city1_skyline_day": [0.3, Vector3(-70, 70, -110), Vector3(20, 380, -244), -1, Vector3.ZERO],
					"city1_skyline_dusk": [0.55, Vector3(-70, 70, -110), Vector3(20, 380, -244), -1, Vector3.ZERO],
					"city1_far_day": [0.3, Vector3(40, 25, -385), Vector3(30, 380, -220), -1, Vector3.ZERO],
					"city1_far_dusk": [0.55, Vector3(40, 25, -385), Vector3(30, 380, -220), -1, Vector3.ZERO],
					"city1_holo_tower": [0.3, Vector3(36, 70, -199), Vector3(16.75, 72, -226), -1, Vector3.ZERO],
					"city1_holo_tower_dusk": [0.55, Vector3(36, 70, -199), Vector3(16.75, 72, -226), -1, Vector3.ZERO],
					"city1_board": [0.3, Vector3(-73, 7, -47), Vector3(-86, 8, -56), -1, Vector3.ZERO],
					"city1_board_dusk": [0.55, Vector3(-73, 7, -47), Vector3(-86, 8, -56), -1, Vector3.ZERO],
					# (holofix-1107) the ROOFTOP EAT HERE ad from street level: near = the arrival plaza (~30 m), far = the plaza's east end
					# (~85 m; from the temple yard Lumen is its skyline stand-in), plaza = the avenue's south end looking back (its side); the freestanding board up close (no pole, the solid panel)
					"holofix_ad_near": [0.3, Vector3(2, 1.7, 84), Vector3(-20.5, 31, 55), -1, Vector3.ZERO],
					"holofix_ad_near_dusk": [0.55, Vector3(2, 1.7, 84), Vector3(-20.5, 31, 55), -1, Vector3.ZERO],
					"holofix_ad_far": [0.3, Vector3(58, 1.7, 92), Vector3(-20.5, 30, 55), -1, Vector3.ZERO],
					"holofix_ad_far_dusk": [0.55, Vector3(58, 1.7, 92), Vector3(-20.5, 30, 55), -1, Vector3.ZERO],
					"holofix_ad_plaza": [0.3, Vector3(3, 1.7, 28), Vector3(-20.5, 30, 55), -1, Vector3.ZERO],
					"holofix_ad_plaza_dusk": [0.55, Vector3(3, 1.7, 28), Vector3(-20.5, 30, 55), -1, Vector3.ZERO],
					"holofix_board_close": [0.3, Vector3(-74, 3.5, -50), Vector3(-86, 7.5, -56), -1, Vector3.ZERO],
					"holofix_board_close_dusk": [0.55, Vector3(-74, 3.5, -50), Vector3(-86, 7.5, -56), -1, Vector3.ZERO],
					# (adfix-1107) the rooftop ad, BIGGER: the same cameras before/after — plaza = the arrival point (~35 m), avenue = the
					# avenue's mouth looking back north-west (~58 m, its back face), far = the plaza's far east end (~120 m), cross = the
					# east cross street (~110 m); aimed at the roof (-19, 36, 52), the close two at the words (y 42)
					"adfix_plaza": [0.3, Vector3(2, 1.7, 82), Vector3(-19, 42, 52), -1, Vector3.ZERO],
					"adfix_plaza_dusk": [0.55, Vector3(2, 1.7, 82), Vector3(-19, 42, 52), -1, Vector3.ZERO],
					"adfix_avenue": [0.3, Vector3(3, 1.7, 20), Vector3(-19, 42, 52), -1, Vector3.ZERO],
					"adfix_avenue_dusk": [0.55, Vector3(3, 1.7, 20), Vector3(-19, 42, 52), -1, Vector3.ZERO],
					"adfix_far": [0.3, Vector3(85, 1.7, 100), Vector3(-19, 36, 52), -1, Vector3.ZERO],
					"adfix_far_dusk": [0.55, Vector3(85, 1.7, 100), Vector3(-19, 36, 52), -1, Vector3.ZERO],
					"adfix_cross": [0.3, Vector3(85, 1.7, 33.5), Vector3(-19, 36, 52), -1, Vector3.ZERO],
					"adfix_cross_dusk": [0.55, Vector3(85, 1.7, 33.5), Vector3(-19, 36, 52), -1, Vector3.ZERO],
					"city1_roofholo": [0.55, Vector3(2, 46, 30), Vector3(-7.46, 48.4, 17.7), -1, Vector3.ZERO],
					"city1_roof_down": [0.3, Vector3(150, 300, -150), Vector3(20, 520, -244), -1, Vector3.ZERO],
					# (waterhaze-1107) the river (City-local: banks z −410 / −490, surface y −0.6, channel −427…−473) + the day skyline
					"wh_bank_city": [0.3, Vector3(-30, 2.2, -404), Vector3(10, 90, -150), -1, Vector3.ZERO],
					"wh_street_day": [0.3, Vector3(2.5, 1.7, 84), Vector3(0, 40, -300), -1, Vector3.ZERO],
					"wh_bank_water": [0.3, Vector3(40, 2.4, -406), Vector3(70, -3.0, -445), -1, Vector3.ZERO],
					"wh_bank_dusk": [0.55, Vector3(40, 2.4, -406), Vector3(70, -3.0, -445), -1, Vector3.ZERO],
					"wh_under": [0.3, Vector3(40, -2.0, -446), Vector3(70, -2.6, -452), -1, Vector3.ZERO],
					"wh_splash": [0.3, Vector3(40.0, 0.5, -413.2), Vector3(41.6, -0.4, -416.5), -1, Vector3.ZERO],
					# (lobby-1107) the Aurelion lobby: the U desk (front + 3/4), each division alcove, the back wall wide — day 0.3 / night 0.72
					"lobby4_desk": [0.3, Vector3(18.35, 1.7, -240.4), Vector3(13.15, 0.9, -244), -1, Vector3.ZERO],
					"lobby4_desk34": [0.3, Vector3(20.35, 2.6, -247.4), Vector3(13.35, 0.7, -243.8), -1, Vector3.ZERO],
					"lobby4_div0": [0.3, Vector3(9.55, 2.05, -250.6), Vector3(9.15, 2.0, -256), -1, Vector3.ZERO],
					"lobby4_div1": [0.3, Vector3(12.75, 2.05, -250.6), Vector3(12.35, 2.0, -256), -1, Vector3.ZERO],
					"lobby4_div2": [0.3, Vector3(15.95, 2.05, -250.6), Vector3(15.55, 2.0, -256), -1, Vector3.ZERO],
					"lobby4_div3": [0.3, Vector3(19.15, 2.05, -250.6), Vector3(18.75, 2.0, -256), -1, Vector3.ZERO],
					"lobby4_wide": [0.3, Vector3(21.35, 2.8, -246), Vector3(13.75, 1.6, -255.5), -1, Vector3.ZERO],
					"lobby4_desk_night": [0.72, Vector3(18.35, 1.7, -240.4), Vector3(13.15, 0.9, -244), -1, Vector3.ZERO],
					"lobby4_desk34_night": [0.72, Vector3(20.35, 2.6, -247.4), Vector3(13.35, 0.7, -243.8), -1, Vector3.ZERO],
					"lobby4_div0_night": [0.72, Vector3(9.55, 2.05, -250.6), Vector3(9.15, 2.0, -256), -1, Vector3.ZERO],
					"lobby4_div1_night": [0.72, Vector3(12.75, 2.05, -250.6), Vector3(12.35, 2.0, -256), -1, Vector3.ZERO],
					"lobby4_div2_night": [0.72, Vector3(15.95, 2.05, -250.6), Vector3(15.55, 2.0, -256), -1, Vector3.ZERO],
					"lobby4_div3_night": [0.72, Vector3(19.15, 2.05, -250.6), Vector3(18.75, 2.0, -256), -1, Vector3.ZERO],
					"lobby4_wide_night": [0.72, Vector3(21.35, 2.8, -246), Vector3(13.75, 1.6, -255.5), -1, Vector3.ZERO],
					# (aurspace-1107) Aurelion's future base: steep looks down on the cleared plaza (fog off, 50° lens), the plaza at eye
					# height, the skyline from the interstate's deck (9 m) — Aurelion's lot centre (18.75, −244)
					"aurspace_top": [0.3, Vector3(-40, 330, -300), Vector3(18.75, 0, -244), -1, Vector3.ZERO],
					"aurspace_top2": [0.3, Vector3(80, 330, -185), Vector3(18.75, 0, -244), -1, Vector3.ZERO],
					"aurspace_street": [0.3, Vector3(-22, 1.7, -203), Vector3(14, 6, -246), -1, Vector3.ZERO],
					"aurspace_street2": [0.3, Vector3(60, 3.0, -285), Vector3(20, 8, -244), -1, Vector3.ZERO],
					"aurspace_interstate": [0.3, Vector3(10, 11, -335), Vector3(5, 260, -235), -1, Vector3.ZERO],
					"aurspace_interstate_dusk": [0.55, Vector3(10, 11, -335), Vector3(5, 260, -235), -1, Vector3.ZERO],
					# (bkit-1107) THE BUILDING GALLERY (building_gallery.gd, City-local slab centre (930, 0, 765), the row at z 805): the kit's demo row, its bases, roofs, the 23-storey stack
					"bkit_wide_day": [0.3, Vector3(930, 120, 475), Vector3(930, 120, 805), -1, Vector3.ZERO],
					"bkit_wide_dusk": [0.56, Vector3(930, 120, 475), Vector3(930, 120, 805), -1, Vector3.ZERO],
					"bkit_23": [0.3, Vector3(804, 30, 685), Vector3(734, 70, 805), -1, Vector3.ZERO],
					"bkit_23_dusk": [0.58, Vector3(804, 30, 685), Vector3(734, 70, 805), -1, Vector3.ZERO],
					"bkit_lobby_dusk": [0.6, Vector3(750, 2.2, 765), Vector3(734, 6, 793), -1, Vector3.ZERO],
					"bkit_lobby": [0.3, Vector3(750, 2.2, 765), Vector3(734, 6, 793), -1, Vector3.ZERO],
					# (kitdrip-1109) the kit DOOR on A1's lobby (frontage −Z: the door's face at z ≈ 792.5), close + dusk
					"kit_door": [0.3, Vector3(737.5, 1.8, 784.0), Vector3(734, 1.9, 793), -1, Vector3.ZERO],
					"kit_door_dusk": [0.6, Vector3(737.5, 1.8, 784.0), Vector3(734, 1.9, 793), -1, Vector3.ZERO],
					"bkit_valet": [0.3, Vector3(812, 3, 763), Vector3(790, 5, 787), -1, Vector3.ZERO],
					"bkit_valet_dusk": [0.6, Vector3(812, 3, 763), Vector3(790, 5, 787), -1, Vector3.ZERO],
					"bkit_arcade": [0.3, Vector3(916, 2.4, 767), Vector3(902, 4, 793), -1, Vector3.ZERO],
					"bkit_arcade_dusk": [0.6, Vector3(916, 2.4, 767), Vector3(902, 4, 793), -1, Vector3.ZERO],
					"bkit_crown": [0.45, Vector3(779, 135, 760), Vector3(734, 128, 805), -1, Vector3.ZERO],
					"bkit_holopad": [0.45, Vector3(820, 200, 770), Vector3(790, 181, 805), -1, Vector3.ZERO],
					"bkit_garden": [0.45, Vector3(1142, 100, 785), Vector3(1126, 89, 805), -1, Vector3.ZERO],
					"bkit_antenna": [0.45, Vector3(975, 305, 700), Vector3(902, 300, 805), -1, Vector3.ZERO],
					"bkit_terrace": [0.45, Vector3(984, 76, 773), Vector3(958, 62, 805), -1, Vector3.ZERO],
					"bkit_skywalk": [0.5, Vector3(828, 112, 750), Vector3(818, 127, 805), -1, Vector3.ZERO],
					"bkit_arrive": [0.3, Vector3(930, 4.5, 722), Vector3(930, 40, 805), -1, Vector3.ZERO],
					"bkit_sidewalk": [0.3, Vector3(876, 2, 759), Vector3(826, 0.5, 771), -1, Vector3.ZERO],
					# (roads-1107) the painted streets: a straight with lanes, a parking street, a 4-way, the donut T, a turn, top-down
					"road_straight": [0.3, Vector3(3.2, 1.8, -84.0), Vector3(0.5, 0.4, -112.0), -1, Vector3.ZERO],
					"road_straight_dusk": [0.5, Vector3(3.2, 1.8, -84.0), Vector3(0.5, 0.4, -112.0), -1, Vector3.ZERO],
					"road_arrows": [0.3, Vector3(4.5, 2.4, -124.0), Vector3(2.0, 0.0, -141.0), -1, Vector3.ZERO],
					"road_side": [0.3, Vector3(-36.0, 1.7, -60.0), Vector3(-37.5, 0.3, -110.0), -1, Vector3.ZERO],
					"road_cross": [0.3, Vector3(51.0, 11.0, -25.0), Vector3(37.5, 0.0, -40.5), -1, Vector3.ZERO],
					"road_cross_dusk": [0.5, Vector3(51.0, 11.0, -25.0), Vector3(37.5, 0.0, -40.5), -1, Vector3.ZERO],
					"road_tee": [0.3, Vector3(12.0, 10.0, -98.0), Vector3(0.0, 0.0, -115.0), -1, Vector3.ZERO],
					"road_tee_dusk": [0.5, Vector3(12.0, 10.0, -98.0), Vector3(0.0, 0.0, -115.0), -1, Vector3.ZERO],
					"road_turn": [0.3, str_to_var(OS.get_environment("ROAD_TURN_CAM")) if OS.get_environment("ROAD_TURN_CAM") != "" else Vector3(-93.0, 9.0, -283.0), str_to_var(OS.get_environment("ROAD_TURN_LOOK")) if OS.get_environment("ROAD_TURN_LOOK") != "" else Vector3(-72.0, 0.0, -302.0), -1, Vector3.ZERO],
					"road_turn_dusk": [0.5, str_to_var(OS.get_environment("ROAD_TURN_CAM")) if OS.get_environment("ROAD_TURN_CAM") != "" else Vector3(-93.0, 9.0, -283.0), str_to_var(OS.get_environment("ROAD_TURN_LOOK")) if OS.get_environment("ROAD_TURN_LOOK") != "" else Vector3(-72.0, 0.0, -302.0), -1, Vector3.ZERO],
					"road_precinct": [0.3, Vector3(196.0, 4.0, 38.0), Vector3(240.0, 0.0, 50.0), -1, Vector3.ZERO],
					"road_interstate": [0.3, Vector3(-60.0, 12.5, -342.0), Vector3(-20.0, 9.0, -336.0), -1, Vector3.ZERO],
					"road_kowloon": [0.3, Vector3(-166.0, 7.0, -48.0), Vector3(-174.0, 0.0, -61.0), -1, Vector3.ZERO],
					# (donut-1110, DK-31) the circular hologram in the donut's hole (ring centre City-local (0, 98, −133)): from the avenue
					# (street level, south), from the avenue's sky lane (a car held in the hole), from the north (the back face reads), close in (the fade)
					"donut_street": [0.3, Vector3(2.0, 1.7, 40.0), Vector3(0.0, 98.0, -133.0), -1, Vector3.ZERO],
					"donut_street_dusk": [0.68, Vector3(2.0, 1.7, 40.0), Vector3(0.0, 98.0, -133.0), -1, Vector3.ZERO],
					"donut_sky": [0.3, Vector3(3.0, 99.0, -45.0), Vector3(0.0, 98.0, -133.0), 0, Vector3(3.0, 98.0, -118.0)],
					"donut_sky_dusk": [0.68, Vector3(3.0, 99.0, -45.0), Vector3(0.0, 98.0, -133.0), 0, Vector3(3.0, 98.0, -118.0)],
					"donut_back": [0.3, Vector3(-2.0, 1.7, -290.0), Vector3(0.0, 98.0, -133.0), -1, Vector3.ZERO],
					"donut_close": [0.3, Vector3(4.0, 98.0, -113.0), Vector3(0.0, 98.0, -133.0), -1, Vector3.ZERO],
					"road_top": [0.3, Vector3(15.0, 430.0, -115.0), Vector3(15.0, 0.0, -116.0), -1, Vector3.ZERO],
					# (lobby5b-1114, DK-28) the Aurelion lobby: in from the door, the centerpiece, the desk's front, the 3 stations, a computer
					"lb5_wide": [0.3, Vector3(19.5, 1.7, -233.0), Vector3(15.5, 3.2, -244.0), -1, Vector3.ZERO],
					"lb5_center": [0.3, Vector3(21.2, 2.0, -239.8), Vector3(17.75, 3.6, -244.0), -1, Vector3.ZERO],
					"lb5_desk_front": [0.3, Vector3(17.3, 1.75, -241.2), Vector3(14.25, 1.6, -244.0), -1, Vector3.ZERO],
					"lb5_desk": [0.3, Vector3(12.4, 1.75, -242.9), Vector3(14.2, 1.3, -244.0), -1, Vector3.ZERO],
					"lb5_pc": [0.3, Vector3(12.5, 0.75, -243.0), Vector3(13.75, 0.12, -244.0), -1, Vector3.ZERO],
					# (sonicmono-1114, DK-28) the SONIC-1 MONUMENT: from just inside the door, from the receptionist's spot in the U, close at its plinth
					# (aurbase-1114, DK-24/28) THE 75 m BASE: the street face, inside the vestibule, the desk, the grand stair, the mezzanine, wide
					# (aurdesk-1114, DK-28) the desk OUT in the grand hall + the warm materials: in from the vestibule (monument + desk), at the
					# counter, the receptionist's view (street + lounge), behind the desk to the lobby door, the lounge's walnut field, a wall
					"ad_door": [0.3, Vector3(14.25, 1.7, -211.5), Vector3(18.75, 1.3, -225.5), -1, Vector3.ZERO],
					"ad_desk": [0.3, Vector3(15.0, 1.75, -220.0), Vector3(18.75, 1.1, -225.4), -1, Vector3.ZERO],
					"ad_recept": [0.3, Vector3(19.4, 1.6, -226.6), Vector3(18.75, 2.6, -214.0), -1, Vector3.ZERO],
					"ad_back": [0.3, Vector3(25.2, 2.2, -230.4), Vector3(18.75, 1.0, -225.0), -1, Vector3.ZERO],
					"ad_lounge": [0.3, Vector3(33.0, 2.4, -230.0), Vector3(41.5, 0.2, -223.0), -1, Vector3.ZERO],
					"ad_wall": [0.3, Vector3(44.0, 2.0, -232.0), Vector3(55.9, 2.0, -245.0), -1, Vector3.ZERO],
					"ab_outside": [0.3, Vector3(48.0, 7.0, -168.0), Vector3(18.75, 10.0, -222.0), -1, Vector3.ZERO],
					"ab_outside_dusk": [0.78, Vector3(48.0, 7.0, -168.0), Vector3(18.75, 10.0, -222.0), -1, Vector3.ZERO],
					"ab_door": [0.3, Vector3(18.75, 1.7, -211.0), Vector3(18.75, 6.0, -232.0), -1, Vector3.ZERO],
					"ab_desk": [0.3, Vector3(19.5, 1.7, -235.0), Vector3(13.6, 1.2, -244.0), -1, Vector3.ZERO],
					"ab_stair": [0.3, Vector3(24.25, 1.7, -254.0), Vector3(24.25, 7.0, -272.0), -1, Vector3.ZERO],
					"ab_mezz": [0.3, Vector3(-12.6, 9.8, -226.0), Vector3(18.75, 3.5, -219.0), -1, Vector3.ZERO],
					"ab_wide": [0.3, Vector3(47.0, 9.9, -273.0), Vector3(18.75, 3.0, -222.0), -1, Vector3.ZERO],
					"sm_door": [0.3, Vector3(18.75, 1.7, -232.6), Vector3(17.75, 3.0, -244.0), -1, Vector3.ZERO],
					"sm_desk": [0.3, Vector3(12.6, 1.7, -244.6), Vector3(17.75, 2.6, -244.0), -1, Vector3.ZERO],
					"sm_close": [0.3, Vector3(21.0, 1.7, -240.6), Vector3(17.75, 2.5, -244.0), -1, Vector3.ZERO],
					# (lobby5b-1114, DK-112) the open-top skywalk E1 (towers 2 ↔ 3, 206 m), its door, the sky lobby + lift core, the street cab
					"sky_walk": [0.3, Vector3(94.5, 207.5, -252.0), Vector3(93.75, 207.2, -215.0), -1, Vector3.ZERO],
					"sky_walk_top": [0.3, Vector3(104.0, 224.0, -262.0), Vector3(93.75, 206.0, -232.0), -1, Vector3.ZERO],
					"sky_lobby_door": [0.3, Vector3(93.75, 207.5, -224.0), Vector3(93.75, 207.0, -210.0), -1, Vector3.ZERO],
					"sky_lobby": [0.3, Vector3(98.5, 207.6, -215.5), Vector3(93.75, 206.6, -209.5), -1, Vector3.ZERO],
					"sky_couch": [0.3, Vector3(96.0, 207.7, -212.5), Vector3(101.75, 206.3, -207.0), -1, Vector3.ZERO],
					"sky_street_cab": [0.3, Vector3(95.0, 1.7, -226.0), Vector3(93.75, 1.6, -217.0), -1, Vector3.ZERO],
					"lumen_custom": [float(OS.get_environment("SHOT_PHASE")) if OS.get_environment("SHOT_PHASE") != "" else 0.3, str_to_var(OS.get_environment("SHOT_CAM")) if OS.get_environment("SHOT_CAM") != "" else Vector3(0, 400, -100),
						str_to_var(OS.get_environment("SHOT_LOOK")) if OS.get_environment("SHOT_LOOK") != "" else Vector3(0, 0, -101), -1, Vector3.ZERO]}[spot]   # (stage-1105) any camera: SHOT_CAM / SHOT_LOOK = "Vector3(x, y, z)" City-local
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
				# (stage2-1105) the PLAYER stands in Lumen under the camera: perf-1105's destination LOD draws the full city only for
				# a player IN Lumen — from the temple every lumen_* still showed the skyline stand-in (no tower boards, no labels)
				var pl_l := Vector3(cam_l.x, 0.3, cam_l.z)
				if spot.begins_with("holofix_") or spot.begins_with("adfix_") or spot.begins_with("donut_"):                   # (holofix-1107) street-level cameras: the player 2 m BEHIND the camera, not round it
					var back := Vector3(cam_l.x - look_l.x, 0.0, cam_l.z - look_l.z).normalized() * 2.0
					pl_l += back
				w.player.global_position = cy6.to_global(pl_l); w.player.velocity = Vector3.ZERO
				w.player.set_physics_process(false)                # (hold still: no falling through a roof the stand-in isn't)
				if OS.get_environment("SHOT_NO_PLAYER") == "1":    # (smallfix-1109) close-ups inside small rooms (the lift car): my own body out of frame
					for n7 in w.player.find_children("*", "GeometryInstance3D", true, false): (n7 as GeometryInstance3D).visible = false
				for k6 in 150: await get_tree().process_frame
				print("[shot] lumen_state ", cy6.get("lod_state"), " ", spot)
				if spot == "lumen_custom" and OS.get_environment("SHOT_STAGE") == "1":     # (stage-1105) the roof stage up + a song
					if not Net.stage_on: Net.do_action("stage_on")
					for k in 30: await get_tree().process_frame
					DJ.mixer_cmd({"deck": 0, "do": "load", "song": "be_my_one"}); DJ.mixer_cmd({"deck": 0, "do": "play"})
					for k in 90: await get_tree().process_frame
				cam.global_position = cy6.to_global(cam_l); cam.look_at(cy6.to_global(look_l), Vector3.UP)
				if spot.begins_with("aurspace_top"):           # (aurspace-1107) a clear look down: no fog, a 50° lens
					cam.fov = 50.0
					var we6 := get_tree().root.find_children("*", "WorldEnvironment", true, false)
					for e6 in we6: if (e6 as WorldEnvironment).environment: (e6 as WorldEnvironment).environment.fog_enabled = false; (e6 as WorldEnvironment).environment.volumetric_fog_enabled = false
					for k in 20: await get_tree().process_frame
				for kv in OS.get_environment("SHOT_ENV").split(",", false):     # (waterhaze-1107) A/B: SHOT_ENV="fog_density=0,glow_enabled=false"
					var we7 := get_viewport().find_world_3d().environment
					var pr7 := kv.split("="); we7.set(pr7[0], str_to_var(pr7[1])); print("[shot] env ", pr7[0], " = ", we7.get(pr7[0]))
				if spot == "wh_splash" and big6.get("river") and big6.river.has_method("hand_splash"):   # (waterhaze-1107) a hand slap, mid-spray
					for k in 30: await get_tree().process_frame
					var t7 := Time.get_ticks_msec()
					print("[shot] splash ", big6.river.hand_splash(cy6.to_global(Vector3(41.6, -0.6, -416.5)), 3.2))
					for k in 6: await get_tree().process_frame
					print("[shot] splash 6 frames took ", Time.get_ticks_msec() - t7, " ms")
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png(outdir.path_join(spot + ".png"))
					print("SHOT SAVED ", spot); continue
				var lap6 = get_tree().get_first_node_in_group("dj_laptop")
				if spot == "lumen_custom" and OS.get_environment("SHOT_LAPTOP") == "1" and lap6:   # (stage2-1105 S5) the DJ laptop ON: the REAL screen
					print("[shot] laptop on: ", lap6.set_on(true))
					var mx6: Node3D = lap6.get_parent()                 # from the DJ's spot behind the shelf (mixer-local: the DJ faces +Z)
					cam.global_position = mx6.to_global(Vector3(0.75, 1.75, -1.6)); cam.look_at(mx6.to_global(Vector3(1.35, 1.7, -0.65)), Vector3.UP)
					print("[shot] laptop at ", lap6.global_position, " cam ", cam.global_position)
					for k in 90: await get_tree().process_frame
					print("[shot] laptop ", JSON.stringify(lap6.describe().erase("sample_rows") if false else lap6.describe()))
			_ when spot.begins_with("streetcar_"):
				# VEHICLES 11-05: a parked street car close up — streetcar_<near|far|in>_<model>[_tint] (far = the old look: the
				# far tier forced at 3 m; in = beside the driver's window looking in; _tint = a red-tinted Kowloon one)
				var cyc = w.get_node("City")
				var bigc = cyc.get("big")
				while bigc == null or not bigc.built:
					await get_tree().process_frame; bigc = cyc.get("big")
				var pc: PackedStringArray = spot.split("_")
				var modec: String = pc[1]; var mc: String = pc[2] if pc.size() > 2 else "taxi"
				if pc.size() > 3 and pc[3] == "suv": mc += "_suv"
				var want_tint: bool = spot.ends_with("_tint")
				var lod = bigc.car_lod
				var ic := -1
				for i in bigc.cars.size():
					var cc: Dictionary = bigc.cars[i]
					if cc.model == mc and (cc.at as Vector3).y < 1.0 and (((cc.tint as Color) != Color.WHITE) == want_tint): ic = i; break
				if ic < 0 or lod == null: print("[shot] no car ", spot); continue
				var cc: Dictionary = bigc.cars[ic]
				var xfc: Transform3D = bigc.global_transform * Transform3D(Basis(Vector3.UP, float(cc.yaw)), cc.at)
				if w.daynight: w.daynight.set_phase(0.42)
				while not lod.loaded(): await get_tree().process_frame
				w.player.global_position = xfc * Vector3(-3.5, 0.2, -5.5); w.player.velocity = Vector3.ZERO   # (in the city: perf-1105's stand-in hides it from outside)
				for k in 30: await get_tree().physics_frame
				lod.viewer = Vector3(1e6, 0, 1e6) if modec == "far" else null
				lod.tick()
				if modec == "top":
					cam.global_position = xfc * Vector3(0.01, 14.0, 6.0); cam.look_at(xfc.origin, Vector3.UP)
				elif modec == "in":
					cam.global_position = xfc * Vector3(-1.75, 1.5, 0.35); cam.look_at(xfc * Vector3(0.4, 0.75, 0.1), Vector3.UP)
				else:
					cam.global_position = xfc * Vector3(-2.7, 1.6, -3.2); cam.look_at(xfc * Vector3(0, 0.7, 0.2), Vector3.UP)
				for k in 20: await get_tree().process_frame
				lod.tick()
				for k in 30: await get_tree().process_frame
			_ when spot.begins_with("fxcar_"):
				# (flycarsfx-1110, VR-230) Zeke's police / fire car LAMPS + EMERGENCY: fxcar_<police|firefighter>_<front|rear>_<day|night>_
				# <normal|call>[_<frame>] — held cruising on its interstate (as flycar_<svc>); call = forced on a call; frame f = the held
				# clock + f × ¼ s (the full-mode bar alternates at 2 Hz: frames 0/1/2 = left / right / left)
				var pt9: PackedStringArray = spot.split("_")
				var svc9: String = pt9[1]; var rear9: bool = pt9[2] == "rear"; var night9: bool = pt9[3] == "night"; var call9: bool = pt9[4] == "call"
				var fr9: int = int(pt9[5]) if pt9.size() > 5 else 0
				var cy9 = w.get_node("City")
				var big9 = cy9.get("big")
				while big9 == null or not big9.built:
					await get_tree().process_frame; big9 = cy9.get("big")
				var sl9 = big9.skylanes
				while not sl9.dressed(): await get_tree().process_frame
				if w.daynight: w.daynight.set_phase(0.95 if night9 else 0.43)
				var k9 := -1
				for kk in sl9.cars.size(): if sl9.cars[kk].model == svc9: k9 = kk
				sl9.FX.force_call[k9] = call9
				var dim9: Array = sl9.MODELS[svc9]
				var L9: float = float(dim9[1]); var H9: float = float(dim9[2])
				var sp9 := (w as Node3D).get_world_3d().direct_space_state
				# (inbox 11-10: Zeke asked "what is that purple wall the cars are in?" — a tower's magenta glass behind the skyway)
				# search the loop for a cruising moment + a camera side where the line past the car runs to OPEN SKY or down to
				# the STREET (no tower face behind it): every 2 s of the loop × 4 sides, the first that passes wins
				var t9 := -1.0; var cam9: Vector3; var ctr9: Vector3; var behind9 := "?"
				var best9 := [-1.0, Vector3.ZERO, Vector3.ZERO, "tower (no clear background found)"]
				var tq9 := 0.0
				while tq9 < sl9.lap and t9 < 0.0:
					var xa9: Transform3D = sl9.pose(k9, tq9); var xb9: Transform3D = sl9.pose(k9, tq9 + 1.0)
					if absf(xb9.origin.y - xa9.origin.y) < 0.05 and xa9.origin.distance_to(xb9.origin) > 10.0:
						var tt9: float = floorf(tq9 * 2.0) / 2.0 + 0.05 + fr9 * 0.25           # frame 0 = early in the left half's on-phase
						var cx9: Transform3D = sl9.car_world(k9, tt9)
						var c9: Vector3 = cx9 * Vector3(0, H9 * 0.45, 0)
						for side9 in [-1.0, 1.0, -1.6, 1.6]:
							var cm9: Vector3 = cx9 * (Vector3(side9 * L9 * 0.55, H9 * 0.7, L9 * 1.1) if rear9 else Vector3(side9 * L9 * 0.6, H9 * 0.9 + 0.8, -L9 * 1.0))
							var rq9 := PhysicsRayQueryParameters3D.create(c9, cm9 + (cm9 - c9).normalized() * 6.0)
							rq9.exclude = [(sl9.cars[k9].body as CollisionObject3D).get_rid()]
							if not sp9.intersect_ray(rq9).is_empty(): continue
							var back9 := PhysicsRayQueryParameters3D.create(c9, c9 + (c9 - cm9).normalized() * 700.0)
							back9.exclude = rq9.exclude
							var hb9: Dictionary = sp9.intersect_ray(back9)
							var what9 := "open sky" if hb9.is_empty() else ("the street %.0f m below/behind" % c9.distance_to(hb9.position) if cy9.to_local(hb9.position).y < 4.0 else "")
							if best9[0] < 0.0: best9 = [tt9, cm9, c9, "a building (%s, %.0f m behind)" % [str((hb9.collider as Node).name) if hb9.has("collider") and hb9.collider else "?", c9.distance_to(hb9.position)] if not hb9.is_empty() else "open sky"]
							if what9 != "": t9 = tt9; cam9 = cm9; ctr9 = c9; behind9 = what9; break
					tq9 += 2.0
				if t9 < 0.0: t9 = best9[0]; cam9 = best9[1]; ctr9 = best9[2]; behind9 = best9[3]
				sl9.hold_t = t9
				w.player.global_position = cy9.to_global(Vector3(sl9.pose(k9, t9).origin.x - 30.0, 1.0, sl9.pose(k9, t9).origin.z + 20.0)); w.player.velocity = Vector3.ZERO
				for f9 in 30: await get_tree().physics_frame
				print("[fxshot] %s behind the car: %s" % [spot, behind9])
				for f9 in 60: await get_tree().process_frame
				var fx9 = (sl9.cars[k9].body as Node).get_node_or_null("FX")
				print("[fxshot] %s car %d t %.2f call %s, fx %s lv %s calling %s omni %s" % [svc9, k9, t9, call9, fx9 != null, fx9.last_lv if fx9 else null, fx9.calling if fx9 else null, fx9.omni.visible if fx9 and fx9.omni else null])
				cam.global_position = cam9
				cam.look_at(ctr9, Vector3.UP)
			_ when spot.begins_with("flylight_"):
				# VEHICLES 11-05 (Zeke 11-04: one flying car's head- AND tail-lights were wrong): flylight_<model>_<front|back>[_night][_far]
				# — the car parked on pad 2, the camera 6.5 m off its nose / tail (_far: 90 m off, the far model)
				var cyl = w.get_node("City")
				var bigl = cyl.get("big")
				while bigl == null or not bigl.built:
					await get_tree().process_frame; bigl = cyl.get("big")
				var sll = bigl.skylanes
				while not sll.dressed(): await get_tree().process_frame
				var pl: PackedStringArray = spot.split("_")
				var kl: int = sll.FLEET.find(pl[1])
				if w.daynight: w.daynight.set_phase(0.95 if "night" in spot else 0.43)
				var tl: float = fposmod(float(sll.starts[2]) + sll.DWELL * 0.5 - float(sll.cars[kl].off), sll.lap)
				sll.hold_t = tl
				var cxl: Transform3D = sll.car_world(kl, tl)
				var dl := 90.0 if "_far" in spot else 6.5
				var front: bool = pl[2] == "front"
				var hl: float = float(sll.MODELS[pl[1]][2])
				w.player.global_position = cxl.origin + Vector3(0, 0.3, 0)
				cam.global_position = cxl * Vector3(0.9 if dl < 10.0 else 4.0, hl * 0.6 + (0.6 if dl < 10.0 else 6.0), -dl if front else dl)
				cam.look_at(cxl * Vector3(0, hl * 0.45, 0), Vector3.UP)
				if dl > 10.0: cam.fov = 8.0
				for k in 40: await get_tree().process_frame
			"skyway_pass", "skyway_night":
				# (skyway-1105) THE SKY INTERSTATE: two through cars on Skyway 1 passing each other — one at the north level,
				# one 20 m over it southbound — from beside the corridor (IRIS_SKY_LANE_LIGHTS=1 adds the lane beads)
				var cys = w.get_node("City")
				var bigs = cys.get("big")
				while bigs == null or not bigs.built:
					await get_tree().process_frame; bigs = cys.get("big")
				var sls = bigs.skylanes
				while not sls.dressed(): await get_tree().process_frame
				if w.daynight: w.daynight.set_phase(0.72 if spot == "skyway_night" else 0.43)
				var pair := []
				for k in sls.cars.size():
					if sls.cars[k].has("loop") and int(sls.shuttles[sls.cars[k].loop].lane) == 0: pair.append(k)
				var best_t := 0.0; var best_d := INF
				if pair.size() >= 2:
					var tq := 0.0
					while tq < sls.lap:
						var pa: Vector3 = sls.pose(pair[0], tq).origin; var pb: Vector3 = sls.pose(pair[1], tq).origin
						var dh := Vector2(pa.x - pb.x, pa.z - pb.z).length()
						if dh < best_d and pa.z < -60.0 and pa.z > -250.0 and absf(pa.y - pb.y) > 15.0: best_d = dh; best_t = tq
						tq += 0.25
				sls.hold_t = best_t
				var mid: Vector3 = (sls.pose(pair[0], best_t).origin + sls.pose(pair[1], best_t).origin) * 0.5 if pair.size() >= 2 else Vector3(-37.5, 140, -150)
				# (the player INTO Lumen, under the camera: from outside it, perf-1105's stand-in hides the full city — cars too)
				w.player.global_position = cys.to_global(Vector3(mid.x - 34.0, 1.0, mid.z + 26.0)); w.player.velocity = Vector3.ZERO
				for k in 30: await get_tree().physics_frame
				cam.global_position = cys.to_global(mid + Vector3(-34, 4, 26)); cam.look_at(cys.to_global(mid), Vector3.UP)
				print("[skyshot] Skyway 1 cars %s at t %.1f: horizontal %.1f m apart, at %s / %s" % [pair, best_t, best_d, sls.pose(pair[0], best_t).origin.round() if pair.size() >= 2 else null, sls.pose(pair[1], best_t).origin.round() if pair.size() >= 2 else null])
				for k in 40: await get_tree().process_frame
				for k in pair: print("[skyshot] car %d body at %s (cam %s), children %s, vis %s" % [k, (sls.cars[k].body as Node3D).global_position.round(), cam.global_position.round(), (sls.cars[k].body as Node).get_children().map(func(c): return c.name), (sls.cars[k].body as Node3D).is_visible_in_tree()])
			"flycar_skyliner", "flycar_airspeeder", "flycar_atra", "flycar_glider", "flycar_raven", "flycar_wedge", "flycar_davis", \
					"flycar_landing", "flycar_skyline", "flycar_webbed", "flycar_police", "flycar_firefighter", "flycar_police_night", \
					"flycar_firefighter_night", "flycar_police_rear", "flycar_firefighter_rear":
				# FLYING CARS 11-01 (pad network): each model close on its pad, a landing, one crossing the skyline, me on a web on one
				var cy7 = w.get_node("City")
				var big7 = cy7.get("big")
				while big7 == null or not big7.built:
					await get_tree().process_frame; big7 = cy7.get("big")
				var sl7 = big7.skylanes
				while not sl7.dressed(): await get_tree().process_frame
				if w.daynight: w.daynight.set_phase(0.95 if spot.ends_with("_night") else (0.43 if spot != "flycar_skyline" else 0.5))
				var cam7: Vector3; var look7: Vector3
				var svc7: String = spot.substr(7).trim_suffix("_night").trim_suffix("_rear")
				if sl7.SERVICE.has(svc7):
					# (flycars-1110, VR-230) Zeke's police / fire car: THROUGH traffic, never on a pad — held cruising level over
					# Lumen (the first loop time on its interstate inside the avenue blocks), shot from beside + a little above
					var k7 := -1
					for kk in sl7.cars.size(): if sl7.cars[kk].model == svc7: k7 = kk
					var dim7: Array = sl7.MODELS[svc7]
					var t7 := 0.0; var tq7 := 0.0
					while tq7 < sl7.lap:
						var xa: Transform3D = sl7.pose(k7, tq7); var xb: Transform3D = sl7.pose(k7, tq7 + 1.0)
						if xa.origin.z < -80.0 and xa.origin.z > -240.0 and absf(xb.origin.y - xa.origin.y) < 0.05 and xa.origin.distance_to(xb.origin) > 10.0: t7 = tq7; break
						tq7 += 0.5
					sl7.hold_t = t7
					var cx7: Transform3D = sl7.car_world(k7, t7)
					w.player.global_position = cy7.to_global(Vector3(sl7.pose(k7, t7).origin.x - 30.0, 1.0, sl7.pose(k7, t7).origin.z + 20.0)); w.player.velocity = Vector3.ZERO
					for f7 in 30: await get_tree().physics_frame
					var L7: float = float(dim7[1]); var H7: float = float(dim7[2])
					var rear7: bool = spot.ends_with("_rear")
					var low7: bool = spot.ends_with("_night")                                     # (night: ahead of the nose, a little low — the head-lamps + the lit hover rings)
					var sp7 := (w as Node3D).get_world_3d().direct_space_state
					var ctr7: Vector3 = cx7 * Vector3(0, H7 * 0.4, 0)
					for side7 in [-1.0, 1.0, -1.6, 1.6]:                                              # the side with clear air between camera + car
						cam7 = cx7 * (Vector3(side7 * L7 * 0.3, -H7 * 0.2, -L7 * 1.5) if low7 else Vector3(side7 * L7 * 0.95, H7 * 0.9 + 1.0, (L7 * 0.75) if rear7 else (-L7 * 0.75)))
						var rq7 := PhysicsRayQueryParameters3D.create(ctr7, cam7 + (cam7 - ctr7).normalized() * 6.0)
						rq7.exclude = [(sl7.cars[k7].body as CollisionObject3D).get_rid()]
						if sp7.intersect_ray(rq7).is_empty(): break
					look7 = ctr7
					print("[flyshot] %s car %d through (loop %d) held at t %.1f, at %s (City-local), %.0f m from the camera" % [svc7, k7, int(sl7.cars[k7].loop), t7, sl7.pose(k7, t7).origin.round(), cam7.distance_to(cx7.origin)])
				elif spot.begins_with("flycar_") and sl7.FLEET.has(spot.substr(7)):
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
			"lumen_sign", "lumen_sign_night", "lumen_pylon", "station_waiting", "station_cafe", "station_doors", "station_entrance":
				# STREET SIGNS + THE STATION'S ROOMS (street-1105 W11/W10): [phase, cam, look] City-local
				var cy8 = w.get_node("City")
				var big8 = cy8.get("big")
				while big8 == null or not big8.built:
					await get_tree().process_frame; big8 = cy8.get("big")
				var sp8: Array = {"lumen_sign": [0.4, Vector3(-35.2, 2.3, 35.6), Vector3(-31.3, 2.9, 39.3)],          # Prism St & Arc Way
					"lumen_sign_night": [0.72, Vector3(-35.2, 2.3, 35.6), Vector3(-31.3, 2.9, 39.3)],
					"lumen_pylon": [0.45, Vector3(-4.0, 3.0, 79.0), Vector3(-9.0, 7.0, 70.0)],
					"station_waiting": [0.45, Vector3(-125.2, -3.7, -126.8), Vector3(-134.0, -4.3, -116.0)],
					"station_cafe": [0.45, Vector3(-125.0, -3.8, -107.6), Vector3(-130.5, -4.6, -111.5)],
					"station_doors": [0.45, Vector3(-111.0, -3.6, -127.0), Vector3(-124.0, -3.6, -110.0)],
					"station_entrance": [0.45, Vector3(-119.5, 1.7, -118.0), Vector3(-119.5, 2.0, -130.0)]}[spot]
				if w.daynight: w.daynight.set_phase(float(sp8[0]))
				if w.get("player"): w.player.global_position = cy8.to_global((sp8[1] as Vector3) - Vector3(0, 1.7, 0))   # (perf-1105: Lumen's full
				for k8 in 150: await get_tree().process_frame                                                            #  detail shows by where the PLAYER is)
				cam.global_position = cy8.to_global(sp8[1]); cam.look_at(cy8.to_global(sp8[2]), Vector3.UP)
			"spleef_deck", "spleef_floor", "spleef_street":     # (spleef-1105) the arena on the east canyon roof (IRIS_NO_SPLEEF=1 = without it)
				var cy3 = w.get_node("City"); var ar := Vector3(18.75, 59.62, -22.0)
				# (the full City only draws while the player is IN Lumen — else the stand-in: walk the player there first)
				w.player.global_position = cy3.to_global(ar + Vector3(0, 0.1, 9.8) if spot != "spleef_street" else Vector3(-4.5, 0.2, -2.0))
				for k in 90: await get_tree().process_frame
				if spot == "spleef_deck": cam.global_position = cy3.to_global(ar + Vector3(0, 1.7, 9.3)); cam.look_at(cy3.to_global(ar + Vector3(0, -0.5, -4.0)), Vector3.UP)
				elif spot == "spleef_floor": cam.global_position = cy3.to_global(ar + Vector3(0, 1.7, 0)); cam.look_at(cy3.to_global(ar + Vector3(0, 1.0, 9.0)), Vector3.UP)
				else: cam.global_position = cy3.to_global(Vector3(-4.0, 1.7, -2.0)); cam.look_at(cy3.to_global(ar + Vector3(0, 2.0, 0)), Vector3.UP)
			"holo2_kiosk", "holo2_kiosk_dusk", "holo2_ad", "holo2_ad_dusk", "holo2_glass", "holo2_glass_dusk", "holo2_door", "holo2_door_dusk", "holo2_puck", "holo2_puck_dusk":
				# (holo2-1107) HOLOGRAMS v2 close-ups, framed off the real nodes (wherever data/holo_content.json put them): the rules
				# kiosk, the waving EAT HERE ad, Aurelion's Looking-Glass emblem (255 m) + the one over its door; day 0.3 / dusk 0.55
				var cyh = w.get_node("City")
				var bigh = cyh.get("big")
				while bigh == null or not bigh.built:
					await get_tree().process_frame; bigh = cyh.get("big")
				if w.daynight: w.daynight.set_phase(0.55 if spot.ends_with("_dusk") else 0.3)
				var base := spot.trim_suffix("_dusk")
				var tgt: Node3D = null
				for k in 600:
					var cands: Array = []
					match base:
						"holo2_kiosk": cands = get_tree().get_nodes_in_group("holo_kiosk")
						"holo2_ad", "holo2_puck": cands = get_tree().get_nodes_in_group("holo_ad")
						_: cands = cyh.find_children("HoloGlass_aurelion_" + ("face" if base == "holo2_glass" else "door"), "", true, false)
					if not cands.is_empty(): tgt = cands[0]; break
					await get_tree().process_frame
				if tgt == null: print("[shot] %s: no target" % spot); continue
				var rel: Array = {"holo2_kiosk": [Vector3(0.2, 1.68, 1.05), Vector3(0, 1.5, 0)], "holo2_ad": [Vector3(1.4, 1.7, 6.8), Vector3(1.2, 1.5, 0)], "holo2_puck": [Vector3(0.8, 0.75, 1.5), Vector3(0, 0.35, 0)],
					"holo2_glass": [Vector3(10, -14, 46), Vector3(0, -1, 0)], "holo2_door": [Vector3(-3, -19.3, 16), Vector3(0, -4, 0)]}[base]
				w.player.global_position = Vector3(tgt.to_global(rel[0]).x, cyh.to_global(Vector3.ZERO).y + 0.3, tgt.to_global(rel[0]).z); w.player.velocity = Vector3.ZERO
				w.player.set_physics_process(false)
				for k6 in 150: await get_tree().process_frame
				cam.global_position = tgt.to_global(rel[0]); cam.look_at(tgt.to_global(rel[1]), Vector3.UP)
				print("[shot] %s at %s" % [spot, tgt.global_position])
			"spleef_top", "spleef_lobby":                      # (spleef2-1105) the top of the 10-floor stack · the street waiting area
				var cy4 = w.get_node("City"); var ar4 := Vector3(18.75, 59.62, -22.0)
				w.player.global_position = cy4.to_global(ar4 + Vector3(0, 0.1, 9.8) if spot == "spleef_top" else Vector3(2.0, 0.2, -27.0))
				for k in 90: await get_tree().process_frame
				if spot == "spleef_top": cam.global_position = cy4.to_global(ar4 + Vector3(0, 9 * 3.5 + 1.7, 5.0)); cam.look_at(cy4.to_global(ar4 + Vector3(0, 4.0 * 3.5, -6.0)), Vector3.UP)
				else: cam.global_position = cy4.to_global(Vector3(1.3, 1.7, -27.0)); cam.look_at(cy4.to_global(Vector3(6.5, 1.5, -27.0)), Vector3.UP)
			"city_high":
				var cy2 = w.get_node("City")
				cam.global_position = cy2.to_global(Vector3(-60, 95, 110)); cam.look_at(cy2.to_global(Vector3(0, 10, -10)), Vector3.UP)
			_ when spot.begins_with("tx_"):
				await _textui(spot, cam)
			_:
				cam.global_position = Vector3(20.0, 8.0, 40.0); cam.look_at(Vector3(0, 3.0, 0), Vector3.UP)
		for i in 45: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(outdir.path_join(spot + ".png"))
		print("SHOT SAVED ", spot, " draws ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " prims ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), " objects ", Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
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

## (textui-1109, DK-53/54) stills: tx_hint_* = THE hint (scripts/ui/hint_text.gd) seen from a headset-like eye (vertical FOV 90°,
## the Quest's ≈ 96° per eye; a DESKTOP camera standing in for the XR eye — not the XR compositor); SHOT_OLD_HINT=1 draws the
## OLD notice instead (rig_xr's pre-DK-53 Label3D: camera child at (0, −0.12, −0.9), 40 px × 0.0012, one line) for a before
## shot. tx_<label> = a close look at one world label (found by its text); SHOT_BEFORE=1 hides the hologram backings (before).
const TX_LABELS := {"tx_express": "SKY DECK", "tx_case": "QUIET THUNDER", "tx_case_laser": "FIRST PROTOTYPE", "tx_relics": "RELICS",
	"tx_sonic": "release to fire", "tx_physics": "PHYSICS PLAYGROUND", "tx_mic": "MIC + SPEAKER", "tx_slime": "SLIME —",
	"tx_water": "WATER BAR", "tx_brand": "TOWER", "tx_training": "TRAINING", "tx_fields": "FORCE FIELDS"}
const TX_HINTS := {"tx_hint_first": "First time here? Calibrate your body: wrist menu ▸ Calib (height, arms, the real floor)",
	"tx_hint_web": "Web mode: SWING — grip + trigger to fire, let go to release",
	"tx_hint_spleef": "Spleef needs at least 2 ready players",
	"tx_hint_long": "Mouse or touchpad not turning you? Turn with the arrow keys ← →  (look up / down: ↑ ↓). A laptop touchpad is ignored while keys are held.",
	"tx_hint_down": "First time here? Calibrate your body: wrist menu ▸ Calib (height, arms, the real floor)"}
func _textui(spot: String, cam: Camera3D) -> void:
	if spot == "tx_flat_hint":                       # the DESKTOP notice (player_flat.show_notice → HintText.flat_rect)
		cam.global_transform = Transform3D(Basis(), w.player.global_position + Vector3(0, 1.7, 0)); cam.look_at(cam.global_position + Vector3(0, 0, -1), Vector3.UP)
		for k in 30: await get_tree().process_frame
		w.player.show_notice(TX_HINTS["tx_hint_long"], 999.0)
		return
	if spot == "tx_draws":                           # (textui2-1109) who owns the temple-centre draws (desktop, FOV 90, facing −Z): all /
		var vp := get_viewport()                     # backings hidden / boarded labels + backings hidden → printed, no picture needed
		cam.fov = 90.0; cam.global_transform = Transform3D(Basis(), Vector3(0, 1.7, 0)); cam.look_at(Vector3(0, 1.7, -1), Vector3.UP)
		if w.get("player"): w.player.global_position = Vector3(0, 0, 3); w.player.velocity = Vector3.ZERO; w.player.set_physics_process(false)
		for k in 240: await get_tree().process_frame
		var meas := func() -> float:
			var a := 0.0
			for k in 8: await get_tree().process_frame
			for k in 4:
				await get_tree().process_frame
				a += vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME) / 4.0
			return a
		var all_: float = await meas.call()
		var bks := get_tree().root.find_children("HoloBacking", "", true, false)
		for b in bks: (b as Node3D).visible = false
		var nob: float = await meas.call()
		for b in bks: (b as Node3D).visible = true
		var labs := []
		for n in get_tree().root.find_children("*", "Label3D", true, false):
			if n.has_meta("text_board") and (n as Label3D).visible: labs.append(n); (n as Label3D).visible = false
		var nol: float = await meas.call()
		for n in labs: (n as Label3D).visible = true
		var nb := TextBatch.batches()
		print("[shot] tx_draws all %.1f  backings hidden %.1f (Δ %.1f)  boarded labels+backings hidden %.1f (Δ %.1f)  · %d backings, %d batches %s" % [all_, nob, all_ - nob, nol, all_ - nol, bks.size(), nb.size(), nb.map(func(x): return x.n)])
		return
	if TX_HINTS.has(spot):
		var at: Vector3 = w.player.global_position if w.get("player") else Vector3.ZERO
		cam.fov = 90.0
		cam.global_transform = Transform3D(Basis(), at + Vector3(0, 1.7, 0))
		cam.look_at(cam.global_position + Vector3(0, 0, -1), Vector3.UP)
		for k in 60: await get_tree().process_frame
		if OS.get_environment("SHOT_OLD_HINT") == "1":
			var o := Label3D.new(); o.font_size = 40; o.pixel_size = 0.0012; o.outline_size = 8; o.modulate = Color(1, 0.85, 0.5)
			o.no_depth_test = true; o.position = Vector3(0, -0.12, -0.9); o.text = TX_HINTS[spot]; cam.add_child(o)
		else:
			var h := HintText.make(cam); add_child(h); h.show_text(TX_HINTS[spot], 999.0)
		if spot == "tx_hint_down": cam.rotate_object_local(Vector3.RIGHT, deg_to_rad(-20.0))   # looking DOWN at it
		return
	var want: String = TX_LABELS.get(spot, "")
	var lab: Label3D = null
	for k in 900:
		for n in get_tree().root.find_children("*", "Label3D", true, false):
			if want in (n as Label3D).text: lab = n; break
		if lab: break
		await get_tree().process_frame
	if lab == null: print("[shot] %s: no label with '%s'" % [spot, want]); return
	var z: Vector3 = lab.global_transform.basis.z.normalized()
	if lab.billboard != BaseMaterial3D.BILLBOARD_DISABLED: z = Vector3(0, 0, 1)
	var wid := maxf(TextBoard.text_size(lab).x * lab.global_transform.basis.get_scale().x, 0.3)
	var d := clampf(wid * 1.25, 0.9, 30.0)
	if w.get("player"):
		w.player.global_position = lab.global_position + Vector3(z.x, 0, z.z).normalized() * minf(d, 4.0) - Vector3(0, 1.0, 0)
		w.player.velocity = Vector3.ZERO; w.player.set_physics_process(false)
	for k in 150: await get_tree().process_frame
	if OS.get_environment("SHOT_BEFORE") == "1":
		for b in get_tree().root.find_children("HoloBacking", "", true, false): (b as Node3D).visible = false
	cam.fov = 60.0
	cam.global_position = lab.global_position + z * d + Vector3(0, -0.15 * d * 0.3, 0)
	cam.look_at(lab.global_position, Vector3.UP)
	print("[shot] %s: '%s' at %s, board=%s" % [spot, lab.text.left(30), lab.global_position, lab.has_meta("text_board")])

extends Node
## XR TEST PROBE (harness/xr, 10-25) — only exists when the env var IRIS_XR_PROBE=<file> is set (never in a normal game).
## The XR harness runs the game against a SIMULATED headset (Monado, null compositor, scripted controllers) and reads
## what the game itself believes: every `every` physics frames one JSON line is appended to <file>:
##   t, frame, fps, origin, head, body (PlayerBody pos, on_ground, enabled, velocity), move/turn/teleport enabled,
##   per hand: profile, tracking per pose, the rig's input_state(), the palm pose the avatar uses, and where the
##   avatar's hand / forearm / upper-arm bones actually are + their twist angles (joint health).
## Commands: one JSON object per line appended to <file>.cmd —
##   {"cmd":"set","section":"comfort","key":"locomotion","value":"teleport"}   Settings.set_value
##   {"cmd":"origin","pos":[x,y,z]}                                         put the XROrigin somewhere
##   {"cmd":"mark","name":"x"}                                              echo a marker line (sync point)
##   {"cmd":"quit"}
var rig: Node                      ## rig_xr.gd
var path := ""
var every := 6
var _f: FileAccess
var _n := 0
var _cmd_ofs := 0
var _cmd_t := 0.0

func _ready() -> void:
	path = OS.get_environment("IRIS_XR_PROBE")
	_f = FileAccess.open(path, FileAccess.WRITE)
	process_physics_priority = 1000          # after the rig + XR Tools have moved this step
	_line({"ev": "probe_up", "path": path})
	# (10-30) the headset re-mount watcher's JUMP detector re-anchors on a one-tick head teleport — which no human head makes
	# but most scripted suites do (squats, turns set in one packet). Off for them; xr_remount.py turns it on.
	if rig.get("headset"): rig.headset.jump_detect = false
	rig.xr_input.connect(func(side: String, nm: String, on: bool): _line({"ev": "input", "side": side, "name": nm, "on": on}))

func _line(d: Dictionary) -> void:
	if _f == null: return
	d["t"] = Time.get_ticks_msec() / 1000.0
	_f.store_line(JSON.stringify(d)); _f.flush()

static func _v(v: Vector3) -> Array: return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]
static func _b(b: Basis) -> Array:          # basis columns x, y, z (unit)
	var o := b.orthonormalized()
	return [_v(o.x), _v(o.y), _v(o.z)]

func _physics_process(delta: float) -> void:
	_cmd_t += delta
	if _cmd_t > 0.1: _cmd_t = 0.0; _read_cmds()
	_ride_step(delta); _track_step()
	_n += 1
	if _n % every != 0 or rig == null: return
	var d := {"ev": "state", "frame": Engine.get_physics_frames(), "hz": Engine.physics_ticks_per_second, "fps": Engine.get_frames_per_second(),
		"origin": _v(rig.global_position), "yaw": snappedf(rig.global_rotation.y, 0.0001),
		"head": _v(rig.camera.global_position), "head_fwd": _v(-rig.camera.global_basis.z),
		"body": {"pos": _v(rig.body.global_position), "on_ground": rig.body.on_ground, "enabled": rig.body.enabled,
			"vel": _v(rig.body.velocity), "gvel": _v(rig.body.ground_velocity), "gnode": str(rig.body.ground_node.name) if rig.body.ground_node else "", "gangle": snappedf(rig.body.ground_angle, 0.1), "ground_ctl": [rig.body.ground_control_velocity.x, rig.body.ground_control_velocity.y]},
		"grav": snappedf(rig.body.gravity.length(), 0.001), "ground": Surfaces.name_of(rig.body.ground_node) if rig.body.on_ground else "",
		"move": rig.move.enabled, "turn": rig.turn.enabled, "teleport": rig.teleport.enabled if rig.teleport else null,
		"palm_from_grip": rig._palm_from_grip, "menu": rig.menu_panel.visible, "wrist": _wrist(),
		"vignette_layers": rig.vignette.get_node("Mesh").layers, "cam_cull": rig.camera.cull_mask, "mic_on": Settings.get_value("audio", "mic_on"), "fbt": _fbt(), "chand": _chand(), "held": _held_ids(), "watch": _watched(), "grabdbg": grab_debug(), "run": _run(),
		"gest": rig.gestures.shown if rig.get("gestures") else [], "mocap": {"rec": rig.mocap.recording, "frames": rig.mocap.frames, "path": ProjectSettings.globalize_path(rig.mocap.path) if rig.mocap.path != "" else ""} if rig.get("mocap") else {}, "gest_rt": _gest_rt(), "shards": _shards_info(), "palm_l_pos": _v(rig.palm_l.global_position), "palm_r_pos": _v(rig.palm_r.global_position), "climbing": _climbing(), "mantle": {"active": rig.mantle.active, "last": rig.mantle.last} if rig.get("mantle") else {}, "kick": (rig.kicker.last if rig.get("kicker") else {}), "palm_r_tip": _v(rig.palm_r.global_transform * Vector3(0, 0, -0.095)), "palm_r_z": _v(rig.palm_r.global_basis.z)}
	d["setup"] = _setup_state()                                               # (friends-1103) the setup wizard in the panel
	d["touch_n"] = rig.touch_count if "touch_count" in rig else -1
	d["touch"] = rig.touch_log.slice(-8) if "touch_log" in rig else []          # graded touches (touch_grade.gd), newest last
	if rig.get("pointer"):                                                     # the menu laser: drawn? on what? how far?
		var lz = rig.pointer.get_node_or_null("Laser")
		var lt = rig.pointer.last_target
		d["laser"] = {"visible": lz.visible if lz else null, "target": str(lt.name) if lt else "",
			"dist": snappedf(rig.pointer.global_position.distance_to(rig.pointer.last_collided_at), 0.001) if lt else -1.0,
			"at": _v(rig.pointer.last_collided_at) if lt else null}
	for side in ["left", "right"]:
		var c: XRController3D = rig.left if side == "left" else rig.right
		var pc: XRController3D = rig.palm_l if side == "left" else rig.palm_r
		var tr = XRServer.get_tracker(c.tracker)
		var h := {"profile": str(tr.profile) if tr else "", "aim": c.get_has_tracking_data(), "palm": pc.get_has_tracking_data(),
			"palm_pose_name": pc.pose, "aim_pos": _v(c.global_position), "input": _jsonable(rig.input_state(side))}
		var pp: Transform3D = rig._palm_pose(0 if side == "left" else 1)
		h["palm_pos"] = _v(pp.origin); h["palm_basis"] = _b(pp.basis)
		var ab = rig.own_body
		if ab and ab.ready_ok:
			_hook(ab.skel)
			h["bones"] = _snap.get(side, {})
			h["joints"] = _snap.get(side + "_joints", {})
		d[side] = h
	d["spine"] = _snap.get("spine", {})
	for side in ["left", "right"]:                 # where my XR Tools collision hand actually is (it stops on solids)
		var chn = (rig.left if side == "left" else rig.right).get_node_or_null("CollisionHand")
		if chn: d[side]["ch"] = _v(chn.global_position)
	# IRIS as this client draws her (harness/xr/xr_iris_touch.py): eye centre, hand tips, cable nodes
	var ir = Net.iris_remote()
	if ir and ir.iris:
		var ib = ir.iris
		var row := {"eye": _v(ib._eye.global_position), "net_head": _v(ir._head.global_position),
			"flame": ib._flame.visible if ib._flame else null, "thrust": snappedf(ib._thrust, 0.01),
			"jet": ib._jet.playing if ib._jet else null}
		var em: Dictionary = ib._eye_mats
		if em.has("Etched"):                          # (10-27 spec P2) bezel lettering colour, sidedness, the cornea glass
			row["mats"] = {"etched_lum": snappedf((em.Etched as StandardMaterial3D).albedo_color.get_luminance(), 0.01),
				"gunmetal_cull": (em.Gunmetal as BaseMaterial3D).cull_mode, "ceramic_cull": (em.Ceramic as BaseMaterial3D).cull_mode,
				"cornea_fresnel": em.Cornea is ShaderMaterial and "pow(1.0 - c, 5.0)" in (em.Cornea as ShaderMaterial).shader.code}
		for k in ["L", "R"]:
			row[k] = _v((ib._arms[k].tip as Node3D).global_position)
			var cp: Array = ib._arms[k].get("rp", [])
			row["cab" + k] = cp.map(func(x): return _v(x))
		d["iris"] = row
	_line(d)

## the skeleton's FINAL pose exists only between its modifiers running and the pose restore — read it in skeleton_updated
var _snap := {}
var _hooked: Skeleton3D
const BONES := ["Shoulder", "UpperArm", "LowerArm", "Hand", "IndexProximal", "IndexDistal", "ThumbProximal", "ThumbDistal", "MiddleDistal", "LittleDistal"]
func _hook(sk: Skeleton3D) -> void:
	if _hooked == sk: return
	_hooked = sk
	sk.skeleton_updated.connect(func():
		var g := sk.global_transform
		for side in ["left", "right"]:
			var pre := "Left" if side == "left" else "Right"
			var bones := {}
			for bn in BONES:
				var bi := sk.find_bone(pre + bn)
				if bi < 0: continue
				var bt := g * sk.get_bone_global_pose(bi)
				bones[bn] = {"pos": _v(bt.origin), "basis": _b(bt.basis)}
			_snap[side] = bones
			var ab = rig.own_body
			if ab and ab.has_method("joint_report"): _snap[side + "_joints"] = ab.joint_report(pre)
		if rig.own_body and rig.own_body.has_method("spine_report"): _snap["spine"] = rig.own_body.spine_report()
		var legs := {}                                 # FINAL (post-IK) leg bones for the FBT suite
		for bn in ["Hips", "LeftFoot", "RightFoot", "LeftLowerLeg", "RightLowerLeg", "UpperChest", "Head", "LeftUpperLeg"]:
			var bi := sk.find_bone(bn)
			if bi >= 0: legs[bn] = _v((g * sk.get_bone_global_pose(bi)).origin)
		_snap["legs"] = legs)

static func _jsonable(st: Dictionary) -> Dictionary:
	var o := {}
	for k in st:
		var v = st[k]
		o[k] = [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001)] if v is Vector2 else v
	return o

func _read_cmds() -> void:
	var cp := path + ".cmd"
	if not FileAccess.file_exists(cp): return
	var f := FileAccess.open(cp, FileAccess.READ)
	if f == null: return
	var txt := f.get_as_text()
	if txt.length() <= _cmd_ofs: return
	var new := txt.substr(_cmd_ofs); _cmd_ofs = txt.length()
	for ln in new.split("\n", false):
		var c = JSON.parse_string(ln)
		if typeof(c) != TYPE_DICTIONARY: continue
		match str(c.get("cmd", "")):
			"set": Settings.set_value(c.section, c.key, c.value); _line({"ev": "ack", "cmd": ln})
			"origin":                                    # teleport ME: the XR origin AND the PlayerBody (moving only the origin left
				var np := Vector3(c.pos[0], c.pos[1], c.pos[2])  # the body behind — it then walked toward the head, dragging me; 10-26)
				var d: Vector3 = np - rig.global_position
				if rig.get("body") and rig.body.has_method("teleport"):   # (XR Tools' body teleport carries the origin with it)
					var bb: Basis = Basis(Vector3.UP, float(c.yaw)) if c.has("yaw") else rig.body.global_basis   # (optional yaw: face a way)
					rig.body.teleport(Transform3D(bb, rig.body.global_position + d))
				else: rig.global_position = np
				_line({"ev": "ack", "cmd": ln})
			"mark": _line({"ev": "mark", "name": c.get("name", "")})
			"wrist_toggle":                              # (10-30) open/shut the wrist panel directly (xr_wristfit, when no poke can)
				var wm = rig.get("wrist_menu")
				if wm and wm.shown: wm._toggle_expanded()
				_line({"ev": "ack", "cmd": ln})
			"fbt":                                       # {"cmd":"fbt","poses":{role:[x,y,z]}} origin-local fake trackers ({} = off)
				var tp := {}
				for r in c.get("poses", {}):
					var a: Array = c.poses[r]
					tp[r] = Transform3D(Basis(Vector3.UP, deg_to_rad(float(a[3])) if a.size() > 3 else 0.0), Vector3(a[0], a[1], a[2]))
				rig.fbt.test_poses = tp if not tp.is_empty() else null
				if c.get("calibrate", false): rig.fbt.calibrate()
				_line({"ev": "ack", "cmd": "fbt"})
			"mirror": _mirror_check(c)                    # {"cmd":"mirror","stand":2.0,"path":"/tmp/m"} — optics check (+ eye PNGs)
			"mirror_vis": _mirror_vis(c)                  # {"cmd":"mirror_vis","stand":0.35} (stand = place me first) — does it render when I can see it?
			"splash":                                     # {"cmd":"splash","node":"WaterBar/Tub","local":[x,y,z],"speed":8,"size":0.1} (10-31 ripple clip still)
				var tb = Net.world.get_node_or_null(str(c.get("node", "WaterBar/Tub"))) if Net.world else null
				if tb and tb.has_method("splash"):
					var l: Array = c.get("local", [0.47, 0.32, 0.0])
					tb.splash(tb.to_global(Vector3(l[0], l[1], l[2])), float(c.get("speed", 8.0)), float(c.get("size", 0.1)))
				_line({"ev": "mark", "name": "splash", "ok": tb != null, "at": _v(tb.global_position) if tb else null})
			"face_panel": _face_panel(c)                  # {"cmd":"face_panel","dist":1.5} my right controller `dist` in front of the mirror's MEDIUM button
			"mirror_q":                                   # {"cmd":"mirror_q","press":"LOW"} press a quality on the panel (as a pointer click would)
				var mq = Net.world.get_node_or_null("Mirror") if Net.world else null
				if mq and c.has("press"): mq._on_panel(str(c.press))
				_line({"ev": "mark", "name": "mirror_q", "quality": mq._quality if mq else "", "vp_h": mq._vp.size.y if mq else 0,
					"setting": Settings.get_value("graphics", "mirror_quality"), "mode": mq.mode if mq else -1, "back": _mirror_back(mq) if mq else {}})
			"drop":                                       # {"cmd":"drop","prop":id,"at":[x,y,z],"v":[..]} world-space
				var dp = Props._props.get(str(c.get("prop", "")))
				if dp:
					var a: Array = c.at; var vv: Array = c.get("v", [0, 0, 0])
					dp.freeze = false; dp.global_position = Vector3(a[0], a[1], a[2]); dp.linear_velocity = Vector3(vv[0], vv[1], vv[2])
				_line({"ev": "ack", "cmd": "drop"})
			"hang": _hang(c)                              # {"cmd":"hang","near":[x,y,z]} teleport + grab that hold, same frame
			"hold": _hold(c)                              # the climbing hold nearest a point (world): centre + radius
			"btn": _btn(c)                                # nearest push-button: its cap top + a mark with my fingertip when it fires
			"under": _under(c)                            # {"cmd":"under","prop":id,"spin":[x,y,z]} a prop under my feet, spinning
			"node_pt": _node_pt(c)                        # {"cmd":"node_pt","node":"ForceFields","local":[x,y,z]} → world point + basis (10-27)
			"pose": _pose(c)                              # {"cmd":"pose","prop":id} → a prop's world pose + velocities (10-27)
			"slime":                                      # {"cmd":"slime"} → every slime blob's centre (10-27)
				var bl := {}
				for sl in get_tree().get_nodes_in_group("slime"): bl[str(sl.blob_id)] = _v(sl.centroid())
				_line({"ev": "mark", "name": "slime", "blobs": bl})
			"cloth": _cloth(c)                            # {"cmd":"cloth","name":"Flag","near":[x,y,z]} → its centre + nearest point (10-27)
			"watch": _watch = c.get("props", []); _watch_contacts = bool(c.get("contacts", false))
			"place": _place(c)                            # {"cmd":"place","prop":id,"side":"left"|"right"} a prop into that palm
			"ride": _ride_start(c)                        # (bugpass4) {"cmd":"ride","v":[..],"heave":[m,hz],"yaw":[deg,hz],"roll":[deg,hz],"secs":s} a boat-like RAFT under me
			"bow": _bow(c)                                # (bugpass4) {"cmd":"bow","prop":id,"load":true} → loaded/drawing/draw/nock + the last arrow loosed
			"track": _track_start(c)                      # (bugpass4) {"cmd":"track","prop":id,"secs":s} every tick: a held prop vs its hand target → one "track" mark
			"put": _put(c)                                # (10-30) {"cmd":"put","prop":id,"at":[x,y,z],"float_s":2.5} a prop at a world point, floating, still
			"palmgrab": _palmgrab(c)                      # (10-30) {"cmd":"palmgrab","prop":id} visible palm vs grab point / collision hand / aim (+ the prop's surface)
			"mocap": (rig.mocap.start() if c.get("on", true) else rig.mocap.stop()); _line({"ev": "ack", "cmd": "mocap"})
			"get": _line({"ev": "mark", "name": "get", "value": Settings.get_value(c.section, c.key)})
			"headset": _headset(c)                        # (10-30) {"cmd":"headset","worn":false|true | "recenter":true | "stand":true | "jump_detect":b}
			"calib": rig.body_calibrate(); _line({"ev": "ack", "cmd": "calib"})     # (10-29) start the guided body calibration
			"calib_press": _line({"ev": "mark", "name": "calib_press", "r": rig.calib_press() if rig.has_method("calib_press") else "none"})   # (10-31) the wrist button: arm / start / cancel
			"calib_state": _line({"ev": "mark", "name": "calib", "busy": rig.cal_busy, "beeps": rig.get("cal_beeps"), "armed": rig.get("cal_armed_ms") != null and int(rig.get("cal_armed_ms")) >= 0, "notice": (rig._notice.text if rig.get("_notice") and rig._notice.visible else ""), "last": _jsonable(rig.cal_last), "height": Settings.get_value("profile", "height_m"),
				"arm_scale": Settings.get_value("profile", "arm_scale"), "wingspan": Settings.get_value("profile", "wingspan_m"), "floor": Settings.get_value("comfort", "floor_offset_m"),
				"offset_live": rig.body.player_height_offset, "calib_status": rig.calib_status, "arm_len": (rig.own_body.get("_arm_len") if rig.get("own_body") else {}), "body_id": (rig.own_body.get_instance_id() if rig.get("own_body") else 0), "body_arm_scale": (rig.own_body.get("arm_scale") if rig.get("own_body") else null), "user_h": (rig.own_body.get("user_height") if rig.get("own_body") else null)})
			"quit": get_tree().quit()
			"shot": _shot(c)
			"iris": _iris(c)
			"menu": rig.set_menu(bool(c.get("on", true))); _line({"ev": "ack", "cmd": "menu"})   # (10-29) open/close the settings panel
			"menu_ui": _menu_ui(c)                        # {"cmd":"menu_ui","names":[..],"tab":i} → settings panel widgets in the world (10-29)
			"phase":                                     # day/night for stills: {"cmd":"phase","value":0.2|0.74}
				if Net.world and Net.world.daynight: Net.world.daynight.set_phase(float(c.value))
				_line({"ev": "ack", "cmd": "phase"})
			"perf": _perf(c)                              # {"cmd":"perf","tag":"x","pos":[..],"yaw":r,"frames":N} render cost at a vantage (10-29)

## RENDER COST at a vantage (10-29, the big city): hold ME at `pos` facing `yaw` (re-teleported every frame so a high
## vantage doesn't fall), warm up, then over `frames` rendered frames: the viewport's measured GPU + CPU render time,
## the process/physics step times, and what the frame drew (draw calls, objects, primitives — the GPU-independent
## part: the tower renders the real headset view, the V100 only stands in for it) → one "perf" line
func _perf(c: Dictionary) -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var a: Array = c.get("pos", [0, 0, 0]); var at := Vector3(a[0], a[1], a[2]); var yaw := float(c.get("yaw", 0.0))
	var hold := func():
		if rig.get("body") and rig.body.has_method("teleport"):
			rig.body.teleport(Transform3D(Basis(Vector3.UP, yaw), at)); rig.body.velocity = Vector3.ZERO
	var n := int(c.get("frames", 240))
	for i in int(c.get("warm", 90)): hold.call(); await get_tree().process_frame
	var acc := {"gpu": [], "cpu": [], "proc": [], "phys": [], "dt": [], "draws": [], "objs": [], "prims": []}
	var t0 := Time.get_ticks_usec()
	for i in n:
		hold.call()
		await get_tree().process_frame
		acc.gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		acc.cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
		acc.proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		acc.phys.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		acc.dt.append(get_process_delta_time() * 1000.0)
		acc.draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		acc.objs.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
		acc.prims.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	var secs := (Time.get_ticks_usec() - t0) / 1e6
	var out := {"ev": "mark", "name": "perf", "tag": c.get("tag", ""), "frames": n, "fps": snappedf(n / max(secs, 1e-6), 0.1)}
	for k in acc:
		var xs: Array = acc[k]; xs.sort()
		var mean := 0.0
		for x in xs: mean += float(x)
		out[k] = [snappedf(mean / max(xs.size(), 1), 0.01), snappedf(float(xs[int(xs.size() * 0.95)]) if xs.size() else 0.0, 0.01), snappedf(float(xs[-1]) if xs.size() else 0.0, 0.01)]   # mean, p95, max
	_line(out)

## the mirror's MEDIUM button `dist` m straight ahead of my right controller (rig faces the panel; the test sets the
## controller's height to btn_y); acks a mark with where the button is
func _face_panel(c: Dictionary) -> void:
	var m = Net.world.get_node_or_null("Mirror") if Net.world else null
	if m == null: _line({"ev": "mark", "name": "panel", "error": "no mirror"}); return
	var n: Vector3 = m.global_transform.basis.z.normalized()
	var bp: Vector3 = m._buttons[2].global_position
	var b := Basis(Vector3.UP, atan2(n.x, n.z))                # −Z (my forward) = −n: facing the panel
	rig.global_rotation.y = atan2(n.x, n.z)
	var cl: Vector3 = rig.right.position
	var want: Vector3 = bp + n * float(c.get("dist", 1.5)) - b * Vector3(cl.x, 0, cl.z)
	rig.global_position = Vector3(want.x, rig.global_position.y, want.z)
	for k in 6: await get_tree().physics_frame
	_line({"ev": "mark", "name": "panel", "btn": _v(bp), "btn_y": snappedf(bp.y - rig.global_position.y, 0.001), "origin": _v(rig.global_position)})

## the mirror's back (spec P1 "invisible from rear and pass-through for hands/head/body"): rays on the WORLD layer (what
## hands, head and the player body collide with) from 0.6 m behind and in front of the glass, at 3 heights
func _mirror_back(m) -> Dictionary:
	var g: MeshInstance3D = m._glass
	var n: Vector3 = m.global_transform.basis.z.normalized(); var up: Vector3 = m.global_transform.basis.y.normalized()
	var sp: PhysicsDirectSpaceState3D = rig.get_world_3d().direct_space_state
	var out := {"from_back": [], "from_front": []}
	for dy in [-0.8, 0.0, 0.8]:
		var p0: Vector3 = g.global_position + up * dy
		for side in [["from_back", -1.0], ["from_front", 1.0]]:
			var q := PhysicsRayQueryParameters3D.create(p0 + n * 0.6 * side[1], p0 - n * 0.1 * side[1], Layers.WORLD)
			var h: Dictionary = sp.intersect_ray(q)
			out[side[0]].append(snappedf((h.position - p0).dot(n), 0.001) if not h.is_empty() else null)
	return out

## {"cmd":"iris","at":[dx,dy,dz],"face":[dx,dy,dz],"color":"#hex","gun":bool} — put a copy of IRIS (the eye body, as every
## peer draws it) at a spot relative to my origin + yaw, looking at `face` — for eye/gun stills through the VR renderer
func _iris(c: Dictionary) -> void:
	var ra = Net._ensure_remote(953, "Iris")
	ra.set_look("iris_eye" + (":" + str(c.color) if c.has("color") else ""), 1.7)
	var b := Basis(Vector3.UP, rig.global_rotation.y)
	var o: Vector3 = rig.camera.global_position * Vector3(1, 0, 1) + Vector3(0, rig.global_position.y, 0)
	var at: Array = c.get("at", [0, 1.5, -1.0]); var fc: Array = c.get("face", [0, 1.5, 0])
	var hp: Vector3 = o + b * Vector3(at[0], at[1], at[2]); var fp: Vector3 = o + b * Vector3(fc[0], fc[1], fc[2])
	var head := Transform3D(Basis.looking_at((fp - hp).normalized(), Vector3.UP), hp)
	ra.set_target(head, head * Transform3D(Basis(), Vector3(-0.32, -0.42, -0.12)), head * Transform3D(Basis(), Vector3(0.32, -0.42, -0.12)))
	if ra.get("_tag"): ra._tag.visible = false
	if ra.iris and c.has("gun"): ra.iris.set_gun(bool(c.gun))
	if ra.iris and c.has("thrust"): ra.iris.set_thrust(float(c.thrust))      # (10-27) what her bot would send
	_line({"ev": "ack", "cmd": "iris"})

## {"cmd":"shot","path":"/tmp/x.png","at":[dx,dy,dz],"look":[dx,dy,dz],"size":[w,h]} — an OUTSIDE camera (not the
## headset) relative to my origin + yaw, sees my own avatar's full mesh (mirror layer 2), saves a PNG, acks "shot"
func _shot(c: Dictionary) -> void:
	var sz: Array = c.get("size", [640, 720])
	var vp := SubViewport.new(); vp.size = Vector2i(int(sz[0]), int(sz[1])); vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	add_child(vp)
	var cam := Camera3D.new(); cam.cull_mask = 0xFFFFF & ~8; cam.fov = float(c.get("fov", 45.0)); vp.add_child(cam)
	# "fp": see what MY EYES see (the headset's cull mask: no mirror-only body, yes first-person body) — e.g. my own
	# shadow on the floor; "no_shadow": hide my avatar's shadow-only casters for an A/B (10-27 head shadow)
	if c.get("fp", false): cam.cull_mask = rig.camera.cull_mask
	var hidden := []
	if c.get("no_shadow", false) and rig.own_body and rig.own_body.model:
		for m in rig.own_body.model.find_children("*", "MeshInstance3D", true, false):
			if m.visible and m.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: m.visible = false; hidden.append(m)
	var b := Basis(Vector3.UP, rig.global_rotation.y)
	var at: Array = c.get("at", [0, 1.3, -1.8]); var lk: Array = c.get("look", [0, 1.2, 0])
	var o: Vector3 = rig.camera.global_position * Vector3(1, 0, 1) + Vector3(0, rig.global_position.y, 0)
	cam.global_position = o + b * Vector3(at[0], at[1], at[2])
	cam.look_at(o + b * Vector3(lk[0], lk[1], lk[2]), Vector3.UP)
	for i in 3: await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png(str(c.path))
	vp.queue_free()
	for m in hidden: m.visible = true
	_line({"ev": "mark", "name": "shot", "path": str(c.path)})

## the quick wrist menu: shown + every button's world position + the panel's facing + the right fingertip
func _wrist() -> Dictionary:
	var wm = rig.get("wrist_menu")
	if wm == null: return {}
	var bt := {}
	for b in wm._buttons: bt[b.id] = _v(wm.panel.to_global(Vector3(b.pos.x, b.pos.y, 0.0)))
	var tip = wm._tip()
	if wm.get("square"): bt["square"] = _v(wm.square.global_position + wm.square.global_basis.z * 0.0125)
	return {"shown": wm.shown, "expanded": wm.get("expanded"), "square_n": _v(wm.square.global_basis.z.normalized()) if wm.get("square") else null, "buttons": bt, "normal": _v(wm.panel.global_basis.z.normalized()),
		"tip": _v(tip) if tip != null else null, "x_t": snappedf(wm._x_t, 0.01),
		"tip_seen": _seen_tip(), "tip_palm": _palm_tip(), "panel_xf": _xf(wm.panel.global_transform), "btn": [wm.BTN.x, wm.BTN.y], "pos": _btn_pos(wm), "presses": wm.presses.slice(-12), "hover": _hovered(wm), "lit": wm.lit.duplicate()}

## (10-30) the fingertip I SEE: my avatar's right index finger after IK (the skeleton_updated snapshot: distal joint + its
## phalanx, ≈ 0.45 × the proximal→distal-joint span), else the palm pose 9.5 cm out along the fingers (hand_presser.FINGER_M)
func _seen_tip():
	var bones: Dictionary = _snap.get("right", {})
	if bones.has("IndexDistal") and bones.has("IndexProximal"):
		var d: Array = bones.IndexDistal.pos; var p: Array = bones.IndexProximal.pos
		var vd := Vector3(d[0], d[1], d[2]); var vp := Vector3(p[0], p[1], p[2])
		return _v(vd + (vd - vp) * 0.45)
	var pr = rig.get("palm_r")
	return _v(pr.global_transform * Vector3(0, 0, -0.095)) if pr else null
## the palm-pose fingertip (what hand_presser + the wrist menu's poke use) — for comparing with the avatar's
func _palm_tip():
	return _v(rig._palm_pose(1) * Vector3(0, 0, -0.095))
func _hovered(wm) -> Array:
	var out := []
	for b in wm._buttons: if b.node.get("_hover"): out.append(b.id)
	return out
func _xf(t: Transform3D) -> Array: return [_v(t.origin), _v(t.basis.x), _v(t.basis.y), _v(t.basis.z)]
func _btn_pos(wm) -> Dictionary:
	var d := {}
	for b in wm._buttons: d[b.id] = [b.pos.x, b.pos.y]
	return d

## full-body tracking: live roles + where MY avatar's hips/feet/knees actually are (bone world positions) + a PosePack
## round trip of the FBT block (what everyone else would receive)
func _fbt() -> Dictionary:
	var f = rig.get("fbt")
	if f == null: return {}
	var ob2 = rig.get("own_body")
	var out := {"live": f.live, "targets": {}, "body_yaw": snappedf(rad_to_deg(ob2._yaw), 0.1) if ob2 and "_yaw" in ob2 else null,
		"head_yaw": snappedf(rad_to_deg(atan2(rig.camera.global_basis.z.x, rig.camera.global_basis.z.z)), 0.1)}
	for k in f.targets:
		var v = f.targets[k]
		out.targets[k] = _v(v.origin if v is Transform3D else v)
	out.merge(_snap.get("legs", {}))                  # post-IK bone positions (skeleton_updated hook)
	if ob2 and "crouch" in ob2: out["crouch"] = ob2.crouch             # (10-27) the crouch model's own numbers
	if ob2 and "avatar_id" in ob2: out["avatar"] = ob2.avatar_id       # (kylecrouch-1103) which body (xr/body runs C on two)
	var p: Dictionary = rig.get_pose()
	var u := PosePack.unpack(PosePack.pack(p.head, p.left, p.right, 1.0, Vector4(0.1, 0.2, 0.3, 0.4), p.fbt))
	var rt := {"ok": u[0]}
	if u[0]:
		for k in u[6]:
			var v = u[6][k]
			if v is Transform3D or v is Vector3: rt[k] = _v(v.origin if v is Transform3D else v)
	out["roundtrip"] = rt
	return out

## MIRROR OPTICS: stand `stand` m in front of the world mirror, turn it on, then for test points in front of the glass check
## that each EYE's reflected camera puts the point's mirror image exactly where the line eye → image crosses the glass
## (the physics of a plane mirror), and that the two eyes disagree (stereo) by the right amount. Saves both eye images.
func _mirror_check(c: Dictionary) -> void:
	var m = Net.world.get_node_or_null("Mirror") if Net.world else null
	if m == null: _line({"ev": "mark", "name": "mirror", "error": "no mirror"}); return
	m.set_mode(m.Mode.EVERYTHING)
	var n: Vector3 = m.global_transform.basis.z.normalized()
	var g: MeshInstance3D = m._glass
	var stand := float(c.get("stand", 2.0))
	var want: Vector3 = g.global_position + n * stand
	var cam: Camera3D = rig.camera
	rig.global_position += Vector3(want.x - cam.global_position.x, 0, want.z - cam.global_position.z)
	rig.global_rotation.y = atan2(n.x, n.z)                     # face the glass (−Z = −n)
	for k in 12: await get_tree().process_frame
	var eyes: Array = m.eye_positions(cam)
	var worst := 0.0; var disp := []
	var mx: Vector3 = m.global_transform.basis.x.normalized(); var my: Vector3 = m.global_transform.basis.y.normalized()
	for P in [g.global_position + n * 0.5 + mx * 0.3, g.global_position + n * 1.2 - my * 0.4, g.global_position + n * 0.2 + mx * -0.5 + my * 0.6]:
		var d0: float = (P - g.global_position).dot(n)
		var Pm: Vector3 = P - 2.0 * d0 * n                       # the mirror image of P
		var uvs := []
		for i in 2:
			var e: Vector3 = eyes[i]
			var r: Dictionary = m.reflect_camera(e)
			var cm: Camera3D = [m._cam, m._cam_r][i]
			cm.global_transform = r.xf; cm.set_frustum(m.H, r.offset, r.near, 60.0)
			var vp: SubViewport = [m._vp, m._vp_r][i]
			var px: Vector2 = cm.unproject_position(P)              # where the reflected camera draws P …
			var uv_cam := Vector2(1.0 - px.x / vp.size.x, px.y / vp.size.y)   # … as glass UV (the shader flips x)
			var dir: Vector3 = Pm - e                              # … vs where eye → image crosses the glass
			var t: float = (g.global_position - e).dot(n) / dir.dot(n)
			var hit: Vector3 = e + dir * t
			var loc: Vector3 = g.global_transform.affine_inverse() * hit
			var uv_true := Vector2(loc.x / m.W + 0.5, 0.5 - loc.y / m.H)
			worst = max(worst, (uv_cam - uv_true).length() * m.H)    # metres on the glass
			uvs.append(uv_true)
		disp.append(snappedf((uvs[0] - uvs[1]).length() * m.W, 0.0001))
	var out := {"ev": "mark", "name": "mirror", "worst_m": snappedf(worst, 0.00001), "disparity_m": disp,
		"ipd": snappedf((eyes[0] as Vector3).distance_to(eyes[1]), 0.0001), "right_on": m._vp_r.render_target_update_mode == SubViewport.UPDATE_ALWAYS}
	if c.has("path"):
		await RenderingServer.frame_post_draw
		for i in 2:
			var img: Image = [m._vp, m._vp_r][i].get_texture().get_image()
			if img: img.resize(320, int(320.0 * img.get_height() / img.get_width())); img.save_png(str(c.path) + ("_L.png" if i == 0 else "_R.png"))
	_line(out)

## MIRROR FREEZE (Zeke 10-28/29 "at a specific angle it freezes into a still picture"): place me `stand` m in front of the
## glass (optional), wait a few frames, then report the mirror's own decision (rendering? which material?) against the
## TRUTH = any of a 15×15 grid of points on the glass inside either eye's real projection, and what the OLD test (5 points
## vs the camera's nominal frustum) would have said.
func _mirror_vis(c: Dictionary) -> void:
	var m = Net.world.get_node_or_null("Mirror") if Net.world else null
	if m == null: _line({"ev": "mark", "name": "mirror_vis", "error": "no mirror"}); return
	if m.mode == m.Mode.OFF: m.set_mode(m.Mode.EVERYTHING)
	var n: Vector3 = m.global_transform.basis.z.normalized()
	var g: MeshInstance3D = m._glass
	var cam: Camera3D = rig.camera
	if c.has("stand"):
		var want: Vector3 = g.global_position + n * float(c.stand)
		rig.global_position += Vector3(want.x - cam.global_position.x, 0, want.z - cam.global_position.z)
		rig.global_rotation.y = atan2(n.x, n.z)
	for k in 6: await get_tree().process_frame
	var truth := false
	for v in m.view_projections(cam):
		var inv: Transform3D = (v[1] as Transform3D).affine_inverse()
		for i in 15:
			for j in 15:
				var w: Vector3 = g.global_transform * Vector3((i / 14.0 - 0.5) * m.W, (j / 14.0 - 0.5) * m.H, 0.0)
				var vp: Vector3 = inv * w
				var q: Vector4 = (v[0] as Projection) * Vector4(vp.x, vp.y, vp.z, 1.0)
				if q.w > 0.0 and absf(q.x) <= q.w and absf(q.y) <= q.w and q.z >= -q.w and q.z <= q.w: truth = true
	var old5 := false
	for corner in [Vector3(-m.W, -m.H, 0), Vector3(m.W, -m.H, 0), Vector3(-m.W, m.H, 0), Vector3(m.W, m.H, 0), Vector3.ZERO]:
		if cam.is_position_in_frustum(g.global_transform * (corner * 0.5)): old5 = true
	_line({"ev": "mark", "name": "mirror_vis", "active": m._active, "truth": truth, "old5": old5,
		"live_mat": g.material_override == m._mat, "updating": m._vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
		"d": snappedf((cam.global_position - g.global_position).dot(n), 0.001), "head_fwd": _v(-cam.global_basis.z)})

## STANDING ON PROPS (field test P0): put a prop right under my feet (me on top of it), spin it, then report — the suite
## watches my origin + body velocity drift while I stand there
func _under(c: Dictionary) -> void:
	var p = Props._props.get(str(c.get("prop", "")))
	if p == null: _line({"ev": "mark", "name": "under", "error": "no prop"}); return
	var r := 0.1
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		var bb: AABB = (mi as MeshInstance3D).get_aabb()
		r = max(r, max(bb.size.x, bb.size.y, bb.size.z) * 0.5 * (mi as Node3D).global_basis.get_scale().x)
		break
	var feet: Vector3 = rig.body.global_position
	p.freeze = false
	p.global_position = feet + Vector3(0, r + 0.01, 0)
	p.linear_velocity = Vector3.ZERO
	var sp: Array = c.get("spin", [0, 0, 0])
	p.angular_velocity = Vector3(sp[0], sp[1], sp[2])
	rig.global_position += Vector3(0, 2.0 * r + 0.03, 0)
	_line({"ev": "mark", "name": "under", "r": snappedf(r, 0.001), "mass": p.mass, "prop": str(c.prop)})

func _node_pt(c: Dictionary) -> void:
	var n: Node3D = Net.world.get_node_or_null(str(c.get("node", ""))) if Net.world else null
	if n == null: _line({"ev": "mark", "name": "node_pt", "error": "no node"}); return
	var l: Array = c.get("local", [0, 0, 0])
	_line({"ev": "mark", "name": "node_pt", "at": _v(n.to_global(Vector3(l[0], l[1], l[2]))), "basis": _b(n.global_basis)})

func _pose(c: Dictionary) -> void:
	var p = Props._props.get(str(c.get("prop", "")))
	if p == null: _line({"ev": "mark", "name": "pose", "error": "no prop"}); return
	_line({"ev": "mark", "name": "pose", "prop": str(c.prop), "at": _v(p.global_position), "basis": _b(p.global_basis),
		"w": _v(p.angular_velocity), "v": _v(p.linear_velocity), "freeze": p.freeze, "sleep": p.sleeping, "wc": Strength.weight_contacts})

func _cloth(c: Dictionary) -> void:
	var cl: SoftBody3D = null
	for n in get_tree().root.find_children(str(c.get("name", "Flag")), "SoftBody3D", true, false): cl = n; break
	if cl == null: _line({"ev": "mark", "name": "cloth", "error": "no cloth"}); return
	if c.has("still"):                                # (bug pass 2 #3, tests) breeze + blower off / back on — a control-variable
		if bool(c.still) and not cl.has_meta("_wind0"):    # strike: with the wind on, the sheet moves 8–16 cm in 0.4 s by itself
			cl.set_meta("_wind0", [cl.wind, cl.gust, cl.extra_wind]); cl.wind = Vector3.ZERO; cl.gust = 0.0; cl.extra_wind = Callable()
		elif not bool(c.still) and cl.has_meta("_wind0"):
			var w0: Array = cl.get_meta("_wind0"); cl.wind = w0[0]; cl.gust = w0[1]; cl.extra_wind = w0[2]; cl.remove_meta("_wind0")
	if c.has("script_off"): cl.set_physics_process(not bool(c.script_off))
	if c.has("mask"): cl.collision_mask = int(c.mask)
	if c.has("contacts"):                             # what the sheet's points touch (static bodies near it)
		var space := cl.get_world_3d().direct_space_state; var seen := {}
		for i in int(cl.state().points):
			var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = 0.03; q.shape = sp
			q.transform = Transform3D(Basis(), cl.get_point_transform(i)); q.collision_mask = cl.collision_mask
			for h in space.intersect_shape(q, 4): seen[str(h.collider.name) + "@" + str(h.collider.get_parent().name if h.collider.get_parent() else "")] = true
		_line({"ev": "mark", "name": "cloth_contacts", "hits": seen.keys(), "mask": cl.collision_mask})
	var st: Dictionary = cl.state()
	var out := {"ev": "mark", "name": "cloth", "cloth": cl.name, "centre": _v(st.centre), "points": st.points, "held": cl.held_points() if cl.has_method("held_points") else 0, "touched": int(st.get("touched", 0))}
	if c.has("near"):
		var q := Vector3(c.near[0], c.near[1], c.near[2]); var bd := INF; var bp := Vector3.ZERO
		for i in int(st.points):
			var pp := cl.get_point_transform(i)
			if pp.distance_to(q) < bd: bd = pp.distance_to(q); bp = pp
		out["nearest"] = _v(bp); out["nearest_d"] = snappedf(bd, 0.0001)
	if c.has("normal"):                               # the sheet's rough plane normal (centre → farthest point × → farthest from that line)
		var cc: Vector3 = st.centre; var fa := cc; var fd := 0.0
		for i in int(st.points):
			var q := cl.get_point_transform(i)
			if q.distance_to(cc) > fd: fd = q.distance_to(cc); fa = q
		var ax := (fa - cc).normalized(); var fb := cc; var fb_d := 0.0
		for i in int(st.points):
			var q := cl.get_point_transform(i); var w := (q - cc) - ax * (q - cc).dot(ax)
			if w.length() > fb_d: fb_d = w.length(); fb = q
		out["normal"] = _v(ax.cross((fb - cc).normalized()).normalized())
	if c.has("seg"):                                  # (bug pass 2 #3) the points within r of a segment (a hand's strike path)
		var a := Vector3(c.seg[0][0], c.seg[0][1], c.seg[0][2]); var b := Vector3(c.seg[1][0], c.seg[1][1], c.seg[1][2])
		var r: float = float(c.get("seg_r", 0.08)); var ids := []
		for i in int(st.points):
			var pp := cl.get_point_transform(i); var ab := b - a
			var t: float = clampf((pp - a).dot(ab) / max(ab.length_squared(), 1e-9), 0.0, 1.0)
			if pp.distance_to(a + ab * t) <= r: ids.append(i)
		out["seg_idx"] = ids
	if c.has("track"):                                # mean of those points now + mean of all the OTHER points (the wind's share)
		var tk := {}; for i in c.track: tk[int(i)] = true
		var sa := Vector3.ZERO; var na := 0; var sb := Vector3.ZERO; var nb := 0
		for i in int(st.points):
			var pp := cl.get_point_transform(i)
			if tk.has(i): sa += pp; na += 1
			else: sb += pp; nb += 1
		out["track_mean"] = _v(sa / max(na, 1)); out["rest_mean"] = _v(sb / max(nb, 1))
	_line(out)

## where my COLLISION hands are (they stop at things; the tracked palm doesn't) + what each hand holds
func _chand() -> Array:
	var out := []
	for c in [rig.left, rig.right]:
		var ch = c.get_node_or_null("CollisionHand")
		out.append(_v(ch.global_position) if ch else null)
	return out

func _held_ids() -> Array:
	var out := []
	for c in [rig.left, rig.right]:
		var pk = c.find_child("FunctionPickup", true, false)
		var o = pk.picked_up_object if pk else null
		out.append(str(o.get("prop_id")) if o and is_instance_valid(o) else ("" if pk else "NOPICKUP"))
	return out

func grab_debug() -> Array:
	var out := []
	for c in [rig.left, rig.right]:
		var pk = c.find_child("FunctionPickup", true, false)
		if pk == null: out.append("none"); continue
		var near := []
		for o in pk._object_in_grab_area: near.append(str(o.get("prop_id")))
		var ga = pk.get("_grab_area")
		out.append({"near": near, "grip": c.get_float("grip"), "enabled": pk.enabled, "mask": ga.collision_mask if ga else -1,
			"area_at": _v(ga.global_position) if ga else null, "mon": ga.monitoring if ga else null})
	return out

## (10-30, PHYSICS HAND ON THE VISIBLE PALM — harness xr/xr_palmgrab) per hand: the palm everyone SEES (_palm_pose), its
## outward normal, the grab sphere's centre, the collision hand, its palm collider, the aim point; with "prop": the
## distance from the visible palm to that prop's nearest collider surface (0 = touching / inside)
func _palmgrab(c: Dictionary) -> void:
	var out := {"ev": "mark", "name": "palmgrab"}
	for i in 2:
		var ctl: XRController3D = rig.left if i == 0 else rig.right
		var pp: Transform3D = rig._palm_pose(i)
		var pk = ctl.find_child("FunctionPickup", true, false)
		var ch = ctl.get_node_or_null("CollisionHand")
		var palm_cs: Node3D = null
		if ch: for n in ch.get_children(true): if n is CollisionShape3D and n.name == "Palm": palm_cs = n
		var row := {"palm": _v(pp.origin), "out": _v(pp.basis.x.normalized() * (1.0 if i == 0 else -1.0)),
			"grab": _v(pk.global_position) if pk else null, "area": _v(pk.get("_grab_area").global_position) if pk and pk.get("_grab_area") else null,
			"ch": _v(ch.global_position) if ch else null, "palm_box": _v(palm_cs.global_position) if palm_cs else null,
			"aim": _v(ctl.global_position), "aim_guess": _v(ctl.global_transform * Vector3(-0.02 if i == 0 else 0.02, -0.05, 0.10)), "held": str(pk.picked_up_object.get("prop_id")) if pk and is_instance_valid(pk.picked_up_object) else ""}
		var p = Props._props.get(str(c.get("prop", "")))
		if p:
			row["surf"] = snappedf(load("res://scripts/pickup_surface.gd").surface_dist(p, pp.origin), 0.0001)
			row["prop_at"] = _v(p.global_position)
		out["L" if i == 0 else "R"] = row
	_line(out)

func _put(c: Dictionary) -> void:
	var p = Props._props.get(str(c.get("prop", "")))
	if p == null: _line({"ev": "mark", "name": "put", "error": "no prop"}); return
	var a: Array = c.at
	p.freeze = false; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
	p.global_transform = Transform3D(Basis(), Vector3(a[0], a[1], a[2]))
	var gs: float = p.gravity_scale
	p.gravity_scale = 0.0
	get_tree().create_timer(float(c.get("float_s", 2.5))).timeout.connect(func(): if is_instance_valid(p): p.gravity_scale = gs)
	_line({"ev": "mark", "name": "put", "prop": str(c.prop)})

## ── (bugpass4 11-02, the two-hand bow on the boat) ─────────────────────────────────────────────────────────────────────
## RIDE: a 3 × 3 m kinematic RAFT (AnimatableBody3D, WORLD layer) appears under my feet and moves like a boat — surge `v`,
## heave, yaw + roll swells — so the PlayerBody stands on a real moving platform (XR Tools carries it by ground velocity)
var _raft: AnimatableBody3D = null
var _ride := {}
var _ride_t := 0.0
var _raft0 := Transform3D()
func _ride_start(c: Dictionary) -> void:
	if _raft == null:
		_raft = AnimatableBody3D.new(); _raft.sync_to_physics = false; _raft.collision_layer = Layers.WORLD; _raft.collision_mask = 0
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(3.0, 0.2, 3.0); cs.shape = bs; _raft.add_child(cs)
		var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = bs.size; mi.mesh = bm; _raft.add_child(mi)
		rig.get_parent().add_child(_raft)
		var feet: Vector3 = rig.body.global_position
		_raft0 = Transform3D(Basis(), feet + Vector3(0, 0.15, 0))      # deck 0.25 m above the floor
		_raft.global_transform = _raft0
		rig.body.teleport(Transform3D(rig.body.global_basis, feet + Vector3(0, 0.27, 0)))
	_ride = c; _ride_t = 0.0
	_line({"ev": "mark", "name": "ride", "deck": _v(_raft0.origin + Vector3(0, 0.1, 0))})

func _ride_step(delta: float) -> void:
	if _raft == null or _ride.is_empty(): return
	_ride_t += delta
	if _ride_t > float(_ride.get("secs", 10.0)): _ride = {}; return
	var t := _ride_t
	var w := func(k: String) -> float:
		var a: Array = _ride.get(k, [0.0, 1.0]); return float(a[0]) * sin(TAU * float(a[1]) * t)
	var vv: Array = _ride.get("v", [0, 0, 0])
	var o: Vector3 = _raft0.origin + Vector3(vv[0], vv[1], vv[2]) * t + Vector3(0, w.call("heave"), 0)
	var b := Basis(Vector3.UP, deg_to_rad(w.call("yaw"))) * Basis(Vector3.FORWARD, deg_to_rad(w.call("roll")))
	_raft.global_transform = Transform3D(b, o)

## TRACK: every physics tick for `secs`, a held prop against where its hands want it (the grab driver's target) and against
## the holding controller's frame (the sim's controllers are scripted STILL ⇒ in that frame the prop should be still):
## gap / angle error p95+max, tick-to-tick jitter (2nd difference of its pose in the hand frame), contacts with MY collision
## hands that aren't excepted (the free hand shoving it), how many hands hold it, slips
var _trk := {}
func _track_start(c: Dictionary) -> void:
	_trk = {"prop": str(c.get("prop", "")), "n": int(float(c.get("secs", 3.0)) * Engine.physics_ticks_per_second), "gap": [], "ang": [],
		"rel": [], "relr": [], "hand_ct": 0, "hands": [], "lost": 0, "tag": str(c.get("tag", ""))}

func _track_step() -> void:
	if _trk.is_empty(): return
	var p = Props._props.get(_trk.prop)
	var d = p._grab_driver if p and p.is_picked_up() else null
	if d == null or not is_instance_valid(d.primary):
		_trk.lost += 1
	else:
		# (11-02) the prop's pose read here is the END OF THE LAST physics step; the rig/controllers have ALREADY moved this tick.
		# So it's judged against the hand + target as they were LAST tick (what the step it just finished was solving toward;
		# what a frame renders together). Same-tick reads put a fake v·dt offset + the platform's jerk into anything on a moving rig.
		var T: Transform3D = d.global_transform
		var lp: Vector3 = d.primary.transform.origin
		var ctl: Node3D = d.primary.controller if d.primary.controller else rig
		var prevT: Transform3D = _trk.get("pT", T); var prevC: Transform3D = _trk.get("pC", ctl.global_transform)
		_trk.pT = T; _trk.pC = ctl.global_transform
		_trk.gap.append((p.global_transform * lp).distance_to(prevT * lp))
		_trk.ang.append(rad_to_deg(_qang((prevT.basis.orthonormalized() * p.global_basis.orthonormalized().inverse()).get_rotation_quaternion())))
		var rel: Transform3D = prevC.affine_inverse() * p.global_transform
		_trk.rel.append(rel.origin); _trk.relr.append(rel.basis.orthonormalized().get_rotation_quaternion())
		if not _trk.has("cw"): _trk["cw"] = []; _trk["bw"] = []
		_trk.cw.append(prevC.origin); _trk.bw.append(p.global_position)
		if p.get("_hj_R") != null:                       # did the hold see THIS tick's rig pose? (0 = yes; v·dt = a tick stale)
			if not _trk.has("stale"): _trk["stale"] = []
			_trk.stale.append((rig.global_position - (p._hj_R as Transform3D).origin).length())
		_trk.hands.append(2 if d.secondary else 1)
		var hd := _free_hand_depth(p)
		if hd > 0.002: _trk.hand_ct += 1
		_trk.hd = maxf(float(_trk.get("hd", 0.0)), hd)
	_trk.n -= 1
	if _trk.n > 0: return
	var out := {"ev": "mark", "name": "track", "prop": _trk.prop, "tag": _trk.tag, "lost": _trk.lost, "hand_contact_ticks": _trk.hand_ct,
		"hand_depth_max": snappedf(float(_trk.get("hd", 0.0)), 0.0001)}
	var pq := func(a: Array, q: float) -> float:
		if a.is_empty(): return -1.0
		var b := a.duplicate(); b.sort(); return snappedf(float(b[mini(int(b.size() * q), b.size() - 1)]), 0.0001)
	out["gap"] = [pq.call(_trk.gap, 0.5), pq.call(_trk.gap, 0.95), pq.call(_trk.gap, 1.0)]
	out["ang"] = [pq.call(_trk.ang, 0.5), pq.call(_trk.ang, 0.95), pq.call(_trk.ang, 1.0)]
	var jit := []; var jr := []; var dev := []
	var r: Array = _trk.rel; var rq: Array = _trk.relr
	var mean := Vector3.ZERO
	for x in r: mean += x
	if r.size(): mean /= r.size()
	for x in r: dev.append((x - mean).length())
	for i in range(2, r.size()):
		jit.append(((r[i] - r[i - 1]) - (r[i - 1] - r[i - 2])).length())
		var q0: Quaternion = rq[i - 2]; var q1: Quaternion = rq[i - 1]; var q2: Quaternion = rq[i]
		var w1 := _qang(q1 * q0.inverse()); var w2 := _qang(q2 * q1.inverse())
		jr.append(rad_to_deg(abs(w2 - w1)))
	var cj := []; var bj := []
	var cw: Array = _trk.get("cw", []); var bw: Array = _trk.get("bw", [])
	for i in range(2, cw.size()):
		cj.append(((cw[i] - cw[i - 1]) - (cw[i - 1] - cw[i - 2])).length()); bj.append(((bw[i] - bw[i - 1]) - (bw[i - 1] - bw[i - 2])).length())
	out["hand_jit_w"] = [pq.call(cj, 0.5), pq.call(cj, 0.95), pq.call(cj, 1.0)]      # the holding controller's own world 2nd difference
	out["prop_jit_w"] = [pq.call(bj, 0.5), pq.call(bj, 0.95), pq.call(bj, 1.0)]
	out["rig_stale"] = [pq.call(_trk.get("stale", []), 0.5), pq.call(_trk.get("stale", []), 0.95), pq.call(_trk.get("stale", []), 1.0)]
	out["dev"] = [pq.call(dev, 0.5), pq.call(dev, 0.95), pq.call(dev, 1.0)]       # m from its mean pose in the hand frame
	out["jit"] = [pq.call(jit, 0.5), pq.call(jit, 0.95), pq.call(jit, 1.0)]       # m, 2nd difference per tick
	out["jit_deg"] = [pq.call(jr, 0.5), pq.call(jr, 0.95), pq.call(jr, 1.0)]
	var h: Array = _trk.hands
	out["two_hand_frac"] = snappedf(float(h.count(2)) / max(h.size(), 1), 0.001)
	out["ticks"] = h.size()
	_trk = {}
	_line(out)

func _bow(c: Dictionary) -> void:
	var b = Props._props.get(str(c.get("prop", "")))
	if b == null or not b.is_in_group("bow"): _line({"ev": "mark", "name": "bow", "error": "no bow"}); return
	if c.get("load", false) and not b.loaded:          # an arrow on the string (what try_nock_item leaves; the nocking itself = nocktest/bowphys)
		b.loaded = true; b._nocked.visible = true; b.sigma = 0.0
	var arr = load("res://scripts/arrow.gd").newest
	var dh = b.drawing_hand
	_line({"ev": "mark", "name": "bow", "loaded": b.loaded, "drawing": dh != null and is_instance_valid(dh),
		"drawing_side": ("left" if dh == rig.palm_l else ("right" if dh == rig.palm_r else "?")) if dh != null and is_instance_valid(dh) else "",
		"draw": snappedf(b._draw_d, 0.001), "nock": _v(b.nock_world()), "at": _v(b.global_position), "basis": _b(b.global_basis),
		"arrow": [str(arr.get_instance_id()), _v(arr.global_position), _v(arr.vel)] if arr and is_instance_valid(arr) else null,
		"hands": (2 if b._grab_driver and b._grab_driver.secondary else (1 if b.is_picked_up() else 0)),
		"v0": _arrow_v0(arr) if arr and is_instance_valid(arr) else -1.0,
		"target": _b(b._grab_driver.global_basis) if b._grab_driver else null,
		"g1": [_v(b._grab_driver.primary.transform.origin), _b(b._grab_driver.primary.transform.basis)] if b._grab_driver and b._grab_driver.primary else null,
		"g2": [_v(b._grab_driver.secondary.transform.origin), _b(b._grab_driver.secondary.transform.basis)] if b._grab_driver and b._grab_driver.secondary else null,
		"w": _v(b.angular_velocity)})

## an arrow's LAUNCH speed: its first two flight-track points (one physics tick apart) — not its speed now (it may have hit)
func _arrow_v0(arr) -> float:
	var tr = arr.get("track")
	if tr == null or (tr as PackedVector3Array).size() < 2: return -1.0
	return snappedf(((tr as PackedVector3Array)[1] - (tr as PackedVector3Array)[0]).length() * Engine.physics_ticks_per_second, 0.01)

## a rotation's angle the SHORT way (get_angle() of a −w quaternion reads a 2° turn as 358°)
static func _qang(q: Quaternion) -> float:
	return 2.0 * acos(clampf(absf(q.w), 0.0, 1.0))

## deepest overlap (m) between a prop and one of MY collision hands it does NOT except (= a hand not holding it)
func _free_hand_depth(p) -> float:
	var worst := 0.0
	var space: PhysicsDirectSpaceState3D = (p as Node3D).get_world_3d().direct_space_state
	var ex: Array = p.get("_except_hands") if p.get("_except_hands") != null else []
	for c in [rig.left, rig.right]:
		var ch = c.get_node_or_null("CollisionHand")
		if ch == null or ex.has(ch): continue
		for cs in (ch as Node).find_children("*", "CollisionShape3D", false, false):
			if (cs as CollisionShape3D).shape == null or (cs as CollisionShape3D).disabled: continue
			var q := PhysicsShapeQueryParameters3D.new(); q.shape = (cs as CollisionShape3D).shape
			q.transform = (cs as Node3D).global_transform; q.collision_mask = 0xFFFFFFFF
			var hits := space.intersect_shape(q, 16)
			var exr: Array[RID] = []
			for h in hits: if h.collider != p: exr.append(h.rid)
			if exr.size() == hits.size(): continue
			q.exclude = exr
			var pts := space.collide_shape(q, 8)
			for k in range(0, pts.size() - 1, 2): worst = max(worst, (pts[k] as Vector3).distance_to(pts[k + 1]))
	return worst

func _place(c: Dictionary) -> void:
	var p = Props._props.get(str(c.get("prop", "")))
	if p == null: _line({"ev": "mark", "name": "place", "error": "no prop"}); return
	var ctl: XRController3D = rig.left if str(c.get("side", "right")) == "left" else rig.right
	p.freeze = false; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
	var gs: float = p.gravity_scale
	p.gravity_scale = 0.0                              # it floats in the palm a moment (a frozen body never enters grab areas)
	get_tree().create_timer(2.5).timeout.connect(func(): if is_instance_valid(p): p.gravity_scale = gs)
	var pk = ctl.find_child("FunctionPickup", true, false)
	var at: Vector3 = (pk.get("_grab_area").global_position if pk and pk.get("_grab_area") else ctl.global_position)
	var palm_side := 1.0 if ctl == rig.left else -1.0                         # in front of the PALM (left palm faces +x), clear
	# (10-31) "dist": how far in front of the palm its CENTRE goes — a big thing (the 0.24 m boulder) sits outside the hand
	p.global_position = at + ctl.global_basis * Vector3(palm_side * float(c.get("dist", 0.065)), 0, 0)   # of the 3 cm palm box, inside the grab sphere
	_line({"ev": "mark", "name": "place", "prop": str(c.prop)})

var _watch: Array = []
func _watched() -> Dictionary:
	var out := {}
	for id in _watch:
		var p = Props._props.get(str(id))
		if p: out[str(id)] = [_v(p.global_position), p.collision_layer, p.freeze, snappedf(p.mass, 0.0001), _v(p.global_basis.y), snappedf(float(p.get("hold_gap") if p.get("hold_gap") != null else -1.0), 0.0001), snappedf(float(p.get("strain") if p.get("strain") != null else -1.0), 0.01), p.get("phys_hold")]
	if _watch.size() >= 2 and out.size() >= 2: out["pen"] = _penetration(Props._props.get(str(_watch[0])), Props._props.get(str(_watch[1])))
	if _watch_contacts:
		var cc := {}
		for id in _watch:
			var p = Props._props.get(str(id))
			if p: cc[str(id)] = _contacts_of(p)
		out["contacts"] = cc
	return out

## (bug pass 2) every collider a watched prop overlaps right now, by name → depth (m) — WHO is squeezing it
var _watch_contacts := false
func _contacts_of(a) -> Dictionary:
	var out := {}
	var space: PhysicsDirectSpaceState3D = (a as Node3D).get_world_3d().direct_space_state
	for cs in (a as Node).find_children("*", "CollisionShape3D", false, false):
		if (cs as CollisionShape3D).shape == null or (cs as CollisionShape3D).disabled: continue
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = (cs as CollisionShape3D).shape
		q.transform = (cs as Node3D).global_transform; q.collision_mask = 0xFFFFFFFF
		var ex: Array[RID] = [(a as CollisionObject3D).get_rid()]
		q.exclude = ex
		var hits := space.intersect_shape(q, 16)
		for h in hits:
			var ex2: Array[RID] = [(a as CollisionObject3D).get_rid()]
			for h2 in hits: if h2.rid != h.rid: ex2.append(h2.rid)
			q.exclude = ex2
			var pts := space.collide_shape(q, 8)
			var worst := 0.0
			for k in range(0, pts.size() - 1, 2): worst = max(worst, (pts[k] as Vector3).distance_to(pts[k + 1]))
			var nm := str(h.collider.get("prop_id")) if h.collider and h.collider.get("prop_id") != null else (str(h.collider.get_parent().name) + "/" + str(h.collider.name) if h.collider else "?")
			out[nm] = max(float(out.get(nm, 0.0)), snappedf(worst, 0.0001))
	return out

## how deep the first two watched props' COLLIDERS overlap (m; 0 = apart/touching) — Jolt's own contact pairs
## (xr_hold H2: "two held cans pass through each other" measured on the cans themselves, not on the hands — bug pass 1)
func _penetration(a, b) -> float:
	if a == null or b == null: return -1.0
	var space: PhysicsDirectSpaceState3D = (a as Node3D).get_world_3d().direct_space_state
	var worst := 0.0
	for cs in (a as Node).find_children("*", "CollisionShape3D", false, false):
		if (cs as CollisionShape3D).shape == null or (cs as CollisionShape3D).disabled: continue
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = (cs as CollisionShape3D).shape
		q.transform = (cs as Node3D).global_transform; q.collision_mask = (b as CollisionObject3D).collision_layer
		var ex: Array[RID] = [(a as CollisionObject3D).get_rid()]
		for hit in space.intersect_shape(q, 16):                  # only B: anything else on its layer (a hand, a held thing) is not B
			if hit.collider != b: ex.append(hit.rid)
		q.exclude = ex
		var pts := space.collide_shape(q, 16)
		for k in range(0, pts.size() - 1, 2): worst = max(worst, (pts[k] as Vector3).distance_to(pts[k + 1]))
	return snappedf(worst, 0.0001)

func _run() -> Dictionary:
	var r = rig.get("run")
	if r == null: return {}
	var inlist := false
	var pb = rig.body
	if pb and "_movement_providers" in pb: inlist = pb._movement_providers.has(r)
	return {"swing": snappedf(r.swing, 0.01), "engaged": r.engaged, "speed": snappedf(r.speed, 0.01), "conf": snappedf(r._conf, 0.01),
		"in_list": inlist, "enabled": r.enabled, "stick_click": rig.input_state(0).get("stick_click", false)}

## BUTTONS (field test P1 "fire ~3 in before the fingertip reaches"): the nearest press_button; when it fires, report where
## my real fingertip was (palm pose, fingers along −Z, 9.5 cm) relative to the cap's top
var _btn_node: Node3D
func _btn(c: Dictionary) -> void:
	var best: Node3D = null; var bd := INF
	for b in get_tree().get_nodes_in_group("pressable"):
		if c.get("flush", false) and not b.flush: continue     # {"cmd":"btn","flush":true}: the nearest FLUSH one (the REFILL cap)
		var d: float = (b as Node3D).global_position.distance_to(rig.camera.global_position)
		if d < bd: bd = d; best = b
	if best == null: _line({"ev": "mark", "name": "btn", "error": "none"}); return
	if _btn_node != best:
		_btn_node = best
		best.pressed.connect(func():
			var tip: Vector3 = rig.palm_r.global_transform * Vector3(0, 0, -0.095)
			var top: Vector3 = best.to_global(Vector3(0, best.rest_y + best.cap_h * 0.5, 0))
			_line({"ev": "mark", "name": "btn_fired", "tip_above_top": snappedf(tip.y - top.y, 0.001)}))
	var top: Vector3 = best.to_global(Vector3(0, best.rest_y + best.cap_h * 0.5, 0))
	_line({"ev": "mark", "name": "btn", "top": _v(top), "dist": snappedf(bd, 0.01)})

func _shards_info() -> Dictionary:
	var n := 0; var kg := 0.0; var vmax := 0.0; var of := ""; var held := 0; var lowest := INF
	for b in get_tree().root.find_children("*", "RigidBody3D", true, false):
		if not b.has_meta("shard_of"): continue
		n += 1; kg += b.mass; vmax = maxf(vmax, b.linear_velocity.length()); of = str(b.get_meta("shard_of"))
		lowest = minf(lowest, b.global_position.y)
		if b.has_method("is_picked_up") and b.is_picked_up(): held += 1
	return {"n": n, "kg": snappedf(kg, 0.0001), "vmax": snappedf(vmax, 0.01), "of": of, "held": held, "lowest": snappedf(lowest, 0.01) if n else null}

func _hold(c: Dictionary) -> void:
	var a: Array = c.get("near", [0, 0, 0]); var near := Vector3(a[0], a[1], a[2])
	var best: Node3D = null; var bd := INF
	for n in get_tree().root.find_children("*", "StaticBody3D", true, false):
		if not (n is XRToolsClimbable): continue
		var d: float = (n as Node3D).global_position.distance_to(near)
		if d < bd: bd = d; best = n
	if best == null: _line({"ev": "mark", "name": "hold", "error": "none"}); return
	_line({"ev": "mark", "name": "hold", "at": _v(best.global_position), "r": 0.07})

func _climbing() -> bool:
	for n in rig.find_children("*", "XRToolsMovementClimb", true, false):
		return n.get("_left_handle") != null or n.get("_right_handle") != null
	return false

func _hang(c: Dictionary) -> void:
	var a: Array = c.get("near", [0, 0, 0]); var near := Vector3(a[0], a[1], a[2])
	var best: Node3D = null; var bd := INF
	for n in get_tree().root.find_children("*", "StaticBody3D", true, false):
		if not (n is XRToolsClimbable): continue
		var d: float = (n as Node3D).global_position.distance_to(near)
		if d < bd: bd = d; best = n
	if best == null: _line({"ev": "mark", "name": "hang", "error": "none"}); return
	var h: Vector3 = best.global_position
	var out := Vector3(-h.x, 0, 6.0 - h.z).normalized()
	var cam: Vector3 = rig.camera.global_position
	var want := Vector3(h.x, h.y - 0.25, h.z) + out * 0.55            # where my HEAD should be
	rig.body.teleport(Transform3D(rig.body.global_basis, rig.body.global_position + (want - cam)))
	await get_tree().physics_frame
	var pk = rig.right.find_child("FunctionPickup", true, false)
	if pk:
		if not pk._object_in_grab_area.has(best): pk._object_in_grab_area.append(best)
		pk._pick_up_object(best)
	_line({"ev": "mark", "name": "hang", "at": _v(h)})

func _gest_rt() -> Array:                                 # what everyone else would receive (PosePack round trip)
	var p: Dictionary = rig.get_pose()
	var u := PosePack.unpack(PosePack.pack(p.head, p.left, p.right, 1.0, Vector4.ZERO, p.get("fbt", {}), p.get("gest", [0, 0])))
	return u[7] if u[0] else []

## a point in a Viewport2Din3D's 2D viewport → the world point on its screen's front face (XR Tools' global_to_viewport inverted)
static func _vp_world(v3: Node3D, p: Vector2) -> Array:
	var cs: CollisionShape3D = v3.get_node("StaticBody3D/CollisionShape3D")
	var ss: Vector2 = v3.screen_size; var vs: Vector2 = v3.viewport_size
	return _v(cs.global_transform * Vector3((p.x / vs.x - 0.5) * ss.x, (0.5 - p.y / vs.y) * ss.y, 0.01))

## (10-29, Zeke's three menu fixes) the settings panel as the laser sees it: named widgets' world centres, open dropdowns +
## their items, the page scroll, the focused text field, the VR keyboard + its keys. {"tab":i} switches tab first.
## (friends-1103, xr_setup.py) the first-launch wizard: up? which page? Next allowed? + Settings' setup bookkeeping
func _setup_state() -> Dictionary:
	var root = rig.menu_panel.get("scene_node")
	var w = root.get("wizard") if root else null
	var on: bool = w != null and is_instance_valid(w)
	return {"on": on, "step": w.flow.step() if on else "", "next_off": w._next.disabled if on else true, "hint": w._hint.text if on else "",
		"done": bool(Settings.get_value("setup", "done")), "due": Settings.setup_due()}

func _menu_ui(c: Dictionary) -> void:
	var mp = rig.menu_panel; var root = mp.get("scene_node")
	if root == null: _line({"ev": "mark", "name": "menu_ui", "error": "no panel"}); return
	var tabs: TabContainer = root.find_children("*", "TabContainer", true, false)[0]
	if c.has("tab"): tabs.current_tab = int(c.tab); for k in 3: await get_tree().process_frame
	var ctl := {}
	for nm in c.get("names", []):
		var n = root.find_child(str(nm), true, false)
		if n is Control:
			var r: Rect2 = n.get_global_rect()
			ctl[nm] = {"at": _vp_world(mp, r.get_center()), "vis": n.is_visible_in_tree(), "y": snappedf(r.get_center().y, 0.1),
				"text": str(n.get("text")) if n.get("text") != null else "", "items": [], "open": bool(n.get("open")) if n.get("open") != null else false}
			if n.has_method("get_v_scroll_bar"): ctl[nm]["sv"] = n.get_v_scroll_bar().value; ctl[nm]["sv_max"] = n.get_v_scroll_bar().max_value - n.get_v_scroll_bar().page
			if n.get("open") and n.get("list"):              # an open in-panel dropdown: where each choice is
				for b in n.list.find_children("item*", "Button", true, false):
					ctl[nm].items.append({"text": b.text, "at": _vp_world(mp, b.get_global_rect().get_center()), "y": snappedf(b.get_global_rect().get_center().y, 0.1)})
	var popups := []                                      # any Godot popup window open inside the panel (OptionButton era)
	for w in root.find_children("*", "PopupMenu", true, false): if w.visible: popups.append(str(w.get_parent().name))
	var sc = tabs.get_current_tab_control()
	var fo = root.get_viewport().gui_get_focus_owner()
	var out := {"ev": "mark", "name": "menu_ui", "ctl": ctl, "popups": popups, "tab": tabs.current_tab, "n": _v(mp.global_basis.z.normalized()),
		"view": [snappedf(sc.get_global_rect().position.y, 0.1), snappedf(sc.get_global_rect().end.y, 0.1)] if sc is ScrollContainer else [],
		"scroll": sc.scroll_vertical if sc is ScrollContainer else -1, "scroll_max": (sc.get_v_scroll_bar().max_value - sc.size.y) if sc is ScrollContainer else -1,
		"focus": str(fo.name) if fo else "", "laser_on_menu": rig.pointer.last_target == mp.get_node("StaticBody3D")}
	var kb = rig.get("keyboard")
	if kb and kb.get("scene_node"):
		var kr = kb.get("scene_node")
		var keys := {}
		for b in kr.find_children("*", "Button", true, false):          # every key: its WHOLE hit cell (centre + size, px)
			if b.has_meta("key"):
				var r: Rect2 = b.get_global_rect()
				keys[str(b.get_meta("key"))] = {"at": _vp_world(kb, r.get_center()), "w": r.size.x, "h": r.size.y}
		var o: Array = _vp_world(kb, Vector2.ZERO); var px: Array = _vp_world(kb, Vector2(1, 0)); var py: Array = _vp_world(kb, Vector2(0, 1))
		out["kb"] = {"shown": kb.visible, "keys": keys, "n": _v(kb.global_basis.z.normalized()), "layer": kr.get("layer"),
			"laser_on": rig.pointer.last_target != null and rig.pointer.last_target == kb.get_node_or_null("StaticBody3D"),
			"ux": [px[0] - o[0], px[1] - o[1], px[2] - o[2]], "uy": [py[0] - o[0], py[1] - o[1], py[2] - o[2]]}
	_line(out)

## HEADSET OFF/ON (10-30, xr_remount.py): drive the SAME paths the runtime would — user presence + pose_recentered are
## emitted on the OpenXR interface itself (xr_session.gd's connections fire), so the test exercises the real wiring
func _headset(c: Dictionary) -> void:
	var hw = rig.get("headset")
	var xr := XRServer.find_interface("OpenXR")
	if c.has("jump_detect") and hw: hw.jump_detect = bool(c.jump_detect)
	if c.has("worn"):
		if xr and xr.has_signal("user_presence_changed"): xr.emit_signal("user_presence_changed", bool(c.worn))
		elif hw: hw.presence(bool(c.worn))
	if c.get("recenter", false):
		if xr: xr.emit_signal("pose_recentered")
	if c.get("stand", false): rig.calibrate("standing")
	_line({"ev": "mark", "name": "headset", "worn": hw.worn if hw else null, "last": _jsonable(hw.last) if hw else {},
		"offset": rig.body.player_height_offset, "stand_eye": hw.stand_eye() if hw else null})

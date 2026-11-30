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
##   {"cmd":"quit"}                                                         get_tree().quit() straight (the OLD way out)
##   {"cmd":"close_request"}   (exitcrash-1106) what a window close / Alt-F4 delivers: NOTIFICATION_WM_CLOSE_REQUEST
##   {"cmd":"exit"}            (exitcrash-1106) XrExit.request — the clean way out
##   {"cmd":"reset_base"} / {"cmd":"reset"}   (warmlane-1111) a WARM test lane: one game serves suite after suite; reset puts
##                             it back to the reset_base snapshot and says what it could NOT undo (dirty ⇒ the lane relaunches)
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

## (7A perf, p7a-perf-1115) the session memory trace (client_guard's MemTrace): a fresh sample, the last n, the climb verdict
func _mem_trace(c: Dictionary) -> void:
	var mt: Node = null
	for g in get_tree().root.find_children("MemTrace", "", true, false): mt = g; break
	if mt == null:
		_line({"ev": "mark", "name": "mem_trace", "ok": false, "why": "no MemTrace (client_guard not running)"}); return
	var now: Dictionary = mt.sample()
	if c.get("add", false): mt.add(now)
	var n := clampi(int(c.get("n", 60)), 0, 240)
	_line({"ev": "mark", "name": "mem_trace", "ok": true, "now": now, "ring": (mt.ring as Array).slice(-n), "climb": mt.climb(), "warned": mt.warned.keys()})

## (7A perf) the session soak's stages (soak_test.gd) run in the REAL XR client: real GPU, real XR render, the rig in the world
var _soak: Node = null
func _soak_stage(c: Dictionary) -> void:
	if _soak == null or not is_instance_valid(_soak):
		_soak = Node.new(); _soak.set_script(load("res://scripts/soak_test.gd")); _soak.name = "SoakStages"; add_child(_soak)
		_soak.set("net", Net)
	var st := str(c.get("stage", ""))
	if not _soak.has_method("_" + st):
		_line({"ev": "mark", "name": "soak_stage", "stage": st, "ok": false, "why": "no such stage"}); return
	_soak.set("_k", int(_soak.get("_k")) + 1)
	await _soak.call("_" + st)
	_line({"ev": "mark", "name": "soak_stage", "stage": st, "ok": true})

func _line(d: Dictionary) -> void:
	if _f == null: return
	d["t"] = Time.get_ticks_msec() / 1000.0
	_f.store_line(JSON.stringify(d)); _f.flush()

static func _v(v: Vector3) -> Array: return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]
static func _b(b: Basis) -> Array:          # basis columns x, y, z (unit)
	var o := b.orthonormalized()
	return [_v(o.x), _v(o.y), _v(o.z)]

var _slow_ms := 0
func _process(_dt: float) -> void:
	if _slow_ms > 0: OS.delay_msec(_slow_ms)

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
		"gest": rig.gestures.shown if rig.get("gestures") else [], "mocap": {"rec": rig.mocap.recording, "frames": rig.mocap.frames, "path": ProjectSettings.globalize_path(rig.mocap.path) if rig.mocap.path != "" else ""} if rig.get("mocap") else {}, "gest_rt": _gest_rt(), "shards": _shards_info(), "palm_l_pos": _v(rig.palm_l.global_position), "palm_r_pos": _v(rig.palm_r.global_position), "climbing": _climbing(), "mantle": {"active": rig.mantle.active, "last": rig.mantle.last} if rig.get("mantle") else {}, "kick": (rig.kicker.last if rig.get("kicker") else {}), "palm_r_tip": _v(rig.palm_r.global_transform * Vector3(0, 0, -0.095)), "palm_r_z": _v(rig.palm_r.global_basis.z), "palm_dbg": {"pc_trk": rig.palm_r.get_has_tracking_data(), "g_trk": rig.grip_r.get_has_tracking_data(), "from_grip": rig._palm_from_grip, "grip_z": _v(rig.grip_r.global_basis.z), "aim_z": _v(rig.right.global_basis.z), "palm_local_z": _v(rig.palm_r.transform.basis.z), "test_palm": rig.test_palm[1] != null}, "fbox": _fbox(), "grab": _grab(), "hfric": _hfric(), "climbphys": _climbphys()}
	d["scale"] = _scale_state()                                               # (avatarscale-1105) tracking scale
	d["swim"] = _swim()                                                       # (water-1105) floating / strokes (movement_swim.gd)
	d["drawn"] = Engine.get_frames_drawn()                                    # (integ-1105) RENDERED frames: xr/fovlive — a stalled renderer
	d["setup"] = _setup_state()                                               # (friends-1103) the setup wizard in the panel
	d["touch_n"] = rig.touch_count if "touch_count" in rig else -1
	d["legcatch"] = {"active": rig.legcatch.active, "catches": rig.legcatch.catches, "last": rig.legcatch.last} if rig.get("legcatch") else {}   # (street-1105 P3)
	d["stepup"] = {"steps": rig.stepup.steps, "last": rig.stepup.last} if rig.get("stepup") else {}   # (batch3safety-1107 auto step-up)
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
		if chn and chn.get("last_block"): d[side]["ch_block"] = chn.last_block + [Engine.get_physics_frames()]   # (wristmenu3-1109) what held it back, + now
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
	var wm0 = rig.get("wrist_menu")             # (wristmenu-1109) the wrist menu places itself on skeleton_updated: hook it FIRST,
	if wm0 and wm0.has_method("_hook_skel"): wm0._hook_skel()   # so the glue below measures this frame's placement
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
		# (wristmenu-1109, DK-59) GLUE + TIP, measured at the one moment the drawn pose of THIS frame exists: where the wrist
		# MENU square sits in my drawn LEFT HAND bone's frame (m, ÷ my scale), and how far the poke point the menu used this
		# frame was from the index tip actually drawn this frame (the press test's error)
		var wm = rig.get("wrist_menu")
		var lh := sk.find_bone("LeftHand")
		if wm and wm.get("square") and lh >= 0:
			var hb := (g * sk.get_bone_global_pose(lh)).orthonormalized()
			var k: float = float(rig.get("tracking_scale")) if rig.get("tracking_scale") != null else 1.0
			_snap["glue"] = _v(hb.affine_inverse() * wm.square.global_position / k)
		if wm and wm.get("last_tip") is Vector3 and rig.own_body and rig.own_body.get("index_tip") is Array:
			var it = rig.own_body.index_tip[1]
			if it is Vector3: _snap["tip_err"] = snappedf((wm.last_tip as Vector3).distance_to(it), 0.0001)
		# (wristmenu3-1109, test-only) WHY the drawn tip moves against the drawn panel while I fall (xr/wristdrift D3): per hand,
		# the IK's miss (drawn hand bone − its target), and the rig / avatar root / skeleton heights + the palms drive() used vs now
		var ab2 = rig.own_body
		if ab2 and ab2.get("_t") is Dictionary and ab2.get("_drive_palm") is Array:
			var ik := {"rig_y": snappedf(rig.global_position.y, 0.001), "av_dy": snappedf(ab2.global_position.y - rig.global_position.y, 0.001),
				"sk_dy": snappedf(g.origin.y - rig.global_position.y, 0.001), "f": Engine.get_process_frames(), "pf": Engine.get_physics_frames()}
			for sd in ["L", "R"]:
				var hn = ab2._t.get(sd + "Hand")
				var bi2 := sk.find_bone(("Left" if sd == "L" else "Right") + "Hand")
				if hn is Node3D and bi2 >= 0: ik[sd + "_miss"] = _v((g * sk.get_bone_global_pose(bi2)).origin - (hn as Node3D).global_position)
				var dp = ab2._drive_palm[0 if sd == "L" else 1]
				if dp is Transform3D:
					ik[sd + "_drv_rel"] = _v((dp as Transform3D).origin - rig.global_position)
					ik[sd + "_now_rel"] = _v(rig._palm_pose(0 if sd == "L" else 1).origin - rig.global_position)
			_snap["ikdbg"] = ik
		var legs := {}                                 # FINAL (post-IK) leg bones for the FBT suite
		for bn in ["Hips", "LeftFoot", "RightFoot", "LeftLowerLeg", "RightLowerLeg", "UpperChest", "Head", "LeftUpperLeg", "LeftToes", "RightToes"]:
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
			"reset_base": _reset_base()                   # (warmlane-1111) snapshot THIS state as the clean baseline a warm lane resets to
			"reset": _reset(c)                            # (warmlane-1111) back to the baseline between suites → mark "reset" {ok, dirty[]}
			"wrist_poke_log":                            # (wristmenu-1109) {"cmd":"wrist_poke_log","id":"body"}: log that button's press test
				var wm2 = rig.get("wrist_menu")
				if wm2: wm2.poke_log_id = str(c.get("id", "")); wm2.poke_log.clear(); wm2.cross_log.clear()
				_line({"ev": "ack", "cmd": ln})
			"calib_page":                                # (d7a-calibcast-1115) {"cmd":"calib_page","on":true}: the wrist menu shown + its Calib page (no poke)
				var wm3 = rig.get("wrist_menu")
				if wm3:
					var on := bool(c.get("on", true))
					if on and not wm3.shown: wm3._set_shown(true)
					wm3.set_calib_page(on)
					if not on: wm3._set_shown(false)
				_line({"ev": "mark", "name": "calib_page", "calibrating": rig.calibrating() if rig.has_method("calibrating") else null})
			"wrist_toggle":                              # (10-30) open/shut the wrist panel directly (xr_wristfit, when no poke can)
				var wm = rig.get("wrist_menu")
				if wm and wm.shown: wm._toggle_expanded()
				_line({"ev": "ack", "cmd": ln})
			"fbt":                                       # {"cmd":"fbt","poses":{role:[x,y,z(,yaw,pitch,roll deg)]}} origin-local fake trackers ({} = off)
				var tp := {}                             # (d7a-fbt-1115) + pitch/roll (YXZ euler, deg) · "triggers": both held · "pose": the Body countdown
				for r in c.get("poses", {}):
					var a: Array = c.poses[r]
					var eu := Vector3(deg_to_rad(float(a[4])) if a.size() > 4 else 0.0, deg_to_rad(float(a[3])) if a.size() > 3 else 0.0, deg_to_rad(float(a[5])) if a.size() > 5 else 0.0)
					tp[r] = Transform3D(Basis.from_euler(eu, EULER_ORDER_YXZ), Vector3(a[0], a[1], a[2]))
				if c.has("poses"): rig.fbt.test_poses = tp if not tp.is_empty() else null
				rig.fbt.save_session = false
				if c.has("triggers"): rig.fbt.test_triggers = c.triggers
				if c.has("ignore_s"): rig.fbt.ignore_s = float(c.ignore_s)
				if c.get("calibrate", false): rig.fbt.calibrate()
				if c.get("pose", false): rig.fbt.calibrate_pose()
				_line({"ev": "ack", "cmd": "fbt"})
			"avatar_size":                                # (avatarscale-1105) {"cmd":"avatar_size","id":"kyle","mult":1.5} test-only authored size, rebuilds my body
				var AB = load("res://scripts/avatar_body.gd")
				AB._size_test()
				if float(c.get("mult", 1.0)) == 1.0: AB.size_test.erase(str(c.get("id", "")))
				else: AB.size_test[str(c.get("id", ""))] = float(c.get("mult", 1.0))
				rig._rebuild_own_body()
				_line({"ev": "ack", "cmd": "avatar_size"})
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
			"barhang": _barhang(c)                        # (swing9) {"cmd":"barhang","near":[x,y,z]} head 0.5 m under the nearest SWING bar, both hands grab it
			"swingbars": _swingbars(c)                    # (swing9) every swing bar within "radius" of "near": [{at, axis, half}]
			"hold": _hold(c)                              # the climbing hold nearest a point (world): centre + radius
			"holds": _holds(c)                            # (fix6alive-1115) every climbing hold within "radius" of "near": [[x,y,z], …]
			"river": _river_mark()                        # (water-1105) the river's frame: a channel spot, the bank direction, levels
			"btn": _btn(c)                                # nearest push-button: its cap top + a mark with my fingertip when it fires
			"under": _under(c)                            # {"cmd":"under","prop":id,"spin":[x,y,z]} a prop under my feet, spinning
			"node_pt": _node_pt(c)                        # {"cmd":"node_pt","node":"ForceFields","local":[x,y,z]} → world point + basis (10-27)
			"ledge": _ledge(c)                            # (street-1105 P3) {"cmd":"ledge","at":[x,y,z],"size":[sx,sy,sz]} a static WORLD box (test only)
			"pose": _pose(c)                              # {"cmd":"pose","prop":id} → a prop's world pose + velocities (10-27)
			"slime":                                      # {"cmd":"slime"} → every slime blob's centre (10-27)
				var bl := {}
				for sl in get_tree().get_nodes_in_group("slime"): bl[str(sl.blob_id)] = _v(sl.centroid())
				_line({"ev": "mark", "name": "slime", "blobs": bl})
			"cloth": _cloth(c)                            # {"cmd":"cloth","name":"Flag","near":[x,y,z]} → its centre + nearest point (10-27)
			"watch": _watch = c.get("props", []); _watch_contacts = bool(c.get("contacts", false))
			"place": _place(c)                            # {"cmd":"place","prop":id,"side":"left"|"right"} a prop into that palm
			"potion": _potion(c)                          # (u7a-ui-1115) {"cmd":"potion","op":"state"|"hurt"|"home","hp":n} the relic health potion + my HP
			"dualhold": _dualhold()                       # (7A h7a) {"cmd":"dualhold"} per hand: held id, hold_gap, drawn hand vs on-item, palm → handle axis
			"firearm": _firearm(c)                        # (guns6b-1114) {"cmd":"firearm","op":"state"|"take","side":…} the armory's service pistol
			"ammo": _ammo(c)                              # (d7suites-1115, 7B) {"cmd":"ammo","op":"state"|"infinite","on":b} hip ammo: pools, live mags, hips + palms (rig space)
			"sonic": _sonic(c)                            # (sonic_gun_1108) {"cmd":"sonic","op":"state"|"take","side":…} the SONIC-1
			"ride": _ride_start(c)                        # (bugpass4) {"cmd":"ride","v":[..],"heave":[m,hz],"yaw":[deg,hz],"roll":[deg,hz],"secs":s} a boat-like RAFT under me
			"bow": _bow(c)                                # (bugpass4) {"cmd":"bow","prop":id,"load":true} → loaded/drawing/draw/nock + the last arrow loosed
			"every": every = maxi(1, int(c.get("n", 6))); _line({"ev": "ack", "cmd": "every", "n": every})   # (bugpass-xr-1108) state lines every N physics ticks (1 = every tick, for a short window)
			"track": _track_start(c)                      # (bugpass4) {"cmd":"track","prop":id,"secs":s} every tick: a held prop vs its hand target → one "track" mark
			"put": _put(c)                                # (10-30) {"cmd":"put","prop":id,"at":[x,y,z],"float_s":2.5} a prop at a world point, floating, still
			"palmgrab": _palmgrab(c)                      # (10-30) {"cmd":"palmgrab","prop":id} visible palm vs grab point / collision hand / aim (+ the prop's surface)
			"mocap": (rig.mocap.start() if c.get("on", true) else rig.mocap.stop()); _line({"ev": "ack", "cmd": "mocap"})
			"get": _line({"ev": "mark", "name": "get", "value": Settings.get_value(c.section, c.key)})
			"headset": _headset(c)                        # (10-30) {"cmd":"headset","worn":false|true | "recenter":true | "stand":true | "jump_detect":b}
			"calib": rig.body_calibrate(); _line({"ev": "ack", "cmd": "calib"})     # (10-29) start the guided body calibration
			"calib_press": _line({"ev": "mark", "name": "calib_press", "r": rig.calib_press() if rig.has_method("calib_press") else "none"})   # (10-31) the wrist button: arm / start / cancel
			"calib_state": _line({"ev": "mark", "name": "calib", "busy": rig.cal_busy, "beeps": rig.get("cal_beeps"), "armed": rig.get("cal_armed_ms") != null and int(rig.get("cal_armed_ms")) >= 0, "notice": _notice_text(rig), "last": _jsonable(rig.cal_last), "height": Settings.get_value("profile", "height_m"),
				"arm_scale": Settings.get_value("profile", "arm_scale"), "wingspan": Settings.get_value("profile", "wingspan_m"), "floor": Settings.get_value("comfort", "floor_offset_m"),
				"offset_live": rig.body.player_height_offset, "calib_status": rig.calib_status, "arm_len": (rig.own_body.get("_arm_len") if rig.get("own_body") else {}), "body_id": (rig.own_body.get_instance_id() if rig.get("own_body") else 0), "body_arm_scale": (rig.own_body.get("arm_scale") if rig.get("own_body") else null), "user_h": (rig.own_body.get("user_height") if rig.get("own_body") else null),
				"floor_state": rig.get("floor_state"), "floor_checked": rig.get("floor_checked"), "floor_busy": rig.get("floor_prompt_busy"), "runtime": rig.get("xr_runtime"), "runtime_kind": rig.runtime_kind() if rig.has_method("runtime_kind") else "",
				"system": rig.get("xr_system"), "profiles": [rig.ctrl_profile(0), rig.ctrl_profile(1)] if rig.has_method("ctrl_profile") else [], "seated": rig.get("seated_mode"),
				"cd": ({"ticks": rig.countdown.ticks, "beeps": rig.countdown.beeps, "chimes": rig.countdown.chimes, "showing": rig.countdown.showing} if rig.get("countdown") else {}),
				"cal": {"stand_eye": Settings.get_value("profile", "stand_eye_m"), "crouch": Settings.get_value("profile", "crouch_eye_m"), "kneel": Settings.get_value("profile", "kneel_eye_m"), "sit": Settings.get_value("profile", "sit_floor_eye_m"), "shoulder_w": Settings.get_value("profile", "shoulder_w_m"), "arm_len": Settings.get_value("profile", "arm_len_m"), "drop": Settings.get_value("profile", "shoulder_drop_m")}})
			"body_remap": _line({"ev": "mark", "name": "body_remap", "info": _jsonable(_remap_summary(rig)), "size": Settings.get_value("profile", "body_size"), "kg": Settings.get_value("profile", "weight_kg")})   # (d7a-body-1115) the avatar mapping's last frame
			"floor_prompt": rig.floor_prompt(); _line({"ev": "ack", "cmd": "floor_prompt"})      # (d7a-calib-1115) the per-session floor prompt, on demand
			"floor_skip": rig.floor_skip(); _line({"ev": "ack", "cmd": "floor_skip"})
			"floor_auto": rig.floor_prompt_auto = bool(c.get("on", true)); _line({"ev": "ack", "cmd": "floor_auto"})
			"quit": get_tree().quit()
			"close_request": _line({"ev": "ack", "cmd": "close_request"}); get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
			"exit":
				_line({"ev": "ack", "cmd": "exit"})
				var ex := get_tree().root.get_node_or_null("XrExit")
				if ex: ex.request("probe exit")
				else: get_tree().quit()
			"shot": _shot(c)
			"iris": _iris(c)
			"menu": rig.set_menu(bool(c.get("on", true))); _line({"ev": "ack", "cmd": "menu"})   # (10-29) open/close the settings panel
			"menu_ui": _menu_ui(c)                        # {"cmd":"menu_ui","names":[..],"tab":i} → settings panel widgets in the world (10-29)
			"phase":                                     # day/night for stills: {"cmd":"phase","value":0.2|0.74}
				if Net.world and Net.world.daynight: Net.world.daynight.set_phase(float(c.value))
				_line({"ev": "ack", "cmd": "phase"})
			"render_region": _render_region(c)            # (xrfix-1104) {"cmd":"render_region","on":true} what Meta's runtime does via the vendors plugin
			"render_state": _render_state(c)              # (xrfix-1104) {"cmd":"render_state"} scale / swapchain / foveation / mirror cameras
			"gov_down": _gov_down(c)                      # (xrfix-1104) {"cmd":"gov_down","n":3} force N governor steps down (as low fps would)
			"stage": _stage(c)                            # (stage-1105) {"cmd":"stage","song":"be_my_one"} the roof stage up + a song playing on deck A
			"perf": _perf(c)                              # {"cmd":"perf","tag":"x","pos":[..],"yaw":r,"frames":N} render cost at a vantage (10-29)
			"fire_demo": _fire_demo(c)                    # (fire-1112 look pass) {"cmd":"fire_demo","on":true,"pos":[..],"yaw":r} the WORST fire scene for perf
			"lumen_state":                                # (perf-1105) is Lumen drawn at full detail or as its skyline stand-in?
				var cy = Net.world.get_node_or_null("City") if Net.world else null
				var sk = cy.get("skyline") if cy else null
				_line({"ev": "mark", "name": "lumen_state", "full": cy != null and cy.get("full_shown") != false and cy.visible,
					"standin": sk != null and is_instance_valid(sk) and sk.visible, "lod": cy.get("lod_state") if cy else ""})
			"motolook": _moto_look(c)                     # (mirxr-1125) {"cmd":"motolook","path":"/tmp/x"} while riding: markers behind, the mirror's render state + the glass pixels as an eye sees them
			"moto": _moto(c)                              # (moto9-1123) {"cmd":"moto","spawn":true,"ahead":0.9} a sport bike in front of me (its bars toward me) · {} = report
			"kiosk": _kiosk(c)                            # (holo2-1107) {"cmd":"kiosk","spawn":true,"ahead":0.9} a rules kiosk in front of me · {} = report
			"elevator": _elev(c)                          # (b2gate-1106) LUMEN TOWER's car in VR: {"go":"car|lobby|roof"} · {"press":"go1"} · {"track":true} · {} = report
			"soak_stage": _soak_stage(c)                  # (7A perf) {"cmd":"soak_stage","stage":"fire"} one soak_test.gd stage in this client (xr/xr_soak.py)
			"mem_trace": _mem_trace(c)                    # (7A perf) {"cmd":"mem_trace"(,"n":N)} the session memory trace: now + the last N samples + the climb verdict
			"perf_attr": _perf_attr(c)                    # (perf-1105) {"cmd":"perf_attr","tag":"x","pos":[..],"yaw":r} who owns the draws: hide each subtree in turn
			"slow":                                       # (deployfix-1106) {"cmd":"slow","ms":300} every rendered frame takes ≥ ms longer (a hitch on demand: 0 = off)
				_slow_ms = clampi(int(c.get("ms", 0)), 0, 1000)
				_line({"ev": "mark", "name": "slow", "ms": _slow_ms})
			"mass":                                       # (carry-1105) {"cmd":"mass","prop":id,"kg":70} set a prop's mass (tests: a crate of any weight)
				var mp = Props._props.get(str(c.get("prop", "")))
				if mp: mp.mass = float(c.kg)
				_line({"ev": "mark", "name": "mass", "prop": str(c.get("prop", "")), "kg": mp.mass if mp else -1.0})
			"furniture": _furniture(c)                    # (kitdrip2-1109) {"cmd":"furniture","kind":id,"ahead":1.2} a furniture row in front of me, front toward me
			"strength":                                   # (carry-1105) {"cmd":"strength"(,"reset":true)} my lift / walk / endurance right now
				if c.get("reset", false): Strength.endure_reset()
				_line({"ev": "mark", "name": "strength", "lift1": Strength.lift_kg(rig, 1), "lift2": Strength.lift_kg(rig, 2),
					"endurance": Strength.endurance(rig), "spent": Strength.is_spent(rig), "fatigue": Strength.fatigue_k(rig),
					"max_speed": rig.move.max_speed if rig.get("move") else -1.0, "gait": [snappedf(rig.gait_speeds().x, 0.001), snappedf(rig.gait_speeds().y, 0.001)] if rig.has_method("gait_speeds") else null,
					"move_speed": rig.gait_speeds().x / float(rig.get("tracking_scale")) if rig.has_method("gait_speeds") else -1.0,   # (stride-1105) max_speed unladen
					"notice": _notice_text(rig)})

## (fire-1112 look pass, list: VR-241) THE FIRE PERF VANTAGE: every fire look at once, 1.2–4 m in front of `pos` facing `yaw` —
## a 4-hand jet, a 2-hand jet, a 1-hand jet, 2 palm balls, a mega + 2 flying palm balls, a burning fist and a mega burst re-fired
## every 1.2 s (the light pool busy) — drawn by FireCasts' real look code (no gameplay: nothing is cast). "on":false clears it.
var _fire_demo_nodes: Array = []
var _fire_demo_on := false
var _fire_demo_gen := 0
func _fire_demo(c: Dictionary) -> void:
	var fc = Net.powers.fire if Net.powers else null
	for n in _fire_demo_nodes:
		if not is_instance_valid(n): continue
		if fc: fc._retire(n)
		else: n.queue_free()
	_fire_demo_nodes.clear(); _fire_demo_on = false; _fire_demo_gen += 1
	if fc == null or not bool(c.get("on", true)):
		_line({"ev": "ack", "cmd": "fire_demo", "on": false}); return
	var a: Array = c.get("pos", [0, 0, 0]); var yaw := float(c.get("yaw", 0.0))
	var b := Basis(Vector3.UP, yaw); var o := Vector3(a[0], a[1], a[2])
	var P := func(x: float, y: float, z: float) -> Vector3: return o + b * Vector3(x, y, z)     # z < 0 = in front
	var F := b * Vector3(0, 0, -1)
	_fire_demo_nodes.append(fc._flame_look(null, "JET", P.call(-0.9, 1.3, -1.2), (F + b * Vector3(0.15, -0.05, 0)).normalized(), 4))
	_fire_demo_nodes.append(fc._flame_look(null, "JET", P.call(0.6, 1.3, -1.2), (F + b * Vector3(-0.1, 0, 0)).normalized(), 2))
	_fire_demo_nodes.append(fc._flame_look(null, "JET", P.call(1.2, 1.2, -1.5), F, 1))
	_fire_demo_nodes.append(fc._flame_look(null, "FIST", P.call(0.3, 1.1, -1.0), F, 1))
	for x in [-0.25, 0.25]: _fire_demo_nodes.append(fc._ball_look(P.call(x, 1.2, -0.7), 0.06))
	_fire_demo_nodes.append(fc._ball_look(P.call(0.0, 1.6, -3.0), 0.25))
	for x in [-1.5, 1.5]: _fire_demo_nodes.append(fc._ball_look(P.call(x, 1.5, -2.5), 0.06))
	for n in _fire_demo_nodes: if n: fc.light_me(n, true)     # the light pool works as hard as in a real fight
	_fire_demo_on = true
	var gen := _fire_demo_gen
	_line({"ev": "ack", "cmd": "fire_demo", "on": true, "looks": _fire_demo_nodes.size()})
	while _fire_demo_on and gen == _fire_demo_gen and is_inside_tree():
		fc._burst_look(P.call(0.0, 1.0, -4.0), 4, true)
		await get_tree().create_timer(1.2).timeout

## RENDER COST at a vantage (10-29, the big city): hold ME at `pos` facing `yaw` (re-teleported every frame so a high
## vantage doesn't fall), warm up, then over `frames` rendered frames: the viewport's measured GPU + CPU render time,
## the process/physics step times, and what the frame drew (draw calls, objects, primitives — the GPU-independent
## part: the tower renders the real headset view, the V100 only stands in for it) → one "perf" line
func _perf(c: Dictionary) -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var a: Array = c.get("pos", [0, 0, 0]); var at := Vector3(a[0], a[1], a[2]); var yaw := float(c.get("yaw", 0.0))
	# (perf-1105) "path": [[x,y,z]..] + "speed" m/s = a SWING PATH: I fly along it (facing along it) at that speed, measured
	# every frame; the line then also carries "series" (per frame: draws_vis, draws_shadow, gpu ms) for hitch hunting
	var path: Array = c.get("path", []); var speed := float(c.get("speed", 25.0))
	var st := {"s": 0.0, "moving": false}
	var hold := func():
		if not path.is_empty():
			var q := _along(path, st.s)
			at = q[0]; yaw = atan2(-q[1].x, -q[1].z)
			if st.moving: st.s += speed * get_process_delta_time()
		if rig.get("body") and rig.body.has_method("teleport"):
			rig.body.teleport(Transform3D(Basis(Vector3.UP, yaw), at)); rig.body.velocity = Vector3.ZERO
	var n := int(c.get("frames", 240))
	if not path.is_empty():
		var L := 0.0
		for i in path.size() - 1: L += Vector3(path[i][0], path[i][1], path[i][2]).distance_to(Vector3(path[i + 1][0], path[i + 1][1], path[i + 1][2]))
		st["len"] = L
	for i in int(c.get("warm", 90)): hold.call(); await get_tree().process_frame
	st.moving = true
	var series := []
	var acc := {"gpu": [], "cpu": [], "proc": [], "phys": [], "dt": [], "draws": [], "objs": [], "prims": [],
		"draws_vis": [], "draws_shadow": [], "prims_vis": [], "prims_shadow": [], "objs_vis": []}
	var root := get_viewport()
	# (hitch-1111, VR-226) PER-FRAME attribution for the hitch hunt: "fx" per frame = [s, frame ms (wall, between my
	# resumes), scripts ms (_process span: a stamp node first + one last), physics ms (sum of _physics_process spans) + ticks,
	# render cpu ms, gpu ms, pipeline compiles this frame by source (SURFACE, DRAW, MESH, SPECIALIZATION, CANVAS)]. DRAW =
	# an ubershader pipeline compiled AT DRAW TIME and waited for (Forward Mobile render_forward_mobile.cpp:2591) = a stall.
	# Performance.TIME_PROCESS (RS4's old source) is the MAX over the last second (main.cpp) — it can't say WHICH frame.
	# "attr": true also lists the materials that first come into the camera's frustum on each frame (new_seen) — run it on
	# a SEPARATE pass: the culls cost CPU and would pollute the timings.
	var stamps := _FrameStamps.attach(self)
	var attr := bool(c.get("attr", false))
	var seen := {}; var seen_mats := {}; var news := []
	var cc_prev := _compiles()
	var gate_prev := LoadGate.loads_started        # (+ the LoadGate threaded jobs started this frame / one in flight)
	var t0 := Time.get_ticks_usec()
	var t_prev := t0
	var fx := []
	for i in n:
		hold.call()
		await get_tree().process_frame
		var t_now := Time.get_ticks_usec()
		var cc := _compiles()
		var dcc := []
		for k in cc.size(): dcc.append(cc[k] - cc_prev[k])
		cc_prev = cc
		var sp := stamps.take()
		var gl := LoadGate.loads_started
		dcc.append(gl - gate_prev); gate_prev = gl
		dcc.append(1 if LoadGate.loading() else 0)
		fx.append([snappedf(st.s, 0.1), snappedf((t_now - t_prev) / 1000.0, 0.01), snappedf(sp[0], 0.01), snappedf(sp[1], 0.01), sp[2],
			snappedf(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(), 0.01),
			snappedf(RenderingServer.viewport_get_measured_render_time_gpu(vp), 0.01)] + dcc)
		t_prev = t_now
		if attr: news.append_array(_new_in_view(fx.size() - 1, st.s, seen, seen_mats))
		acc.gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		acc.cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
		acc.proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		acc.phys.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		acc.dt.append(get_process_delta_time() * 1000.0)
		acc.draws.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		acc.objs.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
		acc.prims.append(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		# (perf-1105) the HEADSET view alone (the root viewport, not mirror/UI SubViewports), colour pass vs shadow passes
		acc.draws_vis.append(root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		acc.draws_shadow.append(root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME))
		acc.prims_vis.append(root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
		acc.prims_shadow.append(root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
		acc.objs_vis.append(root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_OBJECTS_IN_FRAME))
		if not path.is_empty():
			series.append([acc.draws_vis[-1], acc.draws_shadow[-1], snappedf(acc.gpu[-1], 0.01), snappedf(st.s, 0.1)])
			if st.s >= float(st.len): break
	var secs := (Time.get_ticks_usec() - t0) / 1e6
	n = acc.gpu.size()
	var out := {"ev": "mark", "name": "perf", "tag": c.get("tag", ""), "frames": n, "fps": snappedf(n / max(secs, 1e-6), 0.1)}
	if not path.is_empty(): out["series"] = series
	stamps.detach()
	out["fx"] = fx
	out["t0_s"] = snappedf(t0 / 1e6, 0.01)          # (swing start, s since process start: compare "[load] cover off … N s since start")
	out["fx_keys"] = ["s", "frame_ms", "scripts_ms", "physics_ms", "physics_ticks", "render_cpu_ms", "gpu_ms", "pc_surface", "pc_draw", "pc_mesh", "pc_specialization", "pc_canvas", "gate_starts", "gate_loading"]
	if attr: out["new_seen"] = news
	var w: Node = Net.world
	if w:
		var moon = null
		for ch in w.get_children():
			if ch is DirectionalLight3D and ch != w.get("_sun"): moon = ch
		out["sun"] = _light_state(w.get("_sun")); out["moon"] = _light_state(moon)
		out["occlusion"] = get_viewport().use_occlusion_culling
	for k in acc:
		var xs: Array = acc[k]; xs.sort()
		var mean := 0.0
		for x in xs: mean += float(x)
		out[k] = [snappedf(mean / max(xs.size(), 1), 0.01), snappedf(float(xs[int(xs.size() * 0.95)]) if xs.size() else 0.0, 0.01), snappedf(float(xs[-1]) if xs.size() else 0.0, 0.01)]   # mean, p95, max
	_line(out)

## (hitch-1111) the engine's pipeline-compile counters (they only ever grow) in fx order: SURFACE, DRAW, MESH, SPECIALIZATION, CANVAS
static func _compiles() -> Array:
	return [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS)]

## (hitch-1111) what FIRST comes into view this frame: geometry in the camera frustum (and inside its visibility range,
## on a layer the camera sees) that I haven't seen before, with the materials no earlier instance drew with →
## [[frame, s, node path, material name/path, mesh name], ...] (only rows with a NEW material; ≤ 16 a frame)
func _new_in_view(fi: int, s: float, seen: Dictionary, seen_mats: Dictionary) -> Array:
	var cam := get_viewport().get_camera_3d()
	if cam == null: return []
	var out := []
	var ids := RenderingServer.instances_cull_convex(cam.get_frustum(), get_viewport().world_3d.scenario)
	for id in ids:
		if seen.has(id): continue
		var gi = instance_from_id(id)
		if not (gi is GeometryInstance3D) or not (gi as GeometryInstance3D).is_visible_in_tree(): continue
		if ((gi as GeometryInstance3D).layers & cam.cull_mask) == 0: continue
		var e := (gi as GeometryInstance3D).visibility_range_end
		if e > 0.0 and (gi as GeometryInstance3D).global_position.distance_to(cam.global_position) > e: continue
		seen[id] = true
		var mats := []
		if gi.material_override: mats.append(gi.material_override)
		var mesh = gi.get("mesh") if gi is MeshInstance3D else (gi.multimesh.mesh if gi is MultiMeshInstance3D and gi.multimesh else null)
		if mesh is Mesh:
			for k in (mesh as Mesh).get_surface_count():
				var m = gi.get_surface_override_material(k) if gi is MeshInstance3D else null
				if m == null: m = (mesh as Mesh).surface_get_material(k)
				if m: mats.append(m)
		for m in mats:
			if seen_mats.has(m): continue
			seen_mats[m] = true
			if out.size() < 16:
				var nm: String = m.resource_path if m.resource_path != "" else (m.resource_name if m.resource_name != "" else m.get_class() + "#" + str(m.get_instance_id()))
				out.append([fi, snappedf(s, 0.1), str(get_tree().root.get_path_to(gi)).right(90), nm, str(mesh.resource_name if mesh else "")])
	return out

## (hitch-1111) two stamp nodes round the frame: the first (lowest priority) + last (highest) _process and _physics_process
## → this frame's scripts span, the physics spans summed, and the physics tick count since the last take()
class _FrameStamps extends Node:
	var first := true
	var other: _FrameStamps
	var p0 := 0; var p1 := 0; var ph0 := 0; var ph_sum := 0; var ticks := 0
	static func attach(host: Node) -> _FrameStamps:
		var a := _FrameStamps.new(); var z := _FrameStamps.new()
		a.first = true; z.first = false; a.other = z; z.other = a
		a.process_priority = -2147483647; z.process_priority = 2147483647
		a.process_physics_priority = -2147483647; z.process_physics_priority = 2147483647
		a.name = "HitchStampA"; z.name = "HitchStampZ"
		host.get_tree().root.add_child(a); host.get_tree().root.add_child(z)
		return a
	func _process(_d: float) -> void:
		if first: p0 = Time.get_ticks_usec()
		else: p1 = Time.get_ticks_usec()
	func _physics_process(_d: float) -> void:
		if first: ph0 = Time.get_ticks_usec()
		else:
			ph_sum += Time.get_ticks_usec() - other.ph0; ticks += 1
	## [scripts ms of the LAST completed _process span, physics ms summed, ticks] — read after process_frame, so the
	## spans are the previous frame's (the signal fires before nodes' _process) — rows line up one frame late: fine for spikes
	func take() -> Array:
		var r := [maxf(other.p1 - p0, 0) / 1000.0, other.ph_sum / 1000.0, other.ticks]
		other.ph_sum = 0; other.ticks = 0
		return r
	func detach() -> void:
		other.queue_free(); queue_free()

## WHO OWNS THE DRAWS (perf-1105, step 0 of the 8 ms plan): at a vantage, the headset view's colour + shadow draws/prims
## with everything shown, then with each subtree of the world hidden in turn (and each shadowed light's shadows off).
## A subtree that owns ≥ `min` draws is opened one level further (≤ `depth`); a node with > 40 children is measured in
## groups by name stem (digits dropped: "Ring0".."Ring9" → one "Ring#" group). → one "perf_attr" line: base + rows
## [path, Δdraws_vis, Δdraws_shadow, Δprims_vis, Δprims_shadow] sorted by total Δdraws.
func _perf_attr(c: Dictionary) -> void:
	var a: Array = c.get("pos", [0, 0, 0]); var at := Vector3(a[0], a[1], a[2]); var yaw := float(c.get("yaw", 0.0))
	var hold := func():
		if rig.get("body") and rig.body.has_method("teleport"):
			rig.body.teleport(Transform3D(Basis(Vector3.UP, yaw), at)); rig.body.velocity = Vector3.ZERO
	for i in int(c.get("warm", 60)): hold.call(); await get_tree().process_frame
	var root := get_viewport()
	var sample := func() -> Array:
		var s := [0.0, 0.0, 0.0, 0.0, 0.0]
		for i in 3: hold.call(); await get_tree().process_frame             # (visibility lands next frame; info lags one)
		for i in 3:
			hold.call(); await get_tree().process_frame
			s[4] += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()) / 3.0
			s[0] += root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME) / 3.0
			s[1] += root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME) / 3.0
			s[2] += root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME) / 3.0
			s[3] += root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME) / 3.0
		return s
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var base: Array = await sample.call()
	var rows := []
	var w: Node = Net.world
	var min_d := float(c.get("min", 40)); var depth := int(c.get("depth", 3))
	var skip := [rig]
	var todo := [[w, 0]]
	# (aurspacefix-1107) "root": "City/LumenTower" = attribute only that subtree (its children, opened deeper), not the world
	if c.has("root") and w.get_node_or_null(NodePath(str(c.root))) != null: todo = [[w.get_node(NodePath(str(c.root))), 0]]
	while not todo.is_empty():
		var it: Array = todo.pop_front(); var n: Node = it[0]
		var groups := {}
		for ch in n.get_children():
			if not ch is Node3D or ch in skip or not (ch as Node3D).visible: continue
			var key := String(ch.name) if n.get_child_count() <= 40 else String(ch.name).rstrip("0123456789_@") + "#"
			if not groups.has(key): groups[key] = []
			groups[key].append(ch)
		for key in groups:
			for ch in groups[key]: ch.visible = false
			var s: Array = await sample.call()
			for ch in groups[key]: ch.visible = true
			var d := [base[0] - s[0], base[1] - s[1], base[2] - s[2], base[3] - s[3]]
			var pth: String = (str(w.get_path_to(n)) + "/" + key) if n != w else key
			if d[0] + d[1] >= 1.0: rows.append([pth, snappedf(d[0], 0.1), snappedf(d[1], 0.1), int(d[2]), int(d[3]), snappedf(base[4] - s[4], 0.01)])
			if d[0] + d[1] >= min_d and it[1] + 1 < depth and groups[key].size() == 1: todo.append([groups[key][0], it[1] + 1])
	var lights := {"sun": w.get("_sun"), "moon": null}                # each shadowed light's shadow passes
	for ch in w.get_children():
		if ch is DirectionalLight3D and ch != lights.sun: lights.moon = ch
	for ln in lights:
		var L = lights[ln]
		if L is DirectionalLight3D and L.shadow_enabled and L.visible:
			L.shadow_enabled = false
			var s: Array = await sample.call()
			L.shadow_enabled = true
			rows.append(["light:" + ln + " shadows", snappedf(base[0] - s[0], 0.1), snappedf(base[1] - s[1], 0.1), int(base[2] - s[2]), int(base[3] - s[3]), snappedf(base[4] - s[4], 0.01)])
	# the FLOOR: every world subtree hidden at once (sky, fog, clear, post, the XR copy — what no culling can remove)
	var shown := []
	for ch in w.get_children():
		if ch is Node3D and ch != rig and (ch as Node3D).visible: shown.append(ch); (ch as Node3D).visible = false
	var fl: Array = await sample.call()
	for ch in shown: (ch as Node3D).visible = true
	var floor_row := [snappedf(fl[0], 0.1), snappedf(fl[1], 0.1), int(fl[2]), int(fl[3]), snappedf(fl[4], 0.01)]
	rows.sort_custom(func(x, y): return x[1] + x[2] > y[1] + y[2])
	_line({"ev": "mark", "name": "perf_attr", "tag": c.get("tag", ""), "base": [snappedf(base[0], 0.1), snappedf(base[1], 0.1), int(base[2]), int(base[3]), snappedf(base[4], 0.01)],
		"floor": floor_row,
		"sun": _light_state(lights.sun), "moon": _light_state(lights.moon), "rows": rows})

## the point `s` m along a polyline + the direction there (clamped at the end)
static func _along(path: Array, s: float) -> Array:
	for i in path.size() - 1:
		var p := Vector3(path[i][0], path[i][1], path[i][2]); var q := Vector3(path[i + 1][0], path[i + 1][1], path[i + 1][2])
		var L := p.distance_to(q)
		if s <= L or i == path.size() - 2: return [p.lerp(q, clampf(s / max(L, 1e-6), 0.0, 1.0)), (q - p).normalized()]
		s -= L
	return [Vector3(path[0][0], path[0][1], path[0][2]), Vector3.FORWARD]

static func _light_state(L) -> Dictionary:
	if not L is DirectionalLight3D: return {}
	return {"shadow": L.shadow_enabled, "visible": L.visible, "mode": L.directional_shadow_mode, "dist": L.directional_shadow_max_distance, "opacity": L.shadow_opacity, "energy": snappedf(L.light_energy, 0.01)}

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
## (holo2-1107) the hologram kiosk (holo_kiosk.gd): spawn one in front of me (facing me) or report the nearest — its buttons'
## face centres, the panel normal, the page, the presses (id + how: laser / click / finger) and the fingertips it sees
var _test_kiosk: Node3D
## (kitdrip2-1109) spawn a data/furniture.json row `kind` on the floor `ahead` m in front of me, its front (+Z) toward me,
## turned `yaw` more (rad) → mark "furniture" {ok, id, kg, at, grips_l: its grips in my origin's frame}
func _furniture(c: Dictionary) -> void:
	var FU = load("res://scripts/furniture.gd")
	var cam: Node3D = rig.camera if rig.get("camera") else rig
	var fw: Vector3 = -cam.global_basis.z; fw.y = 0.0; fw = fw.normalized()
	var at: Vector3 = Vector3(cam.global_position.x, rig.global_position.y, cam.global_position.z) + fw * float(c.get("ahead", 1.2))
	at.y += float(c.get("drop", 0.01))
	var b := Basis(Vector3.UP, atan2(-fw.x, -fw.z) + float(c.get("yaw", 0.0)))    # +Z (its front) faces back along fw, toward me
	var p: RigidBody3D = FU.spawn(Net.world, str(c.get("kind", "")), Transform3D(b, at), str(c.get("id", "")))
	var gl: Array = []                                   # its grips in MY ORIGIN's frame (where the sim controllers are driven)
	if p:
		for g in p.grips: gl.append(_v(rig.global_transform.affine_inverse() * (p.global_transform * (g.at as Vector3))))
	_line({"ev": "mark", "name": "furniture", "ok": p != null, "id": p.prop_id if p else "", "kg": p.mass if p else 0.0, "at": _v(at), "grips_l": gl})

func _kiosk(c: Dictionary) -> void:
	if c.get("spawn", false):
		if _test_kiosk and is_instance_valid(_test_kiosk): _test_kiosk.queue_free()
		var cam: Node3D = rig.camera if rig.get("camera") else rig
		var fw: Vector3 = -cam.global_basis.z; fw.y = 0.0; fw = fw.normalized()
		var at: Vector3 = Vector3(cam.global_position.x, rig.global_position.y, cam.global_position.z) + fw * float(c.get("ahead", 0.9))
		_test_kiosk = Node3D.new(); _test_kiosk.set_script(load("res://scripts/holo_kiosk.gd")); _test_kiosk.setup({"id": "xr_test", "content": str(c.get("content", "spleef_rules"))})
		Net.world.add_child(_test_kiosk)
		_test_kiosk.global_position = at + Vector3(0, float(c.get("drop", 0.0)), 0)
		_test_kiosk.look_at(at - fw, Vector3.UP); _test_kiosk.rotate_object_local(Vector3.UP, PI)    # its front (+Z) toward me
	var k: Node3D = _test_kiosk
	if k == null or not is_instance_valid(k):
		var best := 1e9
		for n in get_tree().get_nodes_in_group("holo_kiosk"):
			var d: float = (n as Node3D).global_position.distance_to(rig.global_position)
			if d < best: best = d; k = n
	if k == null: _line({"ev": "mark", "name": "kiosk", "ok": false}); return
	var bt := {}
	for b in k.buttons: bt[b.id] = _v(k.button_world(b.id))
	_line({"ev": "mark", "name": "kiosk", "ok": true, "page": k.page, "pages": k.page_count(), "buttons": bt,
		"normal": _v(k.panel.global_basis.z.normalized()), "right": _v(k.panel.global_basis.x.normalized()), "presses": k.presses.slice(-12),
		"tips": k._tips().map(func(p): return _v(p)), "at": _v(k.global_position), "title": k.title_lbl.text})

## (moto9-1123) THE MOTORCYCLE: spawn one in front of me (pointing the way I face, its handlebars ~`ahead` m ahead of my eyes), and
## report what the GAME sees: its grips (world), riding, speed / lean / gear, my eye vs the bike's head point, the view's roll
var _test_moto: Moto = null
func _moto(c: Dictionary) -> void:
	var cam: Node3D = rig.camera if rig.get("camera") else rig
	if bool(c.get("spawn", false)):
		var fw: Vector3 = -cam.global_basis.z; fw.y = 0.0; fw = fw.normalized()
		var feet := Vector3(cam.global_position.x, rig.global_position.y, cam.global_position.z)
		var d: Dictionary = Moto.MODELS["sport"]
		var at := feet + fw * (float(c.get("ahead", 0.9)) - float(d.bar_z))     # the bars `ahead` m in front of me
		_test_moto = Motos.spawn(Net.world, "xr_test_moto", "sport", Transform3D(Basis.looking_at(fw, Vector3.UP), at))
		_test_moto.place(Transform3D(Basis.looking_at(fw, Vector3.UP), at))
	if str(c.get("use", "")) != "" and Motos.bikes.has(str(c.use)):      # a PARKED city bike (a long clear street ahead of it)
		_test_moto = Motos.bikes[str(c.use)]
		if bool(c.get("goto", false)):                                       # stand at its LEFT side, by the bars, facing along it
			var bk: Moto = _test_moto
			var feet: Vector3 = bk.level_xf() * Vector3(-0.55, 0.0, float(bk.dims.bar_z) + 0.25)
			Teleport.go(rig, feet, feet + bk.sim.fwd() * 5.0, "admin")
	var b: Moto = _test_moto
	if b == null or not is_instance_valid(b): _line({"ev": "mark", "name": "moto", "ok": false}); return
	var s := b.sim
	_line({"ev": "mark", "name": "moto", "ok": true, "riding": Motos.riding == b, "grips": [_v(b.grip_point(0)), _v(b.grip_point(1))],
		"pos": _v(s.pos), "yaw": snappedf(s.yaw, 0.001), "v": snappedf(s.v, 0.01), "lean": snappedf(rad_to_deg(s.lean), 0.1), "pitch": snappedf(rad_to_deg(s.pitch), 0.1),
		"gear": s.gear, "rpm": roundi(s.rpm), "fallen": s.fallen, "fall_why": s.fall_why, "max_v": snappedf(b.max_v, 0.01), "auto": s.auto_shift, "regime": s.regime,   # (moto9c C2)
		"engine": s.engine_on, "key": _v(b.key.to_global(Vector3(0, b.key.rest_y + b.key.cap_h * 0.5, 0))), "key_up": _v(b.key.global_basis.y),   # (fix9cbike) the dash engine key: where + its press side
		"eye_off": snappedf(cam.global_position.distance_to(b.head_point()), 0.001), "cam_roll": snappedf(absf(cam.global_basis.x.y), 0.0001),
		"seated": rig.get("_sit") != null, "body_on": rig.body.enabled if rig.get("body") else true, "dash": b._dash.text if b._dash else "",
		"on": Motos.hand_on.duplicate(), "inp": Motos.last_inp.duplicate(),   # (moto9b) which hands are on their grips + the gated input
		"bars_drawn": snappedf(-(b._bars_rest.basis.inverse() * b.steer_bars.basis).get_euler().y, 0.001) if b.steer_bars else 0.0,   # (bike9d) rad, the DRAWN bar angle
		"mirrors": _moto_mirrors(b, bool(c.get("mirror_img", false)))})       # (mirrors9b) the rider-only mirror view

## (mirxr-1125) THE BIKE MIRROR AS THE RIDER'S EYE SEES IT, under the XR runtime. While riding _test_moto: a RED pillar behind-left and a
## BLUE one behind-right (bike frame, mirrorlook's set), wait `frames` drawn frames, then report the mirror SubViewport's state (update
## mode, renders, draw calls of its last render, camera) + its image's colour mix, and the glass pixels in an eye capture classified like
## mirrorlook (red left / blue right). Eye capture = a camera at the LEFT EYE (XR view 0) with the headset's cull mask, aimed at the
## glass span ("eye_vp"). "self_other" = every visible visual on VIS_SELF (2) that is NOT my own avatar's model (class guard: anything
## else there draws into every mirror — XR Tools' fade/vignette did, full screen). {"steps":[…]} = one-factor diagnostics (see the match).
func _moto_look(c: Dictionary) -> void:
	var b: Moto = _test_moto
	if b == null or not is_instance_valid(b) or b.get("mirrors") == null: _line({"ev": "mark", "name": "motolook", "ok": false, "why": "no bike/mirrors"}); return
	var m = b.mirrors
	var pil := []
	for spec in [[-3.0, Color(0.85, 0.1, 0.1)], [3.0, Color(0.1, 0.25, 0.9)]]:
		var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(1.0, 3.0, 1.0); mi.mesh = bm
		var sm := StandardMaterial3D.new(); sm.albedo_color = spec[1]; sm.roughness = 0.7; mi.material_override = sm
		Net.world.add_child(mi)
		var lx := b.level_xf(); mi.global_position = lx * Vector3(float(spec[0]), 1.5, 7.0); mi.global_basis = lx.basis
		pil.append(mi)
	var r0 := int(m.renders)
	for k in int(c.get("frames", 12)): await RenderingServer.frame_post_draw
	var vp: SubViewport = m.viewport()
	var out := {"ev": "mark", "name": "motolook", "ok": vp != null, "riding": Motos.riding == b, "renders": int(m.renders) - r0,
		"root_use_xr": get_viewport().use_xr}
	if vp:
		var rid := vp.get_viewport_rid()
		out["vp"] = {"size": [vp.size.x, vp.size.y], "mode": vp.render_target_update_mode, "use_xr": vp.use_xr, "clear": vp.render_target_clear_mode,
			"draws": RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
			"objs": RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME),
			"world_same": vp.find_world_3d() == get_viewport().find_world_3d(), "cam_current": m._cam.current if m._cam else null,
			"cam_pos": _v(m._cam.global_position) if m._cam else null, "near": m._cam.near if m._cam else 0.0, "far": m._cam.far if m._cam else 0.0,
			"cull": m._cam.cull_mask if m._cam else 0, "eye": _v(m.last_eye)}
		var im := vp.get_texture().get_image()
		if im and not im.is_empty():
			out["vp_mix"] = _mix_img(im)
			if c.has("path"): im.save_png(str(c.path) + "_vp.png")
	# (mirxr diag) one factor at a time, reverted after: does the mirror image come alive?
	if vp and c.has("steps"):
		var res := {}
		for st in c.steps:
			var undo := Callable()
			match str(st):
				"occl_off": vp.use_occlusion_culling = false; undo = func(): vp.use_occlusion_culling = true
				"msaa0": m.dbg["msaa"] = Viewport.MSAA_DISABLED; undo = func(): m.dbg.erase("msaa")
				"cull_all": m.dbg["cull"] = 0xFFFFF & ~(1 << 17); undo = func(): m.dbg.erase("cull")
				"persp": m.dbg["persp"] = true; undo = func(): m.dbg.erase("persp")
				"atlas": vp.positional_shadow_atlas_size = 2048; undo = func(): vp.positional_shadow_atlas_size = 0
				"ssaa": vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA; undo = func(): vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
				"vrs": vp.vrs_mode = get_viewport().vrs_mode; undo = func(): vp.vrs_mode = Viewport.VRS_DISABLED
				"scale": vp.scaling_3d_scale = 1.0; vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR; undo = func(): pass
				"cull0": m.dbg["cull"] = 0; undo = func(): m.dbg.erase("cull")
				"cull1": m.dbg["cull"] = 1; undo = func(): m.dbg.erase("cull")
				"hide_cam": 
					var hid := []
					for n in rig.camera.find_children("*", "VisualInstance3D", true, false):
						if n.visible: n.visible = false; hid.append(n)
					undo = func():
						for n in hid: n.visible = true
				var bs when str(bs).begins_with("b"):
					m.dbg["cull"] = 1 | (1 << int(str(bs).substr(1))); undo = func(): m.dbg.erase("cull")
				"shots":
					for sh in [["side", 1 | 2], ["side_nos", 1], ["glass", 1 | 2]]:
						var sv := SubViewport.new(); sv.size = Vector2i(480, 360); sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS; add_child(sv)
						var sc := Camera3D.new(); sc.cull_mask = int(sh[1]); sc.fov = 60.0; sc.near = 0.02; sv.add_child(sc)
						var lx2: Transform3D = b.level_xf()
						if str(sh[0]).begins_with("side"):
							sc.global_position = lx2 * Vector3(-2.6, 1.4, -0.2); sc.look_at(lx2 * Vector3(0, 1.0, -0.2), Vector3.UP)
						else:
							var ap: Array = m.aim_plane(); var mid2: Vector3 = ap[0]
							var dir: Vector3 = (mid2 - m.last_eye).normalized(); var rd: Vector3 = dir - 2.0 * dir.dot(ap[1]) * (ap[1] as Vector3)
							sc.global_position = mid2 + rd * 0.01; sc.look_at(mid2 + rd * 5.0, Vector3.UP)
						for k in 4: await RenderingServer.frame_post_draw
						if c.has("path"): sv.get_texture().get_image().save_png(str(c.path) + "_shot_" + str(sh[0]) + ".png")
						sv.queue_free()
				"fix_bs":
					for ab2 in rig.find_children("*", "", true, false):
						if ab2.get("_mouth_v") != null and not is_finite(float(ab2.get("_mouth_v"))): ab2.set("_mouth_v", 0.0)
						if ab2.get("talk_level") != null and not is_finite(float(ab2.get("talk_level"))): ab2.set("talk_level", 0.0)
					for mi in rig.find_children("*", "MeshInstance3D", true, false):
						var mm := mi as MeshInstance3D
						if not (mm.mesh is ArrayMesh): continue
						for i in mm.mesh.get_blend_shape_count():
							if not is_finite(mm.get_blend_shape_value(i)): mm.set_blend_shape_value(i, 0.0)
				"hide_self":
					var hs := []
					for mi in rig.find_children("*", "MeshInstance3D", true, false):
						if (mi as VisualInstance3D).layers & 2 and mi.visible: mi.visible = false; hs.append(mi)
					undo = func():
						for n in hs: n.visible = true
				"env_off":
					var cenv := Environment.new(); cenv.background_mode = Environment.BG_COLOR; cenv.background_color = Color(0.5, 0.5, 0.5)
					m._cam.environment = cenv; undo = func(): m._cam.environment = null
			for k in 8: await RenderingServer.frame_post_draw
			var im2 := vp.get_texture().get_image()
			res[str(st)] = _mix_img(im2) if im2 and not im2.is_empty() else null
			if c.has("path") and im2: im2.save_png(str(c.path) + "_vp_" + str(st) + ".png")
			if undo.is_valid(): undo.call()
		out["steps"] = res
		var kids := []
		for n in rig.camera.find_children("*", "VisualInstance3D", true, false):
			kids.append([str(n.name), n.get_class(), (n as VisualInstance3D).layers, (n as Node3D).is_visible_in_tree()])
		out["cam_kids"] = kids
		# what sits close to the mirror camera on each layer that blacked the image (name, class, layers, distance, path tail)
		var blk := []
		for st in res:
			if str(st).begins_with("b") and res[st] != null and float(res[st].sd) < 0.005: blk.append(int(str(st).substr(1)))
		var near := []
		for n in get_tree().root.find_children("*", "VisualInstance3D", true, false):
			var vi := n as VisualInstance3D
			if not vi.is_visible_in_tree(): continue
			var hit := false
			for bit in blk: hit = hit or (vi.layers & (1 << bit)) != 0
			if not hit: continue
			var d: float = vi.global_position.distance_to(m._cam.global_position)
			var ab := vi.get_aabb()
			if d < 4.0 or ab.size.length() > 50.0:
				near.append([str(vi.get_path()).right(70), vi.get_class(), vi.layers, snappedf(d, 0.01), snappedf(ab.size.length(), 0.01)])
		out["black_layers"] = blk; out["black_near"] = near.slice(0, 40)
		var l2 := []
		for n in get_tree().root.find_children("*", "VisualInstance3D", true, false):
			var vi := n as VisualInstance3D
			if vi.is_visible_in_tree() and (vi.layers & 2): l2.append([str(vi.get_path()).right(80), vi.get_class(), vi.layers])
		out["layer2_all"] = l2.slice(0, 40); out["n_layer2"] = l2.size()
		out["skel"] = _skel_diag()
		out["vp_props"] = {"scale": vp.scaling_3d_scale, "smode": vp.scaling_3d_mode, "vrs": vp.vrs_mode, "own_world": vp.own_world_3d,
			"hdr": vp.use_hdr_2d, "debug_draw": vp.debug_draw, "transparent": vp.transparent_bg, "disable_3d": vp.disable_3d,
			"cam_env": m._cam.environment != null, "cam_attr": m._cam.attributes != null, "world_env": vp.find_world_3d().environment != null,
			"root_scale": get_viewport().scaling_3d_scale, "root_smode": get_viewport().scaling_3d_mode, "root_vrs": get_viewport().vrs_mode}
	var so := []
	var own_model = rig.own_body.model if rig.get("own_body") and rig.own_body and rig.own_body.get("model") else null
	for n in get_tree().root.find_children("*", "VisualInstance3D", true, false):
		var vi := n as VisualInstance3D
		if not vi.is_visible_in_tree() or not (vi.layers & 2): continue
		if own_model != null and (own_model == vi or (own_model as Node).is_ancestor_of(vi)): continue
		so.append(str(vi.get_path()).right(80))
	out["self_other"] = so; out["own_model"] = own_model != null
	# the eye capture: a camera AT the left eye, the headset's cull mask, looking at the glass span centre
	var xi := XRServer.primary_interface
	var cam: Camera3D = rig.camera
	var eye: Vector3 = cam.global_position
	if xi and xi.is_initialized() and get_viewport().use_xr:
		var org := cam.get_parent() as Node3D
		eye = xi.get_transform_for_view(0, org.global_transform if org else Transform3D()).origin
	var ev := SubViewport.new(); ev.size = Vector2i(640, 400); ev.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	ev.msaa_3d = get_tree().root.msaa_3d; add_child(ev)
	var ec := Camera3D.new(); ec.cull_mask = cam.cull_mask; ec.fov = 22.0; ec.near = 0.02; ev.add_child(ec)
	var g: Transform3D = m.global_transform
	var mid: Vector3 = g * Vector3(float(m.rect.cx), float(m.rect.cy), float(m.rect.z))
	ec.global_position = eye; ec.look_at(mid, b.level_xf().basis.y)
	for k in 4: await RenderingServer.frame_post_draw
	var eim := ev.get_texture().get_image()
	var spec: Dictionary = Moto.MODELS[b.kind].mirrors
	var hx := float(spec.half[0]); var hy := float(spec.half[1])
	var cl: Array = spec.c[0] if float(spec.c[0][0]) < 0 else spec.c[1]; var cr: Array = spec.c[1] if float(spec.c[0][0]) < 0 else spec.c[0]
	out["eye"] = {"L": _glass_mix(eim, ec, m, cl, hx, hy), "R": _glass_mix(eim, ec, m, cr, hx, hy), "src": "eye_vp", "mix": _mix_img(eim)}
	if c.has("path"): eim.save_png(str(c.path) + "_eye.png")
	ev.queue_free()
	for p in pil: p.queue_free()
	_line(out)

## (mirxr diag) every Skeleton3D under my rig whose meshes draw on VIS_SELF (2): non-finite bones, the farthest bone from the skeleton,
## the biggest bone scale, and each skinned mesh's own transform
func _skel_diag() -> Array:
	var out := []
	for sk in rig.find_children("*", "Skeleton3D", true, false):
		var s3 := sk as Skeleton3D
		var nf := []; var far := 0.0; var farb := ""; var big := 0.0; var bigb := ""
		for i in s3.get_bone_count():
			var t := s3.get_bone_global_pose(i)
			var ok := t.origin.is_finite() and t.basis.x.is_finite() and t.basis.y.is_finite() and t.basis.z.is_finite()
			if not ok: nf.append(s3.get_bone_name(i)); continue
			if t.origin.length() > far: far = t.origin.length(); farb = s3.get_bone_name(i)
			var sc := t.basis.get_scale().abs(); var mx := maxf(sc.x, maxf(sc.y, sc.z))
			if mx > big: big = mx; bigb = s3.get_bone_name(i)
		var meshes := []
		for mi in s3.find_children("*", "MeshInstance3D", true, false):
			var g := (mi as Node3D).global_transform
			meshes.append([str(mi.name), (mi as VisualInstance3D).layers, (mi as Node3D).is_visible_in_tree(), g.origin.is_finite(), snappedf(g.basis.get_scale().length(), 0.001)])
		var bsn := []
		for mi in s3.find_children("*", "MeshInstance3D", true, false):
			var mm := mi as MeshInstance3D
			if not (mm.mesh is ArrayMesh): continue
			for i in mm.mesh.get_blend_shape_count():
				var w := mm.get_blend_shape_value(i)
				if not is_finite(w) or absf(w) > 1.5: bsn.append([str(mm.name), str(mm.mesh.get_blend_shape_name(i)), w])
		var ab = sk.get_parent().get_parent() if sk.get_parent() else null
		var tl = null
		for a in [sk.get_parent(), ab, ab.get_parent() if ab else null]:
			if a != null and a.get("talk_level") != null: tl = a.get("talk_level"); break
		var gt := s3.global_transform
		out.append({"path": str(s3.get_path()).right(60), "bones": s3.get_bone_count(), "nonfinite": nf.slice(0, 12), "n_nonfinite": nf.size(),
			"far_m": snappedf(far, 0.01), "far_bone": farb, "max_scale": snappedf(big, 0.001), "max_scale_bone": bigb,
			"skel_origin_finite": gt.origin.is_finite(), "skel_scale": snappedf(gt.basis.get_scale().length(), 0.001), "meshes": meshes.slice(0, 8), "bad_blend": bsn.slice(0, 12), "n_bad_blend": bsn.size(), "talk_level": str(tl)})
	return out

static func _cls(col: Color) -> String:
	if col.r > 0.25 and col.r > 2.0 * col.g and col.r > 2.0 * col.b: return "red"
	if col.b > 0.25 and col.b > 1.6 * col.r and col.b > 1.3 * col.g: return "blue"
	if col.g > 0.25 and col.g > 1.8 * col.r and col.g > 1.8 * col.b: return "green"
	return ""

## an image's luminance mean/spread + red/blue fractions (every 2nd px)
static func _mix_img(im: Image) -> Dictionary:
	var n := 0; var s1 := 0.0; var s2 := 0.0; var red := 0; var blue := 0
	for y in range(0, im.get_height(), 2):
		for x in range(0, im.get_width(), 2):
			var col := im.get_pixel(x, y); var l := col.get_luminance(); s1 += l; s2 += l * l; n += 1
			var k := _cls(col)
			if k == "red": red += 1
			elif k == "blue": blue += 1
	var a := maxf(1.0, float(n)); var mean := s1 / a
	return {"lum": snappedf(mean, 0.001), "sd": snappedf(sqrt(maxf(0.0, s2 / a - mean * mean)), 0.001), "red": snappedf(red / a, 0.001), "blue": snappedf(blue / a, 0.001)}

## mirrorlook's glass_mix: the fraction of red / blue among the image pixels inside one glass ellipse (model-frame centre c)
static func _glass_mix(img: Image, ecam: Camera3D, m: Node3D, c: Array, hx: float, hy: float) -> Dictionary:
	var g := m.global_transform; var z := float(m.rect.z)
	var n := {"red": 0, "blue": 0, "all": 0, "lum": 0.0}
	var seen := {}
	for iy in 25:
		for ix in 41:
			var u := (ix / 40.0) * 2.0 - 1.0; var v := (iy / 24.0) * 2.0 - 1.0
			if u * u + v * v > 0.8: continue
			var p: Vector3 = g * Vector3(float(c[0]) + u * hx, float(c[1]) + v * hy, z)
			if ecam.is_position_behind(p): continue
			var s := ecam.unproject_position(p); var px := Vector2i(int(s.x), int(s.y))
			if px.x < 0 or px.y < 0 or px.x >= img.get_width() or px.y >= img.get_height() or seen.has(px): continue
			seen[px] = true; n.all += 1
			var col := img.get_pixelv(px); n.lum += col.get_luminance()
			var k := _cls(col)
			if k == "red": n.red += 1
			elif k == "blue": n.blue += 1
	var a := maxi(1, int(n.all))
	return {"red": snappedf(float(n.red) / a, 0.001), "blue": snappedf(float(n.blue) / a, 0.001), "lum": snappedf(n.lum / a, 0.001), "px": int(n.all)}

## (mirrors9b-1124) the bike's mirrors as THIS machine draws them: has glass, its SubViewports, renders so far, size, and (mirror_img)
## the rendered image's luminance spread — a real render behind the glass, not a blank/black target (xr/moto XM1–XM3)
func _moto_mirrors(b: Moto, img: bool) -> Dictionary:
	var m = b.get("mirrors")
	var out := {"has": m != null, "vps": b.find_children("*", "SubViewport", true, false).size()}
	if m == null: return out
	out["renders"] = int(m.renders); out["level"] = str(m.level)
	var vp: SubViewport = m.viewport()
	if vp == null: return out
	out["size"] = [vp.size.x, vp.size.y]
	if img:
		var im := vp.get_texture().get_image()
		if im != null and not im.is_empty():
			var n := 0; var s1 := 0.0; var s2 := 0.0
			for y in range(0, im.get_height(), 2):
				for x in range(0, im.get_width(), 4):
					var l := im.get_pixel(x, y).get_luminance(); s1 += l; s2 += l * l; n += 1
			var mean := s1 / maxf(1.0, float(n))
			out["lum_mean"] = snappedf(mean, 0.001); out["lum_sd"] = snappedf(sqrt(maxf(0.0, s2 / maxf(1.0, float(n)) - mean * mean)), 0.001)
	return out

func _wrist() -> Dictionary:
	var wm = rig.get("wrist_menu")
	if wm == null: return {}
	var bt := {}
	for b in wm._buttons: bt[b.id] = _v(wm.panel.to_global(Vector3(b.pos.x, b.pos.y, 0.0)))
	var tip = wm._tip()
	# (wristmenu-1109) the drawn-pose path presses with the tip drawn at the last skeleton update; this line is written in the
	# physics step AFTER my body moved, where the panel/square were re-placed with my body — report the tip the same way, or a
	# falling test reads tip and buttons a tick of fall apart (P2 aimed 8 cm short at 20 m/s)
	if wm.get("_skel") != null and wm.get("last_tip_rig") is Vector3: tip = rig.global_transform * (wm.last_tip_rig as Vector3)
	if wm.get("square"): bt["square"] = _v(wm.square.global_position + wm.square.global_basis.z * 0.0125)
	return {"shown": wm.shown, "expanded": wm.get("expanded"), "square_n": _v(wm.square.global_basis.z.normalized()) if wm.get("square") else null, "buttons": bt, "normal": _v(wm.panel.global_basis.z.normalized()),
		"tip": _v(tip) if tip != null else null, "x_t": snappedf(wm._x_t, 0.01),
		"tip_seen": _seen_tip(), "tip_palm": _palm_tip(), "panel_xf": _xf(wm.panel.global_transform), "btn": [wm.BTN.x, wm.BTN.y], "pos": _btn_pos(wm), "presses": wm.presses.slice(-12), "npress": wm.presses.size(), "hover": _hovered(wm), "lit": wm.lit.duplicate(),
		"glue": _snap.get("glue"), "ikdbg": _snap.get("ikdbg"), "tip_err": _snap.get("tip_err"), "poke_log": wm.get("poke_log").slice(-24) if wm.get("poke_log") != null else [],
		"cross_log": wm.get("cross_log").slice(-8) if wm.get("cross_log") != null else [], "cross_seq": wm.get("cross_seq"),
		"tip_panel": _v(wm.last_tip_panel) if wm.get("last_tip_panel") is Vector3 else null, "tip_frame": wm.get("last_tip_frame")}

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
## (avatarscale-1105) the tracking scale + what it scales: my eyes vs the avatar's, the collider, speed, grab, the world IPD
func _scale_state() -> Dictionary:
	var ob = rig.get("own_body")
	var cs := rig.body.get("_collision_node") as CollisionShape3D
	var out := {"ts": snappedf(float(rig.get("tracking_scale")) if rig.get("tracking_scale") != null else 1.0, 0.0001),
		"ws": snappedf(XRServer.world_scale, 0.0001), "speed": snappedf(rig.move.max_speed, 0.001),
		"gait": [snappedf(rig.gait_speeds().x, 0.001), snappedf(rig.gait_speeds().y, 0.001)] if rig.has_method("gait_speeds") else null,
		"leg": snappedf(rig.own_body.leg_length(), 0.0001) if rig.get("own_body") and rig.own_body.ready_ok else null,
		"real_eye": snappedf(rig.real_eye_y(), 0.0001) if rig.has_method("real_eye_y") else null,
		"cam_y": snappedf(rig.camera.position.y, 0.0001), "offset": snappedf(rig.body.player_height_offset, 0.0001),
		"cap_h": snappedf((cs.shape as CapsuleShape3D).height, 0.001) if cs and cs.shape is CapsuleShape3D else null,
		"cap_r": snappedf((cs.shape as CapsuleShape3D).radius, 0.001) if cs and cs.shape is CapsuleShape3D else null,
		"floor": snappedf(rig.body.global_position.y, 0.0001), "match": Settings.get_value("profile", "match_height")}
	var pk = rig._pickup(1) if rig.has_method("_pickup") else null
	if pk: out["grab"] = snappedf(pk.grab_distance, 0.001); out["ranged"] = snappedf(pk.ranged_distance, 0.001)
	if ob and ob.ready_ok:
		out["avatar"] = ob.avatar_id; out["eye_h"] = snappedf(ob.eye_height(), 0.0001); out["native_eye"] = snappedf(ob.native_eye(), 0.0001)
		out["note"] = ob.size_note; out["real_size"] = ob.real_size
		var sk: Skeleton3D = ob.skel
		var hb: int = sk.find_bone("Head")
		if hb >= 0: out["head_bone_y"] = snappedf((sk.global_transform * sk.get_bone_global_pose(hb)).origin.y, 0.0001)
		out["eye_world"] = _v(ob._eye_world()) if ob.has_method("_eye_world") else null
	var xi := XRServer.primary_interface
	if xi and xi.get_view_count() >= 2:
		out["ipd"] = snappedf(xi.get_transform_for_view(0, Transform3D()).origin.distance_to(xi.get_transform_for_view(1, Transform3D()).origin), 0.00001)
	return out

func _fbt() -> Dictionary:
	var f = rig.get("fbt")
	if f == null: return {}
	var ob2 = rig.get("own_body")
	var out := {"live": f.live, "targets": {}, "body_yaw": snappedf(rad_to_deg(ob2._yaw), 0.1) if ob2 and "_yaw" in ob2 else null,
		"head_yaw": snappedf(rad_to_deg(atan2(rig.camera.global_basis.z.x, rig.camera.global_basis.z.z)), 0.1)}
	for k in f.targets:
		var v = f.targets[k]
		if v is Vector2: out.targets[k] = [snappedf(rad_to_deg(v.x), 0.1), snappedf(rad_to_deg(v.y), 0.1)]   # foot yaw/pitch (deg)
		elif v is float: out.targets[k] = snappedf(v, 0.001)
		else: out.targets[k] = _v(v.origin if v is Transform3D else v)
	# (d7a-fbt-1115) calibration v2 + drift
	out["bound"] = {}
	for r in f.bound: out.bound[r] = f.bound[r]["part"]
	out["warn"] = f.warnings; out["cal_count"] = f.cal_count; out["cal_busy"] = f.cal_busy; out["attention"] = f.needs_attention()
	out["drift"] = f.drift.flags.keys(); out["trips"] = f.drift.trips; out["windows"] = f.drift.windows; out["dlast"] = f.drift.last
	out["fade"] = f.fade
	var ff = null
	if ob2 and ob2.get("skel"): ff = ob2.skel.get_node_or_null("FootFlat")
	if ff: out["ff_track"] = [str(ff.track[0]), str(ff.track[1])]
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
			elif v is Vector2: rt[k] = [snappedf(rad_to_deg(v.x), 0.1), snappedf(rad_to_deg(v.y), 0.1)]
			elif v is float: rt[k] = snappedf(v, 0.001)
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
	if n == null and Net.world and c.has("find"): n = Net.world.find_child(str(c.find), true, false) as Node3D   # (integ3-1106) by name, anywhere (auto-named parents)
	if n == null: _line({"ev": "mark", "name": "node_pt", "error": "no node"}); return
	var l: Array = c.get("local", [0, 0, 0])
	_line({"ev": "mark", "name": "node_pt", "at": _v(n.to_global(Vector3(l[0], l[1], l[2]))), "basis": _b(n.global_basis)})

func _pose(c: Dictionary) -> void:
	var p = Props._props.get(str(c.get("prop", "")))
	if p == null: _line({"ev": "mark", "name": "pose", "error": "no prop"}); return
	_line({"ev": "mark", "name": "pose", "prop": str(c.prop), "at": _v(p.global_position), "basis": _b(p.global_basis),
		"w": _v(p.angular_velocity), "v": _v(p.linear_velocity), "freeze": p.freeze, "sleep": p.sleeping, "wc": Strength.weight_contacts, "kg": snappedf(Strength.body_kg(rig), 0.1),   # (mech7a-1117) the weight push_props presses with
		"vis": _vis_info(p), "grip_r": _tr(rig.grip_r) if rig.get("grip_r") else null, "grip_l": _tr(rig.grip_l) if rig.get("grip_l") else null,
		"aim_r": _tr(rig.right), "palm_r": _tr(rig.palm_r),
		"gs": p.gravity_scale, "pt": float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)})   # (heavyk2-1110) floating? + the PHYSICS clock

func _tr(n) -> Variant:                           ## (shovelgrip-1109) a node's world origin + basis columns (null if gone)
	if n == null or not is_instance_valid(n): return null
	return {"at": _v((n as Node3D).global_position), "basis": _b((n as Node3D).global_basis)}

## (spleef-1109b) what of a prop actually DRAWS: its "Look" model (vis_model) attached + visible, how many meshes are visible
## in the tree, their world AABB, their layers — an outside still showed an empty hand where the pose said a shovel was
func _vis_info(p: Node3D) -> Dictionary:
	var lk := p.get_node_or_null("Look") as Node3D
	var n := 0; var box := AABB(); var first := true; var lay := 0
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		if not (mi as MeshInstance3D).is_visible_in_tree(): continue
		n += 1; lay |= (mi as MeshInstance3D).layers
		var bb: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
		box = bb if first else box.merge(bb); first = false
	return {"look": lk != null, "look_vis": lk != null and lk.is_visible_in_tree(), "meshes_visible": n, "layers": lay,
		"aabb_pos": _v(box.position), "aabb_size": _v(box.size), "prop_visible": p.is_visible_in_tree(), "hidden_by": _hidden_by(p)}

## (shovelgrip-1109) what a prop's collision shapes overlap right now (bodies other than itself): "path (layer)" each
func _overlaps(p: CollisionObject3D) -> Array:
	var out := []
	var space := p.get_world_3d().direct_space_state
	for cs in p.get_children():
		if not (cs is CollisionShape3D) or (cs as CollisionShape3D).shape == null: continue
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = (cs as CollisionShape3D).shape
		q.transform = (cs as CollisionShape3D).global_transform; q.collision_mask = p.collision_mask; q.exclude = [p.get_rid()]
		q.collide_with_areas = false
		for h in space.intersect_shape(q, 8):
			var o = h.collider
			var nm := (str((o as Node).get_path()) if o is Node else str(o)) + " (L%d)" % ((o as CollisionObject3D).collision_layer if o is CollisionObject3D else -1)
			if not out.has(nm): out.append(nm)
	return out

func _hidden_by(n: Node) -> String:              ## the node (self or an ancestor) whose own visible=false hides n ("" = none)
	var x: Node = n
	while x:
		if x is Node3D and not (x as Node3D).visible: return str(x.get_path()) + " (" + str(x.get_script().resource_path if x.get_script() else x.get_class()) + ")"
		x = x.get_parent()
	return ""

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

## (street-1105, docket P3 xr_ledge) a plain static box on the WORLD layer — a ledge to jump onto; centre `at`, `size`
func _ledge(c: Dictionary) -> void:
	var b := StaticBody3D.new(); b.name = "TestLedge"; var cs := CollisionShape3D.new(); var bx := BoxShape3D.new()
	bx.size = Vector3(c.size[0], c.size[1], c.size[2]); cs.shape = bx; b.add_child(cs); b.collision_layer = Layers.WORLD
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = bx.size; mi.mesh = bm; b.add_child(mi)
	get_tree().current_scene.add_child(b); b.global_position = Vector3(c.at[0], c.at[1], c.at[2])
	_line({"ev": "mark", "name": "ledge"})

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
		if _trk.gap[-1] > 0.15 and not _trk.has("blk"):    # (shovelgrip-1109) the FIRST tick it's left far behind: what does it overlap?
			_trk["blk"] = _overlaps(p); _trk["blk_at"] = _v(p.global_position); _trk["blk_gap"] = snappedf(_trk.gap[-1], 0.001)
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
	if bw.size() and cw.size():                          # (shovelgrip-1109) lowest world height of the prop vs the holding hand
		var by := INF; var cy := INF; var bi := 0; var ci := 0
		for i in bw.size():
			if (bw[i] as Vector3).y < by: by = (bw[i] as Vector3).y; bi = i
		for i in cw.size():
			if (cw[i] as Vector3).y < cy: cy = (cw[i] as Vector3).y; ci = i
		out["y_low"] = {"prop": snappedf(by, 0.001), "prop_tick": bi, "hand": snappedf(cy, 0.001), "hand_tick": ci}
	out["rig_stale"] = [pq.call(_trk.get("stale", []), 0.5), pq.call(_trk.get("stale", []), 0.95), pq.call(_trk.get("stale", []), 1.0)]
	out["dev"] = [pq.call(dev, 0.5), pq.call(dev, 0.95), pq.call(dev, 1.0)]       # m from its mean pose in the hand frame
	if _trk.has("blk"): out["blocked"] = {"by": _trk.blk, "at": _trk.blk_at, "gap": _trk.blk_gap}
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
	if c.get("unload", false) and b.loaded and b.drawing_hand == null:   # (bowfix-1114) an empty string again (no shot)
		b.loaded = false; b._nocked.visible = false; b.sigma = 0.0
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
		"w": _v(b.angular_velocity), "items": _bow_items(b), "nocked_item": str(b._item.prop_id) if b.get("_item") != null and is_instance_valid(b._item) else "",
		"item": _item_state(str(c.get("item", "")))})

## (bowfix-1114) one arrow_item by id: shown? hidden on a string? stuck in the world (seconds left)? where? home?
func _item_state(id: String):
	var it = Props._props.get(id) if id != "" else null
	if it == null or not it.has_meta("arrow_item"): return null
	return {"visible": it.visible, "stashed": it.stashed, "stuck_t": snappedf(it.stuck_t, 0.01), "at": _v(it.global_position),
		"home": it.global_position.distance_to(it.home.origin) < 0.05, "held": it.is_picked_up(), "frozen": it.freeze}

## (bowfix-1114) the arrow_item in each of my hands: which grip holds it, its nock + tip direction, excepted from bow `b`?, shown?
func _bow_items(b) -> Array:
	var out := []
	for i in 2:
		var pk = rig._pickup(i)
		var o = pk.picked_up_object if pk and is_instance_valid(pk.picked_up_object) else null
		if o == null or not o.has_meta("arrow_item"): out.append(null); continue
		var g: Dictionary = o._held_grip.get(pk, {})
		out.append({"id": str(o.prop_id), "grip": str(g.get("name", "")), "nock": _v(o.nock_point()), "fwd": _v(o.forward()),
			"excepted": rig.bow_arrow_excepted(o, b), "visible": o.visible, "stashed": o.stashed,
			"palm_to_nock": snappedf(o.nock_point().distance_to((rig.palm_l if i == 0 else rig.palm_r).global_position), 0.001)})
	return out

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

## (u7a-ui-1115, list: 7A) THE HEALTH POTION: op "state" = cork/drink/volume + the neck + my mouth (world) + my HP + the
## server's last heal verdicts · op "hurt" = set my HP to c.hp (offline: I am the server; regen waits as after a real hit)
## · op "home" = the flask back home, whole, full, corked (breaks.gd respawn)
func _potion(c: Dictionary) -> void:
	var fl = Props._props.get("relic_flask")
	var pot = fl.get_node_or_null("Potion") if fl else null
	var dg = Net.damage
	var key: String = dg.player_key(dg._my_id()) if dg else ""
	match str(c.get("op", "state")):
		"hurt":
			if dg:
				dg.hp[key] = float(c.get("hp", 5.0)); dg.view[key] = dg.hp[key]; dg.last_hit[key] = dg._t; dg.regen_sent[key] = dg.hp[key]
				dg.hp_changed.emit(key, dg.hp[key], "test")
		"home":
			if fl: Breaks._respawn("relic_flask")
	var lq = fl.get_node_or_null("Liquid") if fl else null
	var mouth = pot._mouth(rig) if pot else null
	_line({"ev": "mark", "name": "potion", "ok": pot != null, "corked": pot.corked if pot else null, "drinking": pot.drinking if pot else null,
		"pops": pot.pops if pot else 0, "drunk_ml": snappedf(pot.drunk_l * 1000.0, 0.1) if pot else 0.0, "sent_hp": snappedf(pot.healed_sent, 0.01) if pot else 0.0,
		"ml": snappedf(float(lq.volume) * 1e6, 0.1) if lq else -1.0, "sealed": lq.sealed if lq else null, "held": fl.is_picked_up() if fl else false,
		"neck": _v(pot.neck_top()) if pot else null, "axis": _v(pot.neck_axis()) if pot else null, "mouth": _v(mouth) if mouth is Vector3 else null,
		"cork_body": pot.cork_body != null and is_instance_valid(pot.cork_body) if pot else false, "hp": snappedf(dg.hp_of(key), 0.01) if dg else -1.0,
		"heals": dg.heals.slice(-4) if dg else [], "broken": fl.get_meta("broken", false) if fl else null,
		"hud": rig.health_hud.text_now() if rig.get("health_hud") else ""})

## (7A, h7a-hands-1115) xr/xr_dual_hold7a: per hand what it holds, the hold gap, how far the DRAWN palm (rig._palm_pose) is from
## the hand-on-item pose, and — for an axis grip — how far the handle's AXIS is from the palm surface along the palm normal (the
## PALM SEAT: ≈ the grip's palm_off) and from the palm's centre along the fingers
func _dualhold() -> void:
	var out := []
	for i in 2:
		var ctl: XRController3D = rig.left if i == 0 else rig.right
		var pk = ctl.find_child("FunctionPickup", true, false)
		var o = pk.picked_up_object if pk and is_instance_valid(pk.picked_up_object) else null
		var row := {"held": str(o.get("prop_id")) if o else "", "gap": snappedf(float(o.get("hold_gap")), 0.001) if o and o.get("hold_gap") != null else -1.0}
		if o and o.has_method("hand_pose_for"):
			var palm_rel: Transform3D = rig.hand_target(i).global_transform.affine_inverse() * (rig.palm_l if i == 0 else rig.palm_r).global_transform
			var want: Transform3D = o.hand_pose_for(pk) * pk.transform.affine_inverse() * palm_rel
			row["drawn_err"] = snappedf(rig._palm_pose(i).origin.distance_to(want.origin), 0.001)
			var g: Dictionary = o._held_grip.get(pk, {}) if o.get("_held_grip") != null else {}
			if g.has("axis"):
				var pp: Transform3D = (rig.palm_l if i == 0 else rig.palm_r).global_transform
				var a0: Vector3 = o.global_transform * (g.at as Vector3); var ad: Vector3 = (o.global_basis * (g.axis as Vector3)).normalized()
				var pc: Vector3 = pp.origin; var cp: Vector3 = a0 + ad * (pc - a0).dot(ad)     # the axis point nearest the palm centre
				var lc: Vector3 = pp.affine_inverse() * cp
				row["axis_palm"] = [snappedf(lc.x * (1.0 if i == 0 else -1.0), 0.001), snappedf(lc.y, 0.001), snappedf(-lc.z, 0.001)]   # (out of the palm, across, toward the fingers)
				row["palm_off"] = float(g.get("palm_off", -1.0))
				# (dh-hold-1117) the SEAT, measured directly: how far the handle's axis passes from the palm-seat point, and its angle
				# to the fist line (the grip pose's −Z: 0° or 180° = across the palm as designed) — axis_palm alone moves with a tilt
				var sp = o.palm_seat(pk, g) if o.has_method("palm_seat") else null
				if sp is Vector3:
					var spv: Vector3 = sp
					row["seat_miss"] = snappedf((a0 + ad * (spv - a0).dot(ad)).distance_to(spv), 0.001)
				var gpn = o.grip_pose_of(pk) if o.has_method("grip_pose_of") else null
				if gpn is Node3D:
					var fl: Vector3 = -(gpn as Node3D).global_basis.z.normalized()
					row["axis_fist_deg"] = snappedf(rad_to_deg(acos(clampf(absf(ad.dot(fl)), 0.0, 1.0))), 0.1)
		if o:                                       # (dh-hold-1117) WHERE the bodies are in the palm frame (x out of the palm, y, z toward the fingers)
			var pp2: Transform3D = (rig.palm_l if i == 0 else rig.palm_r).global_transform
			var mx := 1.0 if i == 0 else -1.0
			var lp: Vector3 = pp2.affine_inverse() * pk.global_position
			row["pk_palm"] = [snappedf(lp.x * mx, 0.001), snappedf(lp.y, 0.001), snappedf(-lp.z, 0.001)]
			var chn = ctl.get_node_or_null("CollisionHand")
			if chn:
				var lc2: Vector3 = pp2.affine_inverse() * (chn as Node3D).global_position
				row["ch_palm"] = [snappedf(lc2.x * mx, 0.001), snappedf(lc2.y, 0.001), snappedf(-lc2.z, 0.001)]
			var g2: Dictionary = o._held_grip.get(pk, {}) if o.get("_held_grip") != null else {}
			var seat = o.palm_seat(pk, g2) if o.has_method("palm_seat") and g2.has("palm_off") else null
			row["seat"] = seat is Vector3
			if seat is Vector3:
				var ls: Vector3 = pp2.affine_inverse() * (seat as Vector3)
				row["seat_palm"] = [snappedf(ls.x * mx, 0.001), snappedf(ls.y, 0.001), snappedf(-ls.z, 0.001)]
			row["grab_pt"] = _v(pp2.affine_inverse() * (o._dyn_points[pk] as Node3D).global_position) if o.get("_dyn_points") is Dictionary and o._dyn_points.has(pk) else null
		out.append(row)
	_line({"ev": "mark", "name": "dualhold", "hands": out})

func _place(c: Dictionary) -> void:
	var p = Props._props.get(str(c.get("prop", "")))
	if p == null: _line({"ev": "mark", "name": "place", "error": "no prop"}); return
	var ctl: XRController3D = rig.left if str(c.get("side", "right")) == "left" else rig.right
	# (dh-hold-1117, list 7A) OFF ITS SOCKET FIRST — a docked prop (the armory's hooks, a rest, a holster: socket.gd) is FROZEN
	# and carried by the seat's RemoteTransform every tick, so a plain move put it in the palm for zero ticks and it was back
	# on its hook before the hand could close (xr/dual_hold7a: every hold `held ''`, the grab sphere never saw the axe — MEASURED
	# pose unchanged, freeze true). A real hand reaches the hook and its grab undocks it (socket._hold_seated); this does the same.
	var undocked := false
	if p.get("docked") == true:
		var sk = p.get("dock_carrier")
		if sk != null and is_instance_valid(sk) and sk.has_method("_undock") and sk.get("seated") == p: sk._undock(p, true)
		else: p.docked = false                                      # its socket lets go on its next tick (_hold_seated)
		undocked = true
	p.freeze = false; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
	# (gameclock-1110) a re-place DURING the float used to capture gravity_scale 0 and its timer restored 0 ⇒ weightless for good
	# (the take-retry path in xr_carry/xr_strength). The ORIGINAL scale lives in meta; only the LATEST place's timer ends the float.
	var gs: float = float(p.get_meta("_place_gs")) if p.has_meta("_place_gs") else p.gravity_scale
	p.set_meta("_place_gs", gs)
	var seq: int = int(p.get_meta("_place_seq", 0)) + 1
	p.set_meta("_place_seq", seq)
	p.gravity_scale = 0.0                              # it floats in the palm a moment (a frozen body never enters grab areas)
	get_tree().create_timer(2.5).timeout.connect(func(): if is_instance_valid(p) and int(p.get_meta("_place_seq", 0)) == seq:
		p.gravity_scale = gs; p.remove_meta("_place_gs")
		_line({"ev": "mark", "name": "float_end", "prop": str(c.prop), "pt": float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)}))
	var pk = ctl.find_child("FunctionPickup", true, false)
	var at: Vector3 = (pk.get("_grab_area").global_position if pk and pk.get("_grab_area") else ctl.global_position)
	var palm_side := 1.0 if ctl == rig.left else -1.0                         # in front of the PALM (left palm faces +x), clear
	# (10-31) "dist": how far in front of the palm its CENTRE goes — a big thing (the 0.24 m boulder) sits outside the hand
	p.global_position = at + ctl.global_basis * Vector3(palm_side * float(c.get("dist", 0.065)), 0, 0)   # of the 3 cm palm box, inside the grab sphere
	if c.get("local") is Array and (c.local as Array).size() == 3:   # (rg7a-1116) {"local": [x,y,z]}: THAT point of the prop (its grip) at the grab
		var lp := Vector3(float(c.local[0]), float(c.local[1]), float(c.local[2]))   # point — a grip-only item (the arrow's nock, eb3a61b) refuses a
		p.global_position = at - p.global_basis * lp                                 # hand that closes on its centre
	# (dh-hold-1117) GUARD, the class: the mark comes one physics tick later and says whether the prop is STILL where it was put
	# (`moved` m; > 3 cm and not in a hand ⇒ "error": something carried it off — a socket, a joint, a respawn), so no suite
	# squeezes on air again with only `held ''` to go on. "pt" stays the place tick.
	var want_at: Vector3 = p.global_position; var pt := float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var moved: float = (p.global_position as Vector3).distance_to(want_at) if is_instance_valid(p) else -1.0
	var mk := {"ev": "mark", "name": "place", "prop": str(c.prop), "pt": pt, "moved": snappedf(moved, 0.001), "undocked": undocked}
	if not is_instance_valid(p) or (moved > 0.03 and not p.is_picked_up()):
		mk["error"] = "the prop did not stay where it was put (moved %.3f m in 2 ticks, freeze %s, docked %s)" % [moved, p.freeze if is_instance_valid(p) else null, p.get("docked") if is_instance_valid(p) else null]
	_line(mk)

## (sonic_gun_1108) op "state": the station + gun state and where my body is · op "take": the SONIC-1 into a palm with its
## rear (trigger) grip ON the palm and the barrel along that controller's aim (then the test squeezes grip) · op "grip2":
## where the gun's FRONT grip is now (to bring the other hand there)
func _sonic(c: Dictionary) -> void:
	var st = SonicCells.station(Net.world)
	if st == null: _line({"ev": "mark", "name": "sonic", "error": "no station"}); return
	var g = st.gun
	match str(c.get("op", "state")):
		"take":
			var ctl: XRController3D = rig.left if str(c.get("side", "right")) == "left" else rig.right
			var pk = ctl.find_child("FunctionPickup", true, false)
			var at: Vector3 = (pk.get("_grab_area").global_position if pk and pk.get("_grab_area") else ctl.global_position)
			var cb := ctl.global_basis.orthonormalized()
			var gb := Basis(cb.z, cb.y, -cb.x)                    # barrel (my −X) along the controller's aim (−Z)
			var rest = st.get_parent().sockets.get("sonic_cannon") if "sockets" in st.get_parent() else null
			if rest and rest.seated == g: rest._undock(g, true)    # off its rest first (a docked gun is carried by the seat's RemoteTransform)
			g.docked = false; g.freeze = false; g.linear_velocity = Vector3.ZERO; g.angular_velocity = Vector3.ZERO
			var gs: float = g.gravity_scale; g.gravity_scale = 0.0
			get_tree().create_timer(2.5).timeout.connect(func(): if is_instance_valid(g): g.gravity_scale = gs)
			_take_grace(g, pk)                                      # (rifle8e-1123) the teleport starts inside the hand: see _take_grace
			g.global_transform = Transform3D(gb, at - gb * (g.grips[0].at as Vector3))
			_line({"ev": "mark", "name": "sonic_take"})
		_:
			var out: Dictionary = st.state()
			out.erase("track"); out["ev"] = "mark"; out["name"] = "sonic"
			out["body"] = _v(rig.body.global_position); out["origin"] = _v(rig.global_position)
			out["front_grip"] = _v(g.global_transform * (g.grips[1].at as Vector3))
			var inv: Transform3D = rig.global_transform.affine_inverse()          # (in the rig's tracking space = where a controller goes)
			out["front_grip_local"] = _v(inv * (g.global_transform * (g.grips[1].at as Vector3)))
			for sd in [["left", rig.left], ["right", rig.right]]:   # (sonic-1110) each hand's pickup vs the gun: where, in its grab area?
				var pk2 = (sd[1] as Node).find_child("FunctionPickup", true, false)
				if pk2:
					var ar = pk2.get("_object_in_grab_area")
					out["pickup_" + sd[0]] = {"local": _v(inv * (pk2 as Node3D).global_position), "gun_frame": _v(g.global_transform.affine_inverse() * (pk2 as Node3D).global_position),
						"in_area": ar is Array and (ar as Array).has(g), "grip": g.grip_index_at((pk2 as Node3D).global_position)}
			out["side_local"] = _v(inv * (g.global_transform * Vector3(0.02, 0.19, 0.09)))   # (sonic-1110) beside the body (AURELION side), mid-length: no grip there
			out["tip_local"] = _v(inv * (g.global_transform * (g.MUZZLE + Vector3(0.0295, 0, 0))))   # the dish (sonic-1110: was the 0.95 m prep's (-0.42, 0.457))
			out["held_by"] = [str(g.get_picked_up_by_controller().tracker) if g.is_picked_up() and g.get_picked_up_by_controller() else ""]
			_line(_jsonable(out))

## (guns6b-1114) the armory's working pistol: op "take" = off its hook, grip ON the palm, bore along the controller's aim · else its
## state + where its slide grip is in the rig's tracking space (where a controller goes) + the gun's back axis there
## (d7suites-1115, 7B hip ammo) the VR path's view: my pools + live drawn mags (ammo.gd state), both hip spots and both palms /
## controllers in RIG space (the sim moves controllers in rig space), what each hand holds. op "infinite" = the Powers-tab cheat.
func _ammo(c: Dictionary) -> void:
	if Net.ammo == null: _line({"ev": "mark", "name": "ammo", "error": "no ammo node"}); return
	if str(c.get("op", "state")) == "infinite": Net.ammo.set_infinite(bool(c.get("on", true)))
	var inv: Transform3D = rig.global_transform.affine_inverse()
	var AP = load("res://scripts/ammo_pools.gd")
	var head: Transform3D = rig.camera.global_transform
	var out: Dictionary = Net.ammo.state()
	out["ev"] = "mark"; out["name"] = "ammo"
	out["hips_local"] = [_v(inv * AP.hip_spot(head, -1.0)), _v(inv * AP.hip_spot(head, 1.0))]
	out["palm_local"] = [_v(inv * rig.palm_l.global_position), _v(inv * rig.palm_r.global_position)]
	out["ctl_local"] = [_v(inv * rig.left.global_position), _v(inv * rig.right.global_position)]
	out["hands"] = _held_ids()
	out["cue_shown"] = rig.get("ammo_cue_shown") if rig.get("ammo_cue_shown") != null else {}   # (int8d-1121) the empty-pouch cue the rig rendered
	var hints := []
	for pm in [rig.palm_l, rig.palm_r]:
		var hl = pm.get_node_or_null("AmmoEmptyHint") if pm else null
		hints.append(hl.text if hl is Label3D and (hl as Label3D).is_visible_in_tree() and not (hl as Node).is_queued_for_deletion() else "")
	out["hint_now"] = hints                                                                       # what each palm's hint shows NOW
	_line(_jsonable(out))

func _firearm(c: Dictionary) -> void:
	var g = Net.firearms.guns.get(str(c.get("gun", "armory_pistol"))) if Net.firearms else null
	if g == null: _line({"ev": "mark", "name": "firearm", "error": "no gun"}); return
	var inv: Transform3D = rig.global_transform.affine_inverse()
	match str(c.get("op", "state")):
		"take":
			var ctl: XRController3D = rig.left if str(c.get("side", "right")) == "left" else rig.right
			var pk = ctl.find_child("FunctionPickup", true, false)
			var at: Vector3 = (pk.get("_grab_area").global_position if pk and pk.get("_grab_area") else ctl.global_position)
			var am = Net.world.get_node_or_null("Armory") if Net.world else null
			var hook = am.sockets.get(str(g.prop_id).trim_prefix("armory_")) if am else null    # (shotgun6b) any armory gun's hook
			if hook and hook.seated == g: hook._undock(g, true)
			g.docked = false; g.freeze = false; g.linear_velocity = Vector3.ZERO; g.angular_velocity = Vector3.ZERO
			var gs: float = g.gravity_scale; g.gravity_scale = 0.0
			get_tree().create_timer(2.5).timeout.connect(func(): if is_instance_valid(g): g.gravity_scale = gs)
			var gb := ctl.global_basis.orthonormalized()
			# (rifle8e-1123, xr/rifle P1 "hands 0" with colfit's split colliders) the take TELEPORTS the grip into the palm, so the taking
			# hand's collider starts INSIDE the gun. Measured (RIFLE_DIAG trace): single-box fit ⇒ no collision-hand contact; split fit ⇒
			# the hand touched 6+ grip boxes, was blocked 4 cm off its controller and, with any hand speed, shoved the free gun out of its
			# own grab sphere (gun 1.7 m/s away, out of the area ⇒ hands 0, ~1 run in 2). (Why the single box gave none: unverified.)
			# A real hand reaches a gun from OUTSIDE and stops at its surface; only this teleport starts inside. So the take gives the
			# hand the same grace a RELEASE gets (prop.let_go: _except_hand until the hand lets go) — the game's own exception, lifted
			# after 2.5 s unless this hand then holds the gun (pickup/drop own it from there). EVERY take op goes through _take_grace.
			_take_grace(g, pk)
			g.global_transform = Transform3D(gb, at - gb * (g.grips[0].at as Vector3))
			_line({"ev": "mark", "name": "firearm_take", "palm_blocked": palm_blocker(at)})   # (fix8e) "" = the palm is in the open
		"place_att":                                       # (fix9cguns) SETUP: an armory attachment onto a rail (the armory's test hook)
			var am3 = Net.world.get_node_or_null("Armory") if Net.world else null
			_line({"ev": "mark", "name": "place_att", "r": am3.test_place_att(str(c.get("gun_id", "m16a4")), str(c.get("kind", "laser")), str(c.get("rail", "RailLeft"))) if am3 else {}})
		"trace":                                           # (rifle8e-1123) N physics ticks of the gun's velocity + every contact (collider,
			_trace_gun(g, int(c.get("ticks", 20)))         # my shape index/name, impulse) — WHO pushes it (diagnostic only)
		"round_in_hand", "round_aim":                      # (break9d) a free round of my kind into that palm along my loading line / then where
			var ctl3: XRController3D = rig.left if str(c.get("side", "left")) == "left" else rig.right   # that controller must go to push it in
			var into: Vector3 = (g.global_basis * (g.L.load_into as Vector3)).normalized()
			var rd = Props._props.values().filter(func(q): return is_instance_valid(q) and str(q.get_meta("plug_tag", "")) == str(g.mech.gun.get("shell", "")) \
				and (q.is_picked_up() if c.op == "round_aim" else not q.is_picked_up()))
			if rd.is_empty(): _line({"ev": "mark", "name": c.op, "error": "no round"}); return
			rd.sort_custom(func(a, b): return a.global_position.distance_to(g.global_position) < b.global_position.distance_to(g.global_position))   # its own plinth's
			var r0: Node3D = rd[0]
			if c.op == "round_in_hand":
				var bx: Vector3 = into.cross(Vector3.UP).normalized(); r0.global_basis = Basis(bx, into, bx.cross(into))   # its +Y (nose) along the line
				_place({"prop": r0.prop_id, "side": str(c.get("side", "left")), "dist": 0.04})   # a round sits IN the fingers (a grip_only line grip); _line({"ev": "mark", "name": c.op, "round": r0.prop_id}); return
			var qr := Quaternion(r0.axis_world(), into)                                   # the wrist turn that lines the round up
			var off: Vector3 = qr * (ctl3.global_position - r0.nose_world())
			var lp3: Vector3 = g.load_port.global_position
			var qi := Quaternion(inv.basis.orthonormalized())
			var qrl: Quaternion = qi * qr * qi.inverse()
			_line({"ev": "mark", "name": c.op, "round": r0.prop_id, "dot": snappedf(r0.axis_world().dot(into), 0.001), "turn": [qrl.x, qrl.y, qrl.z, qrl.w],
				"pre": _v(inv * (lp3 - into * 0.06 + off)), "in": _v(inv * (lp3 + into * 0.01 + off))})
		"hover":                                           # (g7a-1115) off its hook, FROZEN 0.35 m ahead of a controller (a test then
			var ctl2: XRController3D = rig.left if str(c.get("side", "right")) == "left" else rig.right   # brings a hand to the muzzle / grip)
			var am2 = Net.world.get_node_or_null("Armory") if Net.world else null
			var hook2 = am2.sockets.get(str(g.prop_id).trim_prefix("armory_")) if am2 else null
			if hook2 and hook2.seated == g: hook2._undock(g, true)
			g.docked = false; g.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; g.freeze = true
			var hb := ctl2.global_basis.orthonormalized()
			g.global_transform = Transform3D(hb, ctl2.global_position + (-hb.z) * 0.35)
			_line({"ev": "mark", "name": "firearm_hover"})
		_:
			var out: Dictionary = g.state()
			out["grip_local"] = _v(inv * (g.global_transform * (g.grips[0].at as Vector3)))      # (g7a) where the trigger grip / the muzzle are, rig space
			out["muzzle_local"] = _v(inv * g.muzzle_world())
			out["att_grips_local"] = g.grips.filter(func(gp): return gp.has("att")).map(func(gp): return _v(inv * (g.global_transform * (gp.at as Vector3))))   # (fix9cguns) mounted foregrips
			out["grip_refusals"] = g.grip_refusals; out["ejects_by_button"] = g.ejects_by_button; out["marker_shows"] = g.marker_shows
			out["ev"] = "mark"; out["name"] = "firearm"
			out["body"] = _v(rig.body.global_position)
			out["slide_local"] = _v(inv * (g.global_transform * (g.L.slide as Vector3)))
			# (rg7a-1116, xr/rifle P2) each hand's PICKUP — the point grip_index_at measures from — to the slide/knob, and the grip it would take
			var pkd := []
			for i in 2:
				var pk = rig._pickup(i) if rig.has_method("_pickup") else null
				if pk: pkd.append({"local": _v(inv * (pk as Node3D).global_position), "to_slide": snappedf((pk as Node3D).global_position.distance_to(g.global_transform * (g.L.slide as Vector3)), 0.0001),
					"grip_i": g.grip_index_at((pk as Node3D).global_position), "to_grips": g.grips.map(func(gg): return snappedf((pk as Node3D).global_position.distance_to(g.global_transform * (gg.at as Vector3)), 0.001))})
			out["pickups"] = pkd
			# (rifle8e-1123, xr/rifle P1/P2) what each pickup's XR Tools grab area holds, its closest object and the gun's verdict —
			# "hands 0 after the take" / "took False" are told apart here (not in the area · area but refused · picked something else)
			var gad := []
			for i in (2 if bool(c.get("dbg", false)) else 0):   # (opt-in: can_pick_up counts refusals + lights markers)
				var pk2 = rig._pickup(i) if rig.has_method("_pickup") else null
				if pk2 == null: gad.append({}); continue
				var ga = pk2.get("_object_in_grab_area")
				var co = pk2.get("closest_object")
				var gin: bool = ga is Array and (ga as Array).has(g)
				gad.append({"area": (ga as Array).map(func(o): return str(o.get("prop_id")) if is_instance_valid(o) and o.get("prop_id") != null else (str(o.name) if is_instance_valid(o) else "?")) if ga is Array else [],
					"closest": (str(co.get("prop_id")) if is_instance_valid(co) and co.get("prop_id") != null else (str(co.name) if is_instance_valid(co) else "")),
					"gun_in_area": gin, "grip_for": g.grip_index_for(pk2) if g.has_method("grip_index_for") else -9,
					"grab_d": snappedf(g.grab_dist((pk2 as Node3D).global_position), 0.0001), "can": (g.can_pick_up(pk2) if gin and not g.is_picked_up() else null),
					"ctl_local": _v(inv * (rig.left if i == 0 else rig.right).global_position),
					"chand_local": _v(inv * ((rig.left if i == 0 else rig.right).find_child("CollisionHand", true, false) as Node3D).global_position) if (rig.left if i == 0 else rig.right).find_child("CollisionHand", true, false) else null,
					"block": (rig.left if i == 0 else rig.right).find_child("CollisionHand", true, false).get("last_block") if (rig.left if i == 0 else rig.right).find_child("CollisionHand", true, false) else null,
					"palm_g": _v(g.global_transform.affine_inverse() * (pk2 as Node3D).global_position), "fist_g": _v(g.global_basis.inverse() * g.hand_fist_w(pk2))})
			if bool(c.get("dbg", false)): out["grab_areas"] = gad
			out["back_local"] = _v((inv.basis * g.global_basis.z).normalized())
			out["up_local"] = _v((inv.basis * g.global_basis.y).normalized())
			var sg = g._support_grip() if g.has_method("_support_grip") else null      # (rifle6b) a long gun's fore-end grip, rig space
			if sg: out["support_local"] = _v(inv * (g.global_transform * (sg.at as Vector3)))
			for gg in g.grips: if gg.get("second_only", false): out["second_local"] = _v(inv * (g.global_transform * (gg.at as Vector3)))   # (guns8c-1121) a pistol's second-hand grip, rig space
			out["dir_local"] = _v((inv.basis * -g.global_basis.z).normalized())
			_line(_jsonable(out))

var _watch: Array = []
## (coverage-1123, Zeke 11-23: a too-heavy box held by ONE hand may TIP but must not LIFT) the LOWEST world y of a prop's
## colliders: every CollisionShape3D's shape AABB (debug mesh), its 8 corners through the shape's global transform. Exact for
## boxes; a bound for round shapes. xr/strength judges "lifted" by this leaving the floor, not by the centre height.
func _lowest_y(p: Node) -> float:
	var lo := INF
	for cs in p.find_children("*", "CollisionShape3D", true, false):
		var sh: Shape3D = (cs as CollisionShape3D).shape
		if sh == null or (cs as CollisionShape3D).disabled: continue
		var bb: AABB = sh.get_debug_mesh().get_aabb()
		var xf: Transform3D = (cs as Node3D).global_transform
		for k in 8: lo = minf(lo, (xf * bb.get_endpoint(k)).y)
	return lo if lo < INF else (p as Node3D).global_position.y

func _watched() -> Dictionary:
	var out := {}
	for id in _watch:
		var p = Props._props.get(str(id))
		if p: out[str(id)] = [_v(p.global_position), p.collision_layer, p.freeze, snappedf(p.mass, 0.0001), _v(p.global_basis.y), snappedf(float(p.get("hold_gap") if p.get("hold_gap") != null else -1.0), 0.0001), snappedf(float(p.get("strain") if p.get("strain") != null else -1.0), 0.01), p.get("phys_hold"), snappedf(_lowest_y(p), 0.0001)]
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
		"in_list": inlist, "enabled": r.enabled, "stick_click": rig.input_state(0).get("stick_click", false),
		"stick_gate": r.get("stick_gate")}   # (VR-251) +1 maxed forward / −1 maxed back / 0 — the arm-swing gate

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
			var dg := {}
			for hp in get_tree().get_nodes_in_group("hand_presser"):
				if str(hp.get_meta("side", "")) == "right_hand":
					var sg: Array = hp.get_segment(); var fbn = hp.get("finger_box")
					dg = {"seg_end_above_top": snappedf((sg[1] as Vector3).y - top.y - float(hp.radius), 0.001),
						"reach": snappedf(float(fbn.reach), 0.001) if fbn else -9.0,
						"knuckle": str(fbn.knuckle) if fbn else "", "tip_palm": str(fbn.cur.get("tip")) if fbn else ""}
			var lw = best.get("last_who")
			dg["who"] = (str(lw.get_meta("side", lw.name)) + ":" + str(lw.get_path())) if lw and is_instance_valid(lw) else ("prop:" + str(best.prop_presser) if best.prop_presser else "none")
			if lw and is_instance_valid(lw) and lw.has_method("get_segment"):
				var s2: Array = lw.get_segment()
				dg["who_seg"] = [snappedf((s2[0] as Vector3).y - top.y, 0.001), snappedf((s2[1] as Vector3).y - top.y, 0.001), snappedf(float(lw.radius), 0.001)]
			_line({"ev": "mark", "name": "btn_fired", "tip_above_top": snappedf(tip.y - top.y, 0.001), "diag": dg}))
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

## (fix6alive-1115) all climbing holds near a point — xr/mantle plans a hand-over-hand route within real arm reach
func _holds(c: Dictionary) -> void:
	var a: Array = c.get("near", [0, 0, 0]); var near := Vector3(a[0], a[1], a[2])
	var rad: float = float(c.get("radius", 3.0))
	var out := []
	for n in get_tree().root.find_children("*", "StaticBody3D", true, false):
		if n is XRToolsClimbable and (n as Node3D).global_position.distance_to(near) <= rad: out.append(_v((n as Node3D).global_position))
	_line({"ev": "mark", "name": "holds", "at": out, "r": 0.07})

## (fingercol-1114, DK-48) each hand's folding finger box: [on (collides), fold (eased index curl), blocked (waiting for clear space)]
## (grabrule-1114) each hand's ONE grab state: [held, solved grip] (rig_xr.grab_held / grab_solved)
func _grab() -> Array:
	if not rig.has_method("grab_held"): return []
	return [[rig.grab_held(0), snappedf(rig.grab_solved(0), 0.001)], [rig.grab_held(1), snappedf(rig.grab_solved(1), 0.001)]]

## (body6a-1114) each hand's grip friction + support + push cap: [[friction, support, max_push_force], …]
func _hfric() -> Array:
	if rig.get("hand_friction") == null: return []
	var out := []
	for i in 2:
		var ch = (rig.left if i == 0 else rig.right).get_node_or_null("CollisionHand")
		out.append([snappedf(float(rig.hand_friction[i]), 0.001), snappedf(float(rig.hand_support[i]), 0.001), snappedf(float(ch.get("max_push_force")) if ch else -1.0, 0.1)])
	return out

func _fbox() -> Array:
	var o := []
	for fb in rig.get("_finger_boxes") if rig.get("_finger_boxes") != null else []:
		# [fingers solid (slab OR fitted phalanx boxes — FingerBox.fingers_on, solid9b), fold, blocked, fitted boxes on]
		o.append([fb.fingers_on(), snappedf(fb.fold, 0.01), fb.blocked, fb.fit_on_count()] if is_instance_valid(fb) and fb.shape_node else null)
	return o

## (fix6alive-1115) the physics climb's own counters — why a grip let go (snaps = torn > SNAP_DISTANCE, gave_out = endurance)
func _climbphys() -> Dictionary:
	for n in rig.find_children("*", "XRToolsMovementClimb", true, false):
		if n.get("phys_active") == null: return {}
		var sw: Dictionary = n.get("swing") if n.get("swing") != null else {}
		var bar = sw.get("bar")
		return {"phys": n.phys_active, "snaps": n.snaps, "gave_out": n.gave_out, "arm_pull": snappedf(n.arm_pull, 0.001),
			"foot": n.foot, "foot_hit": n.get("foot_hit"), "support": n.hand_support, "kg": n.hand_kg, "dangling": n.dangling,
			# (swing9) the bar swing: on, θ / ω / amplitude, the bar (its position), catches, the last release velocity, drawn palms
			"swing": {"on": n.get("swinging") == true, "theta": snappedf(float(sw.get("theta", 0.0)), 0.0001), "omega": snappedf(float(sw.get("omega", 0.0)), 0.0001),
				"amp": snappedf(float(sw.get("amp", 0.0)), 0.0001), "r": snappedf(float(sw.get("r", 0.0)), 0.001),
				"bar": _v((bar as Node3D).global_position) if bar != null and is_instance_valid(bar) else [],
				"catches": int(n.get("catches") if n.get("catches") != null else 0), "release_v": _v(n.get("release_v") if n.get("release_v") != null else Vector3.ZERO),
				"held": [_held_name(0), _held_name(1)], "drawn": [_v(rig._palm_pose(0).origin), _v(rig._palm_pose(1).origin)]}}
	return {}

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

## (swing9) the name of what hand i holds ("" = nothing)
func _held_name(i: int) -> String:
	var pk = (rig.left if i == 0 else rig.right).find_child("FunctionPickup", true, false)
	return str((pk.picked_up_object as Node).name) if pk and is_instance_valid(pk.picked_up_object) else ""

## (swing9) every swing bar near a point
func _swingbars(c: Dictionary) -> void:
	var a: Array = c.get("near", [0, 0, 0]); var near := Vector3(a[0], a[1], a[2])
	var rad: float = float(c.get("radius", 60.0))
	var out := []
	for b in get_tree().get_nodes_in_group("swing_bar"):
		var bn := b as Node3D
		if bn.global_position.distance_to(near) > rad: continue
		out.append({"at": _v(bn.global_position), "axis": _v((bn.global_basis * (bn.get_meta("bar_axis") as Vector3)).normalized()),
			"half": float(bn.get_meta("bar_half", 1.0)), "name": str(bn.name)})
	_line({"ev": "mark", "name": "swingbars", "bars": out})

## (swing9) hang from the nearest SWING bar: head 0.5 m straight under it (a straight-arm hang), both hands grab it (same frame)
func _barhang(c: Dictionary) -> void:
	var a: Array = c.get("near", [0, 0, 0]); var near := Vector3(a[0], a[1], a[2])
	var best: Node3D = null; var bd := INF
	for b in get_tree().get_nodes_in_group("swing_bar"):
		var d: float = (b as Node3D).global_position.distance_to(near)
		if d < bd: bd = d; best = b
	if best == null: _line({"ev": "mark", "name": "barhang", "error": "none"}); return
	var ax: Vector3 = (best.global_basis * (best.get_meta("bar_axis") as Vector3)).normalized()
	var h: Vector3 = best.global_position + ax * clampf((near - best.global_position).dot(ax), -0.5, 0.5)
	var cam: Vector3 = rig.camera.global_position
	var want := h + Vector3.DOWN * 0.5
	rig.body.teleport(Transform3D(rig.body.global_basis, rig.body.global_position + (want - cam)))
	await get_tree().physics_frame
	for side in [rig.left, rig.right]:
		var pk = side.find_child("FunctionPickup", true, false)
		if pk:
			if not pk._object_in_grab_area.has(best): pk._object_in_grab_area.append(best)
			pk._pick_up_object(best)
	_line({"ev": "mark", "name": "barhang", "at": _v(h), "bar": str(best.name)})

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
		"focus": str(fo.name) if fo else "", "laser_on_menu": rig.pointer.last_target == mp.get_node("StaticBody3D"), "panel": _v(mp.global_position)}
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

## (xrfix-1104) THE META RENDER REGION on the sim: godotopenxrvendors' XR_META_recommended_layer_resolution calls
## OpenXRAPI.set_render_region(Rect2i(0, 0, recommended)) every frame on Meta's runtime (Monado has no such extension). The
## same call from here = the tower's condition: a region in swapchain pixels. on=false clears it.
func _render_region(c: Dictionary) -> void:
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	var sz: Vector2 = xr.get_render_target_size() if xr else Vector2.ZERO
	OpenXRAPIExtension.new().set_render_region(Rect2i(Vector2i.ZERO, Vector2i(sz)) if c.get("on", true) else Rect2i())
	_line({"ev": "mark", "name": "render_region", "on": c.get("on", true), "size": [sz.x, sz.y]})

func _render_state(_c: Dictionary) -> void:
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	var vp := get_viewport()
	var m = Net.world.get_node_or_null("Mirror") if Net.world else null
	var mir := {}
	if m:
		mir = {"far": [m._cam.far, m._cam_r.far], "cull": [m._cam.cull_mask, m._cam_r.cull_mask], "msaa": [m._vp.msaa_3d, m._vp_r.msaa_3d],
			"atlas": [m._vp.positional_shadow_atlas_size, m._vp_r.positional_shadow_atlas_size], "mode": m.mode, "quality": m._quality,
			"updating": [m._vp.render_target_update_mode == SubViewport.UPDATE_ALWAYS, m._vp_r.render_target_update_mode == SubViewport.UPDATE_ALWAYS]}
	var city: Node = Net.world.get_node_or_null("City") if Net.world else null
	var lay := {}
	if city:
		for n in city.find_children("*", "VisualInstance3D", true, false).slice(0, 4000):
			var k := str((n as VisualInstance3D).layers); lay[k] = int(lay.get(k, 0)) + 1
	var gov := get_tree().root.find_child("QualityGovernor", true, false)
	_line({"ev": "mark", "name": "render_state", "scale_3d": vp.scaling_3d_scale, "use_xr": vp.use_xr,
		"multiplier": xr.render_target_size_multiplier if xr else 0.0, "target": [xr.get_render_target_size().x, xr.get_render_target_size().y] if xr else [],
		"vrs_mode": vp.vrs_mode, "foveation_level": xr.foveation_level if xr else -1, "foveation": Settings.get_value("graphics", "foveation"),
		"vrs_map": [vp.get_meta("vrs_map").get_width(), vp.get_meta("vrs_map").get_height(), vp.get_meta("vrs_map").get_layers()] if vp.has_meta("vrs_map") and vp.vrs_mode == Viewport.VRS_TEXTURE else [],
		"render_scale": Settings.get_value("graphics", "render_scale"), "mirror": mir, "city_layers": lay,
		"gov": {"scale": gov.scale, "rung": gov.rung, "locked": gov.get("scale_locked"), "log": gov.log} if gov else {}})

func _gov_down(c: Dictionary) -> void:
	var gov := get_tree().root.find_child("QualityGovernor", true, false)
	if gov == null: _line({"ev": "mark", "name": "gov_down", "error": "no governor"}); return
	for k in int(c.get("n", 1)):
		gov._down(1.0); gov._last_change = -100.0
		for f in 30: await get_tree().process_frame
	_line({"ev": "mark", "name": "gov_down", "scale": gov.scale, "rung": gov.rung, "scale_3d": get_viewport().scaling_3d_scale})

## (stage-1105) the roof stage up with a song on deck A (xr/renderbudget's lumen_tower_roof vantage: the worst case — the show,
## the video wall and the ambilight running)
func _stage(c: Dictionary) -> void:
	if not Net.stage_on: Net.do_action("stage_on")
	for i in 120:
		await get_tree().process_frame
		if get_tree().get_first_node_in_group("stage_mixer"): break
	var song := str(c.get("song", "be_my_one"))
	DJ.mixer_cmd({"deck": 0, "do": "load", "song": song}); DJ.mixer_cmd({"deck": 0, "do": "play"}); DJ.mixer_cmd({"xfade": -1.0})
	_line({"ev": "mark", "name": "stage", "on": Net.stage_on, "mixer": get_tree().get_first_node_in_group("stage_mixer") != null})

## (water-1105) swimming: the provider's state + the water here
func _swim() -> Dictionary:
	var sw = rig.get("swim")
	if sw == null: return {}
	var m = sw.swim
	return {"active": m.active, "dive": snappedf(m.dive, 0.001), "surf": snappedf(float(m.info.get("surf", NAN)), 0.001) if not m.info.is_empty() else null,
		"strokes": sw.strokes, "thrust": _v(m.last_thrust), "swim_v": _v(m.swim_v), "wade": snappedf(m.wade, 0.01),
		"underwater": (_the_river().underwater if _the_river() else false)}

func _the_river():
	var city = get_tree().root.find_child("City", true, false)
	var big = city.get("big") if city else null
	return big.get("river") if big else null

func _river_mark() -> void:
	var rv = _the_river()
	if rv == null: _line({"ev": "mark", "name": "river", "ok": false}); return
	_line({"ev": "mark", "name": "river", "ok": true, "chan": _v(rv.to_global(Vector3(-120.0, rv.water_y, 0.0))), "surf": snappedf(rv.surface_y(), 0.001),
		"bank_dir": _v(-rv.global_basis.z), "flow_dir": _v(rv.global_basis.x), "half_z": rv.half_z, "bed_chan": snappedf(rv.bed_y_at(rv.to_global(Vector3(-120, 0, 0))), 0.001),
		"bank_edge": _v(rv.to_global(Vector3(-120.0, rv.edge_y, -rv.half_z)))})

## (b2gate-1106, Zeke 11-06 deploy 1: "I fell through the elevator floor when I pressed R") MY VR BODY in the tower's express
## car: put me in it, press a car button (its real press — the same Lift.press a fingertip makes), and track EVERY physics tick
## (a node at priority 1000: after the car, −50, and my PlayerBody have both stepped) where my feet are against the car floor
var _el_trk: Node = null
func _elev(c: Dictionary) -> void:
	var tw = get_tree().get_first_node_in_group("lumen_tower")
	if tw == null or tw.elevator == null: _line({"ev": "mark", "name": "elevator", "error": "no Lumen Tower"}); return
	var el = tw.elevator
	if c.has("go"):
		var spots := {"car": Vector3(el.CX + 0.4, el.car_y, 0.3), "lobby": Vector3(5.0, tw.LOBBY_Y, 0.0), "roof": tw.ROOF_ARRIVE + Vector3(-1.5, 0, 0)}
		var to: Vector3 = tw.to_global(spots.get(str(c.go), spots["lobby"]))
		# facing the doors (−X, tower-local): Basis(UP, r + π/2)·(0,0,−1) = rot(r)·(−1,0,0). (prewarm5a-1114: was r − π/2 = +X —
		# EL6's walk-out went INTO the back wall, car-local x 10.65 → 11.92, so it never reached the landing)
		var yaw: float = float(c.get("yaw", tw.global_rotation.y + PI * 0.5))
		rig.body.teleport(Transform3D(Basis(Vector3.UP, yaw), to + Vector3(0, 0.02, 0)))
	if c.has("press"):
		var b = el.buttons.get(str(c.press))
		if b == null: _line({"ev": "mark", "name": "elevator", "error": "no button " + str(c.press)}); return
		b.desktop_press()
	if c.has("walk"):                                 # (DK-138) {"walk": true} = start the walk-out tracker at the current stop
		if _el_trk == null:
			_el_trk = load("res://scripts/xr_elev_track.gd").new(); _el_trk.process_physics_priority = 1000; add_child(_el_trk)
		if c.walk: _el_trk.walk_start(rig, el, tw, el.floor_y_global())
		else: _el_trk.walk = false
	if c.get("track", false):
		if _el_trk == null:
			_el_trk = load("res://scripts/xr_elev_track.gd").new(); _el_trk.process_physics_priority = 1000; add_child(_el_trk)
		_el_trk.start(rig, el, tw)
	var d: Dictionary = el.describe()
	_line({"ev": "mark", "name": "elevator", "car_y": d.car_y, "car_g": snappedf(el.floor_y_global(), 0.001), "moving": bool(Lift.state.moving),
		"floor": int(Lift.state.floor), "door": str(Lift.describe().get("door", "")), "ys": d.ys, "ride_s": d.ride_s,
		"roof_g": snappedf(tw.to_global(Vector3(0, tw.ROOF_Y, 0)).y, 0.001), "feet": _v(rig.body.global_position),
		"car_local": _v(el.to_local(rig.body.global_position)), "track": _el_trk.report() if _el_trk else {},
		"walk": _el_trk.walk_report() if _el_trk else {}})

## (textui-1109) the rig's notice is a HintText now (was a Label3D): its text = what was asked, "" when hidden
static func _notice_text(r) -> String:
	var n = r.get("_notice") if r else null
	if n == null or not is_instance_valid(n) or not n.visible: return ""
	if n is Label3D: return (n as Label3D).text
	var t = n.get("raw_text")
	return str(t) if t != null else ""



# ---------------------------------------------------------------- (warmlane-1111) WARM LANE reset
## The harness boots ONE game per lane and runs XR suites back to back (VR_WARM=1, xrlib). Right after the first boot is warm
## it sends reset_base (the clean state = what a cold xr_up.sh boot gives); between suites it sends reset. reset undoes what
## suites do through this probe and the rig (held items, menus, settings, prop poses/mass/gravity, my body's place, the day
## phase, probe toggles) and REPORTS anything it can't (a new world node, a broken prop, a calibration running, a test-sized
## avatar): the harness then throws the game away and boots a fresh one. Test-only: this node exists only under IRIS_XR_PROBE.
var _base := {}

func _cfg_dump() -> Dictionary:
	var o := {}
	var cf: ConfigFile = Settings._cfg
	for sec in cf.get_sections():
		for k in cf.get_section_keys(sec): o[sec + "/" + k] = cf.get_value(sec, k)
	return o

func _kids(n: Node) -> Array:
	var o := []
	if n == null or not is_instance_valid(n): return o
	for ch in n.get_children(): o.append(ch.get_instance_id())
	return o

func _scene_parents() -> Array:
	var o := [get_tree().root, get_tree().current_scene]
	if Net.world: o.append(Net.world)
	if rig and rig.get_parent(): o.append(rig.get_parent())
	return o

func _reset_base() -> void:
	var props := {}
	for id in Props._props:
		var p = Props._props[id]
		if is_instance_valid(p): props[id] = {"mass": p.mass, "gs": p.gravity_scale, "freeze": p.freeze}
	var kids := {}
	for n in _scene_parents(): if n: kids[n.get_instance_id()] = _kids(n)
	_base = {"cfg": _cfg_dump(), "body": rig.body.global_transform if rig.get("body") else rig.global_transform,
		"phase": Net.world.daynight.phase if Net.world and Net.world.get("daynight") else null, "props": props, "kids": kids,
		"every": every, "oob": Props.oob_on, "ws": XRServer.world_scale}
	_line({"ev": "mark", "name": "reset_base", "props": props.size(), "keys": _base.cfg.size()})

func _reset(_c: Dictionary) -> void:
	var dirty := []
	if _base.is_empty():
		_line({"ev": "mark", "name": "reset", "ok": false, "dirty": ["no reset_base"]}); return
	# 1) hands empty, panels shut, probe toggles off
	for ctl in [rig.left, rig.right]:
		var pk = ctl.find_child("FunctionPickup", true, false)
		if pk and is_instance_valid(pk.picked_up_object): pk.drop_object()
	if rig.has_method("set_menu"): rig.set_menu(false)
	var wm = rig.get("wrist_menu")
	if wm and wm.get("expanded") == true and wm.has_method("_toggle_expanded"): wm._toggle_expanded()
	every = int(_base.every); _watch = []; _watch_contacts = false; _slow_ms = 0; _trk = {}; _ride = {}
	if _raft and is_instance_valid(_raft): _raft.queue_free()
	_raft = null
	if _test_kiosk and is_instance_valid(_test_kiosk): _test_kiosk.queue_free()
	_test_kiosk = null
	Props.oob_on = bool(_base.oob)
	if rig.get("fbt") and rig.fbt.get("test_poses") != null: rig.fbt.test_poses = null
	if rig.get("headset"): rig.headset.jump_detect = false
	if rig.get("mocap") and rig.mocap.recording: rig.mocap.stop()
	if rig.get("cal_busy") == true: dirty.append("calibration running")
	var AB = load("res://scripts/avatar_body.gd")
	if AB.get("size_test") is Dictionary and not (AB.size_test as Dictionary).is_empty(): dirty.append("avatar_size test active")
	# 2) settings back to the baseline (set_value applies + emits like the menu would; keys added since → their default)
	var now := _cfg_dump(); var base: Dictionary = _base.cfg
	for sk in base:
		if not now.has(sk) or now[sk] != base[sk]:
			var a: PackedStringArray = sk.split("/", true, 1); Settings.set_value(a[0], a[1], base[sk])
	for sk in now:
		if not base.has(sk):
			var a: PackedStringArray = sk.split("/", true, 1)
			var d = Settings.DEFAULTS.get(a[0], {}).get(a[1])
			if d != null: Settings.set_value(a[0], a[1], d)
			else: Settings._cfg.erase_section_key(a[0], a[1])
	Settings._overridden.clear()
	# 3) props home, whole, at their baseline mass / gravity
	var bp: Dictionary = _base.props
	for id in Props._props:
		var p = Props._props[id]
		if not is_instance_valid(p): continue
		if not bp.has(id): dirty.append("new prop " + str(id)); continue
		if p.get_meta("broken", false): dirty.append("broken " + str(id)); continue
		if not p.has_meta("home"): continue
		p.mass = bp[id].mass; p.gravity_scale = bp[id].gs
		var h: Transform3D = p.get_meta("home")
		if p.has_method("net_reset"): p.net_reset(h)
		p.global_transform = h; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
		Props.snap(p)
	for id in bp: if not Props._props.has(id): dirty.append("prop gone " + str(id))
	# 4) me back at spawn, still; the day where the baseline had it
	if rig.get("body") and rig.body.has_method("teleport"):
		rig.body.teleport(_base.body); rig.body.velocity = Vector3.ZERO
	if _base.phase != null and Net.world and Net.world.get("daynight"): Net.world.daynight.set_phase(float(_base.phase))
	# 5) nodes a suite added to the world (test props, ledges, kiosks, stages …) — can't know how to undo them ⇒ dirty
	await get_tree().physics_frame
	await get_tree().physics_frame
	var bk: Dictionary = _base.kids
	for n in _scene_parents():
		if n == null or not bk.has(n.get_instance_id()): continue
		var was: Array = bk[n.get_instance_id()]
		for ch in n.get_children():
			if ch.is_queued_for_deletion() or ch == self: continue
			if not was.has(ch.get_instance_id()): dirty.append("new node " + str(n.name) + "/" + str(ch.name))
	# 6) the checks the lane trusts: hands empty, menu shut, at spawn, settings equal
	for h in _held_ids(): if h != "" and h != "NOPICKUP": dirty.append("still holding " + h)
	if rig.get("menu_panel") and rig.menu_panel.visible: dirty.append("menu open")
	if rig.get("body") and rig.body.global_position.distance_to((_base.body as Transform3D).origin) > 0.3: dirty.append("not at spawn")
	var after := _cfg_dump()
	for sk in base: if not after.has(sk) or after[sk] != base[sk]: dirty.append("setting " + sk)
	if absf(XRServer.world_scale - float(_base.ws)) > 0.0001: dirty.append("world_scale")
	_line({"ev": "mark", "name": "reset", "ok": dirty.is_empty(), "dirty": dirty})

## (d7a-body-1115) the avatar mapping's numbers, short: per hand the torso/head weights + the warp (m), the hand-to-hand weight
func _remap_summary(rig) -> Dictionary:
	var ob = rig.get("own_body") if rig else null
	if ob == null or not is_instance_valid(ob): return {}
	var ri = ob.get("remap_info")
	if not (ri is Dictionary) or (ri as Dictionary).is_empty(): return {"on": false}
	return {"on": true, "w_torso": ri["w_torso"], "w_head": ri["w_head"], "w_hh": ri["w_hh"], "warp": ri["warp"], "warp_want": ri.get("warp_want", []),
		"hold_w": ri.get("hold_w", []), "s": ri.get("s", 1.0), "pts": ri["pts"]}

## (rifle8e-1123) diagnostic: for `ticks` physics ticks, one mark per tick with the gun's velocity and its contacts (Jolt's own pairs)
func _trace_gun(g, ticks: int) -> void:
	var cm: bool = g.contact_monitor; var mr: int = g.max_contacts_reported
	g.contact_monitor = true; g.max_contacts_reported = 16
	for k in ticks:
		await get_tree().physics_frame
		if not is_instance_valid(g): return
		var st: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(g.get_rid())
		var cs := []
		if st:
			for i in st.get_contact_count():
				var o = st.get_contact_collider_object(i)
				var own: Object = g.shape_owner_get_owner(g.shape_find_owner(st.get_contact_local_shape(i)))
				cs.append([str(o.get("prop_id")) if o and o.get("prop_id") != null else (str(o.get_parent().name) + "/" + str(o.name) if o else "?"),
					str(own.name) if own else "?", _v(st.get_contact_impulse(i)), snappedf(st.get_contact_local_position(i).distance_to(st.get_contact_collider_position(i)), 0.0001)])
		var ch = rig.right.find_child("CollisionHand", true, false) if rig.right else null
		_line({"ev": "mark", "name": "gun_trace", "f": Engine.get_physics_frames(), "v": _v(g.linear_velocity), "w": _v(g.angular_velocity), "c": cs,
			"hand_v": _v(ch.get("hand_velocity")) if ch and ch.get("hand_velocity") is Vector3 and (ch.get("hand_velocity") as Vector3).is_finite() else null,
			"body": _v(rig.body.global_position), "ctl": _v(rig.right.global_position)})
	g.contact_monitor = cm; g.max_contacts_reported = mr

## (fix8e-1123, DK-8E — xr/ammocellmp M0 "the right hand holds armory_laser_pistol — ['', '']") a take puts the grip wherever the test's
## controller is — and a test controller can sit THROUGH a wall (ammocellmp stood me at the FUTURE rack with my right hand 18 cm right of
## a gun hung 4 cm off the armory's east wall: the palm 1 cm OUTSIDE the room). The game then rightly refuses the grab (prop.grip_index_for:
## guns8d "never through a wall" — every grip's palm→grip line hit Armory/Racks' wall box), which reads as a mysterious empty hand. The
## take reports the WORLD collider between my head and that palm ("" = in the open); a suite asserts its setup on it (xr_ammocellmp M0s).
func palm_blocker(palm: Vector3) -> String:
	if rig == null or rig.camera == null or not rig.is_inside_tree(): return ""
	var q := PhysicsRayQueryParameters3D.create(rig.camera.global_position, palm, Layers.WORLD)
	var hit: Dictionary = rig.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty(): return ""
	var co = hit.get("collider")
	var who := (_sh_path(co) if co is Node else "?")
	print("[xr_probe] ⚠ take: the palm is BEHIND world geometry (%s) — a grab there is refused (guns8d: never through a wall)" % who)
	return who
func _sh_path(n: Node) -> String:
	var s := str(n.get_path()); var k := s.find("/World/")
	return s.substr(k + 7) if k >= 0 else s

## (rifle8e-1123) a test "take" TELEPORTS a pickable's grip into a palm, so the hand's collider starts INSIDE it — a real hand never does
## (it reaches from outside and stops at the surface). Give that hand the game's own release grace (prop._except_hand, as let_go does)
## until it holds the thing; lifted after 2.5 s unless it does (pickup/drop own the exception from then on). EVERY op that teleports
## something into a hand calls this — guard: harness unit/rifle8e_unit.gd T2 (the source lint).
func _take_grace(g, pk) -> void:
	var hnd: Node = pk.get_parent() if pk else null
	if hnd == null or g == null or not g.has_method("_except_hand"): return
	g._except_hand(hnd, true)
	get_tree().create_timer(2.5).timeout.connect(func(): if is_instance_valid(g) and is_instance_valid(hnd) and not g._held_by_hand(hnd): g._except_hand(hnd, false))

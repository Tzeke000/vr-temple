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
	_n += 1
	if _n % every != 0 or rig == null: return
	var d := {"ev": "state", "frame": Engine.get_physics_frames(), "fps": Engine.get_frames_per_second(),
		"origin": _v(rig.global_position), "yaw": snappedf(rig.global_rotation.y, 0.0001),
		"head": _v(rig.camera.global_position), "head_fwd": _v(-rig.camera.global_basis.z),
		"body": {"pos": _v(rig.body.global_position), "on_ground": rig.body.on_ground, "enabled": rig.body.enabled,
			"vel": _v(rig.body.velocity), "ground_ctl": [rig.body.ground_control_velocity.x, rig.body.ground_control_velocity.y]},
		"move": rig.move.enabled, "turn": rig.turn.enabled, "teleport": rig.teleport.enabled if rig.teleport else null,
		"palm_from_grip": rig._palm_from_grip, "menu": rig.menu_panel.visible, "wrist": _wrist(),
		"vignette_layers": rig.vignette.get_node("Mesh").layers, "cam_cull": rig.camera.cull_mask, "ptt": rig.ptt_down, "fbt": _fbt()}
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
		var row := {"eye": _v(ib._eye.global_position), "net_head": _v(ir._head.global_position)}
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
		for bn in ["Hips", "LeftFoot", "RightFoot", "LeftLowerLeg", "RightLowerLeg"]:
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
			"origin": rig.global_position = Vector3(c.pos[0], c.pos[1], c.pos[2]); _line({"ev": "ack", "cmd": ln})
			"mark": _line({"ev": "mark", "name": c.get("name", "")})
			"fbt":                                       # {"cmd":"fbt","poses":{role:[x,y,z]}} origin-local fake trackers ({} = off)
				var tp := {}
				for r in c.get("poses", {}): var a: Array = c.poses[r]; tp[r] = Transform3D(Basis(), Vector3(a[0], a[1], a[2]))
				rig.fbt.test_poses = tp if not tp.is_empty() else null
				if c.get("calibrate", false): rig.fbt.calibrate()
				_line({"ev": "ack", "cmd": "fbt"})
			"get": _line({"ev": "mark", "name": "get", "value": Settings.get_value(c.section, c.key)})
			"quit": get_tree().quit()
			"shot": _shot(c)
			"iris": _iris(c)
			"phase":                                     # day/night for stills: {"cmd":"phase","value":0.2|0.74}
				if Net.world and Net.world.daynight: Net.world.daynight.set_phase(float(c.value))
				_line({"ev": "ack", "cmd": "phase"})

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
	_line({"ev": "ack", "cmd": "iris"})

## {"cmd":"shot","path":"/tmp/x.png","at":[dx,dy,dz],"look":[dx,dy,dz],"size":[w,h]} — an OUTSIDE camera (not the
## headset) relative to my origin + yaw, sees my own avatar's full mesh (mirror layer 2), saves a PNG, acks "shot"
func _shot(c: Dictionary) -> void:
	var sz: Array = c.get("size", [640, 720])
	var vp := SubViewport.new(); vp.size = Vector2i(int(sz[0]), int(sz[1])); vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	add_child(vp)
	var cam := Camera3D.new(); cam.cull_mask = 0xFFFFF & ~8; cam.fov = float(c.get("fov", 45.0)); vp.add_child(cam)
	var b := Basis(Vector3.UP, rig.global_rotation.y)
	var at: Array = c.get("at", [0, 1.3, -1.8]); var lk: Array = c.get("look", [0, 1.2, 0])
	var o: Vector3 = rig.camera.global_position * Vector3(1, 0, 1) + Vector3(0, rig.global_position.y, 0)
	cam.global_position = o + b * Vector3(at[0], at[1], at[2])
	cam.look_at(o + b * Vector3(lk[0], lk[1], lk[2]), Vector3.UP)
	for i in 3: await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png(str(c.path))
	vp.queue_free()
	_line({"ev": "mark", "name": "shot", "path": str(c.path)})

## the quick wrist menu: shown + every button's world position + the panel's facing + the right fingertip
func _wrist() -> Dictionary:
	var wm = rig.get("wrist_menu")
	if wm == null: return {}
	var bt := {}
	for b in wm._buttons: bt[b.id] = _v(wm.panel.to_global(Vector3(b.pos.x, b.pos.y, 0.0)))
	var tip = wm._tip()
	return {"shown": wm.shown, "buttons": bt, "normal": _v(wm.panel.global_basis.z.normalized()),
		"tip": _v(tip) if tip != null else null, "x_t": snappedf(wm._x_t, 0.01)}

## full-body tracking: live roles + where MY avatar's hips/feet/knees actually are (bone world positions) + a PosePack
## round trip of the FBT block (what everyone else would receive)
func _fbt() -> Dictionary:
	var f = rig.get("fbt")
	if f == null: return {}
	var out := {"live": f.live, "targets": {}}
	for k in f.targets:
		var v = f.targets[k]
		out.targets[k] = _v(v.origin if v is Transform3D else v)
	out.merge(_snap.get("legs", {}))                  # post-IK bone positions (skeleton_updated hook)
	var p: Dictionary = rig.get_pose()
	var u := PosePack.unpack(PosePack.pack(p.head, p.left, p.right, 1.0, Vector4(0.1, 0.2, 0.3, 0.4), p.fbt))
	var rt := {"ok": u[0]}
	if u[0]:
		for k in u[6]:
			var v = u[6][k]
			if v is Transform3D or v is Vector3: rt[k] = _v(v.origin if v is Transform3D else v)
	out["roundtrip"] = rt
	return out

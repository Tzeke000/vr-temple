extends Node
## HEADLESS XR HOST (xrhost-1126, Zeke 11-26: "most of it should just be math"). TEST-ONLY: exists when IRIS_XR_FAKE=1 AND the
## XR probe is on (IRIS_XR_PROBE) AND this is not an exported build. It stands in for Monado + OpenXR: it listens on the port
## xr/remote.py already streams to (the 376-byte r_remote_data packet), and publishes what Godot's OpenXR module would publish
## for that packet — the "head" tracker's "default" pose and the "left_hand"/"right_hand" XRControllerTrackers' poses and
## action values — so rig_xr.gd, XR Tools and xr_probe.gd run unchanged. What it reproduces, each from its source:
##  · poses: Monado remote r_device_get_tracked_pose — aim == grip == the packet pose; REMOTE_AIM_OFS aim = grip ∘ (rotX(deg),
##    rotX(deg)·(±x,y,z)) (x mirrored for the right hand); the palm only without no_palm; an inactive controller ⇒ every pose
##    invalid and every input 0/false; angular velocity arrives in controller space and is rotated into tracking space
##  · inputs: the profile's bindings in res://openxr_action_map.tres (action → input path), the remote field behind each input
##    path (Monado's patched r_device inputs), a [0,1] float → bool above 0.7 (Monado oxr_input_transform.c), several bindings of
##    one action combine (bool OR, float/vec2 the largest magnitude: OpenXR 1.0 §11.5.1)
##  · cadence: poses and inputs change once per process frame, frames paced at XR_FPS (default 72, the null compositor's rate),
##    physics ticks = XR_FPS (xr_session._match_refresh), ≤ 3 steps per frame;
##    XR_DRAW_FPS=12 draws like the simulated headset (3 physics steps per drawn frame, game time ≈ 0.5× wall) for cadence checks
const PORT := 4242
const PKT := 376
const HDR := "mndrmt3"
const BOOLS := ["hand_tracking_active", "active", "system_click", "system_touch", "a_click", "a_touch", "b_click", "b_touch",
	"trigger_click", "trigger_touch", "thumbstick_click", "thumbstick_touch", "trackpad_touch"]
## the remote field behind each input path (left/right differ on Touch: X/Y/menu vs A/B/system)
const TOUCH_IN := {"x/click": "a_click", "x/touch": "a_touch", "y/click": "b_click", "y/touch": "b_touch", "menu/click": "system_click",
	"a/click": "a_click", "a/touch": "a_touch", "b/click": "b_click", "b/touch": "b_touch", "system/click": "system_click",
	"squeeze/value": "squeeze", "trigger/touch": "trigger_touch", "trigger/value": "trigger", "thumbstick/click": "thumbstick_click",
	"thumbstick/touch": "thumbstick_touch", "thumbstick": "stick", "thumbrest/touch": "trackpad_touch"}
const INDEX_IN := {"system/click": "system_click", "system/touch": "system_touch", "a/click": "a_click", "a/touch": "a_touch",
	"b/click": "b_click", "b/touch": "b_touch", "squeeze/value": "squeeze", "squeeze/force": "force", "trigger/click": "trigger_click",
	"trigger/value": "trigger", "trigger/touch": "trigger_touch", "thumbstick": "stick", "thumbstick/click": "thumbstick_click",
	"thumbstick/touch": "thumbstick_touch", "trackpad": "pad", "trackpad/force": "pad_force", "trackpad/touch": "trackpad_touch"}
const PROFILES := {"touch": "/interaction_profiles/oculus/touch_controller", "touch_plus": "/interaction_profiles/meta/touch_plus_controller",
	"index": "/interaction_profiles/valve/index_controller"}
const POSE_NAME := {"default_pose": "default", "aim_pose": "aim", "grip_pose": "grip"}   ## Godot's names (palm_pose stays)

var kind := "touch"
var no_palm := true
var aim_in_grip := [Transform3D(), Transform3D()]
var has_aim_ofs := false
var head: XRPositionalTracker
var hands: Array[XRControllerTracker] = []
var bind: Array = [{}, {}]          ## per hand: action → [type, [remote field, …]]
var poses: Array = [[], []]         ## per hand: Godot pose names the profile binds (aim / grip / palm_pose / default)
var srv := TCPServer.new()
var peer: StreamPeerTCP
var buf := PackedByteArray()
var pkt := PackedByteArray()        ## the newest whole packet
var packets := 0

func _init() -> void:
	name = "XrFakeFeed"
	process_priority = -1000          # before every other _process: OpenXR updates poses before the frame's scripts
	kind = OS.get_environment("XR_CTRL") if OS.get_environment("XR_CTRL") in PROFILES else "touch"
	no_palm = OS.get_environment("XR_NO_PALM") != "0"
	var ao := OS.get_environment("XR_AIM_OFS").split(",")
	has_aim_ofs = ao.size() == 4
	if has_aim_ofs:
		for i in 2:
			var b := Basis(Vector3.RIGHT, deg_to_rad(float(ao[3])))
			aim_in_grip[i] = Transform3D(b, b * Vector3(float(ao[0]) * (1.0 if i == 0 else -1.0), float(ao[1]), float(ao[2])))
	var fps := int(OS.get_environment("XR_FPS")) if OS.get_environment("XR_FPS") != "" else 72
	Engine.physics_ticks_per_second = fps
	Engine.max_physics_steps_per_frame = 3
	Engine.max_fps = int(OS.get_environment("XR_DRAW_FPS")) if OS.get_environment("XR_DRAW_FPS") != "" else fps   # 12 = the sim's drawn rate (game time ≈ 0.5×)
	_load_bindings()
	head = XRPositionalTracker.new(); head.type = XRServer.TRACKER_HEAD; head.name = &"head"
	XRServer.add_tracker(head)
	for i in 2:
		var t := XRControllerTracker.new(); t.type = XRServer.TRACKER_CONTROLLER
		t.name = &"left_hand" if i == 0 else &"right_hand"
		t.hand = XRPositionalTracker.TRACKER_HAND_LEFT if i == 0 else XRPositionalTracker.TRACKER_HAND_RIGHT
		t.profile = PROFILES[kind]
		XRServer.add_tracker(t); hands.append(t)
	var port := int(OS.get_environment("XR_FEED_PORT")) if OS.get_environment("XR_FEED_PORT") != "" else PORT
	var err := srv.listen(port, "127.0.0.1")
	print("[xrfake] %s, palm %s, aim ofs %s, %d Hz, listening 127.0.0.1:%d (%s); actions L %s" % [PROFILES[kind], not no_palm,
		has_aim_ofs, fps, port, error_string(err), bind[0].keys()])

func _load_bindings() -> void:
	var am = load("res://openxr_action_map.tres")
	var table: Dictionary = INDEX_IN if kind == "index" else TOUCH_IN
	for ip in am.interaction_profiles:
		if ip.interaction_profile_path != PROFILES[kind]: continue
		for b in ip.bindings:
			var path: String = b.binding_path
			var i := 0 if path.begins_with("/user/hand/left/") else 1
			var inp := path.trim_prefix("/user/hand/left/" if i == 0 else "/user/hand/right/").trim_prefix("input/")
			var an: String = b.action.resource_name
			if b.action.action_type == OpenXRAction.OPENXR_ACTION_POSE:
				var pn: String = POSE_NAME.get(an, an)
				if inp == "grip_surface/pose" and no_palm: continue       # the runtime offers no palm (SteamVR-like)
				poses[i].append([pn, inp.get_slice("/", 0)])
				continue
			if not table.has(inp): continue                              # haptics, inputs this remote device has none of
			if not bind[i].has(an): bind[i][an] = [b.action.action_type, []]
			bind[i][an][1].append(table[inp])

func _process(_dt: float) -> void:
	_read()
	if pkt.size() == PKT: _publish()

func _read() -> void:
	if srv.is_connection_available():
		peer = srv.take_connection(); buf.clear()                 # a new feed (a warm lane's next suite) replaces the old one
	if peer == null: return
	peer.poll()
	var n := peer.get_available_bytes()
	if n <= 0: return
	var got: Array = peer.get_data(n)
	if got[0] != OK: return
	buf.append_array(got[1])
	while buf.size() >= PKT:                                        # whole packets back to back; keep only the newest
		if buf.slice(0, 7).get_string_from_ascii() != HDR:
			buf = buf.slice(1); continue                               # resync on the header (never expected on loopback)
		pkt = buf.slice(0, PKT); buf = buf.slice(PKT); packets += 1

func _f(o: int) -> float: return pkt.decode_float(o)
func _v3(o: int) -> Vector3: return Vector3(_f(o), _f(o + 4), _f(o + 8))
func _q(o: int) -> Quaternion: return Quaternion(_f(o), _f(o + 4), _f(o + 8), _f(o + 12)).normalized()

func _publish() -> void:
	var hp := 8 + 96                                                # header + two views; then the head's centre pose
	head.set_pose("default", Transform3D(Basis(_q(hp)), _v3(hp + 16)), Vector3.ZERO, Vector3.ZERO, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
	for i in 2:
		var o := 8 + 128 + i * 120
		var c := {"pos": _v3(o + 16), "lin": _v3(o + 28), "ang": _v3(o + 40), "trigger": _f(o + 72), "squeeze": _f(o + 76),
			"force": _f(o + 80), "stick": Vector2(_f(o + 84), _f(o + 88)), "pad_force": _f(o + 92), "pad": Vector2(_f(o + 96), _f(o + 100))}
		for k in BOOLS.size(): c[BOOLS[k]] = pkt[o + 104 + k] != 0
		var t := hands[i]
		var rot := Basis(_q(o))
		for pp in poses[i]:
			if not c["active"]: t.invalidate_pose(pp[0]); continue
			var xf := Transform3D(rot, c["pos"])
			var w: Vector3 = rot * (c["ang"] as Vector3)                # body-space angular velocity → tracking space
			var lin: Vector3 = c["lin"]
			if pp[1] == "aim" and has_aim_ofs:
				xf = xf * (aim_in_grip[i] as Transform3D)
				lin += w.cross(xf.origin - (c["pos"] as Vector3))
			t.set_pose(pp[0], xf, lin, w, XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		for an in bind[i]:
			var ty: int = bind[i][an][0]
			var v: Variant = false if ty == OpenXRAction.OPENXR_ACTION_BOOL else (Vector2.ZERO if ty == OpenXRAction.OPENXR_ACTION_VECTOR2 else 0.0)
			if c["active"]:
				for fld in bind[i][an][1]: v = _combine(ty, v, c[fld])
			t.set_input(an, v)

## one binding's value folded into an action of type ty (OpenXR: bool OR, float and vec2 the largest magnitude)
static func _combine(ty: int, acc: Variant, raw: Variant) -> Variant:
	if ty == OpenXRAction.OPENXR_ACTION_BOOL:
		var on: bool = raw if raw is bool else float(raw) > 0.7     # every float input here is a [0,1] value (Monado: threshold 0.7)
		return acc or on
	if ty == OpenXRAction.OPENXR_ACTION_FLOAT:
		var f: float = (1.0 if raw else 0.0) if raw is bool else float(raw)
		return f if absf(f) > absf(acc) else acc
	if raw is Vector2 and (raw as Vector2).length() > (acc as Vector2).length(): return raw
	return acc

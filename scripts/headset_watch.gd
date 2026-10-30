extends Node
## HEADSET OFF → BACK ON (Zeke 10-29 01:45, Quest 3 via SteamVR: "after taking the headset off and putting it back on the
## game thinks I'm CROUCHED forever, and turned away, though I'm standing").
##
## Why it happened (code, 10-30):
##  · xr_session.gd re-centred the instant OpenXR said pose_recentered — XRServer.center_on_hmd() takes the HMD pose AT
##    THAT MOMENT, and a re-mount's recentre arrives while the headset is still in his hands / on the desk ⇒ the play
##    space's yaw latched onto an off-head pose: "turned away", until the next recentre.
##  · nothing ever re-checked the floor after a re-mount. Quest re-establishes tracking on wake and the floor can come back
##    off by decimetres; every height in the game (XR Tools' capsule, my avatar's crouch, what everyone sees) is the
##    tracked eye height + player_height_offset, so a floor that came back 30 cm high = a 30 cm crouch, forever.
##  · (XR Tools' PlayerBody also "calibrated" the height on its FIRST frame from wherever the headset happened to be,
##    overwriting the saved floor calibration — switched off in rig_xr.gd.)
##
## What this does: an OFF episode starts on any of — the runtime says nobody's wearing it (user presence), the session
## drops below VISIBLE (asleep / standby / app hidden), head tracking lost > 0.3 s, or (jump_detect) a tracking JUMP no
## human can make in one frame (> 30 cm sideways or > 30° of yaw in a physics tick). When it's worn again and the head has
## been steady for 0.75 s, it RE-ANCHORS once:
##   1 a recentre that arrived meanwhile is applied NOW (on-head pose), not when it arrived
##   2 height: if the eyes now read > 8 cm off my standing eye height (90th percentile of the last 2 min worn; profile
##     height × 0.935 before there's history) and still look like standing (75–135 % of it — sitting down to put it back on
##     is left alone), player_height_offset takes up the difference
##   3 view: the head's world yaw + floor position go back to where they were before it came off (the last head-like
##     sample: level-ish, steady) — what he was looking at is in front of him again
## Manual paths: Settings ▸ Comfort "I'm standing" (rig_xr.calibrate("standing") — instant re-baseline) and the wrist
## menu's Calib (full guided calibration).
var rig: Node3D                     ## rig_xr.gd
var jump_detect := true             ## the harness turns it off for suites whose scripted head TELEPORTS (xr_probe.gd)
var worn := true
var last := {}                      ## (tests) the last re-anchor's numbers
var _off := {}                      ## reason → true while that reason says "off"
var _xr: OpenXRInterface
var _ring: Array = []               ## 10 Hz, last 10 s: {t, xf (camera world), ok (head-like)}
var _stand: Array = []              ## 2 Hz, last 2 min worn + steady: eye height above my floor
var _pending := ""                  ## "" | "remount" | "jump"
var _pending_t := 0.0
var _recenter := false
var _pre = null                     ## the head before it came off: {xf, eye}
var _settle := 0.0
var _lost := 0.0
var _prev_local = null
var _acc := 0.0
var _v := 0.0
var _w := 0.0
var _ring_t := 0.0
var _stand_t := 0.0
var _busy := false

const STEADY_V := 0.35              ## m/s — head speed below which it counts as "on and still"
const STEADY_W := 50.0              ## °/s
const SETTLE := 0.75                ## s steady before re-anchoring
const JUMP_XZ := 0.30               ## m in one physics tick (~21 m/s at 72 Hz — no head moves like that)
const JUMP_YAW := 30.0              ## ° in one physics tick (~2100 °/s)
const FIX_MIN := 0.08               ## m — smaller height differences are just posture

func _ready() -> void:
	_xr = XRServer.find_interface("OpenXR") as OpenXRInterface

func presence(p: bool) -> void:     ## XR_EXT_user_presence (xr_session.gd)
	_set_off("presence", not p)

func recentered() -> void:          ## OpenXR pose_recentered (xr_session.gd) — deferred to the re-anchor
	_recenter = true
	if _pending == "" and worn: _begin("jump")      # nothing said "off": treat the recentre itself as the event
	print("[headset] recentre requested — applied once the headset is on and still")

func _set_off(reason: String, on: bool) -> void:
	if on == _off.has(reason): return
	if on: _off[reason] = true
	else: _off.erase(reason)
	var w := _off.is_empty()
	if w == worn: return
	worn = w
	print("[headset] %s (%s)" % ["back ON" if worn else "OFF", reason])
	if not worn:
		_pre = _last_head_like()
		_pending = ""
	else:
		_begin("remount")

func _begin(kind: String) -> void:
	if _pre == null: _pre = _last_head_like()           # (an OFF already took it, before the headset left his face)
	_pending = kind; _pending_t = 0.0; _settle = 0.0

func _yaw(b: Basis) -> float: return atan2(b.z.x, b.z.z)

func _head_like(xf: Transform3D) -> bool:
	return absf((-xf.basis.z).y) < 0.57                 # looking within ±35° of level (a headset in a hand / on a desk isn't)

func _last_head_like():
	for i in range(_ring.size() - 1, -1, -1):
		if _ring[i].ok: return _ring[i]
	return null

func _head_tracked() -> bool:       ## (XRCamera3D is a Camera3D, not an XRNode3D: ask the head tracker's pose)
	var ht := XRServer.get_tracker("head") as XRPositionalTracker
	if ht == null: return false
	var p := ht.get_pose("default")
	return p != null and p.has_tracking_data and p.tracking_confidence != XRPose.XR_TRACKING_CONFIDENCE_NONE

func stand_eye() -> float:
	if _stand.size() >= 20:
		var s := _stand.duplicate(); s.sort()
		return s[int(s.size() * 0.9)]
	return float(Settings.get_value("profile", "height_m")) * 0.935

func eye_now() -> float:
	return rig.camera.position.y + float(rig.body.player_height_offset)

func _physics_process(delta: float) -> void:
	if rig == null or rig.camera == null or _busy: return
	var cam: XRCamera3D = rig.camera
	var now := Time.get_ticks_msec() / 1000.0
	if _xr and _xr.is_initialized():
		var st := _xr.get_session_state()
		_set_off("session", st < OpenXRInterface.SESSION_STATE_VISIBLE or st > OpenXRInterface.SESSION_STATE_FOCUSED)
	_lost = 0.0 if _head_tracked() else _lost + delta
	_set_off("tracking", _lost > 0.3)
	var loc: Transform3D = cam.transform
	var v := _v; var w := _w
	_acc += delta
	# the camera updates once per RENDER frame, physics may tick 1–3× in it (and ticks_msec barely moves between those):
	# measure over the physics time since the pose last CHANGED
	if _prev_local != null and not loc.is_equal_approx(_prev_local):
		var dt := _acc
		var d: Vector3 = loc.origin - _prev_local.origin
		var dyaw := rad_to_deg(absf(wrapf(_yaw(loc.basis) - _yaw(_prev_local.basis), -PI, PI)))
		v = d.length() / dt; w = dyaw / dt
		if worn and jump_detect and _pending == "" and (Vector2(d.x, d.z).length() > JUMP_XZ or dyaw > JUMP_YAW):
			print("[headset] tracking JUMP %.2f m / %.0f° in one tick — re-anchoring once it's still" % [Vector2(d.x, d.z).length(), dyaw])
			_begin("jump")
		_v = v; _w = w; _acc = 0.0
	elif _acc > 0.1: _v = 0.0; _w = 0.0; v = 0.0; w = 0.0      # no new pose for 0.1 s = not moving
	if _prev_local == null: _acc = 0.0
	_prev_local = loc
	var steady := v < STEADY_V and w < STEADY_W
	if worn and _pending == "":
		if now - _ring_t >= 0.1:
			_ring_t = now
			_ring.append({"t": now, "xf": cam.global_transform, "ok": steady and _head_like(cam.global_transform), "eye": eye_now()})
			while _ring.size() > 100: _ring.pop_front()
		if steady and _head_like(cam.global_transform) and now - _stand_t >= 0.5:
			_stand_t = now; _stand.append(eye_now())
			while _stand.size() > 240: _stand.pop_front()
	if _pending != "" and worn:
		_pending_t += delta
		_settle = _settle + delta if (steady and _head_like(cam.global_transform)) else 0.0
		if _settle >= SETTLE: _reanchor()
		elif _pending_t > 120.0: _pending = ""; _pre = null       # (2 min without a level, still head: give up)

func _reanchor() -> void:
	var kind := _pending
	_pending = ""; _busy = true
	var out := {"kind": kind, "recentred": false}
	if _pre == null and _stand.size() < 20 and not _recenter:    # no history (the boot's first tracking): nothing to restore
		_busy = false; return
	if _recenter:
		_recenter = false
		XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
		out.recentred = true
		for i in 2: await get_tree().process_frame          # the camera picks the new reference frame up on its next update
	var target := stand_eye()
	var eye := eye_now()
	out.merge({"target": snappedf(target, 0.001), "eye_before": snappedf(eye, 0.001), "offset_before": snappedf(rig.body.player_height_offset, 0.001)})
	var msg := []
	if absf(eye - target) > FIX_MIN and eye > 0.75 * target and eye < 1.35 * target:
		rig.body.player_height_offset += target - eye
		msg.append("height")
	out["offset_after"] = snappedf(rig.body.player_height_offset, 0.001)
	if _pre != null:
		var cam: XRCamera3D = rig.camera
		var dyaw := wrapf(_yaw(_pre.xf.basis) - _yaw(cam.global_basis), -PI, PI)
		if absf(rad_to_deg(dyaw)) > 10.0:
			rig.body.rotate_player(-dyaw)                    # XR Tools: rotates the origin about the camera (angle about DOWN)
			msg.append("view")
		var dp: Vector3 = (_pre.xf.origin - cam.global_position) * Vector3(1, 0, 1)
		if dp.length() > 0.25:
			rig.body.teleport(Transform3D(rig.body.global_basis, rig.body.global_position + dp))
			if not "view" in msg: msg.append("view")
		out["yaw_fix_deg"] = snappedf(rad_to_deg(dyaw), 0.1); out["move_fix"] = snappedf(dp.length(), 0.001)
	_pre = null
	last = out
	print("[headset] re-anchored: ", out)
	if not msg.is_empty() and rig.has_method("show_notice"):
		rig.show_notice("Headset back on — %s restored (wrist ▸ Calib to redo)" % " + ".join(msg))
	_busy = false

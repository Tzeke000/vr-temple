extends Node3D
## FULL-BODY TRACKING (Zeke 10-26: "SlimeTora … connect to SteamVR … have it for every possible place you can put it,
## and if a person is using them then it's actually used").
##
## SteamVR ▸ Manage Trackers gives every tracker a ROLE; OpenXR (XR_HTCX_vive_tracker_interaction) exposes each as
## /user/vive_tracker_htcx/role/<role> with the `default_pose` action (openxr_action_map.tres: the vive_tracker_htcx
## profile, added 10-26). SlimeVR / SlimeTora (HaritoraX) publish their virtual trackers the same way, so ONE path covers
## Vive trackers, Tundra, SlimeVR and HaritoraX. Every role SteamVR offers gets a node here.
##
## (d7a-fbt-1115) FBT v2 — VRChat-shaped calibration (FbtCalib, plan §3, Zeke answers 5–8):
##   • a tracker is USED only once it is BOUND by a calibration: within 0.6 m of the body part its role names (else a warning,
##     and that part stays estimated); a swapped left/right pair is detected and used swapped (told to the player)
##   • each bound tracker keeps a FULL offset tracker → bone for the session (user://fbt_session.cfg, 6 h): the bone is
##     tracker × offset, so any mounting works and FEET ROTATE (toe direction + pitch, sent to everyone — PROTO_SCHEMA 2)
##   • calibrate: the wrist Body button (stand straight, feet a foot apart, look ahead — the SHARED 10 s countdown), the first
##     time trackers appear while standing tall (instant), or BOTH TRIGGERS held 1 s with empty hands when drift is flagged /
##     a live tracker is unbound (the 1-second re-calibrate)
##   • DRIFT (IMU trackers): FbtCalib.Drift judges standing-still windows; a tripped part is logged, the Body button turns
##     AMBER with a notice; ignored for ignore_s it FADES back to the estimated legs (no auto-straighten — Zeke answer 8)
##
## Output (`targets`, world space, rebuilt every frame): waist (Transform3D, yaw-only basis), l_foot / r_foot (Vector3: x/z
## the ankle, y = floor + how far the foot is LIFTED above where it stood at calibration — the avatar adds its own ankle),
## l_foot_rot / r_foot_rot (Vector2 toe yaw, pitch rad; + = toes down), l_foot_w / r_foot_w (only while fading, < 1),
## l_knee / r_knee, chest, l_elbow / r_elbow (Vector3).

signal changed(roles: Array)             ## the set of live roles changed

const ROLES := ["waist", "chest", "left_foot", "right_foot", "left_ankle", "right_ankle", "left_knee", "right_knee",
	"left_elbow", "right_elbow", "left_shoulder", "right_shoulder", "left_wrist", "right_wrist", "camera", "keyboard"]
const PREFIX := "/user/vive_tracker_htcx/role/"
const POSE_S := 10.0                     ## the calibration pose's countdown (Zeke answer 2: every timed prompt = 10 s + 3 beeps)
const RECAL_HOLD_S := 1.0                ## both triggers held this long ⇒ the 1-second re-calibrate
var ignore_s := 30.0                     ## a drift flag ignored this long ⇒ the drifted parts fade back to the estimated legs
const FADE_S := 2.0
const TRIGGER_ON := 0.8

var rig: Node3D
var nodes := {}                          ## role -> XRController3D
var live: Array = []                     ## roles tracking right now
var targets := {}                        ## see header
var bound := {}                          ## role -> {"part", "offset": Transform3D} (FbtCalib.bind)
var parts := {}                          ## part -> bone Transform3D this frame (world) — the drift check + tests
var rest_y := {}                         ## part -> bone height above the floor at calibration (waist: the hip scaling)
var warnings: Array = []                 ## the last calibration's warnings (role sanity / swap)
var drift := FbtCalib.Drift.new()
var fade := {}                           ## part -> 1 tracked … 0 estimated (drift ignored)
var cal_count := 0                       ## (tests) calibrations done
var cal_busy := false                    ## the Body countdown is running
var test_poses = null                    ## tests: {role: Transform3D (origin-local)} instead of real trackers
var test_triggers = null                 ## tests: true/false instead of the real triggers
var save_session := true                 ## tests switch the session file off
var _auto_done := false
var _cancel := false
var _hold := 0.0
var _clock := 0.0
var _flag_t := {}
var _drift_pending := false              ## a reused session calibration: the drift reference waits until I stand tall
var _told_unbound := false

func _ready() -> void:
	name = "FBT"
	for r in ROLES:
		var c := XRController3D.new(); c.name = "Tracker_" + r
		c.tracker = PREFIX + r; c.pose = "default_pose"
		get_parent().add_child.call_deferred(c)          # a child of the XROrigin3D (the rig), like the hands
		nodes[r] = c
	XRServer.tracker_added.connect(func(n, _t): if str(n).begins_with(PREFIX): print("[fbt] tracker added: ", n))
	XRServer.tracker_removed.connect(func(n, _t): if str(n).begins_with(PREFIX): print("[fbt] tracker removed: ", n))

func _pose(r: String):
	if test_poses != null:
		return (rig.global_transform * (test_poses[r] as Transform3D)) if test_poses.has(r) else null
	var c: XRController3D = nodes.get(r)
	if c == null or not c.is_inside_tree() or not c.get_has_tracking_data(): return null
	return c.global_transform

func _scale() -> float: return float(rig.get("tracking_scale")) if rig.get("tracking_scale") != null else 1.0
func _floor() -> float: return rig.global_position.y
func _standing() -> bool:
	return (rig.camera.global_position.y - _floor()) >= 0.92 * float(Settings.get_value("profile", "height_m")) * 0.935 * _scale()

## live trackers with no binding, or a drift flag ⇒ the Body button glows amber
func needs_attention() -> bool: return not drift.flags.is_empty() or unbound().size() > 0
func unbound() -> Array:
	var out := []
	for r in live:
		if FbtCalib.PART.has(r) and not bound.has(r) and not (r.ends_with("_ankle") and live.has(r.replace("_ankle", "_foot"))): out.append(r)
	return out

func _physics_process(dt: float) -> void:
	if rig == null: return
	_clock += dt
	var now := []
	var xf := {}
	for r in ROLES:
		var p = _pose(r)
		if p != null: now.append(r); xf[r] = p
	if now != live:
		live = now
		print("[fbt] live roles: ", live)
		changed.emit(live)
		if live.is_empty(): _auto_done = false
	targets = {}; parts = {}
	if live.is_empty(): return
	# a calibration from earlier this session (straps don't move within one) — else the first time they appear standing tall
	if bound.is_empty() and not _auto_done:
		var sv := FbtCalib.load_session(int(Time.get_unix_time_from_system())) if save_session else {}
		if not sv.is_empty():
			for r in sv:
				if live.has(r): bound[r] = sv[r]
			if not bound.is_empty():
				_auto_done = true; _drift_pending = true; print("[fbt] session calibration reused: ", bound.keys())
		if not _auto_done and _standing() and not cal_busy:
			_auto_done = true; calibrate()
	if _drift_pending and _standing() and not cal_busy:
		_drift_pending = false; _snap_drift()
	if not _told_unbound and not cal_busy and unbound().size() > 0 and rig.has_method("show_notice"):
		_told_unbound = true
		rig.show_notice("Body trackers found: stand straight, look ahead, press Body (or hold both triggers 1 s)", 5.0)
	_recal_hold(dt)
	var floor_y := _floor()
	for r in bound:
		if xf.has(r): parts[bound[r]["part"]] = FbtCalib.apply(xf[r], bound[r]["offset"])
	# DRIFT: judge still windows; a trip ⇒ log + amber + notice; ignored ⇒ fade
	for p in drift.feed(dt, rig.camera.global_transform, floor_y, parts, _scale()):
		_flag_t[p] = _clock
		print("[fbt] DRIFT %s: %s (log %s)" % [p, drift.flags[p]["why"], str(drift.trips.size())])
		if rig.has_method("show_notice"): rig.show_notice("Your legs have drifted — stand straight, look ahead, hold both triggers", 5.0)
	for p in parts.keys():
		var w := 1.0
		if drift.flags.has(p) and _clock - float(_flag_t.get(p, _clock)) > ignore_s:
			w = maxf(float(fade.get(p, 1.0)) - dt / FADE_S, 0.0)
		fade[p] = w
	_targets(floor_y)

func _w(p: String) -> float: return float(fade.get(p, 1.0))

func _targets(floor_y: float) -> void:
	for sd in ["l", "r"]:
		var fk: String = sd + "_foot"
		if parts.has(fk) and _w(fk) > 0.0:
			var b: Transform3D = parts[fk]
			var p := b.origin
			p.y = floor_y + maxf(p.y - floor_y - float(rest_y.get(fk, p.y - floor_y)), 0.0)
			targets[fk] = p
			targets[fk + "_rot"] = FbtCalib.foot_yaw_pitch(b.basis)
			if _w(fk) < 1.0: targets[fk + "_w"] = _w(fk)
		for k in [sd + "_knee", sd + "_elbow"]:
			# a knee is the leg's pole: it fades out with its own drift or its foot's
			var wk := minf(_w(k), _w(sd + "_foot") if k.ends_with("_knee") and parts.has(sd + "_foot") else 1.0)
			if parts.has(k) and wk >= 0.5: targets[k] = (parts[k] as Transform3D).origin
	if parts.has("waist") and _w("waist") >= 0.5:
		var w: Transform3D = parts["waist"]
		targets["waist"] = Transform3D(Basis(Vector3.UP, FbtCalib.yaw_of(w.basis)), w.origin)
	if parts.has("chest") and _w("chest") >= 0.5: targets["chest"] = (parts["chest"] as Transform3D).origin

## BIND every live tracker now (the player stands straight, feet a foot apart, looking ahead). Instant — the Body button's
## countdown (calibrate_pose) and the 1-second re-calibrate both end here. → the warnings
func calibrate() -> Array:
	var poses := {}
	for r in live:
		var p = _pose(r)
		if p != null: poses[r] = p
	var floor_y := _floor()
	var swv = Settings.get_value("profile", "shoulder_w_m")
	var sw := float(swv) if swv != null else -1.0
	var ex := FbtCalib.expected(rig.camera.global_transform, floor_y, sw * _scale() if sw > 0.2 else -1.0)
	var res := FbtCalib.bind(poses, ex, FbtCalib.RANGE * _scale())
	bound = res.bind; warnings = res.warn
	rest_y.clear(); fade.clear(); _flag_t.clear()
	for r in bound:
		var b := FbtCalib.apply(poses[r], bound[r]["offset"])
		rest_y[bound[r]["part"]] = b.origin.y - floor_y
	_snap_drift(poses)
	cal_count += 1; _hold = 0.0; _drift_pending = false; _told_unbound = true     # (its warnings already told)
	if save_session and not bound.is_empty(): FbtCalib.save_session(bound, int(Time.get_unix_time_from_system()))
	print("[fbt] calibrated: bound %s out %s swapped %s dist %s" % [bound.keys(), res.out, res.swapped, res.dist])
	for wmsg in warnings: print("[fbt] WARN ", wmsg)
	return warnings

func _snap_drift(poses := {}) -> void:
	var floor_y := _floor()
	var pp := {}
	for r in bound:
		var x = poses.get(r, _pose(r))
		if x != null: pp[bound[r]["part"]] = FbtCalib.apply(x, bound[r]["offset"])
		if not rest_y.has(bound[r]["part"]) and x != null: rest_y[bound[r]["part"]] = (pp[bound[r]["part"]] as Transform3D).origin.y - floor_y
	drift.calibrate(rig.camera.global_transform, floor_y, pp)

## the wrist Body button: the calibration pose on THE shared countdown (10 s, beeps on 3-2-1), then bind. A press while it
## runs cancels it (nothing changes). → "done" | "cancel"
func calibrate_pose() -> String:
	if cal_busy:
		_cancel = true; return "cancel"
	cal_busy = true; _cancel = false
	var cd = rig.call("_cd") if rig.has_method("_cd") else null
	var r := "done"
	if cd != null: r = await cd.run("BODY TRACKERS: stand straight, feet a foot apart, look ahead", POSE_S, Callable(), func(): return _cancel)
	cal_busy = false
	if r == "cancel":
		_cancel = false
		if rig.has_method("show_notice"): rig.show_notice("Tracker calibration cancelled — nothing changed")
		return "cancel"
	var wv := calibrate()
	_tell(wv)
	return "done"

func _tell(wv: Array) -> void:
	if not rig.has_method("show_notice"): return
	if wv.is_empty(): rig.show_notice("Body trackers calibrated: " + ", ".join(bound.keys()))
	else: rig.show_notice("\n".join(wv), 7.0)

## BOTH TRIGGERS held RECAL_HOLD_S with nothing in either hand, standing tall ⇒ re-calibrate (only when it's needed: drift
## flagged or a live tracker unbound — so firing two guns never re-calibrates you)
func _recal_hold(dt: float) -> void:
	if cal_busy or not needs_attention(): _hold = 0.0; return
	var both: bool
	if test_triggers != null: both = bool(test_triggers)
	else:
		both = rig.left != null and rig.right != null and rig.left.get_float("trigger") > TRIGGER_ON and rig.right.get_float("trigger") > TRIGGER_ON
		if both and _holding(): both = false
	if not both or not _standing():
		_hold = 0.0; return
	_hold += dt
	if _hold >= RECAL_HOLD_S:
		_hold = 0.0
		var wv := calibrate(); _tell(wv)
		if rig.has_method("haptic"): rig.haptic("L", 0.4, 0.08); rig.haptic("R", 0.4, 0.08)

func _holding() -> bool:
	for c in [rig.left, rig.right]:
		var pk = c.find_child("FunctionPickup", true, false) if c else null
		if pk and pk.get("picked_up_object") != null and is_instance_valid(pk.picked_up_object): return true
	return false

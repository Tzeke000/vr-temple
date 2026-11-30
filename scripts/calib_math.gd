class_name CalibMath
## (d7a-calib-1115, DEPLOY 7A part 1) THE PURE MATH of body calibration v2, the per-session floor and controller detection —
## no nodes, so harness/unit/calib7a_unit.gd checks every rule without a headset. Spec: research/deploy7_body_tracking_plan_2026-11-14.md
## §9.1 (7 steps × 10 s, median of the last 2 s, range checks) + §9.2 (floor every session, detect the controllers).

## ---------- CALIBRATION v2: the 7 steps (Zeke 11-14 answers 1 + 2) ----------
const STEP_S := 10.0               ## every step, Zeke's spec (no early finish)
const MEASURE_S := 2.0             ## the measure = the MEDIAN over the last 2 s (the first 8 s are for getting into the pose)
const STEPS := [
	{"id": "stand", "title": "stand up straight, look ahead"},
	{"id": "tpose", "title": "T-POSE, arms straight out to the sides"},
	{"id": "forward", "title": "ARMS STRAIGHT FORWARD, palms together at shoulder height"},
	{"id": "crouch", "title": "DEEP CROUCH, as low as is comfortable, look ahead"},
	{"id": "kneel", "title": "KNEEL on BOTH knees, body upright"},
	{"id": "sit", "title": "SIT ON THE FLOOR, cross-legged, upright"},
	{"id": "floor", "title": "touch the REAL floor with a controller (your hand), hold still"},
]
const SEATED_SKIP := ["crouch", "kneel", "sit"]   ## seated mode skips 4–6
## eye height as a fraction of the standing eye height; outside ⇒ "not saved, try again" (§9.1: deliberately wide — the kneel /
## sit centres 0.72–0.75 / 0.52 are ANSUR estimates, to be checked in the headset)
const RANGES := {"crouch": [0.30, 0.85], "kneel": [0.62, 0.82], "sit": [0.40, 0.62]}
const SHOULDER_BEHIND_EYE_M := 0.07   ## the shoulder line sits this far behind the eyes (estimate, adult anthropometry; logged, not measured)

static func steps_for(seated: bool) -> Array:
	var out := []
	for s in STEPS:
		if seated and s["id"] in SEATED_SKIP: continue
		out.append(s)
	return out

static func median(a: Array) -> float:
	if a.is_empty(): return NAN
	var b := a.duplicate(); b.sort()
	var n := b.size()
	return float(b[n / 2]) if n % 2 == 1 else (float(b[n / 2 - 1]) + float(b[n / 2])) * 0.5

## samples = [[t, value], …] (t = seconds into the step); the median of the values in the last `win` s before t_end
static func window_median(samples: Array, t_end: float, win := MEASURE_S) -> float:
	var v := []
	for s in samples:
		if float(s[0]) >= t_end - win and float(s[0]) <= t_end + 1e-6 and is_finite(float(s[1])): v.append(float(s[1]))
	return median(v)

## a low pose's eye height (REAL metres above the floor) → its fraction of standing, or -1 when out of range / no data
static func pose_fraction(id: String, eye_m: float, stand_eye_m: float) -> float:
	if not RANGES.has(id) or not is_finite(eye_m) or not is_finite(stand_eye_m) or stand_eye_m < 0.8: return -1.0
	var f := eye_m / stand_eye_m
	return f if f >= float(RANGES[id][0]) and f <= float(RANGES[id][1]) else -1.0

## the shoulder pivots from the T-pose span s (palm to palm) + the ARMS-FORWARD pose (palms together, d = forward distance from
## the shoulder line to the palms, drop = eye − palm height). Shoulders at ±w/2, arm a: T-pose s = w + 2a; forward a² = (w/2)² + d²
##   ⇒ w = (s² − 4d²) / (2s), a = (s − w) / 2. {} when the poses don't fit a human (w outside 0.20–0.60 m).
## (floor8c-1120) `behind` = how far the shoulder line sits behind the eyes. The game MEASURES it: in the T-pose the drawn palms lie
## on the shoulder line, so the palms' midpoint's distance behind the eyes IS it (rig_xr tpose step). The estimate
## SHOULDER_BEHIND_EYE_M is only the default for callers with no T-pose reading.
static func shoulders(span: float, fwd_from_eye: float, drop: float, behind := SHOULDER_BEHIND_EYE_M) -> Dictionary:
	if not (is_finite(span) and is_finite(fwd_from_eye) and is_finite(drop) and is_finite(behind)) or span < 1.0 or span > 2.6: return {}
	var d := fwd_from_eye + behind
	var w := (span * span - 4.0 * d * d) / (2.0 * span)
	if w < 0.20 or w > 0.60: return {}
	return {"shoulder_w_m": snappedf(w, 0.005), "arm_len_m": snappedf((span - w) * 0.5, 0.005),
		"shoulder_drop_m": snappedf(drop, 0.005), "shoulder_fwd_m": snappedf(behind, 0.005)}

## ---------- THE FLOOR, EVERY SESSION (answer 3) ----------
## The tracking floor is re-made by the runtime every session (Guardian / SteamVR room setup / a sleep), so yesterday's offset
## applied to today's floor is the hypothesised 2–6 in error. The offset is SESSION state in user://floor_session.cfg
## {offset, taken_at (unix s), runtime}: reused only inside the same runtime run (same runtime + system name, < REUSE_S old);
## otherwise the start offset is 0 (trust the runtime's floor) until the session's floor touch measures it.
const REUSE_S := 7200.0
## (floor8c-1120, Zeke 11-20 17:15: "the floor should be exactly where the controller is instead of adding and subtracting stuff
## that doesn't even exist") THE FLOOR IS EXACTLY WHERE THE DRAWN HAND TOUCHES IT: the floor touch reads rig_xr.floor_point — the
## tracked point the avatar hand is drawn at — and puts the floor AT that point. No resting-height guess, no per-controller table
## (the 8B draft's 3 cm palm guess and the 7A table's 5 cm ring are gone). A player who wants it different has the manual
## trim (wrist Calib ▸ Floor −1/+1). Guarded by harness unit/floor8b_rig_unit G0 (no constant in the floor path, every profile).
const FLOOR_CONTACT_M := 0.0
const FLOOR_MAX_FIX_M := 0.4       ## a correction bigger than this is a bad touch, never applied (as before)
static func floor_start(store: Dictionary, now_unix: float, runtime: String) -> Dictionary:
	if store.is_empty() or not store.has("offset"): return {"offset": 0.0, "reused": false, "why": "none"}
	if str(store.get("runtime", "")) != runtime: return {"offset": 0.0, "reused": false, "why": "new runtime"}
	var age := now_unix - float(store.get("taken_at", 0.0))
	if age < 0.0 or age > REUSE_S: return {"offset": 0.0, "reused": false, "why": "old (%.0f min)" % (age / 60.0)}
	var off := float(store["offset"])
	if absf(off) >= FLOOR_MAX_FIX_M: return {"offset": 0.0, "reused": false, "why": "bad value"}
	return {"offset": off, "reused": true, "why": "same session (%.0f min)" % (age / 60.0)}

## the offset a floor touch implies: the touching point's tracked y (real m, tracking space) is the floor ⇒ offset = −y
## (`contact_m` stays for the pure-math callers; the game passes FLOOR_CONTACT_M = 0). 1 mm steps (was 5 mm). NAN when the
## correction is out of bounds (a bad touch, never applied).
static func floor_offset_from(rest_y: float, contact_m := FLOOR_CONTACT_M) -> float:
	var err := rest_y - contact_m
	return snappedf(-err, 0.001) if absf(err) < FLOOR_MAX_FIX_M else NAN

## STILL DETECTOR (§2): a controller LOW (tracked y < LOW_Y) and STILL for HOLD_S = resting on the floor. "Still" = every sample
## of the window within SPREAD_M of the window's first one (3 cm/s × 0.4 s) — a per-frame speed test is defeated by ordinary
## tracking jitter (1 mm a frame at 90 Hz reads as 18 cm/s; caught by calib7a_unit F2). A controller swinging past low never
## qualifies; feed() returns the mean resting y once it does, else NAN.
class StillDetector extends RefCounted:
	const LOW_Y := 0.35            ## tracked y (real m) — the runtime floor may be off by up to ~10 cm, so 25 cm + margin
	const SPREAD_M := 0.012
	const HOLD_S := 0.4
	var _buf: Array = []           ## [[t, Vector3], …] while low + still
	func reset() -> void: _buf.clear()
	func feed(t: float, p: Vector3) -> float:
		if p.y > LOW_Y: _buf.clear(); return NAN
		if not _buf.is_empty() and (p - (_buf[0][1] as Vector3)).length() > SPREAD_M: _buf.clear()
		_buf.append([t, p])
		if t - float(_buf[0][0]) >= HOLD_S:
			var s := 0.0
			for b in _buf: s += (b[1] as Vector3).y
			return s / _buf.size()
		return NAN

## ---------- CONTROLLER + RUNTIME DETECTION (answer 4: never ask the player) ----------
const CTRL_TABLE := "res://data/xr_controllers.json"
const CTRL_UNKNOWN_M := 0.05
static var _table := {}
static func ctrl_table() -> Dictionary:
	if _table.is_empty():
		var f := FileAccess.open(CTRL_TABLE, FileAccess.READ)
		if f:
			var j = JSON.parse_string(f.get_as_text())
			if j is Dictionary: _table = j.get("profiles", {})
	return _table

## profile path → {name, floor_offset_m, known}. Unknown (or a profile nobody has measured yet) ⇒ 0.05 m, known = false
static func controller(profile: String) -> Dictionary:
	var t := ctrl_table()
	if t.has(profile):
		var e: Dictionary = t[profile]
		var m = e.get("floor_offset_m", null)
		if m != null: return {"name": str(e.get("name", profile)), "floor_offset_m": float(m), "known": true}
		return {"name": str(e.get("name", profile)), "floor_offset_m": CTRL_UNKNOWN_M, "known": false}
	return {"name": profile if profile != "" else "unknown", "floor_offset_m": CTRL_UNKNOWN_M, "known": false}

## the OpenXR runtime's name → steamvr | meta | monado | other (7B: trackers exist only under SteamVR — incl. Air Link → SteamVR)
static func runtime_kind(runtime_name: String) -> String:
	var n := runtime_name.to_lower()
	if "steamvr" in n or "steam vr" in n or "openvr" in n: return "steamvr"
	if "oculus" in n or "meta" in n: return "meta"
	if "monado" in n: return "monado"
	return "other" if n != "" else "none"

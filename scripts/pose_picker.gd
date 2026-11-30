class_name PosePicker extends RefCounted
## (d7a-legs-1115) POSE BY HEAD HEIGHT, like VRChat (Zeke D7 + 11-14 22:14 in VR): standing → crouch → KNEEL → SIT on the floor →
## LYING ON YOUR BACK when the head is very low. Spec: deploy7 plan §9.1 "What the poses buy". PURE (no scene).
##
## Input: r = eye height / standing eye height (so it works at any avatar size and tracking scale), the head pitch, the hands'
## height (same fraction). The calibrated eye heights come from the D7A calibration (d7a-calib-1115: profile/stand_eye_m,
## crouch_eye_m, kneel_eye_m, sit_floor_eye_m; 0 = not taken) via calib(); missing ones fall back to FRACTIONS of standing:
##   crouch 0.58 (= the old CROUCH_FULL 0.42) · kneel 0.73 · sit 0.52 (deploy7 §9.1: upright kneel ≈ 0.72–0.75, floor sit ≈ 0.52 —
##   estimates to check in the headset) · lie: the eyes ~12 cm off the floor.
## Rules (6 cm hysteresis band = ±3 cm around every boundary, in metres of real eye height) — boundaries():
##   · LIE    below the midpoint of sit and lie (uncalibrated: r < 0.22).
##   · SIT    below the midpoint of sit and the deeper of crouch/kneel, ≥ 4 cm above the sit height (uncalibrated: r < 0.40).
##   · KNEEL  (only with a CALIBRATED kneel height) inside the kneel window (kneel ± KNEEL_WIN) when the trunk reads UPRIGHT — the head level-ish (pitch > −35°) and
##            the hands not down at the floor — held for KNEEL_DWELL s (a squat passes through the kneel height on the way down;
##            a kneel stays there). Once kneeling, it holds anywhere in the window + the band; leaving is height only.
##   · CROUCH / STAND otherwise — today's continuous crouch model (avatar_body._crouch_solve), labelled stand above STAND_R.
const POSES := ["stand", "crouch", "kneel", "sit", "lie"]
const DEF := {"crouch": 0.58, "kneel": 0.73, "sit": 0.52}
const LIE_EYE_M := 0.12              ## eyes this high when lying on your back (m, real)
const BAND_M := 0.06                 ## hysteresis band (m of real eye height), split ±3 cm about each boundary
const KNEEL_WIN_M := 0.08            ## kneel window half-width (m)
const KNEEL_DWELL := 0.4             ## s upright inside the window before the pose turns into a kneel
const KNEEL_PITCH := -35.0           ## deg: looking further down than this reads as a squat (head over the knees)
const KNEEL_HANDS := 0.22            ## hands below this fraction of standing eye height = reaching the floor = a squat
const STAND_R := 0.94

var pose := "stand"
var _dwell := 0.0

## the calibrated fractions (or the defaults) for a standing eye height — `cal` = {stand_eye_m, crouch_eye_m, kneel_eye_m,
## sit_floor_eye_m} in metres (0 / missing = not calibrated). Out-of-range values (deploy7 §9.1 bands) fall back too.
static func fractions(cal: Dictionary, stand_eye_m: float) -> Dictionary:
	var se := float(cal.get("stand_eye_m", 0.0))
	if se <= 0.5: se = stand_eye_m
	se = maxf(se, 0.5)
	var out := {"stand_eye": se, "calibrated": []}
	for k in [["crouch", "crouch_eye_m", 0.30, 0.85], ["kneel", "kneel_eye_m", 0.55, 0.85], ["sit", "sit_floor_eye_m", 0.35, 0.65]]:
		var v := float(cal.get(k[1], 0.0)) / se
		if v >= k[2] and v <= k[3]: out[k[0]] = v; (out["calibrated"] as Array).append(k[0])
		else: out[k[0]] = DEF[k[0]]
	out["lie"] = clampf(LIE_EYE_M / se, 0.03, 0.2)
	return out

## the settings accessor (with fallbacks): the D7A calibration keys if that branch's keys exist, else {}
static func calib() -> Dictionary:
	var ml := Engine.get_main_loop()
	if ml == null or not (ml is SceneTree) or not (ml as SceneTree).root.has_node("Settings"): return {}
	var S = (ml as SceneTree).root.get_node("Settings")
	var out := {}
	for k in ["stand_eye_m", "crouch_eye_m", "kneel_eye_m", "sit_floor_eye_m"]:
		var v = S.get_value("profile", k)
		if v != null: out[k] = float(v)
	return out

## the lie / sit boundaries (fractions of standing eye). CALIBRATED: the midpoints (sit↔lie, sit↔the deeper of crouch/kneel).
## UNCALIBRATED: below the crouch's whole tested range — the DK-87 crouch Zeke approved is checked down to a head at 0.70 m
## for a 1.74 m player (r 0.43), and a squat that deep must stay a squat: sit < UNCAL_SIT_R, lie < UNCAL_LIE_R.
const UNCAL_SIT_R := 0.40
const UNCAL_LIE_R := 0.22
static func boundaries(fr: Dictionary) -> Dictionary:
	var cal: Array = fr.get("calibrated", [])
	var se: float = fr["stand_eye"]
	var fc: float = fr["crouch"]; var fk: float = fr["kneel"]; var fs: float = fr["sit"]; var fl: float = fr["lie"]
	var b_sit := maxf(0.5 * (fs + minf(fc, fk)), fs + 0.04 / se) if "sit" in cal else UNCAL_SIT_R
	var b_lie := 0.5 * (fs + fl) if "sit" in cal else UNCAL_LIE_R
	return {"sit": b_sit, "lie": minf(b_lie, b_sit - 0.05)}

## r = eye / standing eye; pitch_deg (+ up); hands_r = mean hand height / standing eye (−1 = unknown); fr = fractions()
func pick(r: float, pitch_deg: float, hands_r: float, fr: Dictionary, dt: float) -> String:
	var se: float = fr["stand_eye"]
	var hb := 0.5 * BAND_M / se
	var fc: float = fr["crouch"]; var fk: float = fr["kneel"]; var fs: float = fr["sit"]; var fl: float = fr["lie"]
	var bb := boundaries(fr)
	var b_lie: float = bb["lie"]; var b_sit: float = bb["sit"]
	var kw := KNEEL_WIN_M / se
	var upright := pitch_deg > KNEEL_PITCH and (hands_r < 0.0 or hands_r > KNEEL_HANDS)
	# hysteresis: the current pose's own boundary is pushed half a band outward
	var lie_b := b_lie + (hb if pose == "lie" else -hb)
	var sit_b := b_sit + (hb if pose == "sit" else -hb)
	# KNEEL ONLY WITH A CALIBRATED KNEEL (d7a-legs-1115): uncalibrated, a held half-squat at 0.73 looks exactly like a kneel from
	# the head + hands, and turning it into one would replace the crouch Zeke approved (DK-87). Deploy7 §9.1: "Without the
	# calibration the bodies fall back to today's crouch" — sit + lie still work (they are below any squat).
	var in_k := "kneel" in (fr.get("calibrated", []) as Array) and absf(r - fk) < kw + (hb if pose == "kneel" else 0.0)
	_dwell = _dwell + dt if (in_k and upright) else 0.0
	var nxt := ""
	if r < lie_b: nxt = "lie"
	elif r < sit_b: nxt = "sit"
	elif in_k and (pose == "kneel" or _dwell >= KNEEL_DWELL): nxt = "kneel"
	else: nxt = "stand" if r >= STAND_R + (-hb if pose == "stand" else hb) else "crouch"
	pose = nxt
	return pose

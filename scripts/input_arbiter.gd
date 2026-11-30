extends RefCounted
## INPUT ARBITER (6C W0, water_ice_plan_2026-11-14 §W0 + §3.2) — the ELEMENT-NEUTRAL button/gesture layer every power reads
## instead of re-deriving it from raw controller values. Pure logic: no nodes, no input reading — a unit suite drives it with
## numbers (unit/input_arbiter_unit). Fire's mode logic (fire_power.gd) reads its grip + face-button edges from here;
## water/ice build on the order / double-tap-hold / chord / palm events.
##
## Per hand, fed once per tick by update(i, now, trigger, grip, face, palm_out):
##   trigger  PRESS 0.75 / RELEASE 0.35 + a release has to last RELEASE_HOLD_S (power_cast.gd's exact rule) → trig_down / trig_up
##   grip     GRIP_PRESS 0.75 / GRIP_RELEASE 0.35, no hold (fire_power.gd's exact rule)              → grip_down / grip_up
##   order    the 2nd of trigger/grip goes down within ORDER_WIN_S while the 1st is still held       → trig_then_grip | grip_then_trig
##   double-tap-hold  tap (held ≤ TAP_MAX_S) · gap ≤ DT_GAP_S · 2nd press                            → dtap_2nd (at the press)
##                    … still held DT_HOLD_S later                                                    → double_tap_hold (once)
##   face     the hand's UPPER face button (right B / left Y), digital: raw edge                      → face_down / face_up
##            resolved press: at once (hold_back = false, fire) or, with hold_back (water), only after CHORD_S passed with
##            no chord                                                                                → face_press
##   chord    both upper buttons (B + Y) go down within CHORD_S of each other                         → chord (ONCE; both presses
##            consumed; nothing more until BOTH are released; ignored while chord_block — the updater is asking, C4)
##   palm     palm-out direction (hand_axes.json, earth E0) vs world UP: ≤ PALM_ENTER_DEG of UP enters UP, of DOWN enters DOWN;
##            leaves only past PALM_EXIT_DEG                                                          → palm_up | palm_down | palm_flat
## ⚠ hand_axes.json is still headset_checked = false (owed since earth E0, headset check H1): palm UP/DOWN rides on it.

const PowerCast := preload("res://scripts/power_cast.gd")

const TRIG_PRESS := PowerCast.PRESS
const TRIG_RELEASE := PowerCast.RELEASE
const TRIG_RELEASE_HOLD_S := PowerCast.RELEASE_HOLD_S
const GRIP_PRESS := 0.75                ## grip ≥ this = held (fire_power.GRIP_PRESS is this)
const GRIP_RELEASE := 0.35              ## grip ≤ this = let go (hysteresis band between)
const ORDER_WIN_S := 0.35               ## [tune] trigger→grip / grip→trigger counts as an ORDER only inside this window
const CHORD_S := 0.07                   ## [tune] B + Y within this of each other = the chord
const TAP_MAX_S := 0.25                 ## [tune] a tap: trigger held no longer than this
const DT_GAP_S := 0.30                  ## [tune] … and pressed again within this of its release
const DT_HOLD_S := 0.12                 ## [tune] … and that 2nd press held this long = double-tap-HOLD
const PALM_ENTER_DEG := 35.0            ## [tune] palm-out within this of UP (DOWN) = palm UP (DOWN) …
const PALM_EXIT_DEG := 50.0             ## [tune] … and it stays so until it leaves this cone
const AXES_PATH := "res://data/poses/hand_axes.json"
## the earth E0 axis block (data/poses/hand_axes.json) — the fallback when the file isn't there
const AXES_DEFAULT := {"fingers": [0, 0, -1], "thumb": [0, 1, 0], "offset_deg": {"left": [0, 0, 0], "right": [0, 0, 0]},
	"headset_checked": false}

var hold_back := false                  ## water: a single upper-button press waits CHORD_S to see if it's a chord (C1)
var chords := true                     ## false = this user never chords (fire: B and Y are two independent fist toggles)
var chord_block := false                ## true while something else owns the face buttons (the updater asking, C4)

var trig_on := [false, false]
var grip_on := [false, false]
var face_on := [false, false]
var palm := ["", ""]                    ## "" | "UP" | "DOWN"
var order := ["", ""]                   ## "" | "TRIG_THEN_GRIP" | "GRIP_THEN_TRIG" — while both stay held
var dtap_hold := [false, false]         ## a double-tap-HOLD is on (till the trigger lets go)
var chord_lock := false                 ## a chord fired: no face presses count till BOTH buttons are up
var t_trig_down := [-INF, -INF]
var t_trig_up := [-INF, -INF]           ## when the release BEGAN (the trigger first dropped ≤ RELEASE)
var t_grip_down := [-INF, -INF]
var t_face_down := [-INF, -INF]
var _low_t := [-1.0, -1.0]              ## when the trigger dropped ≤ RELEASE (−1 = not low)
var _tap_up := [-INF, -INF]             ## the release time of the last TAP (a short press) — the 1st half of a double tap
var _dt2 := [-INF, -INF]                ## the 2nd press of a double tap (waiting for DT_HOLD_S)
var _pending := [false, false]          ## hold_back: a press waiting out CHORD_S
var _consumed := [false, false]         ## this hand's current press went to the chord
var last_events := [[], []]

func reset(i := -1) -> void:
	for k in ([0, 1] if i < 0 else [i]):
		trig_on[k] = false; grip_on[k] = false; face_on[k] = false; palm[k] = ""; order[k] = ""; dtap_hold[k] = false
		t_trig_down[k] = -INF; t_trig_up[k] = -INF; t_grip_down[k] = -INF; t_face_down[k] = -INF
		_low_t[k] = -1.0; _tap_up[k] = -INF; _dt2[k] = -INF; _pending[k] = false; _consumed[k] = false; last_events[k] = []
	if i < 0: chord_lock = false

## advance hand i to time `now` (s, one clock for both hands). trigger/grip 0..1, face = the upper face button held,
## palm_out = the palm-out direction (world) or null (no palm events). Returns this tick's events (also last_events[i]).
func update(i: int, now: float, trigger: float, grip: float, face := false, palm_out = null) -> Array:
	var ev: Array = []
	# ---- grip (no hold — fire's rule)
	var g_was: bool = grip_on[i]
	if grip >= GRIP_PRESS: grip_on[i] = true
	elif grip <= GRIP_RELEASE: grip_on[i] = false
	# ---- trigger (release hold — power_cast's rule)
	var t_was: bool = trig_on[i]
	if trigger >= TRIG_PRESS:
		_low_t[i] = -1.0; trig_on[i] = true
	elif trigger <= TRIG_RELEASE:
		if _low_t[i] < 0.0: _low_t[i] = now
		if trig_on[i] and now - float(_low_t[i]) >= TRIG_RELEASE_HOLD_S: trig_on[i] = false
	else:
		_low_t[i] = -1.0
	if trig_on[i] and not t_was:
		t_trig_down[i] = now; ev.append("trig_down")
		if now - float(_tap_up[i]) <= DT_GAP_S:
			_dt2[i] = now; _tap_up[i] = -INF; ev.append("dtap_2nd")
		if grip_on[i] and g_was and now - float(t_grip_down[i]) <= ORDER_WIN_S:
			order[i] = "GRIP_THEN_TRIG"; ev.append("grip_then_trig")
	if t_was and not trig_on[i]:
		t_trig_up[i] = float(_low_t[i]); ev.append("trig_up")
		var held: float = float(t_trig_up[i]) - float(t_trig_down[i])
		_tap_up[i] = t_trig_up[i] if (held <= TAP_MAX_S and float(_dt2[i]) < float(t_trig_down[i])) else -INF
		_dt2[i] = -INF
		if dtap_hold[i]: dtap_hold[i] = false; ev.append("double_tap_end")
	if grip_on[i] and not g_was:
		t_grip_down[i] = now; ev.append("grip_down")
		if trig_on[i] and t_was and now - float(t_trig_down[i]) <= ORDER_WIN_S:
			order[i] = "TRIG_THEN_GRIP"; ev.append("trig_then_grip")
	if g_was and not grip_on[i]: ev.append("grip_up")
	if not (trig_on[i] and grip_on[i]): order[i] = ""
	# ---- double-tap-HOLD: the 2nd press still held DT_HOLD_S later
	#      (not while a release is being confirmed: a trigger already let go never becomes a HOLD 50 ms later)
	if trig_on[i] and float(_low_t[i]) < 0.0 and not dtap_hold[i] and float(_dt2[i]) > -INF and now - float(_dt2[i]) >= DT_HOLD_S:
		dtap_hold[i] = true; _dt2[i] = -INF; ev.append("double_tap_hold")
	# ---- face button + the B+Y chord
	var f_was: bool = face_on[i]
	face_on[i] = face
	var o := 1 - i
	if face and not f_was:
		t_face_down[i] = now; ev.append("face_down")
		if chord_lock:
			_consumed[i] = true                                         # a press while a chord is still held: consumed
		elif chords and not chord_block and face_on[o] and not _consumed[o] and now - float(t_face_down[o]) <= CHORD_S:
			chord_lock = true; _consumed[i] = true; _consumed[o] = true; _pending[i] = false; _pending[o] = false
			ev.append("chord")
		elif hold_back and not chord_block:
			_pending[i] = true
		else:
			ev.append("face_press")
	if f_was and not face:
		ev.append("face_up")
		if _pending[i]: _pending[i] = false; ev.append("face_press")   # a quick tap: it was never a chord
		_consumed[i] = false
	if _pending[i] and now - float(t_face_down[i]) >= CHORD_S:
		_pending[i] = false; ev.append("face_press")
	if chord_lock and not face_on[0] and not face_on[1]: chord_lock = false
	# ---- palm UP / DOWN (hysteresis)
	if palm_out is Vector3 and (palm_out as Vector3).length() > 0.001:
		var a: float = rad_to_deg((palm_out as Vector3).normalized().angle_to(Vector3.UP))
		var was: String = palm[i]
		var p: String = was
		if was == "UP" and a > PALM_EXIT_DEG: p = ""
		elif was == "DOWN" and a < 180.0 - PALM_EXIT_DEG: p = ""
		if p == "":
			if a <= PALM_ENTER_DEG: p = "UP"
			elif a >= 180.0 - PALM_ENTER_DEG: p = "DOWN"
		if p != was:
			palm[i] = p; ev.append({"UP": "palm_up", "DOWN": "palm_down"}.get(p, "palm_flat"))
	last_events[i] = ev
	return ev

## would hand i's upper-button press go to the arbiter (held back for a chord, or part of one) rather than the rig's B taps?
func takes_face(i: int) -> bool:
	return hold_back or _consumed[i] or chord_lock

## the debug panel line (spec: "display mode feedback so accidental switches are visible")
func describe(i: int) -> String:
	var s: PackedStringArray = []
	if trig_on[i]: s.append("T")
	if grip_on[i]: s.append("G")
	if face_on[i]: s.append("F")
	if order[i] != "": s.append(order[i])
	if dtap_hold[i]: s.append("DTH")
	if palm[i] != "": s.append("palm " + palm[i])
	if chord_lock: s.append("CHORD")
	return " ".join(s) if s.size() > 0 else "-"

# ---------------------------------------------------------------- WATER/ICE routing rules (Zeke's answers 11-14)
## research/zeke_specs/water_ice_decisions_2026-11-14.txt — Q2 + Q3, the parts that are INPUT routing (water W1+ calls these;
## pure, so the unit suite pins them before any water code exists):
##   Q2 "B plus Y activates skating and cancels a blizzard charge. Blizzard output starts only once the icicle is ready.
##       Preserve the existing skating toggle controls."
##   Q3 "The left stick controls skating speed. Jets run at fixed power while skating."
const SKATE_JET_THROTTLE := 0.75        ## [tune] the FIXED jet output while skating (Q3: fixed power — neither stick moves it)

## Q2: the B+Y chord (an arbiter "chord" event) for a water hand pair. ice = per hand "" | "FORMING" | "READY" | "BLIZZARD"
## (the icicle charge / blizzard state). The chord ALWAYS toggles skating (instant, airborne ok) and cancels every ice
## charge AND blizzard on both hands — nothing refunded, nothing sprays (the fast path tap-tap-hold, grip, B+Y never fires).
static func chord_outcome(ice: Array) -> Dictionary:
	var cancel: Array = []
	for i in ice.size(): if str(ice[i]) in ["FORMING", "READY", "BLIZZARD"]: cancel.append(i)
	return {"toggle": "skating", "cancel": cancel}

## Q2: may this hand START blizzard output? Only from an icicle that is READY + the grip held — never while it is still FORMING.
static func blizzard_may_start(ice_state: String, grip_held: bool) -> bool:
	return ice_state == "READY" and grip_held

## Q3: what each stick drives. Not skating: each stick Y = its own hand's jet throttle (fire 5A). Skating: the LEFT stick =
## skating speed (forward gain, centre coast, back brake) and BOTH jets run at SKATE_JET_THROTTLE (the right stick moves neither).
static func stick_route(skating: bool) -> Dictionary:
	if skating: return {"left": "skate_speed", "right": "", "jet_fixed": SKATE_JET_THROTTLE}
	return {"left": "jet_throttle", "right": "jet_throttle", "jet_fixed": -1.0}

# ---------------------------------------------------------------- palm axes (earth E0's hand_axes.json)
static func load_axes(path := AXES_PATH) -> Dictionary:
	if FileAccess.file_exists(path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(path))
		if d is Dictionary: return d
	return AXES_DEFAULT.duplicate(true)

static func _v3(a) -> Vector3: return Vector3(float(a[0]), float(a[1]), float(a[2]))

## the palm-out direction (world) of a tracked palm basis: fingers × thumb on the LEFT (+X out of the left palm),
## thumb × fingers on the right — with the file's per-side offset applied in the hand's own frame first
static func palm_out(b: Basis, side: String, axes: Dictionary = AXES_DEFAULT) -> Vector3:
	var off: Array = axes.get("offset_deg", {}).get(side, [0, 0, 0])
	var bb := b.orthonormalized() * Basis.from_euler(Vector3(deg_to_rad(float(off[0])), deg_to_rad(float(off[1])), deg_to_rad(float(off[2]))))
	var fa: Vector3 = _v3(axes.get("fingers", [0, 0, -1])); var ta: Vector3 = _v3(axes.get("thumb", [0, 1, 0]))
	var n: Vector3 = fa.cross(ta) if side == "left" else ta.cross(fa)
	return (bb * n).normalized()

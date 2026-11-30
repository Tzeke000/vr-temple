extends RefCounted
class_name FingerMap
## FINGERS THE BONELAB WAY (6A item 4, DK-48; research bonelab_hands_blunt_2026-11-13 §B.1/§B.3 — learn + rewrite, our own code).
## Controller (no finger tracking) → finger curls, per hand:
##   index  = clamp01(trigger + touch), touch eases toward INDEX_TOUCH while the finger RESTS on the trigger (capacitive), else 0
##   middle / ring / little = clamp01(GRIP_GAIN × grip − GRIP_OFF)   (dead below ~0.08, full at ~0.85: a firm squeeze is a fist)
##   thumb  = THUMB_DOWN while it rests on any surface (stick / A / B / X / Y / thumbrest), else THUMB_UP — eased, not stepped
## Then every finger the avatar draws eases toward its target with factor clamp01(dt × EASE_RATE) (≈ 50 ms), so nothing pops.
## Pure + stateless except the two small eased values per hand (touch, thumb) a Hand instance carries. Unit: harness
## unit/finger_map_unit.gd.

## ---- the ONE config block (tune here; the unit reads these too) ----
const CFG := {
	"index_touch": 0.3,        ## BONELAB: a resting finger curls the index 0.3 before any pull
	"index_touch_rate": 10.0,  ## /s — 0 → 0.3 in 30 ms
	"grip_gain": 1.3,          ## middle/ring/little = gain × grip − off
	"grip_off": 0.1,
	"thumb_down": 0.75,        ## OUR rig's "thumb on the controller" curl (BONELAB uses 1; 0.75 is what the fitted thumb was tuned to,
	"thumb_up": 0.1,           ##   avatar_thumb_unit T2) — lifted = nearly straight
	"thumb_rate": 25.0,        ## /s full-swing speed (BONELAB) — 40 ms
	"ease_rate": 20.0,         ## per-finger easing on the avatar: factor clamp01(dt × 20) per frame ≈ 50 ms time constant
	"grab_at": 0.99,           ## solved grip (BONELAB OpenController): grab on a FULL squeeze …
	"release_at": 0.5,         ## … let go only when it falls to half. WIRED (grabrule-1114, Zeke 11-14): rig_xr.grab_held() is the ONE
	                           ##   grab state every grip path reads (XR Tools pickup, carry/tug/cloth/dummy/slime/bow/pocket/holster, web)
	"grab_solve": "grip",      ## what the band reads (A/B env IRIS_GRAB_SOLVE=grip|bonelab):
	                           ##   "grip"    = the three grip fingers only (1.3·g − 0.1): grab at raw grip ≥ 0.838 (a FULL squeeze),
	                           ##               let go at ≤ 0.462 (about HALF) — Zeke's words 11-14, whatever the thumb/trigger do
	                           ##   "bonelab" = BONELAB's whole solved grip (½·thumb + index + 3 fingers)/3: a resting thumb (1) + a
	                           ##               resting index (0.3) give a head start ⇒ grab at grip ≥ 0.633, let go at ≤ 0.256
}

static func grip_fingers(grip: float) -> float:
	return clampf(float(CFG.grip_gain) * grip - float(CFG.grip_off), 0.0, 1.0)

static func index_curl(trigger: float, touch_v: float) -> float:
	return clampf(trigger + touch_v, 0.0, 1.0)

## one easing step toward target, factor clamp01(dt × rate) — the avatar's per-finger smoothing
static func ease(cur: float, target: float, dt: float, rate: float = -1.0) -> float:
	var r: float = float(CFG.ease_rate) if rate < 0.0 else rate
	return lerpf(cur, target, clampf(dt * r, 0.0, 1.0))

## BONELAB's solved grip: (½·thumb + index + middle + ring + little) / 3, clamped — a full grip squeeze alone reaches 1
static func solved_grip(thumb: float, index: float, grip3: float) -> float:
	return clampf((0.5 * thumb + index + 3.0 * grip3) / 3.0, 0.0, 1.0)

## grab/release band on the solved grip: returns the new held state
static func grab_band(held: bool, solved: float) -> bool:
	if held: return solved > float(CFG.release_at)
	return solved >= float(CFG.grab_at)

## BONELAB's thumb term is 1 on a touch, 0 off: our eased drawn thumb (thumb_up..thumb_down) normalised to 0..1
static func thumb_term(thumb_curl: float) -> float:
	return clampf(inverse_lerp(float(CFG.thumb_up), float(CFG.thumb_down), thumb_curl), 0.0, 1.0)

static var _solve_mode := ""
## "grip" | "bonelab" — CFG.grab_solve unless IRIS_GRAB_SOLVE says otherwise (read once)
static func grab_solve() -> String:
	if _solve_mode == "":
		var e := OS.get_environment("IRIS_GRAB_SOLVE").strip_edges().to_lower()
		_solve_mode = e if e in ["grip", "bonelab"] else str(CFG.grab_solve)
	return _solve_mode

## the solved grip the band reads, from raw axes: grip 0..1, index curl (trigger + touch), thumb term 0..1
static func solved_from(grip: float, index: float, thumb_t: float, mode: String = "") -> float:
	var m := grab_solve() if mode == "" else mode
	if m == "bonelab": return solved_grip(thumb_t, index, grip_fingers(grip))
	return solved_grip(0.0, 0.0, grip_fingers(grip))

## the same rule from an input_state()-shaped dict, UN-eased (touch = a full 0.3 at once, thumb 0/1) — for code that has
## only the dict (test inputs); in the game rig_xr.grab_held() (eased) is the one to read
static func solved_from_state(st: Dictionary, mode: String = "") -> float:
	var touch: float = float(CFG.index_touch) if bool(st.get("trigger_touch", false)) else 0.0
	return solved_from(float(st.get("grip", 0.0)), index_curl(float(st.get("trigger", 0.0)), touch),
		1.0 if bool(st.get("thumb_down", false)) else 0.0, mode)

## per-hand eased input state (touch on the trigger, thumb)
class Hand:
	var touch := 0.0
	var thumb := float(FingerMap.CFG.thumb_up)
	## advance by dt. has_touch: the controller has capacitive sensors (else index = raw trigger, thumb = −1 "derive")
	func step(dt: float, trigger_touch: bool, thumb_down: bool) -> void:
		var tt: float = float(FingerMap.CFG.index_touch) if trigger_touch else 0.0
		touch = move_toward(touch, tt, float(FingerMap.CFG.index_touch_rate) * dt)
		var th: float = float(FingerMap.CFG.thumb_down) if thumb_down else float(FingerMap.CFG.thumb_up)
		thumb = move_toward(thumb, th, float(FingerMap.CFG.thumb_rate) * dt)
	## [grip-finger curl, index curl] from the raw axes + this hand's eased touch
	func fingers(grip: float, trigger: float, has_touch: bool) -> Vector2:
		var idx: float = FingerMap.index_curl(trigger, touch) if has_touch else trigger
		return Vector2(FingerMap.grip_fingers(grip), idx)

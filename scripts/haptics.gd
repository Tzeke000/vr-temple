class_name Haptics
## A small haptic VOCABULARY (research 10-23 §2.4) — VR only, scaled by Settings ▸ Comfort ▸ Haptics:
##   grab (heavier = stronger + longer) · release · menu click · build action (fix / glue / make)
##   · climbing hold grab · the clap already lives in rig_xr. Desktop rigs ignore all of it.
## (finish6a-1114, 6A item 8) BONELAB'S PALETTE (research/bonelab_hands_blunt_2026-11-13.md §A.6, the Haptor on its player
## rig): every event is a (seconds, Hz, amplitude) — HITS are LOW thumps (140–155 Hz), UI CLICKS lower still (40–60 Hz), TAPS
## high (230 Hz). `profile(event)` is the table, `play(side, event, k)` plays one (k × its amplitude), `hit(side, a)` is
## Haptic_Hit: a < 0.25 → one short thump, a ≥ 0.25 → a 0.2 s 200 Hz buzz at a. ONE module: rig_xr.haptic does the device
## call + the Comfort ▸ Haptics scale; nothing else talks to the controller. Switch: IRIS_HITHAPTIC=0 → the old _feel pulse.

## event → [seconds, Hz, amplitude] (BONELAB Haptor fields; "hit" amplitude is the caller's a)
const PROFILES := {
	"pulse": [0.04, 300.0, 1.0],       ## default pulse
	"click_down": [0.04, 60.0, 0.45],  ## a button going down
	"click_up": [0.025, 40.0, 0.25],   ## …and coming back up
	"tap": [0.05, 230.0, 0.25],        ## a light touch
	"knock": [0.25, 140.0, 0.75],      ## a knock (a heavy contact)
	"hit": [0.04, 155.0, 1.0],         ## a small hit: one short low thump at the hit's amplitude
	"hit_buzz": [0.2, 200.0, 1.0],     ## a hard hit (a ≥ HIT_SPLIT): 0.2 s at 200 Hz at the hit's amplitude
}
const HIT_SPLIT := 0.25        ## BONELAB Haptic_Hit: below → one SENDHAPTIC tick, at/above → the decaying buzz
const CLIP_V := 4.0            ## m/s of Δv for a full-amplitude hit when a prop names none (BONELAB velocityClipSplit, most
                               ## guns/mags/bricks/planks = 3–4); a prop may carry `clip_v` (property or meta) of its own
static var hit_on := OS.get_environment("IRIS_HITHAPTIC") != "0"
static var sent: Array = []     ## (tests) the last pulses sent: [{side, amp, secs, hz, ev}] — newest last, ≤ 32

static func _rig():
	var w = Net.world
	return w.player if w and w.player and w.player.has_method("haptic") else null

static func pulse(side: String, amp: float, secs: float, freq := 0.0, ev := "") -> void:
	sent.append({"side": side, "amp": amp, "secs": secs, "hz": freq, "ev": ev})
	if sent.size() > 32: sent.pop_front()
	var r = _rig()
	if r: r.haptic(side, amp, secs, freq)

## the palette entry for `event` with amplitude × k → {secs, hz, amp} (pure: tests read it)
static func profile(event: String, k := 1.0) -> Dictionary:
	var p: Array = PROFILES.get(event, PROFILES.pulse)
	return {"secs": float(p[0]), "hz": float(p[1]), "amp": clampf(float(p[2]) * k, 0.0, 1.0)}

static func play(side: String, event: String, k := 1.0) -> void:
	var p := profile(event, k)
	pulse(side, p.amp, p.secs, p.hz, event)

## BONELAB Haptic_Hit(a): a = clamp01(Δv / clip_v). Small → one low thump; hard → the 0.2 s 200 Hz buzz (OpenXR has no
## decaying envelope, so the coroutine's decay is the buzz's own length). → the profile used (tests)
static func hit_profile(a: float) -> Dictionary:
	a = clampf(a, 0.0, 1.0)
	return profile("hit_buzz" if a >= HIT_SPLIT else "hit", a)

static func hit(side: String, a: float) -> void:
	var p := hit_profile(a)
	pulse(side, p.amp, p.secs, p.hz, "hit")

## a hit's amplitude from its Δv (the prop's own velocity change) and the prop's clip speed
static func hit_amp(dv: float, clip_v := CLIP_V) -> float:
	return clampf(dv / maxf(clip_v, 0.1), 0.0, 1.0)

static func clip_of(p) -> float:
	if p == null: return CLIP_V
	var c = p.get("clip_v") if p is Object else null
	if c == null and p is Object and p.has_meta("clip_v"): c = p.get_meta("clip_v")
	return float(c) if c != null and float(c) > 0.0 else CLIP_V

## the hands HOLDING prop p ("L"/"R", both on a two-hand hold) — BONELAB: every hand on the thing feels its hit
static func holding_sides(p) -> Array:
	var out: Array = []
	if p == null or not p.has_method("is_picked_up") or not p.is_picked_up(): return out
	var d = p.get("_grab_driver")
	var grabs: Array = []
	if d != null and is_instance_valid(d):
		if d.get("primary") != null: grabs.append(d.primary)
		if d.get("secondary") != null: grabs.append(d.secondary)
	for g in grabs:
		if g == null or not is_instance_valid(g): continue
		var by = g.get("by")
		var s := _side_of(by)
		if s != "" and not out.has(s): out.append(s)
	if out.is_empty() and p.has_method("get_picked_up_by_controller"):
		var s2 := _side_of(p.get_picked_up_by_controller())
		if s2 != "": out.append(s2)
	return out

static func _side_of(n) -> String:
	var x = n
	while x != null and is_instance_valid(x) and x is Node:
		if x is XRController3D: return "L" if str((x as XRController3D).tracker).begins_with("left") else "R"
		x = (x as Node).get_parent()
	return ""

static func grab(side: String, kg: float) -> void:
	pulse(side, clamp(0.25 + kg / 25.0, 0.25, 1.0), clamp(0.03 + kg / 400.0, 0.03, 0.12), 0.0, "grab")

static func release(side: String) -> void:
	pulse(side, 0.15, 0.025, 0.0, "release")

## a button press: BONELAB's low click-down (60 Hz) — was a flat 0.3 × 20 ms at the runtime's default frequency
static func click() -> void:
	play("R", "click_down")

static func build() -> void:
	pulse("R", 0.55, 0.06, 0.0, "build"); pulse("L", 0.35, 0.04, 0.0, "build")

class_name StrobeComfort
## STROBE COMFORT (stage-1105, Zeke 11-04 headset: the EDM stage strobes were "crazy"). Settings ▸ Comfort ▸ Stage strobes:
##   off    — no strobes; the kick drives brightness at ¼ and slew-limited (a full kick swings the lights < 10 %: no flash)
##   gentle — strobes capped at 2 Hz (< 3 flashes/s with the kick on top), softer (never full-white full-field), slew-limited kick pulse
##   full   — DEFAULT (Zeke 11-05): the full show (the DJ / desk strobe up to 16 Hz). A sign at the roof lift-pad arrival
##            shows where to turn it down (Settings ▸ Comfort ▸ Stage strobes — stage_tower.gd strobe sign)
## Why 3 Hz: WCAG 2.3.1 "Three Flashes or Below Threshold" — nothing flashes more than three times in any one-second
## period; Ofcom / Harding broadcast guidance uses the same limit (research/stage_1105_research.md). A "flash" there = a
## pair of opposing changes in relative luminance of ≥ 10 %, so a kick that pulses the lights 0→1→0 eight times a second
## counts too, not just the strobe button — hence the slew limiter on the pulse, not only the strobe rate.
const MODES := ["off", "gentle", "full"]
const DEFAULT := "full"            ## Zeke 11-05: new players get the FULL SHOW; the stage-entry sign says where to change it
const GENTLE_MAX_HZ := 2.0           ## a margin under 3: with the kick pulse on top the worst 1 s window measured 3.0 at 2.5 Hz (unit)
const OFF_RISE_S := 0.33             ## off: 0→1 in ≥ 1/3 s and back ⇒ a full swing ≤ 1.5 Hz
const GENTLE_RISE_S := 0.17          ## gentle: 0→1 in ≥ 1/6 s and back ⇒ ≤ 3 swings/s
const FLASH_STEP := 0.10             ## WCAG: ≥ 10 % relative luminance change is a transition

static func mode() -> String:
	var ml := Engine.get_main_loop() as SceneTree
	var st: Node = ml.root.get_node_or_null("Settings") if ml else null      # (no autoload identifier: unit suites load this bare)
	var m = st.get_value("comfort", "strobe") if st else null
	return m if m in MODES else DEFAULT

## the strobe rate the stage may use for a requested rate (0 = no strobe at all)
static func strobe_hz(m: String, requested: float) -> float:
	match m:
		"off": return 0.0
		"gentle": return minf(requested, GENTLE_MAX_HZ)
	return requested

## the flash value (0..1) at time t for a strobe at hz: full = 35 % duty hard flash; gentle = a soft half-height sine-ish pulse
static func flash(m: String, t: float, hz: float) -> float:
	if hz <= 0.0 or m == "off": return 0.0
	var ph := fmod(t * hz, 1.0)
	if m == "gentle": return 0.5 * (0.5 - 0.5 * cos(ph * TAU))
	return 1.0 if ph < 0.35 else 0.0

## how much of the kick pulse drives brightness: off = a quarter (a full kick swings the lights < 10 %: not a "flash" at all)
static func kick_gain(m: String) -> float:
	return 0.25 if m == "off" else 1.0

## slew-limit a 0..1 pulse (the kick) so the brightness it drives can't flash faster than the mode allows
static func limit(m: String, prev: float, target: float, dt: float) -> float:
	if m == "full": return target
	var rate := 1.0 / (OFF_RISE_S if m == "off" else GENTLE_RISE_S)
	return prev + clampf(target - prev, -rate * dt, rate * dt)

## (strobe-1110) the GENTLE promise BY CONSTRUCTION. The rate caps above leave the SUM unguarded: the idle beat pulse swings
## the lights ~15 % at 2 Hz on its own (2 flashes/s), and the strobe's onset adds a step at an arbitrary phase — the land
## run 11-10 measured exactly 3.0. The governor watches the brightness it lets out with the meter's own transition rule
## and refuses a transition that would make more than MAX_TRANS in any GOV_WINDOW (it holds the light just inside the 10 %
## band until the window frees). 5 transitions = 2.5 flashes/s, and the window is 0.1 s wider than WCAG's 1 s so the 60 Hz
## meter's resampling can't sneak a 6th in. Fed in every mode (so it knows the recent history); clamps only when told to.
const GOV_MAX_TRANS := 5
const GOV_WINDOW := 1.1
class Governor extends RefCounted:
	var ext := -1.0
	var dir := 0
	var trans: Array = []
	var held := 0                     ## frames clamped (diagnostics)
	func step(v: float, t: float, enforce: bool) -> float:
		if ext < 0.0:
			ext = v; return v
		while not trans.is_empty() and t - float(trans[0]) >= GOV_WINDOW: trans.pop_front()
		var full: bool = enforce and trans.size() >= GOV_MAX_TRANS
		var o := v
		var e := ext
		if dir == 1: e = maxf(e, o)
		elif dir == -1: e = minf(e, o)
		if dir != -1 and o <= e - FLASH_STEP:
			if full: o = e - FLASH_STEP + 0.005; held += 1
			else: trans.append(t); dir = -1; ext = o; return o
		elif dir != 1 and o >= e + FLASH_STEP:
			if full: o = e + FLASH_STEP - 0.005; held += 1
			else: trans.append(t); dir = 1; ext = o; return o
		ext = e
		return o

## (tests + the stage's live meter) WCAG-style flash count: transitions = reversals after a ≥ 10 % swing; a flash = 2 of them.
## Returns the worst flashes in any 1 s window of a uniformly-sampled 0..1 series.
static func max_flashes_per_s(series: PackedFloat32Array, dt: float) -> float:
	var trans: Array = []             # times of transitions (direction reversals after a ≥ 10 % swing)
	if series.is_empty(): return 0.0
	var ext := series[0]; var dir := 0
	for i in range(1, series.size()):
		var v := series[i]
		if dir == 1: ext = maxf(ext, v)
		elif dir == -1: ext = minf(ext, v)
		if dir != -1 and v <= ext - FLASH_STEP:
			trans.append(i * dt); dir = -1; ext = v
		elif dir != 1 and v >= ext + FLASH_STEP:
			trans.append(i * dt); dir = 1; ext = v
	var worst := 0; var j := 0
	for i in trans.size():
		while trans[i] - trans[j] >= 1.0: j += 1
		worst = max(worst, i - j + 1)
	return worst / 2.0

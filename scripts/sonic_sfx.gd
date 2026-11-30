extends RefCounted
## SONIC-1 sounds — all SYNTHESIZED here, once, at load (no asset, nothing to licence; credited in props/sonic_cannon/ASSETS.md).
##  · whine(): the charge — a looped energy hum (fundamental + detuned partials + a little noise shimmer); the gun raises its
##    pitch_scale 0.6 → 2.0 and its level as the charge builds ⇒ the rising whine.
##  · boom(): the release — a supersonic BOOM (a sharp N-wave crack into a low noise burst, ~0.6 s) layered with a deeper
##    ENERGY PULSE (a 90 → 32 Hz sine sweep with a soft second harmonic, ~0.9 s).
##  · click(): the dry trigger on an empty cell.
##  · thud(): the ball striking something (a dull low thump).
## (d7b-sounds-1115, list: 7B) the REAL charge + blast (Freesound picks, assets/sfx/real_1115/ASSETS.md) replace the synthesized
## whine-while-charging and the boom: real_charge() is a 1.53 s rising charge = CHARGE_FULL_S (1.5 s) — the gun plays it from
## its charge time, so it peaks as the gun fires itself; the synthesized whine stays only for the wind-down after a release.
## The thud + the dry click stay synthesized.
const CHARGE_FILE := "res://assets/sfx/real_1115/energy_charge.ogg"
const BOOM_FILE := "res://assets/sfx/real_1115/sonic_boom.ogg"
static func real_charge() -> AudioStream: return load(CHARGE_FILE)
static func real_boom() -> AudioStream: return load(BOOM_FILE)
const RATE := 22050
static var _whine: AudioStreamWAV
static var _boom: AudioStreamWAV
static var _click: AudioStreamWAV
static var _thud: AudioStreamWAV

static func _wav(data: PackedByteArray, loop := false, n := 0) -> AudioStreamWAV:
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = RATE; w.stereo = false; w.data = data
	if loop: w.loop_mode = AudioStreamWAV.LOOP_FORWARD; w.loop_begin = 0; w.loop_end = n
	return w

static func whine() -> AudioStreamWAV:
	if _whine: return _whine
	var f0 := 220.0; var n := int(RATE / f0) * 110                 # a whole number of periods ⇒ a seamless loop (~0.5 s)
	var d := PackedByteArray(); d.resize(n * 2)
	var rng := RandomNumberGenerator.new(); rng.seed = 3; var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.3
		var y := 0.5 * sin(TAU * f0 * t) + 0.25 * sin(TAU * f0 * 2.0 * t) + 0.12 * sin(TAU * f0 * 3.0 * t) + 0.08 * lp
		y *= 0.85 + 0.15 * sin(TAU * 20.0 * t)                     # (a 20 Hz flutter: energy, not a test tone)
		d.encode_s16(i * 2, int(clampf(y * 0.8, -1.0, 1.0) * 32000.0))
	_whine = _wav(d, true, n)
	return _whine

static func boom() -> AudioStreamWAV:
	if _boom: return _boom
	var n := int(RATE * 0.95)
	var d := PackedByteArray(); d.resize(n * 2)
	var rng := RandomNumberGenerator.new(); rng.seed = 5; var lp := 0.0; var lp2 := 0.0; var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var crack := 0.0
		if t < 0.012: crack = (1.0 - 2.0 * t / 0.012)               # the N-wave: a jump up, a linear fall through zero, a jump back
		var x := rng.randf_range(-1.0, 1.0)
		lp += (x - lp) * 0.08; lp2 += (lp - lp2) * 0.15                # low rumble noise
		var rumble := lp2 * 6.0 * exp(-t * 5.0) * minf(t / 0.004, 1.0)
		var f := 32.0 + 58.0 * exp(-t * 4.0)                           # the energy pulse 90 → 32 Hz
		ph += TAU * f / RATE
		var pulse := (sin(ph) + 0.3 * sin(2.0 * ph)) * exp(-t * 3.2) * minf(t / 0.02, 1.0)
		var y := 0.9 * crack + 0.6 * rumble + 0.75 * pulse
		d.encode_s16(i * 2, int(clampf(y, -1.0, 1.0) * 32000.0))
	_boom = _wav(d)
	return _boom

static func click() -> AudioStreamWAV:
	if _click: return _click
	var n := int(RATE * 0.05); var d := PackedByteArray(); d.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		d.encode_s16(i * 2, int(clampf(sin(TAU * 1800.0 * t) * exp(-t * 160.0) * 0.6, -1.0, 1.0) * 32000.0))
	_click = _wav(d)
	return _click

static func thud() -> AudioStreamWAV:
	if _thud: return _thud
	var n := int(RATE * 0.35); var d := PackedByteArray(); d.resize(n * 2)
	var rng := RandomNumberGenerator.new(); rng.seed = 9; var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.12
		var y := (0.7 * sin(TAU * 70.0 * t) + 2.5 * lp) * exp(-t * 11.0)
		d.encode_s16(i * 2, int(clampf(y, -1.0, 1.0) * 32000.0))
	_thud = _wav(d)
	return _thud

extends RefCounted
## TOUCH GRADES (Zeke 10-26: "there should be a real difference between feeling something / caressing it, tapping it / poking it,
## slapping it lightly, hard … if I just tap your hand it shouldn't seem like I'm hurting you"). One classifier for every
## hand contact — player↔player hands, a player's hand on MY eye / clamps — so the sound you hear, the buzz you feel and
## what I feel all agree. Inputs are physical: how fast the hand CLOSES on the surface (normal speed), how fast it SLIDES
## along it (tangential), which part of the hand (fingertip / palm / fist — from the shown gesture) and how long it stays.
##   caress     sliding gently while in contact (C-tactile "pleasant touch" peaks at stroking ~1–10 cm/s — Löken et al. 2009,
##              Nature Neuroscience; we accept 1–40 cm/s) for ≥ 0.25 s
##   touch      arriving slower than 0.15 m/s (a hand laid on, a rest)
##   poke       a FINGERTIP arriving 0.15–1.2 m/s
##   tap        a hand arriving 0.15–1.2 m/s
##   light_slap an open hand 1.2–2.5 m/s
##   slap       an open hand 2.5–5 m/s
##   hit        ≥ 5 m/s, or a FIST ≥ 2.5 m/s (a punch)      [the 1.2/2.5/5 m/s splits are my estimates of hand speeds for
##              a tap / a playful slap / a real one — tune with Zeke's hands; the ORDER is the point]
## Use: const TouchGrade = preload("res://scripts/touch_grade.gd")

const GRADES := ["touch", "caress", "poke", "tap", "light_slap", "slap", "hit"]
const CARESS_MIN_S := 0.25

## the grade of a contact's ARRIVAL. v_norm = closing speed (m/s, ≥ 0), area = "tip" | "palm" | "fist"
static func arrival(v_norm: float, area: String) -> String:
	if v_norm < 0.15: return "touch"
	if area == "fist" and v_norm >= 2.5: return "hit"
	if v_norm >= 5.0: return "hit"
	if v_norm < 1.2: return "poke" if area == "tip" else "tap"
	if area == "tip": return "poke"            # (a fingertip jab stays a poke until it's a hit)
	return "light_slap" if v_norm < 2.5 else "slap"

## is an ongoing contact a caress? (sliding gently, long enough)
static func is_caress(v_tan: float, v_norm: float, held_s: float) -> bool:
	return held_s >= CARESS_MIN_S and v_tan >= 0.01 and v_tan <= 0.4 and absf(v_norm) < 0.25

## which part of the hand from the shown VRChat gesture (gestures.gd): FingerPoint / HandGun = a fingertip, Fist = a fist
static func area_of(gesture: int) -> String:
	match gesture:
		3, 6: return "tip"
		1: return "fist"
	return "palm"

## how it should FEEL: haptic amplitude + duration, which sound and how loud (dB)
static func feel(grade: String, v: float) -> Dictionary:
	match grade:
		"touch": return {"amp": 0.08, "dur": 0.04, "sound": "", "db": -80.0}
		"caress": return {"amp": 0.05, "dur": 0.1, "sound": "brush", "db": -30.0}
		"poke": return {"amp": 0.15, "dur": 0.03, "sound": "tap", "db": lerpf(-28.0, -18.0, clampf(v / 1.2, 0.0, 1.0))}
		"tap": return {"amp": 0.2, "dur": 0.04, "sound": "tap", "db": lerpf(-24.0, -14.0, clampf(v / 1.2, 0.0, 1.0))}
		"light_slap": return {"amp": 0.45, "dur": 0.06, "sound": "slap", "db": lerpf(-14.0, -8.0, clampf((v - 1.2) / 1.3, 0.0, 1.0))}
		"slap": return {"amp": 0.75, "dur": 0.09, "sound": "slap", "db": lerpf(-7.0, -2.0, clampf((v - 2.5) / 2.5, 0.0, 1.0))}
		"hit": return {"amp": 1.0, "dur": 0.12, "sound": "smack", "db": 0.0}
	return {"amp": 0.0, "dur": 0.0, "sound": "", "db": -80.0}

## HAND SPEED for grading (10-27, spec P1 "light taps on Iris sound like heavy smacks" — the ROOT CAUSE): a hand's pose
## changes once per RENDERED frame while physics ticks at 90 Hz, so a one-tick difference reads 0, 0, then 2–3× the real
## speed whenever the frame rate is below the tick rate (72 Hz Quest, a dropped frame). Measured in the sim: a 0.4 m/s tap
## read 1.2–2.9 m/s ⇒ graded light_slap/slap. The speed over a short window (≥ 60 ms of ticks) is the real one.
## (xb8b-1120, DEPLOY 8B xr/body T1–T3) …and the window must be WALL time for a TRACKED pose. A slow frame does not get its
## physics ticks back: measured on the merged 8B build in the sim, ~3 ticks × 13.9 ms = 42 ms of physics time per ~95 ms
## rendered frame, so "metres per PHYSICS second" read a 0.4 m/s tap as 1.0–2.5 m/s and a 3 m/s slap as 4–5 m/s (a hit) —
## worse the slower the frame (a PASSING run of the same build read the tap at 1.16 — just under the 1.2 line). The hand moves in real time; its
## speed is the displacement between rendered frames ÷ the real time between them
## (godot-engine-pitfalls: "sample controller poses per rendered frame", "time gates on physics time crawl under hitches").
## add(delta, p) = physics-time window (scripted/deterministic callers); add(delta, p, wall_s, frame) = the wall-clock window,
## ONE sample per rendered frame (Engine.get_process_frames(): every physics tick of one frame sees the same pose, so the
## repeats carry no time), stamped with the wall time of that frame's first tick.
class Speed:
	var window := 0.06
	var _t := PackedFloat64Array()
	var _p := PackedVector3Array()
	var _now := 0.0
	var _v := Vector3.ZERO
	var _frame := -1
	## feed one physics tick (its delta + where the hand is now); returns the velocity over the last `window` seconds
	func add(delta: float, p: Vector3, wall_s := -1.0, frame := -1) -> Vector3:
		if wall_s >= 0.0:
			if frame >= 0 and frame == _frame: return _v
			_frame = frame; _now = wall_s
		else:
			_now += delta
		_t.append(_now); _p.append(p)
		while _t.size() > 2 and _now - _t[1] >= window:
			_t.remove_at(0); _p.remove_at(0)
		var dt: float = _now - _t[0]
		_v = (_p[_p.size() - 1] - _p[0]) / dt if dt > 1e-4 else Vector3.ZERO
		return _v

static var _tap: AudioStreamWAV
static var _brush: AudioStreamWAV

## a soft knuckle/fingertip knock: a muffled low click, 50 ms
static func tap_stream() -> AudioStreamWAV:
	if _tap: return _tap
	_tap = _synth(0.05, func(t: float, noise: float, lp: float) -> float:
		return lp * exp(-t * 140.0) * 0.6 + sin(TAU * 230.0 * t) * exp(-t * 90.0) * 0.5, 0.15)
	return _tap

## skin/fabric brushing: soft filtered noise with a gentle swell, 0.3 s
static func brush_stream() -> AudioStreamWAV:
	if _brush: return _brush
	_brush = _synth(0.3, func(t: float, noise: float, lp: float) -> float:
		return lp * sin(PI * t / 0.3) * 0.5, 0.06)
	return _brush

static func _synth(secs: float, f: Callable, lp_k: float) -> AudioStreamWAV:
	var rate := 22050; var n := int(rate * secs)
	var data := PackedByteArray(); data.resize(n * 2)
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var nz := rng.randf_range(-1.0, 1.0)
		lp = lp + lp_k * (nz - lp)
		data.encode_s16(i * 2, int(clampf(float(f.call(t, nz, lp)), -1.0, 1.0) * 32000))
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = rate; w.stereo = false; w.data = data
	return w

## play the grade's sound at a point
static func play_at(parent: Node, at: Vector3, grade: String, v: float) -> void:
	var fl := feel(grade, v)
	if fl.sound == "" or parent == null: return
	var p := AudioStreamPlayer3D.new(); p.bus = "SFX"
	match str(fl.sound):
		"tap": p.stream = tap_stream()
		"brush": p.stream = brush_stream()
		_: p.stream = ClapSound.stream()
	p.volume_db = float(fl.db)
	p.pitch_scale = randf_range(0.92, 1.08) * (0.8 if fl.sound == "smack" else 1.0)
	parent.add_child(p); p.global_position = at
	p.play()
	p.finished.connect(p.queue_free)

class_name Countdown extends Node
## (d7a-calib-1115) THE ONE COUNTDOWN for every timed prompt (Zeke 11-14 answer 2: "10 s per step WITH a countdown + beeps on
## the last 3 s — same for similar timed prompts"): the body calibration's 7 steps, the per-session floor prompt, and later the
## FBT pose (7B). A BIG NUMBER in front of the eyes, a SOFT TICK each second, a BEEP (+ a buzz in both hands) on 3-2-1 and a
## CONFIRM CHIME at the end (or when the prompt finishes early, e.g. the floor got its reading).
##   var cd := Countdown.make(rig)          # a child of the rig; uses rig.camera / rig.show_notice / rig.haptic when it has them
##   var r: String = await cd.run("CALIBRATE 1/7: stand tall", 10.0, func(t): sample(t), func(): return cancelled)
##   → "done" | "early" (done_early returned true) | "cancel" (cancelled returned true; no chime)
## schedule() is the pure timeline (harness/unit/calib7a_unit.gd): for a 10 s prompt ticks at 1–6 s, beeps at 7, 8, 9 s, chime at 10.

const TICK_DB := -24.0             ## the soft per-second tick (quiet: it must not nag) — Zeke judges these in the headset
const BEEP_DB := -8.0              ## 3-2-1 (the old calibration beep level)
const CHIME_DB := -6.0             ## done
const BEEPS := 3

var rig: Node = null
var ticks := 0                     ## (tests) counted over this node's life
var beeps := 0
var chimes := 0
var showing := -1                  ## (tests) the big number now shown (-1 = none)
var _label: Label3D = null
static var _snd := {}              ## kind → AudioStreamWAV, built once

static func make(owner: Node) -> Countdown:
	var c := Countdown.new(); c.name = "Countdown"; c.rig = owner
	owner.add_child(c)
	return c

## the cues a prompt of `total` s plays between t_prev (exclusive) and t_now (inclusive): [{"k": "tick"|"beep"|"chime", "at": s}]
static func schedule(total: float, t_prev: float, t_now: float) -> Array:
	var out := []
	var n := int(round(total))
	for s in range(1, n + 1):
		if float(s) <= t_prev or float(s) > t_now: continue
		var left := n - s
		if left == 0: out.append({"k": "chime", "at": s})
		elif left <= BEEPS: out.append({"k": "beep", "at": s})
		else: out.append({"k": "tick", "at": s})
	return out

## the number on screen at t: whole seconds left, never 0 while running
static func shown_at(total: float, t: float) -> int:
	return maxi(int(ceil(total - t)), 1)

func run(title: String, total: float, sample: Callable = Callable(), cancelled: Callable = Callable(), done_early: Callable = Callable()) -> String:
	var t0 := Time.get_ticks_msec(); var t_prev := 0.0; showing = -1
	_show_number(shown_at(total, 0.0)); _notice(title)
	while true:
		await get_tree().physics_frame
		if not is_inside_tree(): return "cancel"
		if cancelled.is_valid() and bool(cancelled.call()):
			_hide(); return "cancel"
		var t := (Time.get_ticks_msec() - t0) / 1000.0
		if sample.is_valid(): sample.call(minf(t, total))
		if done_early.is_valid() and bool(done_early.call()):
			_cue("chime"); _hide(); return "early"
		for e in schedule(total, t_prev, t): _cue(str(e["k"]))
		t_prev = t
		if t >= total: break
		var n := shown_at(total, t)
		if n != showing: _show_number(n); _notice(title)
	_hide()
	return "done"

func _cue(k: String) -> void:
	match k:
		"tick": ticks += 1
		"beep": beeps += 1
		"chime": chimes += 1
	_play(k)
	if rig and rig.has_method("haptic") and k != "tick":
		var amp := 0.5 if k == "chime" else 0.3; var secs := 0.12 if k == "chime" else 0.05
		rig.haptic("L", amp, secs); rig.haptic("R", amp, secs)

func _play(k: String) -> void:
	if DisplayServer.get_name() == "headless" and OS.get_environment("IRIS_COUNTDOWN_SOUND") != "1": return
	var pl := AudioStreamPlayer.new(); pl.stream = sound(k); pl.bus = "SFX"
	pl.volume_db = {"tick": TICK_DB, "beep": BEEP_DB, "chime": CHIME_DB}[k]
	add_child(pl); pl.play(); pl.finished.connect(pl.queue_free)

## the three cues, synthesised (no asset): tick = 25 ms 1.6 kHz click · beep = 120 ms 880 Hz · chime = 1320 → 1760 Hz, 0.35 s
static func sound(k: String) -> AudioStreamWAV:
	if _snd.has(k): return _snd[k]
	var rate := 22050
	var parts: Array = {"tick": [[1600.0, 0.025]], "beep": [[880.0, 0.12]], "chime": [[1320.0, 0.15], [1760.0, 0.2]]}[k]
	var data := PackedByteArray()
	for p in parts:
		var n := int(rate * float(p[1])); var off := data.size(); data.resize(off + n * 2)
		for j in n:
			var env := minf(1.0, minf(j / 100.0, (n - j) / 400.0))
			data.encode_s16(off + j * 2, int(sin(TAU * float(p[0]) * j / rate) * env * 9000.0))
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = rate; w.stereo = false; w.data = data
	_snd[k] = w
	return w

func _notice(title: String) -> void:
	if rig and rig.has_method("show_notice"): rig.show_notice(title, 1.6)

func _show_number(n: int) -> void:
	showing = n
	var cam = rig.get("camera") if rig else null
	if cam == null or not (cam is Node3D) or not is_instance_valid(cam): return
	if _label == null or not is_instance_valid(_label):
		_label = Label3D.new(); _label.name = "CountdownNumber"; TextBoard.exempt(_label, "hud")   # (on my camera: a HUD, not world text)
		_label.font_size = 160; _label.pixel_size = 0.0012; _label.outline_size = 24
		_label.modulate = Color(1, 1, 1, 0.92); _label.outline_modulate = Color(0, 0, 0, 0.7)
		_label.no_depth_test = true; _label.fixed_size = false; _label.render_priority = 10
		_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		_label.position = Vector3(0, 0.12, -0.9)               # a little above the hint line, 0.9 m ahead
		cam.add_child(_label)
	_label.text = str(n); _label.visible = true
	_label.modulate = Color(1, 0.55, 0.3, 0.95) if n <= BEEPS else Color(1, 1, 1, 0.92)   # the beeping seconds turn warm

func _hide() -> void:
	showing = -1
	if _label and is_instance_valid(_label): _label.visible = false

func _exit_tree() -> void:
	if _label and is_instance_valid(_label): _label.queue_free()

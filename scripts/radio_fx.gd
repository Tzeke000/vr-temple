extends Node
## IRIS'S IN-EAR COMM SOUNDS LIKE A RADIO (irisbody-1105, docket I7; Zeke 11-04 22:45: "should SOUND like an intercom" —
## so it's clearly not her voice in the air). Lives under Iris's remote avatar on a LISTENER's client (remote_avatar.gd);
## only while her comm is on (she's out of earshot) does her voice go through it:
##  · the "IrisRadio" bus (→ Voice, so every voice volume/capture still applies): a 300 Hz high-pass + 3400 Hz low-pass
##    (telephone/two-way-radio band) — IIR filters: NO added latency;
##  · light CRACKLE + hiss under her words only while she's transmitting (sparse pops, ~−40 dB hiss);
##  · a squelch CLICK when her transmission starts and ends —
##  · and the other direction: a click when MY OWN mic opens/closes while she's on comm (I'm keyed up to her; her ears
##    hear me through her intercom, the bot side is untouched, so her speech-to-text gets my clean voice).
## Settings ▸ Audio "Intercom radio sound" (audio/iris_comm_radio, default on).
const BUS := "IrisRadio"
const HP_HZ := 300.0
const LP_HZ := 3400.0
const MAKEUP_DB := 2.9               ## the two filters cost 2.9 dB at 1 kHz (measured, radio_fx_unit R2): in band = the plain comm
const HISS_DB := -42.0
const POP_PER_S := 7.0
const CLICK_DB := -16.0
const HANG_S := 0.25                 ## a pause shorter than this isn't the end of a transmission

var on := false                      ## her comm (in-ear) mode, set by remote_avatar
var _ra                              ## the remote avatar (voice_level())
var _noise: AudioStreamPlayer
var _gen: AudioStreamGeneratorPlayback
var _click: AudioStreamPlayer
var _tx := false; var _tx_quiet := 0.0
var _me_tx := false; var _me_quiet := 0.0
var _gate := 0.0
var _rng := RandomNumberGenerator.new()
var clicks := 0                      ## (tests) how many clicks played

static func ensure_bus() -> int:
	var i := AudioServer.get_bus_index(BUS)
	if i != -1: return i
	AudioServer.add_bus()
	i = AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, BUS)
	AudioServer.set_bus_send(i, "Voice" if AudioServer.get_bus_index("Voice") != -1 else "Master")
	var hp := AudioEffectHighPassFilter.new(); hp.cutoff_hz = HP_HZ; hp.db = AudioEffectFilter.FILTER_12DB
	var lp := AudioEffectLowPassFilter.new(); lp.cutoff_hz = LP_HZ; lp.db = AudioEffectFilter.FILTER_12DB
	var amp := AudioEffectAmplify.new(); amp.volume_db = MAKEUP_DB
	for e in [hp, lp, amp]: AudioServer.add_bus_effect(i, e)       # (Godot's distortion cost ~8 dB in band: measured, dropped)
	return i

static func enabled() -> bool:
	var v = Settings.get_value("audio", "iris_comm_radio")
	return v == null or bool(v)

func setup(ra) -> void:
	_ra = ra; name = "RadioFX"
	ensure_bus()
	_noise = AudioStreamPlayer.new(); _noise.bus = BUS; _noise.name = "Crackle"
	var g := AudioStreamGenerator.new(); g.mix_rate = 22050.0; g.buffer_length = 0.15
	_noise.stream = g; add_child(_noise)
	_click = AudioStreamPlayer.new(); _click.bus = BUS; _click.name = "Click"; _click.stream = click_wav(); add_child(_click)

## a squelch click: 7 ms of a decaying 2.4 kHz burst + a pinch of noise (pure: unit-tested)
static func click_wav() -> AudioStreamWAV:
	var rate := 22050; var n := int(rate * 0.012)
	var b := PackedByteArray(); b.resize(n * 2)
	var rng := RandomNumberGenerator.new(); rng.seed = 1105
	for k in n:
		var t := float(k) / rate
		var env := exp(-t / 0.0025)
		var s := (sin(TAU * 2400.0 * t) * 0.7 + rng.randf_range(-0.3, 0.3)) * env * 0.9
		b.encode_s16(k * 2, int(clampf(s, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = rate; w.stereo = false; w.data = b
	return w

func set_on(v: bool) -> void:
	if v == on: return
	on = v
	if on and enabled():
		if not _noise.playing: _noise.play(); _gen = _noise.get_stream_playback()
	else:
		_noise.stop(); _gen = null; _tx = false; _me_tx = false; _gate = 0.0

func click() -> void:
	clicks += 1
	_click.volume_db = CLICK_DB + clampf(float(Settings.get_value("audio", "iris_comm_db")), -40.0, 0.0) + 14.0   # (follows the comm volume)
	_click.play()

func _process(delta: float) -> void:
	if not on or not enabled() or _ra == null: return
	# her transmission: start / end (with a hang so a breath isn't a key-up)
	var talking: bool = _ra.voice_level() > 0.02
	if talking:
		_tx_quiet = 0.0
		if not _tx: _tx = true; click()
	elif _tx:
		_tx_quiet += delta
		if _tx_quiet > HANG_S: _tx = false; click()
	# MY mic, keyed up to her while she's on comm
	var mine: bool = Voice.talking and Voice.active
	if mine:
		_me_quiet = 0.0
		if not _me_tx: _me_tx = true; click()
	elif _me_tx:
		_me_quiet += delta
		if _me_quiet > HANG_S: _me_tx = false; click()
	_gate = move_toward(_gate, 1.0 if _tx else 0.0, delta * 8.0)
	_fill()

func _fill() -> void:
	if _gen == null: return
	var n := _gen.get_frames_available()
	if n <= 0: return
	var hiss := db_to_linear(HISS_DB) * _gate
	var p_pop := POP_PER_S / 22050.0 * _gate
	var buf := PackedVector2Array(); buf.resize(n)
	var pop := 0.0
	for k in n:
		if _rng.randf() < p_pop: pop = _rng.randf_range(0.02, 0.06) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var s := _rng.randf_range(-1.0, 1.0) * hiss + pop
		pop *= 0.82
		buf[k] = Vector2(s, s)
	_gen.push_buffer(buf)

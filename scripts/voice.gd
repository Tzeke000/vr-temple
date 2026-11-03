extends Node
## Voice — autoload. Proximity voice chat over the existing ENet session (TwoVoIP/Opus, MIT).
## Mic → TwoVoipMic (RNNoise denoise, NO auto-gain so a yell stays louder than a whisper) →
## Opus packets → server → every other player → that speaker's RemoteAvatar AudioStreamPlayer3D
## (TwoVoipSpeaker). Distance: inverse-distance falloff, silent beyond MAX_HEAR_M. Echo: the
## player sits on the "Voice" bus and Godot's Area3D reverb sends it to a reverb bus when the
## TALKER is inside a reverb zone (big halls echo, a yell echoes more because it's louder).
## Open-mic by default (voice activated); push-to-talk = Settings ▸ Audio. Desktop PTT = hold V,
## VR PTT = hold left X.
## MIC PATH (10-25 fix, Zeke's "my game mic cuts out"): scripts/voice_mic.gd (VoiceMic) replaces the addon's mic
## helper — speech-aware voice gate, 0.8 s hang, 0.2 s pre-roll, per-chunk open/close, stale-ring flush, follows
## the device's input rate. Here: the mic pauses ONLY while the headset session is hidden (not in a menu), for the
## DJ line-in, and comes back on its own; a mic that failed to start / went silent is retried (off→on — Godot keeps
## a failed start flagged "active", so a plain "on again" returns OK and records nothing); Settings ▸ Audio picks
## the input device + a mic boost; every 10 s a FLUSHED "[voice-diag]" line says what the mic is doing.

const MAX_HEAR_M := 32.0
var mic: Node                    # TwoVoipMic
var _mic_on := Button.new()
var _ptt := Button.new()
var _vox := Button.new()
var active := false
var talking := false
var _test_tone := false
var _tone_phase := 0.0
var _feed_only := false            ## bot (me): no microphone — my TTS lines are fed in instead
var _feed := PackedFloat32Array()  ## queued mono samples at the input mix rate
var _feed_pos := 0
var _feed_tail := 0                ## frames of silence still to send after a line (closes the stream)
var _mictest := ""                 ## --mictest=WAV: a fake capture device plays this file (tests the REAL mic path)
var _pause := {}                   ## reason -> true ("xr" headset hidden/off, "dj" line-in owns the input)
var _xr: Object = null             ## OpenXRInterface (xr_session.gd) — the mic follows its CURRENT state, polled
var _xr_state := -1
var _xr_present := true
var _xr_sim := []                  ## --mictest-xr=SECS:STATE,… (tests): simulated session states
var _t_start := 0.0
var _tick := 0.0
var _diag_every := 10.0
var _diag_next := 10.0
var _pkts := 0                     ## packets handed to the network since the last diag line
var _unsent := 0                   ## …and produced while offline
var _retry_at := 0.0
var _retries := 0
var _restarts := 0
var _last_err := 0
var _selftest = null

func start(feed_only := false) -> void:
	if active: return
	active = true
	_feed_only = feed_only
	_test_tone = Net.arg("voicetest") != ""
	_mictest = Net.arg("mictest")
	_t_start = Time.get_ticks_msec() / 1000.0
	if Net.arg("voice-diag") != "": _diag_every = max(float(Net.arg("voice-diag")), 1.0)
	_diag_next = _diag_every
	for b in [_mic_on, _ptt, _vox]: b.toggle_mode = true
	_mic_on.button_pressed = bool(Settings.get_value("audio", "mic_on")) and not _test_tone and _mictest == ""
	_vox.button_pressed = Settings.get_value("audio", "voice_mode") != "push"
	if not (_feed_only or _test_tone or _mictest != ""): _apply_device(str(Settings.get_value("audio", "mic_device")))
	mic = load("res://scripts/voice_mic.gd").new()
	mic.name = "TwoVoipMic"
	if Net.arg("vad") != "": mic.gate_mode = Net.arg("vad")          # tests: --vad=legacy reproduces the old gate
	add_child(mic)
	mic.init_voip_mic(true, _mic_on, null, _ptt, _vox, null)
	# RNNoise strips steady tones as "noise", so the headless tone test runs without it
	var den := TwovoipOpusEncoder.DENOISER_DISABLED if (_test_tone or _feed_only) else TwovoipOpusEncoder.DENOISER_RNNOISE
	mic.mic_gain = float(Settings.get_value("audio", "mic_gain"))
	mic.set_opus_values(48000, 20, 1, 24000, 5, true, den, TwovoipOpusEncoder.AGC_DISABLED)
	mic.set_vox_threshhold(float(Settings.get_value("audio", "vox_threshold")))
	mic.transmit_audio_packet.connect(_on_packet)
	Settings.changed.connect(_on_setting)
	Net.player_arrived.connect(_on_player_arrived)
	if _test_tone or _feed_only:
		mic.set_process(false)          # we feed the encoder ourselves (headless test / my TTS, no mic)
	if _feed_only:
		_mic_on.button_pressed = true; _vox.button_pressed = false   # push-to-talk, pressed while a line plays
	if _mictest != "": _start_mictest()
	mic.last_input_ms = Time.get_ticks_msec()
	if paused() and not (_test_tone or _feed_only): mic.pause_capture(true)     # xr_session may have paused us before the mic existed
	Watchdog.mark("voice ready")
	print("[voice] ready (mic %s, %s)" % ["on" if _mic_on.button_pressed else "off", "open mic" if _vox.button_pressed else "push-to-talk"])
	if not (_feed_only or _test_tone):
		print("[voice] mic: driver %s, device \"%s\" (inputs: %s), input %d Hz, mix %d Hz, capture ring %.2f s, gate %s: peak ≥ %.3f | speech ≥ %.2f & peak ≥ %.3f, hang %.2f s, pre-roll %.2f s, boost ×%.2f" % [
			AudioServer.get_driver_name(), AudioServer.get_input_device(), ", ".join(AudioServer.get_input_device_list()),
			int(AudioServer.get_input_mix_rate()), int(AudioServer.get_mix_rate()), AudioServer.get_input_buffer_length_frames() / max(AudioServer.get_input_mix_rate(), 1.0),
			mic.gate_mode, mic.vox_threshhold, mic.OPEN_PROB, mic.vox_threshhold * mic.OPEN_FLOOR, mic.hang_time, mic.PREROLL * 0.02, mic.mic_gain])
		if not _mic_on.button_pressed and bool(Settings.get_value("audio", "mic_on")) and _mictest == "":
			_last_err = 1
			print("[voice] ⚠ the microphone did not start (driver %s) — retrying every 5 s" % AudioServer.get_driver_name())
			_retry_at = 5.0
	if Net.arg("voiceselftest") != "":
		_selftest = load("res://scripts/voice_selftest.gd").new()      # held: a RefCounted would be freed before the deferred call
		_selftest.run.call_deferred(self, Net.arg("voiceselftest"))

func _on_setting(s: String, k: String, v: Variant) -> void:
	if s != "audio": return
	match k:
		"mic_on":
			if bool(v): _restart_input("switched on")      # off→on: a stale "active" flag would otherwise make this a no-op
			else: _mic_on.button_pressed = false
		"voice_mode":
			_vox.button_pressed = v != "push"
		"vox_threshold": if mic: mic.set_vox_threshhold(float(v))
		"mic_gain": if mic: mic.set_mic_gain(float(v))
		"mic_device": _apply_device(str(v))

## Settings ▸ Audio ▸ Microphone: "Default" follows Windows' default recording device.
func _apply_device(dev: String) -> void:
	var devs := AudioServer.get_input_device_list()
	if dev == "" or not dev in devs:
		if dev != "" and dev != "Default": print("[voice] mic device \"%s\" not present (inputs: %s) — using Default" % [dev, ", ".join(devs)])
		dev = "Default"
	if AudioServer.get_input_device() != dev:
		AudioServer.set_input_device(dev)
		print("[voice] mic device → \"%s\"" % dev)

## Someone joined while I'm mid-sentence: send them the mid-stream header so they can decode.
func _on_player_arrived(id: int) -> void:
	if mic and mic.currentlytalking:
		var h = mic.request_audio_json_packet_mid_header()
		if h is Dictionary: h = JSON.stringify(h).to_ascii_buffer()
		if h: Net.voice_ctrl_to.rpc_id(1, id, h)

## Push-to-talk from the rigs (only matters in push mode).
func set_ptt(down: bool) -> void:
	if not _vox.button_pressed: _ptt.button_pressed = down

func _on_packet(packet: PackedByteArray) -> void:
	var pa = Net.world.get_node_or_null("PASystem") if Net.world else null
	if pa: pa.feed_self(packet, mic)              # (10-27 spec §7) the PA plays MY voice back to me too, when I'm on its mic
	if not Net.online() or Net.is_server:
		_unsent += 1; return
	_pkts += 1
	talking = mic.currentlytalking
	if packet.size() > 0 and packet[0] == 123:     # '{' → stream header/footer: must arrive
		Net.voice_ctrl.rpc_id(1, packet)
	else:
		Net.voice_up.rpc_id(1, packet)

## Me speaking in the world: a 16-bit PCM WAV (my mouth's /synth output) goes through the same Opus
## path as a player's mic, so everyone hears it positionally from my body, echo zones included.
func speak_wav(path: String) -> float:
	var out_rate := AudioServer.get_input_mix_rate()
	var s := wav_mono(path, out_rate)
	if s.is_empty(): return -1.0
	var m := s.size()
	if _feed_pos >= _feed.size(): _feed = s; _feed_pos = 0
	else: _feed.append_array(s)
	_feed_tail = int(out_rate * 0.3)
	return m / out_rate

## a 16-bit PCM WAV → mono floats at out_rate (first channel, linear interpolation)
static func wav_mono(path: String, out_rate: float) -> PackedFloat32Array:
	var s := PackedFloat32Array()
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 44 or b.slice(0, 4).get_string_from_ascii() != "RIFF": return s
	var ch := b.decode_u16(22); var rate := b.decode_u32(24); var bits := b.decode_u16(34)
	if bits != 16 or ch < 1: return s
	var i := 12; var data_at := -1; var data_len := 0
	while i + 8 <= b.size():
		var id := b.slice(i, i + 4).get_string_from_ascii(); var ln := b.decode_u32(i + 4)
		if id == "data": data_at = i + 8; data_len = min(ln, b.size() - data_at); break
		i += 8 + ln + (ln & 1)
	if data_at < 0: return s
	var n := data_len / (2 * ch)
	var m := int(n * out_rate / float(rate))
	s.resize(m)
	for k in m:
		var src := k * rate / out_rate; var j := int(src); var f := src - j
		var a := b.decode_s16(data_at + min(j, n - 1) * 2 * ch) / 32768.0
		var c := b.decode_s16(data_at + min(j + 1, n - 1) * 2 * ch) / 32768.0
		s[k] = a + (c - a) * f
	return s

## my own loudness right now (0 when not transmitting) — drives my avatar's mouth in mirrors
func level() -> float:
	if not (active and mic and mic.opusencoder): return 0.0
	return mic.opusencoder.get_peak() if (talking or speaking()) else 0.0

## The mic pauses for a REASON and resumes when the last reason clears (was: one flag, set on session_visible —
## which OpenXR also fires going FOCUSED→VISIBLE for every system/dashboard overlay — cleared only by a later
## session_focussed). A pause closes the current line at once; resume drops the stale capture ring.
func pause_mic(reason: String, on: bool) -> void:
	if on == _pause.has(reason): return
	if on: _pause[reason] = true
	else: _pause.erase(reason)
	print("[voice] mic %s (%s)" % ["PAUSED" if not _pause.is_empty() else "resumed", reason + (" on" if on else " off")])
	if not mic or _test_tone or _feed_only: return
	mic.pause_capture(not _pause.is_empty())
	if _pause.is_empty() and reason == "dj": _restart_input("DJ line-in off")     # the DJ's own mic node stopped the input
	if not _pause.is_empty() and _ptt: _ptt.button_pressed = false

func set_suspended(on: bool) -> void:            # old name, kept for callers
	pause_mic("xr", on)

func paused() -> bool:
	return not _pause.is_empty()

## xr_session.gd hands me the OpenXR interface; I poll its state (1 Hz + on every session signal) so the mic is a
## function of the CURRENT state, never of the last edge event that happened to arrive.
func watch_xr(xr: Object) -> void:
	_xr = xr
	xr_update()

func xr_presence(present: bool) -> void:
	_xr_present = present
	print("[voice] headset user presence: %s" % present)
	xr_update()

## Pause only while the app is NOT on screen (session below VISIBLE: headset off/asleep, app hidden, stopping) or
## the runtime says nobody is wearing it. VISIBLE-but-not-focused = a system menu / dashboard / overlay on top of
## the game: people keep talking through those, so the mic stays live.
static func xr_should_pause(state: int, present: bool) -> bool:
	if not present: return true
	return state != OpenXRInterface.SESSION_STATE_VISIBLE and state != OpenXRInterface.SESSION_STATE_FOCUSED

const _XR_NAMES := ["UNKNOWN", "IDLE", "READY", "SYNCHRONIZED", "VISIBLE", "FOCUSED", "STOPPING", "LOSS_PENDING", "EXITING"]
func xr_state_name(s: int) -> String:
	return _XR_NAMES[s] if s >= 0 and s < _XR_NAMES.size() else str(s)

func xr_update() -> void:
	var s := -1
	if not _xr_sim.is_empty():
		var t := Time.get_ticks_msec() / 1000.0 - _t_start
		s = OpenXRInterface.SESSION_STATE_FOCUSED
		for e in _xr_sim: if t >= e[0]: s = e[1]
	elif _xr != null: s = _xr.get_session_state()
	else: return
	if s != _xr_state:
		print("[voice] headset session %s → %s" % [xr_state_name(_xr_state) if _xr_state >= 0 else "-", xr_state_name(s)])
		_xr_state = s
	pause_mic("xr", xr_should_pause(s, _xr_present))

## The mic is wanted but isn't capturing (start failed, device vanished, the DJ's mic node stopped the input):
## turn the input OFF then ON (a failed start leaves AudioServer's flag "active", so on-again alone is a silent no-op).
func _restart_input(why: String) -> int:
	if _feed_only or _test_tone or _mictest != "": return OK
	AudioServer.set_input_device_active(false)
	var err := AudioServer.set_input_device_active(true)
	_mic_on.set_pressed_no_signal(err == OK)
	_restarts += 1
	if err != _last_err or _restarts <= 3 or _restarts % 10 == 0:
		print("[voice] mic input restart #%d (%s): %s on %s, device \"%s\"" % [_restarts, why, "OK" if err == OK else "err %d" % err, AudioServer.get_driver_name(), AudioServer.get_input_device()])
	_last_err = err
	if mic: mic.last_input_ms = Time.get_ticks_msec()
	return err

func _watchdog(t: float) -> void:
	if _feed_only or _test_tone or _mictest != "" or not mic: return
	if not bool(Settings.get_value("audio", "mic_on")) or paused() or DJ.on_air: return
	if not _mic_on.button_pressed:                  # the start failed (e.g. "Mic input err: 1") — keep trying
		if t >= _retry_at:
			_retries += 1
			_retry_at = t + (5.0 if _retries < 12 else 30.0)
			_restart_input("retry %d" % _retries)
	elif Time.get_ticks_msec() - mic.last_input_ms > 3000 and t >= _retry_at:   # on, but no audio for 3 s
		_retry_at = t + 10.0
		_restart_input("no audio for 3 s")

## One line every ~10 s, FLUSHED (project setting application/run/flush_stdout_on_print) so a live session's log
## says what the mic is doing: device, rates, frames captured/s vs expected, packets/s, gate open %, levels, pauses.
func diag_line() -> String:
	var st: Dictionary = mic.take_stats()
	var secs: float = st.secs
	var rate: float = mic.input_mix_rate
	var pk: PackedFloat32Array = st.peaks
	var sorted := Array(pk); sorted.sort()
	var pct := func(q: float) -> String:
		if sorted.is_empty(): return "-"
		return "%.0f" % linear_to_db(max(sorted[clampi(int(q * (sorted.size() - 1)), 0, sorted.size() - 1)], 1e-5))
	var xr := ("%s present=%s" % [xr_state_name(_xr_state), "yes" if _xr_present else "NO"]) if _xr_state >= 0 else "off"
	return "[voice-diag] t=%ds mic=%s drv=%s dev=\"%s\" in=%dHz mix=%dHz enc=%dHz cap=%.0f/s(%.0f%%) chunks=%.1f/s pkts=%.1f/s%s open=%.0f%% lines=%d(speech-opened %d) peak50=%s peak90=%s peakmax=%s thr=%.0fdBFS speech=%.2f LR=%.0f/%.0fdBFS backlog=%.2fs max=%.2fs ring=%.1fs overflow=%d hitch=%d stale=%.2fs paused=%s xr=%s gate=%s boost=%.2f restarts=%d" % [
		int(Time.get_ticks_msec() / 1000.0 - _t_start), ("on" if _mic_on.button_pressed else "OFF") if _mictest == "" else "test",
		AudioServer.get_driver_name(), AudioServer.get_input_device(), int(rate), int(AudioServer.get_mix_rate()), int(mic.input_mix_rate),
		st.frames_in / secs, 100.0 * st.frames_in / secs / max(rate, 1.0), st.chunks / secs, _pkts / secs,
		(" unsent=%d" % _unsent) if _unsent > 0 else "", 100.0 * st.chunks_open / max(st.chunks, 1), st.lines, st.opened_by_speech,
		pct.call(0.5), pct.call(0.9), pct.call(1.0), linear_to_db(max(mic.vox_threshhold, 1e-5)), st.prob_sum / max(st.chunks, 1),
		linear_to_db(max(st.l_peak, 1e-5)), linear_to_db(max(st.r_peak, 1e-5)), st.backlog / max(rate, 1.0), st.max_backlog / max(rate, 1.0),
		st.buflen / max(rate, 1.0), st.overflows, st.hitches, st.stale_dropped / max(rate, 1.0),
		",".join(_pause.keys()) if paused() else "-", xr, mic.gate_mode, mic.mic_gain, _restarts]

func _start_mictest() -> void:
	var rate: float = mic.device_rate()
	var s := wav_mono(_mictest, rate)
	if s.is_empty(): push_error("[voice] --mictest: can't read %s" % _mictest); return
	var src = mic.TestSource.new(rate, s, float(Net.arg("mictest-at")) if Net.arg("mictest-at") != "" else 3.0, true)
	if Net.arg("mictest-gain-db") != "": src.gain = db_to_linear(float(Net.arg("mictest-gain-db")))
	mic.source = src
	mic.set_process(true)
	for e in Net.arg("mictest-xr").split(",", false):                # e.g. 6.0:3,9.0:5 (SYNCHRONIZED at 6 s, FOCUSED at 9 s)
		var kv := e.split(":")
		if kv.size() == 2: _xr_sim.append([float(kv[0]), int(kv[1])])
	if not _xr_sim.is_empty(): _xr_state = -1
	print("[voice] --mictest: %s (%.2f s at %d Hz, gain %.1f dB, starts at %.1f s, xr %s)" % [_mictest, s.size() / rate, int(rate), linear_to_db(src.gain), src.start / rate, _xr_sim])

## hush. fade_ms > 0 (2026-10-31, Zeke: "fade out, don't hard-cut"): instead of dropping the feed at once, keep only
## the next fade_ms of it under a linear ramp to zero — a graceful stop, like a person trailing off. Returns the
## seconds still to play (0 = hard stop / nothing was playing).
func stop_speaking(fade_ms := 0.0) -> float:
	if fade_ms <= 0.0 or not speaking():
		_feed = PackedFloat32Array(); _feed_pos = 0
		return 0.0
	var rate := AudioServer.get_input_mix_rate()
	_feed = faded_tail(_feed, _feed_pos, int(rate * min(fade_ms, 2000.0) / 1000.0)); _feed_pos = 0
	_feed_tail = int(rate * 0.1)
	return _feed.size() / rate

## the next n samples of feed from pos, ramped linearly from full to silence (pure: unit-tested)
static func faded_tail(feed: PackedFloat32Array, pos: int, n: int) -> PackedFloat32Array:
	var t := feed.slice(pos, min(pos + max(n, 0), feed.size()))
	var m := t.size()
	for k in m: t[k] *= 1.0 - float(k + 1) / float(m)
	return t

func speaking() -> bool:
	return _feed_pos < _feed.size()

## --voicetest: feed a 440 Hz tone through the real encoder instead of the mic.
func _process(delta: float) -> void:
	if active and mic and not _feed_only and not _test_tone:
		var t := Time.get_ticks_msec() / 1000.0 - _t_start
		if t >= _tick:
			_tick = t + 1.0
			xr_update()
			_watchdog(t)
		if t >= _diag_next and mic.opusencoder:
			_diag_next = t + _diag_every
			if _mic_on.button_pressed or _mictest != "" or bool(Settings.get_value("audio", "mic_on")):
				print(diag_line())
			_pkts = 0; _unsent = 0
	if active and _feed_only and mic and mic.opusencoder:
		_pump_feed(delta); return
	if not (active and _test_tone and mic and mic.opusencoder): return
	var n: int = mic.opusencoder.get_required_input_chunk_size()
	var rate := AudioServer.get_input_mix_rate()
	var frames := int(rate * delta)
	while frames >= n:
		var chunk := PackedVector2Array(); chunk.resize(n)
		for i in n:
			var s := sin(_tone_phase) * 0.4
			_tone_phase += TAU * 440.0 / rate
			chunk[i] = Vector2(s, s)
		mic.opusencoder.process_chunk(chunk)
		mic.processvox(mic.opusencoder.get_peak(), 0.0, mic.opusencoder.get_current_chunk())
		mic.processtalkstreamends(mic.pttbutton.button_pressed)
		if mic.currentlytalking: mic.processopuschunk()
		frames -= n

var _feed_acc := 0.0
func _pump_feed(delta: float) -> void:
	var n: int = mic.opusencoder.get_required_input_chunk_size()
	var rate := AudioServer.get_input_mix_rate()
	_feed_acc += rate * min(delta, 0.25)
	while _feed_acc >= n:
		_feed_acc -= n
		var live := _feed_pos < _feed.size()
		if not live and _feed_tail <= 0:
			_ptt.button_pressed = false
			mic.processtalkstreamends(false)
			_feed_acc = 0.0
			return
		_ptt.button_pressed = true
		var chunk := PackedVector2Array(); chunk.resize(n)
		for k in n:
			var v := 0.0
			if _feed_pos < _feed.size(): v = _feed[_feed_pos]; _feed_pos += 1
			chunk[k] = Vector2(v, v)
		if not live: _feed_tail -= n
		mic.opusencoder.process_chunk(chunk)
		mic.processvox(mic.opusencoder.get_peak(), 0.0, mic.opusencoder.get_current_chunk())
		mic.processtalkstreamends(true)
		if mic.currentlytalking: mic.processopuschunk()

## Reverb buses for echo zones (created once, any peer).
static func ensure_reverb_buses() -> void:
	for spec in [["TempleReverb", 0.55, 0.35, 0.25, 40.0], ["HallReverb", 0.92, 0.25, 0.55, 90.0]]:
		if AudioServer.get_bus_index(spec[0]) != -1: continue
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, spec[0])
		AudioServer.set_bus_send(idx, "Master")
		var r := AudioEffectReverb.new()
		r.room_size = spec[1]; r.damping = spec[2]; r.wet = spec[3]; r.dry = 0.0
		r.predelay_msec = spec[4]; r.spread = 1.0
		AudioServer.add_bus_effect(idx, r)

## An echo zone: any voice/sound playing INSIDE the box gets sent to that reverb bus.
static func make_reverb_zone(parent: Node3D, bus: String, size: Vector3, at: Vector3, amount := 0.6) -> Area3D:
	ensure_reverb_buses()
	var a := Area3D.new()
	a.name = bus + "Zone"
	a.reverb_bus_enabled = true; a.reverb_bus_name = bus
	a.reverb_bus_amount = amount; a.reverb_bus_uniformity = 0.4
	a.collision_layer = 1; a.collision_mask = 0
	a.monitoring = false
	var cs := CollisionShape3D.new(); var b := BoxShape3D.new(); b.size = size
	cs.shape = b; a.add_child(cs)
	a.position = at
	parent.add_child(a)
	return a

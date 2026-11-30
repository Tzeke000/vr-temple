extends "res://addons/twovoip/voiphelper/two_voip_mic.gd"
## VoiceMic — the TwoVoIP mic helper (addon file left untouched, so an addon upgrade can't silently undo this) with
## the fixes from Zeke's 10-25 night "my game mic cuts out" session (Quest 3 over Air Link, Oculus headset mic):
##  1 VOICE GATE. The addon opens on a 20 ms PEAK ≥ the vox threshold and nothing else. His speech arrived at
##    −33…−37 dBFS (90th-pct 20 ms RMS) ⇒ peaks ≈ −25 dBFS ≈ 0.056, i.e. right AT the 0.05 default; once he spoke
##    a little softer (−39…−45 dBFS after ~22:44) almost nothing crossed it — the bot got 0.72 s clips = ONE chunk
##    over the line + the 0.7 s hang, "no words". Now: OPEN on peak ≥ thr, or RNNoise says speech (≥ OPEN_PROB)
##    with peak ≥ thr·OPEN_FLOOR; HOLD while a chunk is speech-ish (peak ≥ thr·HOLD_PEAK, or prob ≥ HOLD_PROB with
##    peak ≥ thr·HOLD_FLOOR); close HANG_S after the last held chunk.
##  2 HANG 0.8 s (was 0.7) and the open/close decided PER CHUNK — the addon decided once per FRAME at the top of
##    _process, so the chunk that tripped the gate (and the rest of that frame's chunks) was never sent.
##  3 PRE-ROLL 0.2 s: the encoder runs continuously and keeps the last PREROLL packets, so a line starts before the
##    syllable that tripped the gate (the addon's lead_time is commented out upstream ⇒ first syllables clipped).
##  4 STALE INPUT: after a pause (headset off, DJ line-in) Godot's capture ring (WASAPI: 4 × a 1 s buffer) is full
##    of old audio — dropped on resume instead of sent as a burst of seconds-old speech.
##  5 RATE: the encoder's input rate = the DEVICE's (AudioServer.get_input_mix_rate()), re-checked every frame; a
##    change (output device switched under us) ⇒ a new encoder. The addon's "measured mic audiosamples rate" print
##    was only a print — nothing ever resampled by it (its 70k/57k readings were stale-ring bursts after a suspend).
##  6 STATS for voice.gd's 10 s "[voice-diag]" line.

const HANG_S := 0.8
const PREROLL := 10                 ## × 20 ms frames
const OPEN_PROB := 0.85
const OPEN_FLOOR := 0.35
const HOLD_PEAK := 0.5
const HOLD_PROB := 0.5
const HOLD_FLOOR := 0.25

var source = null                   ## null = the real input (AudioServer); a TestSource for --mictest / selftests
var rate_override := 0.0            ## tests: pretend the device runs at this rate
var gate_mode := "speech"           ## "speech" (above) | "legacy" (the addon's peak gate, 0.7 s, no pre-roll — A/B)
var mic_gain := 1.0
var last_input_ms := 0              ## wall clock of the last chunk read (voice.gd's dead-input watchdog)
## (ears8c-1121) wall clock of the last chunk whose RAW input (before denoise) was above SILENT_PEAK. A device that
## delivers chunks of DIGITAL SILENCE (a sleeping headset's virtual mic, a VoiceMeeter bus nothing feeds, a muted
## Windows device) keeps last_input_ms fresh — so the dead-input watchdog never fired on 11-21 — but never moves this.
var last_sound_ms := 0
const SILENT_PEAK := 0.0001         ## −80 dBFS raw: a real mic's noise floor sits well above this (−70…−50)
var stats := {}

var _opus_args := []
var _ring: Array[PackedByteArray] = []
var _flush_pending := false
var _opened_by := ""
var _line_pre := 0
var _paused := false

func _init() -> void:
	stats = _new_stats()

func device_rate() -> float:
	return rate_override if rate_override > 0.0 else AudioServer.get_input_mix_rate()

func set_opus_values(p_opussamplerate, p_opusframedurationms, p_channels, p_opusbitrate, p_opuscomplexity, p_opusoptimizeforvoice, p_denoiser_mode, p_agc_mode):
	_opus_args = [p_opussamplerate, p_opusframedurationms, p_channels, p_opusbitrate, p_opuscomplexity, p_opusoptimizeforvoice, p_denoiser_mode, p_agc_mode]
	return _build_encoder()

func _build_encoder() -> bool:
	var a := _opus_args
	input_mix_rate = device_rate()
	opussamplerate = a[0]; opusframedurationms = a[1]; opuschannels = a[2]; denoiser_mode = a[6]; agc_mode = a[7]
	opus_chunk_size = int(opussamplerate * opusframedurationms / 1000.0)
	var enc := TwovoipOpusEncoder.new()
	var err = enc.initialize(int(input_mix_rate), opussamplerate, opuschannels, denoiser_mode, agc_mode, opus_chunk_size)
	if err != OK:
		push_error("[voice] TwoVoIP encoder init failed at %d Hz: %s" % [int(input_mix_rate), error_string(err)])
		return false
	enc.create_opus_encoder(a[3], a[4], a[5])
	enc.set_gain(mic_gain)
	opusencoder = enc
	audio_chunk_size = enc.get_required_input_chunk_size()
	frametimesecs = opusframedurationms / 1000.0
	hang_time = 0.7 if gate_mode == "legacy" else HANG_S
	hangframes = int(round(hang_time / frametimesecs))
	_ring.clear()
	return true

func set_gate_mode(m: String) -> void:
	gate_mode = m
	hang_time = 0.7 if gate_mode == "legacy" else HANG_S
	hangframes = int(round(hang_time / frametimesecs))

func set_mic_gain(g: float) -> void:
	mic_gain = clamp(g, 0.1, 8.0)
	if opusencoder: opusencoder.set_gain(mic_gain)

## voice.gd: headset off / app hidden / DJ line-in owns the input. Closes a line NOW (the footer goes out at once
## instead of whenever we come back) and flushes the stale ring on resume.
func pause_capture(on: bool) -> void:
	if on == _paused: return
	_paused = on
	if on:
		if currentlytalking: _close_line("paused")
		if voxbutton and voxbutton.button_pressed and pttbutton: pttbutton.button_pressed = false
		_ring.clear()
		set_process(false)
	else:
		_flush_pending = true
		last_input_ms = Time.get_ticks_msec()
		last_sound_ms = last_input_ms                   # a resume starts the silent-mic clock afresh
		set_process(true)

func is_paused() -> bool:
	return _paused

func _avail() -> int:
	return source.available() if source else AudioServer.get_input_frames_available()

func _buflen() -> int:
	return source.capacity() if source else AudioServer.get_input_buffer_length_frames()

func _read(n: int) -> PackedVector2Array:
	return source.read(n) if source else AudioServer.get_input_frames(n)

func drop_stale() -> int:
	var a := _avail()
	if a > 0: _read(a)
	stats.stale_dropped += a
	return a

func _process(delta: float) -> void:
	if opusencoder == null: return
	if absf(device_rate() - input_mix_rate) > 0.5:
		print("[voice] input rate changed %d → %d Hz: rebuilding the encoder" % [int(input_mix_rate), int(device_rate())])
		if currentlytalking: _close_line("rate change")
		_build_encoder()
		stats.rate_changes += 1
	if _flush_pending:
		_flush_pending = false
		var n0 := drop_stale()
		if n0 > 0: print("[voice] resumed: dropped %.2f s of stale mic audio" % (n0 / max(input_mix_rate, 1.0)))
	var buflen := _buflen()
	var avail := _avail()
	stats.max_backlog = max(stats.max_backlog, avail)
	if buflen > 0 and avail >= int(buflen * 0.9): stats.overflows += 1        # the capture ring is (nearly) lapping us
	stats.process_frames += 1
	if delta > 0.25: stats.hitches += 1
	var n: int = opusencoder.get_required_input_chunk_size()
	var budget := 450                                       # ≤ 9 s of audio per frame
	while budget > 0:
		var chunk := _read(n)
		if chunk.is_empty(): break
		budget -= 1
		consume_chunk(chunk)
	if currentlytalking and not pttbutton.button_pressed: _close_line("released")

## one 20 ms chunk at the device rate: denoise/measure → gate → encode → send or keep as pre-roll
func consume_chunk(chunk: PackedVector2Array) -> void:
	if opusencoder.process_chunk(chunk) < 0: return
	last_input_ms = Time.get_ticks_msec()
	if raw_peak(chunk) > SILENT_PEAK: last_sound_ms = last_input_ms
	var peak: float = opusencoder.get_peak()
	var prob: float = opusencoder.get_speech_probability() if denoiser_mode != TwovoipOpusEncoder.DENOISER_DISABLED else 0.0
	last_chunkmax = peak; speechnoiseprobability = prob
	_stat_chunk(chunk, peak, prob)
	processvox(peak, prob, null)
	var pkt: PackedByteArray = opusencoder.encode_chunk(PackedByteArray([0, 0]))
	var want: bool = pttbutton.button_pressed
	if want and not currentlytalking: _open_line()
	elif not want and currentlytalking: _close_line("quiet")
	if currentlytalking:
		_send(pkt); stats.chunks_open += 1
	elif gate_mode != "legacy":
		_ring.append(pkt)
		if _ring.size() > PREROLL: _ring.pop_front()

func processvox(chunkmax, prob, resampled_chunk = null):
	if gate_mode == "legacy":
		super.processvox(chunkmax, prob, resampled_chunk)
		return
	if not (voxbutton and voxbutton.button_pressed): return       # push-to-talk: the button decides
	var thr: float = vox_threshhold
	var opens: bool = chunkmax >= thr or (prob >= OPEN_PROB and chunkmax >= thr * OPEN_FLOOR)
	var holds: bool = opens or chunkmax >= thr * HOLD_PEAK or (prob >= HOLD_PROB and chunkmax >= thr * HOLD_FLOOR)
	if not pttbutton.button_pressed:
		if opens:
			pttbutton.button_pressed = true
			hangframescountup = 0
			_opened_by = "peak" if chunkmax >= thr else "speech"
	elif holds:
		hangframescountup = 0
	else:
		hangframescountup += 1
		if hangframescountup >= hangframes: pttbutton.button_pressed = false

func _open_line() -> void:
	var pre := _ring.size()
	talkingtimestart = Time.get_ticks_msec() * 0.001 - pre * frametimesecs
	_emit_json({"opusframesize": opus_chunk_size, "opussamplerate": opussamplerate, "opuschannels": opuschannels,
		"lenchunkprefix": len(chunkprefix), "opusstreamcount": opusstreamcount, "opusframecount": 0, "talkingtimestart": talkingtimestart})
	opusframecount = 0
	currentlytalking = true
	_line_pre = pre
	for p in _ring: _send(p)
	_ring.clear()
	stats.lines += 1
	if _opened_by == "speech": stats.opened_by_speech += 1

func _close_line(why: String) -> void:
	currentlytalking = false
	var t_end := Time.get_ticks_msec() * 0.001
	var dur: float = t_end - talkingtimestart
	_emit_json({"opusstreamcount": opusstreamcount, "opusframecount": opusframecount, "talkingtimeduration": dur, "talkingtimeend": t_end})
	print("[voice] line %d sent: %.2f s of audio (%d frames, %d pre-roll) over %.2f s, opened by %s, closed: %s" % [
		opusstreamcount, opusframecount * frametimesecs, opusframecount, _line_pre, dur, _opened_by if _opened_by != "" else "ptt", why])
	opusstreamcount += 1
	_opened_by = ""

func _send(p: PackedByteArray) -> void:
	p[0] = opusframecount % 256
	p[1] = (int(opusframecount / 256) & 127) + (opusstreamcount % 2) * 128
	transmit_audio_packet.emit(p)
	opusframecount += 1

func _emit_json(d: Dictionary) -> void:
	if json_packets_as_binary: transmit_audio_packet.emit(JSON.stringify(d).to_ascii_buffer())
	else: transmit_audio_json_packet.emit(d)

## the loudest RAW sample of a chunk (every 4th frame — plenty to tell sound from digital silence, ¼ the GDScript cost)
static func raw_peak(chunk: PackedVector2Array) -> float:
	var p := 0.0
	var i := 0
	var n := chunk.size()
	while i < n:
		p = maxf(p, maxf(absf(chunk[i].x), absf(chunk[i].y))); i += 4
	return p

func _new_stats() -> Dictionary:
	return {"t0_us": Time.get_ticks_usec(), "frames_in": 0, "chunks": 0, "chunks_open": 0, "lines": 0, "opened_by_speech": 0,
		"peaks": PackedFloat32Array(), "prob_sum": 0.0, "l_peak": 0.0, "r_peak": 0.0, "overflows": 0, "max_backlog": 0,
		"hitches": 0, "stale_dropped": 0, "rate_changes": 0, "process_frames": 0}

func _stat_chunk(chunk: PackedVector2Array, peak: float, prob: float) -> void:
	stats.frames_in += chunk.size(); stats.chunks += 1
	stats.peaks.append(peak); stats.prob_sum += prob
	if stats.chunks % 5 == 0:                          # per-channel peak (a stereo device with the mic on ONE side = −6 dB)
		var i := 0
		while i < chunk.size():
			stats.l_peak = max(stats.l_peak, absf(chunk[i].x)); stats.r_peak = max(stats.r_peak, absf(chunk[i].y)); i += 3

func take_stats() -> Dictionary:
	var s := stats
	stats = _new_stats()
	s["secs"] = max((Time.get_ticks_usec() - int(s.t0_us)) / 1e6, 0.001)
	s["buflen"] = _buflen()
	s["backlog"] = _avail()
	return s

## A fake capture device with Godot's ring semantics: frames "arrive" by the wall clock (or advance() in offline
## tests), the ring holds CAP frames, and a reader that falls more than CAP behind loses audio (lapped) exactly
## like AudioServer.get_input_frames does. The signal = mono samples at RATE starting at frame `start`.
class TestSource extends RefCounted:
	var rate := 48000.0
	var cap := 192000
	var samples := PackedFloat32Array()
	var start := 0
	var gain := 1.0
	var realtime := true
	var written := 0
	var read_pos := 0
	var lost := 0
	var _t0_us := 0
	func _init(p_rate: float, p_samples: PackedFloat32Array, p_start_s := 0.0, p_realtime := true) -> void:
		rate = p_rate; samples = p_samples; start = int(p_start_s * p_rate); realtime = p_realtime
		cap = int(rate) * 4
		_t0_us = Time.get_ticks_usec()
	func advance(frames: int) -> void:
		written += frames
	func _pump() -> void:
		if realtime: written = int((Time.get_ticks_usec() - _t0_us) * rate / 1e6)
		var a := written - read_pos
		if a > cap:
			var skip := a - (a % cap)
			read_pos += skip; lost += skip
	func capacity() -> int: return cap
	func available() -> int:
		_pump(); return written - read_pos
	func read(n: int) -> PackedVector2Array:
		_pump()
		var out := PackedVector2Array()
		if written - read_pos < n: return out
		out.resize(n)
		for k in n:
			var i := read_pos + k - start
			var v := samples[i] * gain if i >= 0 and i < samples.size() else 0.0
			out[k] = Vector2(v, v)
		read_pos += n
		return out
	func done() -> bool:
		return read_pos - start >= samples.size()

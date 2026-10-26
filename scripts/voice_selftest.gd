extends RefCounted
## --voiceselftest=OUTDIR (headless desktop client, offline): unit tests for the mic path (voice.gd + voice_mic.gd).
## Prints PASS/FAIL lines + "[vst] …" facts, writes Opus files for harness/voice_unit.py to decode, then quits.
##  R  rates: a 440 Hz tone captured at 48 k / 44.1 k, encoder told the RIGHT vs the WRONG input rate → .opus files
##     (the harness decodes + measures the pitch); VoiceMic rebuilds its encoder when the device rate changes
##  G  voice gate A/B (legacy addon gate vs the speech gate) on speech WAVs at Zeke's measured levels: lines, short
##     fragments, speech coverage; a single sentence must be ONE line with the new gate
##  P  pause mid-line: footer at once, stale ring dropped on resume (no burst of old audio), next line opens
##  X  which headset states pause the mic
##  I  the AudioServer "failed start stays active" quirk + Voice's off→on restart reports the real error
##  D  the [voice-diag] line: fields present AND already in user://logs/godot.log while running (flushed)
const FRAME := 0.02
var out := ""
var R := {}

func run(voice: Node, outdir: String) -> void:
	out = outdir
	DirAccess.make_dir_recursive_absolute(out)
	print("[vst] driver %s, input %d Hz, mix %d Hz" % [AudioServer.get_driver_name(), int(AudioServer.get_input_mix_rate()), int(AudioServer.get_mix_rate())])
	_rates()
	_gate()
	_pause()
	_xr()
	_input_quirk(voice)
	await _diag(voice)
	var bad := 0
	for k in R:
		print(("PASS " if R[k] else "FAIL ") + k)
		if not R[k]: bad += 1
	print("[vst] done, %d fail" % bad)
	voice.get_tree().quit()

# ---------------------------------------------------------------------------------------------- R
func _tone(rate: float, secs: float, hz := 440.0, amp := 0.3) -> PackedFloat32Array:
	var s := PackedFloat32Array(); s.resize(int(rate * secs))
	for i in s.size(): s[i] = sin(TAU * hz * i / rate) * amp
	return s

func _write_spool(path: String, pkts: Array) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	for i in pkts.size():
		var p: PackedByteArray = pkts[i]
		f.store_32(i); f.store_16(p.size() - 2); f.store_buffer(p.slice(2))
	f.close()

func _rates() -> void:
	for dev in [48000.0, 44100.0]:
		for told in [48000.0, 44100.0]:
			var enc := TwovoipOpusEncoder.new()
			enc.initialize(int(told), 48000, 1, TwovoipOpusEncoder.DENOISER_DISABLED, TwovoipOpusEncoder.AGC_DISABLED, 960)
			enc.create_opus_encoder(24000, 5, true)
			var n: int = enc.get_required_input_chunk_size()
			var s := _tone(dev, 2.0)
			var pkts := []
			var i := 0
			while i + n <= s.size():
				var c := PackedVector2Array(); c.resize(n)
				for k in n: c[k] = Vector2(s[i + k], s[i + k])
				enc.process_chunk(c)
				pkts.append(enc.encode_chunk(PackedByteArray([0, 0])))
				i += n
			_write_spool("%s/rate_dev%d_told%d.opus" % [out, int(dev), int(told)], pkts)
			print("[vst] R tone captured at %d Hz, encoder told %d Hz: chunk %d, %d packets" % [int(dev), int(told), n, pkts.size()])
	# VoiceMic follows the device's rate
	var mic := _new_mic()
	mic.rate_override = 48000.0; mic._process(0.0)
	var a: int = mic.opusencoder.get_required_input_chunk_size()
	mic.rate_override = 44100.0; mic._process(0.0)
	var b: int = mic.opusencoder.get_required_input_chunk_size()
	print("[vst] R VoiceMic chunk at 48 k = %d, after the device went 44.1 k = %d (rate changes %d)" % [a, b, mic.stats.rate_changes])
	R["R VoiceMic rebuilds its encoder for the device's rate (960 @48k → 882 @44.1k)"] = a == 960 and b == 882 and mic.input_mix_rate == 44100.0
	mic.free()

# ---------------------------------------------------------------------------------------------- G
func _new_mic(mode := "speech", rate := 48000.0, denoise := true) -> Node:
	var mic: Node = load("res://scripts/voice_mic.gd").new()
	var on := Button.new(); on.toggle_mode = true; on.button_pressed = false
	var ptt := Button.new(); var vox := Button.new(); vox.toggle_mode = true; vox.button_pressed = true
	mic.init_voip_mic(true, on, null, ptt, vox, null)
	mic.set_process(false)
	mic.rate_override = rate
	mic.gate_mode = mode
	mic.set_opus_values(48000, 20, 1, 24000, 5, true, TwovoipOpusEncoder.DENOISER_RNNOISE if denoise else TwovoipOpusEncoder.DENOISER_DISABLED, TwovoipOpusEncoder.AGC_DISABLED)
	mic.set_vox_threshhold(0.05)
	return mic

## the 90th-percentile 20 ms RMS of a signal, dBFS (= how vr_hear.py measures a clip's speech level)
func _level_db(s: PackedFloat32Array, rate: float) -> float:
	var n := int(rate * FRAME); var r := []
	var i := 0
	while i + n <= s.size():
		var acc := 0.0
		for k in n: acc += s[i + k] * s[i + k]
		r.append(sqrt(acc / n)); i += n
	r.sort()
	return linear_to_db(max(r[int(0.9 * (r.size() - 1))], 1e-6)) if not r.is_empty() else -120.0

## run a mono signal through a VoiceMic offline (20 ms steps); returns lines + coverage of the voiced chunks
func _drive(mic: Node, s: PackedFloat32Array, rate: float, gain: float, tail_s := 1.5) -> Dictionary:
	var src = mic.TestSource.new(rate, s, 0.0, false); src.gain = gain
	mic.source = src
	var n := int(rate * FRAME)
	var steps := int(s.size() / n + tail_s / FRAME)
	var lines := []; var sent := {}; var cur := -1
	var hdr := [0]
	var on_pkt := func(p: PackedByteArray):
		if p.size() > 0 and p[0] == 123: hdr[0] += 1
	mic.transmit_audio_packet.connect(on_pkt)
	for k in steps:
		src.advance(n)
		var was: bool = mic.currentlytalking
		mic._process(FRAME)
		if mic.currentlytalking and not was:
			cur = k - mic._line_pre
			for j in range(cur, k): sent[j] = true
			lines.append([cur, k])
		if mic.currentlytalking:
			sent[k] = true; lines[-1][1] = k
	mic.transmit_audio_packet.disconnect(on_pkt)
	# voiced = chunks within 25 dB of the signal's speech level
	var lvl := _level_db(s, rate) + linear_to_db(gain)
	var voiced := 0; var covered := 0
	for k in int(s.size() / n):
		var acc := 0.0
		for j in n: acc += pow(s[k * n + j] * gain, 2)
		if linear_to_db(sqrt(acc / n) + 1e-9) > lvl - 25.0:
			voiced += 1
			if sent.has(k): covered += 1
	var durs := []
	for l in lines: durs.append(snappedf((l[1] - l[0] + 1) * FRAME, 0.01))
	var short := durs.filter(func(d): return d < 1.0).size()
	return {"lines": lines.size(), "durs": durs, "short": short, "coverage": float(covered) / max(voiced, 1), "level_db": lvl, "headers": hdr[0]}

func _gate() -> void:
	var wavs := Net.arg("voiceselftest-wavs").split(",", false)
	var levels := []
	for l in (Net.arg("voiceselftest-levels") if Net.arg("voiceselftest-levels") != "" else "-35,-41").split(","): levels.append(float(l))
	var rate := 48000.0
	for w in wavs:
		var single := w.begins_with("1:")             # "1:path" = ONE sentence: the new gate must send it as ONE line
		var path := w.substr(2) if single else w
		var s: PackedFloat32Array = Voice.wav_mono(path, rate)
		if s.is_empty(): R["G read " + path] = false; continue
		var native := _level_db(s, rate)
		for lv in levels:
			var gain := db_to_linear(lv - native)
			var res := {}
			for mode in ["legacy", "speech"]:
				var mic := _new_mic(mode, rate)
				res[mode] = _drive(mic, s, rate, gain)
				mic.free()
				print("[vst] G %s @ %.0f dBFS (%.1f s) %-6s → %d lines (%d < 1 s), coverage %.0f%%, lines %s" % [path.get_file(), lv, s.size() / rate, mode,
					res[mode].lines, res[mode].short, 100.0 * res[mode].coverage, res[mode].durs])
			var tag := "G %s @ %.0f dBFS" % [path.get_file(), lv]
			R[tag + ": speech gate covers ≥ 95% of the voiced audio"] = res.speech.coverage >= 0.95
			R[tag + ": speech gate covers more than the legacy gate (or both ≥ 99%)"] = res.speech.coverage > res.legacy.coverage or res.legacy.coverage >= 0.99
			R[tag + ": no more < 1 s fragments than the legacy gate"] = res.speech.short <= res.legacy.short
			if single: R[tag + ": one sentence = ONE line"] = res.speech.lines == 1
	# hang: a 0.6 s pause stays one line, a 1.6 s pause splits; silence never opens
	var a := _tone(rate, 1.0, 220.0, 0.2); var z6 := PackedFloat32Array(); z6.resize(int(rate * 0.6)); var z16 := PackedFloat32Array(); z16.resize(int(rate * 1.6))
	var sig := a.duplicate(); sig.append_array(z6); sig.append_array(a); sig.append_array(z16); sig.append_array(a)
	var mic := _new_mic("speech", rate, false)
	var r := _drive(mic, sig, rate, 1.0); mic.free()
	print("[vst] G hang: tone 1 s · 0.6 s gap · 1 s · 1.6 s gap · 1 s → lines %s" % [r.durs])
	R["G hang: a 0.6 s pause stays in the line, a 1.6 s pause splits it (2 lines)"] = r.lines == 2
	var sil := PackedFloat32Array(); sil.resize(int(rate * 3.0))
	mic = _new_mic("speech", rate); r = _drive(mic, sil, rate, 1.0); mic.free()
	R["G silence never opens a line"] = r.lines == 0
	# steady room noise (fan / hum-free hiss) at −40 dBFS RMS: peaks reach ~0.03, above the speech gate's floor — RNNoise
	# must call it noise (low probability, strips it) so the open mic stays shut
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var noise := PackedFloat32Array(); noise.resize(int(rate * 8.0))
	for i in noise.size(): noise[i] = rng.randfn(0.0, db_to_linear(-40.0))
	mic = _new_mic("speech", rate); r = _drive(mic, noise, rate, 1.0); mic.free()
	print("[vst] G white noise −40 dBFS for 8 s → lines %s" % [r.durs])
	R["G steady −40 dBFS room noise doesn't open the mic"] = r.lines == 0

# ---------------------------------------------------------------------------------------------- P
func _pause() -> void:
	var rate := 48000.0
	var mic := _new_mic("speech", rate, false)
	var s := _tone(rate, 10.0, 330.0, 0.2)
	var src = mic.TestSource.new(rate, s, 0.0, false)
	mic.source = src
	var n := int(rate * FRAME)
	var ev := []
	var on_pkt := func(p: PackedByteArray):
		ev.append("H" if (p.size() > 0 and p[0] == 123 and JSON.parse_string(p.get_string_from_ascii()).has("talkingtimestart")) else ("F" if p[0] == 123 else "a"))
	mic.transmit_audio_packet.connect(on_pkt)
	for k in 75: src.advance(n); mic._process(FRAME)               # 1.5 s talking
	var open_before: bool = mic.currentlytalking
	ev.clear()
	mic.pause_capture(true)
	var footer_now: bool = ev.has("F") and not mic.currentlytalking
	src.advance(int(rate * 3.0))                                    # 3 s pass while paused: the ring fills with stale audio
	ev.clear()
	mic.pause_capture(false); src.advance(n); mic._process(FRAME)
	var burst := ev.count("a")
	var dropped: int = mic.stats.stale_dropped
	for k in 25: src.advance(n); mic._process(FRAME)
	var reopened: bool = mic.currentlytalking and ev.has("H")
	mic.transmit_audio_packet.disconnect(on_pkt)
	print("[vst] P open before %s, footer at pause %s, first frame after resume sent %d packets, stale dropped %.2f s, reopened %s" % [open_before, footer_now, burst, dropped / rate, reopened])
	R["P pause closes the line at once (footer sent)"] = open_before and footer_now
	R["P resume drops the stale ring (≥ 2.9 s) instead of sending it"] = dropped >= int(rate * 2.9) and burst <= 1
	R["P the next words open a new line"] = reopened
	mic.free()

# ---------------------------------------------------------------------------------------------- X
func _xr() -> void:
	var want := {1: true, 2: true, 3: true, 4: false, 5: false, 6: true, 7: true, 8: true}
	var ok := true
	for st in want:
		if Voice.xr_should_pause(st, true) != want[st]: ok = false; print("[vst] X state %d wrong" % st)
	R["X mic pauses below VISIBLE (off/hidden/stopping), stays live in VISIBLE (menus) + FOCUSED"] = ok
	R["X nobody wearing the headset ⇒ paused even if FOCUSED"] = Voice.xr_should_pause(5, false)

# ---------------------------------------------------------------------------------------------- I
func _input_quirk(voice: Node) -> void:
	AudioServer.set_input_device_active(false)
	var e1 := AudioServer.set_input_device_active(true)
	var e2 := AudioServer.set_input_device_active(true)
	AudioServer.set_input_device_active(false)
	var e3: int = voice._restart_input("selftest")
	print("[vst] I driver %s: start → %d, start again → %d (stuck 'active'), Voice off→on restart → %d" % [AudioServer.get_driver_name(), e1, e2, e3])
	if AudioServer.get_driver_name() == "Dummy":
		R["I Godot quirk reproduced: a failed start, then 'on again' returns OK"] = e1 != OK and e2 == OK
		R["I Voice's restart reports the REAL error (off→on), not a fake OK"] = e3 == e1

# ---------------------------------------------------------------------------------------------- D
func _diag(voice: Node) -> void:
	var line: String = voice.diag_line()
	print("[vst] D sample: " + line)
	var ok := true
	for f in ["drv=", "dev=", "in=", "mix=", "enc=", "cap=", "pkts=", "open=", "peak90=", "thr=", "paused=", "xr=", "backlog=", "overflow="]:
		if not f in line: ok = false; print("[vst] D missing " + f)
	R["D diag line has device, rates, capture/s, packets/s, gate %, levels, pause + xr state"] = ok
	await voice.get_tree().create_timer(max(voice._diag_every, 1.0) * 1.6).timeout
	var logp := OS.get_user_data_dir() + "/logs/godot.log"
	var txt := FileAccess.get_file_as_string(logp)
	var n := txt.count("[voice-diag]")
	print("[vst] D %s has %d [voice-diag] lines while I'm still running (debug build: %s)" % [logp, n, OS.is_debug_build()])
	R["D the 10 s line is in the log file while the game runs (flushed)"] = n >= 1

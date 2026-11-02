extends SceneTree
## MY VOICE DOESN'T PITCH UP WHEN HIS GAME CATCHES UP AFTER A STALL (open list 10-29 L292 part 2).
##   godot --headless --path <project> -s <harness>/unit/voip_catchup_unit.gd
## A real TwoVoipSpeaker (remote_avatar's settings: 0.2 s lag target) decodes a 440 Hz Opus tone sent at real time (one
## 20 ms packet per 20 ms). Then the main thread STALLS 1 s (a hitch in his game: ENet isn't polled, so the packets pile up
## in the socket) and the whole second arrives in ONE frame. Old speaker: it played that backlog at pitch_scale 1.4 — my
## voice a fifth higher — for ~2 s. Now it drops the oldest audio past the latency bound and plays on at 1.0.
## The output pitch is measured on what the mixer actually played (an AudioEffectCapture on the speaker's bus).
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

const SR := 48000
const FRAME := 960                 # 20 ms
var enc
var phase := 0.0
var fcount := 0
var player: AudioStreamPlayer
var spk: Node
var cap: AudioEffectCapture
var pitch_max := 1.0
var pitch_min := 1.0

func header() -> PackedByteArray:
	return JSON.stringify({"opusframesize": FRAME, "opussamplerate": SR, "opuschannels": 1, "lenchunkprefix": 2,
		"opusstreamcount": 0, "opusframecount": 0, "talkingtimestart": 0.0}).to_ascii_buffer()

func next_packet() -> PackedByteArray:
	var n: int = enc.get_required_input_chunk_size()
	var rate := AudioServer.get_input_mix_rate()
	var chunk := PackedVector2Array(); chunk.resize(n)
	for i in n:
		var s := sin(phase) * 0.4; phase += TAU * 440.0 / rate
		chunk[i] = Vector2(s, s)
	enc.process_chunk(chunk)
	var pre := PackedByteArray([fcount % 256, int(fcount / 256) & 127])
	fcount += 1
	return enc.encode_chunk(pre)

## latency the listener hears: what's queued in the decoder + what the speaker still holds back + the output latency
func lag() -> float:
	var held: int = spk.call("pending_frames") if spk.has_method("pending_frames") else 0
	return spk.audioserveroutputlatency + (spk.audio_stream_playback_opus.queue_length_frames() + held) * 1.0 / SR

## dominant frequency of the captured output (zero crossings of a clean tone)
func captured_hz(buf: PackedVector2Array) -> float:
	var zc := 0
	for i in range(1, buf.size()):
		if (buf[i - 1].x < 0.0) != (buf[i].x < 0.0): zc += 1
	return zc * 0.5 / (buf.size() * 1.0 / AudioServer.get_mix_rate()) if buf.size() > 0 else 0.0

func grab_capture() -> PackedVector2Array:
	var n := cap.get_frames_available()
	return cap.get_buffer(n) if n > 0 else PackedVector2Array()

## run the main loop for secs, sending a packet every 20 ms of wall time (send=false: nothing arrives)
func run_for(secs: float, send := true) -> void:
	var t0 := Time.get_ticks_usec()
	var sent_until := t0
	while Time.get_ticks_usec() - t0 < secs * 1e6:
		await physics_frame
		pitch_max = maxf(pitch_max, player.pitch_scale); pitch_min = minf(pitch_min, player.pitch_scale)
		if send:
			while sent_until + 20000 <= Time.get_ticks_usec():
				spk.receive_audio_packet(next_packet()); sent_until += 20000

func _init() -> void:
	await process_frame
	enc = TwovoipOpusEncoder.new()
	enc.initialize(AudioServer.get_input_mix_rate(), SR, 1, TwovoipOpusEncoder.DENOISER_DISABLED, TwovoipOpusEncoder.AGC_DISABLED, FRAME)
	enc.create_opus_encoder(24000, 5, true)
	AudioServer.add_bus(); var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, "VoipTest"); AudioServer.set_bus_send(bus, "Master")
	cap = AudioEffectCapture.new(); cap.buffer_length = 4.0
	AudioServer.add_bus_effect(bus, cap)
	player = AudioStreamPlayer.new(); player.bus = "VoipTest"
	root.add_child(player)
	spk = load("res://addons/twovoip/voiphelper/two_voip_speaker.tscn").instantiate()
	spk.audio_buffer_lag_time_target = 0.2          # as remote_avatar.gd sets it
	player.add_child(spk)
	await process_frame
	var target: float = spk.audio_buffer_lag_time_target
	var bound: float = target + spk.audio_buffer_lag_time_target_tolerance

	spk.receive_audio_packet(header())
	await run_for(2.0)                                  # steady talk: 2 s at real time
	grab_capture()                                      # (discard the start-up)
	await run_for(1.0)
	var steady_hz := captured_hz(grab_capture())
	var steady_lag := lag()
	var steady_pitch_max := pitch_max
	t("V1 steady talk plays at its own pitch (440 Hz, pitch_scale 1.0)", absf(steady_hz - 440.0) < 15.0 and steady_pitch_max == 1.0,
		"%.0f Hz, pitch_scale max %.2f, lag %.2f s" % [steady_hz, steady_pitch_max, steady_lag])

	# THE STALL: the main thread blocks 1 s; the second of packets it should have received arrives in one go
	var burst: Array = []
	OS.delay_msec(1000)
	for k in 50: burst.append(next_packet())
	for p in burst: spk.receive_audio_packet(p)
	var lag_burst := lag()
	grab_capture()
	pitch_max = 1.0; pitch_min = 1.0
	var t_back := -1.0
	var t0 := Time.get_ticks_usec()
	var t_end := t0 + 2_500_000
	var sent_until := t0
	var after := PackedVector2Array()
	var settle: Array[float] = []; var gap_max := 0.0; var t_prev := Time.get_ticks_usec()
	while Time.get_ticks_usec() < t_end:
		await physics_frame
		gap_max = maxf(gap_max, (Time.get_ticks_usec() - t_prev) * 1e-6); t_prev = Time.get_ticks_usec()
		pitch_max = maxf(pitch_max, player.pitch_scale); pitch_min = minf(pitch_min, player.pitch_scale)
		while sent_until + 20000 <= Time.get_ticks_usec():
			spk.receive_audio_packet(next_packet()); sent_until += 20000
		if t_back < 0.0 and lag() <= bound: t_back = (Time.get_ticks_usec() - t0) * 1e-6
		if Time.get_ticks_usec() >= t_end - 1_000_000: settle.append(lag())    # (bugpass3) the whole last second, not one instant
		after.append_array(grab_capture())
	var after_hz := captured_hz(after)
	var lag_now := lag()
	settle.sort()
	var lag_after: float = settle[settle.size() / 2] if not settle.is_empty() else lag_now
	print("  settled (last 1 s, %d samples): lag min %.3f p50 %.3f p90 %.3f max %.3f s; the instant at the end %.3f s; frame gaps max %.0f ms"
		% [settle.size(), settle[0] if settle.size() else -1.0, lag_after, settle[int(settle.size() * 0.9)] if settle.size() else -1.0,
		settle[-1] if settle.size() else -1.0, lag_now, gap_max * 1000.0])
	print("  after the stall: lag %.2f s (bound %.2f), back under the bound after %.2f s, now %.2f s; pitch_scale %.2f..%.2f; played %.0f Hz"
		% [lag_burst, bound, t_back, lag_after, pitch_min, pitch_max, after_hz])
	t("V2 catching up after a 1 s stall never changes the pitch (pitch_scale stays 1.0)", pitch_max == 1.0 and pitch_min == 1.0,
		"pitch_scale %.2f..%.2f" % [pitch_min, pitch_max])
	t("V3 what plays after the stall is still 440 Hz (main: ~616 Hz at 1.4x)", absf(after_hz - 440.0) < 15.0, "%.0f Hz" % after_hz)
	t("V4 the latency is back under the bound within 0.1 s of the backlog arriving (old audio dropped, not sped through)",
		t_back >= 0.0 and t_back < 0.1, "%.2f s" % t_back)
	# (bugpass3 11-02) judged on the MEDIAN of the last second: one instant read 0.30 s on its boundary in a regress (0.21 on rerun) —
	# a packet the loop delivers late under load sits in the queue for a frame, then plays out; that is jitter, not a lag that stayed
	t("V5 and it settles at the target, not starved (%.2f s ≤ lag ≤ %.2f s, median of the last 1 s)" % [target - 0.1, target + 0.1],
		lag_after >= target - 0.1 and lag_after <= target + 0.1, "%.2f s" % lag_after)

	# a small hiccup (120 ms of packets in a bunch — normal network jitter) is NOT dropped
	var dropped0: int = spk.get("dropped_frames") if spk.get("dropped_frames") != null else 0
	OS.delay_msec(120)
	for k in 6: spk.receive_audio_packet(next_packet())
	await run_for(1.0)
	var dropped1: int = spk.get("dropped_frames") if spk.get("dropped_frames") != null else 0
	t("V6 ordinary jitter (a 120 ms bunch) drops nothing", dropped1 == dropped0, "%d frames dropped" % (dropped1 - dropped0))

	# the end of the sentence: everything still held back gets played (nothing stranded behind the end mark)
	spk.receive_audio_packet(JSON.stringify({"opusstreamcount": 0, "opusframecount": fcount, "talkingtimeduration": 1.0, "talkingtimeend": 1.0}).to_ascii_buffer())
	var held_end: int = spk.call("pending_frames") if spk.has_method("pending_frames") else 0
	t("V7 at the stream's end nothing is left held back", held_end == 0, "%d frames" % held_end)
	print("voip_catchup_unit: %d fail" % fails)
	quit(1 if fails else 0)

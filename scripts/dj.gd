extends Node
## DJ — autoload. DJ SET stage 0 (research dj_set §3: "the DJ's client mixes, everyone hears the stream"):
## a LINE-IN PA. Whoever goes ON AIR streams stereo music (Opus 48 kHz, 128 kbps, no denoise/AGC — a second
## TwoVoIP encoder set up for music) through the server to everyone; it plays from the PA speaker (and the EDM stage
## when it's up) on the Music bus. Sources:
##   · LINE: an input device on the DJ's PC (a loopback like VB-Cable / Stereo Mix that Ableton plays into, or an
##     audio interface). While you're on air your voice mic pauses (one input device at a time in Godot).
##   · WAV: a 16-bit WAV streamed from disk in chunks (how I DJ — and the headless tests).
## One DJ at a time (the server enforces it). Late joiners get a mid-stream header.
const BITRATE := 128000
var on_air := false
var source := ""
var _enc: Node = null
var _mic_btn := Button.new()
var _ptt := Button.new()
var _vox := Button.new()
# WAV source (chunked)
var _wav: FileAccess
var _wav_rate := 48000
var _wav_ch := 2
var _wav_total := 0          # frames in the file
var _wav_data_at := 0
var _src_pos := 0.0          # where I am in the file (fractional frames — resampling keeps its phase across chunks)
var _wav_acc := 0.0
# listening
var _decks := {}          # dj peer -> [{player, spk}] (one decoder per place it plays from)
var dj_peer := 0          # server: who's on air (0 = nobody)

func _encoder() -> Node:
	if _enc: return _enc
	_enc = load("res://addons/twovoip/voiphelper/two_voip_mic.tscn").instantiate()
	add_child(_enc)
	for b in [_mic_btn, _ptt, _vox]: b.toggle_mode = true
	_mic_btn.button_pressed = false; _vox.button_pressed = false
	_enc.init_voip_mic(true, _mic_btn, null, _ptt, _vox, null)
	_enc.set_opus_values(48000, 20, 2, BITRATE, 8, false, TwovoipOpusEncoder.DENOISER_DISABLED, TwovoipOpusEncoder.AGC_DISABLED)
	_enc.set_process(false)
	_enc.transmit_audio_packet.connect(_on_packet)
	Net.player_arrived.connect(_on_player_arrived)
	return _enc

## ON AIR from an input device (Zeke: Ableton → loopback/interface)
func go_live_line(device: String) -> String:
	if on_air: stop()
	var e := _encoder()
	if device != "" and device in AudioServer.get_input_device_list(): AudioServer.set_input_device(device)
	if Voice.mic: Voice.mic.set_process(false)                      # the voice mic would eat half the frames
	_mic_btn.button_pressed = true                                   # activates the input device
	_ptt.button_pressed = true
	e.set_process(true)
	on_air = true; source = "line"
	print("[dj] ON AIR — line-in '%s'" % AudioServer.get_input_device())
	return ""

## ON AIR from a WAV file (me / tests)
func go_live_wav(path: String) -> String:
	if on_air: stop()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return "can't open " + path
	if f.get_buffer(4).get_string_from_ascii() != "RIFF": return "not a WAV"
	f.seek(12)
	var data_at := -1; var data_len := 0
	while f.get_position() + 8 <= f.get_length():
		var id := f.get_buffer(4).get_string_from_ascii(); var ln := f.get_32()
		if id == "fmt ":
			var here := f.get_position()
			f.get_16(); _wav_ch = f.get_16(); _wav_rate = f.get_32(); f.get_32(); f.get_16()
			if f.get_16() != 16: return "only 16-bit PCM WAV"
			f.seek(here + ln + (ln & 1))
		elif id == "data":
			data_at = f.get_position(); data_len = ln; break
		else: f.seek(f.get_position() + ln + (ln & 1))
	if data_at < 0: return "no audio data"
	_wav = f; _wav_data_at = data_at; _wav_total = min(data_len, f.get_length() - data_at) / (2 * _wav_ch)
	_src_pos = 0.0; _wav_acc = 0.0
	_encoder().set_process(false)
	_ptt.button_pressed = true
	on_air = true; source = "wav"
	print("[dj] ON AIR — %s (%.0f s)" % [path.get_file(), _wav_total / float(_wav_rate)])
	return ""

func stop() -> void:
	if not on_air: return
	on_air = false
	_ptt.button_pressed = false
	if _enc:
		_enc.processtalkstreamends(false)                           # sends the footer
		_enc.set_process(false)
	if source == "line":
		_mic_btn.button_pressed = false
		if Voice.mic and not Voice._feed_only and not Voice._test_tone: Voice.mic.set_process(true)
	_wav = null; source = ""
	print("[dj] off air")

func _process(delta: float) -> void:
	if on_air and source == "wav": _pump_wav(delta)

func _pump_wav(delta: float) -> void:
	var e := _enc
	var n: int = e.opusencoder.get_required_input_chunk_size()
	var out_rate := AudioServer.get_input_mix_rate()
	var ratio := float(_wav_rate) / out_rate
	_wav_acc += out_rate * min(delta, 0.25)
	while _wav_acc >= n:
		_wav_acc -= n
		var first := int(floor(_src_pos)); var last := int(floor(_src_pos + n * ratio)) + 1
		if first >= _wav_total: stop(); return
		_wav.seek(_wav_data_at + first * 2 * _wav_ch)
		var buf := _wav.get_buffer((min(last, _wav_total - 1) - first + 1) * 2 * _wav_ch)
		var frames: int = buf.size() / (2 * _wav_ch)
		if frames < 1: stop(); return
		var chunk := PackedVector2Array(); chunk.resize(n)
		for k in n:
			var src := _src_pos + k * ratio - first; var j := int(src); var fr := src - j
			var j1: int = min(j + 1, frames - 1); j = min(j, frames - 1)
			var l0 := buf.decode_s16(j * 2 * _wav_ch) / 32768.0; var l1 := buf.decode_s16(j1 * 2 * _wav_ch) / 32768.0
			var r0 := l0; var r1 := l1
			if _wav_ch > 1:
				r0 = buf.decode_s16(j * 2 * _wav_ch + 2) / 32768.0; r1 = buf.decode_s16(j1 * 2 * _wav_ch + 2) / 32768.0
			chunk[k] = Vector2(l0 + (l1 - l0) * fr, r0 + (r1 - r0) * fr)
		_src_pos += n * ratio
		e.opusencoder.process_chunk(chunk)
		e.processvox(e.opusencoder.get_peak(), 0.0, e.opusencoder.get_current_chunk())
		e.processtalkstreamends(true)
		if e.currentlytalking: e.processopuschunk()

## ---------- network ----------
func _on_packet(packet: PackedByteArray) -> void:
	if not Net.online(): _hear(Props.my_id(), packet); return       # offline: hear it myself at the speaker
	if Net.is_server: return
	if packet.size() > 0 and packet[0] == 123: _ctrl_up.rpc_id(1, packet)
	else: _up.rpc_id(1, packet)

func _on_player_arrived(id: int) -> void:
	if on_air and _enc and _enc.currentlytalking:
		var h = _enc.request_audio_json_packet_mid_header()
		if h is Dictionary: h = JSON.stringify(h).to_ascii_buffer()
		if h: _ctrl_to.rpc_id(1, id, h)

func _server_ok(who: int, packet: PackedByteArray) -> bool:
	if not Net.names.has(who) or packet.size() > 4000: return false
	if dj_peer != 0 and dj_peer != who and Net.names.has(dj_peer): return false     # one DJ at a time
	dj_peer = who
	return true

@rpc("any_peer", "unreliable_ordered", "call_remote", 1)
func _up(packet: PackedByteArray) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not _server_ok(who, packet) or not Net._rate_ok(who, "voice"): return
	for other in Net.names.keys(): if other != who: _down.rpc_id(other, who, packet)

@rpc("any_peer", "reliable", "call_remote", 1)
func _ctrl_up(packet: PackedByteArray) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not _server_ok(who, packet) or not Net._rate_ok(who, "ctrl"): return
	var txt := packet.get_string_from_ascii()
	if "talkingtimeend" in txt: dj_peer = 0                          # the footer: they've gone off air
	for other in Net.names.keys(): if other != who: _ctrl_down.rpc_id(other, who, packet)

@rpc("any_peer", "reliable", "call_remote", 1)
func _ctrl_to(to: int, packet: PackedByteArray) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if who != dj_peer or not Net.names.has(to): return
	_ctrl_down.rpc_id(to, who, packet)

@rpc("authority", "unreliable_ordered", "call_remote", 1)
func _down(from: int, packet: PackedByteArray) -> void:
	_hear(from, packet)

@rpc("authority", "reliable", "call_remote", 1)
func _ctrl_down(from: int, packet: PackedByteArray) -> void:
	_hear(from, packet)

## a listener: play the DJ stream at the PA speaker (+ the stage when it's up)
func _hear(from: int, packet: PackedByteArray) -> void:
	if Net.is_server and Net.online(): return
	if not _decks.has(from): _decks[from] = _make_outputs()
	var is_json: bool = packet.size() > 2 and packet[0] == 123 and packet[packet.size() - 1] == 125
	for o in _decks[from]:
		if not o.got_header and not is_json: continue                  # joined mid-set: wait for the (mid) header
		if is_json: o.got_header = true
		o.spk.receive_audio_packet(packet)

func _make_outputs() -> Array:
	var outs := []
	var pa = Net.world.get_node_or_null("PASystem") if Net.world else null
	var at: Node3D = pa.speaker if pa else (Net.world if Net.world else null)
	if at == null: return outs
	var p := AudioStreamPlayer3D.new(); p.name = "DJStream"; p.bus = "Music"
	p.unit_size = 10.0; p.max_distance = 90.0; p.max_db = 6.0; p.attenuation_filter_cutoff_hz = 12000.0
	at.add_child(p)
	var spk = load("res://addons/twovoip/voiphelper/two_voip_speaker.tscn").instantiate()
	spk.audio_buffer_lag_time_target = 0.3
	p.add_child(spk)
	outs.append({"player": p, "spk": spk, "got_header": false})
	return outs

func status() -> Dictionary:
	var listening := []
	for k in _decks: for o in _decks[k]: listening.append({"from": k, "playing": o.player.playing})
	return {"on_air": on_air, "source": source, "input_device": AudioServer.get_input_device(), "devices": AudioServer.get_input_device_list(), "listening": listening}

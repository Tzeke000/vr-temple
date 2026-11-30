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
const Acoustics = preload("res://scripts/acoustics.gd")
var on_air := false
var _voice_device := ""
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
	_voice_device = AudioServer.get_input_device()                    # put it back when I go off air
	if device != "" and device in AudioServer.get_input_device_list(): AudioServer.set_input_device(device)
	Voice.pause_mic("dj", true)                                     # the voice mic would eat half the frames
	_mic_btn.button_pressed = true                                   # activates the input device
	_ptt.button_pressed = true
	e.set_process(true)
	on_air = true; source = "line"
	print("[dj] ON AIR — line-in '%s'" % AudioServer.get_input_device())
	return ""

## ON AIR from ABLETON (Zeke 10-23: "it should come from the speakers, not my microphone"): the free Cockos ReaStream
## plugin on Ableton's Master track sends its audio as UDP to 127.0.0.1:58710 (research ableton_to_game_audio):
## 'MRSR' · u32 packet size · 32-byte identifier · u8 channels · u32 sample rate · u16 audio bytes · planar float32.
## Ableton's soundcard is the clock: encode whenever enough has arrived. The voice mic is never touched.
const RS_PORT := 58710
var _rs_udp := PacketPeerUDP.new()
var _rs_fifo := PackedVector2Array()
var _rs_rate := 48000
var _rs_pos := 0.0
var rs_seen := {}            # identifier -> packets (shown in status: helps set the plugin up)
var rs_last := -100.0
func go_live_reastream() -> String:
	if on_air: stop()
	if not _rs_udp.is_bound():
		var err := _rs_udp.bind(RS_PORT, "*", 1 << 20)
		if err != OK: return "UDP %d is busy (error %d)" % [RS_PORT, err]
	_encoder().set_process(false)
	_rs_fifo = PackedVector2Array(); _rs_pos = 0.0
	_ptt.button_pressed = true
	on_air = true; source = "reastream"
	print("[dj] ON AIR — Ableton via ReaStream (UDP %d)" % RS_PORT)
	return ""

func _pump_reastream() -> void:
	while _rs_udp.get_available_packet_count() > 0:
		var p := _rs_udp.get_packet()
		var ip := _rs_udp.get_packet_ip()
		if not (ip.begins_with("127.") or ip.begins_with("192.168.") or ip.begins_with("10.") or ip == "::1"): continue
		if p.size() < 47 or p.slice(0, 4).get_string_from_ascii() != "MRSR": continue
		var size := p.decode_u32(4)
		var z := p.find(0, 8)
		var id := p.slice(8, z if z >= 8 and z < 40 else 40).get_string_from_ascii()
		rs_seen[id] = int(rs_seen.get(id, 0)) + 1
		var nch := p.decode_u8(40); _rs_rate = p.decode_u32(41); var nb := p.decode_u16(45)
		if size > p.size() or nch == 0 or nb % (4 * nch) != 0 or 47 + nb > size or _rs_rate < 8000 or _rs_rate > 192000: continue
		var f := p.slice(47, 47 + nb).to_float32_array(); var fr: int = f.size() / nch
		for k in fr: _rs_fifo.append(Vector2(f[k], f[fr + k] if nch > 1 else f[k]))
		rs_last = Time.get_ticks_msec() / 1000.0
	var e := _enc
	var n: int = e.opusencoder.get_required_input_chunk_size()
	var ratio := float(_rs_rate) / AudioServer.get_input_mix_rate()
	while _rs_fifo.size() - _rs_pos >= n * ratio + 2:
		var chunk := PackedVector2Array(); chunk.resize(n)
		for k in n:
			var sp := _rs_pos + k * ratio; var j := int(sp)
			chunk[k] = _rs_fifo[j].lerp(_rs_fifo[j + 1], sp - j)
		_rs_pos += n * ratio
		var used := int(_rs_pos); _rs_fifo = _rs_fifo.slice(used); _rs_pos -= used
		e.opusencoder.process_chunk(chunk)
		e.processvox(e.opusencoder.get_peak(), 0.0, e.opusencoder.get_current_chunk())
		e.processtalkstreamends(true)
		if e.currentlytalking: e.processopuschunk()
	if _rs_fifo.size() > _rs_rate: _rs_fifo = _rs_fifo.slice(_rs_fifo.size() - _rs_rate / 10); _rs_pos = 0.0    # >1 s behind: catch up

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

## ON AIR from the DECKS (dj_decks.gd plays on DJMix; we stream its capture)
func go_live_mix() -> String:
	if on_air: stop()
	_encoder().set_process(false)
	if _cap: _cap.clear_buffer()
	_ptt.button_pressed = true
	on_air = true; source = "mix"
	print("[dj] ON AIR — decks")
	return ""

func _pump_mix() -> void:
	var e := _enc
	var n: int = e.opusencoder.get_required_input_chunk_size()
	var ratio := AudioServer.get_mix_rate() / AudioServer.get_input_mix_rate()
	var need := int(ceil(n * ratio))
	while _cap and _cap.get_frames_available() >= need:
		var src := _cap.get_buffer(need)
		var chunk := PackedVector2Array(); chunk.resize(n)
		for k in n: chunk[k] = src[min(int(k * ratio), need - 1)]
		e.opusencoder.process_chunk(chunk)
		e.processvox(e.opusencoder.get_peak(), 0.0, e.opusencoder.get_current_chunk())
		e.processtalkstreamends(true)
		if e.currentlytalking: e.processopuschunk()

func stop() -> void:
	if not on_air: return
	on_air = false
	_ptt.button_pressed = false
	if _enc:
		_enc.processtalkstreamends(false)                           # sends the footer
		_enc.set_process(false)
	if source == "line":
		_mic_btn.button_pressed = false
		if _voice_device != "": AudioServer.set_input_device(_voice_device)
		Voice.pause_mic("dj", false)                                # resumes + restarts the input this DJ node stopped
	_wav = null; source = ""
	print("[dj] off air")

## every place the DJ stream plays from: the PA's table speaker + the EDM stage stacks when it's up (each carries meta spl_1m)
func music_places() -> Array:
	var places: Array = []
	var pa = Net.world.get_node_or_null("PASystem") if Net.world else null
	if pa and is_instance_valid(pa.speaker): places.append(pa.speaker)
	places.append_array(get_tree().get_nodes_in_group("dj_speaker"))
	return places

func _process(delta: float) -> void:
	if not _decks.is_empty():                                      # each output's level at MY ears (a stack ≫ the table speaker)
		var ear := Acoustics.listener(self)
		for k in _decks:
			for o in _decks[k]:
				if not is_instance_valid(o.player) or not is_instance_valid(o.at): continue
				var l := Acoustics.spl_at(float(o.at.get_meta("spl_1m", Acoustics.CLASSES.bt_table)), (o.at as Node3D).global_position.distance_to(ear))
				o.player.volume_db = lerpf(o.player.volume_db, Acoustics.game_db(l), clampf(delta * 8.0, 0.0, 1.0))
	if on_air and source == "wav": _pump_wav(delta)
	elif on_air and source == "mix": _pump_mix()
	elif on_air and source == "reastream": _pump_reastream()
	if on_air and source != "mix" and _enc: _analyze_own(_enc.opusencoder.get_current_chunk())

## The DJ doesn't hear their own set through the game (Ableton / line-in / a WAV go straight out), so the Music-bus
## analyzer on THEIR machine heard silence — and the DJ's machine is the one that leads the light show. Analyse the
## outgoing audio itself: loudness (RMS) and a kick estimate from a ~150 Hz low-pass (time domain, one chunk/frame).
var _own_t := -100.0
var _own_rms := 0.0
var _own_low := 0.0
var _lp := 0.0
var _own_last_chunk = null
func _analyze_own(chunk) -> void:
	if not (chunk is PackedVector2Array) or chunk.is_empty() or chunk == _own_last_chunk: return
	_own_last_chunk = chunk
	var a := 1.0 - exp(-TAU * 150.0 / 48000.0)
	var s2 := 0.0; var l2 := 0.0
	for v in chunk:
		var m: float = (v.x + v.y) * 0.5
		_lp += a * (m - _lp)
		s2 += m * m; l2 += _lp * _lp
	_own_rms = sqrt(s2 / chunk.size()); _own_low = sqrt(l2 / chunk.size())
	_own_t = Time.get_ticks_msec() / 1000.0

func _own_fresh() -> bool:
	return on_air and source != "mix" and Time.get_ticks_msec() / 1000.0 - _own_t < 0.5 and _own_rms > 0.003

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
	if dj_peer != 0 and dj_peer != who and Net.names.has(dj_peer) and Net.admins.has(who) and not Net.admins.has(dj_peer):
		# (audit L1) a HOST taking the decks takes them over: whoever was on air is told and goes off air for everyone
		Net.tell.rpc_id(dj_peer, "%s (host) took over the decks" % str(Net.names.get(who, "the host")))
		print("[dj] host %s took the decks from %s" % [Net.names.get(who, who), Net.names.get(dj_peer, dj_peer)])
		dj_peer = 0
	if dj_peer != 0 and dj_peer != who and Net.names.has(dj_peer):          # one DJ at a time — tell them, once in a while
		if Time.get_ticks_msec() - int(_told.get(who, 0)) > 10000:
			_told[who] = Time.get_ticks_msec(); Net.tell.rpc_id(who, "%s is DJing right now — you're not on air" % str(Net.names.get(dj_peer, "someone")))
		return false
	if dj_peer != who: dj_peer = who; current_dj = who; _dj_is.rpc(who)
	return true

@rpc("authority", "reliable")
func _dj_is(peer: int) -> void:
	current_dj = peer

@rpc("any_peer", "unreliable_ordered", "call_remote", 1)
func _up(packet: PackedByteArray) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not _server_ok(who, packet) or not Net._rate_ok(who, "music"): return
	for other in Net.names.keys(): if other != who: _down.rpc_id(other, who, packet)

@rpc("any_peer", "reliable", "call_remote", 1)
func _ctrl_up(packet: PackedByteArray) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not _server_ok(who, packet) or not Net._rate_ok(who, "ctrl"): return
	var txt := packet.get_string_from_ascii()
	if "talkingtimeend" in txt: dj_peer = 0; current_dj = 0; _dj_is.rpc(0)   # the footer: they've gone off air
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

## a listener: play the DJ stream at the PA speaker + every "dj_speaker" marker (the EDM stage's stacks when it's up).
## Outputs that appear mid-set (the stage gets summoned) join with a synthesized mid-stream header.
var _hdr := {}            # dj peer -> last start header (Dictionary)
var _fi := {}             # dj peer -> last audio frame number
var _last_pkt := -100.0
func _hear(from: int, packet: PackedByteArray) -> void:
	if Net.is_server and Net.online(): return
	if packet.size() > 2 and packet[0] != 123: _last_pkt = Time.get_ticks_msec() / 1000.0
	var is_json: bool = packet.size() > 2 and packet[0] == 123 and packet[packet.size() - 1] == 125
	if is_json:
		var h = JSON.parse_string(packet.get_string_from_ascii())
		if h is Dictionary and h.has("talkingtimestart"): _hdr[from] = h
	elif packet.size() > 2:
		_fi[from] = packet[0] + (packet[1] & 127) * 256
	_ensure_outputs(from)
	for o in _decks[from]:
		if not o.got_header:
			if is_json: o.got_header = true
			elif _hdr.has(from) and _fi.has(from):
				var mh: Dictionary = _hdr[from].duplicate(); mh["opusframecount"] = max(int(_fi[from]) - 1, 1)
				o.spk.receive_audio_packet(JSON.stringify(mh).to_ascii_buffer()); o.got_header = true
			else: continue
		o.spk.receive_audio_packet(packet)

func _ensure_outputs(from: int) -> void:
	if not _decks.has(from): _decks[from] = []
	var outs: Array = _decks[from]
	for o in outs.duplicate(): if not is_instance_valid(o.player): outs.erase(o)       # the stage was dismissed
	for at in music_places():
		var have := false
		for o in outs: if o.at == at: have = true
		if have: continue
		var p := AudioStreamPlayer3D.new(); p.name = "DJStream"; p.bus = "Music"
		Acoustics.setup(p)                                         # level from the speaker's real SPL (acoustics.gd), every frame
		at.add_child(p)
		var spk = load("res://addons/twovoip/voiphelper/two_voip_speaker.tscn").instantiate()
		spk.audio_buffer_lag_time_target = 0.3
		p.add_child(spk)
		outs.append({"player": p, "spk": spk, "got_header": false, "at": at})

## ---------- what the music is doing right now (for lights): a spectrum analyzer on the Music bus ----------
var _an_idx := -1
var _an_mix_idx := -1     # the DJ's own decks (DJMix) — the DJ hears them directly, not through the stream
var _kick_mean := 0.0
var kick := 0.0           # 0..1, jumps on kick drums, decays
var level := 0.0          # 0..1 overall loudness
var bass := 0.0           # raw low-band (≤150 Hz) loudness — only compared with itself (drops = the bass coming back)
var current_dj := 0      # who's on air (the server tells everyone)
var _told := {}
var _cap: AudioEffectCapture
func _ready() -> void:
	# the decks' bus: the DJ hears it directly, and its capture is what goes on air (source "mix")
	if AudioServer.get_bus_index("DJMix") == -1:
		AudioServer.add_bus(); var di := AudioServer.bus_count - 1
		AudioServer.set_bus_name(di, "DJMix"); AudioServer.set_bus_send(di, "Master")
		_cap = AudioEffectCapture.new(); _cap.buffer_length = 0.5; AudioServer.add_bus_effect(di, _cap)
		var da := AudioEffectSpectrumAnalyzer.new(); da.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_1024; da.buffer_length = 0.1
		AudioServer.add_bus_effect(di, da); _an_mix_idx = AudioServer.get_bus_effect_count(di) - 1
	var bi := AudioServer.get_bus_index("Music")
	if bi == -1: return
	var a := AudioEffectSpectrumAnalyzer.new(); a.fft_size = AudioEffectSpectrumAnalyzer.FFT_SIZE_1024; a.buffer_length = 0.1
	_an_idx = load("res://scripts/sfx_duck.gd").add_pre_duck("Music", a)   # (d7b-rest-1115) BEFORE the speech/gunshot ducks: the wall follows the music

## 16 log-spaced bands 40 Hz … 16 kHz (the LED wall's spectrum bars)
var _bands := []
func bands16() -> Array:
	if _bands.size() != 16: _bands.resize(16)
	var mix := _decks_playing() and _an_mix_idx >= 0
	if _an_idx < 0 and not mix: _bands.fill(0.0); return _bands
	var inst = AudioServer.get_bus_effect_instance(AudioServer.get_bus_index("DJMix" if mix else "Music"), _an_mix_idx if mix else _an_idx)
	for i in 16:
		var lo := 40.0 * pow(400.0, i / 16.0); var hi := 40.0 * pow(400.0, (i + 1) / 16.0)
		var m: Vector2 = inst.get_magnitude_for_frequency_range(lo, hi) if inst else Vector2.ZERO
		_bands[i] = clamp((m.x + m.y) * 0.5 * (6.0 + i * 1.5), 0.0, 1.0)
	return _bands

## the stage show's look/lasers/strobe: chosen by the DJ (or the server when nobody's on air), seen by everyone
func share_show(c: Dictionary) -> void:
	if not Net.online(): return
	if Net.is_server: _show_down.rpc(c)
	else: _show_up.rpc_id(1, c)

static func _show_ok(c: Dictionary) -> bool:
	if c.size() > 4: return false
	for k in c: if not k in ["look", "lasers", "strobe", "speed"]: return false
	if c.has("speed") and not (c.speed is float or c.speed is int): return false
	return true

@rpc("any_peer", "reliable")
func _show_up(c: Dictionary) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "action") or not _show_ok(c): return
	if dj_peer != 0 and dj_peer != who and not Net.admins.has(who): return          # the DJ (or a host) runs the lights
	var sh = get_tree().get_first_node_in_group("stage_show")
	if sh: sh.apply(c)
	for other in Net.names.keys(): if other != who: _show_down.rpc_id(other, c)

@rpc("authority", "reliable")
func _show_down(c: Dictionary) -> void:
	if not _show_ok(c): return
	var sh = get_tree().get_first_node_in_group("stage_show")
	if sh: sh.apply(c)

func music_playing() -> bool:
	if _decks_playing() or _own_fresh(): return true
	var sm = get_tree().get_first_node_in_group("stage_mixer")          # (stage-1105) the song mixer plays on the Music bus
	if sm and sm.playing(): return true
	return Time.get_ticks_msec() / 1000.0 - _last_pkt < 1.5           # the TwoVoIP player never stops "playing" after a set ends

func _decks_playing() -> bool:
	var dk = get_tree().get_first_node_in_group("dj_decks")
	if dk == null: return false
	for d in dk.decks: if d.player.playing: return true
	return false

func band(lo: float, hi: float) -> float:
	var mix := _decks_playing() and _an_mix_idx >= 0
	if _an_idx < 0 and not mix: return 0.0
	var inst = AudioServer.get_bus_effect_instance(AudioServer.get_bus_index("DJMix" if mix else "Music"), _an_mix_idx if mix else _an_idx)
	if inst == null: return 0.0
	var m: Vector2 = inst.get_magnitude_for_frequency_range(lo, hi)
	return (m.x + m.y) * 0.5

func _physics_process(delta: float) -> void:
	_mixer_tick(delta)
	if _own_fresh():                                     # I'm the DJ: read my own outgoing audio
		_kick_mean = lerpf(_kick_mean, _own_low, clamp(delta * 1.5, 0.0, 1.0))
		var hit0: float = clamp((_own_low - _kick_mean * 1.25) / max(_kick_mean, 1e-4), 0.0, 1.0)
		kick = max(kick - delta * 4.0, hit0)
		level = lerpf(level, clamp(_own_rms * 3.5, 0.0, 1.0), clamp(delta * 8.0, 0.0, 1.0))
		bass = _own_low
		return
	if _an_idx < 0 or not music_playing(): kick = move_toward(kick, 0.0, delta * 3.0); level = move_toward(level, 0.0, delta); bass = 0.0; return
	var k := band(40.0, 120.0)
	_kick_mean = lerpf(_kick_mean, k, clamp(delta * 1.5, 0.0, 1.0))
	var hit: float = clamp((k - _kick_mean * 1.25) / max(_kick_mean, 1e-4), 0.0, 1.0)      # a rise above the running mean = a kick
	kick = max(kick - delta * 4.0, hit)
	level = lerpf(level, clamp(band(40.0, 16000.0) * 8.0, 0.0, 1.0), clamp(delta * 8.0, 0.0, 1.0))
	bass = band(40.0, 150.0)

func status() -> Dictionary:
	var listening := []
	for k in _decks: for o in _decks[k]: listening.append({"from": k, "playing": o.player.playing})
	return {"reastream_seen": rs_seen, "reastream_live": Time.get_ticks_msec() / 1000.0 - rs_last < 1.0, "on_air": on_air, "source": source, "input_device": AudioServer.get_input_device(), "devices": AudioServer.get_input_device_list(), "listening": listening}

## ---------- STAGE MIXER (stage-1105 S3/S4): the server holds the two-deck mix STATE; every peer plays the shipped songs from it ----------
const StageMixer := preload("res://scripts/stage_mix.gd")
var mixer: Dictionary = StageMixer.new_state()
var mixer_lengths := {}          ## song id -> s (filled by the stage's mixer node; the server's headless copy loads them too)
var mixer_clock_off := 0.0       ## server clock − my clock (from every state the server sends)
var _mix_beat := 0.0

## the SERVER's clock (s): its own on the server/offline, mine + the offset it last told me everywhere else
func mixer_now() -> float:
	var me := Time.get_ticks_usec() / 1e6
	return me if (not Net.online() or Net.is_server) else me + mixer_clock_off

## a control was used here. Offline: apply. Client: ask the server. Returns "" or why it can't (shown to the player).
func mixer_cmd(c: Dictionary) -> String:
	if not Net.online():
		var why := _mixer_try(Props.my_id(), c)
		return why
	if Net.is_server: return _mixer_try(1, c)
	_mix_up.rpc_id(1, c)
	return ""

func _mixer_try(who: int, c: Dictionary) -> String:
	var dj := int(mixer.dj)
	if dj != 0 and dj != who and (not Net.online() or Net.names.has(dj)) and not (Net.online() and Net.admins.has(who)):
		return "%s is DJing right now" % str(Net.names.get(dj, "someone"))
	if dj_peer != 0 and dj_peer != who and Net.names.has(dj_peer):
		return "%s is on air with their own set" % str(Net.names.get(dj_peer, "someone"))
	if mixer_lengths.is_empty(): _mixer_load_lengths()
	var why := StageMixer.apply(mixer, c, mixer_now(), mixer_lengths)
	if why != "": return why
	mixer.dj = who; mixer.idle_since = 0.0
	_mixer_broadcast()
	return ""

func _mixer_load_lengths() -> void:
	for s in StageMixer.songs():
		var st: AudioStream = load(s.path) if (s.path as String).begins_with("res://") else AudioStreamOggVorbis.load_from_file(s.path)
		if st: mixer_lengths[s.id] = st.get_length()

func _mixer_broadcast(to := 0) -> void:
	if not Net.online() or not Net.is_server: return
	if to != 0: _mix_down.rpc_id(to, mixer, mixer_now()); return
	for p in Net.names.keys(): if p != 1: _mix_down.rpc_id(p, mixer, mixer_now())

@rpc("any_peer", "reliable", "call_remote", 1)
func _mix_up(c: Dictionary) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "ctrl"): return
	var why := _mixer_try(who, c)
	if why != "": Net.tell.rpc_id(who, why); _mixer_broadcast(who)     # refused: tell them + put their controls back

@rpc("any_peer", "reliable", "call_remote", 1)
func _mix_hello() -> void:                 # a peer's stage just appeared: send it the mix
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if Net.names.has(who) and Net._rate_ok(who, "action"): _mixer_broadcast(who)

@rpc("authority", "reliable", "call_remote", 1)
func _mix_down(st: Dictionary, server_now: float) -> void:
	if not (st.get("decks") is Array) or st.decks.size() != 2: return
	mixer_clock_off = server_now - Time.get_ticks_usec() / 1e6        # (reliable channel: ~½ RTT late — tens of ms at most)
	mixer = st

func mixer_hello() -> void:
	if Net.online() and not Net.is_server: _mix_hello.rpc_id(1)

## the server: decks that ran out stop, an idle mixer frees the decks, a heartbeat keeps everyone's clock offset fresh
func _mixer_tick(delta: float) -> void:
	if Net.online() and not Net.is_server: return
	var now := mixer_now()
	if StageMixer.settle(mixer, now, mixer_lengths): _mixer_broadcast()
	if int(mixer.dj) != 0 and not StageMixer.any_playing(mixer):
		if float(mixer.idle_since) == 0.0: mixer.idle_since = now
		elif now - float(mixer.idle_since) > StageMixer.IDLE_RELEASE_S or (Net.online() and not Net.names.has(int(mixer.dj))):
			mixer.dj = 0; mixer.idle_since = 0.0; mixer.rev = int(mixer.rev) + 1; _mixer_broadcast()
	_mix_beat += delta
	if _mix_beat > 10.0: _mix_beat = 0.0; _mixer_broadcast()

## who's on the decks now (the "who's DJing" board): the mixer's DJ, else whoever's streaming
func dj_name() -> String:
	var id := int(mixer.dj) if int(mixer.dj) != 0 else current_dj
	if id == 0: return ""
	if not Net.online(): return "you"
	return str(Net.names.get(id, ""))

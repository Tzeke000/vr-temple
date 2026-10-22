extends Node
## Voice — autoload. Proximity voice chat over the existing ENet session (TwoVoIP/Opus, MIT).
## Mic → TwoVoipMic (RNNoise denoise, NO auto-gain so a yell stays louder than a whisper) →
## Opus packets → server → every other player → that speaker's RemoteAvatar AudioStreamPlayer3D
## (TwoVoipSpeaker). Distance: inverse-distance falloff, silent beyond MAX_HEAR_M. Echo: the
## player sits on the "Voice" bus and Godot's Area3D reverb sends it to a reverb bus when the
## TALKER is inside a reverb zone (big halls echo, a yell echoes more because it's louder).
## Open-mic by default (voice activated); push-to-talk = Settings ▸ Audio. Desktop PTT = hold V,
## VR PTT = hold left X.

const MAX_HEAR_M := 32.0
var mic: Node                    # TwoVoipMic
var _mic_on := Button.new()
var _ptt := Button.new()
var _vox := Button.new()
var active := false
var talking := false
var _test_tone := false
var _tone_phase := 0.0

func start() -> void:
	if active: return
	active = true
	_test_tone = Net.arg("voicetest") != ""
	for b in [_mic_on, _ptt, _vox]: b.toggle_mode = true
	_mic_on.button_pressed = bool(Settings.get_value("audio", "mic_on")) and not _test_tone
	_vox.button_pressed = Settings.get_value("audio", "voice_mode") != "push"
	mic = load("res://addons/twovoip/voiphelper/two_voip_mic.tscn").instantiate()
	add_child(mic)
	mic.init_voip_mic(true, _mic_on, null, _ptt, _vox, null)
	# RNNoise strips steady tones as "noise", so the headless tone test runs without it
	var den := TwovoipOpusEncoder.DENOISER_DISABLED if _test_tone else TwovoipOpusEncoder.DENOISER_RNNOISE
	mic.set_opus_values(48000, 20, 1, 24000, 5, true, den, TwovoipOpusEncoder.AGC_DISABLED)
	mic.set_vox_threshhold(float(Settings.get_value("audio", "vox_threshold")))
	mic.transmit_audio_packet.connect(_on_packet)
	Settings.changed.connect(_on_setting)
	Net.player_arrived.connect(_on_player_arrived)
	if _test_tone:
		mic.set_process(false)          # we feed the encoder ourselves (headless test, no mic)
	print("[voice] ready (mic %s, %s)" % ["on" if _mic_on.button_pressed else "off", "open mic" if _vox.button_pressed else "push-to-talk"])

func _on_setting(s: String, k: String, v: Variant) -> void:
	if s != "audio": return
	match k:
		"mic_on": _mic_on.button_pressed = bool(v)
		"voice_mode":
			_vox.button_pressed = v != "push"
		"vox_threshold": if mic: mic.set_vox_threshhold(float(v))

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
	if not Net.online() or Net.is_server: return
	talking = mic.currentlytalking
	if packet.size() > 0 and packet[0] == 123:     # '{' → stream header/footer: must arrive
		Net.voice_ctrl.rpc_id(1, packet)
	else:
		Net.voice_up.rpc_id(1, packet)

## --voicetest: feed a 440 Hz tone through the real encoder instead of the mic.
func _process(delta: float) -> void:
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

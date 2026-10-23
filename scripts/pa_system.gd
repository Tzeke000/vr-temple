extends Node3D
## MICROPHONE + BLUETOOTH SPEAKER (Zeke 10-23: "a microphone with sound physics so it makes you louder through whatever
## speaker the microphone is connected to"). Both are real props — carry the speaker anywhere.
## Hold the mic at someone's mouth (≤ LIVE_M) and their voice ALSO comes out of the speaker, louder and carrying
## further. Research §6: decode the talker's stream a SECOND time at the speaker. Every listener does this locally
## from synced positions — no new network messages. A decoder per talker is warmed up when the mic comes within
## WARM_M of them (it joins mid-sentence with a synthesized mid-speech header) and dropped when it's been far a while.
const WARM_M := 1.5
const LIVE_M := 0.3
const OFF_M := 0.5
var mic: RigidBody3D
var speaker: RigidBody3D
var _taps := {}            # remote instance id -> {"player", "spk", "far_t", "ra"}
var _led: OmniLight3D
var _led_mat: StandardMaterial3D

func _ready() -> void:
	var wood := PBR.mat("wood", 1.0, Color(0.35, 0.25, 0.2))
	var top := MeshInstance3D.new(); var tm := BoxMesh.new(); tm.size = Vector3(0.8, 0.05, 0.5)
	top.mesh = tm; top.position = Vector3(0, 0.95, 0); top.material_override = wood; add_child(top); Solid.box(top)
	var leg := MeshInstance3D.new(); var lm := CylinderMesh.new(); lm.top_radius = 0.04; lm.bottom_radius = 0.12; lm.height = 0.93
	leg.mesh = lm; leg.position = Vector3(0, 0.465, 0); leg.material_override = wood; add_child(leg); Solid.box(leg)
	mic = RigidBody3D.new(); mic.set_script(load("res://scripts/prop.gd")); mic.prop_id = "pa_mic"
	mic.parts = [{"k": "cylinder", "s": Vector3(0.016, 0.16, 0), "c": Color(0.12, 0.12, 0.13), "m": "plastic", "o": Transform3D()},
		{"k": "ball", "s": Vector3(0.03, 0, 0), "c": Color(0.7, 0.72, 0.75), "m": "metal", "o": Transform3D(Basis(), Vector3(0, 0.1, 0))}]
	mic.parts[1]["m"] = "plastic"          # a grille ball, not solid steel (keeps it ~0.2 kg)
	mic.transform = Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(-0.2, 1.0, 0.05)); add_child(mic); Props.register(mic)
	speaker = RigidBody3D.new(); speaker.set_script(load("res://scripts/prop.gd")); speaker.prop_id = "pa_speaker"
	speaker.parts = [{"k": "box", "s": Vector3(0.2, 0.3, 0.16), "c": Color(0.1, 0.1, 0.12), "m": "plastic", "o": Transform3D()}]
	speaker.position = Vector3(0.22, 1.13, 0.0); add_child(speaker); Props.register(speaker)
	for k in 2:                                                    # two drivers on the front (+Z)
		var cone := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.055 - k * 0.025; cm.bottom_radius = cm.top_radius; cm.height = 0.01
		cone.mesh = cm; cone.rotation_degrees = Vector3(90, 0, 0); cone.position = Vector3(0, -0.05 + k * 0.13, 0.081)
		var dm := StandardMaterial3D.new(); dm.albedo_color = Color(0.25, 0.25, 0.28); dm.roughness = 0.8; cone.material_override = dm
		speaker.add_child(cone); Solid.decor(cone)
	var led := MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 0.008; sm.height = 0.016; led.mesh = sm
	_led_mat = StandardMaterial3D.new(); _led_mat.emission_enabled = true; _led_mat.albedo_color = Color(0.1, 0.3, 1.0); _led_mat.emission = Color(0.1, 0.3, 1.0)
	led.material_override = _led_mat; led.position = Vector3(0.07, 0.13, 0.081); speaker.add_child(led); Solid.decor(led)
	_led = OmniLight3D.new(); _led.light_color = Color(0.2, 0.5, 1.0); _led.light_energy = 0.0; _led.omni_range = 0.6
	_led.position = Vector3(0, 0, 0.15); speaker.add_child(_led)
	var sign_ := Label3D.new(); sign_.text = "MIC + SPEAKER — hold the mic to your mouth"; sign_.pixel_size = 0.0018; sign_.font_size = 36
	sign_.outline_size = 8; sign_.position = Vector3(0, 1.6, -0.2); sign_.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(sign_)

func _mic_head() -> Vector3:
	return mic.global_transform * Vector3(0, 0.1, 0)

static func mouth(ra) -> Vector3:
	return ra._head.global_transform * Vector3(0, -0.07, -0.08)

## RemoteAvatar.hear → every voice packet of every talker (cheap when nobody's near the mic)
func feed(ra, packet: PackedByteArray) -> void:
	var k: int = ra.get_instance_id()
	if not _taps.has(k):
		if mouth(ra).distance_to(_mic_head()) > WARM_M: return
		_taps[k] = _new_tap(ra)
		# joining mid-sentence: a synthesized mid-speech header lets the second decoder start right here
		var is_json: bool = packet.size() > 2 and packet[0] == 123 and packet[packet.size() - 1] == 125
		if not is_json and not ra.last_header.is_empty() and ra.last_frame_i >= 0:
			var h: Dictionary = ra.last_header.duplicate(); h["opusframecount"] = max(ra.last_frame_i - 1, 1)
			_taps[k].spk.receive_audio_packet(JSON.stringify(h).to_ascii_buffer())
	_taps[k].spk.receive_audio_packet(packet)

func _new_tap(ra) -> Dictionary:
	var p := AudioStreamPlayer3D.new(); p.bus = "Voice"; p.unit_size = 7.0; p.max_distance = 60.0; p.max_db = 8.0
	p.volume_db = -80.0; p.attenuation_filter_cutoff_hz = 9000.0; p.panning_strength = 1.2
	speaker.add_child(p)
	var spk = load("res://addons/twovoip/voiphelper/two_voip_speaker.tscn").instantiate()
	spk.audio_buffer_lag_time_target = 0.2
	p.add_child(spk)
	return {"player": p, "spk": spk, "far_t": 0.0, "ra": ra}

func _process(delta: float) -> void:
	var live := 0.0
	for k in _taps.keys():
		var t: Dictionary = _taps[k]
		if not is_instance_valid(t.ra): t.player.queue_free(); _taps.erase(k); continue
		var d: float = mouth(t.ra).distance_to(_mic_head())
		var want := 6.0 if d < LIVE_M else (-80.0 if d > OFF_M else lerpf(6.0, -30.0, (d - LIVE_M) / (OFF_M - LIVE_M)))
		t.player.volume_db = lerpf(t.player.volume_db, want, clamp(delta * 12.0, 0.0, 1.0))
		if d < LIVE_M: live = max(live, t.ra.voice_level())
		t.far_t = (t.far_t + delta) if d > WARM_M * 2.0 else 0.0
		if t.far_t > 5.0: t.player.queue_free(); _taps.erase(k)
	_led.light_energy = lerpf(_led.light_energy, 0.4 + live * 6.0 if _any_live() else 0.0, 0.3)
	_led_mat.emission_energy_multiplier = 0.5 + live * 8.0

func _any_live() -> bool:
	for k in _taps: if is_instance_valid(_taps[k].ra) and mouth(_taps[k].ra).distance_to(_mic_head()) < LIVE_M: return true
	return false

## tests + me: who's on the mic right now
func status() -> Dictionary:
	var on := []
	for k in _taps:
		var t: Dictionary = _taps[k]
		if is_instance_valid(t.ra): on.append({"who": str(t.ra.display_name), "mic_m": snappedf(mouth(t.ra).distance_to(_mic_head()), 0.01), "pa_db": snappedf(t.player.volume_db, 0.1)})
	return {"taps": on}

extends Node3D
## MICROPHONE + BLUETOOTH SPEAKER (Zeke 10-23: "a microphone with sound physics so it makes you louder through whatever
## speaker the microphone is connected to"). Both are real props — carry the speaker anywhere.
## Hold the mic at someone's mouth (≤ LIVE_M) and their voice ALSO comes out of the speaker, louder and carrying
## further. Research §6: decode the talker's stream a SECOND time at the speaker. Every listener does this locally
## from synced positions — no new network messages. A decoder per talker is warmed up when the mic comes within
## WARM_M of them (it joins mid-sentence with a synthesized mid-speech header) and dropped when it's been far a while.
const Acoustics = preload("res://scripts/acoustics.gd")
## (weights_1109, Zeke 11-09 "yes" — make it realistic) the Bluetooth speaker's REAL weight. It was a SOLID 0.2 × 0.3 × 0.16 m
## plastic block = 10.18 kg; a real speaker that size is a hollow cabinet with drivers + a battery. Manufacturer specs, same kind:
##   Marshall Acton III   260 × 170 × 150 mm (6.6 L)  2.85 kg  https://www.marshall.com/ad/en/product/acton-iii
##   Sony SRS-XG300       318 × 138 × 136 mm (6.0 L)  3.0 kg   https://www.sony.ca/en/electronics/wireless-speakers/srs-xg300/specifications
##   JBL Xtreme 4         297 × 149 × 141 mm (6.2 L)  2.1 kg   (JBL spec sheet, https://support.jbl.com/in/en/speakers/speakers-bluetooth-wireless/XTREME-4.html)
##   Marshall Stanmore III 350 × 203 × 188 mm (13.4 L) 4.25 kg (Marshall's figures as listed by DXOMARK, https://www.dxomark.com/marshall-stanmore-iii-speaker-test/)
## Ours is 9.6 L, between the Acton (6.6 L, 2.85 kg) and the Stanmore (13.4 L, 4.25 kg): by volume 2.85 + (3.0/6.8) × 1.4 = 3.47
## → 3.5 kg. A person lifts it one-handed easily (32 kg); a ×0.25 mantis (8 kg) now CAN — the ladder's can't-lift level is ×0.1 (3.2 kg).
const SPEAKER_KG := 3.5
const WARM_M := 1.5
const LIVE_M := 0.3
const OFF_M := 0.5
## (10-27, Zeke+Vale spec §7 P1 "no audible PA monitoring"; "when removed the microphone turns on and routes spatial audio
## to the speaker for nearby players INCLUDING the speaker user; docked = off"): (1) a DOCKED mic is off — nobody is picked
## up while it sits in its clip; (2) the talker hears THEMSELVES from the speaker too: my own outgoing voice packets are
## decoded a second time at the speaker on my machine (voice.gd → feed_self) with a short buffer (a live PA's monitor
## delay is the acoustic path, ~3 ms/m — a long jitter buffer on your own voice is disorienting), so the room sounds the
## same to me as to everyone else.
const SELF_LAG := 0.08
var _self_tap = null       ## my own voice at the speaker (Dictionary like a _taps entry, "self": true)
var mic: RigidBody3D
var stand: RigidBody3D
var mic_seat: Node3D
var phones: RigidBody3D
const MIC_GLB := "res://props/mic_stand/mic_stand.glb"
const STAND_AT := Vector3(-0.75, 0.0026, 0.15)   ## (propguard-1112) y +2.6 mm = flush: the stand's collider reaches 2.48 mm below its origin
                                                 ## (at y 0 it sat 2.5 mm INTO the floor: propsettle PS1). Not more: the mic docks frozen in
                                                 ## the clip at boot, so a stand that then drops opens the plug gap (+6 mm ⇒ a 3.5 mm drop ⇒ a
                                                 ## 3.6 mm gap, stations MC1/MC2 limit 3 mm)
const MIC_CENTRE := Vector3(-0.0586, 1.2714, 0)    ## the mic's middle on the stand (build meta; = its origin)
const MIC_HEAD := Vector3(-0.135, 0.046, 0)        ## the grille, in the mic's frame
const MIC_TAIL := Vector3(0.135, -0.046, 0)
var speaker: RigidBody3D
var listener_override = null     ## tests: hear from this point instead of the camera
var _taps := {}            # remote instance id -> {"player", "spk", "far_t", "ra"}
var _led: OmniLight3D
var _led_mat: StandardMaterial3D

func _ready() -> void:
	var wood := PBR.mat("wood", 1.0, Color(0.35, 0.25, 0.2))
	var top := MeshInstance3D.new(); var tm := BoxMesh.new(); tm.size = Vector3(0.8, 0.05, 0.5)
	top.mesh = tm; top.position = Vector3(0, 0.95, 0); top.material_override = wood; add_child(top); Solid.box(top)
	var leg := MeshInstance3D.new(); var lm := CylinderMesh.new(); lm.top_radius = 0.04; lm.bottom_radius = 0.12; lm.height = 0.93
	leg.mesh = lm; leg.position = Vector3(0, 0.465, 0); leg.material_override = wood; add_child(leg); Solid.box(leg)
	# round 3: Zeke's Meshy MIC STAND — a heavy cast-iron-base stand (a prop: drag it, knock it over) with the mic in its
	# clip. The mic is THE PA mic (same id, same routing): lift it off the stand, put it back and it re-docks (socket.gd).
	stand = RigidBody3D.new(); stand.set_script(load("res://scripts/prop.gd")); stand.prop_id = "pa_mic_stand"
	stand.model_path = MIC_GLB; stand.model_part = "mic_stand"; stand.material_name = "metal"; stand.mass_kg = 7.0; stand.set("mass_why", "a real tube mic stand + cast base (hollow tubes)")
	stand.com_local = Vector3(0, 0.06, 0)                         # nearly all of it is the base
	stand.position = STAND_AT; add_child(stand); Props.register(stand)
	mic_seat = Node3D.new(); mic_seat.set_script(load("res://scripts/socket.gd")); mic_seat.name = "MicClip"
	mic_seat.tag = "mic"; mic_seat.snap_r = 0.12; mic_seat.pull_n = 6.0
	var hy := -MIC_TAIL.normalized(); var zz := Vector3.BACK; var xx := hy.cross(zz).normalized()
	mic_seat.transform = Transform3D(Basis(xx, hy, xx.cross(hy)), MIC_CENTRE)
	stand.add_child(mic_seat)
	mic = RigidBody3D.new(); mic.set_script(load("res://scripts/prop.gd")); mic.prop_id = "pa_mic"
	mic.model_path = MIC_GLB; mic.model_part = "mic"; mic.material_name = "plastic"; mic.mass_kg = 0.33; mic.set("mass_why", "a real dynamic mic (hollow body)")
	mic.grips = [{"at": MIC_TAIL * 0.4, "curl": Vector2(0.9, 0.8), "reach": 0.12}]
	mic.set_meta("plug_tag", "mic"); mic.set_meta("plugs", [{"at": Vector3.ZERO, "dir": MIC_TAIL.normalized()}])
	mic.set_meta("no_fire", true)                                 # (props-1105) plastic burns now — not the PA gear (it routes audio)
	mic.position = STAND_AT + MIC_CENTRE; add_child(mic); Props.register(mic)
	mic.add_collision_exception_with(stand)                       # it sits IN the clip: a docked (kinematic) mic shoved the stand over
	# round 3: Zeke's Meshy DJ HEADPHONES on the table — wearable (headphones.gd: let go of them at your head)
	phones = RigidBody3D.new(); phones.set_script(load("res://scripts/headphones.gd")); phones.prop_id = "pa_headphones"
	phones.model_path = "res://props/headphones/headphones.glb"; phones.material_name = "plastic"; phones.mass_kg = 0.32; phones.set("mass_why", "real headphones (hollow cups + band)")
	phones.grips = [{"at": Vector3(0, 0.08, 0), "curl": Vector2(0.85, 0.75), "reach": 0.12}]       # the headband
	phones.set_meta("no_fire", true)
	phones.transform = Transform3D(Basis.from_euler(Vector3(-82.1, 123.3, -179.2) * (PI / 180.0)), Vector3(-0.2, 1.013 + 0.002, 0.08)); add_child(phones); Props.register(phones)   # (propguard-1112) LYING on its side — its measured rest: stood on its cups it toppled 98° and slid 27 cm at every boot (PS2)   # (10-26 real-shape collider: the cups reach 0.179 below the origin — spawn clear of the table)
	speaker = RigidBody3D.new(); speaker.set_script(load("res://scripts/prop.gd")); speaker.prop_id = "pa_speaker"
	speaker.parts = [{"k": "box", "s": Vector3(0.2, 0.3, 0.16), "c": Color(0.1, 0.1, 0.12), "m": "plastic", "o": Transform3D()}]
	speaker.set("mass_why", "a real PA speaker's weight (a hollow cabinet)"); speaker.mass_kg = SPEAKER_KG                                   # (weights_1109) the real weight, not a solid block (10.18 kg)
	speaker.position = Vector3(0.22, 1.13, 0.0); add_child(speaker); Props.register(speaker)
	speaker.set_meta("spl_1m", Acoustics.CLASSES.bt_table)       # a 20×30 cm Bluetooth speaker (acoustics.gd: carries ~200 m in a quiet temple)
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
	var sign_ := Label3D.new(); sign_.text = "MIC + SPEAKER — take the mic off its stand, hold it to your mouth"; sign_.pixel_size = 0.0018; sign_.font_size = 36; TextBoard.board(sign_)
	sign_.outline_size = 8; sign_.position = Vector3(0, 1.6, -0.2); sign_.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(sign_)

func _mic_head() -> Vector3:
	return mic.global_transform * MIC_HEAD

static func mouth(ra) -> Vector3:
	return ra._head.global_transform * Vector3(0, -0.07, -0.08)

## RemoteAvatar.hear → every voice packet of every talker (cheap when nobody's near the mic)
func feed(ra, packet: PackedByteArray) -> void:
	var k: int = ra.get_instance_id()
	if not _taps.has(k):
		if mic.docked or mouth(ra).distance_to(_mic_head()) > WARM_M: return
		_taps[k] = _new_tap(ra)
		# joining mid-sentence: a synthesized mid-speech header lets the second decoder start right here
		var is_json: bool = packet.size() > 2 and packet[0] == 123 and packet[packet.size() - 1] == 125
		if not is_json and not ra.last_header.is_empty() and ra.last_frame_i >= 0:
			var h: Dictionary = ra.last_header.duplicate(); h["opusframecount"] = max(ra.last_frame_i - 1, 1)
			_taps[k].spk.receive_audio_packet(JSON.stringify(h).to_ascii_buffer())
	_taps[k].spk.receive_audio_packet(packet)

## MY voice (voice.gd hands me every packet my mic sends): the same second decode at the speaker, on my machine only
func feed_self(packet: PackedByteArray, src_mic = null) -> void:
	var me_m = my_mouth()
	if me_m == null: return
	if _self_tap == null:
		if mic.docked or (me_m as Vector3).distance_to(_mic_head()) > WARM_M: return
		_self_tap = _new_tap(null); _self_tap["self"] = true
		_self_tap.spk.audio_buffer_lag_time_target = SELF_LAG; _self_tap.spk.audio_buffer_lag_time_target_tolerance = 0.06
		var is_json: bool = packet.size() > 2 and packet[0] == 123 and packet[packet.size() - 1] == 125
		if not is_json and src_mic and src_mic.has_method("request_audio_json_packet_mid_header"):
			var h = src_mic.request_audio_json_packet_mid_header()          # joining mid-sentence
			if h is Dictionary: h = JSON.stringify(h).to_ascii_buffer()
			if h is PackedByteArray: _self_tap.spk.receive_audio_packet(h)
	_self_tap.spk.receive_audio_packet(packet)
	_self_tap["n"] = int(_self_tap.get("n", 0)) + 1

func my_mouth():
	var me = Net.world.player if Net.world else null
	if me == null or not me.has_method("get_pose"): return null
	return (me.get_pose()["head"] as Transform3D) * Vector3(0, -0.07, -0.08)

func _new_tap(ra) -> Dictionary:
	var p := AudioStreamPlayer3D.new(); p.bus = "Voice"; p.panning_strength = 1.2
	Acoustics.setup(p)                                             # level = real SPL math every frame (acoustics.gd)
	speaker.add_child(p)
	var spk = load("res://addons/twovoip/voiphelper/two_voip_speaker.tscn").instantiate()
	spk.audio_buffer_lag_time_target = 0.2
	p.add_child(spk)
	return {"player": p, "spk": spk, "far_t": 0.0, "ra": ra, "spl": 0.0, "noise": 0.0}

func _process(delta: float) -> void:
	var live := 0.0
	var ear := Acoustics.listener(self) if listener_override == null else (listener_override as Vector3)
	var noise := Acoustics.noise_at(ear, DJ.music_places()) if DJ.music_playing() else Acoustics.AMBIENT_DBA
	for k in _taps.keys():
		var t: Dictionary = _taps[k]
		if not is_instance_valid(t.ra): t.player.queue_free(); _taps.erase(k); continue
		var d: float = mouth(t.ra).distance_to(_mic_head())
		_level_tap(t, d, ear, noise, delta)
		if d < LIVE_M and not mic.docked: live = max(live, t.ra.voice_level())
		t.far_t = (t.far_t + delta) if d > WARM_M * 2.0 else 0.0
		if t.far_t > 5.0: t.player.queue_free(); _taps.erase(k)
	if _self_tap != null:
		var mm = my_mouth()
		var d: float = (mm as Vector3).distance_to(_mic_head()) if mm != null else INF
		_level_tap(_self_tap, d, ear, noise, delta)
		if d < LIVE_M and not mic.docked: live = max(live, _tap_level(_self_tap))
		_self_tap.far_t = (_self_tap.far_t + delta) if (d > WARM_M * 2.0 or mic.docked) else 0.0
		if _self_tap.far_t > 5.0: _self_tap.player.queue_free(); _self_tap = null
	_led.light_energy = lerpf(_led.light_energy, 0.4 + live * 6.0 if _any_live() else 0.0, 0.3)
	_led_mat.emission_energy_multiplier = 0.5 + live * 8.0

## one tap's level at the speaker: the mic's pickup (on the grille → full, fades by OFF_M; a DOCKED mic is off) + the
## speaker's real level at MY ears (acoustics.gd), masked by any music
func _level_tap(t: Dictionary, d: float, ear: Vector3, noise: float, delta: float) -> void:
	var mic_db := 0.0 if d < LIVE_M else (-80.0 if d > OFF_M else lerpf(0.0, -36.0, (d - LIVE_M) / (OFF_M - LIVE_M)))
	if mic.docked: mic_db = -80.0
	var l := Acoustics.spl_at(float(speaker.get_meta("spl_1m")), speaker.global_position.distance_to(ear))
	t.spl = l; t.noise = noise
	var want := maxf(mic_db + Acoustics.game_db(l) + Acoustics.speech_mask_db(l, noise), -80.0)
	if mic.docked: want = -80.0                                    # docked = OFF (not merely quiet)
	t.player.volume_db = lerpf(t.player.volume_db, want, clamp(delta * 12.0, 0.0, 1.0))

static func _tap_level(t: Dictionary) -> float:
	var pb = t.spk.get("audio_stream_playback_opus") if t.spk else null
	return pb.get_chunk_max() if pb else 0.0

func _any_live() -> bool:
	if mic.docked: return false
	for k in _taps: if is_instance_valid(_taps[k].ra) and mouth(_taps[k].ra).distance_to(_mic_head()) < LIVE_M: return true
	if _self_tap != null and my_mouth() != null and (my_mouth() as Vector3).distance_to(_mic_head()) < LIVE_M: return true
	return false

## tests: the mic on its stand — seated? how far its plug sits from the clip's seat (m), frozen
func dock_state() -> Dictionary:
	return mic_seat.state() if mic_seat else {}

## tests + me: who's on the mic right now
func status() -> Dictionary:
	var on := []
	for k in _taps:
		var t: Dictionary = _taps[k]
		if is_instance_valid(t.ra): on.append({"who": str(t.ra.display_name), "mic_m": snappedf(mouth(t.ra).distance_to(_mic_head()), 0.01), "pa_db": snappedf(t.player.volume_db, 0.1),
			"spl_at_ear": snappedf(t.spl, 0.1), "noise": snappedf(t.noise, 0.1)})
	var me := {}
	if _self_tap != null:
		var mm = my_mouth()
		me = {"mic_m": snappedf((mm as Vector3).distance_to(_mic_head()), 0.01) if mm != null else -1.0, "pa_db": snappedf(_self_tap.player.volume_db, 0.1),
			"lag_target_s": _self_tap.spk.audio_buffer_lag_time_target, "level": snappedf(_tap_level(_self_tap), 0.001), "packets": int(_self_tap.get("n", 0))}
	var hd := _mic_head()
	return {"taps": on, "self": me, "mic_docked": mic.docked, "dock": dock_state(), "mic_head": [snappedf(hd.x, 0.001), snappedf(hd.y, 0.001), snappedf(hd.z, 0.001)]}

## tests + me: what the speaker's physics gives at listener distances `dists` (m), each class's range, and masking by a stage
## stack `stage_m` away from the listener (music playing) when I'm `mask_at` m from the speaker
func acoustic_probe(dists: Array, stage_m: float, mask_at: float) -> Dictionary:
	var l1 := float(speaker.get_meta("spl_1m"))
	var at := []
	for d in dists:
		var l := Acoustics.spl_at(l1, float(d)); at.append({"d": d, "spl": snappedf(l, 0.01), "game_db": snappedf(Acoustics.game_db(l), 0.01)})
	var ranges := {}
	for k in Acoustics.CLASSES: ranges[k] = snappedf(Acoustics.audible_m(Acoustics.CLASSES[k]), 0.1)
	var lv := Acoustics.spl_at(l1, mask_at); var n := maxf(Acoustics.AMBIENT_DBA, Acoustics.spl_at(Acoustics.CLASSES.stage_stack, stage_m))
	return {"l1": l1, "at": at, "ranges": ranges, "mask": {"voice_spl": snappedf(lv, 0.1), "noise": snappedf(n, 0.1), "duck_db": Acoustics.speech_mask_db(lv, n)}}

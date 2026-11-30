extends Node3D
## IRIS'S MEGAPHONE (spleef2-1105, Zeke 11-05: "her referee calls are heard by everyone in/around the arena — a megaphone prop
## held by her body + the calls routed through a PA-style loud channel so they carry; text captions on the scoreboard too").
## The SAME mechanism as the PA (pa_system.gd, research §6): every listener decodes the talker's voice stream a SECOND time,
## here at three PA HORNS (the waiting area on the street, the deck, the top of the shaft — the stack is ~37 m tall and the
## street is ~54 m under the roof, so one horn can't cover it), each levelled by real SPL math at MY ears (acoustics.gd,
## pa_column class: 112 dB at 1 m ⇒ ~76 dB at 60 m, well over a 40 dB street). No new network messages: positions + her voice
## packets are already on every peer. Only IRIS's voice, only while a ROUND is on (countdown/play/winner, b3s 11-07) — the
## megaphone prop is in her avatar's right hand exactly then. Her voice itself comes from her own tools (never faked here);
## the calls' TEXT goes on the boards (spleef.gd _show) and as a notice to anyone near.
const Acoustics = preload("res://scripts/acoustics.gd")
const PA = preload("res://scripts/pa_system.gd")
const HORN_CLASS := "pa_column"
const NEAR_M := 120.0            ## a listener within this of any horn counts as "in or around the arena" (captions, notices)
var arena: Node3D
var horns: Array = []            ## [Node3D] (arena children)
var _taps: Array = []            ## per horn: {"player", "spk"} — built on Iris's first packet while live
var packets := 0                 ## (tests) Iris's voice packets routed to the horns on this peer
var listener_override = null     ## (tests) hear from here
var _prop: Node3D = null
var _prop_on = null
var _acc := 0.0

func setup(a: Node3D) -> void:
	arena = a; name = "SpleefMegaphone"
	var top: float = a.SHAFT_TOP - 0.5
	var spots: Array = [a.lobby_at + Vector3(0.4, 3.6, -1.0), Vector3(0, a.FLOOR_Y + 3.6, a.HALF + a.DECK_W - 0.3), Vector3(0, top, 0)]
	for k in spots.size():
		var h := Node3D.new(); h.name = "Horn%d" % k; h.position = spots[k]; h.set_meta("spl_1m", Acoustics.CLASSES[HORN_CLASS])
		a.add_child(h); horns.append(h)

## (batch3safety-1107, Zeke 11-06 22:22 + 23:15: "oh my god, you're so loud" — standing NEAR the spleef building gave her the
## announcer voice) the megaphone is on ONLY while a ROUND is on: countdown → play → winner. Never the lobby phase: "lobby"
## means somebody is standing in the waiting area — that's PROXIMITY, not a game — and never a non-empty lobby list.
const ROUND_PHASES := ["countdown", "play", "winner"]
static func round_on(phase: String) -> bool: return phase in ROUND_PHASES

const TAIL_MS := 10000             ## the round's last call (the winner, 6 s of winner phase) may still be in her mouth: finish it
var _round_ms := -1000000

func live() -> bool:
	var sp = Net.spleef
	if sp == null: return false
	var now := Time.get_ticks_msec()
	if round_on(str(sp.phase)): _round_ms = now; return true
	return now - _round_ms < TAIL_MS

## RemoteAvatar.hear → every voice packet of every talker; only Iris's while I'm live
func feed(ra, packet: PackedByteArray) -> void:
	if arena == null or not live() or ra != Net.iris_remote(): return
	packets += 1
	if DisplayServer.get_name() == "headless": return
	if _taps.is_empty():
		for h in horns: _taps.append(_new_tap(h))
		var is_json: bool = packet.size() > 2 and packet[0] == 123 and packet[packet.size() - 1] == 125
		if not is_json and not ra.last_header.is_empty() and ra.last_frame_i >= 0:      # joining mid-sentence (pa_system.gd)
			var hd: Dictionary = ra.last_header.duplicate(); hd["opusframecount"] = max(ra.last_frame_i - 1, 1)
			for t in _taps: t.spk.receive_audio_packet(JSON.stringify(hd).to_ascii_buffer())
	for t in _taps: t.spk.receive_audio_packet(packet)

func _new_tap(h: Node3D) -> Dictionary:
	var p := AudioStreamPlayer3D.new(); p.bus = "Voice"; p.panning_strength = 1.0
	Acoustics.setup(p); h.add_child(p)
	var spk = load("res://addons/twovoip/voiphelper/two_voip_speaker.tscn").instantiate()
	spk.audio_buffer_lag_time_target = 0.2; p.add_child(spk)
	return {"player": p, "spk": spk, "horn": h}

func ear() -> Vector3:
	return Acoustics.listener(self) if listener_override == null else (listener_override as Vector3)

## the loudest horn's SPL at an ear (dB) — what decides whether a call carries to you
func spl_at(at: Vector3) -> float:
	var best := -200.0
	for h in horns: best = maxf(best, Acoustics.spl_at(float(h.get_meta("spl_1m")), (h as Node3D).global_position.distance_to(at)))
	return best

func near(at: Vector3) -> bool:
	for h in horns:
		if (h as Node3D).global_position.distance_to(at) < NEAR_M: return true
	return false

func _process(delta: float) -> void:
	if arena == null: return
	var e := ear(); var on := live()
	for t in _taps:
		var l := Acoustics.spl_at(float(t.horn.get_meta("spl_1m")), (t.horn as Node3D).global_position.distance_to(e))
		var want := Acoustics.game_db(l) if on else -80.0
		t.player.volume_db = lerpf(t.player.volume_db, want, clampf(delta * 12.0, 0.0, 1.0))
	_acc += delta
	if _acc > 0.5: _acc = 0.0; _hold_prop(on)

## the MEGAPHONE in Iris's avatar's right hand while she's refereeing (every peer that sees her; her own bot has no mesh)
func _hold_prop(on: bool) -> void:
	var ir = Net.iris_remote()
	var hand: Node3D = ir._hands[1] if ir != null and "_hands" in ir and ir._hands.size() > 1 else null
	if not on or hand == null:
		if _prop and is_instance_valid(_prop): _prop.queue_free()
		_prop = null; _prop_on = null; return
	if _prop and is_instance_valid(_prop) and _prop_on == hand: return
	if _prop and is_instance_valid(_prop): _prop.queue_free()
	_prop = make_prop(); _prop_on = hand; hand.add_child(_prop)

static func make_prop() -> Node3D:
	var root := Node3D.new(); root.name = "Megaphone"
	var m := StandardMaterial3D.new(); m.albedo_color = Color(1.0, 0.82, 0.1); m.roughness = 0.5
	var horn := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.035; cm.bottom_radius = 0.1; cm.height = 0.26
	cm.radial_segments = 14; horn.mesh = cm; horn.material_override = m
	horn.rotation_degrees = Vector3(-90, 0, 0); horn.position = Vector3(0, 0.02, -0.16)    # the bell points forward (−z)
	var grip := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.03, 0.1, 0.035); grip.mesh = bm
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.12, 0.12, 0.14); grip.material_override = gm
	grip.position = Vector3(0, -0.03, -0.06)
	for mi in [horn, grip]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = 80.0; root.add_child(mi)
	return root

func status() -> Dictionary:
	var e := ear()
	return {"live": live(), "packets": packets, "horns": horns.map(func(h): return (h as Node3D).global_position), "spl_at_me": snappedf(spl_at(e), 0.1),
		"near": near(e), "prop": _prop != null and is_instance_valid(_prop), "taps": _taps.size(), "audible": spl_at(e) > Acoustics.AMBIENT_DBA + 10.0}

extends Node3D
## STAGE MIXER (stage-1105 S3 + S4, Zeke 11-04 headset: "preloaded songs — Yeah!, Be My One — with stage buttons that play
## them" + "a real two-deck DJ mixer: per-deck play/cue, channel faders, crossfader A↔B, tempo, EQ").
## SERVER-AUTHORITATIVE, VRChat-style (owner/server time + offset; research/stage_1105_research.md §2): the songs ship WITH
## the game (Ogg Vorbis), so nothing streams — the server holds the mix STATE (which song on each deck, playing/paused, the
## position at a server time, tempo, fader, EQ, crossfader) and every peer plays it locally from that state; a peer that
## drifts > RESYNC_S from the expected position seeks back. Everyone hears the same mix (± their own audio latency).
## The DJ's own monitoring is the same local playback, so the DJ hears exactly what the crowd hears.
## Controls (a shelf on the DJ side of the booth): per deck  ◀ SONG ▶ · PLAY/PAUSE · CUE (back to the cue point, paused;
## CUE while paused at a new spot = set it there) · TEMPO fader ±8 % (pitch moves with it, like a CDJ in vinyl mode)
## · EQ HI / MID / LOW (−26 … +6 dB, DJM-style kill at the bottom) · channel FADER; the CROSSFADER A↔B (constant power).
## Every fader: drag its cap with a fingertip in VR (stage_fader.gd), or press its ▲ ▼ (VR or desktop E).
const Fader := preload("res://scripts/stage_fader.gd")
const Mix := preload("res://scripts/stage_mix.gd")
const TEMPO_MAX := Mix.TEMPO_MAX
const EQ_MIN := Mix.EQ_MIN
const EQ_MAX := Mix.EQ_MAX
const RESYNC_S := Mix.RESYNC_S
## ≤ ±0.4 % speed (≈ 7 cents) pulls a small drift back without a seek (research §2: nudge the rate for small drift, hard-seek
## only past a threshold — every seek blips the audio)
const NUDGE := 0.004
static func songs() -> Array: return Mix.songs()
static func song_ids() -> Array: return Mix.song_ids()
static func unreleased_on() -> bool: return Mix.unreleased_on()
static func deck_pos(dk: Dictionary, now: float) -> float: return Mix.deck_pos(dk, now)
static func gains(st: Dictionary) -> Array: return Mix.gains(st)

## ---------------------------------------------------------------- the node on the stage: controls + local playback
const SHELF_AT := Vector3(0, 1.42, -0.98)        ## a keyboard-tray shelf on the DJ side of the booth (booth back face z −0.8)
const SHELF := Vector3(2.4, 0.06, 0.34)
var players: Array = []          ## [deck] -> [AudioStreamPlayer3D per stack]
var faders := {}                 ## name -> stage_fader
var _streams := {}               ## song id -> AudioStream
var _lengths := {}
var _labels: Array = []
var _xlabel: Label3D
var _bus := ["StageDeckA", "StageDeckB"]
var _applied_rev := -1
var _sync_t := 0.0
var resyncs := 0                 ## (tests) how often a local player had to seek back

func _ready() -> void:
	add_to_group("stage_mixer")
	for s in songs():
		var st: AudioStream = load(s.path) if (s.path as String).begins_with("res://") else AudioStreamOggVorbis.load_from_file(s.path)
		if st: _streams[s.id] = st; _lengths[s.id] = st.get_length()
	DJ.mixer_lengths = _lengths
	_buses()
	_build_shelf()
	var lap := Node3D.new(); lap.name = "DJLaptop"; lap.set_script(load("res://scripts/dj_laptop.gd")); add_child(lap)   # (stage2-1105 S5: local-only screen mirror)
	for i in 2:
		var ps := []
		for m in _speakers():
			var p := AudioStreamPlayer3D.new(); p.bus = _bus[i]; p.unit_size = 8.0; p.max_db = 3.0
			p.attenuation_filter_cutoff_hz = 20500.0; p.panning_strength = 0.6
			m.add_child(p); ps.append(p)
		players.append(ps)
	_apply(DJ.mixer)
	DJ.mixer_hello()

func _speakers() -> Array:
	var out := []
	for m in get_parent().get_children(): if m is Marker3D and m.is_in_group("dj_speaker"): out.append(m)
	if out.is_empty(): out.append(self)
	return out

## each deck's own bus with a 3-band EQ (Godot's 6-band: 32/100 Hz = LOW, 320/1000 = MID, 3.2k/10k = HIGH) → Music
## (the Music bus carries the analyzer the light show listens to)
func _buses() -> void:
	for b in _bus:
		if AudioServer.get_bus_index(b) != -1: continue
		AudioServer.add_bus(); var bi := AudioServer.bus_count - 1
		AudioServer.set_bus_name(bi, b); AudioServer.set_bus_send(bi, "Music" if AudioServer.get_bus_index("Music") != -1 else "Master")
		AudioServer.add_bus_effect(bi, AudioEffectEQ6.new())

func _eq_apply(i: int, eq: Array) -> void:
	var bi := AudioServer.get_bus_index(_bus[i])
	if bi < 0: return
	var e := AudioServer.get_bus_effect(bi, 0) as AudioEffectEQ6
	if e == null: return
	for band in 6:
		var g: float = float(eq[2 - int(band / 2)])           # bands 0-1 = LOW (eq[2]) · 2-3 = MID (eq[1]) · 4-5 = HIGH (eq[0])
		e.set_band_gain_db(band, -60.0 if g <= EQ_MIN + 0.01 else g)    # the bottom of the travel is a KILL

func _mat(c: Color, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = 0.5
	if e > 0.0: m.emission_enabled = true; m.emission = c; m.emission_energy_multiplier = e
	return m

func _build_shelf() -> void:
	var sh := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = SHELF; sh.mesh = bm
	sh.position = SHELF_AT; sh.material_override = _mat(Color(0.06, 0.06, 0.08)); add_child(sh); Solid.box(sh)
	var top := SHELF_AT.y + SHELF.y * 0.5
	# the DJ faces +Z from behind the shelf (z < −1.15); "toward the DJ" = −Z. Deck A left (−X from the crowd = +X for the DJ?
	# the DJ faces +Z, so their LEFT is +X) — deck A sits at the DJ's left like on a real mixer.
	for i in 2:
		var sx := 0.78 if i == 0 else -0.78           # deck A on the DJ's left (+X while facing the crowd at +Z)
		var side := 1.0 if i == 0 else -1.0
		var lab := Label3D.new(); lab.pixel_size = 0.0011; lab.font_size = 30; lab.outline_size = 8; TextBoard.board(lab)
		lab.position = Vector3(sx, top + 0.20, SHELF_AT.z + 0.10); lab.rotation.y = PI; add_child(lab); _labels.append(lab)
		var z0 := SHELF_AT.z
		_btn("◀ SONG", Vector3(sx + side * 0.28, top, z0 + 0.09), Color(0.3, 0.6, 1.0), {"deck": i, "do": "prev"})
		_btn("SONG ▶", Vector3(sx + side * 0.18, top, z0 + 0.09), Color(0.3, 0.6, 1.0), {"deck": i, "do": "next"})
		_btn("PLAY", Vector3(sx + side * 0.28, top, z0 - 0.07), Color(0.2, 0.9, 0.3), {"deck": i, "do": "toggle"}, 0.022)
		_btn("CUE", Vector3(sx + side * 0.18, top, z0 - 0.07), Color(1.0, 0.6, 0.1), {"deck": i, "do": "cue"}, 0.022)
		_fader("tempo%d" % i, Vector3(sx + side * 0.06, top, z0), 0.20, Color(0.8, 0.4, 1.0), "TEMPO", i, "tempo", -TEMPO_MAX, TEMPO_MAX)
		var bx := [sx - side * 0.04, sx - side * 0.11, sx - side * 0.18]
		for b in 3:
			_fader("eq%d_%d" % [i, b], Vector3(bx[b], top, z0), 0.16, [Color(0.95, 0.95, 1.0), Color(0.6, 1.0, 0.6), Color(1.0, 0.5, 0.3)][b],
				["HI", "MID", "LOW"][b], i, "eq%d" % b, EQ_MIN, EQ_MAX)
		_fader("ch%d" % i, Vector3(sx - side * 0.27, top, z0), 0.22, Color(0.95, 0.95, 0.95), "FADER", i, "fader", 0.0, 1.0)
	_fader("xfade", Vector3(0, top, SHELF_AT.z - 0.06), 0.30, Color(1.0, 0.85, 0.2), "A ◀ X ▶ B", -1, "xfade", -1.0, 1.0, true)
	# S3: one press = that song plays (on the free deck, the crossfader to it) — the "song buttons", for anyone who isn't mixing
	var ss := songs()
	for k in ss.size():
		var x := (float(k) - (ss.size() - 1) * 0.5) * 0.16
		_btn("♪ " + str(ss[k].title), Vector3(x, top, SHELF_AT.z + 0.10), Color(1.0, 0.35, 0.8), {"quick": ss[k].id}, 0.02)
	_xlabel = Label3D.new(); _xlabel.pixel_size = 0.0011; _xlabel.font_size = 30; _xlabel.outline_size = 8; TextBoard.board(_xlabel)
	_xlabel.position = Vector3(0, top + 0.22, SHELF_AT.z + 0.10); _xlabel.rotation.y = PI; add_child(_xlabel)

func _btn(text: String, at: Vector3, col: Color, cmd: Dictionary, r := 0.016) -> void:
	var b := Node3D.new(); b.set_script(load("res://scripts/press_button.gd"))
	b.cap_r = r; b.bare = true; b.color = col; b.position = at - Vector3(0, 0.055, 0)
	b.set_meta("label", text); b.set_meta("mixer_cmd", cmd)
	add_child(b); b.pressed.connect(func(): press_cmd(cmd))
	var l := Label3D.new(); l.text = text; l.pixel_size = 0.0005; l.font_size = 24; l.outline_size = 6; TextBoard.board(l)
	l.position = at + Vector3(0, 0.035, 0); l.rotation.y = PI; add_child(l)

## a fader: drag the cap with a fingertip (stage_fader.gd); ▲ ▼ step it (desktop E / a VR press). Along local X (the DJ's
## left/right) when `across` (the crossfader), else along Z (away from the DJ = up, like a real channel fader)
func _fader(fname: String, at: Vector3, length: float, col: Color, text: String, deck: int, what: String, lo: float, hi: float, across := false) -> void:
	var f := Node3D.new(); f.set_script(Fader); f.name = "F_" + fname
	f.length = length; f.lo = lo; f.hi = hi; f.color = col
	f.position = at
	f.rotation.y = PI if across else -PI * 0.5            # +local X = the DJ's right (across) / away from the DJ (along)
	add_child(f); faders[fname] = f
	f.moved.connect(func(v: float): _fader_cmd(deck, what, v))
	var step := (hi - lo) / 10.0
	var up_at: Vector3 = at + ((Vector3(-length * 0.5 - 0.03, 0, 0)) if across else Vector3(0, 0, length * 0.5 + 0.03))
	var dn_at: Vector3 = at + ((Vector3(length * 0.5 + 0.03, 0, 0)) if across else Vector3(0, 0, -length * 0.5 - 0.03))
	for pair in [[up_at, 1.0, "▲" if not across else "B▶"], [dn_at, -1.0, "▼" if not across else "◀A"]]:
		var b := Node3D.new(); b.set_script(load("res://scripts/press_button.gd"))
		b.cap_r = 0.011; b.bare = true; b.color = col * 0.7; b.position = (pair[0] as Vector3) - Vector3(0, 0.055, 0)
		b.set_meta("label", "%s %s" % [fname, pair[2]]); add_child(b)
		var dirn: float = pair[1]
		b.pressed.connect(func(): f.set_value(f.value + dirn * step, true))
	var l := Label3D.new(); l.text = text; l.pixel_size = 0.0004; l.font_size = 22; l.outline_size = 6; TextBoard.board(l)
	l.position = at + Vector3(0, 0.03, (-length * 0.5 - 0.06) if not across else 0.05); l.rotation.y = PI; add_child(l)

func _fader_cmd(deck: int, what: String, v: float) -> void:
	if what == "xfade": press_cmd({"xfade": v})
	elif what.begins_with("eq"): press_cmd({"deck": deck, "eq": [int(what.substr(2)), v]})
	else: press_cmd({"deck": deck, what: v})

## a control on the shelf was used: prev/next pick a song locally into a "load"; everything goes to the server
func press_cmd(c: Dictionary) -> void:
	var cc := c.duplicate()
	if cc.has("quick"):                                  # load on the deck that isn't playing (A first), play, crossfade to it
		var st: Dictionary = DJ.mixer
		var i := 0 if not st.decks[0].playing else (1 if not st.decks[1].playing else 0)
		for q in [{"deck": i, "do": "load", "song": cc.quick}, {"deck": i, "do": "play"}, {"xfade": -1.0 if i == 0 else 1.0}]:
			var w: String = DJ.mixer_cmd(q)
			if w != "": _notice(w); return
		return
	if str(cc.get("do", "")) in ["prev", "next"]:
		var ids := song_ids()
		if ids.is_empty(): return
		var cur: String = DJ.mixer.decks[int(cc.deck)].song
		var j := ids.find(cur)
		j = posmod(j + (1 if cc.do == "next" else -1), ids.size()) if j >= 0 else 0
		cc = {"deck": cc.deck, "do": "load", "song": ids[j]}
	var why: String = DJ.mixer_cmd(cc)
	if why != "": _notice(why)

func _notice(why: String) -> void:
	var w = Net.world.player if Net.world else null
	if w and w.has_method("show_notice"): w.show_notice(why)

## (tests) press a shelf button by label the desktop way (E)
func press(label: String) -> bool:
	for b in get_children():
		if b.has_meta("label") and str(b.get_meta("label")) == label: b.desktop_press(); return true
	return false

## the server's state changed (or a tick): make my local playback match it
func _apply(st: Dictionary) -> void:
	_applied_rev = int(st.rev)
	var g := gains(st)
	for i in 2:
		var dk: Dictionary = st.decks[i]
		_eq_apply(i, dk.eq)
		for p in players[i]:
			var stream: AudioStream = _streams.get(dk.song)
			if p.stream != stream: p.stop(); p.stream = stream
			p.volume_db = linear_to_db(maxf(float(g[i]), 0.0001))
			var want := deck_pos(dk, DJ.mixer_now())
			var nudge := 0.0
			if dk.playing and stream:
				if not p.playing: p.play(want)
				else:
					var err: float = want - p.get_playback_position()
					if absf(err) > RESYNC_S: p.seek(want); resyncs += 1        # far off: a hard seek (a blip — rare)
					else: nudge = clampf(err / RESYNC_S, -1.0, 1.0) * NUDGE        # close: run a hair fast/slow toward the clock
			elif p.playing: p.stop()
			p.pitch_scale = (1.0 + float(dk.tempo)) * (1.0 + nudge)
	for fname in faders:
		var f = faders[fname]
		if f.dragging: continue
		var v: float
		if fname == "xfade": v = float(st.xfade)
		elif fname.begins_with("tempo"): v = float(st.decks[int(fname.substr(5))].tempo)
		elif fname.begins_with("ch"): v = float(st.decks[int(fname.substr(2))].fader)
		else: v = float(st.decks[int(fname.substr(2, 1))].eq[int(fname.substr(4))])
		f.set_value(v, false)
	_refresh(st)

func _refresh(st: Dictionary) -> void:
	for i in 2:
		var dk: Dictionary = st.decks[i]
		var t := ""
		for s in songs(): if s.id == dk.song: t = s.title
		var p := deck_pos(dk, DJ.mixer_now()); var ln: float = float(_lengths.get(dk.song, 0.0))
		_labels[i].text = "%s %s  %s\n%d:%02d / %d:%02d  tempo %+.1f%%" % ["AB"[i], "▶" if dk.playing else "■", t if t != "" else "◀ SONG ▶ pick one",
			int(p) / 60, int(p) % 60, int(ln) / 60, int(ln) % 60, float(dk.tempo) * 100.0]
	var who: String = str(Net.names.get(int(st.dj), "")) if int(st.dj) != 0 else ""
	_xlabel.text = ("%s is DJing" % who) if who != "" else "SONG MIXER — press PLAY"

func _process(delta: float) -> void:
	_sync_t += delta
	if int(DJ.mixer.rev) != _applied_rev or _sync_t > 0.5:       # a new state, or the drift check twice a second
		_sync_t = 0.0; _apply(DJ.mixer)

## what's on air now: the louder deck's song (the screens show its video, the board names it)
func now_playing() -> Dictionary:
	var st: Dictionary = DJ.mixer; var g := gains(st); var best := -1; var bg := 0.02
	for i in 2:
		if st.decks[i].playing and float(g[i]) > bg: best = i; bg = float(g[i])
	if best < 0: return {}
	var dk: Dictionary = st.decks[best]
	for s in songs():
		if s.id == dk.song: return {"deck": best, "id": s.id, "title": s.title, "artist": s.artist, "video": s.get("video", ""), "pos": deck_pos(dk, DJ.mixer_now()), "tempo": float(dk.tempo)}
	return {}

func playing() -> bool:
	for ps in players: for p in ps: if p.playing: return true
	return false

func state() -> Dictionary:
	var local := []
	for i in 2:
		var p: AudioStreamPlayer3D = players[i][0] if not players[i].is_empty() else null
		local.append({"playing": p != null and p.playing, "pos": snappedf(p.get_playback_position(), 0.01) if p and p.playing else 0.0,
			"db": snappedf(p.volume_db, 0.1) if p else -80.0, "pitch": snappedf(p.pitch_scale, 0.001) if p else 1.0})
	var eqdb := []
	for i in 2:
		var e := AudioServer.get_bus_effect(AudioServer.get_bus_index(_bus[i]), 0) as AudioEffectEQ6
		eqdb.append([e.get_band_gain_db(0), e.get_band_gain_db(2), e.get_band_gain_db(4)] if e else [])
	return {"mix": DJ.mixer, "now": snappedf(DJ.mixer_now(), 0.01), "local": local, "eq_bus_db": eqdb, "songs": song_ids(), "resyncs": resyncs,
		"now_playing": now_playing(), "unreleased_on": unreleased_on(), "faders": faders.keys().size(), "buttons": get_children().filter(func(b): return b.has_meta("label")).size()}

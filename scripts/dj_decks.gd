extends Node3D
## DJ DECKS on the EDM stage booth (DJ set stage 1, research dj_set §6 MVP): two decks + a crossfader.
## Tracks: OGG / MP3 / WAV files in a `music` folder next to the game (or user://music; mine: /tmp/iris_vr_music).
## Each deck: |◀ ▶| pick a track · PLAY/PAUSE · CUE (back to the start, paused) · VOL ± · TEMPO ± (±8 %, pitch moves
## with it, like a turntable). Crossfader ◀ ▶. The decks play on the DJMix bus on the DJ's own machine (zero-latency
## monitoring) and DJ.gd streams that mix to everyone (one DJ at a time). Press with your hand (VR) or E (desktop).
const EXTS := ["ogg", "mp3", "wav"]
var tracks: Array = []           # absolute paths
var decks := []                  # [{player, idx, vol, tempo, label, paused_at}]
var xfade := 0.0                 # −1 = all A … +1 = all B
var _xlabel: Label3D
var _quiet_t := 0.0

func _exit_tree() -> void:
	if DJ.on_air and DJ.source == "mix": DJ.stop()          # the stage went away under me: don't stream silence

func _ready() -> void:
	add_to_group("dj_decks")
	_scan()
	for i in 2: decks.append(_make_deck(i))
	_xlabel = _label(Vector3(0, 0.22, -0.12), 30)
	_btn("◀ X", Vector3(-0.08, 0, -0.13), Color(0.6, 0.6, 0.65), func(): _x(-0.25))
	_btn("X ▶", Vector3(0.08, 0, -0.13), Color(0.6, 0.6, 0.65), func(): _x(0.25))
	_refresh()

static func music_dirs() -> Array:
	var out := [OS.get_executable_path().get_base_dir().path_join("music"), ProjectSettings.globalize_path("user://music")]
	if Net._rig_kind() == "bot": out.append("/tmp/iris_vr_music")
	return out

func _scan() -> void:
	tracks.clear()
	for d in music_dirs():
		var da := DirAccess.open(d)
		if da == null: continue
		for f in da.get_files():
			if f.get_extension().to_lower() in EXTS: tracks.append(d.path_join(f))
	tracks.sort()

func _make_deck(i: int) -> Dictionary:
	var s := -1.0 if i == 0 else 1.0
	var p := AudioStreamPlayer.new(); p.bus = "DJMix"; add_child(p)
	var d := {"player": p, "idx": -1, "vol": 0.8, "tempo": 0.0, "paused_at": 0.0, "label": _label(Vector3(s * 0.6, 0.35, -0.3), 34)}
	var x1 := s * 0.24; var x2 := s * 0.11
	_btn("PLAY", Vector3(x1, 0, -0.70), Color(0.2, 0.9, 0.3), func(): play_pause(i))
	_btn("CUE", Vector3(x1, 0, -0.56), Color(1.0, 0.6, 0.1), func(): cue(i))
	_btn("▶|", Vector3(x1, 0, -0.42), Color(0.3, 0.6, 1.0), func(): pick(i, 1))
	_btn("|◀", Vector3(x1, 0, -0.28), Color(0.3, 0.6, 1.0), func(): pick(i, -1))
	_btn("VOL+", Vector3(x2, 0, -0.70), Color(0.85, 0.85, 0.85), func(): vol(i, 0.1))
	_btn("VOL−", Vector3(x2, 0, -0.56), Color(0.5, 0.5, 0.5), func(): vol(i, -0.1))
	_btn("TMP+", Vector3(x2, 0, -0.42), Color(0.8, 0.4, 1.0), func(): tempo(i, 0.01))
	_btn("TMP−", Vector3(x2, 0, -0.28), Color(0.5, 0.3, 0.7), func(): tempo(i, -0.01))
	return d

func _label(at: Vector3, size: int) -> Label3D:
	var l := Label3D.new(); l.pixel_size = 0.0012; l.font_size = size; l.outline_size = 8
	l.position = Vector3(at.x, 1.72 + at.y, at.z); l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(l)
	return l

func _btn(text: String, at: Vector3, col: Color, cb: Callable) -> void:
	var b := Node3D.new(); b.set_script(load("res://scripts/press_button.gd"))
	b.cap_r = 0.028; b.color = col; b.position = Vector3(at.x, 1.72, at.z)
	add_child(b); b.pressed.connect(func(): _press(cb))
	var l := Label3D.new(); l.text = text; l.pixel_size = 0.0008; l.font_size = 28; l.outline_size = 6
	l.position = Vector3(at.x, 1.79, at.z); l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(l)

func _press(cb: Callable) -> void:
	if DJ.current_dj != 0 and DJ.current_dj != Props.my_id() and Net.online():
		var w = Net.world.player if Net.world else null
		if w and w.has_method("show_notice"): w.show_notice("%s is DJing right now" % str(Net.names.get(DJ.current_dj, "someone")))
		return
	cb.call(); _refresh()

## ---------- deck actions (local to the DJ's machine) ----------
func _load(i: int) -> bool:
	var d: Dictionary = decks[i]
	if d.idx < 0 or d.idx >= tracks.size(): return false
	var path: String = tracks[d.idx]; var st: AudioStream = null
	match path.get_extension().to_lower():
		"ogg": st = AudioStreamOggVorbis.load_from_file(path)
		"mp3": st = AudioStreamMP3.load_from_file(path)
		"wav": st = AudioStreamWAV.load_from_file(path)
	if st == null: return false
	d.player.stream = st; d.paused_at = 0.0
	return true

func pick(i: int, step: int) -> void:
	_scan()
	if tracks.is_empty(): return
	var d: Dictionary = decks[i]
	d.player.stop(); d.idx = posmod(d.idx + step, tracks.size()); _load(i)

func play_pause(i: int) -> void:
	var d: Dictionary = decks[i]
	if d.player.stream == null:
		if tracks.is_empty(): _scan()
		if tracks.is_empty(): return
		if d.idx < 0: d.idx = i % tracks.size()
		if not _load(i): return
	if d.player.playing:
		d.paused_at = d.player.get_playback_position(); d.player.stop()
	else:
		d.player.play(d.paused_at)
		if not DJ.on_air: DJ.go_live_mix()

func cue(i: int) -> void:
	var d: Dictionary = decks[i]
	d.player.stop(); d.paused_at = 0.0

func vol(i: int, dv: float) -> void:
	decks[i].vol = clamp(decks[i].vol + dv, 0.0, 1.0)

func tempo(i: int, dt: float) -> void:
	decks[i].tempo = clamp(decks[i].tempo + dt, -0.08, 0.08)

func _x(dx: float) -> void:
	xfade = clamp(xfade + dx, -1.0, 1.0)

## me / tests: {"deck":0, "do":"play|pause|cue|next|prev|vol+|vol-|tempo+|tempo-"} or {"xfade": -1..1}
func command(c: Dictionary) -> Dictionary:
	if c.has("xfade"): xfade = clamp(float(c.xfade), -1.0, 1.0)
	var i := int(c.get("deck", 0))
	match str(c.get("do", "")):
		"play", "pause": play_pause(i)
		"cue": cue(i)
		"next": pick(i, 1)
		"prev": pick(i, -1)
		"vol+": vol(i, 0.1)
		"vol-": vol(i, -0.1)
		"tempo+": tempo(i, 0.01)
		"tempo-": tempo(i, -0.01)
	_refresh()
	return state()

func state() -> Dictionary:
	var ds := []
	for d in decks: ds.append({"track": (tracks[d.idx] as String).get_file() if d.idx >= 0 and d.idx < tracks.size() else "", "playing": d.player.playing,
		"pos_s": snappedf(d.player.get_playback_position(), 0.1) if d.player.playing else snappedf(d.paused_at, 0.1), "vol": d.vol, "tempo": d.tempo})
	return {"decks": ds, "xfade": xfade, "tracks": tracks.map(func(t): return (t as String).get_file()), "on_air": DJ.on_air}

## equal-power crossfade, volumes, tempo — every frame on the DJ's machine; labels for everyone nearby
func _process(delta: float) -> void:
	var any := false
	for i in decks.size():
		var d: Dictionary = decks[i]
		var xf: float = cos((xfade + 1.0) * 0.25 * PI) if i == 0 else sin((xfade + 1.0) * 0.25 * PI)
		d.player.volume_db = linear_to_db(max(d.vol * xf, 0.0001))
		d.player.pitch_scale = 1.0 + d.tempo
		if d.player.playing: any = true
	_quiet_t = 0.0 if any else _quiet_t + delta
	if DJ.on_air and DJ.source == "mix" and _quiet_t > 4.0: DJ.stop()      # both decks stopped a while: off air
	if Engine.get_process_frames() % 10 == 0: _refresh()

func _refresh() -> void:
	for i in decks.size():
		var d: Dictionary = decks[i]
		var name := (tracks[d.idx] as String).get_file().get_basename() if d.idx >= 0 and d.idx < tracks.size() else ("(no tracks — put music in the game's music folder)" if tracks.is_empty() else "|◀ ▶| pick a track")
		var pos: float = d.player.get_playback_position() if d.player.playing else d.paused_at
		var ln: float = d.player.stream.get_length() if d.player.stream else 0.0
		d.label.text = "%s  %s\n%s  %d:%02d / %d:%02d   vol %d%%   tempo %+.0f%%" % ["AB"[i], ("▶" if d.player.playing else "■"), name.left(28),
			int(pos) / 60, int(pos) % 60, int(ln) / 60, int(ln) % 60, int(d.vol * 100), d.tempo * 100]
	var bar := ""
	for k in 9: bar += "●" if abs((xfade + 1.0) * 4.0 - k) < 0.5 else "—"
	_xlabel.text = "A " + bar + " B" + ("\nON AIR" if DJ.on_air else ("\n%s is DJing" % str(Net.names.get(DJ.current_dj, "")) if DJ.current_dj != 0 and DJ.current_dj != Props.my_id() else ""))

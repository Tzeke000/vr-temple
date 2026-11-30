extends RefCounted
## THE STAGE MIX LAW (stage-1105 S3/S4) — pure: the song list, the server-authoritative two-deck state and how commands
## change it. No autoloads in here (the server's DJ autoload, the stage's mixer node and the unit suite all load it).
## The node + controls + local playback: stage_mixer.gd.
const TEMPO_MAX := 0.08
const EQ_MIN := -26.0                ## DJM-750MK2 EQ range −26 … +6 dB (research §3)
const EQ_MAX := 6.0
const RESYNC_S := 0.12               ## a local player further than this from the server's position seeks back
const IDLE_RELEASE_S := 30.0         ## both decks stopped this long ⇒ the decks are free (nobody's "DJing")
## the songs that ship with the game (Ogg Vorbis in assets/music, each with its stage video in assets/video).
## An UNRELEASED song (release date in the future) ships too, but only appears while UNRELEASED_ON (or env
## IRIS_UNRELEASED_SONGS=1) — the billboards' teaser line ("YEAH! — 11.21") follows the same flag.
const SONGS := [
	{"id": "be_my_one", "title": "Be My One", "artist": "Tzeke000", "path": "res://assets/music/be_my_one.ogg", "video": "res://assets/video/be_my_one.ogv"},
	{"id": "yeah", "title": "Yeah!", "artist": "Tzeke000", "path": "res://assets/music/yeah.ogg", "video": "res://assets/video/yeah.ogv", "release": "2026-11-21"},
]
const UNRELEASED_ON := true          ## ★ Zeke 11-05: "Yeah!" goes on NOW, before its 11-21 release (the video = its cover art, slow pan)

static func unreleased_on() -> bool:
	return UNRELEASED_ON or OS.get_environment("IRIS_UNRELEASED_SONGS") == "1"

## every song this peer can play: [{id, title, artist, path, video, release?}]
static func songs() -> Array:
	return SONGS.duplicate(true).filter(func(s): return unreleased_on() or not s.has("release"))

static func song_ids() -> Array:
	return songs().map(func(s): return s.id)

## ---------------------------------------------------------------- the STATE (pure: the server's law + every peer's)
static func new_state() -> Dictionary:
	var d := func() -> Dictionary: return {"song": "", "playing": false, "pos": 0.0, "at": 0.0, "tempo": 0.0, "fader": 0.8, "eq": [0.0, 0.0, 0.0], "cue": 0.0}
	return {"decks": [d.call(), d.call()], "xfade": 0.0, "dj": 0, "rev": 0, "idle_since": 0.0}

## where a deck is in its song at server time `now` (s)
static func deck_pos(dk: Dictionary, now: float) -> float:
	if not dk.playing: return float(dk.pos)
	return float(dk.pos) + maxf(now - float(dk.at), 0.0) * (1.0 + float(dk.tempo))

## constant-power crossfader (cos/sin, −3 dB in the middle) × the channel fader → each deck's linear gain
static func gains(st: Dictionary) -> Array:
	var x: float = (clampf(float(st.xfade), -1.0, 1.0) + 1.0) * 0.25 * PI
	return [float(st.decks[0].fader) * cos(x), float(st.decks[1].fader) * sin(x)]

static func _num(v) -> bool:
	return (v is float or v is int) and is_finite(float(v))

## validate + apply one command at server time `now`. Returns "" (ok) or why it was refused.
##   {"deck": 0|1, "do": "play"|"pause"|"toggle"|"cue"|"load", "song": id}   {"deck": i, "fader"|"tempo": x}
##   {"deck": i, "eq": [band 0..2, dB]}   {"xfade": −1..1}
static func apply(st: Dictionary, c: Dictionary, now: float, lengths := {}) -> String:
	if c.size() > 3: return "bad"
	for k in c: if not k in ["deck", "do", "song", "fader", "tempo", "eq", "xfade"]: return "bad key " + str(k)
	if c.has("xfade"):
		if not _num(c.xfade): return "bad"
		st.xfade = clampf(float(c.xfade), -1.0, 1.0)
	if c.has("deck"):
		if not _num(c.deck) or not int(c.deck) in [0, 1]: return "bad deck"
		var dk: Dictionary = st.decks[int(c.deck)]
		var p := deck_pos(dk, now)
		if c.has("fader"):
			if not _num(c.fader): return "bad"
			dk.fader = clampf(float(c.fader), 0.0, 1.0)
		if c.has("tempo"):
			if not _num(c.tempo): return "bad"
			dk.pos = p; dk.at = now; dk.tempo = clampf(float(c.tempo), -TEMPO_MAX, TEMPO_MAX)     # re-anchor: no jump
		if c.has("eq"):
			if not (c.eq is Array) or c.eq.size() != 2 or not _num(c.eq[0]) or not _num(c.eq[1]) or not int(c.eq[0]) in [0, 1, 2]: return "bad eq"
			dk.eq[int(c.eq[0])] = clampf(float(c.eq[1]), EQ_MIN, EQ_MAX)
		var ln: float = float(lengths.get(dk.song, 1e9))
		match str(c.get("do", "")):
			"": pass
			"load":
				if not str(c.get("song", "")) in song_ids(): return "no such song"
				dk.song = str(c.song); dk.playing = false; dk.pos = 0.0; dk.at = now; dk.cue = 0.0
			"play":
				if dk.song == "": return "no song on the deck"
				if not dk.playing:
					dk.pos = 0.0 if p >= ln - 0.05 else p; dk.at = now; dk.playing = true
			"pause":
				dk.pos = minf(p, ln); dk.at = now; dk.playing = false
			"toggle":
				if dk.song == "": return "no song on the deck"
				if dk.playing: dk.pos = minf(p, ln); dk.playing = false
				else: dk.pos = 0.0 if p >= ln - 0.05 else p; dk.playing = true
				dk.at = now
			"cue":                                   # CDJ cue: paused at a new spot = set the cue there; else back to it, paused
				if not dk.playing and absf(p - float(dk.cue)) > 0.05: dk.cue = p
				dk.pos = float(dk.cue); dk.at = now; dk.playing = false
			_: return "bad do"
	st.rev = int(st.rev) + 1
	return ""

## a deck that ran past its song's end stops there (server, every tick)
static func settle(st: Dictionary, now: float, lengths: Dictionary) -> bool:
	var changed := false
	for dk in st.decks:
		if dk.playing and lengths.has(dk.song) and deck_pos(dk, now) >= float(lengths[dk.song]):
			dk.pos = float(lengths[dk.song]); dk.at = now; dk.playing = false; changed = true
	if changed: st.rev = int(st.rev) + 1
	return changed

static func any_playing(st: Dictionary) -> bool:
	return st.decks[0].playing or st.decks[1].playing


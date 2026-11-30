extends Node
## FIRE SOUNDS (firesfx-1113, Zeke's picks 11-13 — lumen_docket §Decided "FIRE SOUNDS ROUND 2 PICKS"): every fire-power
## event's sound, one voice manager for all of them. /root/Net/Powers/FireCasts/FireSfx. fire_casts.gd + the rig call it;
## it never decides gameplay. Files: assets/sfx/soundpass/fire_powers (ASSETS.md = sources + licences; the seamless
## *_loop.ogg files are cut by tools/soundpass/fire_loops.py). LEVELS + RANGES = the firesound2 MIX TABLE (everything
## relative to the mega burst at 0 dB, nothing above 0; Zeke's rule: little sounds quiet, big only for big moments).
##   palm crackle 1B (loop, held ball) · throw 2A · hit 3D|3E (50/50 per hit) · mega charge 4 (builds over the REAL charge,
##   then a slightly LOUDER crackle loop until the throw) · mega burst 5 · jet 6 (loop: louder + brighter + the hiss with
##   OUTPUT) · flight thrust 7 (loop, follows throttle) · fist aura 8 (loop while the toggle is on) · burning punch 9 ·
##   fizzle 3C (an early release / a ball put out / a ball that runs out of range)
## EVERY TIER SOUNDS DIFFERENT: 2-hand = the mega sounds, 4-hand = the same pitched DOWN (bigger body), jets 1/2/4 pitched
## 1.0/0.9/0.8 + a little louder (never above 0 dB).
## VOICES: one pool of AudioStreamPlayer3D (≤ MAX_VOICES), a cap PER KIND (CAPS) — a 25th fireball or a 5th hit never
## stacks another voice: one-shots steal the OLDEST of their kind, loops keep the NEAREST (a farther loop just isn't
## voiced, and gets voiced again when a near one ends). A one-shot beyond its max_distance from the listener isn't played.
## LOOPS end three ways: the caller ends them, a loop that isn't refreshed for LOOP_TTL_S stops by itself (a look that
## vanished can never leave a crackle hanging), and stop_all() (power switch / menu).
## HEADLESS (tests, bots): the SAME bookkeeping without audio nodes (mock voices + the events log) — tests read `events`,
## `voices`, `counts`. A DEDICATED server never calls it (fire_casts gates on that) and never loads a stream.
const Acoustics = preload("res://scripts/acoustics.gd")
const DIR := "res://assets/sfx/soundpass/fire_powers/"
const R7 := "res://assets/sfx/real_1115/"   ## (d7b-sounds-1115) the 7B real sounds (thaw + earth below)
## key: [file, volume_db, unit_size m, max_distance m, loop, kind]
const SOUNDS := {
	"crackle": ["fire_palm_crackle_B_loop.ogg", -13.8, 1.0, 8.0, true, "crackle"],      # 1B, a READY/forming palm ball
	"ball": ["fire_palm_crackle_B_loop.ogg", -16.0, 1.0, 8.0, true, "ball"],            # 1B, a ball in flight (quieter)
	"charge": ["fire_mega_charge.ogg", -7.5, 3.0, 30.0, false, "charge"],               # 4, the 3 s build (scrubbed)
	"charged": ["fire_palm_crackle_B_loop.ogg", -10.8, 1.5, 12.0, true, "charge"],      # 4's end state: +3 dB over the palm
	"throw": ["fire_throw_A.ogg", -10.8, 2.5, 25.0, false, "throw"],                    # 2A
	"hit_d": ["fire_hit_small_D.ogg", -7.3, 4.0, 40.0, false, "hit"],                   # 3D
	"hit_e": ["fire_hit_small_E.ogg", -7.1, 4.0, 40.0, false, "hit"],                   # 3E
	"mega": ["fire_hit_mega.ogg", 0.0, 10.0, 100.0, false, "mega"],                     # 5
	"fizzle": ["fire_hit_small_C.ogg", -15.5, 1.5, 12.0, false, "fizzle"],              # 3C at the fizzle level (−18.5 vs mega)
	"jet_low": ["fire_jet_low_loop.ogg", -2.4, 6.0, 70.0, true, "jet"],                 # 6, closed (dark) end of the ramp
	"jet_high": ["fire_jet_high_loop.ogg", -2.4, 6.0, 70.0, true, "jet"],               # 6, at MAX (loud, bright, hiss)
	"flight": ["fire_flight_thrust_loop.ogg", -11.8, 3.0, 35.0, true, "flight"],        # 7
	"aura": ["fire_fist_aura_loop.ogg", -13.6, 1.0, 8.0, true, "aura"],                 # 8
	"punch": ["fire_fist_punch.ogg", -8.8, 3.0, 30.0, false, "punch"],                  # 9
	# (d7b-sounds-1115, list: 7B) REAL SOUNDS through the same voices (caps, loops, levels ≤ 0 dB): the fire THAW (power_web_vr)
	# and the EARTH power (earth_casts) — assets/sfx/real_1115 (ASSETS.md there; a full res:// path = outside DIR)
	"thaw_sizzle": [R7 + "thaw_sizzle_loop.ogg", -14.0, 1.0, 8.0, true, "thaw"],        # the melt sizzle while a palm burns frozen
	"ice_crack": [R7 + "ice_crack.ogg", -12.0, 1.5, 12.0, false, "ice_crack"],          # ice cracking every ~0.6–1.3 s of the melt
	# (i7bc) the earth keys d7b-sounds put here (rock_rumble/rise/whoosh/impact, stomp) are GONE: earth plays through 7A EarthSfx ONLY
	"ice_break": [R7 + "ice_break_free.ogg", -6.0, 3.0, 25.0, false, "ice_break"],      # the freeze breaks: popping free
	# (fb8a_dmg_1119, Zeke 11-19 "a burning sound tick every 1 s") a BURNING player: the fizzle crackle (3C, already licensed in
	# soundpass/fire_powers) a little louder, once per burn step — fire_casts._burn_tick_play
	"burn_tick": ["fire_hit_small_C.ogg", -12.0, 1.5, 15.0, false, "burn"],
}
## voices per kind (a jet = 2 voices: low + high)
const CAPS := {"crackle": 2, "ball": 3, "charge": 2, "throw": 4, "hit": 4, "mega": 2, "fizzle": 3, "jet": 8, "flight": 1, "aura": 2, "punch": 3,
	"thaw": 2, "ice_crack": 2, "ice_break": 2, "burn": 4}
const MAX_VOICES := 24
const LOOP_TTL_S := 0.3                ## a loop not refreshed for this long stops by itself
const CHARGE_BUILD_S := 3.0            ## fire_mega_charge.ogg: the build is 0–3 s (then its own tail, not used)
const SCRUB_AHEAD_S := 0.12            ## a scrubbed voice ahead of its target by more than this PAUSES (a paused charge)
const SCRUB_BEHIND_S := 0.35           ## … behind by more than this SEEKS

var audio := DisplayServer.get_name() != "headless"
var listener := Vector3.ZERO           ## where the ears are (the camera; tests set it)
var events: Array = []                 ## tests: {ev, s(ound), key, kind, …} (last 256)
var counts := {}                       ## tests: sound -> times started
var voices := {}                       ## vid -> {key, s, kind, loop, at, t0, end, db, pitch, tpos, player}
var _streams := {}                     ## file -> AudioStream (loops: loop = true)
var _pool: Array = []                  ## free AudioStreamPlayer3Ds
var _vid := 0
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _capped := {}                      ## loop key -> when its cap last refused it (logged once; re-tried every CAP_RETRY_S)
var _keys := {}                        ## loop key -> vid (the per-tick refresh is a dict hit, never a scan)
const CAP_RETRY_S := 0.2               ## a capped loop (the 20 far balls) asks again at most this often, not every tick

func _ready() -> void:
	_rng.randomize()

func _ev(e: Dictionary) -> void:
	events.append(e)
	if events.size() > 256: events.pop_front()

## load every stream now (the loading cover / boot — never a disk read at the first cast). Players only.
func preload_all() -> void:
	for k in SOUNDS: _stream(str(SOUNDS[k][0]), bool(SOUNDS[k][4]))

func _stream(file: String, loop: bool) -> AudioStream:
	if _streams.has(file): return _streams[file]
	var s = load(file if file.begins_with("res://") else DIR + file)
	if s is AudioStreamOggVorbis and loop: (s as AudioStreamOggVorbis).loop = true; (s as AudioStreamOggVorbis).loop_offset = 0.0
	_streams[file] = s
	return s

func _len(s: String) -> float:
	var st: AudioStream = _stream(str(SOUNDS[s][0]), bool(SOUNDS[s][4]))
	return st.get_length() if st else 1.0

## the 50/50 fireball hit (Zeke 20:4x: "random between 3D and 3E on each hit")
func hit_pick() -> String:
	return "hit_d" if _rng.randi() % 2 == 0 else "hit_e"

func set_seed(s: int) -> void: _rng.seed = s

# ---------------------------------------------------------------- one-shots
## play sound s once at `at`. db/pitch = offsets on the mix-table level. → vid (0 = not played: too far / capped out)
func play(s: String, at: Vector3, db := 0.0, pitch := 1.0) -> int:
	if not SOUNDS.has(s) or not at.is_finite(): return 0
	var d: Array = SOUNDS[s]
	var kind: String = d[5]
	if at.distance_to(listener) > float(d[3]):
		_ev({"ev": "far", "s": s, "kind": kind}); return 0
	var same := _of_kind(kind)
	while same.size() >= int(CAPS.get(kind, 4)):                 # a kind's cap: the OLDEST of that kind goes
		var old: int = same.pop_front(); _ev({"ev": "steal", "s": voices[old].s, "kind": kind, "for": s}); _stop(old)
	if voices.size() >= MAX_VOICES:                              # the whole pool: the oldest ONE-SHOT goes (never a loop)
		var shots := voices.keys().filter(func(v): return not voices[v].loop)
		if shots.is_empty(): _ev({"ev": "full", "s": s, "kind": kind}); return 0
		shots.sort(); _ev({"ev": "steal", "s": voices[shots[0]].s, "kind": voices[shots[0]].kind, "for": s}); _stop(shots[0])
	var vid := _start(s, "", at, db, pitch, -1.0)
	voices[vid].end = _t + _len(s) / maxf(pitch, 0.05)
	return vid

# ---------------------------------------------------------------- loops (keyed: the caller refreshes them every tick)
## keep loop `key` playing sound s at `at` (db/pitch offsets follow every call). tpos ≥ 0 = a SCRUBBED voice (a one-shot
## file held at file-time tpos: the mega charge build — it advances only as the real charge does, pauses with it).
## Returns true if it is voiced (false = refused by its kind's cap: something nearer has the voices).
func loop_set(key: String, s: String, at: Vector3, db := 0.0, pitch := 1.0, tpos := -1.0) -> bool:
	if not SOUNDS.has(s) or not at.is_finite(): return false
	if _capped.has(key) and _t - float(_capped[key]) < CAP_RETRY_S: return false
	var vid := _loop_vid(key)
	if vid != 0 and voices[vid].s != s: loop_end(key); vid = 0  # the same key changed sound (build → charged): a fresh voice
	if vid == 0:
		var kind: String = SOUNDS[s][5]
		var same := _of_kind(kind)
		if same.size() >= int(CAPS.get(kind, 4)):                # cap: keep the NEAREST — steal the farthest if it's farther
			var far_v := 0; var far_d := -1.0
			for v in same:
				var dv: float = (voices[v].at as Vector3).distance_to(listener)
				if dv > far_d: far_d = dv; far_v = v
			if far_d <= at.distance_to(listener):
				if not _capped.has(key): _ev({"ev": "capped", "s": s, "key": key, "kind": kind})
				_capped[key] = _t
				return false
			_ev({"ev": "steal", "s": voices[far_v].s, "key": voices[far_v].key, "kind": kind, "for": s}); _stop(far_v)
		if voices.size() >= MAX_VOICES:
			var shots := voices.keys().filter(func(v): return not voices[v].loop)
			if shots.is_empty():
				if not _capped.has(key): _ev({"ev": "full", "s": s, "key": key})
				_capped[key] = _t
				return false
			shots.sort(); _stop(shots[0])
		_capped.erase(key)
		vid = _start(s, key, at, db, pitch, tpos)
	var v: Dictionary = voices[vid]
	v.at = at; v.seen = _t; v.db = db; v.pitch = pitch
	if tpos >= 0.0: _scrub(v, tpos)
	if v.player:
		var p: AudioStreamPlayer3D = v.player
		p.global_position = at
		p.volume_db = float(SOUNDS[s][1]) + db; p.max_db = _max_db(p.volume_db)
		p.pitch_scale = maxf(pitch, 0.05)
	return true

func loop_end(key: String) -> void:
	var vid := _loop_vid(key)
	_capped.erase(key)
	if vid != 0: _ev({"ev": "loop_off", "s": voices[vid].s, "key": key, "kind": voices[vid].kind}); _stop(vid)

func loop_on(key: String) -> bool: return _loop_vid(key) != 0

## end every loop whose key starts with prefix ("" = all) — a power switch, the menu
func stop_all(prefix := "") -> void:
	for vid in voices.keys():
		if voices.has(vid) and voices[vid].loop and str(voices[vid].key).begins_with(prefix): loop_end(voices[vid].key)
	for k in _capped.keys(): if str(k).begins_with(prefix): _capped.erase(k)

func _scrub(v: Dictionary, tpos: float) -> void:
	var prev: float = float(v.get("tpos", -1.0))
	v.tpos = tpos
	if v.player == null: v.paused = tpos <= prev + 0.0001 and prev >= 0.0; return
	var p: AudioStreamPlayer3D = v.player
	var at: float = p.get_playback_position() if p.playing else tpos
	if at > tpos + SCRUB_AHEAD_S: p.stream_paused = true; v.paused = true
	elif at < tpos - SCRUB_BEHIND_S or not p.playing: p.stream_paused = false; p.play(tpos); v.paused = false
	else: p.stream_paused = false; v.paused = false

# ---------------------------------------------------------------- internals
func _loop_vid(key: String) -> int:
	var vid: int = int(_keys.get(key, 0))
	return vid if voices.has(vid) else 0

func _of_kind(kind: String) -> Array:
	var out := []
	for vid in voices: if voices[vid].kind == kind: out.append(vid)
	out.sort()
	return out

func _start(s: String, key: String, at: Vector3, db: float, pitch: float, tpos: float) -> int:
	_vid += 1
	var d: Array = SOUNDS[s]
	var loop: bool = key != ""
	var v := {"key": key, "s": s, "kind": d[5], "loop": loop, "at": at, "t0": _t, "end": INF, "db": db, "pitch": pitch,
		"seen": _t, "player": null}
	if tpos >= 0.0: v.tpos = tpos
	if audio:
		var p := _player()
		p.stream = _stream(str(d[0]), bool(d[4]))
		p.volume_db = float(d[1]) + db; p.max_db = _max_db(p.volume_db)
		p.pitch_scale = maxf(pitch, 0.05)
		p.unit_size = float(d[2]); p.max_distance = float(d[3])
		p.global_position = at
		p.play(maxf(tpos, 0.0) if tpos >= 0.0 else (_rng.randf() * maxf(p.stream.get_length() - 0.1, 0.0) if bool(d[4]) else 0.0))
		v.player = p                                     # (a loop starts at a random point: two crackles never phase)
	voices[_vid] = v
	if loop: _keys[key] = _vid
	counts[s] = int(counts.get(s, 0)) + 1
	_ev({"ev": "loop_on" if loop else "play", "s": s, "key": key, "kind": d[5], "vid": _vid})
	return _vid

## Godot's inverse-distance gain is +20·log10(unit_size / d) — INSIDE unit_size a voice gets LOUDER than its volume_db, up
## to max_db (default +3 dB!): my own palm crackle 0.3 m from my ear would play at +3 dB, not −13.8. The ceiling = the
## mix-table level itself, so a sound is never louder than its table level however close (Zeke: never overbearing).
static func _max_db(vol: float) -> float: return clampf(vol, -24.0, 6.0)

func _player() -> AudioStreamPlayer3D:
	if not _pool.is_empty(): return _pool.pop_back()
	var p := AudioStreamPlayer3D.new(); p.name = "FireVoice"; p.top_level = true
	p.bus = load("res://scripts/sfx_duck.gd").loud_bus()   # (d7b-rest-1115) fire is LOUD (Zeke 11-14 23:14): it ducks the music; speech ducks it
	p.attenuation_filter_cutoff_hz = 9000.0               # (far = a little darker, like impacts.gd)
	p.panning_strength = 1.0
	add_child(p)
	return p

func _stop(vid: int) -> void:
	var v: Dictionary = voices.get(vid, {})
	voices.erase(vid)
	if not v.is_empty() and v.loop and int(_keys.get(v.key, 0)) == vid: _keys.erase(v.key)
	if v.is_empty() or v.player == null or not is_instance_valid(v.player): return
	var p: AudioStreamPlayer3D = v.player
	p.stop(); p.stream_paused = false; p.stream = null
	_pool.append(p)

func _process(delta: float) -> void:
	_t += delta
	if audio or Net.world: listener = Acoustics.listener(self)   # (fix9d3) no camera (Iris's headless body) = my head, not the old temple at the origin
	tick_voices()

## one-shots that finished + loops nobody refreshed go back to the pool (tests call it after moving _t)
func tick_voices() -> void:
	for vid in voices.keys():
		var v: Dictionary = voices[vid]
		if v.loop:
			if _t - float(v.seen) > LOOP_TTL_S: _ev({"ev": "loop_off", "s": v.s, "key": v.key, "kind": v.kind, "why": "stale"}); _stop(vid)
		elif _t >= float(v.end) or (v.player and not (v.player as AudioStreamPlayer3D).playing and _t - float(v.t0) > 0.1):
			_stop(vid)

## tests: advance the clock (headless) without frames
func advance(dt: float) -> void:
	_t += dt; tick_voices()

func now() -> float: return _t

## {"cmd":"fire_casts"} adds this — what tests read
func describe() -> Dictionary:
	var by := {}
	for vid in voices: by[voices[vid].kind] = int(by.get(voices[vid].kind, 0)) + 1
	var loops := []
	for vid in voices: if voices[vid].loop: loops.append(voices[vid].key)
	return {"voices": voices.size(), "by_kind": by, "loops": loops, "counts": counts, "audio": audio}

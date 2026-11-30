extends RefCounted
## EARTH SOUNDS (7A, e7a-earth-1115, list: 7A) — every earth event's one-shot, a voice cap per key. earth_casts.gd calls
## EarthSfx.play(ctx, key, at); it never decides gameplay. Files + licences: assets/sfx/soundpass/earth_powers/ASSETS.md
## (placeholders from the 7B freesound pass — Zeke picks the real ones; sn7a-1116 added real rise / crack / thud / slide loop). Levels follow fire_sfx's rule: little sounds quiet.
## HEADLESS (tests, the dedicated server): no audio nodes — the same bookkeeping into `events` (tests read it).
const DIR := "res://assets/sfx/soundpass/earth_powers/"
## key: [file, volume_db, unit_size m, max_distance m, max voices, max seconds (cut a long file), pitch]
const SOUNDS := {
	"rise": ["earth_pillar_rise.ogg", -9.0, 3.0, 35.0, 3, 1.2, 1.0],        ## (sn7a-1116) a real large stone grinding up
	"rise_big": ["earth_pillar_rise.ogg", -6.0, 4.0, 45.0, 2, 1.6, 0.85],
	"thud": ["earth_wall_thud.ogg", -6.0, 4.0, 40.0, 2, 0.0, 0.7],          ## (sn7a-1116) the Wall/Cube SUMMON thud (layered on rise_big), pitched deep; sn7b: kasparsj impact-stone-heavy
	"throw": ["earth_rock_throw_whoosh.ogg", -8.0, 3.0, 30.0, 3, 0.0, 1.0],
	"impact": ["earth_rock_impact.ogg", -6.0, 4.0, 45.0, 4, 0.0, 1.0],
	"crack": ["earth_crack.ogg", -7.0, 3.0, 35.0, 3, 0.0, 1.0],            ## (sn7a-1116) a short DRY granite crack (was the impact ×1.25)
	"stomp": ["earth_ground_stomp.ogg", -7.0, 3.0, 30.0, 2, 0.0, 0.9],
	"footfall": ["earth_ground_stomp.ogg", -16.0, 2.0, 20.0, 2, 0.0, 1.05],   ## (d7b-sounds-1115 → i7bc) an earth-sprint footfall (d7b: stomp −10 −6 dB), 7A file
	"launch": ["earth_ground_stomp.ogg", -5.0, 3.0, 35.0, 2, 0.0, 0.75],
	"rumble": ["earth_rock_rumble.ogg", -14.0, 2.0, 20.0, 2, 1.5, 1.0],
	"sink": ["earth_rock_rumble.ogg", -17.0, 2.0, 18.0, 3, 1.0, 0.8],
	"dash": ["earth_rock_throw_whoosh.ogg", -9.0, 3.0, 25.0, 2, 0.0, 0.8],
	"dash_burst": ["earth_dash_debris.ogg", -9.0, 3.0, 25.0, 2, 0.0, 1.0],   ## (sn7b-1116) the rock DEBRIS kicked back by a dash (layered on dash, the opening shove only)
}
## (sn7a-1116) one-shots that always come WITH another (key -> extra keys, same place)
const LAYERS := {"rise_big": ["thud"], "dash": ["dash_burst"]}
## (sn7a-1116) LOOPS: key -> [file, volume_db, unit_size m, max_distance m] — one voice per key, on while its state is on, following `at`
const LOOPS := {
	"slide": ["earth_slide_loop.ogg", -9.0, 2.0, 22.0],              ## stone grinding while you SURF a disc (earth_casts._surf_tick); sn7b: 2.0 s body, its average sits ~4 dB under the old 0.28 s loop at the same peak window ⇒ +3 dB
}
static var loop_events: Array = []     ## {key, on, t} — every loop start/stop (headless too; tests)
static var _loops := {}                ## key -> AudioStreamPlayer3D (or true headless)
static var events: Array = []          ## {key, at, t} — every play request (headless too)
static var _live := {}                 ## key -> voices playing
static var _streams := {}

static func play(ctx: Node, key: String, at: Vector3) -> void:
	if not SOUNDS.has(key) or not at.is_finite(): return
	events.append({"key": key, "at": at, "t": Time.get_ticks_msec() / 1000.0})
	if events.size() > 128: events.pop_front()
	for k in LAYERS.get(key, []): play(ctx, str(k), at)                     # (sn7a-1116) its layer, same place (headless: logged too)
	if DisplayServer.get_name() == "headless" or ctx == null or not ctx.is_inside_tree(): return
	var sd: Array = SOUNDS[key]
	if int(_live.get(key, 0)) >= int(sd[4]): return
	if not _streams.has(key):
		var st = load(DIR + str(sd[0]))
		if st == null: return
		_streams[key] = st
	var p := AudioStreamPlayer3D.new()
	p.stream = _streams[key]; p.volume_db = float(sd[1]); p.unit_size = float(sd[2]); p.max_distance = float(sd[3])
	p.pitch_scale = float(sd[6]) * randf_range(0.94, 1.06)
	var root: Node = ctx.get_tree().current_scene if ctx.get_tree().current_scene else ctx
	root.add_child(p); p.global_position = at
	_live[key] = int(_live.get(key, 0)) + 1
	var done := func():
		_live[key] = maxi(int(_live.get(key, 1)) - 1, 0)
		if is_instance_valid(p): p.queue_free()
	p.finished.connect(done, CONNECT_ONE_SHOT)
	if float(sd[5]) > 0.0:
		var tw := p.create_tween()
		tw.tween_interval(maxf(float(sd[5]) - 0.3, 0.05)); tw.tween_property(p, "volume_db", -60.0, 0.3)
		tw.tween_callback(func(): if is_instance_valid(p) and p.playing: p.stop(); done.call())
	p.play()

## (sn7a-1116) a loop on/off + its place. Call every tick with on=true to keep it following `at`; on=false stops it (idempotent).
static func loop(ctx: Node, key: String, on: bool, at := Vector3.INF) -> void:
	if not LOOPS.has(key): return
	if _loops.has(key) and _loops[key] is Object and not is_instance_valid(_loops[key]): _loops.erase(key)   # freed with its scene
	var live := _loops.has(key)
	if on == live:
		if on and at.is_finite() and _loops[key] is AudioStreamPlayer3D and is_instance_valid(_loops[key]): (_loops[key] as Node3D).global_position = at
		return
	loop_events.append({"key": key, "on": on, "t": Time.get_ticks_msec() / 1000.0})
	if loop_events.size() > 64: loop_events.pop_front()
	if not on:
		var p = _loops[key]; _loops.erase(key)
		if p is AudioStreamPlayer3D and is_instance_valid(p): (p as Node).queue_free()
		return
	if DisplayServer.get_name() == "headless" or ctx == null or not ctx.is_inside_tree() or not at.is_finite(): _loops[key] = true; return
	var row: Array = LOOPS[key]
	var st = load(DIR + str(row[0]))
	if st == null: _loops[key] = true; return
	if st is AudioStreamOggVorbis: (st as AudioStreamOggVorbis).loop = true      # (imported loop=true too — belt and braces)
	var q := AudioStreamPlayer3D.new()
	q.stream = st; q.volume_db = float(row[1]); q.unit_size = float(row[2]); q.max_distance = float(row[3])
	var root: Node = ctx.get_tree().current_scene if ctx.get_tree().current_scene else ctx
	root.add_child(q); q.global_position = at; q.play()
	_loops[key] = q

static func looping(key: String) -> bool: return _loops.has(key)

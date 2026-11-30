extends Node
## BOOT / FIRST-VIEW PROBE (client-1031, Zeke 10-31: "no hitches when assets or shaders first appear"). Exists only when
## env IRIS_BOOT_PROBE=<out.json> is set (never in a normal game). Measures what the player would feel:
##   boot: engine start → world built (ms; the build is one blocking main-thread step before the first frame)
##   frames: every main-loop frame's wall time from the first frame for the whole run, the GPU/CPU render time, and the
##           engine's PIPELINE COMPILE counters (RenderingServer.get_rendering_info — surface/draw/mesh/canvas/specialization,
##           cumulative ⇒ per-frame deltas): a compile in a frame = the hitch's cause
##   tour (IRIS_BOOT_TOUR=1): after the spawn settles, the player is put at each vantage for TOUR_HOLD_S (the city core,
##           the big city, barracks, avatar room, gallery) — the first view of a place is where unwarmed shaders hitch
## Phases are split by marks (ClientLoad marks "loading_done"; the tour marks each vantage). Writes one JSON at the end and
## quits when IRIS_BOOT_PROBE_QUIT=1.
const RUN_S := 34.0
const TOUR_AT_S := 12.0
const TOUR_HOLD_S := 3.0
const VIS_S := 10.0
const KINDS := {"surface": RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE,
	"draw": RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW, "mesh": RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
	"canvas": RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS, "spec": RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION}
var built_ms := -1                       ## world.gd: ticks when the world build finished
var build_begin_ms := -1
var w: Node
var frames: Array = []                  ## [{t, ms, gpu, cpu, c: {kind: delta}, phase}]
var marks: Array = []                   ## [{t, name}]
var _last := 0
var _t0 := 0
var _prev := {}
var _phase := "boot"
var _saw_load := false
var _load_report := {}
var _tour_done := false
var _shot_done := false
var _cover_frames := 0

static func mark(name: String) -> void:
	var p = Engine.get_main_loop().root.get_node_or_null("BootProbe") if Engine.get_main_loop() else null
	if p: p._mark(name)

func _mark(n: String) -> void:
	_phase = n; marks.append({"t": _now(), "name": n})

func _now() -> float: return (Time.get_ticks_usec() - _t0) / 1e6 if _t0 else 0.0

func _ready() -> void:
	process_priority = -2147483647
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	for k in KINDS: _prev[k] = RenderingServer.get_rendering_info(KINDS[k])
	if OS.get_environment("IRIS_BOOT_TOUR") == "1": _tour()

func _process(_d: float) -> void:
	var now := Time.get_ticks_usec()
	if not _phase.begins_with("tour"):
		var ld = w.get("_load") if is_instance_valid(w) else null
		var p := "boot"
		if is_instance_valid(ld): p = "build" if not ld.built else "cover"
		elif _saw_load: p = "after_cover"
		if is_instance_valid(ld): _saw_load = true; _load_report = ld.report()
		if p != _phase: _mark(p)
		if p == "cover" and OS.get_environment("IRIS_COVER_SHOT") != "" and not _shot_done:
			_cover_frames += 1
			if _cover_frames == 8:                     # a still OF THE COVER (what the headset shows while it warms)
				_shot_done = true
				get_viewport().get_texture().get_image().save_png(OS.get_environment("IRIS_COVER_SHOT"))
	if _t0 == 0: _t0 = now
	var c := {}
	for k in KINDS:
		var v := RenderingServer.get_rendering_info(KINDS[k])
		if v != _prev[k]: c[k] = v - _prev[k]
		_prev[k] = v
	if _last != 0:
		var vp := get_viewport().get_viewport_rid()
		frames.append({"t": snappedf(_now(), 0.001), "ms": snappedf((now - _last) / 1000.0, 0.01), "phase": _phase, "c": c,
			"gpu": snappedf(RenderingServer.viewport_get_measured_render_time_gpu(vp), 0.01),
			"cpu": snappedf(RenderingServer.viewport_get_measured_render_time_cpu(vp), 0.01)})
	_last = now
	if (_tour_done or OS.get_environment("IRIS_BOOT_TOUR") != "1") and _now() > RUN_S: _finish()
	if _now() > RUN_S * 3.0: _finish()

func _tour() -> void:
	while _t0 == 0 or _phase in ["build", "cover"] or (_now() < 1.0): await get_tree().process_frame
	await get_tree().create_timer(TOUR_AT_S if not _saw_load else 4.0).timeout
	var city: Node3D = w.get_node_or_null("City")
	var spots := [["city_core", city.to_global(Vector3(0, 1, 30)) if city else Vector3.ZERO, 0.0],
		["city_big", city.to_global(Vector3(-200, 1, -300)) if city else Vector3.ZERO, PI * 0.5],
		["barracks", w.BARRACKS_POS + Vector3(0, 0.1, 0), PI], ["avatar_room", w.AVATAR_ROOM_POS + Vector3(0, 0.1, 0), 0.0],
		["gallery", w.GALLERY_POS + Vector3(0, 0.1, 2.0), PI], ["temple", w.SPAWN, 0.0]]
	if OS.get_environment("IRIS_BOOT_TOUR_SUBWAY") == "1":     # (subway-1105) + the 42 St platform (the Row Line's look pass)
		spots.insert(spots.size() - 1, ["subway", Vector3(-108.83, -7.9, -2078.63), 2.635])
	for s in spots:
		_mark("tour_" + s[0])
		_put(s[1], s[2])
		await get_tree().create_timer(TOUR_HOLD_S).timeout
	_tour_done = true

func _put(at: Vector3, yaw: float) -> void:
	var p = w.player
	if p == null: return
	if p.get("body") != null and p.body:
		p.body.velocity = Vector3.ZERO; p.body.teleport(Transform3D(Basis(Vector3.UP, yaw), at))
	else:
		if "velocity" in p: p.velocity = Vector3.ZERO
		p.global_position = at
		if p.get("_yaw") != null: p._yaw = yaw; p._apply_look()

func summary() -> Dictionary:
	var by := {}
	for f in frames:
		var e: Dictionary = by.get(f.phase, {"frames": 0, "max_ms": 0.0, "over_50": 0, "over_100": 0, "sum_ms": 0.0, "compiles": {}, "worst": [], "spikes": []})
		e.frames += 1; e.sum_ms += f.ms; e.max_ms = maxf(e.max_ms, f.ms)
		if f.ms > 50.0:
			e.over_50 += 1
			if e.spikes.size() < 40: e.spikes.append([f.t, f.ms, f.c])
		if f.ms > 100.0: e.over_100 += 1
		for k in f.c: e.compiles[k] = int(e.compiles.get(k, 0)) + int(f.c[k])
		e.worst.append(f); e.worst.sort_custom(func(a, b): return a.ms > b.ms); e.worst = e.worst.slice(0, 3)
		by[f.phase] = e
	for k in by: by[k].sum_ms = snappedf(by[k].sum_ms, 0.1)
	# WHAT THE PLAYER SEES: the first VIS_S of frames once the world is on screen (old path: from the first frame; new: once
	# the cover is off) — hitches there are a frozen world in the headset
	var t_vis := 0.0
	for m in marks: if m.name == "after_cover": t_vis = m.t
	var vis := {"t_world_visible_s": snappedf(t_vis + (built_ms - 0) / 1000.0, 0.01), "frames": 0, "max_ms": 0.0, "over_50": 0, "over_100": 0, "compiles": 0}
	for f in frames:
		if f.phase in ["build", "cover"] or f.t < t_vis or f.t > t_vis + VIS_S or str(f.phase).begins_with("tour"): continue
		vis.frames += 1; vis.max_ms = maxf(vis.max_ms, f.ms)
		if f.ms > 50.0: vis.over_50 += 1
		if f.ms > 100.0: vis.over_100 += 1
		for k in f.c: if k != "spec": vis.compiles += int(f.c[k])
	return {"boot_build_ms": built_ms - build_begin_ms if built_ms > 0 else -1, "first_frame_ms": built_ms, "phases": by, "marks": marks, "visible": vis,
		"build_steps": w.get("build_steps") if is_instance_valid(w) else {}, "cover": _load_report}

var _done := false
func _finish() -> void:
	if _done: return
	_done = true; set_process(false)
	var out := OS.get_environment("IRIS_BOOT_PROBE")
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(summary(), " ")); f.close()
	print("[bootprobe] wrote ", out)
	if OS.get_environment("IRIS_BOOT_PROBE_QUIT") == "1": get_tree().quit()

class_name LoadGate
## WHEN A THREADED RESOURCE LOAD MAY START (client-watchdog-1102). Godot 4.7.2 (Forward Mobile) deadlocks if a mesh with
## a material is loaded on a worker thread while the renderer compiles pipelines: the load's ShaderData::is_valid() holds
## the shader version's mutex while it waits for that shader's compile on the worker pool, and the pool is full of
## pipeline-compile tasks waiting on the same mutex. 11-02 every boot on the tower froze so (dumps: 4 of 4 workers stuck;
## with 8 workers 7 pipeline tasks + 1 load — a bigger pool only lowers the odds). So threaded loads (the tree prefetch,
## the flycar models) start only when the renderer is QUIET: the loading cover is off (its frames ARE the compile storm)
## and no pipeline compiled for QUIET_MS. Headless (the server, my body) never compiles: always open.
## Callers poll it (it keeps its own clock) and keep ONE load in flight.
## (bootlock-1106, N9) …and ONE CLIENT-WIDE, and never beside a PREWARM DRAW. The 11-06 tower hangs (2 of 3 Vulkan launches,
## "main loop silent at ShardPrewarm"): the cars, the flycars and the trees each kept ONE load — three at once — and the
## gate was only asked when a load STARTED, so shards.gd's look prewarm (a prop's every surface drawn for 0.5 s = a burst
## of ubershader PipelineCompilation tasks, high priority, each needing the GLOBAL SceneShaderForwardMobile::singleton_mutex)
## began while a load held that mutex in ShaderData::is_valid() waiting for its new shader's compile → 7 of 8 workers
## blocked on the mutex, the compile never ran (stacks: state/helpers/towerperf_1106_hang_stacks.txt, research/
## bootlock_1106.md). Now: request() is the ONE way to start a threaded mesh load (or task() for a worker that builds
## meshes); open() stays shut while one is in flight or a prewarm draw is up; draws_allowed() lets a prewarm draw start
## only when no threaded mesh job is running (draw_begin/draw_end bracket it).
const QUIET_MS := 1000
## (loadfast-1113, DK-121) IRIS_LOADPROF=1: every gated job's start/end + how long it waited, as "[loadprof] gate …" lines.
## IRIS_GATE_QUIET_MS=N: the quiet window for an A/B ONLY (default QUIET_MS — the deadlock guard; never set in a player build)
static var _lp := OS.get_environment("IRIS_LOADPROF") == "1"
static var _quiet_env := int(OS.get_environment("IRIS_GATE_QUIET_MS")) if OS.get_environment("IRIS_GATE_QUIET_MS") != "" else -1
## (loadfast-1113, DK-121) UNDER THE WARMING COVER the quiet window is COVER_QUIET_MS. The tower's 3060 (loadprof 11-13): the
## cover's 43 gated jobs took 7 s of loading and sat 24 s IDLE between them — each start waited a full QUIET_MS after the
## last job's own compiles. Nothing is on screen under the cover, so a hitch there costs nothing; the deadlock guard is
## unchanged (still ONE job client-wide, never beside a prewarm draw, never while the cover BUILDS, compiles quiet before
## each start — just 250 ms of it), and the engine carries the #123312 mutex fix. A/B 2 cold + 2 warm: cover off 70.0 →
## 52.4 s cold, 60.1 → 44.9 s warm, no stall. In play (cover off) it stays QUIET_MS: there a hitch is a frozen headset.
const COVER_QUIET_MS := 250
static func _need_quiet_ms() -> int:
	if _quiet_env >= 0: return _quiet_env
	return COVER_QUIET_MS if _cover_up() else QUIET_MS
static var _job_t0 := 0
static func _lp_end() -> void:
	if _lp: print("[loadprof] gate done %s %d ms (t %.2f s)" % [_load_what, Time.get_ticks_msec() - _job_t0, Time.get_ticks_msec() / 1000.0])
static func _lp_start(what: String, path: String) -> void:
	_job_t0 = Time.get_ticks_msec()
	if _lp: print("[loadprof] gate start %s %s (t %.2f s, quiet since %d ms, cover %s)" % [what, path.get_file(), _job_t0 / 1000.0, _job_t0 - _changed,
		str(cover.get("state")) if is_instance_valid(cover) else "-"])
const COUNTERS := [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
	RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS]
static var _count := -1
static var _changed := 0

static func open() -> bool:
	if DisplayServer.get_name() == "headless": return true
	var c := 0
	for k in COUNTERS: c += RenderingServer.get_rendering_info(k)
	var now := Time.get_ticks_msec()
	_asked = now
	if c != _count: _count = c; _changed = now
	return not _cover_blocks() and now - _changed >= _need_quiet_ms() and _draws == 0 and not loading()

## (hitch-1111, VR-226) THE DEFERRED LOADS FINISH UNDER THE COVER. Until 11-11 the gate stayed shut for as long as the cover
## was up, so every gated job (14+ flycar GLBs, the cars, the tree species) started AFTER cover-off — ~25 s of 130–510 ms
## frames on the tower's 3060 (clientsmoke 11-11) and the xr renderstress first-swing hitches. Now, once the cover is
## WARMING (the world is built and drawing behind it), the same rules as in play apply: compiles quiet for QUIET_MS, no
## prewarm draw up, ONE job client-wide — the deadlock condition (a load beside the compile storm) is exactly what QUIET_MS
## already keeps out. While the cover BUILDS, the gate stays shut (that IS the storm). The cover in turn waits for
## pending() to go false (client_load.gd, capped by MAX_LOAD_HOLD_S).
static var _asked := -100000        ## the last time a caller asked open() (callers ask every frame while they have a queue)
static func _cover_blocks() -> bool:
	if not _cover_up(): return false
	return not (is_instance_valid(cover) and cover.get("state") == "warming")

## a gated job is in flight, or some caller still has one queued (asked open() in the last 1 s — so a caller must ask
## ONLY while it has something queued) — the cover's "loads done"
static func pending() -> bool:
	if DisplayServer.get_name() == "headless": return false
	var now := Time.get_ticks_msec()
	for k in _holds.keys():
		if now - int(_holds[k]) > HOLD_MAX_MS: _holds.erase(k)
	return loading() or now - _asked < 1000 or not _holds.is_empty()     # (tree_kit asks every 0.5 s)

## the work that FOLLOWS a gated load (city2's warm district, the roof trees planted once the species are in) holds the
## cover too: hold("x") … release("x"). A hold expires after HOLD_MAX_MS (it must never trap anyone under the cover).
const HOLD_MAX_MS := 30000
static var _holds := {}
static func hold(key: String, what := "") -> void:
	if DisplayServer.get_name() != "headless":
		if _lp and not _holds.has(key): print("[loadprof] gate hold %s (t %.2f s)" % [key, Time.get_ticks_msec() / 1000.0])
		_holds[key] = Time.get_ticks_msec(); _hold_what[key] = what if what != "" else key
static func release(key: String) -> void:
	if _lp and _holds.has(key): print("[loadprof] gate release %s (t %.2f s)" % [key, Time.get_ticks_msec() / 1000.0])
	_holds.erase(key)

## (hitch2-1111, Zeke 11-11 "make sure the loading screen shows what it's doing so people aren't wondering and think it
## froze") WHAT the gate is busy with, in words for the cover: the job in flight's label, else the newest hold's
static var _hold_what := {}
static var _load_what := ""
static func doing() -> String:
	if loading() and _load_what != "": return _load_what
	var best := ""; var bt := -1
	for k in _holds.keys():
		if int(_holds[k]) > bt: bt = int(_holds[k]); best = str(_hold_what.get(k, k))
	return best

static var _load_path := ""         ## the ONE threaded mesh load in flight client-wide ("" = none)
static var _load_task := -1         ## …or the ONE worker task building meshes (-1 = none)
static var _draws := 0              ## prewarm draws up (shards' look prewarm)
static var loads_started := 0       ## (tests) threaded jobs started through the gate
static var overlaps := 0            ## (tests) a draw began while a job ran / a job began while a draw was up — must stay 0

## start a threaded load through the gate (the caller checked open()); ResourceLoader.load_threaded_request otherwise
static func request(path: String, type_hint := "", sub_threads := false, what := "") -> int:
	if _draws > 0: overlaps += 1
	# (ridrace-1114) the DUMMY renderer: load on THIS (the main) thread, then the request below finds it in the cache and is
	# LOADED at once with no worker (resource_loader.cpp _load_start: CACHE_MODE_REUSE + ResourceCache hit) — every caller's
	# load_threaded_get_status/load_threaded_get works unchanged. `held` keeps it alive (= cached) until the request has
	# referenced it: it MUST live at function scope — a `var` inside the `if` dies at the block's end, the cache entry with
	# it, and the request quietly loads it again ON A WORKER (the first try of this fix did exactly that).
	var held: Resource = null
	if not threads_may_make_meshes():
		held = ResourceLoader.load(path, type_hint)
		if held == null: return ERR_CANT_OPEN
		sync_loads += 1
	var e := ResourceLoader.load_threaded_request(path, type_hint, sub_threads)
	if held != null and ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_LOADED: sync_misses += 1
	if e == OK: _load_path = path; loads_started += 1; _load_what = what; _lp_start(what, path)
	return e

## a worker task that builds meshes/materials (tree species): counts as the one job
static func task(c: Callable, desc := "", what := "") -> int:
	if _draws > 0: overlaps += 1
	if not threads_may_make_meshes():   # (ridrace-1114) the dummy renderer: build them here, on the main thread; -1 = no task
		sync_loads += 1; c.call(); return -1
	_tok += 1; var tok := _tok
	_load_task = WorkerThreadPool.add_task(func(): c.call(); _done_tok = tok, false, desc); _load_tok = tok
	loads_started += 1; _load_what = what; _lp_start(what, desc)
	return _load_task
## (loadgate-1114) the task's OWNER awaits it (tree_kit.species() → wait_for_task_completion), and Godot ERASES a task once it
## is awaited — is_task_completed() on that id is then "Invalid Task ID" and FALSE, so a gate that hadn't looked between the
## task's end and the owner's wait kept _load_task forever: loading() true for the rest of the session = open() shut (no more
## cars/flycars/armory loads), draws_allowed() shut (no shard prewarm), pending() true. The job's own wrapper now stamps its
## token as its LAST act, so "done" is read from that, before (and instead of) asking the pool about a task that may be gone.
static var _tok := 0
static var _load_tok := 0
static var _done_tok := 0

## a threaded mesh job is running
static func loading() -> bool:
	if _load_path != "" and ResourceLoader.load_threaded_get_status(_load_path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS: _load_path = ""; _lp_end()
	if _load_task >= 0 and (_done_tok == _load_tok or WorkerThreadPool.is_task_completed(_load_task)): _load_task = -1; _lp_end()
	return _load_path != "" or _load_task >= 0

## a prewarm draw (new pipelines on purpose) may start now: no threaded mesh job holds the shader lock's waiters
static func draws_allowed() -> bool:
	if DisplayServer.get_name() == "headless": return true
	return not loading()

static func draw_begin() -> void:
	if loading(): overlaps += 1
	_draws += 1
static func draw_end() -> void: _draws = maxi(_draws - 1, 0)

## (ridrace-1114) MAY A WORKER THREAD MAKE MESHES/MATERIALS? Not under the DUMMY renderer (headless: the dedicated server,
## the bots, my VR body, every headless test). RenderingServer's mesh_create() ALLOCATES the RID on the CALLER's thread
## (servers/server_wrap_mt_common.h FUNCRIDSPLIT), and the dummy MeshStorage's owner is a plain RID_Owner<DummyMesh>
## (servers/rendering/dummy/storage/mesh_storage.h:50 — THREAD_SAFE=false; its materials + multimeshes too), so a worker's
## GLB load allocating beside a main-thread mesh hands the same slot out twice: "Initializing already initialized RID",
## then mesh_add_surface "m is null" — that mesh has NO SURFACES, and the server builds colliders from meshes (a weapon or
## a tree with no collision). Measured 11-14: 2 of 36 exported server boots; a stress (workers load the armory + tree GLBs
## while the main thread makes meshes) 10 double-inits + 3 surfaceless meshes in 20 s, 0 with the loads on the main
## thread, 0 with workers alone. The real renderers' owners ARE thread-safe (RD mesh_storage.h:181, GLES3 :254
## RID_Owner<Mesh, true>), so clients with a GPU keep their threaded loads. IRIS_HEADLESS_THREADED_LOADS=1 = the old
## behaviour (A/B + the guard's red run only).
static var _thr_env := OS.get_environment("IRIS_HEADLESS_THREADED_LOADS") == "1"
static var sync_loads := 0          ## (tests) gated jobs run on the main thread because the renderer is the dummy one
static var sync_misses := 0         ## (tests) …whose request still went to a worker (not a cache hit) — must stay 0
static func threads_may_make_meshes() -> bool:
	return DisplayServer.get_name() != "headless" or _thr_env

static var cover: Node = null       ## (night-1103) client_load.gd registers itself here the moment it is up

## the loading cover (client_load.gd) is still up (no world = a tool scene, e.g. city2_view: no cover).
## (night-1103) Net.world is only set after the sky/temple/crystal steps (world.gd), so for the first steps of the build the
## gate looked open WITH the cover up — the cover registers itself instead.
static func _cover_up() -> bool:
	if is_instance_valid(cover): return cover.get("state") != "done"
	var tree := Engine.get_main_loop() as SceneTree
	var net := tree.root.get_node_or_null("Net") if tree else null
	var w = net.get("world") if net else null
	if not is_instance_valid(w): return false
	var ld = w.get("_load")
	return is_instance_valid(ld) and ld.state != "done"

class_name LoadGate
## WHEN A THREADED RESOURCE LOAD MAY START (client-watchdog-1102). Godot 4.7.2 (Forward Mobile) deadlocks if a mesh with
## a material is loaded on a worker thread while the renderer compiles pipelines: the load's ShaderData::is_valid() holds
## the shader version's mutex while it waits for that shader's compile on the worker pool, and the pool is full of
## pipeline-compile tasks waiting on the same mutex. 11-02 every boot on the tower froze so (dumps: 4 of 4 workers stuck;
## with 8 workers 7 pipeline tasks + 1 load — a bigger pool only lowers the odds). So threaded loads (the tree prefetch,
## the flycar models) start only when the renderer is QUIET: the loading cover is off (its frames ARE the compile storm)
## and no pipeline compiled for QUIET_MS. Headless (the server, my body) never compiles: always open.
## Callers poll it (it keeps its own clock) and keep ONE load in flight.
const QUIET_MS := 1000
const COUNTERS := [RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
	RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH, RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS]
static var _count := -1
static var _changed := 0

static func open() -> bool:
	if DisplayServer.get_name() == "headless": return true
	var c := 0
	for k in COUNTERS: c += RenderingServer.get_rendering_info(k)
	var now := Time.get_ticks_msec()
	if c != _count: _count = c; _changed = now
	return not _cover_up() and now - _changed >= QUIET_MS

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

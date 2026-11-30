extends Node
## FRAME PROBE (10-31, Zeke 10-28/29: "pouring into a puddle lags the WHOLE game", "a full glass thrown and broken = SO MUCH
## lag"). Measures before it fixes: every main-loop frame's wall time (first _process to first _process — the bot runs
## uncapped, so that is the frame's work) + the CPU/GPU render time of the viewport, and per-system costs the hot paths
## report with `PerfProbe.add(key, usec)` / `PerfProbe.count(key)` (summed per frame, so one frame's spike is visible).
## Started/stopped by the bot's "perfprobe" command (offline tests); costs nothing while off (one static bool).
static var on := false
static var _acc := {}            # key -> usec this frame
static var _cnt := {}            # key -> count this frame
var frames: Array = []           # [{ms, render_cpu, render_gpu, ticks, sys: {k: us}, n: {k: n}}]
var _last := 0
var _ticks := 0
## (perfgate-1123, DK-OPS) OFFLINE TESTS ONLY: a PLANTED regression — every physics tick busy-waits this long (perfprobe
## {"plant_ms": 5}). The perf gate's guard: harness perfgate.py with PG_PLANT_MS=5 must go RED. 0 = off (the default).
var plant_us := 0
var _pt0 := 0                    # (perfgate-1123) usec at the frame's FIRST physics tick (this node runs first in it)

static func add(key: String, us: int) -> void:
	if on: _acc[key] = int(_acc.get(key, 0)) + us

static func count(key: String, n := 1) -> void:
	if on: _cnt[key] = int(_cnt.get(key, 0)) + n

func _ready() -> void:
	process_priority = -2147483647              # first in every frame
	process_physics_priority = -2147483647
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)

func start() -> void:
	frames.clear(); _acc.clear(); _cnt.clear(); _last = 0; _ticks = 0; on = true

func _physics_process(_d: float) -> void:
	if on and _ticks == 0: _pt0 = Time.get_ticks_usec()
	if plant_us > 0:
		var t_end := Time.get_ticks_usec() + plant_us
		while Time.get_ticks_usec() < t_end: pass
	if on: _ticks += 1

func _process(_d: float) -> void:
	if not on: return
	var now := Time.get_ticks_usec()
	if _last != 0:
		var vp := get_viewport().get_viewport_rid()
		frames.append({"ms": (now - _last) / 1000.0, "rcpu": RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(),
			"rgpu": RenderingServer.viewport_get_measured_render_time_gpu(vp), "ticks": _ticks, "sys": _acc.duplicate(), "n": _cnt.duplicate(),
			"tick": (now - _pt0) / 1000.0 if _ticks > 0 else 0.0,   # (perfgate-1123) physics scripts + Jolt step of this frame's ticks (wall)
			"bodies": Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), "pairs": Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS),
			"puddles": Water.puddles.list.size(), "objects": Performance.get_monitor(Performance.OBJECT_COUNT)})
	_acc.clear(); _cnt.clear(); _ticks = 0
	_last = now

static func _pct(xs: Array, q: float) -> float:
	if xs.is_empty(): return 0.0
	var s := xs.duplicate(); s.sort()
	return float(s[mini(int(q * s.size()), s.size() - 1)])

## the summary since start(): frame ms p50/p95/p99/max, frames over 11.1 / 13.9 ms, the worst frame's breakdown, per-system
## totals + per-frame max, peaks of the counters
func stop(keep_frames := false) -> Dictionary:
	on = false
	var ms := frames.map(func(f): return f.ms)
	var worst := {}
	for f in frames: if worst.is_empty() or f.ms > worst.ms: worst = f
	var sys := {}
	for f in frames:
		for k in f.sys:
			var e: Dictionary = sys.get(k, {"total_ms": 0.0, "max_ms": 0.0, "frames": 0})
			e.total_ms += f.sys[k] / 1000.0; e.max_ms = maxf(e.max_ms, f.sys[k] / 1000.0); e.frames += 1; sys[k] = e
	var n := {}
	for f in frames:
		for k in f.n:
			var e: Dictionary = n.get(k, {"total": 0, "max_per_frame": 0})
			e.total += f.n[k]; e.max_per_frame = maxi(e.max_per_frame, f.n[k]); n[k] = e
	for k in sys: for kk in sys[k]: if sys[k][kk] is float: sys[k][kk] = snappedf(sys[k][kk], 0.01)
	var peak := {"bodies": 0, "pairs": 0, "puddles": 0, "ticks_per_frame": 0}
	for f in frames:
		peak.bodies = maxi(peak.bodies, int(f.bodies)); peak.pairs = maxi(peak.pairs, int(f.pairs)); peak.puddles = maxi(peak.puddles, int(f.puddles))
		peak.ticks_per_frame = maxi(peak.ticks_per_frame, int(f.ticks))
	var out := {"frames": frames.size(), "secs": snappedf(ms.reduce(func(a, b): return a + b, 0.0) / 1000.0, 0.01),
		"p50": snappedf(_pct(ms, 0.5), 0.01), "p95": snappedf(_pct(ms, 0.95), 0.01), "p99": snappedf(_pct(ms, 0.99), 0.01), "max": snappedf(_pct(ms, 1.0), 0.01),
		"over_11ms": ms.filter(func(x): return x > 11.1).size(), "over_14ms": ms.filter(func(x): return x > 13.9).size(),
		"render_cpu_max": snappedf(frames.map(func(f): return f.rcpu).reduce(func(a, b): return maxf(a, b), 0.0), 0.01),
		"render_gpu_max": snappedf(frames.map(func(f): return f.rgpu).reduce(func(a, b): return maxf(a, b), 0.0), 0.01),
		"sys": sys, "n": n, "peak": peak, "worst": worst}
	# (perfgate-1123) frames with exactly ONE physics tick (perfprobe max_steps 1): the tick's own cost (its scripts + the Jolt
	# step, first physics node → first process node) and the rest of the frame (process + render + the next sync/flush_queries).
	# Godot's TIME_PHYSICS_PROCESS monitor is the MAX tick of the last whole second — a max, refreshed once a second — not this.
	var one := frames.filter(func(f): return f.ticks == 1)
	out["tick_n"] = one.size()
	out["tick_p50"] = snappedf(_pct(one.map(func(f): return f.tick), 0.5), 0.01)
	out["tick_p95"] = snappedf(_pct(one.map(func(f): return f.tick), 0.95), 0.01)
	out["rest_p50"] = snappedf(_pct(one.map(func(f): return f.ms - f.tick), 0.5), 0.01)
	if keep_frames: out["all"] = frames.map(func(f): return [snappedf(f.ms, 0.01), f.ticks, f.sys, f.n])
	return out

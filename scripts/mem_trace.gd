extends Node
## SESSION MEMORY TRACE (7A perf, p7a-perf-1115 — Zeke 11-15 VR test: after ~1 h of play the tower's RTX 3060 had 1.7 GB of
## VRAM free, 4.6 GB after a game restart, and the lag was "way better"). Something piles up over a session; the averages
## his overlay shows can't say what. Every EVERY_S this samples the engine's own monitors (video / texture / buffer memory,
## objects, resources, nodes, orphan nodes, draw calls) + the game's own pools that have grown before (puddle looks, LOD
## twins, pre-fractured shard meshes, live shards, skate sections, kept warm materials) and:
##   · appends it to user://perf/mem_trace.tsv (one file per session, the previous one kept as mem_trace_prev.tsv) — the
##     numbers Iris pulls off the tower after a session;
##   · keeps the last RING samples in memory (xr_probe {"cmd":"mem_trace"} reads them: the soak test xr/xr_soak.py);
##   · judges a CLIMB (climb()): a least-squares line through the samples after WARM_S, over the last WINDOW_S — video memory
##     rising ≥ CLIMB_MB_10MIN per 10 min (and R² ≥ CLIMB_R2, a steady rise, not a step) is logged once per kind.
## A dedicated server / headless bot: the same bookkeeping (video memory reads 0 there; node/resource counts still count).
const EVERY_S := 30.0
const RING := 240                   ## 2 h of samples
const WARM_S := 300.0               ## the first 5 min (loading, warm-ups, the prefracture builder) don't count toward a climb
const WINDOW_S := 1200.0            ## climb judged over the last 20 min
const CLIMB_MB_10MIN := 40.0        ## video memory: a steady rise this steep is a leak (a session = hours: 40 MB/10 min = 0.5 GB / 2 h)
const CLIMB_NODES_10MIN := 400.0    ## nodes
const CLIMB_RES_10MIN := 400.0      ## resources
const CLIMB_R2 := 0.6
const COLS := ["t", "vram_mb", "tex_mb", "buf_mb", "objects", "resources", "nodes", "orphans", "draws",
	"puddle_looks", "puddles_srv", "spills", "lod_twins", "lod_seams", "pre_models", "pre_verts", "shards_live",
	"skate_secs", "fx_kept"]
var ring: Array = []                ## [{col: value}] oldest first
var warned := {}                    ## kind -> true (each climb logged once)
var path := "user://perf/mem_trace.tsv"
var _t := 0.0
var _t0 := 0.0
var _f: FileAccess = null

func _ready() -> void:
	name = "MemTrace"
	_t0 = Time.get_ticks_msec() / 1000.0
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	if FileAccess.file_exists(path):
		var prev := path.get_base_dir().path_join("mem_trace_prev.tsv")
		DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(prev))
	_f = FileAccess.open(path, FileAccess.WRITE)
	if _f: _f.store_line("\t".join(PackedStringArray(COLS))); _f.flush()
	add(sample())

func _process(delta: float) -> void:
	_t += delta
	if _t < EVERY_S: return
	_t = 0.0
	add(sample())

## one sample → the ring + the file; a climb is judged after it
func add(s: Dictionary) -> void:
	ring.append(s)
	while ring.size() > RING: ring.pop_front()
	if _f:
		var row := PackedStringArray()
		for c in COLS: row.append(str(s.get(c, "")))
		_f.store_line("\t".join(row)); _f.flush()
	var cl := climb()
	for k in cl.climbing:
		if not warned.has(k):
			warned[k] = true
			print("[memtrace] CLIMB %s: %+.1f per 10 min over the last %.0f min (R² %.2f) — %s" % [k, float(cl[k].per10), float(cl.span_s) / 60.0, float(cl[k].r2), str(s)])

## the numbers right now (every probe guarded: a branch without one of these systems still samples)
func sample() -> Dictionary:
	var s := {"t": snappedf(Time.get_ticks_msec() / 1000.0 - _t0, 0.1),
		"vram_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"tex_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"buf_mb": snappedf(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0, 0.1),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"draws": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))}
	var root := get_tree().root if is_inside_tree() else null
	var net = root.get_node_or_null("Net") if root else null
	var pw = net.get("powers") if net else null
	var wc = pw.get("water") if pw else null
	if wc:
		s.puddle_looks = (wc.get("_pud_looks") as Dictionary).size() if wc.get("_pud_looks") is Dictionary else -1
		var lg = wc.get("ledger")
		s.puddles_srv = (lg.puddles as Dictionary).size() if lg and lg.get("puddles") is Dictionary else -1
	var water = root.get_node_or_null("Water") if root else null
	var pud = water.get("puddles") if water else null
	if pud and pud.get("list") is Array: s.spills = (pud.list as Array).size()
	var LK = load("res://scripts/lod_kit.gd")
	s.lod_twins = (LK._twins as Dictionary).size()
	s.lod_seams = (LK._seams as Dictionary).size()
	var SH = load("res://scripts/shards.gd")
	s.pre_models = (SH._pre as Dictionary).size()
	var v := 0
	for sg in SH._pre: v += int(SH._pre[sg].get("verts", 0))
	s.pre_verts = v
	s.shards_live = (SH._live as Array).size()
	var sk = pw.get("skate") if pw else null
	if sk and sk.get("secs") is Dictionary: s.skate_secs = (sk.secs as Dictionary).size()
	if ResourceLoader.exists("res://scripts/fx_warm.gd"): s.fx_kept = (load("res://scripts/fx_warm.gd").kept as Array).size()
	return s

## least-squares slope (per 10 min) + R² of each watched column over the judged window → {span_s, n, climbing: [kinds],
## vram_mb: {per10, r2}, nodes: {…}, resources: {…}}. Pure on `samples` (tests feed it a made-up series).
static func climb_of(samples: Array) -> Dictionary:
	var out := {"span_s": 0.0, "n": 0, "climbing": []}
	if samples.is_empty(): return out
	var t_end := float(samples[-1].get("t", 0.0))
	var use: Array = []
	for s in samples:
		var t := float(s.get("t", 0.0))
		if t >= WARM_S and t >= t_end - WINDOW_S: use.append(s)
	out.n = use.size()
	if use.size() < 6: return out
	out.span_s = float(use[-1].t) - float(use[0].t)
	for k in [["vram_mb", CLIMB_MB_10MIN], ["nodes", CLIMB_NODES_10MIN], ["resources", CLIMB_RES_10MIN]]:
		var fit := _fit(use, str(k[0]))
		out[k[0]] = fit
		if float(fit.per10) >= float(k[1]) and float(fit.r2) >= CLIMB_R2: (out.climbing as Array).append(k[0])
	return out

func climb() -> Dictionary: return climb_of(ring)

static func _fit(use: Array, col: String) -> Dictionary:
	var n := float(use.size()); var sx := 0.0; var sy := 0.0; var sxx := 0.0; var sxy := 0.0; var syy := 0.0
	for s in use:
		var x := float(s.t); var y := float(s.get(col, 0.0))
		sx += x; sy += y; sxx += x * x; sxy += x * y; syy += y * y
	var vx := sxx - sx * sx / n; var vy := syy - sy * sy / n; var cxy := sxy - sx * sy / n
	if vx <= 1e-9: return {"per10": 0.0, "r2": 0.0}
	var slope := cxy / vx
	var r2 := (cxy * cxy) / (vx * vy) if vy > 1e-9 else 0.0
	return {"per10": snappedf(slope * 600.0, 0.01), "r2": snappedf(r2, 0.001)}

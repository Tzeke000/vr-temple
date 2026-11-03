extends Node
## HANG WATCHDOG (client-watchdog-1102, Zeke 11-02: "we need a test and debugger for if you were a client so that this
## can't happen again"). 11-02 night every launch on the tower froze on the Godot splash, CPU 0, and the log just stopped:
## an ENGINE deadlock on the first frame (research/client_hang_1102.md). Nothing said where it was stuck. Now:
##   * the main loop beats every frame (_process) — and the FIRST frame the screen/headset actually gets is logged
##     ("[boot] first frame drawn …"; the client smoke test waits for it)
##   * cheap PHASE MARKS from the main thread (each autoload's _ready, world build steps, cover states, net status, XR
##     session states): mark("…") — the last one reached is where it stopped
##   * a background THREAD checks the beat every 0.5 s; silent ≥ STALL_S ⇒ user://hang_reports/hang_<time>.txt (last
##     phase + every mark with its time, frames ticked/drawn, XR + net state, renderer, pool size, the log's tail) and a
##     "[watchdog] STALL" log line. If the loop comes back it's renamed stall_<time>.txt (a long load, not a hang) and
##     "[watchdog] main loop back after N s" is logged. A hang_*.txt that stays = the process never came back.
## Off the main thread it only touches: its own Mutex-guarded copies, Time, OS.delay_msec, FileAccess, print — never
## the scene tree, RenderingServer or XR (which are what hang). Script backtraces are per-thread (Engine.
## capture_script_backtraces() captures the CALLING thread's), so the marks say where the main script was; for the
## native frames run the harness (`vr.sh clienthang` dumps a hung client's stacks and names the engine functions).
## Players + the client smoke test only: headless (server, my body) is off unless IRIS_WATCHDOG=1. IRIS_WATCHDOG=0 = off.
## IRIS_WATCHDOG_S=N = the stall line (default STALL_S). Must be the FIRST autoload (project.godot) to see the others.
const STALL_S := 20.0                   ## the one-step world build is ~5–15 s on the main thread; a slow PC must not trip it
const KEEP := 10                        ## reports kept (oldest dropped)
const MAX_MARKS := 200
var reports_dir := "user://hang_reports"
var force := false                      ## (the unit test: on even headless)
var enabled := false
var stall_s := STALL_S
var first_drawn_ms := -1                ## ms since start when the first frame was drawn (-1 = not yet)
var _mx := Mutex.new()
var _thread: Thread
var _quit := false
var _t0 := 0
var _beat := 0                          ## Time.get_ticks_msec() of the last main-loop tick
var _ticks := 0
var _drawn := 0
var _phase := "start"
var _marks: Array = []                  ## [ms since start, text]
var _info := {}                         ## renderer, pool, mode … (set on the main thread)
var _net := "offline"
var _xr := "-"
var _report := ""                       ## the current stall's report path ("" = none open)
var _hooked := false

func _ready() -> void:
	name = "Watchdog"
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000            # first in every frame
	var env := OS.get_environment("IRIS_WATCHDOG")
	enabled = force or (env != "0" and (DisplayServer.get_name() != "headless" or env == "1"))
	if OS.get_environment("IRIS_WATCHDOG_S") != "": stall_s = maxf(float(OS.get_environment("IRIS_WATCHDOG_S")), 1.0)
	_t0 = Time.get_ticks_msec(); _beat = _t0
	if not enabled:
		set_process(false); return
	_info = {"pid": OS.get_process_id(), "godot": Engine.get_version_info().string, "os": OS.get_name(),
		"display": DisplayServer.get_name(), "args": _redacted(OS.get_cmdline_args() + OS.get_cmdline_user_args()),
		"cores": OS.get_processor_count(), "pool_max_threads": ProjectSettings.get_setting_with_override("threading/worker_pool/max_threads"),
		"renderer": "%s / %s" % [RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_current_rendering_method()],
		"gpu": RenderingServer.get_video_adapter_name()}
	get_tree().root.child_entered_tree.connect(_on_root_child)      # the autoloads after me + the main scene
	RenderingServer.frame_post_draw.connect(_on_drawn)
	mark("watchdog up")
	print("[watchdog] on (stall line %.0f s, reports %s; %s, pool %s of %d cores)" % [stall_s, reports_dir, _info.renderer, str(_info.pool_max_threads), _info.cores])
	_thread = Thread.new()
	_thread.start(_watch)

## the command line without secrets (an invite/admin code or a code file path never goes into a report)
static func _redacted(args: PackedStringArray) -> String:
	var out := PackedStringArray()
	for a in args: out.append(a.get_slice("=", 0) + "=…" if a.begins_with("--code") or a.begins_with("--admin") else a)
	return " ".join(out)

## a phase reached (main thread; anything may call it — cheap)
func mark(what: String) -> void:
	if not enabled: return
	_mx.lock()
	_phase = what
	_marks.append([Time.get_ticks_msec() - _t0, what])
	if _marks.size() > MAX_MARKS: _marks.remove_at(1)                # keep the first (start) mark
	_mx.unlock()

func _on_root_child(n: Node) -> void:
	mark("enter " + str(n.name))
	if not n.is_node_ready(): n.ready.connect(mark.bind("ready " + str(n.name)), CONNECT_ONE_SHOT)

func _on_drawn() -> void:
	_mx.lock(); _drawn += 1; _mx.unlock()
	if first_drawn_ms < 0:
		first_drawn_ms = Time.get_ticks_msec() - _t0
		mark("first frame drawn")
		print("[boot] first frame drawn after %.1f s" % (first_drawn_ms / 1000.0))

func _process(_d: float) -> void:
	if not _hooked: _hook()
	_mx.lock(); _beat = Time.get_ticks_msec(); _ticks += 1; _mx.unlock()
	if _ticks == 1: mark("first process")

## the other autoloads exist by the first frame: follow Net's status + the XR session (signals only — no polling)
func _hook() -> void:
	_hooked = true
	var net := get_tree().root.get_node_or_null("Net")
	if net and net.has_signal("status_changed"):
		_net = str(net.get("status"))
		net.status_changed.connect(func(t: String): _mx.lock(); _net = t; _mx.unlock(); mark("net: " + t))
	var xr := XRServer.find_interface("OpenXR")
	if xr and xr.is_initialized():
		_xr = "initialized"
		for s in ["session_begun", "session_visible", "session_focussed", "session_stopping", "session_loss_pending", "instance_exiting"]:
			if xr.has_signal(s): xr.connect(s, _on_xr.bind(s.trim_prefix("session_")))
	else:
		_xr = "off"

func _on_xr(state: String) -> void:
	_mx.lock(); _xr = state; _mx.unlock()
	mark("xr " + state)

func _exit_tree() -> void:
	if _thread:
		_quit = true
		_thread.wait_to_finish(); _thread = null

# ---------------------------------------------------------------- the watcher thread (never touches the scene/servers)
func _watch() -> void:
	while not _quit:
		OS.delay_msec(500)
		_mx.lock(); var beat := _beat; _mx.unlock()
		var silent := (Time.get_ticks_msec() - beat) / 1000.0
		if silent >= stall_s and _report == "":
			var snap := snapshot(silent)
			_report = _write_report(snap)
			print("[watchdog] STALL: the main loop has been silent %.0f s at \"%s\" — report %s" % [silent, snap.phase, _report])
		elif silent < 1.0 and _report != "":
			var back := _report.get_base_dir().path_join(_report.get_file().replace("hang_", "stall_"))
			DirAccess.rename_absolute(ProjectSettings.globalize_path(_report), ProjectSettings.globalize_path(back))
			print("[watchdog] main loop back — that was a long stall, not a hang (%s)" % back)
			_report = ""

## the state as the main thread last left it (under the lock; the report file is written outside it)
func snapshot(silent: float) -> Dictionary:
	_mx.lock()
	var s := {"silent_s": snappedf(silent, 0.1), "phase": _phase, "marks": _marks.duplicate(true), "ticks": _ticks,
		"drawn": _drawn, "first_drawn_ms": first_drawn_ms, "net": _net, "xr": _xr, "uptime_s": snappedf((Time.get_ticks_msec() - _t0) / 1000.0, 0.1)}
	_mx.unlock()
	return s

## → the report's user:// path
func _write_report(s: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(reports_dir))
	_prune()
	var path := reports_dir.path_join("hang_%s.txt" % Time.get_datetime_string_from_system().replace(":", "-"))
	var drawn_at: String = "NEVER" if int(s.first_drawn_ms) < 0 else "%.1f s" % (float(s.first_drawn_ms) / 1000.0)
	var lines := PackedStringArray()
	lines.append("VR Iris hang report — the main loop stopped ticking (client-watchdog-1102)")
	lines.append("time %s, up %.1f s, main loop silent %.1f s" % [Time.get_datetime_string_from_system(), s.uptime_s, s.silent_s])
	lines.append("LAST PHASE: %s" % s.phase)
	lines.append("frames ticked %d, drawn %d, first drawn %s" % [s.ticks, s.drawn, drawn_at])
	lines.append("net: %s" % s.net)
	lines.append("xr: %s" % s.xr)
	for k in _info: lines.append("%s: %s" % [k, str(_info[k])])
	lines.append("--- marks (s since start)")
	for m in s.marks: lines.append("%8.2f  %s" % [m[0] / 1000.0, m[1]])
	lines.append("--- log tail")
	lines.append_array(_log_tail(40))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f: f.store_string("\n".join(lines) + "\n"); f.close()
	return path

func _log_tail(n: int) -> PackedStringArray:
	var f := FileAccess.open("user://logs/godot.log", FileAccess.READ)
	if f == null: return PackedStringArray(["(no log)"])
	var all := f.get_as_text().split("\n")
	return all.slice(maxi(all.size() - n, 0))

func _prune() -> void:
	var d := DirAccess.open(reports_dir)
	if d == null: return
	var files := Array(d.get_files()); files.sort()
	while files.size() >= KEEP: d.remove(files.pop_front())

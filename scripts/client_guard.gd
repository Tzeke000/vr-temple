extends Node
## CLIENT FAIL-SAFES (client-1031, Zeke 10-31: "crash/log capture, memory caps, auto quality"). Players only (world.gd adds
## it; bots and the server have their own logs/limits). Research: research/client_1031_research.md §6.
##   CRASH CAPTURE — user://session.lock is written at start and removed on a clean quit. Found at start ⇒ the last session
##     died (crash, kill, power): its log (Godot rotates user://logs/godot.log → godot<date>.log at the next start) is copied
##     to user://crash_reports/ and the player is told once. The engine's file log itself is on (project setting, 10 kept).
##   MEMORY — every MEM_EVERY_S: video memory in use (Performance RENDER_VIDEO_MEM_USED) against VRAM_BUDGET_MB and free system
##     RAM (OS.get_memory_info "available") against RAM_LOW_MB; over ⇒ logged + one notice + the quality governor steps down
##     (coarser LODs ease geometry memory; a smaller render target eases VRAM).
##   AUTO QUALITY — quality_governor.gd, started once the loading cover is off (its frames are slow on purpose).
## The fall-out-of-world rescue lives in world.gd (RESCUE_Y, 10-29); the reconnect/timeout/version handling in net.gd.
var lock_path := "user://session.lock"          ## (vars: the unit test points them at a scratch dir)
var reports_dir := "user://crash_reports"
var logs_dir := "user://logs"
const MEM_EVERY_S := 5.0
const VRAM_BUDGET_MB := 5500.0           ## the tower's GPU has more; a friend's 6 GB card is the floor we plan for
const RAM_LOW_MB := 1024.0
var crashed_last_time := false
var last_session := "ok"                  ## (perf-1104) how the last session ended: ok | crash | hang (a hang report newer than its lock)
var hang_dir := "user://hang_reports"     ## (= hang_watchdog.gd reports_dir)
var crash_report := ""
var governor: Node
var mem_trace: Node                       ## (7A perf, p7a-perf-1115) mem_trace.gd: VRAM + object/pool counts every 30 s, climb check
var mem_warned := false
var _mem_t := 0.0

var vram_budget_mb := VRAM_BUDGET_MB      ## (11-02) 85 % of the detected card's VRAM when the model is known (gpu_profile.gd)

func _ready() -> void:
	name = "ClientGuard"
	var gb := int(get_tree().root.get_node("Settings").gpu.get("vram_gb", 0)) if get_tree().root.has_node("Settings") else 0
	if gb > 0: vram_budget_mb = gb * 1024.0 * 0.85
	start_session()
	mem_trace = Node.new(); mem_trace.set_script(load("res://scripts/mem_trace.gd")); add_child(mem_trace)   # (7A perf) the session trace

func start_session() -> void:
	_check_last_session()
	var f := FileAccess.open(lock_path, FileAccess.WRITE)
	if f: f.store_string("%d %s\n" % [OS.get_process_id(), Time.get_datetime_string_from_system()]); f.close()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE or what == NOTIFICATION_EXIT_TREE:
		clean_exit()

func clean_exit() -> void:
	if FileAccess.file_exists(lock_path): DirAccess.remove_absolute(ProjectSettings.globalize_path(lock_path))

func _check_last_session() -> void:
	if not FileAccess.file_exists(lock_path): return
	crashed_last_time = true
	last_session = "hang" if hang_since(FileAccess.get_modified_time(lock_path)) else "crash"
	var last := _previous_log()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(reports_dir))
	if last != "":
		crash_report = reports_dir.path_join("crash_%s.log" % Time.get_datetime_string_from_system().replace(":", "-"))
		DirAccess.copy_absolute(ProjectSettings.globalize_path(last), ProjectSettings.globalize_path(crash_report))
	print("[guard] the last session didn't close cleanly — its log kept as %s" % (crash_report if crash_report != "" else "(no log found)"))
	_tell.call_deferred("the game closed unexpectedly last time — its log is saved (crash_reports) for Iris to look at")

## a watchdog hang_*.txt written at/after `t` (unix s) = that session froze and never came back (a stall_ came back)
func hang_since(t: int) -> bool:
	var d := DirAccess.open(hang_dir)
	if d == null: return false
	for fn in d.get_files():
		if fn.begins_with("hang_") and FileAccess.get_modified_time(hang_dir.path_join(fn)) >= t: return true
	return false

## the newest rotated log (godot<date>.log) = the previous session's (this session writes godot.log)
func _previous_log() -> String:
	var dir := logs_dir
	var best := ""
	var d := DirAccess.open(dir)
	if d == null: return ""
	for fn in d.get_files():
		if fn.begins_with("godot") and fn.ends_with(".log") and fn != "godot.log" and fn > best.get_file(): best = dir.path_join(fn)
	return best

func _net() -> Node:                      # (the autoload by path: the unit test runs this script without autoloads)
	return get_tree().root.get_node("Net")

var told: Array = []
func _tell(t: String) -> void:
	told.append(t)
	if is_inside_tree(): _net()._notice(t)

func _process(delta: float) -> void:
	if governor == null:
		var ld = _net().world.get("_load") if _net().world else null
		if not is_instance_valid(ld) or ld.state == "done": _start_governor()
	_mem_t += delta
	if _mem_t >= MEM_EVERY_S:
		_mem_t = 0.0; check_memory()

func _start_governor() -> void:
	governor = Node.new(); governor.set_script(load("res://scripts/quality_governor.gd")); governor.name = "QualityGovernor"
	add_child(governor)

## → {vram_mb, ram_avail_mb, over: [..]} (tests call it directly)
func check_memory() -> Dictionary:
	var vram := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	var avail := float(OS.get_memory_info().get("available", -1)) / 1048576.0
	var over: Array = []
	if vram > vram_budget_mb: over.append("video memory %.0f MB > %.0f" % [vram, vram_budget_mb])
	if avail >= 0.0 and avail < RAM_LOW_MB: over.append("free RAM %.0f MB < %.0f" % [avail, RAM_LOW_MB])
	if not over.is_empty():
		print("[guard] MEMORY: ", ", ".join(over))
		if governor and governor.has_method("_down"): governor._down(1.0)
		if not mem_warned:
			mem_warned = true
			_net()._notice("memory is running low — lowering quality to keep the game running")
	return {"vram_mb": snappedf(vram, 0.1), "ram_avail_mb": snappedf(avail, 1.0), "over": over}

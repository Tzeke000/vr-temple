extends SceneTree
## CLIENT GUARD unit suite (client-1031, scripts/client_guard.gd): the crash marker + last-session log capture + memory check.
##   godot --headless --path <project> -s <harness>/unit/client_guard_unit.gd
## Works in user://test_client_guard/ (never the real session.lock / logs).
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

const D := "user://test_client_guard"
func guard() -> Node:
	var g := Node.new(); g.set_script(load("res://scripts/client_guard.gd"))
	g.lock_path = D + "/session.lock"; g.reports_dir = D + "/crash_reports"; g.logs_dir = D + "/logs"
	return g

func wipe() -> void:
	var abs := ProjectSettings.globalize_path(D)
	for sub in ["crash_reports", "logs", ""]:
		var dd := DirAccess.open(abs.path_join(sub))
		if dd: for f in dd.get_files(): dd.remove(f)
	DirAccess.make_dir_recursive_absolute(abs.path_join("logs"))

func _init() -> void:
	wipe()
	var g := guard(); g.start_session()
	t("C1 a first start: no crash flagged, the session marker is written", not g.crashed_last_time and FileAccess.file_exists(D + "/session.lock"))
	g.clean_exit()
	t("C2 a clean quit removes the marker", not FileAccess.file_exists(D + "/session.lock"))
	g.free()
	# a session that died: marker left behind; the engine rotated its log at this start (godot.log → godot<date>.log)
	var f := FileAccess.open(D + "/session.lock", FileAccess.WRITE); f.store_string("123 then\n"); f.close()
	f = FileAccess.open(D + "/logs/godot2026-10-31T20.00.00.log", FileAccess.WRITE); f.store_string("old session\n"); f.close()
	f = FileAccess.open(D + "/logs/godot2026-10-31T21.00.00.log", FileAccess.WRITE); f.store_string("LAST session ... SIGSEGV\n"); f.close()
	f = FileAccess.open(D + "/logs/godot.log", FileAccess.WRITE); f.store_string("this session\n"); f.close()
	g = guard(); g.start_session()
	await process_frame
	var kept: String = FileAccess.get_file_as_string(g.crash_report) if g.crash_report != "" else ""
	t("C3 marker found at start ⇒ the last session crashed: ITS log (the newest rotated one) is kept in crash_reports",
		g.crashed_last_time and kept == "LAST session ... SIGSEGV\n", "%s → %s" % [g.crash_report, kept.strip_edges()])
	t("C4 …the player is told once", g.told.size() == 1 and "closed unexpectedly" in str(g.told[0]), str(g.told))
	t("C5 …and a new marker is written for this session", FileAccess.file_exists(D + "/session.lock"))
	g.clean_exit()
	var m: Dictionary = g.check_memory()
	t("C6 memory check reads video memory + free RAM, nothing over on this box", m.vram_mb >= 0.0 and m.ram_avail_mb > 0.0 and m.over.is_empty(), str(m))
	g.free()
	wipe()
	print("client_guard_unit: %d fail(s)" % fails)
	quit(1 if fails else 0)

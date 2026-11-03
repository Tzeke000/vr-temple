extends SceneTree
## HANG WATCHDOG unit suite (client-watchdog-1102, scripts/hang_watchdog.gd): a main loop that stops ticking gets a hang
## report from the watcher thread (last phase + marks), one that comes back has it renamed a stall; headless = off.
##   godot --headless --path <project> -s <harness>/unit/hang_watchdog_unit.gd
## Works in user://test_hang_watchdog/ (never the real hang_reports).
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

const D := "user://test_hang_watchdog"
func files(prefix: String) -> Array:
	var d := DirAccess.open(D)
	return [] if d == null else Array(d.get_files()).filter(func(f: String): return f.begins_with(prefix))

func wipe() -> void:
	var d := DirAccess.open(D)
	if d: for f in d.get_files(): d.remove(f)

func _init() -> void:
	wipe()
	await process_frame
	var auto := root.get_node_or_null("Watchdog")
	t("W1 the autoload is first and OFF headless (the server, my body)", auto != null and root.get_child(0) == auto and not auto.enabled,
		"first autoload %s" % (root.get_child(0).name if root.get_child_count() else "?"))
	var w := Node.new(); w.set_script(load("res://scripts/hang_watchdog.gd"))
	w.force = true; w.stall_s = 1.0; w.reports_dir = D
	root.add_child(w)
	for i in 3: await process_frame
	w.mark("about to block")
	t("W2 forced on: thread up, the first tick + marks recorded", w.enabled and w._thread != null and w._ticks >= 1, "ticks %d" % w._ticks)
	OS.delay_msec(2600)                               # the main loop "hangs" for 2.6 s (the line is 1 s)
	var hung := files("hang_")
	var body := FileAccess.get_file_as_string(D.path_join(hung[0])) if hung.size() == 1 else ""
	t("W3 a silent main loop ⇒ ONE hang report written by the watcher thread while it was stuck", hung.size() == 1, str(hung))
	t("W4 …naming the last phase reached, the marks and the renderer/pool", "LAST PHASE: about to block" in body and "watchdog up" in body
		and "pool_max_threads" in body and "frames ticked" in body, body.left(300))
	for i in 10: await process_frame
	await create_timer(1.2).timeout                  # the thread looks every 0.5 s
	t("W5 the loop came back ⇒ the report is renamed stall_ (a long stall, not a hang)", files("hang_").is_empty() and files("stall_").size() == 1,
		"hang %s stall %s" % [files("hang_"), files("stall_")])
	var red: String = w._redacted(PackedStringArray(["--join=host:1", "--code=" + "ABC".repeat(3), "--admin=x", "--desktop"]))
	t("W7 the report's command line never carries an invite/admin code", red == "--join=host:1 --code=… --admin=… --desktop", red)
	var t0 := Time.get_ticks_msec()
	root.remove_child(w); w.free()                  # _exit_tree stops + joins the thread (a running thread locks the object)
	t("W6 freeing it stops + joins the thread promptly", Time.get_ticks_msec() - t0 < 1500, "%d ms" % (Time.get_ticks_msec() - t0))
	wipe()
	print("hang_watchdog_unit: %d fail(s)" % fails)
	quit(1 if fails else 0)

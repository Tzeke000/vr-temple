extends SceneTree
## CLIENT LOAD GUARDS, second look (night-1103 bug pass): two holes in client-watchdog-1102 / client-load-1102.
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/client_guard2_unit.gd
##  G1 LoadGate sees the loading cover as soon as it is up — before world.gd sets Net.world (after the sky/temple/crystal
##     steps): until then the gate read "no cover" and a threaded mesh load could start under the compile storm (the 11-02
##     deadlock). G2 …and reads it done once its state is "done".
##  G3 the watchdog keeps the NEWEST reports by time: a name sort dropped every hang_ (a launch that never came back)
##     before any stall_ (a long load), whatever their age. Works in user://test_client_guard2/.
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

const D := "user://test_client_guard2"

func _init() -> void:
	await process_frame
	# G1/G2 — the cover the way world.gd adds it on a player (Net.world still unset)
	var net := root.get_node_or_null("Net")
	var had_world = net.get("world") if net else null
	if net: net.set("world", null)
	var cover := Node3D.new(); cover.set_script(load("res://scripts/client_load.gd"))
	var holder := Node3D.new(); root.add_child(holder)
	holder.add_child(cover)
	await process_frame
	var LG = load("res://scripts/kit/load_gate.gd")
	t("G1 cover up, Net.world not set yet → the gate sees the cover", LG._cover_up(), "state %s, Net.world %s" % [cover.get("state"), net.get("world") if net else "?"])
	cover.set("state", "done")
	t("G2 cover done → not up", not LG._cover_up())
	holder.queue_free()
	if net: net.set("world", had_world)
	# G3 — 6 hang_ + 6 stall_ reports with interleaved times; KEEP = 10 ⇒ after a prune the 9 newest remain
	DirAccess.make_dir_recursive_absolute(D)
	var d := DirAccess.open(D)
	for f in d.get_files(): d.remove(f)
	var made := []
	for i in 12:
		var nm := "%s_2026-11-%02dT00-00-00.txt" % ["hang" if i % 2 == 0 else "stall", i + 1]
		var fa := FileAccess.open(D.path_join(nm), FileAccess.WRITE); fa.store_string("x"); fa.close(); made.append(nm)
	var w := Node.new(); w.set_script(load("res://scripts/hang_watchdog.gd")); w.reports_dir = D
	w._prune()
	var left := Array(DirAccess.open(D).get_files()); left.sort_custom(func(a, b): return a.get_slice("_", 1) < b.get_slice("_", 1))
	var want := made.slice(3)
	t("G3 prune keeps the 9 newest by time (hang_ and stall_ alike)", left == want, "left %s" % [left.map(func(f): return f.left(13))])
	for f in DirAccess.open(D).get_files(): DirAccess.open(D).remove(f)
	w.free()
	print("client_guard2_unit: %d fail" % fails)
	quit(1 if fails else 0)

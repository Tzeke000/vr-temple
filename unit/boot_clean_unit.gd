extends SceneTree
## BOOT LOG CLEAN (night-1103 bug pass): engine errors/warnings every server/client boot printed — noise that hid real ones.
##   godot --headless --path /data/projects/vr_iris/project -s /data/projects/vr_iris/harness/unit/boot_clean_unit.gd
##  C1 a cloth sheet on a headless/server boot (skipped: no sim) enters the tree WITHOUT Jolt's "Failed to set transform …
##     without a physics space" (was ×7 per boot: flag, curtain, banners, swatches) and is still freed before any step
##  C2 the robot arm's claw fingers are re-parented without "owner 'robot_arm' inconsistent" (×3 per boot)
##  C3 XR Tools' 2D-in-3D panel + virtual keyboard instantiate without "Viewport Texture must be set to use it" (×4 per
##     VR client start: an empty ViewportTexture in the template material — the panel assigns its real one at runtime)
##  C4 (bugpass8) Settings.get_value of a key with no default and nothing saved (debug/break_log, read by breaks.gd on every
##     judged hit) returns null WITHOUT ConfigFile's "Couldn't find the given section" error (~1000 lines per MP suite)
##  C5 (bugpass8) Net.self_id() with a DISCONNECTED ENet peer (dropped, before a rejoin) → 0 without "The multiplayer instance
##     isn't currently active" (my body's cable pull asks every tick: 2–4k lines per MP run); a CONNECTING one keeps its id
##  C6 (bootspam-1104) NO contact_monitor ON A PROP: RigidBody3D.contact_monitor connects tree_entered on every body it
##     touches and the release export templates fail the disconnect (godot#95512) → 228 "tree_entered … callable: ''" ERRORs
##     per SERVER boot, ~80 per client (client/boot_clean.sh counts the EXPORT). Impacts.reporting()/touching() replace it:
##     a prop with reports on still has contact_monitor OFF, touching() = what get_colliding_bodies() says on a monitored
##     twin, and no game script sets contact_monitor at all (the editor binary never shows the bug, so the source is checked)
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

class Catch extends Logger:              ## every engine error/warning while installed (Godot 4.5+ OS.add_logger)
	var lines: Array[String] = []
	var mx := Mutex.new()
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		mx.lock(); lines.append(rationale if rationale != "" else code); mx.unlock()
	func _log_message(message: String, error: bool) -> void:
		pass
	func take(pat: String) -> Array[String]:
		mx.lock(); var hit: Array[String] = []
		for l in lines: if pat in l: hit.append(l)
		lines.clear(); mx.unlock(); return hit

func _init() -> void:
	await process_frame
	var c := Catch.new(); OS.add_logger(c)
	var stage := Node3D.new(); root.add_child(stage)
	await process_frame
	# C1 — the sheet the way force_fields.gd builds its flag (position before add_child)
	var C = load("res://scripts/cloth.gd")
	var sw := SoftBody3D.new(); sw.set_script(C); sw.name = "Swatch_test"
	sw.cloth_size = Vector2(0.36, 0.55); sw.cells = Vector2i(3, 5); sw.position = Vector3(1, 2, 3)
	var skipped: bool = C.skip()
	stage.add_child(sw)
	await physics_frame
	await physics_frame
	var e1 := c.take("without a physics space")
	t("C1 skipped cloth: no 'without a physics space' error, freed", skipped and e1.is_empty() and not is_instance_valid(sw),
		"skip=%s errors=%d freed=%s" % [skipped, e1.size(), not is_instance_valid(sw)])
	# C2 — the robot arm
	var arm := Node3D.new(); arm.set_script(load("res://scripts/robot_arm.gd")); arm.name = "robot_arm"
	stage.add_child(arm)
	await process_frame
	var e2 := c.take("inconsistent")
	t("C2 robot arm fingers: no 'owner inconsistent' warning", e2.is_empty(), "%d: %s" % [e2.size(), e2.slice(0, 1)])
	arm.queue_free()
	# C3 — XR Tools panels
	for path in ["res://addons/godot-xr-tools/objects/viewport_2d_in_3d.tscn", "res://addons/godot-xr-tools/objects/virtual_keyboard.tscn"]:
		var n: Node = (load(path) as PackedScene).instantiate()
		stage.add_child(n)
		await process_frame
		var e3 := c.take("Viewport Texture must be set")
		var mat = (n.get_node("Screen") as MeshInstance3D).get_surface_override_material(0)
		var tex_ok: bool = mat != null and mat.albedo_texture is ViewportTexture
		t("C3 %s: no 'Viewport Texture must be set', screen shows its viewport" % path.get_file(), e3.is_empty() and tex_ok,
			"%d errors, screen texture set: %s" % [e3.size(), tex_ok])
		n.queue_free()
	await process_frame
	# C4
	var st := root.get_node_or_null("Settings")
	var v = st.get_value("debug", "break_log") if st else "no Settings autoload"
	var e4 := c.take("Couldn't find the given section")
	t("C4 Settings: an unset key without a default → null, no ConfigFile error", st != null and v == null and e4.is_empty(), "value %s, %d errors" % [v, e4.size()])
	# C5
	var net := root.get_node_or_null("Net")
	var cl := ENetMultiplayerPeer.new(); cl.create_client("127.0.0.1", 7899)
	var old_peer := net.multiplayer.multiplayer_peer
	net.multiplayer.multiplayer_peer = cl
	var id_conn: int = net.self_id()
	cl.close()
	var ids := []
	for i in 5: ids.append(net.self_id())
	var e5 := c.take("isn't currently active")
	t("C5 Net.self_id(): connecting keeps its id; disconnected → 0, no 'multiplayer instance isn't currently active'",
		id_conn > 1 and ids.all(func(x): return x == 0) and e5.is_empty(),
		"connecting id %d · disconnected status %d ids %s errors %d" % [id_conn, cl.get_connection_status(), ids, e5.size()])
	net.multiplayer.multiplayer_peer = old_peer; cl.close()
	# C6
	var imp := root.get_node_or_null("Impacts")
	var pr := root.get_node_or_null("Props")             # C2's arm registered its parts and was freed (test only: the game's arm
	if pr: for id in pr._props.keys(): if not is_instance_valid(pr._props[id]): pr.unregister(id)   # never goes) — Props'
	                                                     # out-of-bounds sweep would trip on them while C6 waits on physics
	if imp == null or not imp.has_method("touching") or not imp.has_method("set_reporting"):
		t("C6 props report contacts WITHOUT contact_monitor", false, "Impacts has no reporting()/touching() — props still use contact_monitor")
	else:
		var floor_b := StaticBody3D.new(); var fcs := CollisionShape3D.new(); var fb := BoxShape3D.new(); fb.size = Vector3(4, 0.2, 4)
		fcs.shape = fb; floor_b.add_child(fcs); floor_b.position = Vector3(0, -0.1, 50); stage.add_child(floor_b)
		var mk := func(x: float, monitored: bool) -> RigidBody3D:
			var b := RigidBody3D.new(); var cs6 := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(0.2, 0.2, 0.2)
			cs6.shape = bs; b.add_child(cs6); b.position = Vector3(x, 0.3, 50); b.max_contacts_reported = 8; b.contact_monitor = monitored
			stage.add_child(b); return b
		var mine: RigidBody3D = mk.call(-0.5, false); var twin: RigidBody3D = mk.call(0.5, true)
		if imp: imp.set_reporting(mine, true)
		for i in 90: await physics_frame
		var got: Array = imp.touching(mine) if imp else []
		var ref: Array = twin.get_colliding_bodies()
		var src_hits := []
		for d in ["res://scripts"]:
			for fn in DirAccess.get_files_at(d):
				if not fn.ends_with(".gd"): continue
				var ln := 0
				for line in FileAccess.get_file_as_string(d + "/" + fn).split("\n"):
					ln += 1
					var code := line.split("#")[0]
					if "contact_monitor" in code and "=" in code.split("contact_monitor")[1].substr(0, 3): src_hits.append("%s:%d" % [fn, ln])
		t("C6 props report contacts WITHOUT contact_monitor: reporting on, monitor off, touching() = get_colliding_bodies(), no script sets it",
			imp != null and imp.reporting(mine) and not mine.contact_monitor and got == [floor_b] and ref == [floor_b] and src_hits.is_empty(),
			"reporting %s monitor %s touching %s vs %s · scripts setting contact_monitor: %s" % [imp.reporting(mine) if imp else "no Impacts",
			mine.contact_monitor, got, ref, src_hits])
		imp.set_reporting(mine, false)
		t("C6b reporting off → the flag clears", not imp.reporting(mine) and not mine.has_meta(&"_reports"))
		floor_b.queue_free(); mine.queue_free(); twin.queue_free()
	OS.remove_logger(c)
	print("boot_clean_unit: %d fail" % fails)
	quit(1 if fails else 0)

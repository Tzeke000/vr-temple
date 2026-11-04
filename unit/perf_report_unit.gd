extends SceneTree
## OPT-IN PERFORMANCE REPORTS unit suite (perf-1104, scripts/perf_report.gd + client_guard last_session + the Settings toggle).
##   godot --headless --path <project> -s <harness>/unit/perf_report_unit.gd
## Works in user://test_perf_report/ (never the real settings / reports).
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

const D := "user://test_perf_report"
const PR := preload("res://scripts/perf_report.gd")
## what must NEVER be a key of a report (names, addresses, paths, serials, keys)
const FORBIDDEN := ["name", "username", "user", "player", "nick", "ip", "address", "host", "port", "path", "file", "dir",
	"serial", "uuid", "mac", "key", "invite", "join_code", "code", "admin_code", "email", "cpu", "hostname"]

func wipe() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(D + "/hang_reports"))
	for sub in ["", "/hang_reports"]:
		var d := DirAccess.open(D + sub)
		if d: for f in d.get_files(): d.remove(f)

## a stand-in for the Net autoload (the parent the reporter reads): a joined player, a world with no loading cover
const FAKE_NET := """extends Node
var is_server := false
var _accepted := true
var world: Node
var names := {}
var _peer_key := {}
func arg(_n: String) -> String: return ""
func _rate_ok(_id: int, _k: String) -> bool: return true
"""

func _init() -> void:
	wipe()
	await process_frame
	var S = root.get_node("/root/Settings")
	S.save_path = D + "/settings.cfg"; S.calib_path = D + "/calib.cfg"
	consent_default_tests()
	await client_tests(S)
	whitelist_tests()
	server_tests()
	await guard_tests()
	await settings_menu_tests(S)
	wipe()
	print("perf_report_unit: %d fail(s)" % fails)
	quit(1 if fails else 0)

func consent_default_tests() -> void:
	t("P1 the default is NO (Settings DEFAULTS privacy/perf_reports = false)", root.get_node("/root/Settings").DEFAULTS["privacy"]["perf_reports"] == false)
	for cfg in ["", "[profile]\n\nname=\"Old\"\n"]:      # a fresh install / an install from before this setting
		if cfg != "":
			var f := FileAccess.open(D + "/p1.cfg", FileAccess.WRITE); f.store_string(cfg); f.close()
		var s := Node.new(); s.set_script(load("res://scripts/settings_manager.gd"))
		s.save_path = D + "/p1.cfg"; s.calib_path = D + "/p1calib.cfg"; s.renderer_override_path = D + "/p1ro.cfg"
		root.add_child(s)
		t("P1%s %s: sharing is off" % ["b" if cfg == "" else "c", "fresh install" if cfg == "" else "an older install"], bool(s.get_value("privacy", "perf_reports")) == false)
		s.free()

func client_tests(S) -> void:
	OS.set_environment("IRIS_PERF_BOT", "1")         # (headless: the reporter only measures when told to)
	S.set_value("profile", "name", "Tess Unit"); S.set_value("net", "join_code", "UNITKY-" + "ABCDEF-" + "GHJKLM")
	S.set_value("net", "address", "203.0.113.7")
	S.set_value("privacy", "perf_reports", false)
	var gs := GDScript.new(); gs.source_code = FAKE_NET; gs.reload()
	var net := Node.new(); net.set_script(gs); net.name = "FakeNet"
	net.world = Node3D.new(); net.add_child(net.world)
	var pr := Node.new(); pr.set_script(PR); net.add_child(pr)
	var got: Array = []
	pr.send_fn = func(b: PackedByteArray): got.append(b)
	root.add_child(net)
	pr.sample_s = 0.3
	await create_timer(0.8).timeout
	t("P2 sharing OFF: nothing is sent after the window (no bytes, not marked sent)", got.is_empty() and not pr.sent, str(got.size()))
	var n_ft: int = pr._ft.size()
	await create_timer(0.3).timeout
	t("P2b past the window nothing more is recorded (the frame list never grows for a player who said no)", pr._ft.size() == n_ft and n_ft > 0, "%d → %d" % [n_ft, pr._ft.size()])
	S.set_value("privacy", "perf_reports", true)
	await create_timer(0.3).timeout
	t("P3 turned ON later in the session: ONE report goes then", got.size() == 1 and pr.sent, str(got.size()))
	await create_timer(0.4).timeout
	t("P3b …and only one (never again this session)", got.size() == 1)
	var rep = JSON.parse_string(got[0].get_string_from_utf8()) if got.size() > 0 else {}
	var keys: Array = rep.keys() if rep is Dictionary else []
	var extra := keys.filter(func(k): return not PR.KEYS.has(k))
	t("P4 every key of the sent report is on the WHITELIST", not keys.is_empty() and extra.is_empty(), "extra: %s" % [extra])
	var bad := keys.filter(func(k): return str(k).to_lower() in FORBIDDEN)
	t("P4b no forbidden key (name/user/ip/address/path/serial/key/invite/…)", bad.is_empty(), str(bad))
	for k in ["v", "app", "gpu", "cpu_threads", "ram_gb", "os", "renderer", "preset", "quality_level", "fps_avg", "fps_p1", "first_frame_s", "world_ready_s", "headset", "last_session"]:
		if not k in keys: t("P4c report has '%s'" % k, false)
	var txt: String = got[0].get_string_from_utf8() if got.size() > 0 else ""
	t("P4d no value carries the player's name, invite key, server address, a path or an IP", not "Tess" in txt and not "UNITKY" in txt and not "203.0.113" in txt
		and not "/" in txt and not "\\\\" in txt and not "user:" in txt and RegEx.create_from_string("\\d+\\.\\d+\\.\\d+\\.\\d+").search(txt) == null, txt.left(200))
	t("P4e small (≤ MAX_BYTES) and measured: fps > 0 over the window", got.size() > 0 and got[0].size() <= PR.MAX_BYTES and float(rep.get("fps_avg", 0)) > 0.0
		and float(rep.get("sample_s", 0)) >= 0.25, "%d bytes, fps %s over %s s" % [got[0].size() if got.size() else 0, rep.get("fps_avg"), rep.get("sample_s")])
	net.queue_free()
	# not online yet when the window ends ⇒ waits for the welcome
	var net2 := Node.new(); net2.set_script(gs); net2._accepted = false
	net2.world = Node3D.new(); net2.add_child(net2.world)
	var pr2 := Node.new(); pr2.set_script(PR); net2.add_child(pr2); pr2.sample_s = 0.2
	var got2: Array = []; pr2.send_fn = func(b): got2.append(b)
	root.add_child(net2)
	await create_timer(0.5).timeout
	var before := got2.size()
	net2._accepted = true
	await create_timer(0.2).timeout
	t("P5 offline at the window's end: held until online, then sent", before == 0 and got2.size() == 1, "%d → %d" % [before, got2.size()])
	net2.queue_free()
	# the LAST session crashed: the window shrinks to CRASH_SAMPLE_S (a PC that dies inside 2 min still reports) + says so
	var gg := GDScript.new(); gg.source_code = "extends Node\nvar last_session := \"crash\"\nvar governor = null\n"; gg.reload()
	var net4 := Node.new(); net4.set_script(gs)
	net4.world = Node3D.new(); net4.add_child(net4.world)
	var cg := Node.new(); cg.set_script(gg); cg.name = "ClientGuard"; net4.world.add_child(cg)
	var pr4 := Node.new(); pr4.set_script(PR); net4.add_child(pr4)
	var got4: Array = []; pr4.send_fn = func(b): got4.append(b)
	S.set_value("privacy", "perf_reports", true)
	root.add_child(net4)
	await process_frame; await process_frame
	var shrunk: float = pr4.sample_s
	pr4.sample_s = 0.2
	await create_timer(0.5).timeout
	var r4 = JSON.parse_string(got4[0].get_string_from_utf8()) if got4.size() else {}
	t("P6 after a crash the report goes early (window %.0f s → %.0f s) and says last_session crash" % [PR.SAMPLE_S, PR.CRASH_SAMPLE_S],
		shrunk == PR.CRASH_SAMPLE_S and got4.size() == 1 and r4.get("last_session") == "crash", "window %s, %s" % [shrunk, r4.get("last_session")])
	net4.queue_free()
	S.set_value("privacy", "perf_reports", false)
	# the server / a plain bot never measure or send
	var net3 := Node.new(); net3.set_script(gs); net3.is_server = true
	net3.world = Node3D.new(); net3.add_child(net3.world)
	var pr3 := Node.new(); pr3.set_script(PR); net3.add_child(pr3); pr3.sample_s = 0.2
	var got3: Array = []; pr3.send_fn = func(b): got3.append(b)
	root.add_child(net3)
	OS.set_environment("IRIS_PERF_BOT", "")
	await create_timer(0.5).timeout
	t("P5b the server never sends one", got3.is_empty() and not pr3.collects())
	net3.queue_free()
	S.set_value("privacy", "perf_reports", false)
	await process_frame

func whitelist_tests() -> void:
	var sl := "/"; var bs := "\\"
	var hostile := {"v": 1, "name": "Zeke", "username": "tess", "ip": "198.51.100.3", "invite": "KEY", "path": "C:" + bs + "Users" + bs + "bob",
		"gpu": "RTX 3060 " + sl + "home" + sl + "bob C:" + bs + "x 198.51.100.21", "fps_avg": 1e9, "fps_p1": "60", "headset": "yes",
		"cpu_threads": -5, "last_session": "pwned", "mode": "hacker", "os": "Windows 10.0.22631"}
	var c := PR.build(hostile)
	var extra := c.keys().filter(func(k): return not PR.KEYS.has(k))
	t("W1 build(): unknown keys dropped (name, username, ip, invite, path)", extra.is_empty() and not c.has("name") and not c.has("ip"), str(c.keys()))
	t("W2 strings scrubbed: no path separators, no ':', no IPv4", not sl in str(c.gpu) and not bs in str(c.gpu) and not ":" in str(c.gpu) and not "198.51" in str(c.gpu), str(c.gpu))
	t("W3 types enforced + numbers clamped (fps 1e9 → 1000, '60' string dropped, headset 'yes' dropped, threads ≥ 0)",
		c.fps_avg == 1000.0 and not c.has("fps_p1") and not c.has("headset") and c.cpu_threads == 0, str(c))
	t("W4 enums: last_session pwned → ok, mode hacker dropped; OS version kept", c.last_session == "ok" and not c.has("mode") and c.os == "Windows 10.0.22631")
	var long := PR.build({"gpu": "x".repeat(500)})
	t("W5 strings capped at %d chars" % PR.MAX_STR, str(long.gpu).length() == PR.MAX_STR)
	var ft := PackedFloat32Array(); for i in 99: ft.append(10.0)
	ft.append(100.0)
	var fs := PR.fps_stats(ft)
	t("W6 fps: avg over the window, 1 %-low = the slowest 1 % frame (99 × 10 ms + 1 × 100 ms → 91.7 / 10)", absf(fs[0] - 91.7) < 0.11 and absf(fs[1] - 10.0) < 0.01, str(fs))

func server_tests() -> void:
	var gs := GDScript.new(); gs.source_code = FAKE_NET; gs.reload()
	var pr := Node.new(); pr.set_script(PR)
	pr.store_path = D + "/perf_reports.jsonl"
	var good := JSON.stringify(PR.build({"v": 1, "gpu": "NVIDIA GeForce RTX 3060", "preset": "high", "fps_avg": 88.5, "fps_p1": 61.0, "world_ready_s": 14.2, "last_session": "ok"})).to_utf8_buffer()
	t("S1 a good report is stored", pr.take(11, "k1", good, "2026-11-04") == "stored")
	t("S2 a second from the SAME connection is refused (one per client per session)", pr.take(11, "k1", good, "2026-11-04").begins_with("refused: already"))
	var big := PackedByteArray(); big.resize(PR.MAX_BYTES + 1); big.fill(32)
	t("S3 over the size cap (%d bytes) refused before parsing" % PR.MAX_BYTES, pr.take(12, "k2", big, "2026-11-04").begins_with("refused: too big"))
	t("S4 garbage / not a report refused", pr.take(13, "k3", "[1,2]".to_utf8_buffer(), "2026-11-04").begins_with("refused: not") and pr.take(14, "k3", "{}".to_utf8_buffer(), "2026-11-04").begins_with("refused: not"))
	pr.take(21, "kk", good, "2026-11-04"); pr.take(22, "kk", good, "2026-11-04"); pr.take(23, "kk", good, "2026-11-04")
	t("S5 the same invite reconnecting: at most %d per server run" % PR.MAX_PER_KEY, pr.take(24, "kk", good, "2026-11-04").begins_with("refused: 3"))
	pr._day_count = PR.MAX_PER_DAY
	t("S6 the daily cap (%d) holds; a new day resets it" % PR.MAX_PER_DAY, pr.take(31, "k31", good, "2026-11-04").begins_with("refused: 500") and pr.take(32, "k32", good, "2026-11-05") == "stored")
	var hostile := JSON.stringify({"v": 1, "name": "Zeke", "ip": "203.0.113.9", "gpu": "x " + "/" + "etc" + "/" + "passwd"}).to_utf8_buffer()
	pr.take(41, "k41", hostile, "2026-11-05")
	var lines := FileAccess.get_file_as_string(D + "/perf_reports.jsonl").strip_edges().split("\n")
	var ok := lines.size() == 6
	for l in lines:
		var d = JSON.parse_string(l)
		if not d is Dictionary: ok = false; continue
		for k in d: if not (PR.KEYS.has(k) or k in PR.SERVER_KEYS): ok = false
		if "Zeke" in l or "203.0.113.9" in l or "/" in l: ok = false
	t("S7 the JSONL: one line per stored report, only whitelisted keys + the day (a modded client's extras never land)", ok, "%d lines; last %s" % [lines.size(), lines[-1]])
	t("S7b no peer id / invite key in the file", not "k41" in FileAccess.get_file_as_string(D + "/perf_reports.jsonl") and not "\"kk\"" in FileAccess.get_file_as_string(D + "/perf_reports.jsonl"))
	# rotation: past max_bytes the file moves to .1.jsonl (one old kept), the new one starts small
	for i in 30: PR.append(D + "/rot.jsonl", "x".repeat(90), 1000)
	var main_sz := FileAccess.get_file_as_string(D + "/rot.jsonl").length(); var old_sz := FileAccess.get_file_as_string(D + "/rot.1.jsonl").length()
	t("S8 rotated: the file stays ≤ the cap, one older file kept (≤ the cap too)", main_sz <= 1000 and old_sz > 0 and old_sz <= 1000, "%d + %d" % [main_sz, old_sz])
	pr.free()
	# the RPC end: only a WELCOMED peer, only on the server
	var net := Node.new(); net.set_script(gs); net.is_server = true
	var pr2 := Node.new(); pr2.set_script(PR); pr2.store_path = D + "/rpc.jsonl"; net.add_child(pr2)
	root.add_child(net)
	pr2.report_up(good)          # sender id 0 (no peer) = not in names
	t("S9 report_up from a peer that wasn't welcomed: ignored (nothing stored)", not FileAccess.file_exists(D + "/rpc.jsonl") and pr2.log_lines.is_empty())
	net.free()
	var src := FileAccess.get_file_as_string("res://scripts/perf_report.gd")
	t("S10 the server prints the peer id only — never a name or key", "print(\"[perf] report from peer %d: %s\" % [id, r])" in src and not "names[id]" in src)

func guard_tests() -> void:
	var mk := func() -> Node:
		var g := Node.new(); g.set_script(load("res://scripts/client_guard.gd"))
		g.lock_path = D + "/session.lock"; g.reports_dir = D + "/crash_reports"; g.logs_dir = D + "/logs"; g.hang_dir = D + "/hang_reports"
		return g
	var g: Node = mk.call(); g.start_session()
	t("G1 a clean start: last_session ok", g.last_session == "ok")
	g.free()                                    # (freeing it is a clean exit: the lock goes)
	var dead := func():                         # a session that died: its lock stays behind
		var lf := FileAccess.open(D + "/session.lock", FileAccess.WRITE); lf.store_string("1 then\n"); lf.close()
	dead.call()
	var g2: Node = mk.call(); g2.start_session()
	t("G2 lock left, no hang report: last_session crash", g2.last_session == "crash")
	g2.free()
	dead.call()
	OS.delay_msec(1100)                         # (file times are whole seconds: the hang report is NEWER than the lock)
	var f := FileAccess.open(D + "/hang_reports/hang_2026-11-04T10-00-00.txt", FileAccess.WRITE); f.store_string("hang\n"); f.close()
	var g3: Node = mk.call(); g3.start_session()
	t("G3 lock left + a watchdog hang_ report from that session: last_session hang", g3.last_session == "hang")
	g3.clean_exit(); g3.free()
	var g4: Node = mk.call(); g4.start_session()
	t("G4 an old hang report doesn't mark a clean session", g4.last_session == "ok")
	g4.clean_exit(); g4.free()
	await process_frame

func settings_menu_tests(S) -> void:
	S.set_value("privacy", "perf_reports", false)
	var menu: Control = load("res://scenes/settings_menu.tscn").instantiate()
	menu.size = Vector2(600, 428); root.add_child(menu)
	await process_frame
	var ck := menu.find_child("ck_privacy_perf_reports", true, false) as CheckBox
	var what := menu.find_child("PerfWhat", true, false) as Label
	t("M1 Settings ▸ Online has the toggle (off) + the line on exactly what is sent", ck != null and not ck.button_pressed and what != null and what.text == PR.WHAT)
	if ck: ck.button_pressed = true
	t("M2 ticking it turns sharing on; unticking turns it off", bool(S.get_value("privacy", "perf_reports")) and _untick(ck, S))
	menu.queue_free(); await process_frame

func _untick(ck: CheckBox, S) -> bool:
	ck.button_pressed = false
	return not bool(S.get_value("privacy", "perf_reports"))

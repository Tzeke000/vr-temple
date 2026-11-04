extends SceneTree
## THE VERSION, one source of truth (bugpass-1104; 11-04 the build that said 26.11.3 went out tagged v26.11.4, the next had
## to be v26.11.4.2).   godot --headless --path <project> -s <harness>/unit/version_unit.gd
##  V1 build_info.gd parse: "26.11.4.3\n" → itself; date-only / junk / empty → "dev"
##  V2 an unstamped checkout says "dev" (label "VR Iris (dev build)"); V3 a stamped res://build_version.txt is THE version, and
##     the Settings panel's title row + the F9 panel show it
##  V4 version.py next: after tags v26.11.3 v26.11.4 v26.11.4.2 → 26.11.4.3 (a date-only tag counts as build 1); a new day → .1
##  V5 stamp writes PROJECT/build_version.txt + the record; a SECOND stamp the same day → .4 (no two exports share a number,
##     even untagged); V6 check refuses a tag that exists (v26.11.4.2) + malformed (26.11.4) and accepts a free one
##  V7 the installer's pck_version.gd reads the version back OUT of a .pck (PCKPacker) in an empty project; a pck without it → ""
##  V8 build_installer.sh refuses an unstamped build, a pck/version.txt mismatch, and a version that's already a tag
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

const BI := preload("res://scripts/build_info.gd")
var H: String
var tmp: String

func py(args: Array, env: Array = []) -> Array:
	var out := []
	var rc := OS.execute("env", env + ["python3", "-I", H.path_join("installer/version.py")] + args, out, true)
	return [rc, "".join(out).strip_edges()]

func _init() -> void:
	await process_frame
	H = (get_script() as Script).resource_path.get_base_dir().get_base_dir()
	tmp = OS.get_cache_dir().path_join("version_unit_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(tmp)
	# V1
	var cases := {"26.11.4.3\n": "26.11.4.3", " 26.1.9.12 ": "26.1.9.12", "26.11.4": "dev", "": "dev", "v26.11.4.3": "dev", "26.11.4.3.1": "dev", "hello": "dev"}
	var bad := []
	for k in cases: if BI.parse(k) != cases[k]: bad.append("%s→%s" % [k.c_escape(), BI.parse(k)])
	t("V1 parse: a 4-part version is kept, anything else is \"dev\"", bad.is_empty(), str(bad))
	# V2 / V3 — the project's res://build_version.txt (git-ignored); whatever was there is put back
	var vf := ProjectSettings.globalize_path(BI.PATH)
	var had: Variant = FileAccess.get_file_as_string(BI.PATH) if FileAccess.file_exists(BI.PATH) else null
	if had != null: DirAccess.remove_absolute(vf)
	BI._v = ""
	t("V2 unstamped checkout → \"dev\" / \"VR Iris (dev build)\"", BI.version() == "dev" and BI.label() == "VR Iris (dev build)", BI.label())
	var f := FileAccess.open(BI.PATH, FileAccess.WRITE); f.store_string("26.11.4.7\n"); f.close()
	BI._v = ""
	var menu: Control = load("res://scripts/settings_menu.gd").new()
	root.add_child(menu)
	await process_frame
	var lab := menu.find_child("Version", true, false) as Label
	var row := menu.find_child("TitleRow", true, false)
	var dbg = load("res://scripts/client_debug.gd").new()
	var lines: PackedStringArray = dbg.status_lines(false) if dbg.has_method("status_lines") else PackedStringArray()
	t("V3 stamped → THE version: label %s, Settings title row %s, F9 panel line 1 %s" % [BI.label(), lab.text if lab else "missing", lines[0].left(30) if lines.size() else "?"],
		BI.version() == "26.11.4.7" and lab != null and lab.text == "VR Iris v26.11.4.7" and row != null and lab.get_parent() == row and lines.size() > 0 and lines[0].begins_with("VR Iris v26.11.4.7"))
	menu.queue_free(); dbg.free()
	DirAccess.remove_absolute(vf)
	if had != null:
		f = FileAccess.open(BI.PATH, FileAccess.WRITE); f.store_string(had); f.close()
	BI._v = ""
	# V4–V6 version.py with fake tags + a throwaway record
	var rec := tmp.path_join("record.txt")
	var env := ["VR_VERSION_TAGS=v26.11.3 v26.11.4 v26.11.4.2", "VR_VERSION_RECORD=" + rec]
	var r := py(["next", "--date", "2026-11-04"], env)
	var r2 := py(["next", "--date", "2026-11-05"], env)
	t("V4 next after v26.11.3 v26.11.4 v26.11.4.2 → %s; next day → %s" % [r[1], r2[1]], r[0] == 0 and r[1] == "26.11.4.3" and r2[1] == "26.11.5.1")
	var s1 := py(["stamp", tmp, "--date", "2026-11-04"], env)
	var onfile := FileAccess.get_file_as_string(tmp.path_join("build_version.txt")).strip_edges()
	var s2 := py(["stamp", tmp, "--date", "2026-11-04"], env)
	var onfile2 := FileAccess.get_file_as_string(tmp.path_join("build_version.txt")).strip_edges()
	t("V5 stamp → %s (file %s), stamp again → %s (file %s), both in the record" % [s1[1], onfile, s2[1], onfile2],
		s1[1] == "26.11.4.3" and onfile == s1[1] and s2[1] == "26.11.4.4" and onfile2 == s2[1] and FileAccess.get_file_as_string(rec).count("\n") == 2)
	var c1 := py(["check", "26.11.4.2"], env); var c2 := py(["check", "26.11.4"], env); var c3 := py(["check", "26.11.4.9"], env)
	t("V6 check: v26.11.4.2 exists → refused (rc %d), 26.11.4 malformed → refused (rc %d), 26.11.4.9 → ok (rc %d)" % [c1[0], c2[0], c3[0]], c1[0] == 1 and c2[0] == 1 and c3[0] == 0)
	# V7 the version back out of a pck
	var src := tmp.path_join("bv.txt"); f = FileAccess.open(src, FileAccess.WRITE); f.store_string("26.11.4.3\n"); f.close()
	var pk := PCKPacker.new(); pk.pck_start(tmp.path_join("a.pck")); pk.add_file("res://build_version.txt", src); pk.flush()
	pk = PCKPacker.new(); pk.pck_start(tmp.path_join("b.pck")); pk.add_file("res://other.txt", src); pk.flush()
	var ep := tmp.path_join("ep"); DirAccess.make_dir_recursive_absolute(ep)
	f = FileAccess.open(ep.path_join("project.godot"), FileAccess.WRITE); f.store_string("config_version=5\n"); f.close()
	var got := []
	for p in ["a.pck", "b.pck"]:
		var o := []
		OS.execute(OS.get_executable_path(), ["--headless", "--path", ep, "-s", H.path_join("installer/pck_version.gd"), "--", tmp.path_join(p)], o, true)
		var line := ""
		for l in "".join(o).split("\n"): if l.begins_with("PCKVERSION"): line = l.trim_prefix("PCKVERSION").strip_edges()
		got.append(line)
	t("V7 pck_version.gd: stamped pck → %s, unstamped → %s" % [got[0], got[1].c_escape()], got[0] == "26.11.4.3" and got[1] == "")
	# V8 build_installer.sh's gate (stops before makensis): a fake build dir with the stamped pck
	var bd := tmp.path_join("build"); DirAccess.make_dir_recursive_absolute(bd)
	for n in ["VRIris.exe", "x.dll"]:
		f = FileAccess.open(bd.path_join(n), FileAccess.WRITE); f.store_string("x"); f.close()
	var bi := func(pck: String, vtxt: String, tagsenv: String) -> Array:
		DirAccess.copy_absolute(tmp.path_join(pck), bd.path_join("VRIris.pck"))
		if vtxt == "": DirAccess.remove_absolute(bd.path_join("version.txt"))
		else:
			var ff := FileAccess.open(bd.path_join("version.txt"), FileAccess.WRITE); ff.store_string(vtxt + "\n"); ff.close()
		var o := []
		var rc := OS.execute("env", ["VR_VERSION_TAGS=" + tagsenv, "INSTALLER_OUT=" + tmp.path_join("out"), "INSTALLER_JOIN=", "GODOT=" + OS.get_executable_path(),
			"bash", H.path_join("installer/build_installer.sh"), bd], o, true)
		return [rc, "".join(o)]
	var b1: Array = bi.call("b.pck", "", "v26.11.4")
	var b2: Array = bi.call("a.pck", "26.11.4.2", "v26.11.4")
	var b3: Array = bi.call("a.pck", "26.11.4.3", "v26.11.4 v26.11.4.3")
	t("V8 build_installer refuses: unstamped pck (rc %d), version.txt ≠ pck (rc %d), already a tag (rc %d)" % [b1[0], b2[0], b3[0]],
		b1[0] != 0 and "carries no version" in b1[1] and b2[0] != 0 and "≠ the version inside" in b2[1] and b3[0] != 0 and "already a release tag" in b3[1],
		"" if fails else "")
	if b1[0] == 0 or b2[0] == 0 or b3[0] == 0: print(b1[1].right(300), b2[1].right(300), b3[1].right(300))
	OS.execute("rm", ["-rf", tmp])
	print("version_unit: %d fail" % fails)
	quit(1 if fails else 0)

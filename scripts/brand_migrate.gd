extends RefCounted
## THE RENAME'S USER-DATA MOVE (lumen-rename-1107): the game was "VR Iris" until 11-07, so everything it kept lives in
## …/godot/app_userdata/VR Iris — on the temple server that is the DTLS PRIVATE KEY (must match the cert in the pck),
## server.cfg and the invites; on Iris's bot and on players' PCs it's settings, avatars, calibration, social lists.
## Renamed, user:// is …/app_userdata/LUMEN. run() copies the old folder in ONCE, the first time a LUMEN build starts:
##   * COPY, never move (the old folder stays — an old build still works, and a bad copy can be redone by deleting the marker)
##   * never OVERWRITES a file LUMEN already has (a fresh LUMEN key/settings always win)
##   * skips caches + logs (shader_cache, vulkan, logs, hang_reports — rebuilt by themselves)
##   * marker user://.migrated_from_vr_iris (what was copied, when) ⇒ never again. No old folder ⇒ the marker says so.
## Called from the FIRST autoload (hang_watchdog.gd _init), so it runs before Settings / Net read anything.
## IRIS_NO_MIGRATE=1 skips it (tests that want a pristine user dir). The updater (research/updater_design_2026-11-06.md §4.6)
## reuses legacy_dir() / run() for its own move to a custom user dir.
const Brand := preload("res://scripts/brand.gd")
const MARKER := "user://.migrated_from_vr_iris"
const SKIP := ["shader_cache", "vulkan", "logs", "hang_reports", ".godot"]

## the old user dir next to the current one (…/app_userdata/VR Iris), "" if the project isn't using the default layout
static func legacy_dir(user_dir: String = "") -> String:
	var u := user_dir if user_dir != "" else OS.get_user_data_dir()
	var parent := u.get_base_dir()
	if u.get_file() == Brand.LEGACY_USERDATA_DIR:
		return ""                                   # (we ARE the old build's dir: nothing to do)
	return parent.path_join(Brand.LEGACY_USERDATA_DIR)

## → {"ran": bool, "copied": int, "skipped_existing": int, "from": path, "why": text}
static func run(user_dir: String = "", force := false) -> Dictionary:
	var u := user_dir if user_dir != "" else OS.get_user_data_dir()
	var marker := u.path_join(MARKER.trim_prefix("user://"))
	var out := {"ran": false, "copied": 0, "skipped_existing": 0, "from": "", "why": ""}
	if OS.get_environment("IRIS_NO_MIGRATE") == "1" and not force:
		out.why = "IRIS_NO_MIGRATE=1"; return out
	if FileAccess.file_exists(marker):
		out.why = "already migrated"; return out
	var old := legacy_dir(u)
	out.from = old
	if old == "" or not DirAccess.dir_exists_absolute(old):
		DirAccess.make_dir_recursive_absolute(u)
		_write_marker(marker, "no %s folder — nothing to copy" % Brand.LEGACY_USERDATA_DIR)
		out.why = "no legacy folder"; return out
	DirAccess.make_dir_recursive_absolute(u)
	var counts := [0, 0]
	_copy_tree(old, u, counts, true)
	out.ran = true; out.copied = counts[0]; out.skipped_existing = counts[1]
	_write_marker(marker, "copied %d file(s) from %s (%d already here, kept)" % [counts[0], old, counts[1]])
	print("[migrate] %s → %s: copied %d file(s), kept %d existing (lumen-rename-1107)" % [old, u, counts[0], counts[1]])
	return out

static func _copy_tree(src: String, dst: String, counts: Array, top: bool) -> void:
	var d := DirAccess.open(src)
	if d == null:
		return
	d.include_hidden = true
	for f in d.get_files():
		var to := dst.path_join(f)
		if FileAccess.file_exists(to):
			counts[1] += 1
			continue
		if DirAccess.copy_absolute(src.path_join(f), to) == OK:
			counts[0] += 1
			# (the DTLS key, invites, server.cfg: keep them owner-only like the originals)
			if OS.get_name() != "Windows" and (f.ends_with(".key") or f == "server.cfg" or f == "invite.txt"):
				FileAccess.set_unix_permissions(to, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)
	for sub in d.get_directories():
		if top and sub in SKIP:
			continue
		DirAccess.make_dir_recursive_absolute(dst.path_join(sub))
		_copy_tree(src.path_join(sub), dst.path_join(sub), counts, false)

static func _write_marker(path: String, what: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_line("%s  %s" % [Time.get_datetime_string_from_system(), what])

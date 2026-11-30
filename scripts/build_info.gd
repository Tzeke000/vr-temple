extends RefCounted
## THE game's version (bugpass-1104) — ONE source of truth: res://build_version.txt, written by the harness's
## installer/version.py stamp right before an export (YY.M.D.N = the export date + a build counter, e.g. 26.11.4.3) and
## git-ignored. It rides inside the .pck; the installer reads it back out of the .pck and the release tag is "v" + it, so
## the label in Settings, the F9 panel, diagnostics and the log's "[version]" line always name the release a friend has.
## (11-04: a date-only version collided with a hand-picked tag — the build that said 26.11.3 went out as v26.11.4.)
## A checkout that was never stamped (dev runs, tests) says "dev".
const PATH := "res://build_version.txt"
static var _v := ""

static func version() -> String:
	if _v == "":
		_v = parse(FileAccess.get_file_as_string(PATH) if FileAccess.file_exists(PATH) else "")
	return _v

## "26.11.4.3\n" → "26.11.4.3"; anything else → "dev"
static func parse(s: String) -> String:
	var t := s.strip_edges().get_slice("\n", 0).strip_edges()
	var re := RegEx.create_from_string("^\\d{1,2}\\.\\d{1,2}\\.\\d{1,2}\\.\\d{1,4}$")
	return t if re.search(t) else "dev"

## what a player sees: "LUMEN v26.11.4.3" / "LUMEN (dev build)" (the name = scripts/brand.gd NAME)
static func label() -> String:
	var v := version()
	var n: String = preload("res://scripts/brand.gd").NAME
	return n + " (dev build)" if v == "dev" else n + " v" + v

extends SceneTree
## (bugpass-1104) the version INSIDE an exported .pck (res://build_version.txt, installer/version.py stamp) — so the installer
## names the build it actually carries, never a date or a hand-typed number. Run in an EMPTY project (build_installer.sh
## makes one): a project that has its own build_version.txt would answer for a pck without one.
##   godot --headless --path <empty project> -s pck_version.gd -- VRIris.pck   →   "PCKVERSION 26.11.4.3" ("" = not stamped)
func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.is_empty() or not ProjectSettings.load_resource_pack(a[0], true):
		print("PCKVERSION ERROR can't load ", a); quit(1); return
	var f := "res://build_version.txt"
	print("PCKVERSION ", FileAccess.get_file_as_string(f).strip_edges() if FileAccess.file_exists(f) else "")
	quit(0)

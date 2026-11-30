class_name LaunchMode
## Decides desktop vs VR at launch. Order: CLI flag > env var > auto-detect.
##   --desktop / --flat   force mouse+keyboard (Parsec, no headset)
##   --vr                 require the headset (falls back to desktop if OpenXR isn't up)
##   IRIS_MODE=desktop|vr same thing via environment
## Auto-detect = OpenXR initialised (a runtime + headset is present) ⇒ VR, else desktop.

enum { DESKTOP, VR }

static func requested() -> String:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	if args.has("--desktop") or args.has("--flat"):
		return "desktop"
	if args.has("--vr"):
		return "vr"
	var env := OS.get_environment("IRIS_MODE").to_lower()
	if env in ["desktop", "flat", "vr"]:
		return "desktop" if env != "vr" else "vr"
	return "auto"

static func xr_available() -> bool:
	var iface := XRServer.find_interface("OpenXR")
	return iface != null and iface.is_initialized()

## Returns [mode, note]. note is a human-readable reason (shown on the HUD when it matters).
static func pick() -> Array:
	# (xrhost-1126) tests only: the headless XR host stands in for OpenXR (xr_fake_feed.gd). Loaded only here, so no player or
	# server boot ever compiles it; an exported build never takes this branch.
	if OS.get_environment("IRIS_XR_FAKE") == "1" and OS.get_environment("IRIS_XR_PROBE") != "" and not OS.has_feature("template"):
		var tree := Engine.get_main_loop() as SceneTree
		if tree.root.get_node_or_null("XrFakeFeed") == null: tree.root.add_child.call_deferred(load("res://scripts/xr_fake_feed.gd").new())
		return [VR, "VR mode (headless XR host)"]
	var req := requested()
	var xr := xr_available()
	if req == "desktop":
		if xr:
			XRServer.find_interface("OpenXR").uninitialize()   # don't hold the headset in desktop mode
		return [DESKTOP, "desktop mode (forced)"]
	if req == "vr" and not xr:
		return [DESKTOP, "VR was requested but no headset/OpenXR runtime was found — running desktop. " + NO_XR_HELP]
	if xr:
		return [VR, "VR mode (headset detected)" if req == "auto" else "VR mode (forced)"]
	return [DESKTOP, "desktop mode (no headset detected). " + NO_XR_HELP]

## (friends2-1103) the usual first-install miss: the headset's PC app isn't running, or isn't the active OpenXR runtime
## (Windows keeps ONE: HKLM\SOFTWARE\Khronos\OpenXR\1 ActiveRuntime). Godot can't say which, so say what fixes both.
const Brand := preload("res://scripts/brand.gd")   ## (lumen-rename-1107) the game's name — one place
const NO_XR_HELP := "For VR: connect the headset, start its PC app first (Meta Quest Link, SteamVR or Virtual Desktop), make it the OpenXR runtime in that app's settings, then restart " + Brand.NAME + "."

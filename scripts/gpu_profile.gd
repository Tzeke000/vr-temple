class_name GpuProfile
## GPU AUTO-DETECT → GRAPHICS PRESET + RENDERER (client-load-1102, Zeke 11-02: "something that automatically detects the GPU so
## it can see what graphics settings would be best, and the person can change it in menu and settings to their own liking").
## Pure decisions here (unit-tested: harness/unit/gpu_profile_unit.gd); Settings applies them (settings_manager.gd).
##   adapter()      what the renderer is running on: name, vendor, device type, API, driver — + an ESTIMATED VRAM. Godot exposes
##                  no VRAM capacity (RenderingDevice.get_device_total_memory = bytes in use), and asking Windows (reg.exe/wmic)
##                  means spawning a process on a player's PC — so it comes from the model name (the table below), else unknown.
##   recommend()    → "low" | "medium" | "high" | "ultra" from the tier of the model, capped by VRAM and device type.
## Presets only touch knobs that apply live and never the physics rate (vr_hz also sets the physics tick — xr_session.gd):
## render scale, MSAA (index: 0 off, 1 2×, 2 4×, 3 8×) and the mirror. "high" = the defaults the tower's RTX 3060 runs at 90 Hz.
## Sources (research, 11-02): SteamVR's 100 % is the sane start for GTX 1660-class 6 GB cards in demanding titles (BabelTech,
## 1660 Super/3050 VR review); 100–130 % is the good range on 3060-class; drop supersampling before refresh rate (Evetech).
## A 6 GB card's VRAM is also our own floor (client_guard.gd budget) — MSAA 4× + a high mirror cost render-target memory.

const PRESETS := {
	"low": {"render_scale": 0.8, "msaa": 1, "mirror_quality": "low"},
	"medium": {"render_scale": 0.9, "msaa": 1, "mirror_quality": "low"},
	"high": {"render_scale": 1.0, "msaa": 2, "mirror_quality": "medium"},
	"ultra": {"render_scale": 1.2, "msaa": 2, "mirror_quality": "high"},
}
const ORDER := ["low", "medium", "high", "ultra"]
const PRESET_KEYS := ["render_scale", "msaa", "mirror_quality"]
const RENDERERS := ["auto", "vulkan", "d3d12"]          ## d3d12 = Windows only (the 11-02 deadlock never hit it)

## [regex on the lower-cased adapter name, tier (0 low … 3 ultra), VRAM GB of the common model (0 = unknown)] — first match wins,
## so the more specific names come first ("3060 ti" before "3060", "2060 super" before "2060")
const MODELS := [
	# NVIDIA
	["rtx\\s*50[6-9]0", 3, 12], ["rtx\\s*40[89]0", 3, 16], ["rtx\\s*4070", 3, 12], ["rtx\\s*4060\\s*ti", 2, 8], ["rtx\\s*4060", 2, 8],
	["rtx\\s*4050", 1, 6], ["rtx\\s*30[89]0", 3, 10], ["rtx\\s*3070", 2, 8], ["rtx\\s*3060\\s*ti", 2, 8], ["rtx\\s*3060.*laptop", 1, 6], ["rtx\\s*3060", 2, 12],
	["rtx\\s*3050", 1, 8], ["rtx\\s*20[78]0", 2, 8], ["rtx\\s*2060\\s*super", 2, 8], ["rtx\\s*2060", 1, 6],
	["gtx\\s*1080", 1, 8], ["gtx\\s*1070", 1, 8], ["gtx\\s*1660", 1, 6], ["gtx\\s*1650", 0, 4], ["gtx\\s*1060", 0, 6],
	["gtx\\s*10[35]0", 0, 4], ["gtx\\s*9[0-9]0", 0, 4], ["mx\\s*\\d{3}", 0, 2],
	# AMD
	["rx\\s*9070", 3, 16], ["rx\\s*7[89]00", 3, 16], ["rx\\s*7700", 2, 12], ["rx\\s*7600", 2, 8],
	["rx\\s*6[89][05]0", 3, 16], ["rx\\s*67[05]0", 2, 12], ["rx\\s*66[05]0", 2, 8], ["rx\\s*65[05]0|rx\\s*6400", 0, 4],
	["rx\\s*5700", 1, 8], ["rx\\s*5600", 1, 6], ["rx\\s*5500", 0, 4], ["rx\\s*vega", 1, 8], ["rx\\s*5[78]0", 0, 8],
	# Intel
	["arc.*b5[78]0", 2, 12], ["arc.*a7[57]0", 2, 8], ["arc.*a[56][578]0", 1, 8], ["arc.*a3[18]0", 0, 6],
]

## the running adapter (main thread, renderer up)
static func adapter() -> Dictionary:
	var drv := OS.get_video_adapter_driver_info()
	return describe(RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(),
		int(RenderingServer.get_video_adapter_type()), RenderingServer.get_current_rendering_driver_name(),
		RenderingServer.get_video_adapter_api_version(), " ".join(drv))

static func describe(name: String, vendor: String, type: int, api: String, api_version := "", driver := "") -> Dictionary:
	var m := match_model(name)
	return {"name": name, "vendor": vendor, "type": type, "type_name": type_name(type), "api": api, "api_version": api_version,
		"driver": driver, "tier": m[0], "vram_gb": m[1], "known": m[0] >= 0}

static func type_name(t: int) -> String:
	match t:
		RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU: return "integrated"
		RenderingDevice.DEVICE_TYPE_DISCRETE_GPU: return "discrete"
		RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU: return "virtual"
		RenderingDevice.DEVICE_TYPE_CPU: return "cpu (software)"
	return "other"

## → [tier, vram_gb] ([-1, 0] = not in the table)
static func match_model(name: String) -> Array:
	var n := name.to_lower()
	for row in MODELS:
		var rx := RegEx.create_from_string(str(row[0]))
		if rx.search(n): return [int(row[1]), int(row[2])]
	return [-1, 0]

## → [preset, why]
static func recommend(info: Dictionary) -> Array:
	var n := str(info.get("name", "")).to_lower()
	var t := int(info.get("type", -1))
	if t == RenderingDevice.DEVICE_TYPE_CPU or "llvmpipe" in n or "swiftshader" in n or "basic render" in n:
		return ["low", "software renderer"]
	if t == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		return ["low", "integrated GPU"]
	var tier := int(info.get("tier", -1))
	var why := "%s (tier %d)" % [info.get("name", "?"), tier] if tier >= 0 else "unknown model"
	if tier < 0:
		# not in the table: a discrete card we don't know is most likely mid-range or newer than the table — medium is safe
		tier = 1 if t == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU or t == -1 else 0
	var vram := int(info.get("vram_gb", 0))
	if vram > 0 and vram <= 4: tier = mini(tier, 0); why += ", %d GB" % vram
	elif vram > 0 and vram <= 6: tier = mini(tier, 1); why += ", %d GB" % vram
	return [ORDER[clampi(tier, 0, 3)], why]

## the knobs of a preset differ from these values? ("custom" = the player tuned something by hand)
static func matches(preset: String, values: Dictionary) -> bool:
	if not PRESETS.has(preset): return false
	for k in PRESETS[preset]:
		var a = PRESETS[preset][k]; var b = values.get(k)
		if a is float or b is float:
			if b == null or absf(float(a) - float(b)) > 0.001: return false
		elif str(a) != str(b): return false
	return true

## ---------- the renderer (Windows: Vulkan or Direct3D 12) ----------
## The rendering driver is chosen before any script runs, so it lives in a project-settings override file the engine reads at
## start (project.godot application/config/project_settings_override = OVERRIDE_PATH). Only *.windows keys: harmless elsewhere.
## A command-line --rendering-driver still wins.
const OVERRIDE_PATH := "user://renderer_override.cfg"
const AUTO_TAG := "; auto-fallback"

## the override file's text for a driver ("" = no file: the project default, Vulkan). `auto_note` marks an automatic fallback.
static func override_text(driver: String, auto_note := "") -> String:
	if driver != "d3d12" and driver != "vulkan": return ""
	var lines := PackedStringArray(["; VR Iris renderer choice (Settings ▸ Graphics ▸ Renderer) — read by the engine at start"])
	if auto_note != "": lines.append("%s: %s" % [AUTO_TAG, auto_note])
	lines.append("[rendering]")
	lines.append("rendering_device/driver.windows=\"%s\"" % driver)
	return "\n".join(lines) + "\n"

## write (or remove, for "") the override at `path`
static func write_override(path: String, driver: String, auto_note := "") -> void:
	var txt := override_text(driver, auto_note)
	if txt == "":
		if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f: f.store_string(txt); f.close()

## → {driver: "" | "vulkan" | "d3d12", auto: bool, note}
static func read_override(path: String) -> Dictionary:
	var out := {"driver": "", "auto": false, "note": ""}
	if not FileAccess.file_exists(path): return out
	for l in FileAccess.get_file_as_string(path).split("\n"):
		if l.begins_with(AUTO_TAG): out.auto = true; out.note = l.substr(l.find(":") + 1).strip_edges()
		elif l.begins_with("rendering_device/driver.windows="): out.driver = l.get_slice("=", 1).strip_edges().trim_prefix("\"").trim_suffix("\"")
	return out

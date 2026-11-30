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
	"low": {"render_scale": 0.8, "msaa": 1, "mirror_quality": "low", "shadows": "low"},
	"medium": {"render_scale": 0.9, "msaa": 1, "mirror_quality": "low", "shadows": "medium"},
	"high": {"render_scale": 1.0, "msaa": 2, "mirror_quality": "medium", "shadows": "medium"},
	"ultra": {"render_scale": 1.2, "msaa": 2, "mirror_quality": "high", "shadows": "high"},
}   ## shadows (shadows-1110): shadow_quality.gd — "medium" is the default, the level that keeps the temple under its draw budget
const ORDER := ["low", "medium", "high", "ultra"]
const PRESET_KEYS := ["render_scale", "msaa", "mirror_quality", "shadows"]
const RENDERERS := ["auto", "vulkan", "d3d12"]          ## d3d12 = Windows only (the 11-02 deadlock never hit it)

## [regex on the lower-cased adapter name, tier (0 low … 3 ultra), VRAM GB of the common model (0 = unknown), laptop row?] —
## first match wins, so the more specific names come first ("3060 ti" before "3060", "2060 super" before "2060", laptop rows
## before desktop ones). A laptop chip that only matches a DESKTOP row ("… Laptop GPU", "Max-Q", AMD "6800M"/"7600S") drops
## one tier (is_mobile): laptop parts run at a fraction of the desktop card's power (friends2-1103, Zeke: "so it works smoothly
## on pretty much any machine"). Older cards: VR wants ~GTX 1060 6 GB / RX 480 8 GB at least (Meta + Valve minimums, research
## in release/README.md) — anything below is tier 0 and the README calls it unsupported for VR (desktop mode still runs).
const MODELS := [
	# NVIDIA — laptops first (Ampere/Ada laptops say "Laptop GPU"; Pascal laptops are named like the desktop cards)
	["rtx\\s*50[89]0.*laptop", 3, 16, true], ["rtx\\s*5070\\s*ti.*laptop", 2, 12, true], ["rtx\\s*50[67]0.*laptop", 2, 8, true], ["rtx\\s*5050.*laptop", 1, 8, true],
	["rtx\\s*40[89]0.*laptop", 3, 12, true], ["rtx\\s*40[67]0.*laptop", 2, 8, true], ["rtx\\s*40[5]0.*laptop", 1, 6, true],
	["rtx\\s*30[78]0\\s*ti.*laptop", 2, 8, true], ["rtx\\s*30[78]0.*laptop", 2, 8, true], ["rtx\\s*3060.*laptop", 1, 6, true], ["rtx\\s*3050.*laptop", 0, 4, true],
	["rtx\\s*20[78]0.*(laptop|max-q)", 1, 8, true], ["rtx\\s*2060.*(laptop|max-q)", 1, 6, true],
	["gtx\\s*16[56]0.*(laptop|max-q)", 0, 4, true],
	# NVIDIA desktop
	["rtx\\s*50[89]0", 3, 16], ["rtx\\s*5070", 3, 12], ["rtx\\s*5060\\s*ti", 2, 8], ["rtx\\s*5060", 2, 8], ["rtx\\s*5050", 1, 8],
	["rtx\\s*40[89]0", 3, 16], ["rtx\\s*4070", 3, 12], ["rtx\\s*4060\\s*ti", 2, 8], ["rtx\\s*4060", 2, 8],
	["rtx\\s*4050", 1, 6], ["rtx\\s*30[89]0", 3, 10], ["rtx\\s*3070", 2, 8], ["rtx\\s*3060\\s*ti", 2, 8], ["rtx\\s*3060", 2, 12],
	["rtx\\s*3050", 1, 8], ["rtx\\s*20[78]0", 2, 8], ["rtx\\s*2060\\s*super", 2, 8], ["rtx\\s*2060", 1, 6],
	["gtx\\s*1080", 1, 8], ["gtx\\s*1070", 1, 8], ["gtx\\s*1660", 1, 6], ["gtx\\s*1650", 0, 4], ["gtx\\s*1060\\s*3gb", 0, 3], ["gtx\\s*1060", 0, 6],
	["gtx\\s*10[35]0", 0, 4], ["gtx\\s*9[0-9]0", 0, 4], ["gtx\\s*[67][0-9]0", 0, 2], ["mx\\s*\\d{3}", 0, 2],
	["rtx\\s*a[456]000|rtx\\s*[456]000\\s*ada", 2, 16], ["quadro\\s*rtx", 1, 8], ["quadro", 0, 4],
	# AMD — laptops ("M" / "S" suffix) first
	["rx\\s*7[6-9]00[ms]\\b", 2, 8, true], ["rx\\s*6[89]00[ms]\\b", 2, 12, true], ["rx\\s*6[67][05]0[ms]\\b", 1, 8, true], ["rx\\s*6[0-5][05]0[ms]\\b", 0, 4, true],
	["rx\\s*5[0-9]00m\\b", 0, 4, true],
	["rx\\s*9070", 3, 16], ["rx\\s*9060", 2, 8], ["rx\\s*7[89]00", 3, 16], ["rx\\s*7700", 2, 12], ["rx\\s*7600", 2, 8],
	["rx\\s*6[89][05]0", 3, 16], ["rx\\s*67[05]0", 2, 12], ["rx\\s*66[05]0", 2, 8], ["rx\\s*65[05]0|rx\\s*6400", 0, 4],
	["rx\\s*5700", 1, 8], ["rx\\s*5600", 1, 6], ["rx\\s*5500", 0, 4], ["rx\\s*vega", 1, 8], ["radeon\\s*vii", 1, 16],
	["rx\\s*5[789]0", 0, 8], ["rx\\s*4[78]0", 0, 8], ["rx\\s*[45][56]0", 0, 4], ["r9\\s*(fury|nano|39|29)", 0, 4],
	# Intel discrete (Arc A-series laptops end in "M": A370M, A770M)
	["arc.*a[57][0-9]0m", 1, 8, true], ["arc.*a[34][0-9]0m", 0, 4, true],
	["arc.*b5[78]0", 2, 12], ["arc.*a7[57]0", 2, 8], ["arc.*a[56][578]0", 1, 8], ["arc.*a3[18]0", 0, 6],
]

## the running adapter (main thread, renderer up)
static func adapter() -> Dictionary:
	var drv := OS.get_video_adapter_driver_info()
	return describe(RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(),
		int(RenderingServer.get_video_adapter_type()), RenderingServer.get_current_rendering_driver_name(),
		RenderingServer.get_video_adapter_api_version(), " ".join(drv), system())

static func describe(name: String, vendor: String, type: int, api: String, api_version := "", driver := "", sys := {}) -> Dictionary:
	var m := match_model(name)
	var d := {"name": name, "vendor": vendor, "vendor_id": vendor_of(name, vendor), "type": type, "type_name": type_name(type),
		"api": api, "api_version": api_version, "driver": driver, "tier": m[0], "vram_gb": m[1], "known": m[0] >= 0,
		"mobile": is_mobile(name)}
	d.merge(sys)
	return d

## the CPU + RAM this PC has (adapter() adds them; recommend() caps the preset by them): logical threads, name, RAM in GB
static func system() -> Dictionary:
	var mem := OS.get_memory_info()
	return {"threads": OS.get_processor_count(), "cpu": OS.get_processor_name(),
		"ram_gb": snappedf(float(mem.get("physical", -1)) / 1073741824.0, 0.1) if int(mem.get("physical", -1)) > 0 else 0.0}

## "nvidia" | "amd" | "intel" | "other" — from the vendor string the driver reports, else the adapter name
static func vendor_of(name: String, vendor := "") -> String:
	var v := (vendor + " " + name).to_lower()
	if "nvidia" in v or "geforce" in v or "quadro" in v: return "nvidia"
	if "amd" in v or "ati " in v or v.begins_with("ati") or "radeon" in v: return "amd"
	if "intel" in v or "arc" in name.to_lower().split(" ") or "iris" in v: return "intel"
	return "other"

## a laptop GPU by its name (NVIDIA "Laptop GPU" / "Max-Q", AMD "RX 6800M" / "RX 7600S", Intel Arc "A770M")
static func is_mobile(name: String) -> bool:
	var n := name.to_lower()
	return "laptop" in n or "max-q" in n or "mobile" in n or RegEx.create_from_string("rx\\s*\\d{4}[ms]\\b|arc.*a\\d{3}m\\b").search(n) != null

static func type_name(t: int) -> String:
	match t:
		RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU: return "integrated"
		RenderingDevice.DEVICE_TYPE_DISCRETE_GPU: return "discrete"
		RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU: return "virtual"
		RenderingDevice.DEVICE_TYPE_CPU: return "cpu (software)"
	return "other"

## → [tier, vram_gb] ([-1, 0] = not in the table). A laptop chip matched only by a desktop row: one tier down.
static func match_model(name: String) -> Array:
	var n := name.to_lower()
	for row in MODELS:
		var rx := RegEx.create_from_string(str(row[0]))
		if rx.search(n):
			var laptop_row: bool = row.size() > 3 and row[3]
			return [maxi(0, int(row[1]) - 1) if is_mobile(name) and not laptop_row else int(row[1]), int(row[2])]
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
	var cap := system_cap(info)
	if cap[0] < tier: tier = cap[0]; why += ", " + cap[1]
	return [ORDER[clampi(tier, 0, 3)], why]

## The CPU and RAM cap the preset too (friends2-1103): the physics (Jolt, 90 Hz in VR), the voice and the city build run on the
## CPU, and the mirror's second camera costs draw calls. The tower (Ryzen 7 3700X, 16 threads, 32 GB, RTX 3060) runs "high" at 90 Hz.
## Below the README minimum (4 threads / 8 GB) → low; under the recommended (8 threads / 16 GB) → at most medium.
## → [tier cap (3 = none), why]
const MIN_THREADS := 4
const Brand := preload("res://scripts/brand.gd")   ## (lumen-rename-1107) the game's name — one place
const REC_THREADS := 8
const MIN_RAM_GB := 8.0
const REC_RAM_GB := 16.0
static func system_cap(info: Dictionary) -> Array:
	var th := int(info.get("threads", 0)); var ram := float(info.get("ram_gb", 0.0))
	var cap := 3; var why := PackedStringArray()
	# (Windows reports a little under the installed RAM — 16 GB shows ~15.9, an iGPU's share more: 0.5 GB of slack)
	if th > 0 and th < MIN_THREADS: cap = 0; why.append("%d CPU threads (min %d)" % [th, MIN_THREADS])
	elif th > 0 and th < REC_THREADS: cap = mini(cap, 1); why.append("%d CPU threads" % th)
	if ram > 0.0 and ram < MIN_RAM_GB - 0.5: cap = 0; why.append("%.0f GB RAM (min %.0f)" % [ram, MIN_RAM_GB])
	elif ram > 0.0 and ram < REC_RAM_GB - 1.5: cap = mini(cap, 1); why.append("%.0f GB RAM" % ram)
	return [cap, ", ".join(why)]

## what's below the minimum on this PC, in words for the debug panel / a notice ([] = nothing)
static func below_minimum(info: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var t := int(info.get("type", -1)); var n := str(info.get("name", "")).to_lower()
	if t == RenderingDevice.DEVICE_TYPE_CPU or "llvmpipe" in n or "swiftshader" in n or "basic render" in n:
		out.append("no graphics card driver in use (software rendering) — install your GPU's driver")
	elif t == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		out.append("integrated graphics — VR needs a gaming graphics card (desktop mode works)")
	elif int(info.get("tier", -1)) == 0 and int(info.get("vram_gb", 0)) > 0 and int(info.get("vram_gb", 0)) < 6:
		out.append("%s is below the VR minimum (GTX 1060 6 GB / RX 480 8 GB)" % info.get("name", "this GPU"))
	var th := int(info.get("threads", 0)); var ram := float(info.get("ram_gb", 0.0))
	if th > 0 and th < MIN_THREADS: out.append("%d CPU threads (minimum %d)" % [th, MIN_THREADS])
	if ram > 0.0 and ram < MIN_RAM_GB - 0.5: out.append("%.0f GB RAM (minimum %.0f)" % [ram, MIN_RAM_GB])
	return out

## Vendor / machine tips for the debug panel (friends2-1103 research, release/README.md has the sources). Godot recommends
## Vulkan for XR on Windows and falls back to D3D12 → OpenGL by itself when Vulkan can't start, and the watchdog switches to
## D3D12 after a frozen launch — so no vendor is moved off Vulkan blindly; these name the known fixes instead.
static func tips(info: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var v := str(info.get("vendor_id", vendor_of(str(info.get("name", "")), str(info.get("vendor", ""))))); var n := str(info.get("name", "")).to_lower()
	var t := int(info.get("type", -1))
	if v == "amd" and t != RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		out.append("AMD: if parts of the world turn invisible or flicker after a driver update, Settings ▸ Graphics ▸ Renderer → DirectX 12 (a known AMD Vulkan driver bug)")
	if v == "intel" and "arc" in n and t != RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		out.append("Intel Arc: Meta Quest Link doesn't support Arc cards — use Virtual Desktop or SteamVR (Steam Link) for a Quest")
	if bool(info.get("mobile", false)) or (t == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU and "laptop" in n):
		out.append("laptop: plug in the charger and pick 'Best performance' in Windows power mode — on battery the GPU runs far slower")
	if t == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		out.append("integrated graphics: desktop mode is the way to play here; for VR the PC needs a gaming graphics card")
	return out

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
	var lines := PackedStringArray(["; %s renderer choice (Settings ▸ Graphics ▸ Renderer) — read by the engine at start" % Brand.NAME])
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

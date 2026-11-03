extends SceneTree
## GPU AUTO-DETECT unit suite (client-load-1102, scripts/gpu_profile.gd + settings_manager.gd auto_graphics + the watchdog's
## renderer fallback + client_debug.gd helpers): the adapter → preset mapping, first launch / new GPU / the player's own choice,
## the renderer override file, the hang → Direct3D 12 fallback and back.
##   godot --headless --path <project> -s <harness>/unit/gpu_profile_unit.gd
## Works in user://test_gpu_profile/ (never the real settings.cfg / renderer_override.cfg).
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

const D := "user://test_gpu_profile"
const DISCRETE := RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
const INTEGRATED := RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU

func wipe() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(D))
	var d := DirAccess.open(D)
	if d: for f in d.get_files(): d.remove(f)

func gpu(name: String, type := DISCRETE) -> Dictionary:
	return GpuProfile.describe(name, "", type, "vulkan", "1.4")

func rec(name: String, type := DISCRETE) -> String:
	return GpuProfile.recommend(gpu(name, type))[0]

## a Settings instance on test files (the real autoload is left alone)
func settings(cfg_text := "") -> Node:
	if cfg_text != "":
		var f := FileAccess.open(D + "/settings.cfg", FileAccess.WRITE); f.store_string(cfg_text); f.close()
	var s := Node.new(); s.set_script(load("res://scripts/settings_manager.gd"))
	s.save_path = D + "/settings.cfg"; s.calib_path = D + "/calib.cfg"; s.renderer_override_path = D + "/renderer_override.cfg"
	root.add_child(s)
	return s

func knobs(s: Node) -> Dictionary:
	var v := {}
	for k in GpuProfile.PRESET_KEYS: v[k] = s.get_value("graphics", k)
	return v

func _init() -> void:
	wipe()
	await process_frame
	# ---- the mapping
	var table := {
		"NVIDIA GeForce RTX 3060": "high", "NVIDIA GeForce RTX 3060 Ti": "high", "NVIDIA GeForce RTX 3060 Laptop GPU": "medium",
		"NVIDIA GeForce RTX 4090": "ultra", "NVIDIA GeForce RTX 3080": "ultra", "NVIDIA GeForce RTX 4060": "high",
		"NVIDIA GeForce GTX 1660 SUPER": "medium", "NVIDIA GeForce RTX 2060": "medium", "NVIDIA GeForce RTX 2060 SUPER": "high",
		"NVIDIA GeForce GTX 1070": "medium", "NVIDIA GeForce GTX 1060 6GB": "low", "NVIDIA GeForce GTX 1650": "low",
		"AMD Radeon RX 6700 XT": "high", "AMD Radeon RX 7900 XTX": "ultra", "AMD Radeon RX 5600 XT": "medium", "Radeon RX 580 Series": "low",
		"Intel(R) Arc(TM) A770 Graphics": "high",
	}
	var wrong := []
	for n in table: if rec(n) != table[n]: wrong.append("%s → %s (want %s)" % [n, rec(n), table[n]])
	t("G1 3060-class = high (the tower's defaults), 6 GB cards (1660 / 2060 / laptop 3060) = medium, 3080+/4090/7900 = ultra, old/4 GB = low",
		wrong.is_empty(), ", ".join(wrong))
	t("G2 integrated + software renderers = low", rec("Intel(R) UHD Graphics 770", INTEGRATED) == "low" and rec("llvmpipe (LLVM 17.0.6, 256 bits)", RenderingDevice.DEVICE_TYPE_CPU) == "low"
		and rec("AMD Radeon(TM) Graphics", INTEGRATED) == "low")
	t("G3 a discrete card not in the table = medium (safe), and it says so", rec("Tesla V100-PCIE-32GB") == "medium"
		and "unknown" in str(GpuProfile.recommend(gpu("Tesla V100-PCIE-32GB"))[1]))
	t("G4 VRAM caps the tier: a 6 GB model never gets above medium, 4 GB never above low",
		GpuProfile.recommend({"name": "x", "type": DISCRETE, "tier": 3, "vram_gb": 6})[0] == "medium"
		and GpuProfile.recommend({"name": "x", "type": DISCRETE, "tier": 2, "vram_gb": 4})[0] == "low")
	t("G5 'high' = the shipped defaults (render 1.0, MSAA 4×, mirror medium) — existing players see no change",
		GpuProfile.matches("high", {"render_scale": 1.0, "msaa": 2, "mirror_quality": "medium"}))

	# ---- first launch / new GPU / the player's own choice (Settings)
	var s := settings()
	t("S1 a fresh install starts on preset auto", str(s.get_value("graphics", "preset")) == "auto")
	s.auto_graphics(gpu("NVIDIA GeForce RTX 3060"))
	t("S2 first launch: the RTX 3060 → high applied + remembered", GpuProfile.matches("high", knobs(s)) and s.get_value("graphics", "auto_pick") == "high"
		and s.get_value("graphics", "gpu_seen") == "NVIDIA GeForce RTX 3060", s.gpu_note)
	s.auto_graphics(gpu("NVIDIA GeForce GTX 1660 SUPER"))
	t("S3 a different GPU next launch (still auto) → re-detected: medium", GpuProfile.matches("medium", knobs(s)) and "new GPU" in s.gpu_note, s.gpu_note)
	s.set_value("graphics", "render_scale", 1.1)
	t("S4 the player tunes a preset knob by hand ⇒ preset 'custom'", str(s.get_value("graphics", "preset")) == "custom")
	s.auto_graphics(gpu("NVIDIA GeForce RTX 4090"))
	t("S5 custom + a new GPU: the player's values stay, only the recommendation is noted", is_equal_approx(float(s.get_value("graphics", "render_scale")), 1.1)
		and "recommended preset: ultra" in s.gpu_note, s.gpu_note)
	s.set_value("graphics", "preset", "low")
	t("S6 picking a preset applies its knobs and keeps the name", GpuProfile.matches("low", knobs(s)) and str(s.get_value("graphics", "preset")) == "low")
	s.set_value("graphics", "msaa", 1)                     # (already low's value: not a change)
	s.set_value("graphics", "preset", "auto")
	t("S7 back to auto → the detected GPU's preset (4090: ultra)", GpuProfile.matches("ultra", knobs(s)) and str(s.get_value("graphics", "preset")) == "auto")
	var saved := ConfigFile.new(); saved.load(D + "/settings.cfg")
	t("S8 it's all saved (preset, auto_pick, gpu_seen)", saved.get_value("graphics", "preset") == "auto" and saved.get_value("graphics", "auto_pick") == "ultra"
		and saved.get_value("graphics", "gpu_seen") == "NVIDIA GeForce RTX 4090")
	s.auto_graphics(gpu("NVIDIA GeForce RTX 4090"))
	t("S9 the same GPU again: nothing re-applied", GpuProfile.matches("ultra", knobs(s)) and "preset auto (ultra)" in s.gpu_note, s.gpu_note)
	s.free()
	wipe()
	var old := settings("[graphics]\n\nrender_scale=1.3\nmsaa=3\nmirror_quality=\"high\"\n")
	old.auto_graphics(gpu("NVIDIA GeForce GTX 1060 6GB"))
	t("S10 an install from before auto-detect keeps the player's values (preset custom) — only told the recommendation",
		str(old.get_value("graphics", "preset")) == "custom" and int(old.get_value("graphics", "msaa")) == 3 and "recommended preset: low" in old.gpu_note, old.gpu_note)

	# ---- the renderer override file
	var ov := D + "/renderer_override.cfg"
	old.set_value("graphics", "renderer", "d3d12")
	var cf := ConfigFile.new(); cf.load(ov)
	t("R1 Renderer DirectX 12 → the engine's override file says driver.windows=d3d12 (parsable)", cf.get_value("rendering", "rendering_device/driver.windows", "") == "d3d12")
	old.set_value("graphics", "renderer", "auto")
	t("R2 back to auto → the file is gone (the project default, Vulkan)", not FileAccess.file_exists(ov))
	GpuProfile.write_override(ov, "d3d12", "vulkan froze at \"enter World\" 2026-11-02T21:13:00")
	old._sync_renderer("d3d12")
	t("R3 an automatic fallback is KEPT under auto at the next start, and the player is told why", GpuProfile.read_override(ov).driver == "d3d12"
		and "froze on Vulkan" in old.renderer_note and "21:13:00" in old.renderer_note, old.renderer_note)
	old.set_value("graphics", "renderer", "vulkan")
	t("R4 the player picks Vulkan → an explicit file, no auto tag", GpuProfile.read_override(ov).driver == "vulkan" and not GpuProfile.read_override(ov).auto)
	old.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ov))

	# ---- the watchdog's hang fallback (called directly: what the watcher thread does)
	var w := Node.new(); w.set_script(load("res://scripts/hang_watchdog.gd")); w.fallback_path = ov
	w.fallback_from = "vulkan"; w.fallback_on_hang("first process")
	var r := GpuProfile.read_override(ov)
	t("H1 a hang on Vulkan ⇒ the next launch is set to Direct3D 12 (auto-tagged, with the phase)", r.driver == "d3d12" and r.auto and "first process" in r.note, str(r))
	w.fallback_on_back()
	t("H2 the loop came back (a long stall, not a hang) ⇒ the fallback is undone", not FileAccess.file_exists(ov))
	GpuProfile.write_override(ov, "d3d12", "earlier")
	w.fallback_from = "d3d12"; w.fallback_on_hang("enter World")
	t("H3 a hang on the automatic D3D12 too ⇒ Vulkan again next launch", GpuProfile.read_override(ov).driver == "")
	w.fallback_on_back()
	t("H4 …and if that one came back, D3D12 stays", GpuProfile.read_override(ov).driver == "d3d12")
	w.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ov))

	# ---- the debug panel's helpers
	var sc := ClientDebug._scrub("args: --join=host:7777 --code=ABCD-1234 x\njoin_code = \"zz9\"\nadmin_code=qq")
	t("D1 diagnostics blank every code (--code=, join_code, admin_code)", not ("ABCD" in sc or "zz9" in sc or "qq" in sc) and "--join=host:7777" in sc, sc.replace("\n", " | "))
	var slow := ClientDebug.slowest([[0, "start"], [500, "ready Net"], [16000, "built city"], [16200, "cover off"]], 2)
	t("D2 the slowest phases come first, with their spans", slow.size() == 2 and is_equal_approx(slow[0][0], 15.5) and "built city" in slow[0][1], str(slow))
	var lines := ClientDebug.status_lines(false)
	t("D3 the panel's status names the GPU, renderer, net and XR state", lines.size() >= 8 and "GPU:" in lines[1] and "renderer:" in lines[2]
		and "net:" in "\n".join(lines) and "XR:" in "\n".join(lines), lines[0])

	print("%s: %d failure(s)" % ["gpu_profile_unit", fails])
	quit(1 if fails else 0)

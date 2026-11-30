class_name ClientDebug
extends CanvasLayer
## CLIENT DEBUG PANEL (client-load-1102, Zeke 11-02: "new debugging menus … that you can see for a client so they can actually
## load into it"). Players only (world.gd adds it with the loading cover, so it works WHILE loading). F9 (or Settings ▸ Debug)
## toggles it: desktop = an overlay in the corner, VR = a small panel under your view. It shows the load phases with their
## times (the watchdog's marks), GPU / renderer / preset, net status, XR session state, fps, the last hang/stall report, and
## "Copy diagnostics" (F10 or the Settings ▸ Debug button) puts all of it + the log's tail on the clipboard and in
## user://diagnostics/ for Iris. Invite/admin codes are blanked (Watchdog._redacted + _scrub).
const REFRESH_S := 0.5
const Brand := preload("res://scripts/brand.gd")   ## (lumen-rename-1107) the game's name — one place
static var instance: ClientDebug
var shown := false
var last_copy := ""                       ## the last diagnostics file (tests read it)
var _box: PanelContainer
var _text: Label
var _3d: Label3D
var _t := 0.0

func _ready() -> void:
	name = "ClientDebug"
	instance = self
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_box = PanelContainer.new()
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.04, 0.03, 0.07, 0.85); sb.set_content_margin_all(10); sb.set_corner_radius_all(8)
	_box.add_theme_stylebox_override("panel", sb); _box.position = Vector2(12, 44)                       # under the desktop HUD line
	_text = Label.new(); _text.add_theme_font_size_override("font_size", 14); _text.add_theme_color_override("font_color", Color(0.9, 0.88, 1.0))
	_box.add_child(_text); add_child(_box)
	_box.visible = false
	set_process(false)

func _exit_tree() -> void:
	if instance == self: instance = null
	if is_instance_valid(_3d): _3d.queue_free()

func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_F9: toggle()
		elif e.keycode == KEY_F10: copy_diagnostics()

func toggle(on = null) -> void:
	shown = (not shown) if on == null else bool(on)
	_box.visible = shown and not get_viewport().use_xr
	if is_instance_valid(_3d): _3d.visible = shown and get_viewport().use_xr
	set_process(shown)
	if shown: _refresh()

func _process(delta: float) -> void:
	_t += delta
	if get_viewport().use_xr: _place_3d()
	if _t >= REFRESH_S: _t = 0.0; _refresh()

func _refresh() -> void:
	var txt := "\n".join(status_lines(false)) + "\nF9 hide · F10 copy diagnostics for Iris"
	_text.text = txt
	_box.visible = shown and not get_viewport().use_xr
	if is_instance_valid(_3d): _3d.text = txt

## VR: a small panel 1.1 m ahead, under the line of sight (it follows the head; it's a debug readout)
func _place_3d() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	if not is_instance_valid(_3d):
		_3d = Label3D.new(); _3d.font_size = 28; _3d.pixel_size = 0.0007; _3d.no_depth_test = true; _3d.outline_size = 6; TextBoard.exempt(_3d, "debug")
		_3d.render_priority = Material.RENDER_PRIORITY_MAX; _3d.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_3d.top_level = true; _3d.layers = 0xFFFFF
		get_tree().root.add_child(_3d)
	_3d.visible = shown
	var b := cam.global_transform.basis
	_3d.global_transform = Transform3D(b, cam.global_position - b.z * 1.1 - b.y * 0.32)

## the status — `short` = the loading screen's details block (a few lines)
static func status_lines(short: bool) -> PackedStringArray:
	var L := PackedStringArray()
	var wd = Engine.get_main_loop().root.get_node_or_null("Watchdog") if Engine.get_main_loop() else null
	var st = Engine.get_main_loop().root.get_node_or_null("Settings") if Engine.get_main_loop() else null
	var net = Engine.get_main_loop().root.get_node_or_null("Net") if Engine.get_main_loop() else null
	var up := Time.get_ticks_msec() / 1000.0
	var g: Dictionary = st.gpu if st and not st.gpu.is_empty() else GpuProfile.adapter()
	var preset := "%s%s" % [st.get_value("graphics", "preset"), (" → " + str(st.get_value("graphics", "auto_pick"))) if str(st.get_value("graphics", "preset")) == "auto" else ""] if st else "?"
	var phase: String = str(wd._phase) if wd else "?"
	if short:
		L.append("%s · now: %s · %d s" % [preload("res://scripts/build_info.gd").version(), phase, int(up)])
		L.append("GPU %s · %s · preset %s" % [g.get("name", "?"), RenderingServer.get_current_rendering_driver_name(), preset])
		L.append("net: %s · XR: %s" % [net.status if net else "?", _xr_state(wd)])
		return L
	L.append("%s debug · up %d s · %d fps (%.1f ms)" % [preload("res://scripts/build_info.gd").label(), int(up), Engine.get_frames_per_second(), 1000.0 / maxf(Engine.get_frames_per_second(), 1.0)])
	L.append("GPU: %s (%s%s) · driver %s" % [g.get("name", "?"), g.get("type_name", "?"), (", ~%d GB" % g.vram_gb) if int(g.get("vram_gb", 0)) > 0 else "", g.get("driver", "")])
	L.append("renderer: %s %s / %s · preset %s · render scale %.2f · MSAA %s" % [RenderingServer.get_current_rendering_driver_name(), g.get("api_version", ""),
		RenderingServer.get_current_rendering_method(), preset, Engine.get_main_loop().root.scaling_3d_scale, ["off", "2×", "4×", "8×"][clampi(int(Engine.get_main_loop().root.msaa_3d), 0, 3)]])
	if st and str(st.renderer_note) != "": L.append("  ! " + str(st.renderer_note))
	if st and str(st.gpu_note) != "": L.append("  auto-detect: " + str(st.gpu_note))
	L.append("CPU: %s · %d threads · RAM %.1f GB" % [g.get("cpu", OS.get_processor_name()), int(g.get("threads", OS.get_processor_count())), float(g.get("ram_gb", 0.0))])
	for b in GpuProfile.below_minimum(g): L.append("  ! below the minimum: " + b)
	for tip in GpuProfile.tips(g): L.append("  tip: " + tip)
	L.append("video memory used %.0f MB · RAM free %.0f MB" % [Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		float(OS.get_memory_info().get("available", -1)) / 1048576.0])
	L.append("net: %s · XR: %s" % [net.status if net else "?", _xr_state(wd)])
	var pv = Engine.get_main_loop().get_first_node_in_group("power_vr") if Engine.get_main_loop() else null
	if pv and pv.has_method("arb_describe"): L.append("input: %s" % pv.arb_describe())   # (6C W0) per-hand arbiter state: accidental mode switches show
	L.append("load: %s" % load_summary(wd))
	L.append("phase now: %s" % phase)
	var rep: String = wd.last_report() if wd else ""
	if rep != "":
		var first := ""
		for l in FileAccess.get_file_as_string(rep).split("\n"): if l.begins_with("LAST PHASE"): first = l; break
		L.append("last report: %s (%s)" % [rep.get_file(), first])
	else: L.append("last report: none")
	L.append("slowest phases:")
	for r in slowest(wd.marks_copy() if wd else [], 5): L.append("  %6.1f s  %s" % [r[0], r[1]])
	return L

static func _xr_state(wd) -> String:
	var xr := XRServer.find_interface("OpenXR")
	if xr == null or not xr.is_initialized(): return "off (desktop)"
	return str(wd._xr) if wd else "on"

## "screen 1.2 s · built 15.3 s · first frame 1.2 s · cover off 19.0 s" from the watchdog's marks (s since the watchdog started)
static func load_summary(wd) -> String:
	if wd == null: return "?"
	var want := {"loading screen up": "screen", "built mirror": "built", "first frame drawn": "first frame", "cover off": "cover off"}
	var parts := PackedStringArray()
	for m in wd.marks_copy():
		if want.has(m[1]): parts.append("%s %.1f s" % [want[m[1]], m[0] / 1000.0])
	return " · ".join(parts) if not parts.is_empty() else "starting"

## the phases that took longest: each mark's time until the next one → [[secs, text], …] longest first
static func slowest(marks: Array, n: int) -> Array:
	var rows := []
	for i in range(marks.size() - 1): rows.append([(marks[i + 1][0] - marks[i][0]) / 1000.0, "%s → %s" % [marks[i][1], marks[i + 1][1]]])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	return rows.slice(0, n)

## everything for Iris: the status, every mark, graphics settings, the last report, the log's tail → clipboard + a file
func copy_diagnostics() -> String:
	var wd = get_node_or_null("/root/Watchdog")
	var st = get_node_or_null("/root/Settings")
	var out := PackedStringArray(["%s client diagnostics — %s" % [Brand.NAME, Time.get_datetime_string_from_system()]])
	out.append_array(status_lines(false))
	out.append("--- engine: %s · %s · %d cores · pool %s" % [Engine.get_version_info().string, OS.get_name(), OS.get_processor_count(),
		str(ProjectSettings.get_setting_with_override("threading/worker_pool/max_threads"))])
	if wd: out.append("args: " + wd._redacted(OS.get_cmdline_args() + OS.get_cmdline_user_args()))
	if st:
		out.append("--- graphics settings")
		for k in st.DEFAULTS.graphics: out.append("  %s = %s" % [k, str(st.get_value("graphics", k))])
		out.append("  boot: last load %s s, %s loads ok" % [st.get_value("boot", "last_load_s"), st.get_value("boot", "loads_ok")])
	if wd:
		out.append("--- marks (s since start)")
		for m in wd.marks_copy(): out.append("%8.2f  %s" % [m[0] / 1000.0, m[1]])
		var rep: String = wd.last_report()
		if rep != "": out.append("--- %s" % rep.get_file()); out.append(FileAccess.get_file_as_string(rep).left(6000))
	out.append("--- log tail")
	var f := FileAccess.open("user://logs/godot.log", FileAccess.READ)
	if f:
		var all := f.get_as_text().split("\n"); out.append_array(all.slice(maxi(all.size() - 80, 0)))
	var txt := _scrub("\n".join(out))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://diagnostics"))
	last_copy = "user://diagnostics/diag_%s.txt" % Time.get_datetime_string_from_system().replace(":", "-")
	var w := FileAccess.open(last_copy, FileAccess.WRITE)
	if w: w.store_string(txt); w.close()
	if DisplayServer.get_name() != "headless": DisplayServer.clipboard_set(txt)
	print("[debug] diagnostics copied to the clipboard + %s (%d lines)" % [ProjectSettings.globalize_path(last_copy), txt.count("\n")])
	var net = get_node_or_null("/root/Net")
	if net and net.has_method("_notice"): net._notice("Diagnostics copied — paste them to Iris (also saved in diagnostics/)")
	return txt

## blank anything code-shaped (--code=…, join_code = …, admin codes) in free text
static func _scrub(t: String) -> String:
	var rx := RegEx.create_from_string("(?i)((?:--)?(?:join_|admin_)?code(?:-file)?\\s*[=:]\\s*)\\S+")
	return rx.sub(t, "$1…", true)

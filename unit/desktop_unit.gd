extends SceneTree
## DESKTOP CONTROLS unit suite (desktop-1103, Zeke's first friend-style run 11-03: the mouse never turned him, Esc didn't
## open the menu, the menu was tiny at 1080p, a fullscreen checkbox instead of a window-mode choice). Headless, the REAL
## player_flat.gd in a bare scene: input events pushed through the viewport like the OS delivers them.
##   godot --headless --path <project> -s <harness>/unit/desktop_unit.gd
## (the same things with the real mouse + keyboard in a window: harness/client/deskflat.sh = `vr.sh deskflat`)
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

func _init() -> void:
	await process_frame
	settings_tests()
	scale_tests()
	sheet_tests()
	await player_tests()
	print("desktop_unit: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)

func settings_tests() -> void:
	var SM = load("res://scripts/settings_manager.gd")
	var c := ConfigFile.new(); c.set_value("graphics", "fullscreen", true)
	SM.migrate_window_mode(c)
	t("W1 old Fullscreen ON → Borderless fullscreen (what WINDOW_MODE_FULLSCREEN was), the old key gone",
		c.get_value("graphics", "window_mode", "") == "borderless" and not c.has_section_key("graphics", "fullscreen"))
	c = ConfigFile.new(); c.set_value("graphics", "fullscreen", false); SM.migrate_window_mode(c)
	t("W2 old Fullscreen OFF → Windowed", c.get_value("graphics", "window_mode", "") == "windowed")
	c = ConfigFile.new(); c.set_value("graphics", "fullscreen", true); c.set_value("graphics", "window_mode", "exclusive"); SM.migrate_window_mode(c)
	t("W3 a chosen window mode wins over a leftover fullscreen key", c.get_value("graphics", "window_mode", "") == "exclusive" and not c.has_section_key("graphics", "fullscreen"))
	t("W4 window modes → the engine's", SM.window_mode_of("windowed") == DisplayServer.WINDOW_MODE_WINDOWED
		and SM.window_mode_of("borderless") == DisplayServer.WINDOW_MODE_FULLSCREEN and SM.window_mode_of("exclusive") == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		and SM.window_mode_of("junk") == DisplayServer.WINDOW_MODE_WINDOWED)
	var d: Dictionary = SM.DEFAULTS
	t("W5 defaults: window_mode windowed, no 'fullscreen' key, ui_scale 1, arrow-key turning smooth 120°/s, snap 45°",
		d.graphics.get("window_mode") == "windowed" and not d.graphics.has("fullscreen") and is_equal_approx(d.graphics.get("ui_scale", 0.0), 1.0)
		and d.input.get("key_turn") == "smooth" and is_equal_approx(d.input.get("key_turn_speed", 0.0), 120.0) and is_equal_approx(d.input.get("key_snap_angle", 0.0), 45.0))
	var menu_src := FileAccess.get_file_as_string("res://scripts/settings_menu.gd")
	t("W6 Settings ▸ Graphics has the Window mode choice (Windowed / Borderless / Exclusive), no Fullscreen checkbox",
		"\"window_mode\", Settings.WINDOW_MODES" in menu_src and "Borderless fullscreen" in menu_src and "Exclusive fullscreen" in menu_src
		and not "\"graphics\", \"fullscreen\"" in menu_src)
	var src := FileAccess.get_file_as_string("res://scripts/player_flat.gd")
	t("W7 no F11 hotkey (Zeke: not needed)", not "KEY_F11" in src)

func scale_tests() -> void:
	var PF = load("res://scripts/player_flat.gd")
	for vp in [Vector2(1920, 1080), Vector2(1366, 768), Vector2(1280, 720), Vector2(2560, 1440)]:
		var s: float = PF.menu_scale_for(vp, 1.0)
		var h: float = PF.MENU_BASE.y * s / vp.y; var w: float = PF.MENU_BASE.x * s / vp.x
		t("M1 menu at %dx%d: ×%.2f → %.0f %% of the height, %.0f %% of the width (want 66–96 %% high, inside)" % [vp.x, vp.y, s, h * 100, w * 100],
			h >= 0.66 and h <= 0.96 and w <= 0.96)
	var old_h: float = 480.0 / 1080.0
	t("M2 (the old menu was %.0f %% of a 1080p screen's height — the check above fails it)" % (old_h * 100), old_h < 0.66)
	t("M3 Menu size ×1.5 at 1366×768 never past the window", PF.MENU_BASE.y * PF.menu_scale_for(Vector2(1366, 768), 1.5) <= 768 * 0.9 + 0.5)
	t("M4 a small window (800×600) never scales the menu past it", PF.MENU_BASE.y * PF.menu_scale_for(Vector2(800, 600), 1.0) <= 600 * 0.9 + 0.5
		and PF.MENU_BASE.x * PF.menu_scale_for(Vector2(800, 600), 1.0) <= 800 * 0.9 + 0.5)

func sheet_tests() -> void:
	var sheet: Array = SetupControls.sheet("desktop")
	var keys := {}
	for r in sheet[1]: keys[r[0]] = r[1]
	var pf := FileAccess.get_file_as_string("res://scripts/player_flat.gd")
	t("S1 the sheet says Esc or Tab opens Settings — and the code toggles the menu on either", keys.has("Esc or Tab") and "Esc or Tab" in str(sheet[0])
		and "e.keycode == KEY_TAB or e.keycode == KEY_ESCAPE" in pf)
	t("S2 no 'Esc = free the mouse' left anywhere (Esc is the menu now; F frees the mouse)", not "Esc in game" in JSON.stringify(sheet) and keys.has("F")
		and "e.keycode == KEY_F:" in pf and not "Esc free mouse" in pf)
	t("S3 arrow keys on the sheet (touchpad note) = the code (← → turn, ↑ ↓ look, snap option)", keys.has("← → ↑ ↓") and "touchpad" in str(keys["← → ↑ ↓"])
		and "KEY_LEFT" in pf and "KEY_RIGHT" in pf and "KEY_UP" in pf and "KEY_DOWN" in pf and "key_snap_angle" in pf)
	var hud: String = load("res://scripts/player_flat.gd").HUD_KEYS
	t("S4 the key line at the top says Esc / Tab = menu, F = mouse, arrows", "Esc or Tab: menu" in hud and "F: free / catch the mouse" in hud and "← →" in hud)
	# S6 (bugpass-1104) EVERY key / button player_flat.gd handles is on the sheet — it had only half (no R + mouse, no powers:
	# webs / web balls / B / flight, no building keys 1-6 P Z G N X [ ]). A key the code gains must get a row (or an exemption).
	var tok := {"KEY_W": "W A S D", "KEY_A": "W A S D", "KEY_S": "W A S D", "KEY_D": "W A S D", "KEY_SHIFT": "Shift", "KEY_SPACE": "Space",
		"KEY_CTRL": "Ctrl", "KEY_C": "C", "KEY_Q": "Q", "KEY_E": "E", "KEY_T": "T", "KEY_R": "R + mouse", "KEY_V": "V", "KEY_F": "F",
		"KEY_F5": "F5", "KEY_ESCAPE": "Esc", "KEY_TAB": "Tab", "KEY_LEFT": "←", "KEY_RIGHT": "→", "KEY_UP": "↑", "KEY_DOWN": "↓",
		"KEY_1": "1 – 6", "KEY_2": "1 – 6", "KEY_3": "1 – 6", "KEY_4": "1 – 6", "KEY_5": "1 – 6", "KEY_6": "1 – 6", "KEY_P": "P",
		"KEY_Z": "Z fix", "KEY_G": "G glue", "KEY_N": "N copy", "KEY_X": "X delete", "KEY_BRACKETLEFT": "[ ]", "KEY_BRACKETRIGHT": "[ ]",
		"KEY_B": "B = ", "MOUSE_BUTTON_LEFT": "left click", "MOUSE_BUTTON_RIGHT": "right click", "MOUSE_BUTTON_MIDDLE": "middle click",
		"MOUSE_BUTTON_WHEEL_UP": "wheel", "MOUSE_BUTTON_WHEEL_DOWN": "wheel"}
	var exempt := ["KEY_F3"]                  # the physics debug overlay (a developer key)
	var all := JSON.stringify(sheet).to_lower()
	var used := {}
	for m in RegEx.create_from_string("\\b(KEY_[A-Z0-9_]+|MOUSE_BUTTON_[A-Z_]+)\\b").search_all(pf): used[m.get_string(1)] = true
	var missing := []
	for k in used:
		if k in exempt: continue
		if not tok.has(k): missing.append(k + " (no row known — add it to the sheet + this map)")
		elif not str(tok[k]).to_lower() in all: missing.append("%s → '%s'" % [k, tok[k]])
	t("S6 every key + mouse button player_flat.gd handles is on the controls sheet (%d of them)" % used.size(), missing.is_empty(), str(missing))
	var wiz := FileAccess.get_file_as_string("res://scripts/setup_wizard.gd")
	t("S5 the wizard says Esc or Tab (not just Tab) + offers arrow-key turning on the desktop", "Esc or Tab opens Settings" in wiz and "\"keyturn\"" in wiz)

## the real flat player in a bare scene (a floor, no world) — events pushed into the viewport like the OS delivers them
func player_tests() -> void:
	var S := root.get_node("Settings")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://test_desktop"))
	S.save_path = "user://test_desktop/settings.cfg"           # never the real settings.cfg
	root.size = Vector2i(1920, 1080)
	var w := Node3D.new(); w.name = "DeskUnitWorld"; root.add_child(w)
	var floor_ := StaticBody3D.new(); var cs := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = Vector3(40, 1, 40)
	cs.shape = bx; floor_.add_child(cs); floor_.position.y = -0.5; floor_.collision_layer = Layers.WORLD; w.add_child(floor_)
	var p: CharacterBody3D = load("res://scripts/player_flat.gd").new()
	w.add_child(p)
	await process_frame; await process_frame
	var dot := p.find_child("Crosshair", true, false) as Control
	t("P1 the crosshair lets the mouse through (MOUSE_FILTER_IGNORE)", dot != null and dot.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	var hud_bad := []
	for c in p.get_node("HudLayer").find_children("*", "Control", true, false):
		if (c as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE: hud_bad.append(str(c.name))
	t("P2 nothing on the HUD stops the mouse", hud_bad.is_empty(), str(hud_bad))
	# captured (headless can't really capture: the player's own flag is what routes)
	p._capture(true)
	var y0: float = p._yaw; var p0: float = p._pitch
	var centre := Vector2(root.size) * 0.5
	for i in 10:
		var mm := InputEventMouseMotion.new(); mm.position = centre; mm.global_position = centre; mm.relative = Vector2(20, 10)
		root.push_input(mm)
	await process_frame
	t("P3 10 × (20, 10) px of mouse motion AT THE SCREEN CENTRE (where a captured mouse is reported) turns the view: yaw %.3f, pitch %.3f (want −0.48 / −0.24)" % [p._yaw - y0, p._pitch - p0],
		is_equal_approx(snappedf(p._yaw - y0, 0.001), -0.48) and is_equal_approx(snappedf(p._pitch - p0, 0.001), -0.24))
	# a Control that STOPS the mouse covering the whole screen (any future HUD panel): a captured mouse still turns me
	var blocker := ColorRect.new(); blocker.set_anchors_preset(Control.PRESET_FULL_RECT); blocker.color = Color(0, 0, 0, 0.01)
	var cl := CanvasLayer.new(); cl.layer = 5; cl.add_child(blocker); w.add_child(cl)
	await process_frame
	var y1: float = p._yaw
	var mm2 := InputEventMouseMotion.new(); mm2.position = centre; mm2.global_position = centre; mm2.relative = Vector2(50, 0); root.push_input(mm2)
	await process_frame
	t("P4 …even under a full-screen Control that stops the mouse (captured ⇒ routed to the game before the GUI)", is_equal_approx(snappedf(p._yaw - y1, 0.001), -0.12), "Δ%.3f" % (p._yaw - y1))
	cl.queue_free()
	await process_frame
	key(KEY_ESCAPE); await process_frame
	var open1: bool = p._menu_layer.visible and not p._captured
	var ym: float = p._yaw
	var mm3 := InputEventMouseMotion.new(); mm3.position = centre; mm3.relative = Vector2(80, 0); root.push_input(mm3)
	await process_frame
	t("P5 Esc opens the menu, frees the mouse; moving it doesn't turn you", open1 and is_equal_approx(p._yaw, ym))
	t("P6 the menu at 1920×1080 is ×%.2f: %s, %.0f %% of the height, centred" % [p.ui_scale, str(p.menu_rect()), p.menu_rect().size.y / 1080.0 * 100.0],
		p.menu_rect().size.y >= 1080 * 0.66 and p.menu_rect().end.y <= 1080 and p.menu_rect().position.y >= 0 and absf(p.menu_rect().get_center().x - 960) < 2)
	key(KEY_ESCAPE); await process_frame
	t("P7 Esc closes it again (mouse caught)", not p._menu_layer.visible and p._captured)
	key(KEY_TAB); await process_frame
	var tab_open: bool = p._menu_layer.visible
	key(KEY_TAB); await process_frame
	t("P8 Tab still opens + closes it", tab_open and not p._menu_layer.visible)
	root.size = Vector2i(1366, 768); await process_frame; await process_frame
	key(KEY_ESCAPE); await process_frame; await process_frame
	t("P9 the menu at 1366×768 re-fits: ×%.2f %s (%.0f %% high)" % [p.ui_scale, str(p.menu_rect()), p.menu_rect().size.y / 768.0 * 100.0],
		p.menu_rect().size.y >= 768 * 0.66 and p.menu_rect().end.y <= 768 and p.menu_rect().end.x <= 1366)
	root.get_node("Settings").set_value("graphics", "ui_scale", 1.3); await process_frame; await process_frame
	var big: float = p.ui_scale
	root.get_node("Settings").set_value("graphics", "ui_scale", 1.0); await process_frame
	t("P10 Settings ▸ Menu + text size applies live (×1.3 → ×%.2f, back ×%.2f), still inside the window" % [big, p.ui_scale], big > p.ui_scale + 0.01 and p.MENU_BASE.y * big <= 768 * 0.96 + 1)
	key(KEY_ESCAPE); await process_frame
	# arrow keys: snap (one press = the angle) — smooth is polled from the keyboard, tested with real keys in deskflat D6
	root.get_node("Settings").set_value("input", "key_turn", "snap")
	var ys: float = p._yaw
	key(KEY_LEFT); await process_frame
	t("P11 snap turning: ← = +45° (%.3f rad)" % (p._yaw - ys), is_equal_approx(snappedf(p._yaw - ys, 0.0001), snappedf(deg_to_rad(45.0), 0.0001)))
	root.get_node("Settings").set_value("input", "key_turn", "smooth")
	# focus lost with things held
	key(KEY_V, false); await process_frame          # held down
	var held: bool = p.ptt_down
	p._charging = true
	p.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT); p.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	t("P12 alt-tab with V held + a throw charging: both let go (ptt %s → %s, charging → %s)" % [held, p.ptt_down, p._charging], held and not p.ptt_down and not p._charging)
	p.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	w.queue_free()

func key(k: Key, and_release := true) -> void:
	var e := InputEventKey.new(); e.keycode = k; e.physical_keycode = k; e.pressed = true
	root.push_input(e)
	if not and_release: return
	var u := InputEventKey.new(); u.keycode = k; u.physical_keycode = k; u.pressed = false
	root.push_input(u)

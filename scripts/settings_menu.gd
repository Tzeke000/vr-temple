extends PanelContainer
const XrRender := preload("res://scripts/xr_render.gd")   ## (xrfix-1104) render scale + foveation in VR
const ShadowQ := preload("res://scripts/shadow_quality.gd")   ## (shadows-1110)
## The settings menu — built entirely in code so the SAME Control works as a desktop overlay
## (CanvasLayer) and on a floating panel in VR (SubViewport). Every widget writes straight to
## the Settings autoload, which applies + saves immediately.
## (Zeke 10-29, headset: "dropdowns close when I let go of the trigger · long menus must scroll · a keyboard I can type on")
## ⇒ every page sits in a ScrollContainer and ANYTHING that overflows scrolls under the laser (the page, the credits text, an
## open dropdown list: VR right stick → scroll_at, trigger-drag → _input, desktop wheel), every choice
## is an IN-PANEL Dropdown (no popup window), and a focused text field emits text_focus so the VR rig shows its keyboard.

signal close_requested
signal text_focus(on: bool)               ## a text field gained / lost focus (rig_xr.gd shows the VR keyboard)

const ACCENT := Color(0.72, 0.55, 1.0)
const PerfReportRef := preload("res://scripts/perf_report.gd")

func _ready() -> void:
	custom_minimum_size = Vector2(560, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.05, 0.11, 0.92)
	sb.border_color = ACCENT; sb.set_border_width_all(2); sb.set_corner_radius_all(14)
	sb.content_margin_left = 22; sb.content_margin_right = 22
	sb.content_margin_top = 16; sb.content_margin_bottom = 16
	add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	_v = v
	add_to_group("hide_for_bug_shot")                             # (bugreport-1105) the screenshot is of the game, not this panel

	var title := Label.new(); title.text = "Settings"; title.name = "Title"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", ACCENT)
	# (bugpass-1104) the version on the title's row (a row of its own would push Close out of the 600×428 VR layout)
	var trow := HBoxContainer.new(); trow.name = "TitleRow"
	trow.add_child(title)
	var ver := Label.new(); ver.name = "Version"; ver.text = preload("res://scripts/build_info.gd").label()
	ver.add_theme_font_size_override("font_size", 13); ver.add_theme_color_override("font_color", Color(0.62, 0.58, 0.72))
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; ver.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ver.size_flags_horizontal = Control.SIZE_EXPAND_FILL; ver.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trow.add_child(ver)
	v.add_child(trow)
	tabs = TabContainer.new(); tabs.name = "Tabs"
	tabs.custom_minimum_size = Vector2(0, 300)       # (pages scroll now: 300 keeps title + tabs + Close inside the 600×428 VR layout)
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.tab_changed.connect(func(_i): _close_dd())
	v.add_child(tabs)

	var p := _page(tabs, "You")
	_text(p, "Name", "profile", "name")
	_slider(p, "Height (m)", "profile", "height_m", 1.2, 2.2, 0.01)
	# (avatarscale-1105, docket A7) off = you take the AVATAR's height (a giant sees the world from up there); on = the old way
	_check(p, "Match my height (resize the avatar to me)", "profile", "match_height")
	_slider(p, "Your weight (kg, 0 = from avatar)", "profile", "weight_kg", 0.0, 180.0, 0.5)   # Zeke 10-29: the scale read his avatar at 220 lb
	_option(p, "Units (scale)", "profile", "units", ["lb", "kg"])     # 10-27 spec §7: the scale reads lb by default
	_option(p, "Avatar", "profile", "avatar", Array(AvatarBodyList.ids()) + Array(AvatarBodyList.private_ids()))
	_option(p, "Others see me as", "profile", "avatar_public", Array(AvatarBodyList.ids()))
	# (d7a-body-1115) weight in lb too + the XS–XXL size pick + what it makes. (menu7b-1118) BELOW the avatar rows, Strength too: rows
	# above them pushed Units + Avatar under the 428-px VR view (xr/menu M9a–M9f) — new rows go BELOW the dropdowns (settings_dd7b_unit D3)
	_body_size_rows(p)
	_slider(p, "Strength", "profile", "strength", 0.5, 1.5, 0.05)
	_slider(p, "Mouse sensitivity", "input", "mouse_sens", 0.2, 3.0, 0.05)
	_check(p, "Invert mouse Y", "input", "invert_y")
	# (friends-1103) the first-launch wizard again — at the END of the page: the rows above keep their places
	var rs := _btn("Run setup again (name, avatar, height, comfort, controls, sharing)", func(): start_wizard(_in_vr()))
	rs.name = "RunSetup"; p.add_child(rs)
	# (b3s 11-07) UNSTUCK for everyone (desktop Esc menu + the big VR menu; VR also has wrist ▸ Spawn): a server-ordered hop
	var us := _btn("Stuck? Back to the temple spawn", func(): Net.unstuck_request(); close_requested.emit())
	us.name = "Unstuck"; p.add_child(us)
	var tt := _btn("End my time trial (the ring course)", func(): load("res://scripts/city.gd").menu_cancel(); close_requested.emit())   # (9HF-15)
	tt.name = "EndCourse"; p.add_child(tt)
	# (nanguard-1124, BONELAB "Unstick controllers") RESET HANDS for everyone (VR also has wrist ▸ Reset hands): let go of everything,
	# hands back to you (rig_xr / player_flat .reset_hands) — moves no body, nothing to tell the server beyond the normal release
	var rh := _btn("Reset hands (let go of everything, hands back to you)", func():
		var me = Net.world.player if Net.world else null
		if me and me.has_method("reset_hands"): me.reset_hands()
		close_requested.emit())
	rh.name = "ResetHands"; p.add_child(rh)

	p = _page(tabs, "Online")
	_text(p, "Server address", "net", "address")
	_text(p, "Port", "net", "port")
	_text(p, "Join code", "net", "join_code")
	var btns := HBoxContainer.new(); p.add_child(btns)
	var join_b := Button.new(); join_b.text = "Join"; btns.add_child(join_b)
	var leave_b := Button.new(); leave_b.text = "Leave"; btns.add_child(leave_b)
	join_b.pressed.connect(func():
		Net.join(str(Settings.get_value("net", "address")).strip_edges(), int(str(Settings.get_value("net", "port")))))
	leave_b.pressed.connect(func(): Net.leave())
	var st := Label.new(); st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st.text = "Status: " + Net.status; p.add_child(st)
	Net.status_changed.connect(func(t: String): st.text = "Status: " + t)
	_text(p, "Host code (optional)", "net", "admin_code")
	_check(p, "Personal space (people right up close fade out)", "social", "personal_space")
	# (perf-1104) the opt-in the setup wizard asked about — same words, changeable any time
	_check(p, "Share performance info (anonymous — helps improve the game)", "privacy", "perf_reports")
	var pw := Label.new(); pw.name = "PerfWhat"; pw.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; pw.text = PerfReportRef.WHAT
	pw.add_theme_font_size_override("font_size", 13); pw.add_theme_color_override("font_color", Color(1, 1, 1, 0.6)); p.add_child(pw)
	var roster := VBoxContainer.new(); p.add_child(roster)
	var rebuild := func():
		for c in roster.get_children(): c.queue_free()
		for id in Net.names.keys():
			if id == multiplayer.get_unique_id(): continue
			var row := HBoxContainer.new(); roster.add_child(row)
			var nl := Label.new(); nl.text = Net.shown_name(id) + (" (%s)" % Net.names[id] if Net.nicks.has(id) else ""); nl.custom_minimum_size = Vector2(140, 0); row.add_child(nl)
			var mb := CheckBox.new(); mb.text = "Mute"; mb.button_pressed = Net.is_muted(id); row.add_child(mb)
			mb.toggled.connect(func(on: bool): Net.set_muted(id, on))
			var vs := HSlider.new(); vs.min_value = -30; vs.max_value = 8; vs.step = 1; vs.value = Net.get_volume(id)
			vs.custom_minimum_size = Vector2(110, 0); vs.tooltip_text = "Their volume (just for you)"; row.add_child(vs)
			vs.value_changed.connect(func(v): Net.set_volume(id, v))
			var bb := CheckBox.new(); bb.text = "Block"; bb.button_pressed = Net.is_blocked(id); row.add_child(bb)
			bb.toggled.connect(func(on: bool): Net.set_blocked(id, on))
			if Net.is_admin:
				var kb := Button.new(); kb.text = "Remove"; row.add_child(kb)
				kb.pressed.connect(func(): Net.kick_player(id))
	Net.roster_changed.connect(rebuild); rebuild.call()

	p = _page(tabs, "Comfort")
	_option(p, "Moving (VR)", "comfort", "locomotion", ["smooth", "teleport"])
	_option(p, "Turning", "comfort", "turn_mode", ["snap", "smooth"])
	_option(p, "Running (VR)", "comfort", "run_mode", ["both", "armswing", "joystick"])     # Zeke 10-26
	_option(p, "Arm-swing direction", "comfort", "run_dir", ["blend", "head", "hands"])
	_check(p, "Arm-swing only with the stick maxed (fwd / back)", "comfort", "run_needs_stick")   # Zeke 10-28 + VR-251 (11-11): stick fully forward = run, fully back = run backward
	_slider(p, "Snap angle (°)", "comfort", "snap_angle", 15, 90, 15)
	_slider(p, "Smooth turn speed", "comfort", "smooth_turn_speed", 0.5, 5.0, 0.1)
	# (stride-1105, Zeke 11-05) walk + sprint come from your AVATAR's legs (Gait); 1.0 = real speed (a 1.75 m adult walks
	# 1.4 m/s, sprints 8 m/s), more = faster for comfort
	_slider(p, "Speed multiplier (1 = real)", "comfort", "speed_mult", 0.5, 3.0, 0.1)
	_check(p, "Comfort vignette while moving", "comfort", "vignette")
	_slider(p, "Haptics (controller buzz)", "comfort", "haptics", 0.0, 1.0, 0.05)
	var hrow := HFlowContainer.new(); p.add_child(hrow)
	for spec in [["I'm sitting", "seated"], ["I'm standing", "standing"], ["Measure my height", "measure"]]:
		var b := Button.new(); b.text = spec[0]; hrow.add_child(b)
		b.pressed.connect(func():
			var pl = Net.world.player if Net.world else null
			if pl and pl.has_method("calibrate"): pl.calibrate(spec[1]))
	# (desktop-1103) KEYBOARD TURNING — arrow keys; for a laptop touchpad that goes quiet while WASD is held (Windows palm
	# rejection) or no mouse at all. At the END of Comfort: at the end of You they let that page scroll further and xr/menu M9f's
	# stick-scroll of the open avatar list overshot (the rows above keep their places here; xr/remount's buttons too)
	_option(p, "Arrow-key turning (desktop)", "input", "key_turn", ["smooth", "snap"], false, ["Smooth", "Snap"])
	_slider(p, "Arrow-key turn speed (°/s)", "input", "key_turn_speed", 30.0, 360.0, 5.0)
	_slider(p, "Arrow-key snap angle (°)", "input", "key_snap_angle", 15.0, 90.0, 5.0)
	# (7A) at the END of Comfort too (xr/menu + xr/remount press rows by place)
	_option(p, "Dominant eye (scopes, VR)", "comfort", "dominant_eye", ["right", "left"], false, ["Right", "Left"])   # (7A, Zeke 22:33)
	_option(p, "Scope on right-click (desktop)", "comfort", "desk_scope", ["toggle", "hold"], false, ["Toggle", "Hold"])   # (7A, Zeke 22:33)
	_check(p, "Crouch on the right stick (pull down, VR)", "comfort", "stick_crouch")   # (7A, Zeke 22:41)

	p = _page(tabs, "Audio")
	_slider(p, "Master", "audio", "master", 0, 1, 0.05)
	_slider(p, "Music", "audio", "music", 0, 1, 0.05)
	_slider(p, "Effects", "audio", "sfx", 0, 1, 0.05)
	_slider(p, "Voices", "audio", "voice", 0, 1, 0.05)
	_check(p, "Iris in-ear comm (hear her quietly when she's out of earshot)", "audio", "iris_comm")
	_slider(p, "Comm volume (dB)", "audio", "iris_comm_db", -30.0, -6.0, 1.0)
	_check(p, "Intercom radio sound (band-pass, crackle, click on/off)", "audio", "iris_comm_radio")
	_check(p, "Microphone on", "audio", "mic_on")
	_check(p, "Show speech bubbles", "social", "speech_bubbles")
	_option(p, "Talk mode", "audio", "voice_mode", ["open", "push"])
	_slider(p, "Open-mic sensitivity", "audio", "vox_threshold", 0.01, 0.3, 0.01)
	_mic_row(p)
	_slider(p, "Mic boost (×)", "audio", "mic_gain", 0.5, 4.0, 0.25)
	_dj_row(p)
	_check(p, "Art-Net in (QLC+ drives the stage lights)", "audio", "artnet_in")
	_option(p, "Stage strobes (photosensitivity: gentle = ≤ 3 flashes/s)", "comfort", "strobe", StrobeComfort.MODES, false, ["Off", "Gentle", "Full show"])   # (stage-1105 S1)
	_check(p, "Fire flicker (off = steady firelight)", "comfort", "fire_flicker")      # (fire-1104) fire_fx.gd + torch_fire.gd
	_check(p, "Physical holding (held things hit walls, heavy things lag — off = rigid)", "comfort", "physics_hold")

	p = _page(tabs, "Graphics")
	_graphics_head(p)                                               # (11-02) GPU auto-detect: preset + renderer
	_slider(p, "Render scale (in VR: applies next start)", "graphics", "render_scale", 0.5, 1.5, 0.05)   # (xrfix-1104) xr_session.gd RENDER SCALE
	_check(p, "Auto quality (when frames run late: render scale on desktop, detail + shadows in VR)", "graphics", "auto_quality")
	# (foveation-1105) foveated rendering: lower detail at the edges of each eye — SMOOTH by default (Zeke 11-05: save GPU,
	# but don't let the circle show); max = more savings, a visible ring at the far edge
	_option(p, "Foveation (VR: lower detail at the edges)", "graphics", "foveation", XrRender.FOVEATION, false, ["Off", "Smooth (default)", "Max savings"])
	_option(p, "Anti-aliasing", "graphics", "msaa", ["Off", "2x", "4x", "8x"], true)
	_check(p, "VSync", "graphics", "vsync")
	# (desktop-1103) was a "Fullscreen" checkbox (graphics/fullscreen — migrated in settings_manager.gd); applies live
	_option(p, "Window mode (desktop)", "graphics", "window_mode", Settings.WINDOW_MODES, false, ["Windowed", "Borderless fullscreen", "Exclusive fullscreen"])
	_option(p, "Mirror quality", "graphics", "mirror_quality", ["low", "medium", "high"])
	_slider(p, "VR refresh cap (Hz)", "graphics", "vr_hz", 72.0, 120.0, 1.0)
	_slider(p, "Field of view (desktop, °)", "graphics", "fov", 60.0, 120.0, 1.0)
	_slider(p, "Menu + text size (desktop, ×)", "graphics", "ui_scale", 0.75, 2.0, 0.05)   # (desktop-1103) on top of the window-size scale
	# (shadows-1110, Zeke 11-10) at the END of the page (the rows above keep their places: xr/menu + remount press them by position)
	_option(p, "Shadows (sun + moon; lower = fewer draws)", "graphics", "shadows", ShadowQ.LEVELS, false, ["Off", "Low", "Medium (default)", "High"])
	# (fpscap-1111, Zeke 11-11) desktop frame cap — LAST row (rows above keep their places for xr/menu + remount)
	_option(p, "Frame cap (desktop; VR follows the headset)", "graphics", "max_fps", [60, 90, 120, 144, 165, 240, 0], false, ["60", "90", "120 (default)", "144", "165", "240", "Unlimited"])
	# (mirrors9b-1124, Zeke 11-24) the rider's own bike mirrors — LAST row (rows above keep their places for xr/menu + remount)
	_option(p, "Vehicle mirrors (what you see in your bike's mirrors; off = plain glass)", "graphics", "vehicle_mirrors", ["off", "low", "medium"], false, ["Off", "Low (default)", "Medium"])

	_build_page(_page(tabs, "Build"))
	_powers_page(_page(tabs, "Powers"))
	var fp := _page(tabs, "Fire")                                   # (5A, Zeke 11-13) the fire power's options
	_check(fp, "Linked hand power (both sticks move both jets together; off = left stick → left hand, right stick → right hand)", "fire", "linked_power")
	controls_page(_page(tabs, "Controls"))                         # (deskctl-1111) desktop keybinds (keybinds.gd)
	_debug_page(_page(tabs, "Debug"))
	_bug_page(_page(tabs, "Report a bug"))                        # (bugreport-1105) bug_report.gd
	Settings.changed.connect(_on_setting_changed)

	p = _page(tabs, "Credits")
	var cr := RichTextLabel.new(); cr.name = "CreditsText"; cr.custom_minimum_size = Vector2(500, 280)
	cr.scroll_active = true
	cr.text = FileAccess.get_file_as_string("res://CREDITS.txt") if FileAccess.file_exists("res://CREDITS.txt") else "Credits file missing."
	p.add_child(cr)

	var close := Button.new(); close.text = "Close"; close.name = "Close"
	close.pressed.connect(func(): close_requested.emit())
	v.add_child(close)

var tabs: TabContainer
var _v: VBoxContainer

## ---------- the SETUP WIZARD in this panel (friends-1103, setup_wizard.gd) ----------
## The wizard takes the panel's place (title, tabs and Close hide) — same laser, keyboard and scrolling. It ends with
## Finish or Skip setup; the tabs come back and the panel closes (the rig/desktop then joins if a join was waiting).
signal wizard_ended(skipped: bool)
var wizard: Control

func start_wizard(vr: bool) -> void:
	if wizard and is_instance_valid(wizard): return
	close_transient()
	for c in _v.get_children(): c.visible = false
	wizard = load("res://scripts/setup_wizard.gd").new(vr)
	wizard.host = self
	_v.add_child(wizard)
	wizard.ended.connect(func(sk: bool):
		_v.remove_child(wizard); wizard.queue_free(); wizard = null
		for c in _v.get_children(): c.visible = true
		wizard_ended.emit(sk)
		close_requested.emit())

func start_wizard_vr() -> void: start_wizard(true)

func wizard_on() -> bool:
	return wizard != null and is_instance_valid(wizard)

## this menu is on the VR panel (a SubViewport inside the XR rig), not the desktop overlay
func _in_vr() -> bool:
	return get_viewport() != get_tree().root

## a tab = a ScrollContainer (named for the tab) holding the page's VBox — long pages scroll instead of growing the
## panel past its viewport (they were clipped off the bottom in VR)
func _page(tabs_: TabContainer, name_: String) -> VBoxContainer:
	var sc := ScrollContainer.new(); sc.name = name_
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.get_v_scroll_bar().custom_minimum_size.x = 14
	tabs_.add_child(sc)
	var page := VBoxContainer.new(); page.name = name_ + "Page"
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 10)
	sc.add_child(page)
	return page

## ---------- scrolling (VR right stick → scroll_at; laser trigger-drag → _input) ----------
## Every scrollable thing is driven through its vertical ScrollBar (a ScrollContainer's or a RichTextLabel's), so the page,
## the credits text and anything added later scroll the same way. Under the laser the INNERMOST one that can still move
## in that direction takes it (at its end the next one out does — like a phone).
var _acc := {}                                   ## bar instance id → float position (sub-pixel stick steps add up)

static func _can_scroll(b: ScrollBar) -> bool:
	return b != null and b.max_value - b.page > 0.5

## the scrollbars of everything scrollable under `pos` (viewport coords) in the open tab, innermost first
func _bars_at(pos: Vector2) -> Array:
	var out := []
	var root_c := _scroll_root()
	if root_c == null: return out
	var cands: Array = [root_c] + root_c.find_children("*", "ScrollContainer", true, false) + root_c.find_children("*", "RichTextLabel", true, false)
	var hits := []
	for c in cands:
		var cc := c as Control
		if cc == null or not cc.is_visible_in_tree() or not cc.get_global_rect().has_point(pos): continue
		var b: ScrollBar = cc.get_v_scroll_bar() if cc.has_method("get_v_scroll_bar") else null
		if _can_scroll(b): hits.append([cc, b])
	hits.sort_custom(func(a, b): return a[0].get_path().get_name_count() > b[0].get_path().get_name_count())   # deepest first
	for h in hits: out.append(h[1])
	return out

func _bar_set(b: ScrollBar, v: float) -> float:
	var mx: float = maxf(0.0, b.max_value - b.page)
	var f := clampf(v, b.min_value, mx)
	_acc[b.get_instance_id()] = f
	b.value = roundf(f)
	return f

func _bar_pos(b: ScrollBar) -> float:
	var f: float = _acc.get(b.get_instance_id(), b.value)
	return f if absf(f - b.value) < 1.0 else b.value

## what scrolls: the wizard's page while it's up, else the open tab
func _scroll_root() -> Control:
	if wizard_on(): return wizard.page_scroll
	return tabs.get_current_tab_control() if tabs else null

## scroll whatever is under `pos` by `px` layout pixels (+ = further down); returns true if something moved
func scroll_at(pos: Vector2, px: float) -> bool:
	for b in _bars_at(pos):
		var before := _bar_pos(b)
		var want := before + px
		# (menu7b-1118) the laser on an OPEN dropdown scrolls through its LIST and stops at the list's ends — the last choice at the
		# view's bottom, the button at its top — instead of running the page past it (xr/menu M9f: one stick push carried the
		# avatar list's last choice from just below the view to above it). Already outside that span ⇒ only moves toward it.
		if _open_dd and is_instance_valid(_open_dd) and _open_dd.open and _open_dd.hit(pos):
			var sc := _open_dd.scroller()
			if sc and sc.get_v_scroll_bar() == b:
				var span: Vector2 = _open_dd.scroll_span(sc)
				want = clampf(want, minf(minf(span.x, span.y), before), maxf(maxf(span.x, span.y), before))
		if absf(_bar_set(b, want) - before) > 0.001: return true
	return false

## (kept for callers without a point) scroll the open tab's page
func scroll_by(px: float) -> int:
	var sc := tabs.get_current_tab_control() as ScrollContainer if tabs else null
	if sc == null: return -1
	_bar_set(sc.get_v_scroll_bar(), _bar_pos(sc.get_v_scroll_bar()) + px)
	return sc.scroll_vertical

## close the transient bits (an open dropdown, a text field's focus ⇒ the VR keyboard) — the rig calls this on menu close
func close_transient() -> void:
	_close_dd(); end_text()

func end_text() -> void:
	var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f is LineEdit: f.release_focus()

func _close_dd() -> void:
	if _open_dd and is_instance_valid(_open_dd): _open_dd.set_open(false)
	_open_dd = null

const DRAG_START_PX := 20.0                ## viewport px of vertical laser travel (trigger held) before it's a scroll, not a click
var _open_dd: Dropdown
var _swallow_t := false                    ## this press closed a dropdown (a click OUTSIDE it): eat its touch …
var _swallow_m := false                    ## … and its mouse half (XR Tools sends both, touch first)
var _swallow_next_m := false
var _drag_bar: ScrollBar                    ## a trigger press on something scrollable: maybe a drag-scroll
var _drag_from := Vector2.ZERO
var _drag_y0 := 0.0
var _dragging := false

## events reach this via the panel's SubViewport (XR Tools pushes a touch AND a mouse event per laser press) or the
## desktop overlay. Click OUTSIDE an open dropdown = close it (and the click goes nowhere — no accidental pick behind it).
## Trigger held + laser moved up/down ≥ DRAG_START_PX on a page = drag-scroll; the press under it is cancelled
## (NOTIFICATION_DRAG_BEGIN clears a BaseButton's press attempt — measured in a bare probe 10-29) so a drag never clicks.
func _input(e: InputEvent) -> void:
	if not is_visible_in_tree(): return
	if rebinding != "" and _rebind_input(e): return                # (deskctl-1111) Controls: the next key / button IS the new key
	var st := e as InputEventScreenTouch
	var mb := e as InputEventMouseButton
	if mb and mb.button_index != MOUSE_BUTTON_LEFT: mb = null
	if st and st.index != 0: st = null
	if st or mb:
		var down: bool = st.pressed if st else mb.pressed
		var pos: Vector2 = st.position if st else mb.position
		if down:
			if st or not _swallow_next_m:
				if _open_dd and is_instance_valid(_open_dd) and _open_dd.open and not _open_dd.hit(pos):
					_close_dd()
					if st: _swallow_t = true; _swallow_next_m = true
					else: _swallow_m = true
					get_viewport().set_input_as_handled(); return
			elif mb and _swallow_next_m:
				_swallow_next_m = false; _swallow_m = true
				get_viewport().set_input_as_handled(); return
			if mb: _drag_begin(pos)
		else:
			if st and _swallow_t:
				_swallow_t = false; _swallow_next_m = false; get_viewport().set_input_as_handled(); return
			if mb and _swallow_m:
				_swallow_m = false; get_viewport().set_input_as_handled(); return
			if mb: _drag_bar = null; _dragging = false
		return
	if _swallow_t or _swallow_m:
		if e is InputEventMouseMotion or e is InputEventScreenDrag: get_viewport().set_input_as_handled()
		return
	var mm := e as InputEventMouseMotion
	if mm and _drag_bar and is_instance_valid(_drag_bar) and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
		if not _dragging and absf(mm.position.y - _drag_from.y) >= DRAG_START_PX:
			_dragging = true
			propagate_notification(NOTIFICATION_DRAG_BEGIN)        # cancel the button / checkbox the press began on
		if _dragging:
			var k: float = maxf(0.01, get_global_transform().get_scale().y)
			_bar_set(_drag_bar, _drag_y0 - (mm.position.y - _drag_from.y) / k)

func _drag_begin(pos: Vector2) -> void:
	_drag_bar = null; _dragging = false
	var bars := _bars_at(pos)
	if bars.is_empty(): return
	var root_c := _scroll_root()
	for b in bars: if (b as Control).get_global_rect().has_point(pos): return     # a scrollbar drags itself
	for sl in root_c.find_children("*", "Slider", true, false):                  # a slider's own drag wins
		if (sl as Control).is_visible_in_tree() and (sl as Control).get_global_rect().has_point(pos): return
	_drag_bar = bars[0]; _drag_from = pos; _drag_y0 = _bar_pos(_drag_bar)

func _dd() -> Dropdown:
	var o := Dropdown.new()
	o.opened.connect(func():
		if _open_dd and is_instance_valid(_open_dd) and _open_dd != o: _open_dd.set_open(false)
		_open_dd = o)
	return o

## IN-PANEL DROPDOWN — replaces OptionButton (Zeke 10-29, headset: "I have to HOLD the trigger to keep a dropdown open;
## let go and it closes — I picked an avatar by accident"). Root cause (sim + bare probe 10-29, Godot 4.7.2): an
## OptionButton opens its PopupMenu (a separate embedded Window) on PRESS, and XR Tools' Viewport2Din3D sends every laser
## press TWICE — a ScreenTouch then a MouseButton. The touch-down opens the popup, the mouse-down of the SAME pull lands
## outside it and closes it again, and the popup's release logic keys off the real mouse mask (always 0 for pushed
## events) — so it lived only as long as the press stream happened to keep it. This one is plain Buttons inside the page
## (they fire once per pull, on release): click = open, it stays open, click a choice = pick it, click outside = close.
## Same API the menu used: add_item / selected / select / get_item_text / item_count / item_selected.
class Dropdown extends Button:
	signal item_selected(index: int)
	signal opened
	var items: Array[String] = []
	var selected := -1: set = _set_selected
	var open := false
	var item_count: int:
		get: return items.size()
	var list: PanelContainer                ## shown full-width UNDER this dropdown's row while open
	var _grid: GridContainer

	func _init() -> void:
		alignment = HORIZONTAL_ALIGNMENT_LEFT; clip_text = true
		icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		custom_minimum_size = Vector2(200, 30); size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list = PanelContainer.new(); list.visible = false
		var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.12, 0.09, 0.19, 0.98)
		sb.border_color = ACCENT; sb.set_border_width_all(1); sb.set_corner_radius_all(8); sb.set_content_margin_all(6)
		list.add_theme_stylebox_override("panel", sb)
		_grid = GridContainer.new(); _grid.add_theme_constant_override("h_separation", 6); _grid.add_theme_constant_override("v_separation", 4)
		list.add_child(_grid)
		pressed.connect(func(): set_open(not open))

	func _ready() -> void:
		icon = get_theme_icon("arrow", "OptionButton")
		var row := get_parent()
		if list.get_parent() == null and row and row.get_parent():        # the list goes right after my row in the page
			var page := row.get_parent()
			page.add_child(list); page.move_child(list, row.get_index() + 1)

	func _exit_tree() -> void:
		if is_queued_for_deletion() and is_instance_valid(list): list.queue_free()

	func add_item(t: String) -> void:
		var i := items.size(); items.append(t)
		var b := Button.new(); b.name = "item%d" % i; b.text = t; b.clip_text = true
		b.custom_minimum_size = Vector2(0, 32); b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): _pick(i))
		_grid.add_child(b)
		_grid.columns = 1 if items.size() <= 6 else (2 if items.size() <= 14 else 3)
		if selected < 0: selected = 0
		else: _refresh()

	func get_item_text(i: int) -> String: return items[i] if i >= 0 and i < items.size() else ""
	func set_item_disabled(i: int, off: bool) -> void:   ## (powersfw-1110) a choice I can't have right now (greyed, can't be picked)
		var b = _grid.get_node_or_null("item%d" % i) if _grid else null
		if b is Button: b.disabled = off
	func is_item_disabled(i: int) -> bool:
		var b = _grid.get_node_or_null("item%d" % i) if _grid else null
		return b is Button and b.disabled
	func select(i: int) -> void: selected = i

	func _set_selected(i: int) -> void:
		selected = i; _refresh()

	func _refresh() -> void:
		text = get_item_text(selected)
		for b in _grid.get_children():
			var on: bool = b.name == "item%d" % selected
			if on: b.add_theme_color_override("font_color", ACCENT)
			else: b.remove_theme_color_override("font_color")

	func _pick(i: int) -> void:
		selected = i; set_open(false)
		item_selected.emit(i)

	func set_open(on: bool) -> void:
		if open == on: return
		open = on; list.visible = on
		if on:
			opened.emit()
			var sc := get_parent()
			while sc and not (sc is ScrollContainer): sc = sc.get_parent()
			if sc: _show_in.call_deferred(sc)

	## scroll so as much of the open list shows as fits — but never past my own head (the button stays in view)
	func _show_in(sc: ScrollContainer) -> void:
		await get_tree().process_frame                      # (the list's size exists after one layout pass)
		if not open or not is_instance_valid(sc) or sc.get_child_count() == 0: return
		var span := scroll_span(sc)
		sc.scroll_vertical = roundi(minf(maxf(sc.scroll_vertical, span.y), span.x))

	## the page ScrollContainer I live in (null = none)
	func scroller() -> ScrollContainer:
		var sc := get_parent()
		while sc and not (sc is ScrollContainer): sc = sc.get_parent()
		return sc as ScrollContainer

	## (menu7b-1118) the page scroll values that frame me while open: x = my button at the view's top, y = my list's last row at
	## the view's bottom (x < y when the list is taller than the view). _show_in and the stick scroll (scroll_at) both use it.
	func scroll_span(sc: ScrollContainer) -> Vector2:
		if not is_instance_valid(sc) or sc.get_child_count() == 0: return Vector2(sc.scroll_vertical, sc.scroll_vertical)
		var page := sc.get_child(0) as Control
		var k: float = maxf(0.01, page.get_global_transform().get_scale().y)
		var top: float = (get_global_rect().position.y - page.get_global_rect().position.y) / k
		var bottom: float = (list.get_global_rect().end.y - page.get_global_rect().position.y) / k
		return Vector2(top - 4.0, bottom - sc.size.y + 4.0)

	## a point (viewport coords) on me or my open list — only the part the page's scroll view actually shows (a click on
	## the tab bar over my scrolled-away rect is OUTSIDE: it closes me, it doesn't switch tabs behind an open list)
	func hit(p: Vector2) -> bool:
		var sc := get_parent()
		while sc and not (sc is ScrollContainer): sc = sc.get_parent()
		if sc and not (sc as Control).get_global_rect().has_point(p): return false
		return get_global_rect().has_point(p) or (list.visible and list.get_global_rect().has_point(p))

## ---------- (client-load-1102) GPU / PRESET / RENDERER + the DEBUG tab ----------
const PRESET_ITEMS := ["auto", "low", "medium", "high", "ultra", "custom"]
const RENDERER_LABELS := {"auto": "Auto (Vulkan)", "vulkan": "Vulkan", "d3d12": "DirectX 12"}
func _graphics_head(p: Control) -> void:
	var g: Dictionary = Settings.gpu
	var info := Label.new(); info.name = "GpuInfo"; info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.custom_minimum_size = Vector2(500, 0); info.add_theme_color_override("font_color", Color(0.8, 0.78, 0.9))
	info.text = "GPU: %s · %s · recommended: %s" % [g.get("name", RenderingServer.get_video_adapter_name()),
		RenderingServer.get_current_rendering_driver_name(), Settings.get_value("graphics", "auto_pick")]
	p.add_child(info)
	_option(p, "Quality preset", "graphics", "preset", PRESET_ITEMS)
	if OS.get_name() == "Windows":
		var h := _row(p, "Renderer (next start)")
		var o := _dd(); o.name = "dd_graphics_renderer"
		var ids: Array = GpuProfile.RENDERERS
		for id in ids: o.add_item(RENDERER_LABELS[id])
		o.selected = maxi(ids.find(str(Settings.get_value("graphics", "renderer"))), 0)
		o.item_selected.connect(func(i: int): Settings.set_value("graphics", "renderer", ids[i]))
		h.add_child(o)
		_widgets["graphics/renderer"] = [o, ids]
		if Settings.renderer_note != "":
			var n := Label.new(); n.text = "⚠ " + Settings.renderer_note; n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			n.custom_minimum_size = Vector2(500, 0); n.add_theme_color_override("font_color", Color(1.0, 0.8, 0.5)); p.add_child(n)

func _debug_page(p: Control) -> void:
	var txt := Label.new(); txt.name = "DebugText"; txt.add_theme_font_size_override("font_size", 13)
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; txt.custom_minimum_size = Vector2(500, 0)
	p.add_child(txt)
	var h := HBoxContainer.new(); p.add_child(h)
	var show := Button.new(); show.name = "DebugToggle"; show.text = "Show / hide debug panel (F9)"
	show.pressed.connect(func(): if ClientDebug.instance: ClientDebug.instance.toggle())
	var cp := Button.new(); cp.name = "DebugCopy"; cp.text = "Copy diagnostics for Iris (F10)"
	cp.pressed.connect(func(): if ClientDebug.instance: ClientDebug.instance.copy_diagnostics())
	h.add_child(show); h.add_child(cp)
	var tm := Timer.new(); tm.wait_time = 1.0; tm.autostart = true; p.add_child(tm)
	var upd := func(): if txt.is_visible_in_tree(): txt.text = "\n".join(ClientDebug.status_lines(false))
	tm.timeout.connect(upd); upd.call()

## ---------- (bugreport-1105) REPORT A BUG: what happened + category + screenshot toggle → bug_report.gd → the server ----------
## The text field is a LineEdit like every other one here, so in VR the VR keyboard comes up with its focus (text_focus).
func _bug_page(p: Control) -> void:
	var BR := preload("res://scripts/bug_report.gd")
	var what := LineEdit.new(); what.name = "BugText"; what.placeholder_text = "What happened? (e.g. the door went through the wall)"
	what.max_length = BR.MAX_TEXT; what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	what.text_submitted.connect(func(_t: String): what.release_focus.call_deferred())   # Enter = done (the VR keyboard closes)
	what.focus_entered.connect(func(): text_focus.emit(true))
	what.focus_exited.connect(func(): text_focus.emit(false))
	p.add_child(what)
	var h := _row(p, "Category")
	var cat := _dd(); cat.name = "BugCategory"
	for c in BR.CATEGORIES: cat.add_item(c)
	cat.selected = 0
	h.add_child(cat)
	var shot := CheckBox.new(); shot.name = "BugShot"; shot.text = "Include a small screenshot of my view"; shot.button_pressed = true
	p.add_child(shot)
	var send := Button.new(); send.name = "BugSend"; send.text = "Send report"
	p.add_child(send)
	var st := Label.new(); st.name = "BugStatus"; st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; st.custom_minimum_size = Vector2(500, 0)
	p.add_child(st)
	var info := Label.new(); info.name = "BugWhat"; info.text = BR.WHAT; info.add_theme_font_size_override("font_size", 12)
	info.add_theme_color_override("font_color", Color(0.7, 0.66, 0.8))
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; info.custom_minimum_size = Vector2(500, 0)
	p.add_child(info)
	var br = get_node_or_null("/root/Net/BugReport")
	if br: br.result.connect(func(t: String):
		if is_instance_valid(st): st.text = t
		if t.begins_with("Report sent") and is_instance_valid(what): what.text = "")
	send.pressed.connect(func():
		var b = get_node_or_null("/root/Net/BugReport")
		if b == null: st.text = "Not sent: reporting isn't available here."; return
		end_text()
		b.file(what.text, cat.get_item_text(cat.selected), shot.button_pressed))

## a widget follows its setting when something else changes it (a preset moves the sliders; auto quality doesn't — it's live only)
var _widgets := {}                        ## "section/key" -> [widget, items | step | null]
func _on_setting_changed(s: String, k: String, v: Variant) -> void:
	var w: Array = _widgets.get(s + "/" + k, [])
	if w.is_empty() or not is_instance_valid(w[0]): return
	var n = w[0]
	if n is HSlider:
		n.set_value_no_signal(float(v))
		var lb = n.get_meta("val", null)
		if lb: lb.text = _fmt(float(v), n.step)
	elif n is CheckBox: n.set_pressed_no_signal(bool(v))
	elif n is Dropdown: n.selected = int(v) if w[1] == null else maxi((w[1] as Array).find(v), 0)

## (u7a-ui-1115, Zeke 11-15 22:4x: "from Audio on, half the page is cut off / off-centre") EVERYTHING ON A PAGE FITS THE PANEL.
## Root cause: a row label (fixed 220 px) or a CheckBox did NOT wrap, so its min width was its whole text — "Stage strobes
## (photosensitivity: gentle = ≤ 3 flashes/s)", "Physical holding (…)", "Auto quality (…)", the Powers row (power + flight on
## one line) — and the page's min width grew past the 600 × 428 VR layout; the panel grew to the RIGHT of its viewport and
## the right part (the Invulnerable cheat on Powers) was off the texture. You / Online / Comfort had no text that long.
## Now row labels + checkboxes wrap; unit/settings_fit7a_unit checks every tab's content against PAGE_W.
const ROW_LABEL_W := 220.0
const PAGE_W := 600.0                      ## the VR layout's width (rig_xr _scale_menu) — the desktop overlay uses the same
func _row(parent: Control, label: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := Label.new(); l.text = label; l.custom_minimum_size = Vector2(ROW_LABEL_W, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	parent.add_child(h)
	return h

func _slider(parent: Control, label: String, s: String, k: String, lo: float, hi: float, step: float) -> void:
	var h := _row(parent, label)
	var sl := HSlider.new()
	sl.min_value = lo; sl.max_value = hi; sl.step = step
	sl.value = float(Settings.get_value(s, k))
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.custom_minimum_size = Vector2(200, 28)
	var val := Label.new(); val.custom_minimum_size = Vector2(56, 0)
	val.text = _fmt(sl.value, step)
	sl.value_changed.connect(func(x: float):
		val.text = _fmt(x, step)
		Settings.set_value(s, k, x))
	h.add_child(sl); h.add_child(val)
	sl.set_meta("val", val); _widgets[s + "/" + k] = [sl, step]

func _fmt(x: float, step: float) -> String:
	return str(int(round(x))) if step >= 1.0 else ("%.2f" % x)

## (d7a-body-1115, Zeke D7 answer 11) BODY SIZE: the torso the avatar mapping uses (body_model.gd) — from height + weight (AUTO,
## ANSUR fit) or a picked shirt size XS–XXL (BONELAB-style: the size alone sets the torso). The weight slider above stays in kg (the
## scale's own key); a line under it says it in the player's units, and what torso that makes.
var _size_note: Label
func _body_size_rows(p: Control) -> void:
	_option(p, "Body size (torso)", "profile", "body_size", BodyModel.SIZES, false, ["Auto (height + weight)", "XS", "S", "M", "L", "XL", "XXL"])
	_size_note = Label.new(); _size_note.name = "lbl_body_size"; _size_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_size_note.add_theme_font_size_override("font_size", 13)
	p.add_child(_size_note)
	_update_size_note()
	Settings.changed.connect(func(sec, key, _v):
		if sec == "profile" and key in ["weight_kg", "body_size", "height_m", "units"]: _update_size_note())

func _update_size_note() -> void:
	if not is_instance_valid(_size_note): return
	var kg = Settings.get_value("profile", "weight_kg"); var sz = Settings.get_value("profile", "body_size")
	_size_note.text = BodyModel.size_text(float(Settings.get_value("profile", "height_m")), float(kg) if kg != null else 0.0, str(sz) if sz != null else "AUTO", str(Settings.get_value("profile", "units")))

func _check(parent: Control, label: String, s: String, k: String) -> void:
	var c := CheckBox.new(); c.text = label; c.name = "ck_%s_%s" % [s, k]
	_wrap(c)
	c.button_pressed = bool(Settings.get_value(s, k))
	c.toggled.connect(func(on: bool): Settings.set_value(s, k, on))
	parent.add_child(c)
	_widgets[s + "/" + k] = [c, null]

## MICROPHONE: which input my voice comes from (ears8c-1121). "Auto" = the HEADSET's mic while in VR (by name: the Oculus
## virtual audio device, SteamVR, Virtual Desktop…), else Windows' default — and re-picked after a headset sleep or when
## devices come and go (voice.gd choose_input). "Windows default" = always follow Windows. A device name = pin it.
## The old setting value "Default" means Auto. mic_pick_items() is pure (unit/voice_micpick_unit.gd).
static func mic_pick_items(devs: PackedStringArray) -> Array:
	var items := [["Auto (headset mic in VR)", "auto"], ["Windows default", "system"]]
	for d in devs:
		if d != "Default": items.append([d, d])
	return items

static func mic_pick_index(items: Array, value: String) -> int:
	if value == "" or value == "Default": value = "auto"
	for i in items.size():
		if items[i][1] == value: return i
	return 0

func _mic_row(parent: Control) -> void:
	var h := _row(parent, "Microphone")
	var o := _dd(); o.name = "dd_audio_mic_device"
	var items := mic_pick_items(AudioServer.get_input_device_list())
	for it in items: o.add_item(it[0])
	o.selected = mic_pick_index(items, str(Settings.get_value("audio", "mic_device")))
	o.item_selected.connect(func(i: int): Settings.set_value("audio", "mic_device", items[i][1]))
	h.add_child(o)

## DJ LINE-IN: pick the input your music plays into (a loopback like VB-Cable / Stereo Mix, or your interface),
## then ON AIR streams it to everyone through the temple speakers. Your voice mic pauses while you're on air.
func _dj_row(parent: Control) -> void:
	var h := _row(parent, "DJ line-in")
	var o := _dd(); o.name = "dd_audio_dj_device"
	var devs := AudioServer.get_input_device_list()
	for d in devs: o.add_item(d)
	o.selected = max(devs.find(str(Settings.get_value("audio", "dj_device"))), 0)
	h.add_child(o)
	o.add_item("Ableton (ReaStream plugin)")                 # the last entry = the plugin, not an input device
	if str(Settings.get_value("audio", "dj_device")) == "reastream": o.selected = devs.size()
	o.item_selected.connect(func(i: int): Settings.set_value("audio", "dj_device", "reastream" if i >= devs.size() else devs[i]))
	var b := Button.new(); b.toggle_mode = true; b.text = "ON AIR"; b.button_pressed = DJ.on_air
	b.toggled.connect(func(on: bool):
		if not on: DJ.stop(); return
		var err: String = DJ.go_live_reastream() if o.selected >= devs.size() else DJ.go_live_line(devs[o.selected])
		if err != "": b.set_pressed_no_signal(false); push_warning(err))
	h.add_child(b)

func _option(parent: Control, label: String, s: String, k: String, items: Array, by_index := false, labels := []) -> void:
	var h := _row(parent, label)
	var o := _dd(); o.name = "dd_%s_%s" % [s, k]
	for i in items.size(): o.add_item(str(labels[i]) if i < labels.size() else str(items[i]))   # labels: what it SAYS (items = what's saved)
	var cur = Settings.get_value(s, k)
	o.selected = int(cur) if by_index else max(items.find(cur), 0)
	o.item_selected.connect(func(i: int): Settings.set_value(s, k, i if by_index else items[i]))
	h.add_child(o)
	_widgets[s + "/" + k] = [o, null if by_index else items]

func _text(parent: Control, label: String, s: String, k: String) -> void:
	var h := _row(parent, label)
	var e := LineEdit.new(); e.name = "le_%s_%s" % [s, k]; e.text = str(Settings.get_value(s, k))
	e.max_length = 24; e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_submitted.connect(func(t: String):
		Settings.set_value(s, k, t.strip_edges())
		e.release_focus.call_deferred())                           # Enter = done (the VR keyboard closes with the focus)
	e.focus_entered.connect(func(): text_focus.emit(true))
	e.focus_exited.connect(func():
		Settings.set_value(s, k, e.text.strip_edges())
		text_focus.emit(false))
	h.add_child(e)

## ---------- Build tab (live building: see build.gd) ----------
var _sel_label: Label
var _fix_btn: Button
func _build_page(p: VBoxContainer) -> void:
	p.add_theme_constant_override("separation", 6)
	var make := HFlowContainer.new(); p.add_child(make)
	var l := Label.new(); l.text = "Make:"; make.add_child(l)
	for k in ["box", "plank", "beam", "panel", "cylinder", "ball"]:
		make.add_child(_btn(k.capitalize(), func(): _spawn(k)))
	var cols := HFlowContainer.new(); p.add_child(cols)
	for hex in Build.PALETTE:
		var b := Button.new(); b.custom_minimum_size = Vector2(30, 26)
		var sb := StyleBoxFlat.new(); sb.bg_color = Color(hex); sb.set_corner_radius_all(5)
		for st in ["normal", "hover", "pressed"]: b.add_theme_stylebox_override(st, sb)
		b.pressed.connect(func():
			Build.color = Color(hex)
			if Build.selected_id() != "": Build.op("edit", {"id": Build.selected_id(), "c": hex}))
		cols.add_child(b)
	var mrow := _row(p, "Material")
	var ob := _dd(); ob.name = "dd_build_material"
	for m in Build.MATERIALS: ob.add_item(m)
	ob.item_selected.connect(func(i):
		Build.material = Build.MATERIALS[i]
		if Build.selected_id() != "": Build.op("edit", {"id": Build.selected_id(), "m": Build.MATERIALS[i]}))
	mrow.add_child(ob)
	_sel_label = Label.new(); p.add_child(_sel_label)
	var acts := HFlowContainer.new(); p.add_child(acts)
	acts.add_child(_btn("Pick nearest", func(): _pick_nearest()))
	acts.add_child(_btn("Bigger", func(): _edit({"scale": Vector3.ONE * 1.25})))
	acts.add_child(_btn("Smaller", func(): _edit({"scale": Vector3.ONE * 0.8})))
	acts.add_child(_btn("Longer", func(): _edit({"scale": Vector3(1.0, 1.0, 1.0) + _long_axis() * 0.25})))
	acts.add_child(_btn("Shorter", func(): _edit({"scale": Vector3(1.0, 1.0, 1.0) - _long_axis() * 0.2})))
	_fix_btn = _btn("Fix in place", func(): _toggle_fix()); acts.add_child(_fix_btn)
	acts.add_child(_btn("Glue to nearest", func():
		var b := Build.nearest_to_selected()
		if b != "": Build.op("glue", {"a": Build.selected_id(), "b": b})))
	acts.add_child(_btn("Split", func(): _edit_op("split")))
	acts.add_child(_btn("Copy", func(): _edit_op("copy")))
	acts.add_child(_btn("Delete", func(): _edit_op("delete")))
	var pen := HFlowContainer.new(); p.add_child(pen)
	var pc := CheckButton.new(); pc.text = "Pen (draw in the air or on anything)"; pc.button_pressed = Build.pen
	pc.toggled.connect(func(on): Build.pen = on); pen.add_child(pc)
	pen.add_child(_btn("Thin", func(): Build.pen_width = 0.006))
	pen.add_child(_btn("Medium", func(): Build.pen_width = 0.012))
	pen.add_child(_btn("Thick", func(): Build.pen_width = 0.03))
	pen.add_child(_btn("Undo stroke", func(): Build.op("unstroke", {})))
	var pd := CheckButton.new(); pd.text = "Physics debug (who owns what, velocities, holds)"; pd.button_pressed = PhysDebug.on
	pd.toggled.connect(func(on): PhysDebug.toggle(on)); pen.add_child(pd)
	pen.add_child(_btn("Clear my drawings", func(): Build.op("clear_strokes", {})))
	var help := Label.new(); help.add_theme_font_size_override("font_size", 12)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # (tf7b-1116) the one-line help made the Build page 616 px > the 600-px VR layout
	help.text = "Desktop: 1-6 make · E grab/select · Z fix/unfix · G glue · N copy · X delete · [ ] size · P pen (hold click)\nVR: grab to select · pen on ⇒ right trigger draws"
	p.add_child(help)
	Build.changed.connect(_refresh_sel); _refresh_sel()

## (u7a) a page-level checkbox / button wraps its text inside the page instead of widening it
static func _wrap(b: Button) -> Button:
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b

func _btn(t: String, f: Callable) -> Button:
	var b := Button.new(); b.text = t; b.pressed.connect(f); return b

func _refresh_sel() -> void:
	if not _sel_label: return
	var id := Build.selected_id()
	if id == "": _sel_label.text = "Selected: nothing (grab a piece, or Pick nearest)"; _fix_btn.text = "Fix in place"; return
	var spec: Dictionary = Build.pieces.get(id, {})
	var parts: int = spec.get("parts", []).size()
	_sel_label.text = "Selected: %s — %d part%s, %.1f kg%s" % [id, parts, "" if parts == 1 else "s", Build.selected.mass, " (fixed)" if spec.get("fixed", false) else ""]
	_fix_btn.text = "Unfix" if spec.get("fixed", false) else "Fix in place"

func _player_head() -> Transform3D:
	var pl = Net.world.player if Net.world else null
	return pl.get_pose()["head"] if pl else Transform3D()

func _spawn(kind: String) -> void:
	var h := _player_head(); var f := -h.basis.z; f.y = 0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	Build.spawn(kind, Transform3D(Basis(Vector3.UP, atan2(-f.x, -f.z)), h.origin + f * 0.7 + Vector3(0, -0.2, 0)))

func _pick_nearest() -> void:
	var pl = Net.world.player if Net.world else null
	if pl == null: return
	Build.select_nearest(pl.get_pose()["right"].origin, 1.5) or Build.select_nearest(_player_head().origin, 2.5)

func _edit(d: Dictionary) -> void:
	if Build.selected_id() == "": return
	d["id"] = Build.selected_id(); Build.op("edit", d)

func _edit_op(name_: String) -> void:
	if Build.selected_id() == "": return
	Build.op(name_, {"id": Build.selected_id()})

func _toggle_fix() -> void:
	var id := Build.selected_id()
	if id == "": return
	Build.op("edit", {"id": id, "fixed": not Build.pieces.get(id, {}).get("fixed", false)})

## the selected piece's longest axis (piece frame) — what Longer/Shorter stretch
func _long_axis() -> Vector3:
	var spec: Dictionary = Build.pieces.get(Build.selected_id(), {})
	if spec.is_empty() or spec.parts.size() != 1: return Vector3(0, 1, 0)
	var sz := Vector3(spec.parts[0].s[0], spec.parts[0].s[1], spec.parts[0].s[2])
	if spec.parts[0].k == "cylinder": return Vector3(0, 1, 0)
	if sz.x >= sz.y and sz.x >= sz.z: return Vector3(1, 0, 0)
	return Vector3(0, 1, 0) if sz.y >= sz.z else Vector3(0, 0, 1)

## ---------- Powers tab (powers.gd, 10-25): pick your superpower; hosts give powers to people ----------
func _powers_page(p: VBoxContainer) -> void:
	var pw = Net.powers
	var h := _row(p, "My power")
	var all_ids: Array = pw.LIST.keys()
	var ids: Array = all_ids.filter(func(id): return not pw.Registry.is_addon(id))   # (flystack-1110) ONE main power …
	var o := _dd(); o.name = "dd_powers_power"
	for id in ids: o.add_item(pw.label(id))
	o.selected = max(ids.find(pw.mine()), 0)
	o.item_selected.connect(func(i: int): pw.pick(ids[i]))
	h.add_child(o)
	var fb := CheckBox.new(); fb.name = "cb_powers_flight"; fb.text = "+ " + pw.label(pw.FLIGHT) + " (with any power)"   # … + the flight add-on
	fb.button_pressed = pw.flies_mine(); fb.toggled.connect(func(on: bool): if on != pw.flies_mine(): pw.set_flight(on))
	p.add_child(_wrap(fb))                                         # (u7a) its OWN line: beside the power list it pushed the page wide
	var desc := Label.new(); desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; desc.custom_minimum_size = Vector2(500, 0)
	p.add_child(desc)
	_option(p, "Web style", "comfort", "web_mode", ["swing", "pull"])
	_option(p, "Earth jump", "powers", "earth_jump", ["launch", "shove"], false, ["Launch (set speed)", "Shove (the pillar pushes)"])   # (7A, Zeke 11-16 12:5x)
	var pol := Label.new(); pol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; p.add_child(pol)
	var admin_box := VBoxContainer.new(); p.add_child(admin_box)
	var refresh := func():
		var mine: String = pw.mine()
		for i in ids.size(): o.set_item_disabled(i, not pw.may_pick(ids[i]))   # (powersfw-1110) only what the server's open/grants let me have
		o.select(max(ids.find(mine), 0))
		fb.set_pressed_no_signal(pw.flies_mine()); fb.disabled = not pw.may_pick(pw.FLIGHT) and not pw.flies_mine()
		desc.text = str(pw.LIST.get(mine, {}).get("desc", ""))
		if pw.flies_mine(): desc.text = (desc.text + "\n\n" if mine != "" else "") + "Flight: " + str(pw.LIST[pw.FLIGHT].desc)
		if not Net.online(): pol.text = "Offline: every power is yours."
		else: pol.text = "On this server: " + ("anyone may use any power." if pw.open else "only hosts and people a host gives a power to.")
		for c in admin_box.get_children(): c.queue_free()
		# (dec6c-1114, Zeke 21:0x) the INVULNERABLE cheat: per player, default off, server-authoritative (damage.gd
		# invuln_server). Gated like the other host cheats (make_day/night): offline always, online hosts only.
		if Net.damage and (not Net.online() or Net.is_admin):
			var ib := CheckBox.new(); ib.name = "cb_cheat_invulnerable"; ib.text = "Invulnerable (cheat — no damage to me)"
			ib.button_pressed = Net.damage.is_invulnerable(); admin_box.add_child(_wrap(ib))
			ib.toggled.connect(func(on: bool): Net.damage.set_invulnerable(on))
			# (d7c-small-1115, Zeke VR 11-14 23:14:44) FALL DAMAGE on/off, right beside it: default ON; off = a cheat (damage.gd
			# nofall_server — the same host gate). (int7d-1117) it switches 7A's server fall damage (> 3 m, > 6 m with earth; damage.gd _fall_tick).
			var fb2 := CheckBox.new(); fb2.name = "cb_fall_damage"; fb2.text = "Fall damage (off = cheat)"
			fb2.button_pressed = Net.damage.fall_damage_on(); admin_box.add_child(fb2)
			fb2.toggled.connect(func(on: bool): Net.damage.set_fall_damage(on))
		# (d7c-ammo-1115, Zeke 11-14 22:13 "an INFINITE AMMO toggle in the menu, like the Invulnerable cheat (same place + same
		# gating)") per player, default off, server-authoritative (ammo.gd inf_server). Offline always, online hosts only.
		# (d7b-ready-1115 merge) sits right AFTER int6c's Invulnerable checkbox (dec6c 9597dba): same box, same gating, Invulnerable first.
		if Net.ammo and (not Net.online() or Net.is_admin):
			var ab := CheckBox.new(); ab.name = "cb_cheat_infinite_ammo"; ab.text = "Infinite ammo (cheat — the hip never runs dry)"
			ab.button_pressed = Net.ammo.my_inf; admin_box.add_child(_wrap(ab))
			ab.toggled.connect(func(on: bool): Net.ammo.set_infinite(on))
		if Net.is_admin or not Net.online():           # (wreset-1117, Zeke 11-17) hosts: put the whole world back (the server decides)
			var wr := Button.new(); wr.name = "btn_world_reset"; wr.text = "Reset the world (props, ammo, burnt + broken things)"
			admin_box.add_child(_wrap(wr)); wr.pressed.connect(func(): Net.do_action("world_reset"))
		if Net.is_admin and Net.online():
			var ob := CheckBox.new(); ob.text = "Powers for everyone"; ob.button_pressed = pw.open; admin_box.add_child(_wrap(ob))
			ob.toggled.connect(func(on: bool): pw.set_open(on))
			for id in Net.names.keys():
				if id == multiplayer.get_unique_id(): continue
				var row := HFlowContainer.new(); admin_box.add_child(row)     # (u7a) 10 "give …" boxes flow onto more lines
				var nl := Label.new(); nl.text = "%s — %s" % [Net.shown_name(id), pw.label_of(id)]; nl.custom_minimum_size = Vector2(240, 0); row.add_child(nl)
				for pid in all_ids:
					if pid == "": continue
					var gb := CheckBox.new(); gb.text = "give " + pw.label(pid).to_lower()
					gb.button_pressed = pid in pw.grants.get(str(Net.names[id]).to_lower(), [])
					gb.toggled.connect(func(on: bool): pw.grant(id, pid, on)); row.add_child(gb)
	var on_changed := func(_id): refresh.call()
	pw.changed.connect(on_changed)
	Net.roster_changed.connect(refresh)
	p.tree_exiting.connect(func():                                # (powersfw-1110) a freed menu must not stay on the signals:
		if pw.changed.is_connected(on_changed): pw.changed.disconnect(on_changed)          # the next pick called a lambda of a
		if Net.roster_changed.is_connected(refresh): Net.roster_changed.disconnect(refresh))   # freed menu → SCRIPT ERROR
	refresh.call()

## ---------- CONTROLS (deskctl-1111, DK-72 — Bee 11-11: "custom keybinds would be great") ----------
## Every desktop action (Keybinds.ACTIONS) with its keys. Click a key button, then press the new key or mouse button
## (Esc = cancel); "+" adds a second key. A key used by two actions turns both red + a warning line. "Reset to defaults" =
## the Standard layout; "Classic layout" = the keys from before 11-11 (T left hand, Q sit, X delete). Saved in
## settings.cfg [keys] and live at once (Settings._apply → Keybinds.reload). Desktop only — VR uses the controllers.
var rebinding := ""                     ## the action waiting for its new key ("" = none)
var _rebind_add := false                ## …as an extra key (the "+" button) instead of replacing
var _key_btns := {}                     ## action → its key Button
var _conflict_lbl: Label

func controls_page(p: VBoxContainer) -> void:
	var intro := Label.new(); intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; intro.custom_minimum_size = Vector2(480, 0)
	intro.text = "Keyboard + mouse (desktop). Click a key, then press the new key or mouse button — Esc cancels. + adds a second key."
	p.add_child(intro)
	var lay := HFlowContainer.new(); lay.name = "ControlsLayouts"; p.add_child(lay)
	var rs := Button.new(); rs.name = "ResetKeys"; rs.text = "Reset to defaults"; lay.add_child(rs)
	rs.pressed.connect(func(): Settings.set_keys("standard"); _refresh_keys())
	var cl := Button.new(); cl.name = "ClassicKeys"; cl.text = "Classic layout (T left hand, Q sit)"; lay.add_child(cl)
	cl.pressed.connect(func(): Settings.set_keys("classic"); _refresh_keys())
	_check(p, "Air strafe (steer a little in the air with the move keys)", "input", "air_strafe")
	# (deskcore8f-1122, 8F) DESKTOP POWERS (desk_bend.gd) — the accessibility options of spec §6 (GAG / XAG 107: toggles for holds)
	var pw := Label.new(); pw.text = "Powers (fire / water / earth on desktop)"; pw.add_theme_color_override("font_color", ACCENT); p.add_child(pw)
	# (mmb8f-1122) no power-mode toggle any more: HOLD the power key (Powers rows below) = the power moves; let go = normal keys
	_check(p, "Swap hands (left click = RIGHT hand)", "input", "desk_swap_hands")
	_slider(p, "Both hands: buttons together within (ms)", "input", "desk_chord_ms", 80.0, 250.0, 10.0)
	_option(p, "Charge a ball", "input", "desk_charge", ["hold", "click"], false, ["Hold the button", "Click to start, click to throw"])
	_option(p, "Grip (jets, blizzard, kick)", "input", "desk_grip", ["hold", "toggle"], false, ["Hold", "Toggle"])
	_option(p, "Control (hold a ball / rock)", "input", "desk_control", ["hold", "toggle"], false, ["Hold", "Toggle"])
	_option(p, "Earth Flick", "input", "desk_flick", ["hold", "toggle"], false, ["Hold", "Toggle"])
	_option(p, "Earth Dash", "input", "desk_dash", ["tap", "off"], false, ["Tap Shift", "Off"])
	_conflict_lbl = Label.new(); _conflict_lbl.name = "KeyConflicts"; _conflict_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_conflict_lbl.custom_minimum_size = Vector2(480, 0); _conflict_lbl.add_theme_color_override("font_color", Color(1, 0.55, 0.45))
	p.add_child(_conflict_lbl)
	var group := ""
	for a in Keybinds.ACTIONS:
		if a[2] != group:
			group = a[2]
			var hd := Label.new(); hd.text = group; hd.add_theme_color_override("font_color", ACCENT); p.add_child(hd)
		var h := _row(p, a[1])
		h.get_child(0).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		h.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var kb := Button.new(); kb.name = "key_" + a[0]; kb.custom_minimum_size = Vector2(150, 30)
		kb.pressed.connect(func(): start_rebind(a[0], false))
		h.add_child(kb); _key_btns[a[0]] = kb
		var plus := Button.new(); plus.name = "add_" + a[0]; plus.text = "+"; plus.custom_minimum_size = Vector2(30, 30)
		plus.pressed.connect(func(): start_rebind(a[0], true))
		h.add_child(plus)
	var fx := Label.new(); fx.text = "Fixed"; fx.add_theme_color_override("font_color", ACCENT); p.add_child(fx)
	for r in Keybinds.FIXED_ROWS:
		var h := _row(p, r[1]); var l := Label.new(); l.text = r[0]; h.add_child(l)
	_refresh_keys()
	Settings.changed.connect(func(sec, _k, _v): if sec == "keys" and rebinding == "": _refresh_keys())

func start_rebind(action: String, add: bool) -> void:
	rebinding = action; _rebind_add = add
	var b: Button = _key_btns.get(action)
	if b: b.text = "press a key…"

## the key / button that arrives while rebinding (true = it was ours)
func _rebind_input(e: InputEvent) -> bool:
	if not (e is InputEventKey or e is InputEventMouseButton): return false
	if not e.is_pressed() or e.is_echo(): return true                   # (the matching key-up / button-up: swallow it too)     # (the matching key-up / button-up: swallow it too)
	get_viewport().set_input_as_handled()
	var a := rebinding; rebinding = ""
	var tok := Keybinds.token_of_event(e)
	if e is InputEventKey and e.keycode == KEY_ESCAPE: _refresh_keys(); return true
	var others: Array = Settings.bind_key(a, tok, _rebind_add)
	_refresh_keys()
	if others == ["reserved"]: _conflict_lbl.text = "%s can't be changed (it's the menu / a fixed key)." % Keybinds.nice(tok)
	return true

func _refresh_keys() -> void:
	var c := Keybinds.conflicts(Keybinds.current())
	var bad := {}
	for t in c: for a in c[t]: bad[a] = true
	for a in _key_btns:
		var b: Button = _key_btns[a]
		if not is_instance_valid(b): continue
		b.text = Keybinds.label(a, " / ")
		b.modulate = Color(1, 0.5, 0.45) if bad.has(a) else Color.WHITE
	var lines := []
	for t in c: lines.append("%s is on %s" % [Keybinds.nice(t), " AND ".join(c[t].map(func(x): return Keybinds.label_of(x).get_slice(" ·", 0)))])
	if _conflict_lbl: _conflict_lbl.text = ("⚠ Two actions share a key — only one will work: " + "; ".join(lines)) if not lines.is_empty() else ""

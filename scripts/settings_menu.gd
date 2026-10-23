extends PanelContainer
## The settings menu — built entirely in code so the SAME Control works as a desktop overlay
## (CanvasLayer) and on a floating panel in VR (SubViewport). Every widget writes straight to
## the Settings autoload, which applies + saves immediately.

signal close_requested

const ACCENT := Color(0.72, 0.55, 1.0)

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

	var title := Label.new(); title.text = "Settings"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", ACCENT)
	v.add_child(title)
	var tabs := TabContainer.new()
	tabs.custom_minimum_size = Vector2(0, 330)
	v.add_child(tabs)

	var p := _page(tabs, "You")
	_text(p, "Name", "profile", "name")
	_slider(p, "Height (m)", "profile", "height_m", 1.2, 2.2, 0.01)
	_option(p, "Avatar", "profile", "avatar", Array(AvatarBodyList.ids()) + Array(AvatarBodyList.private_ids()))
	_option(p, "Others see me as", "profile", "avatar_public", Array(AvatarBodyList.ids()))
	_slider(p, "Mouse sensitivity", "input", "mouse_sens", 0.2, 3.0, 0.05)
	_check(p, "Invert mouse Y", "input", "invert_y")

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
	var roster := VBoxContainer.new(); p.add_child(roster)
	var rebuild := func():
		for c in roster.get_children(): c.queue_free()
		for id in Net.names.keys():
			if id == multiplayer.get_unique_id(): continue
			var row := HBoxContainer.new(); roster.add_child(row)
			var nl := Label.new(); nl.text = str(Net.names[id]); nl.custom_minimum_size = Vector2(220, 0); row.add_child(nl)
			var mb := CheckBox.new(); mb.text = "Mute"; mb.button_pressed = Net.is_muted(id); row.add_child(mb)
			mb.toggled.connect(func(on: bool): Net.set_muted(id, on))
			if Net.is_admin:
				var kb := Button.new(); kb.text = "Remove"; row.add_child(kb)
				kb.pressed.connect(func(): Net.kick_player(id))
	Net.roster_changed.connect(rebuild); rebuild.call()

	p = _page(tabs, "Comfort")
	_option(p, "Turning", "comfort", "turn_mode", ["snap", "smooth"])
	_slider(p, "Snap angle (°)", "comfort", "snap_angle", 15, 90, 15)
	_slider(p, "Smooth turn speed", "comfort", "smooth_turn_speed", 0.5, 5.0, 0.1)
	_slider(p, "Move speed (m/s)", "comfort", "move_speed", 1.0, 6.0, 0.25)
	_check(p, "Comfort vignette while moving", "comfort", "vignette")

	p = _page(tabs, "Audio")
	_slider(p, "Master", "audio", "master", 0, 1, 0.05)
	_slider(p, "Music", "audio", "music", 0, 1, 0.05)
	_slider(p, "Effects", "audio", "sfx", 0, 1, 0.05)
	_slider(p, "Voices", "audio", "voice", 0, 1, 0.05)
	_check(p, "Microphone on", "audio", "mic_on")
	_check(p, "Show speech bubbles", "social", "speech_bubbles")
	_option(p, "Talk mode", "audio", "voice_mode", ["open", "push"])
	_slider(p, "Open-mic sensitivity", "audio", "vox_threshold", 0.01, 0.3, 0.01)

	p = _page(tabs, "Graphics")
	_slider(p, "Render scale", "graphics", "render_scale", 0.5, 1.5, 0.05)
	_option(p, "Anti-aliasing", "graphics", "msaa", ["Off", "2x", "4x", "8x"], true)
	_check(p, "VSync", "graphics", "vsync")
	_check(p, "Fullscreen (desktop)", "graphics", "fullscreen")
	_option(p, "Mirror quality", "graphics", "mirror_quality", ["low", "medium", "high"])

	p = _page(tabs, "Credits")
	var cr := RichTextLabel.new(); cr.custom_minimum_size = Vector2(500, 280)
	cr.scroll_active = true
	cr.text = FileAccess.get_file_as_string("res://CREDITS.txt") if FileAccess.file_exists("res://CREDITS.txt") else "Credits file missing."
	p.add_child(cr)

	var close := Button.new(); close.text = "Close"
	close.pressed.connect(func(): close_requested.emit())
	v.add_child(close)

func _page(tabs: TabContainer, name_: String) -> VBoxContainer:
	var page := VBoxContainer.new(); page.name = name_
	page.add_theme_constant_override("separation", 10)
	tabs.add_child(page)
	return page

func _row(parent: Control, label: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := Label.new(); l.text = label; l.custom_minimum_size = Vector2(220, 0)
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

func _fmt(x: float, step: float) -> String:
	return str(int(round(x))) if step >= 1.0 else ("%.2f" % x)

func _check(parent: Control, label: String, s: String, k: String) -> void:
	var c := CheckBox.new(); c.text = label
	c.button_pressed = bool(Settings.get_value(s, k))
	c.toggled.connect(func(on: bool): Settings.set_value(s, k, on))
	parent.add_child(c)

func _option(parent: Control, label: String, s: String, k: String, items: Array, by_index := false) -> void:
	var h := _row(parent, label)
	var o := OptionButton.new()
	for it in items: o.add_item(str(it))
	var cur = Settings.get_value(s, k)
	o.selected = int(cur) if by_index else max(items.find(cur), 0)
	o.item_selected.connect(func(i: int): Settings.set_value(s, k, i if by_index else items[i]))
	h.add_child(o)

func _text(parent: Control, label: String, s: String, k: String) -> void:
	var h := _row(parent, label)
	var e := LineEdit.new(); e.text = str(Settings.get_value(s, k))
	e.max_length = 24; e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_submitted.connect(func(t: String): Settings.set_value(s, k, t.strip_edges()))
	e.focus_exited.connect(func(): Settings.set_value(s, k, e.text.strip_edges()))
	h.add_child(e)

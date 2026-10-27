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
	_slider(p, "Strength", "profile", "strength", 0.5, 1.5, 0.05)
	_option(p, "Units (scale)", "profile", "units", ["lb", "kg"])     # 10-27 spec §7: the scale reads lb by default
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
	_check(p, "Personal space (people right up close fade out)", "social", "personal_space")
	var roster := VBoxContainer.new(); p.add_child(roster)
	var rebuild := func():
		for c in roster.get_children(): c.queue_free()
		for id in Net.names.keys():
			if id == multiplayer.get_unique_id(): continue
			var row := HBoxContainer.new(); roster.add_child(row)
			var nl := Label.new(); nl.text = str(Net.names[id]); nl.custom_minimum_size = Vector2(140, 0); row.add_child(nl)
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
	_slider(p, "Sprint speed (m/s)", "comfort", "sprint_speed", 4.5, 8.0, 0.5)
	_slider(p, "Snap angle (°)", "comfort", "snap_angle", 15, 90, 15)
	_slider(p, "Smooth turn speed", "comfort", "smooth_turn_speed", 0.5, 5.0, 0.1)
	_slider(p, "Move speed (m/s)", "comfort", "move_speed", 1.0, 6.0, 0.25)
	_check(p, "Comfort vignette while moving", "comfort", "vignette")
	_slider(p, "Haptics (controller buzz)", "comfort", "haptics", 0.0, 1.0, 0.05)
	var hrow := HFlowContainer.new(); p.add_child(hrow)
	for spec in [["I'm sitting", "seated"], ["I'm standing", "standing"], ["Measure my height", "measure"]]:
		var b := Button.new(); b.text = spec[0]; hrow.add_child(b)
		b.pressed.connect(func():
			var pl = Net.world.player if Net.world else null
			if pl and pl.has_method("calibrate"): pl.calibrate(spec[1]))

	p = _page(tabs, "Audio")
	_slider(p, "Master", "audio", "master", 0, 1, 0.05)
	_slider(p, "Music", "audio", "music", 0, 1, 0.05)
	_slider(p, "Effects", "audio", "sfx", 0, 1, 0.05)
	_slider(p, "Voices", "audio", "voice", 0, 1, 0.05)
	_check(p, "Microphone on", "audio", "mic_on")
	_check(p, "Show speech bubbles", "social", "speech_bubbles")
	_option(p, "Talk mode", "audio", "voice_mode", ["open", "push"])
	_slider(p, "Open-mic sensitivity", "audio", "vox_threshold", 0.01, 0.3, 0.01)
	_mic_row(p)
	_slider(p, "Mic boost (×)", "audio", "mic_gain", 0.5, 4.0, 0.25)
	_dj_row(p)
	_check(p, "Art-Net in (QLC+ drives the stage lights)", "audio", "artnet_in")
	_check(p, "Reduce flashing (no strobes — photosensitivity)", "comfort", "reduce_flashing")
	_check(p, "Physical holding (held things hit walls, heavy things lag — off = rigid)", "comfort", "physics_hold")

	p = _page(tabs, "Graphics")
	_slider(p, "Render scale", "graphics", "render_scale", 0.5, 1.5, 0.05)
	_option(p, "Anti-aliasing", "graphics", "msaa", ["Off", "2x", "4x", "8x"], true)
	_check(p, "VSync", "graphics", "vsync")
	_check(p, "Fullscreen (desktop)", "graphics", "fullscreen")
	_option(p, "Mirror quality", "graphics", "mirror_quality", ["low", "medium", "high"])
	_slider(p, "VR refresh cap (Hz)", "graphics", "vr_hz", 72.0, 120.0, 1.0)
	_slider(p, "Field of view (desktop, °)", "graphics", "fov", 60.0, 120.0, 1.0)

	_build_page(_page(tabs, "Build"))
	_powers_page(_page(tabs, "Powers"))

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

## MICROPHONE: which input my voice comes from. "Default" = Windows' default recording device (in VR over Link
## that's normally "Headset Microphone (Oculus Virtual Audio Device)"); pick one to pin it.
func _mic_row(parent: Control) -> void:
	var h := _row(parent, "Microphone")
	var o := OptionButton.new()
	var devs := AudioServer.get_input_device_list()
	for d in devs: o.add_item(d)
	o.selected = max(devs.find(str(Settings.get_value("audio", "mic_device"))), 0)
	o.item_selected.connect(func(i: int): Settings.set_value("audio", "mic_device", devs[i]))
	h.add_child(o)

## DJ LINE-IN: pick the input your music plays into (a loopback like VB-Cable / Stereo Mix, or your interface),
## then ON AIR streams it to everyone through the temple speakers. Your voice mic pauses while you're on air.
func _dj_row(parent: Control) -> void:
	var h := _row(parent, "DJ line-in")
	var o := OptionButton.new()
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
	var ob := OptionButton.new()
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
	help.text = "Desktop: 1-6 make · E grab/select · Z fix/unfix · G glue · C copy · X delete · [ ] size · P pen (hold click)\nVR: grab to select · pen on ⇒ right trigger draws"
	p.add_child(help)
	Build.changed.connect(_refresh_sel); _refresh_sel()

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
	var o := OptionButton.new(); var ids: Array = pw.LIST.keys()
	for id in ids: o.add_item(pw.label(id))
	o.selected = max(ids.find(pw.mine()), 0)
	o.item_selected.connect(func(i: int): pw.pick(ids[i]))
	h.add_child(o)
	var desc := Label.new(); desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; desc.custom_minimum_size = Vector2(500, 0)
	p.add_child(desc)
	_option(p, "Web style", "comfort", "web_mode", ["swing", "pull"])
	var pol := Label.new(); pol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; p.add_child(pol)
	var admin_box := VBoxContainer.new(); p.add_child(admin_box)
	var refresh := func():
		var mine: String = pw.mine()
		o.select(max(ids.find(mine), 0))
		desc.text = str(pw.LIST.get(mine, {}).get("desc", ""))
		if not Net.online(): pol.text = "Offline: every power is yours."
		else: pol.text = "On this server: " + ("anyone may use any power." if pw.open else "only hosts and people a host gives a power to.")
		for c in admin_box.get_children(): c.queue_free()
		if Net.is_admin and Net.online():
			var ob := CheckBox.new(); ob.text = "Powers for everyone"; ob.button_pressed = pw.open; admin_box.add_child(ob)
			ob.toggled.connect(func(on: bool): pw.set_open(on))
			for id in Net.names.keys():
				if id == multiplayer.get_unique_id(): continue
				var row := HBoxContainer.new(); admin_box.add_child(row)
				var nl := Label.new(); nl.text = "%s — %s" % [Net.names[id], pw.label(pw.power_of(id))]; nl.custom_minimum_size = Vector2(240, 0); row.add_child(nl)
				for pid in ids:
					if pid == "": continue
					var gb := CheckBox.new(); gb.text = "give " + pw.label(pid).to_lower()
					gb.button_pressed = pid in pw.grants.get(str(Net.names[id]).to_lower(), [])
					gb.toggled.connect(func(on: bool): pw.grant(id, pid, on)); row.add_child(gb)
	pw.changed.connect(func(_id): refresh.call())
	Net.roster_changed.connect(refresh)
	refresh.call()

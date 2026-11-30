extends VBoxContainer
## FIRST-LAUNCH SETUP WIZARD (friends-1103, Zeke 11-03) — the UI over SetupFlow (setup_flow.gd: steps + checks).
## Lives INSIDE the settings panel (settings_menu.gd start_wizard): the same Control is the desktop overlay and the VR
## panel, so the laser, the VR keyboard, scrolling and the panel's 600 × 428 layout all just work.
## Every page has the SAME button row, always in the same places (bug pass: "button layouts that make sense"):
##     [‹ Back]   [Skip setup]   ……   [Skip this step]   [Next ›]        (Next = the accent button, always bottom-right)
## Back is greyed out on the first page (never moves), Skip this step only shows where a step can be skipped (height),
## the last page's Next says "Finish". A choice applies the moment it's pressed (the mirror shows your avatar; turning
## changes right away) — Back never undoes, Skip setup keeps what's chosen so far.
## Tests: IRIS_SETUP_AUTO="name=Tess;avatar=anna;turn=smooth;sens=1.35;finish" drives the real buttons (win101 end-to-end, flat
## runs); IRIS_SETUP_SHOTS=DIR saves a still of every page (desktop).

signal ended(skipped: bool)

const ACCENT := Color(0.72, 0.55, 1.0)
const BAD := Color(1.0, 0.55, 0.5)
const OK_C := Color(0.6, 1.0, 0.7)
const Brand := preload("res://scripts/brand.gd")   ## (lumen-rename-1107) the game's name — one place

var host: Control                     ## the settings menu (text_focus → the VR keyboard)
var flow: SetupFlow
var vr := false
var _title: Label
var _progress: Label
var page_scroll: ScrollContainer      ## the page (settings_menu scrolls it under the laser)
var _page: VBoxContainer
var _hint: Label
var _back: Button
var _skip_all: Button
var _skip_step: Button
var _next: Button
var _name_edit: LineEdit
var _height_lbl: Label

func _init(vr_ := false) -> void:
	vr = vr_

func _ready() -> void:
	name = "SetupWizard"
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	var start := str(Settings.get_value("profile", "name"))
	# (never pre-type the DEFAULT profile name — "Zeke" — for someone setting up for the first time; xr/setup Z3 caught it on an
	#  install whose settings.cfg existed before its first setup)
	if (Settings.fresh_install or not bool(Settings.get_value("setup", "done"))) and start == str(Settings.DEFAULTS["profile"]["name"]): start = ""
	flow = SetupFlow.new(vr, start)
	var head := HBoxContainer.new(); add_child(head)
	_title = Label.new(); _title.name = "wiz_title"; _title.add_theme_font_size_override("font_size", 26)
	_title.add_theme_color_override("font_color", ACCENT); _title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_progress = Label.new(); _progress.name = "wiz_progress"; _progress.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	_progress.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(_progress)
	# (wizscale-1111, Bee's first login: "small and hard to read") TEXT SIZE right here, the first thing a friend sees — the
	# same setting as Settings ▸ Graphics ▸ Menu + text size (player_flat scales the whole panel live). Desktop only: in VR
	# the panel's world size is the rig's.
	if not vr:
		head.add_theme_constant_override("separation", 6)
		var smaller := _button(head, "wiz_text_smaller", "A−", func(): text_size_step(-1))
		var bigger := _button(head, "wiz_text_bigger", "A+", func(): text_size_step(1))
		smaller.tooltip_text = "Smaller text"; bigger.tooltip_text = "Bigger text"
		for b in [smaller, bigger]:
			b.custom_minimum_size = Vector2(44, 34); b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			for k in ["normal", "hover", "pressed", "disabled"]:
				var sb := b.get_theme_stylebox(k) as StyleBoxFlat
				if sb: sb.content_margin_left = 8; sb.content_margin_right = 8; sb.content_margin_top = 2; sb.content_margin_bottom = 2
	# (desktop-1103) Zeke's first run: the join waits for this wizard and nothing said so — he thought he was "half in".
	# One line under the title on EVERY page (flat + VR) while a join is waiting on it.
	join_hint = Label.new(); join_hint.name = "wiz_join_hint"; join_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	join_hint.add_theme_font_size_override("font_size", 15); join_hint.add_theme_color_override("font_color", OK_C)
	join_hint.text = JOIN_HINT; join_hint.visible = join_waiting()
	add_child(join_hint)
	page_scroll = ScrollContainer.new(); page_scroll.name = "wiz_scroll"
	page_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_scroll.custom_minimum_size = Vector2(0, 250)
	page_scroll.get_v_scroll_bar().custom_minimum_size.x = 14
	add_child(page_scroll)
	_page = VBoxContainer.new(); _page.name = "wiz_page"; _page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 8)
	page_scroll.add_child(_page)
	_hint = Label.new(); _hint.name = "wiz_hint"; _hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_color_override("font_color", BAD); add_child(_hint)
	var row := HBoxContainer.new(); row.name = "wiz_buttons"; row.add_theme_constant_override("separation", 10); add_child(row)
	_back = _button(row, "wiz_back", "‹ Back", func(): _go(flow.back()))
	_skip_all = _button(row, "wiz_skip_all", "Skip setup", _on_skip_all)
	var gap := Control.new(); gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(gap)
	_skip_step = _button(row, "wiz_skip_step", "Skip this step", func(): _go(flow.skip_step()))
	_next = _button(row, "wiz_next", "Next ›", _on_next)
	_style(_next, "primary")
	# fixed widths: the label changes (Let's go › / Next › / Finish) but the button — the laser's target — never moves or
	# resizes (xr/setup Z10 measured Next's centre shifting with its text)
	_next.custom_minimum_size.x = 130; _back.custom_minimum_size.x = 96
	_show()
	print("[setup] wizard shown (%s)" % ("VR" if vr else "desktop"))
	if OS.get_environment("IRIS_SETUP_AUTO") != "": _autodrive.call_deferred(OS.get_environment("IRIS_SETUP_AUTO"))

func _button(parent: Control, id: String, text: String, f: Callable) -> Button:
	var b := Button.new(); b.name = id; b.text = text; b.custom_minimum_size = Vector2(0, 40)
	_style(b, "plain")
	b.pressed.connect(f); parent.add_child(b); return b

## every wizard button LOOKS like a button (a box), the main action is the accent one, and a picked choice is filled with
## the accent + a white edge (bug pass 11-03: in the first stills Back / Skip read as plain text and the picked avatar
## was hard to tell from the others)
func _style(b: Button, kind: String) -> void:
	var mk := func(bg: Color, edge: Color, w: int) -> StyleBoxFlat:
		var sb := StyleBoxFlat.new(); sb.bg_color = bg; sb.border_color = edge; sb.set_border_width_all(w); sb.set_corner_radius_all(8)
		sb.content_margin_left = 14; sb.content_margin_right = 14; sb.content_margin_top = 6; sb.content_margin_bottom = 6
		return sb
	var base := Color(0.16, 0.13, 0.22)
	match kind:
		"primary":
			b.add_theme_stylebox_override("normal", mk.call(ACCENT.darkened(0.35), ACCENT, 1))
			b.add_theme_stylebox_override("hover", mk.call(ACCENT.darkened(0.15), Color.WHITE, 1))
			b.add_theme_stylebox_override("pressed", mk.call(ACCENT.darkened(0.05), Color.WHITE, 2))
			b.add_theme_stylebox_override("disabled", mk.call(base, Color(1, 1, 1, 0.1), 1))
		"choice":
			b.add_theme_stylebox_override("normal", mk.call(base, Color(1, 1, 1, 0.18), 1))
			b.add_theme_stylebox_override("hover", mk.call(base.lightened(0.12), ACCENT, 1))
			b.add_theme_stylebox_override("pressed", mk.call(ACCENT.darkened(0.25), Color.WHITE, 2))
			b.add_theme_stylebox_override("hover_pressed", mk.call(ACCENT.darkened(0.15), Color.WHITE, 2))
			b.add_theme_color_override("font_pressed_color", Color.WHITE)
			b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
		_:
			b.add_theme_stylebox_override("normal", mk.call(base, Color(1, 1, 1, 0.25), 1))
			b.add_theme_stylebox_override("hover", mk.call(base.lightened(0.12), ACCENT, 1))
			b.add_theme_stylebox_override("pressed", mk.call(base.lightened(0.2), Color.WHITE, 1))
			b.add_theme_stylebox_override("disabled", mk.call(base.darkened(0.3), Color(1, 1, 1, 0.08), 1))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())     # (no dotted focus ring after a laser click)

## ---------- text size (desktop) ----------
const TEXT_MIN := 0.75
const TEXT_MAX := 2.0
const TEXT_STEP := 0.15
static func next_text_size(cur: float, dir: int) -> float:
	return clampf(snappedf(cur + TEXT_STEP * dir, 0.05), TEXT_MIN, TEXT_MAX)

func text_size_step(dir: int) -> void:
	var v := next_text_size(float(Settings.get_value("graphics", "ui_scale")), dir)
	Settings.set_value("graphics", "ui_scale", v)
	print("[setup] text size ×%.2f" % v)

## ---------- navigation ----------
const JOIN_HINT := "You're not in the temple yet — Finish setup (or Skip setup) to join it."
var join_hint: Label
## a join (join.txt from the installer, or --join) is waiting for this wizard (world._auto_join)
static func join_waiting() -> bool:
	return Net.join_file != "" or Net.arg("join") != ""

func _on_next() -> void:
	if flow.step() == "name":
		flow.name_text = _name_edit.text if _name_edit else flow.name_text
		if flow.can_next(): Settings.set_value("profile", "name", SetupFlow.clean_name(flow.name_text))
	var was := flow.step()
	_go(flow.next())
	if flow.done and was == "done": _end(false)

func _on_skip_all() -> void:
	if flow.step() == "name" and _name_edit and SetupFlow.name_error(_name_edit.text) == "":
		Settings.set_value("profile", "name", SetupFlow.clean_name(_name_edit.text))
	flow.skip_all(); _end(true)

func _end(skipped: bool) -> void:
	if host and host.has_method("end_text"): host.end_text()
	Settings.finish_setup(skipped)
	ended.emit(skipped)

func _go(_s: String) -> void:
	_show()

## the page for flow.step() + the button row's state
func _show() -> void:
	if host and host.has_method("end_text"): host.end_text()           # leaving a text field ⇒ the VR keyboard goes
	for c in _page.get_children(): _page.remove_child(c); c.queue_free()
	_name_edit = null; _height_lbl = null; _sens_slider = null
	_title.text = ("Set up — " if flow.step() != "welcome" else "") + flow.title()
	_progress.text = flow.progress()
	call("_page_" + flow.step())
	page_scroll.scroll_vertical = 0
	_back.disabled = not flow.can_back()
	_skip_step.visible = flow.can_skip_step()
	_skip_all.visible = not flow.is_last()
	_next.text = "Finish" if flow.is_last() else ("Let's go ›" if flow.is_first() else "Next ›")
	_refresh_next()
	print("[setup] page %s%s" % [flow.step(), " (join hint)" if join_hint and join_hint.visible and join_hint.text == JOIN_HINT else ""])
	_shot_if_asked()

func _refresh_next() -> void:
	var why := flow.block_reason()
	_next.disabled = why != ""
	_hint.text = why if flow.step() == "name" and _name_edit and _name_edit.text.strip_edges() != "" else ""

## ---------- page helpers ----------
func _para(t: String, size := 17, col := Color(1, 1, 1, 0.92)) -> Label:
	var l := Label.new(); l.text = t; l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size); l.add_theme_color_override("font_color", col)
	_page.add_child(l); return l

## a row of toggle buttons, one per choice; the current one pressed; pressing one applies it
func _choices(label: String, id: String, items: Array, current: Variant, apply: Callable) -> HFlowContainer:
	if label != "": _para(label, 16, Color(1, 1, 1, 0.75))
	var row := HFlowContainer.new(); row.name = "wiz_" + id; _page.add_child(row)
	var grp := ButtonGroup.new()
	for it in items:
		var b := Button.new(); b.toggle_mode = true; b.button_group = grp
		b.name = "wiz_%s_%s" % [id, str(it[0]).replace(":", "_").replace(" ", "_")]
		b.text = str(it[1]); b.custom_minimum_size = Vector2(96, 40)
		_style(b, "choice")
		b.button_pressed = str(it[0]) == str(current)
		var v = it[0]
		b.pressed.connect(func(): apply.call(v))
		row.add_child(b)
	return row

## ---------- pages ----------
func _page_welcome() -> void:
	_para("Welcome to %s!" % Brand.NAME, 22, ACCENT)
	_para("Six quick steps: your name, your avatar, your height, comfort, which buttons do what, and whether to share performance info. About a minute — and you can change all of it later in Settings.")
	if vr:
		_para("Point at a button with your RIGHT controller and pull the TRIGGER to press it.", 17, OK_C)
	else:
		_para("Click the buttons with the mouse. Later, Esc or Tab opens Settings.", 17, OK_C)
	if Net.join_file != "" or Net.arg("join") != "":
		_para("You'll join the temple as soon as you finish (or skip) this.", 15, Color(1, 1, 1, 0.6))

func _page_name() -> void:
	_para("What should people call you? This shows above your head.")
	_name_edit = LineEdit.new(); _name_edit.name = "wiz_name"; _name_edit.text = flow.name_text
	_name_edit.max_length = SetupFlow.NAME_MAX; _name_edit.placeholder_text = "your name"
	_name_edit.custom_minimum_size = Vector2(320, 44); _name_edit.add_theme_font_size_override("font_size", 22)
	_name_edit.text_changed.connect(func(t: String): flow.name_text = t; _refresh_next())
	_name_edit.text_submitted.connect(func(_t): if host: host.end_text())
	_name_edit.focus_entered.connect(func(): if host: host.text_focus.emit(true))
	_name_edit.focus_exited.connect(func(): if host: host.text_focus.emit(false))
	_page.add_child(_name_edit)
	_para("%d–%d letters or numbers (space, _ and - are fine)." % [SetupFlow.NAME_MIN, SetupFlow.NAME_MAX], 15, Color(1, 1, 1, 0.6))
	if vr: _para("Point at the box and pull the trigger: a keyboard appears below it. Enter or X closes it.", 15, Color(1, 1, 1, 0.6))
	_para("Your invite key decides who you are on the server. If someone already uses this name, you'll show as your invite's name instead.", 14, Color(1, 1, 1, 0.5))
	if Net.online(): _para("You're online: a new name shows the next time you join.", 14, OK_C)

static func pretty_avatar(id: String) -> String:
	if AvatarBodyList.is_private(id): return id.trim_prefix("my:") + " (yours)"
	var t := id.replace("_", " ").capitalize()
	var who := AvatarBodyList.owner_of(id)
	return t + ((" (%s's)" % who) if who != "" else "")

## the bundled avatars a player should be offered (the IK test rig isn't one)
static func offered_avatars() -> Array:
	var out := []
	for a in AvatarBodyList.ids(): if not "sample" in a: out.append(a)
	return out

func _page_avatar() -> void:
	_para("Pick how you look. " + ("Turn around — the mirror behind you shows you." if vr else "Everyone sees this avatar."))
	var items := []
	for a in offered_avatars(): items.append([a, pretty_avatar(a)])
	for a in AvatarBodyList.private_ids(): items.append([a, pretty_avatar(a)])
	_choices("", "av", items, Settings.get_value("profile", "avatar"), func(v):
		Settings.set_value("profile", "avatar", v)
		if not AvatarBodyList.is_private(str(v)): Settings.set_value("profile", "avatar_public", v)
		_show())
	if AvatarBodyList.is_private(str(Settings.get_value("profile", "avatar"))):
		_choices("Your own avatar isn't sent to others unless you share it (Settings ▸ Online). Others without it see:", "avpub",
			offered_avatars().map(func(a): return [a, pretty_avatar(a)]), Settings.get_value("profile", "avatar_public"),
			func(v): Settings.set_value("profile", "avatar_public", v))
	var dir: String = AvatarBodyList.private_dirs()[1]
	_para("Bring your own (.vrm / .glb): put the file in the MyAvatars folder next to the game, then Refresh.", 14, Color(1, 1, 1, 0.6))
	var row := HBoxContainer.new(); _page.add_child(row)
	if not vr:
		_button(row, "wiz_av_folder", "Open MyAvatars folder", func():
			DirAccess.make_dir_recursive_absolute(dir); OS.shell_open(dir))
	_button(row, "wiz_av_refresh", "Refresh", func(): _show())

func _page_body() -> void:
	if vr:
		_para("Stand up straight and look ahead, then press Measure. (Sitting down? Press \"I play seated\" — you'll see from your standing height.)")
		var row := HFlowContainer.new(); _page.add_child(row)
		_button(row, "wiz_measure", "Measure my height", func(): _player_call("calibrate", "measure"); _update_height.call_deferred())
		_button(row, "wiz_seated", "I play seated", func(): _player_call("calibrate", "seated"))
		_button(row, "wiz_fullcal", "Full calibration (70 s)", func():     # (d7a-calib-1115) v2: 7 steps
			_player_call("body_calibrate", null)
			_para("Follow the big number in front of you: stand tall · T-pose · arms forward · deep crouch · kneel · sit on the floor · touch the floor (7 × 10 s; beeps on 3-2-1, hold the pose through them).", 14, OK_C))
	else:
		_para("How tall are you? Your avatar is scaled to it (others see it too).")
	_height_lbl = _para("", 20, OK_C); _update_height()
	var sl := HSlider.new(); sl.name = "wiz_height"; sl.min_value = 1.2; sl.max_value = 2.2; sl.step = 0.01
	sl.value = float(Settings.get_value("profile", "height_m")); sl.custom_minimum_size = Vector2(360, 36)
	sl.value_changed.connect(func(v): Settings.set_value("profile", "height_m", v); _update_height())
	_page.add_child(sl)
	_para("Not sure? Skip this step — you can measure later (wrist menu ▸ Calib, or Settings ▸ Comfort)." if vr
		else "Not sure? Skip this step — Settings ▸ You ▸ Height later.", 14, Color(1, 1, 1, 0.6))

func _update_height() -> void:
	if not _height_lbl: return
	var h := float(Settings.get_value("profile", "height_m"))
	var inch := roundi(h / 0.0254)
	_height_lbl.text = "Height: %.2f m  (%d ft %d in)" % [h, inch / 12, inch % 12]
	var sl := _page.get_node_or_null("wiz_height") as HSlider
	if sl and absf(sl.value - h) > 0.001: sl.set_value_no_signal(h)

func _player_call(m: String, arg) -> void:
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method(m):
		if arg == null: pl.call(m)
		else: pl.call(m, arg)

func _page_comfort() -> void:
	if vr:
		_para("Pick what's comfortable. New to VR? Snap turning + the vignette are easiest on the stomach.", 15)
		_choices("Turning (right stick left/right)", "turn", [["snap", "Snap"], ["smooth", "Smooth"]],
			Settings.get_value("comfort", "turn_mode"), func(v): Settings.set_value("comfort", "turn_mode", v))
		_choices("Snap angle", "snap", [[30.0, "30°"], [45.0, "45°"], [90.0, "90°"]],
			float(Settings.get_value("comfort", "snap_angle")), func(v): Settings.set_value("comfort", "snap_angle", v))
		_choices("Moving (left stick)", "move", [["smooth", "Walk"], ["teleport", "Teleport"]],
			Settings.get_value("comfort", "locomotion"), func(v): Settings.set_value("comfort", "locomotion", v))
		_choices("Comfort vignette (darkens the edges while you move)", "vig", [[true, "On"], [false, "Off"]],
			bool(Settings.get_value("comfort", "vignette")), func(v): Settings.set_value("comfort", "vignette", v))
	else:
		_para("How the mouse feels:", 15)
		_sens_row()
		_choices("Mouse up/down", "inv", [[false, "Normal"], [true, "Inverted"]],
			bool(Settings.get_value("input", "invert_y")), func(v): Settings.set_value("input", "invert_y", v))
		# (desktop-1103) a laptop touchpad is ignored while keys are held (Windows palm rejection): the arrow keys turn you too
		_choices("Arrow keys ← → turn you too (handy on a touchpad)", "keyturn", [["smooth", "Smooth"], ["snap", "Snap"]],
			str(Settings.get_value("input", "key_turn")), func(v): Settings.set_value("input", "key_turn", v))
	_choices("Strobe lights at the stage", "flash", [["off", "Off"], ["gentle", "Gentle (≤ 3/s)"], ["full", "Full show"]],   # default = Full show (Zeke 11-05)
		StrobeComfort.mode(), func(v): Settings.set_value("comfort", "strobe", v))     # (stage-1105 S1)

## MOUSE SENSITIVITY (wizscale-1111, Bee 11-11: only Slow / Normal / Fast) — the same 0.2–3.0 slider as Settings ▸ You, the
## number shown (1.00×), applied the moment it moves; the presets stay as quick buttons; and a TRY-IT pad: hold the left
## button on it and move — the view behind the panel turns exactly like in game (player_flat.look_by).
const SENS_MIN := 0.2
const SENS_MAX := 3.0
const SENS_PRESETS := [[0.5, "Slow"], [1.0, "Normal"], [1.6, "Fast"]]
var _sens_slider: HSlider
func _sens_row() -> void:
	_para("Mouse sensitivity", 16, Color(1, 1, 1, 0.75))
	var h := HBoxContainer.new(); h.name = "wiz_sens"; h.add_theme_constant_override("separation", 10); _page.add_child(h)
	var sl := HSlider.new(); sl.name = "wiz_sens_slider"; sl.min_value = SENS_MIN; sl.max_value = SENS_MAX; sl.step = 0.05
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL; sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.custom_minimum_size = Vector2(240, 32); sl.focus_mode = Control.FOCUS_NONE
	var val := Label.new(); val.name = "wiz_sens_value"; val.custom_minimum_size = Vector2(64, 0)
	val.add_theme_font_size_override("font_size", 18); val.add_theme_color_override("font_color", ACCENT)
	sl.value = clampf(float(Settings.get_value("input", "mouse_sens")), SENS_MIN, SENS_MAX)
	val.text = sens_text(sl.value)
	sl.value_changed.connect(func(x: float):
		val.text = sens_text(x)
		Settings.set_value("input", "mouse_sens", x))
	h.add_child(sl); h.add_child(val)
	_sens_slider = sl
	var row := HFlowContainer.new(); row.name = "wiz_sens_presets"; _page.add_child(row)
	for it in SENS_PRESETS:
		var b := Button.new(); b.name = "wiz_sens_%s" % str(it[0]).replace(".", "_"); b.text = "%s (%s)" % [it[1], sens_text(it[0])]
		b.custom_minimum_size = Vector2(96, 36); _style(b, "plain")
		var v: float = it[0]
		b.pressed.connect(func(): sl.value = v)
		row.add_child(b)
	var pad := PanelContainer.new(); pad.name = "wiz_sens_try"; pad.custom_minimum_size = Vector2(0, 54)
	pad.mouse_default_cursor_shape = Control.CURSOR_MOVE
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(1, 1, 1, 0.05); sb.border_color = Color(1, 1, 1, 0.3)
	sb.set_border_width_all(1); sb.set_corner_radius_all(8); sb.content_margin_left = 12; sb.content_margin_right = 12
	pad.add_theme_stylebox_override("panel", sb)
	var tl := _para("Try it: hold the left mouse button here and move — the view behind turns like in game", 15, Color(1, 1, 1, 0.8))
	_page.remove_child(tl); tl.mouse_filter = Control.MOUSE_FILTER_IGNORE; tl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pad.add_child(tl); _page.add_child(pad)
	pad.gui_input.connect(func(e: InputEvent):
		if e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT):
			try_look((e as InputEventMouseMotion).screen_relative))

static func sens_text(v: float) -> String:
	return "%.2f×" % v

## the flat player this wizard's menu belongs to (desktop) — it turns the view for the try-it pad
func try_look(screen_rel: Vector2) -> bool:
	var n: Node = self
	while n:
		if n.has_method("look_by"): n.look_by(screen_rel); return true
		n = n.get_parent()
	return false

func _page_controls() -> void:
	var sheet: Array = SetupControls.sheet(SetupControls.kind_now() if vr else "desktop")
	_para(sheet[0], 15, Color(1, 1, 1, 0.75))
	var box := VBoxContainer.new(); box.name = "wiz_controls"; _page.add_child(box)
	var grid: GridContainer = null
	for r in sheet[1]:
		if r[0] == "#" or grid == null:                  # a heading spans the page; each section is its own 2-column grid
			if r[0] == "#":
				var hl := Label.new(); hl.text = r[1]; hl.add_theme_color_override("font_color", ACCENT); hl.add_theme_font_size_override("font_size", 17)
				box.add_child(hl)
			grid = GridContainer.new(); grid.columns = 2
			grid.add_theme_constant_override("h_separation", 18); grid.add_theme_constant_override("v_separation", 4)
			box.add_child(grid)
			if r[0] == "#": continue
		# (both columns wrap at fixed widths: a long button name widened the VR panel past its 600-px layout — unit U13)
		var k := Label.new(); k.text = r[0]; k.add_theme_color_override("font_color", OK_C); k.add_theme_font_size_override("font_size", 15)
		k.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; k.custom_minimum_size = Vector2(170, 0)
		var d := Label.new(); d.text = r[1]; d.add_theme_font_size_override("font_size", 15)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; d.size_flags_horizontal = Control.SIZE_EXPAND_FILL; d.custom_minimum_size = Vector2(300, 0)
		grid.add_child(k); grid.add_child(d)

## (perf-1104) Zeke 11-04: "Yes, share" is PRE-PICKED the first time this page is shown (friends just click Next); the page
## still says exactly what is sent, one tap = No, and Settings ▸ Online changes it later. A player who already chose keeps
## their choice (perf_reports_asked). Outside the wizard (Settings DEFAULTS, installs that finished setup before) it stays OFF.
const PerfReportRef := preload("res://scripts/perf_report.gd")
func _page_share() -> void:
	if not bool(Settings.get_value("privacy", "perf_reports_asked")):
		Settings.set_value("privacy", "perf_reports", true)
		Settings.set_value("privacy", "perf_reports_asked", true)
	_para(PerfReportRef.QUESTION, 20)
	_choices("", "share", [[true, "Yes, share"], [false, "No thanks"]], bool(Settings.get_value("privacy", "perf_reports")),
		func(v): Settings.set_value("privacy", "perf_reports", v))
	_para(PerfReportRef.WHAT, 15, Color(1, 1, 1, 0.75))
	_para("Your PC, your choice — it shows how the game runs on different machines, so it can run well on more of them. Change it any time: Settings ▸ Online.", 14, Color(1, 1, 1, 0.55))

func _page_done() -> void:
	_para("You're set!", 22, ACCENT)
	var turn := "%s turn%s" % [Settings.get_value("comfort", "turn_mode"), (" %d°" % int(float(Settings.get_value("comfort", "snap_angle")))) if Settings.get_value("comfort", "turn_mode") == "snap" else ""]
	_para("Name: %s\nAvatar: %s\nHeight: %.2f m%s" % [Settings.get_value("profile", "name"), pretty_avatar(str(Settings.get_value("profile", "avatar"))),
		float(Settings.get_value("profile", "height_m")), ("\nComfort: %s, %s" % [turn, "vignette on" if Settings.get_value("comfort", "vignette") else "vignette off"]) if vr else ""]
		+ "\nPerformance info: %s" % ("shared" if bool(Settings.get_value("privacy", "perf_reports")) else "not shared"))
	var where := "wrist menu ▸ Menu, or the left ≡ button" if vr else "Esc or Tab"
	_para("Change any of it in Settings (%s) ▸ You ▸ Run setup again." % where, 15, Color(1, 1, 1, 0.7))
	if Net.join_file != "" or Net.arg("join") != "":
		_para("Press Finish to join the temple.", 17, OK_C)

## ---------- test hooks ----------
## IRIS_SETUP_AUTO: "name=Tess;avatar=anna;turn=smooth;height=1.80;share=yes;back;finish" — every action PRESSES the real button
## (same signal a click fires), one per ~0.6 s, so the page logic is exercised end to end. Steps not named just press Next.
func _autodrive(spec: String) -> void:
	var want := {}
	for part in spec.split(";", false):
		var kv := part.split("=", true, 1); want[kv[0].strip_edges()] = kv[1].strip_edges() if kv.size() > 1 else ""
	print("[setup] auto: %s" % spec)
	await get_tree().create_timer(1.0).timeout
	if want.has("skip"): _press(_skip_all); return
	var guard := 0
	while is_inside_tree() and not flow.done and guard < 40:
		guard += 1
		await get_tree().create_timer(0.6).timeout
		match flow.step():
			"name":
				if want.has("name") and _name_edit and _name_edit.text != want.name:
					_name_edit.text = want.name; _name_edit.text_changed.emit(want.name); continue
			"avatar":
				var b := _page.find_child("wiz_av_" + str(want.get("avatar", "")), true, false) as Button
				if b and not b.button_pressed: _press(b); continue
			"body":
				if want.has("height"):
					var sl := _page.get_node_or_null("wiz_height") as HSlider
					if sl and absf(sl.value - float(want.height)) > 0.001: sl.value = float(want.height); continue
				elif want.has("skipbody"): _press(_skip_step); continue
			"comfort":
				if want.has("sens") and _sens_slider and is_instance_valid(_sens_slider) and absf(_sens_slider.value - float(want.sens)) > 0.001:
					_sens_slider.value = float(want.sens); continue      # sens=1.35 (desktop, wizscale-1111)
				var b2 := _page.find_child("wiz_turn_" + str(want.get("turn", "")), true, false) as Button
				if b2 and not b2.button_pressed: _press(b2); continue
			"share":                                # share=yes|no (perf-1104)
				var b3 := _page.find_child("wiz_share_" + ("true" if want.get("share", "") == "yes" else "false"), true, false) as Button
				if want.has("share") and b3 and not b3.button_pressed: _press(b3); continue
		_press(_next)

func _press(b: Button) -> void:
	if b and not b.disabled and b.is_visible_in_tree():
		if b.toggle_mode: b.button_pressed = true
		b.pressed.emit()

func _shot_if_asked() -> void:
	var d := OS.get_environment("IRIS_SETUP_SHOTS")
	if d == "" or vr: return
	await get_tree().process_frame; await get_tree().process_frame; await RenderingServer.frame_post_draw
	if not is_inside_tree(): return
	DirAccess.make_dir_recursive_absolute(d)
	var img := get_viewport().get_texture().get_image()
	img.save_png(d.path_join("%d_%s.png" % [flow.i, flow.step()]))

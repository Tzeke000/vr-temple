extends Control
## THE #191 CLIENT (hubapp-1128, Deploy 9E; Zeke 11-28: "the hub is a SEPARATE LAUNCHER APP"). Design = the 11-26 mockups
## (hub9d_look/04a/04b/04c, laid out here in their 1920×1080 px). Its own small Godot project (project/client/, .gdignore'd from
## the game) that SHARES the game's updater + glass kit through symlinks — one source of both.
## Screens: Play ("Ready when you are") · Library (catalogue) · Patch notes · Friends · Settings · Credits · Report a bug.
## Play starts LUMEN through the install's swap stub (its boot-count rollback still guards every game launch) and drops to
## the tray. Updates: hub_update's Updater API (hub9d_look/update_api.md) downloads in the background; only "Relaunch now" (or
## Play while staged) applies it, and nothing is ever force-closed. Friends: hub_presence's Presence.ask (presence_api.md).
## Args (after --): --page=NAME  --play (start LUMEN at once: the stub passes it after an update)  --game=PATH  --temple=H:P
##   --shot=PNG (save the window after the entrance, then quit — stills)  --demo (sample friends + a staged update, stills only)
const Brand := preload("res://scripts/brand.gd")
const Link := preload("res://scripts/game_link.gd")
const Presence := preload("res://scripts/updater/presence.gd")
const WHO_EVERY_S := 30.0                     ## presence_api.md poll rule: 30 s while the window is open, none in the tray
const INTRO := "res://scenes/hub/intro.tscn"   ## hub_intro (hubintro-1128): emits `finished`; symlinked like the kit (absent ⇒ skipped)
const CFG := "user://client.cfg"
const ALIVE := "user://client.alive"   ## re-written every 2 s while I run
const SHOW := "user://client.show"     ## a second start asks me to come forward
const CHECK_EVERY_S := 1800.0
const FIRST_RETRY_S := 15.0   ## (hubsetup-1128) the hub Setup's first start: no game yet ⇒ retry the lane until it answers (a new key
                              ## works the moment Zeke approves it — the game's own join retry is ≤ 15 s too)
const W := 1920.0
const H := 1080.0
const NONE := Color(0, 0, 0, 0)

var cfg := ConfigFile.new()
var stage := Control.new()                   ## the 1920×1080 design canvas, centred
var pages := {}
var tabs := {}
var page := ""
var game_up := false
var _status: Label
var _bar: ColorRect
var _bar_text: Label
var _bar_right: Label
var _play: Button
var _banner: Control
var _friends_box: VBoxContainer
var _pill: Label
var _tray: StatusIndicator
var _intro_pending := false
var _info := {}
var _dl: Button
var _versioned := []                ## [label, template]: {v} = BUILD x, {s} = install size (refreshed from info())
var _game_ctl: Array[Control] = []

func _args() -> Dictionary:
	var d := {}
	for a in OS.get_cmdline_user_args():
		d[a.trim_prefix("--").get_slice("=", 0)] = a.get_slice("=", 1) if "=" in a else "1"
	return d

func _ready() -> void:
	# ONE client: a second start (a shortcut clicked while I'm in the tray) asks the live one to show itself — or, from the
	# LUMEN shortcut (--play, Zeke 11-29), to start the game — then quits
	if Time.get_unix_time_from_system() - FileAccess.get_modified_time(ALIVE) < 6 and not _args().has("shot"):
		FileAccess.open(SHOW, FileAccess.WRITE).store_string("play" if Updater.wants_play() else ""); get_tree().quit(); return
	_beat()
	cfg.load(CFG)
	get_tree().auto_accept_quit = false
	get_window().title = "#191 Client"
	theme = HubStyle.theme()
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var bd := GlassBackdrop.new()
	bd.live = false   # the galaxy is a still: blur it once per resize, not every frame (measured: see the hubapp report)
	add_child(bd)
	var sky := TextureRect.new()
	sky.texture = load("res://art/galaxy.jpg")
	sky.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sky.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bd.space.add_child(sky)
	bd.space.size_changed.connect(func() -> void: sky.size = Vector2(bd.space.size))
	sky.size = Vector2(bd.space.size)
	stage.size = Vector2(W, H)
	add_child(stage)
	resized.connect(_center); _center()
	_build_nav()
	for p in ["play", "library", "notes", "friends", "settings", "credits", "bug"]:
		var c := Control.new(); c.size = stage.size; c.mouse_filter = MOUSE_FILTER_IGNORE; c.visible = false
		stage.add_child(c); pages[p] = c
		call("_page_" + p, c)
	_build_footer()
	_build_tray()
	Updater.info_changed.connect(_on_info)
	Updater.staged.connect(_on_staged)
	var a := _args()
	# COLD START = this process is fresh and not the relaunch after an update (--play). Returning from the game re-shows the
	# SAME process, which never replays it. The first Play after a cold start passes --intro (hub_vr: the headset's window).
	_intro_pending = not Updater.wants_play() and bool(cfg.get_value("client", "intro", true))
	show_page(a.get("page", "play"))
	if a.has("demo"): _demo()
	if _intro_pending and not a.has("shot") and ResourceLoader.exists(INTRO):
		await _intro()
	_enter(pages[page])
	_on_info(Updater.info() if not a.has("demo") else _info)
	if Updater.wants_play(): play()
	if not a.has("demo"): _who_loop()
	if a.has("shot"):
		OS.low_processor_usage_mode = false   # an idle low-processor window draws no frames ⇒ frame_post_draw would never come
		await get_tree().create_timer(1.4).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(a.shot)
		get_tree().quit(); return
	while is_inside_tree():   # boot + every CHECK_EVERY_S (update_api.md: hub_app owns the timer)
		await Updater.check()
		await get_tree().create_timer(FIRST_RETRY_S if Updater.game_missing() and Updater.state != "staged" else CHECK_EVERY_S).timeout

func _center() -> void:
	var k := minf(size.x / W, size.y / H)
	stage.scale = Vector2(k, k)
	stage.position = (size - Vector2(W, H) * k) / 2.0

## ------------------------------------------------------------------ building blocks
func _glass(parent: Control, r: Rect2, radius := 36.0, pad := Vector2(40, 40)) -> GlassPanel:
	var g := GlassPanel.new()
	g.radius = radius
	var sb := StyleBoxEmpty.new()
	sb.content_margin_left = pad.x; sb.content_margin_right = pad.x; sb.content_margin_top = pad.y; sb.content_margin_bottom = pad.y
	g.add_theme_stylebox_override("panel", sb)
	g.position = r.position; g.custom_minimum_size = r.size
	parent.add_child(g)
	return g

func _label(parent: Node, text: String, variation := &"", pos := Vector2.ZERO, color := NONE, fsize := 0) -> Label:
	var l := Label.new()
	l.text = text; l.theme_type_variation = variation; l.position = pos
	if color.a > 0: l.add_theme_color_override("font_color", color)
	if fsize > 0: l.add_theme_font_size_override("font_size", fsize)
	parent.add_child(l)
	return l

func _vbox(parent: Node, sep := 16) -> VBoxContainer:
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", sep); parent.add_child(v); return v

func _button(parent: Node, text: String, cb: Callable, variation := &"") -> Button:
	var b := Button.new()
	b.text = text; b.theme_type_variation = variation; b.pressed.connect(cb)
	b.pivot_offset = Vector2(60, 20)
	b.button_down.connect(func() -> void: HubStyle.tween(create_tween(), b, "scale", Vector2.ONE * 0.98, HubStyle.FAST))
	b.button_up.connect(func() -> void: HubStyle.tween(create_tween(), b, "scale", Vector2.ONE, HubStyle.BASE))
	parent.add_child(b)
	return b

## the mockup's primary pill: light, dark text, a dark disc with ↗ flush right
func _primary(parent: Control, r: Rect2, text: String, cb: Callable) -> Button:
	var b := _button(parent, text, cb, &"AccentButton")
	b.position = r.position; b.custom_minimum_size = r.size; b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var d := r.size.y - 20.0
	var disc := Panel.new()
	var sb := StyleBoxFlat.new(); sb.bg_color = HubStyle.DISC; sb.set_corner_radius_all(999); sb.anti_aliasing_size = 1.0
	disc.add_theme_stylebox_override("panel", sb)
	disc.position = Vector2(r.size.x - d - 10, 10); disc.size = Vector2(d, d); disc.mouse_filter = MOUSE_FILTER_IGNORE
	b.add_child(disc)
	var arrow := _label(disc, "↗", &"", Vector2.ZERO, HubStyle.PILL, int(d * 0.4))
	arrow.size = disc.size; arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	b.mouse_entered.connect(func() -> void: HubStyle.tween(create_tween(), disc, "position", Vector2(r.size.x - d - 6, 8), HubStyle.FAST))
	b.mouse_exited.connect(func() -> void: HubStyle.tween(create_tween(), disc, "position", Vector2(r.size.x - d - 10, 10), HubStyle.BASE))
	return b

func _eyebrow(parent: Control, pos: Vector2, text: String) -> GlassPanel:
	var g := _glass(parent, Rect2(pos, Vector2.ZERO), 16, Vector2(17, 6))
	_label(g, text, &"MonoLabel", Vector2.ZERO, Color("becdeb"), 15)
	return g

## ------------------------------------------------------------------ nav + footer + tray
func _build_nav() -> void:
	_label(stage, "EXPERIMENT #191", &"", Vector2(70, 52), Color("e1e8f6"), 17).add_theme_font_override("font", HubStyle.font(500, 0, HubStyle.UNBOUNDED))
	var g := _glass(stage, Rect2(660, 36, 600, 60), 30, Vector2(24, 0))
	var row := HBoxContainer.new(); row.alignment = BoxContainer.ALIGNMENT_CENTER; row.add_theme_constant_override("separation", 6)
	g.add_child(row)
	for t in [["library", "Library"], ["notes", "Patch notes"], ["friends", "Friends"], ["settings", "Settings"]]:
		tabs[t[0]] = _button(row, t[1], show_page.bind(t[0]), &"TabButton")
	_pill = _label(stage, "", &"MonoLabel", Vector2(1500, 54), Color("8cdcbe"), 16)
	_pill.size = Vector2(350, 24); _pill.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

func _build_footer() -> void:
	var row := HBoxContainer.new(); row.position = Vector2(56, 1020); row.add_theme_constant_override("separation", 0)
	stage.add_child(row)
	for t in [["Report a bug", show_page.bind("bug")], ["Credits", show_page.bind("credits")], ["Quit", quit_client]]:
		var b := _button(row, t[0], t[1], &"TabButton"); b.add_theme_font_size_override("font_size", 16)
		b.add_theme_font_override("font", HubStyle.font(300, 0, HubStyle.MONO))

func _build_tray() -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_STATUS_INDICATOR): return
	var menu := PopupMenu.new()
	menu.add_item("Open #191 Client", 0); menu.add_item("Relaunch to update", 1); menu.add_separator(); menu.add_item("Quit", 2)
	menu.id_pressed.connect(func(id: int) -> void: [show_window, relaunch_now, quit_client][id].call())
	add_child(menu)
	_tray = StatusIndicator.new()
	_tray.icon = load("res://art/tray.png"); _tray.tooltip = "#191 Client"
	add_child(_tray)
	_tray.menu = _tray.get_path_to(menu)
	_tray.pressed.connect(func(_b: int, _p: Vector2i) -> void: show_window())

func show_page(p: String) -> void:
	if not pages.has(p) or p == page: return
	if page != "": pages[page].visible = false
	page = p; pages[p].visible = true
	for k in tabs:
		var on: bool = k == p or (k == "library" and p == "play")
		tabs[k].add_theme_color_override("font_color", HubStyle.TEXT if on else HubStyle.DIM)
		tabs[k].add_theme_font_override("font", HubStyle.font(600 if on else 400))
	if is_node_ready(): _enter(pages[p])

## entrance: every glass panel rises RISE px and fades in, staggered; the Play pill lands last (beat sheet 17–20 s)
func _enter(root: Control) -> void:
	var i := 0
	for g in root.find_children("*", "GlassPanel", true, false):
		if g.get_parent() == root: g.enter(i * HubStyle.STAGGER); i += 1

## ------------------------------------------------------------------ pages
func _page_play(p: Control) -> void:
	var veil := ColorRect.new()   # the mockup's dark centre veil so the type reads over the galaxy core
	veil.size = Vector2(W, H); veil.mouse_filter = MOUSE_FILTER_IGNORE
	veil.material = ShaderMaterial.new()
	veil.material.shader = load("res://scripts/veil.gdshader")
	p.add_child(veil)
	_status = _label(p, "", &"MonoLabel", Vector2(0, 492), Color("a0b0cc"), 20)
	_status.size.x = W; _status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var eb := _eyebrow(p, Vector2(0, 314), "")
	_versioned.append([eb.get_child(0), "%s · {v}" % Brand.NAME])
	eb.resized.connect(func() -> void: eb.position.x = (W - eb.size.x) / 2.0)
	var t := _label(p, "Ready when you are.", &"TitleLabel", Vector2(0, 380))
	t.size.x = W; t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var bezel := _glass(p, Rect2(660, 580, 600, 120), 60, Vector2(10, 10))
	_play = _primary(bezel, Rect2(0, 0, 580, 100), "Play %s" % Brand.NAME, play)
	_play.add_theme_font_size_override("font_size", 36)
	var bar := _glass(p, Rect2(660, 730, 600, 82), 26, Vector2(28, 14))
	var col := _vbox(bar, 14)
	var top := HBoxContainer.new(); col.add_child(top)
	_bar_text = _label(top, "", &"MonoLabel"); _bar_text.size_flags_horizontal = SIZE_EXPAND_FILL
	_bar_right = _label(top, "", &"MonoLabel")
	_dl = _button(top, "Download", func() -> void: Updater.start_download(), &"TabButton"); _dl.visible = false
	var track := ColorRect.new(); track.color = Color(1, 1, 1, 0.08); track.custom_minimum_size = Vector2(544, 6); col.add_child(track)
	_bar = ColorRect.new(); _bar.color = HubStyle.ACCENT; _bar.size = Vector2(0, 6); track.add_child(_bar)
	var row := HBoxContainer.new(); row.position = Vector2(700, 840); row.add_theme_constant_override("separation", 40); p.add_child(row)
	for b in [["Desktop mode", play.bind(true)], ["Join a friend", show_page.bind("friends")]]:
		var pb := _button(row, b[0], b[1]); pb.custom_minimum_size = Vector2(240, 60); pb.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_banner = _glass(p, Rect2(660, 196, 600, 0), 30, Vector2(28, 14))
	var brow := HBoxContainer.new(); _banner.add_child(brow)
	_label(brow, "Update ready", &"", Vector2.ZERO, HubStyle.TEXT, 20).size_flags_horizontal = SIZE_EXPAND_FILL
	_button(brow, "Later", func() -> void: _banner.visible = false)
	_button(brow, "Relaunch now", relaunch_now, &"AccentButton").add_theme_font_size_override("font_size", 20)
	_banner.visible = false

func _page_library(p: Control) -> void:
	var card := _glass(p, Rect2(70, 150, 1110, 830), 36, Vector2(8, 8))
	var art := TextureRect.new(); art.texture = load("res://art/lumen_card.jpg")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.custom_minimum_size = Vector2(1094, 560); art.size_flags_vertical = SIZE_SHRINK_BEGIN
	art.material = ShaderMaterial.new(); art.material.shader = load("res://scripts/card_fade.gdshader")
	card.add_child(art)
	var over := Control.new(); over.mouse_filter = MOUSE_FILTER_IGNORE; card.add_child(over)
	_eyebrow(over, Vector2(40, 350), "VR · MULTIPLAYER · PHYSICS")
	_label(over, Brand.NAME, &"TitleLabel", Vector2(36, 378), NONE, 96).add_theme_font_override("font", HubStyle.font(700, 0, HubStyle.UNBOUNDED))
	_versioned.append([_label(over, "", &"MonoLabel", Vector2(42, 506), Color("aab8d2"), 20), "{v}  ·  {s}"])
	_label(over, "Bikes, earth-bending, guns that feel heavy.\nFriends-only servers. Your hands are the controller.", &"",
		Vector2(42, 590), Color("d6deee"), 26)
	_primary(over, Rect2(42, 714, 320, 72), "Play", show_page.bind("play"))
	var pn := _button(over, "Patch notes", show_page.bind("notes")); pn.position = Vector2(384, 714); pn.custom_minimum_size = Vector2(228, 72)
	for i in 3:   # the mockup's teasers (Zeke's studio slate) — not buttons yet
		var c: Array = [["EXPERIMENT 192 · COMING SOON", "VEY", "story mode · the Vey system"], ["SOON", "EXPERIMENT 193", "sealed"],
			["UTILITIES", "Tools", "servers · mods · logs"]][i]
		var g := _glass(p, Rect2(1220, 150 + i * 270, 630, 230), 30, Vector2(32, 26))
		var v := _vbox(g, 10)
		var e := _eyebrow(v, Vector2.ZERO, c[0]); e.size_flags_horizontal = SIZE_SHRINK_BEGIN
		_label(v, c[1], &"HeadingLabel", Vector2.ZERO, NONE, 48 if i == 0 else 34)
		_label(v, c[2], &"MonoLabel", Vector2.ZERO, Color("a0b0cc"), 19)

## (Zeke 11-29) EVERY patch of the selected game: a list of title + a few sentences; click one → its full notes
var _notes_body: VBoxContainer
func _page_notes(p: Control) -> void:
	var g := _glass(p, Rect2(260, 150, 1400, 840), 36, Vector2(60, 48))
	var sc := ScrollContainer.new(); sc.custom_minimum_size = Vector2(1280, 744)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; g.add_child(sc)
	_notes_body = _vbox(sc, 18); _notes_body.size_flags_horizontal = SIZE_EXPAND_FILL
	notes_list()

func _notes_clear(heading: String) -> void:
	for c in _notes_body.get_children(): c.queue_free()
	_label(_notes_body, heading, &"HeadingLabel", Vector2.ZERO, NONE, 48)

func _patch_head(parent: Control, n: Dictionary) -> void:
	_eyebrow(parent, Vector2.ZERO, "PATCH %s · %s" % [n.get("patch", ""), str(n.get("date", "")).to_upper()]).size_flags_horizontal = SIZE_SHRINK_BEGIN

func notes_list() -> void:
	var notes := patch_notes()
	_notes_clear("%s patch notes" % Brand.NAME if notes else "No patch notes in this build yet.")
	for n in notes:
		var card := _glass(_notes_body, Rect2(), 22, Vector2(32, 20))
		card.mouse_filter = MOUSE_FILTER_STOP; card.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		card.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT: notes_full(n))
		var v := _vbox(card, 8)
		v.mouse_filter = MOUSE_FILTER_IGNORE
		_patch_head(v, n)
		_label(v, str(n.get("title", "")), &"", Vector2.ZERO, HubStyle.TEXT, 30)
		var s := _label(v, str(n.get("summary", "")), &"", Vector2.ZERO, Color("c4cee2"), 20)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD; s.custom_minimum_size.x = 1180
		for l in v.find_children("*", "Control", true, false): l.mouse_filter = MOUSE_FILTER_IGNORE   # the card takes the click

func notes_full(n: Dictionary) -> void:
	_notes_clear(str(n.get("title", "")))
	_button(_notes_body, "← All patches", notes_list, &"TabButton").size_flags_horizontal = SIZE_SHRINK_BEGIN
	_patch_head(_notes_body, n)
	_label(_notes_body, str(n.get("summary", "")), &"", Vector2.ZERO, Color("c4cee2"), 22).autowrap_mode = TextServer.AUTOWRAP_WORD
	for it in n.get("items", []):
		var row := _glass(_notes_body, Rect2(), 18, Vector2(28, 14))
		var h := HBoxContainer.new(); h.add_theme_constant_override("separation", 0); row.add_child(h)
		_label(h, str(it[0]), &"MonoLabel", Vector2.ZERO, HubStyle.TAGS.get(str(it[0]), HubStyle.MUTED), 18).custom_minimum_size.x = 100
		var t := _label(h, str(it[1]), &"", Vector2.ZERO, Color("dee4f2"), 24)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD; t.size_flags_horizontal = SIZE_EXPAND_FILL

func _page_friends(p: Control) -> void:
	var g := _glass(p, Rect2(460, 150, 1000, 0), 36, Vector2(60, 48))
	var v := _vbox(g, 18)
	_label(v, "Friends online", &"HeadingLabel", Vector2.ZERO, NONE, 48)
	_friends_box = _vbox(v, 12)

func _page_settings(p: Control) -> void:
	var g := _glass(p, Rect2(460, 150, 1000, 0), 36, Vector2(60, 48))
	var v := _vbox(g, 22)
	_label(v, "Settings", &"HeadingLabel", Vector2.ZERO, NONE, 48)
	for s in [["update", "auto_download", "Download updates in the background"], ["client", "intro", "Play the intro when the client starts"]]:
		var c := CheckButton.new(); c.text = s[2]; c.button_pressed = bool(cfg.get_value(s[0], s[1], true))
		c.toggled.connect(func(on: bool) -> void: cfg.set_value(s[0], s[1], on); cfg.save(CFG))
		v.add_child(c)
	# passthrough to the GAME's settings.cfg (read at its boot): greyed out while it runs, so the two never race a save
	var gc := Link.game_cfg()
	var vol := HSlider.new(); vol.max_value = 1.0; vol.step = 0.05; vol.value = float(gc.get_value("audio", "master", 0.8))
	var win := OptionButton.new()
	for m in ["windowed", "borderless", "exclusive"]: win.add_item(m.capitalize())
	win.selected = maxi(0, ["windowed", "borderless", "exclusive"].find(str(gc.get_value("graphics", "window_mode", "windowed"))))
	for r in [["%s volume" % Brand.NAME, vol, "value_changed", "audio", "master"], ["%s window" % Brand.NAME, win, "item_selected", "graphics", "window_mode"]]:
		var h := HBoxContainer.new(); v.add_child(h)
		_label(h, r[0], &"", Vector2.ZERO, NONE, 22).custom_minimum_size.x = 420
		r[1].size_flags_horizontal = SIZE_EXPAND_FILL; h.add_child(r[1]); _game_ctl.append(r[1])
		r[1].connect(r[2], func(x) -> void:
			var c := Link.game_cfg()
			c.set_value(r[3], r[4], ["windowed", "borderless", "exclusive"][x] if r[1] is OptionButton else x)
			c.save(Link.game_cfg_path()))
	_label(v, "Everything else lives in %s ▸ Settings (Esc on desktop, the wrist menu in VR)." % Brand.NAME,
		&"MonoLabel", Vector2.ZERO, Color("c4cee2"), 17).autowrap_mode = TextServer.AUTOWRAP_WORD

func _page_credits(p: Control) -> void:
	var g := _glass(p, Rect2(260, 150, 1400, 840), 36, Vector2(48, 40))
	var sc := ScrollContainer.new(); sc.custom_minimum_size = Vector2(1300, 760); g.add_child(sc)
	var l := _label(sc, FileAccess.get_file_as_string("res://CREDITS.txt"), &"MonoLabel", Vector2.ZERO, Color("c4cee2"), 15)
	l.custom_minimum_size.x = 1280; l.autowrap_mode = TextServer.AUTOWRAP_WORD

func _page_bug(p: Control) -> void:
	var g := _glass(p, Rect2(460, 260, 1000, 0), 36, Vector2(60, 48))
	var v := _vbox(g, 18)
	_label(v, "Report a bug", &"HeadingLabel", Vector2.ZERO, NONE, 48)
	_label(v, ("Bug reports are sent from inside %s, so they carry your game log and a screenshot of what you saw:\n" +
		"desktop — Esc ▸ Report a bug · VR — wrist menu ▸ Report a bug.") % Brand.NAME, &"", Vector2.ZERO, Color("d6deee"), 22
		).autowrap_mode = TextServer.AUTOWRAP_WORD
	_button(v, "Play %s to report" % Brand.NAME, play.bind(false)).size_flags_horizontal = SIZE_SHRINK_BEGIN

## ------------------------------------------------------------------ data
func _version() -> String:
	return "BUILD " + (str(_info.get("current", "")) if str(_info.get("current", "")) != "" else "dev").to_upper()

func _size_text() -> String:
	var b := 0
	for f in Updater.installed.get("files", []): b += int(f.get("size", 0))
	return "%.1f GB" % (b / 1073741824.0) if b > 0 else ""

## patch notes ship as a RELEASE FILE (patch_notes.json beside the exe; listed in the signed manifest like every file, so
## it is as trusted as the game). The staged one (the next release) wins once it is downloaded. Newest first; the selected game's only.
func patch_notes() -> Array:
	var ps := ["res://patch_notes.json"]
	if Updater.install_dir != "": ps = [Updater.install_dir.path_join("_update/files/patch_notes.json"), Updater.install_dir.path_join("patch_notes.json")] + ps
	for p in ps:
		var j = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else null
		if j is Array and not j.is_empty():   # per GAME (Zeke 11-29): only the selected game's patches (an entry without one = LUMEN's)
			return j.filter(func(e) -> bool: return e is Dictionary and str(e.get("game", Brand.NAME)) == Brand.NAME)
	return []

var who := {}                                ## the last Presence.ask() answer (presence_api.md)

## WHO'S ONLINE (hub_presence): ask on show, then every WHO_EVERY_S while the window is open; never two asks at once
func _who_loop() -> void:
	while is_inside_tree():
		if not in_tray: _show_who(await Presence.ask(self))
		await get_tree().create_timer(WHO_EVERY_S).timeout

func _show_who(r: Dictionary) -> void:
	who = r
	var you := str(r.get("you", ""))
	var others: Array = r.get("players", []).filter(func(p: Dictionary) -> bool: return str(p.get("name", "")) != you)
	var off := r.has("error")
	_pill.text = "○  offline" if off else "●  online · %d friend%s" % [others.size(), "" if others.size() == 1 else "s"]
	_pill.add_theme_color_override("font_color", HubStyle.MUTED if off else Color("8cdcbe"))
	for c in _friends_box.get_children(): c.queue_free()
	var err := str(r.get("error", ""))
	if off: _label(_friends_box, ("Ask Zeke for a new invite (%s)." % err) if "invite" in err or "join code" in err else err.capitalize(), &"MutedLabel")
	elif others.is_empty(): _label(_friends_box, "Nobody's on right now. Friends you've invited show up here when they join.", &"MutedLabel")
	for p in others:
		var row := _glass(_friends_box, Rect2(), 18, Vector2(28, 10))
		var h := HBoxContainer.new(); h.add_theme_constant_override("separation", 18); row.add_child(h)
		_label(h, "●", &"", Vector2.ZERO, HubStyle.ONLINE, 18)
		_label(h, str(p.name), &"", Vector2.ZERO, HubStyle.TEXT, 24).size_flags_horizontal = SIZE_EXPAND_FILL
		_label(h, " · ".join(PackedStringArray([str(p.get("where", "")), "for %d min" % maxi(1, (int(r.get("now", 0)) - int(p.get("since", 0))) / 60)].filter(func(x: String) -> bool: return x != ""))), &"MonoLabel")
		_button(h, "Join", play.bind(false))   # one temple world: joining a friend = Play (presence_api.md)

func _demo() -> void:   # stills only
	_show_who({"you": "Zeke", "now": 6000, "players": [{"name": "Zeke", "since": 5000}, {"name": "Bee", "since": 4500, "where": "temple"},
		{"name": "Rook", "since": 5700, "where": "avenue"}, {"name": "Iris", "since": 0, "where": "Lumen"}]})
	_info = {"current": "9e", "state": "staged", "progress": 1.0, "available": "9e.1"}
	_banner.visible = true

## the update bar + the Play pill + the online pill, from Updater.info() (update_api.md)
func _on_info(i: Dictionary) -> void:
	_info = i
	var st := str(i.get("state", "off"))
	var staged := st == "staged"
	_play.text = ("Update & play" if staged else "Play %s" % Brand.NAME) if not game_up else "%s is running" % Brand.NAME
	var first := Updater.game_missing()   # (hubsetup-1128) the hub Setup's first start: the game is still being downloaded
	if first: _play.text = "Install & play" if staged else ("Starts when downloaded" if _play_when_ready else "Play when downloaded")
	_play.disabled = game_up
	for c in _game_ctl: c.set("editable" if c is HSlider else "disabled", not game_up if c is HSlider else game_up)
	_status.text = "Playing now — the client waits in the tray" if game_up else ("Desktop or VR — your headset is picked up when %s starts" % Brand.NAME)
	_bar_text.text = {"staged": "Update ready — relaunch to finish", "failed": str(i.get("error", "Update check failed")),
		"checking": "Checking for updates…", "available": "%s %s is available" % [Brand.NAME, i.get("available", "")],
		"downloading": "Downloading %s" % i.get("available", "")}.get(st, "Up to date")
	if first: _bar_text.text = {"staged": "%s is downloaded — Play installs it" % Brand.NAME, "downloading": "Downloading %s %s" % [Brand.NAME, i.get("available", "")],
		"failed": str(i.get("error", "")) if not "couldn't reach" in str(i.get("error", "")) else ("Waiting for Zeke to approve your key — the download starts by itself"
			if FileAccess.file_exists(Updater.install_dir.path_join("tunnel.txt")) else "Can't reach the temple yet — trying again every few seconds")}.get(st, "Connecting to the temple…")
	_bar.size.x = 544.0 * (float(i.get("progress", 0.0)) if st in ["downloading", "staged"] else (1.0 if st == "current" else 0.0))
	_bar_right.text = "%.0f / %.0f MB" % [i.get("mb", 0.0), i.get("mb_total", 0.0)] if st == "downloading" else _size_text()
	_dl.visible = st == "available"
	_bar_text.get_parent().get_parent().get_parent().visible = st != "off"   # dev / not an install: no bar (update_api.md)
	if _tray: _tray.tooltip = "#191 Client — " + _bar_text.text
	for e in _versioned: e[0].text = str(e[1]).format({"v": _version(), "s": _size_text()}).trim_suffix("  ·  ")

## ------------------------------------------------------------------ the game
var _game_pid := 0
var _play_when_ready := false
var _play_ms := 0
var _seen_game := false
const BOOT_GRACE_MS := 90000   ## Play → LUMEN's first heartbeat: the stub exits at once and a 4 GB game boots for a while
## Play: a staged update is applied FIRST (Updater relaunches the client with --play, which then starts the game); else
## LUMEN through the install's stub (its rollback check). --game=PATH: tests/dev boxes.
func play(desktop := false) -> void:
	if game_up: return
	if str(_info.get("state", "")) == "staged": relaunch_now(); return
	if Updater.game_missing():   # (hubsetup-1128) nothing to start yet: Play = "start it once it's downloaded" (Updater.staged above)
		_play_when_ready = true; _on_info(_info); return
	var args := ["--desktop"] if desktop else []
	if _intro_pending: args.append("--intro"); _intro_pending = false
	var exe: String = _args().get("game", "")
	_game_pid = OS.create_process(exe, args) if exe != "" else Updater.play(args)
	if _game_pid <= 0: _status.text = "Couldn't start %s — is it installed next to the client?" % Brand.NAME; return
	game_up = true; _seen_game = false; _play_ms = Time.get_ticks_msec()
	_on_info(_info)
	if _tray: to_tray(true)

func _on_staged(_v: String) -> void:
	_banner.visible = not Updater.game_missing()   # (hubsetup-1128) a first download is no "update"; Play said "start when ready"
	if _play_when_ready: relaunch_now()

## the ONLY way an update is applied: the player's click. The stub waits for this app AND a running game (the game asks
## its own player — Updater._on_staged); nothing is ever force-closed.
func relaunch_now() -> void:
	if str(_info.get("state", "")) == "staged": Updater.relaunch_now()

func show_window() -> void:
	to_tray(false)
	get_window().move_to_foreground()

## in the tray the client draws NOTHING (the game owns the GPU): render loop off; TRAY_FPS idle, BUSY_FPS while the Updater works —
## its lane moves ≤ one 64 KB ENet window per client frame (LaneSource notes), so 4 fps would cap a download at ~256 KB/s
const TRAY_FPS := 4
const BUSY_FPS := 30
var in_tray := false
func to_tray(on: bool) -> void:
	in_tray = on
	RenderingServer.render_loop_enabled = not on
	Engine.max_fps = (BUSY_FPS if Updater.busy else TRAY_FPS) if on else 0
	get_window().visible = not on

func quit_client() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ALIVE))
	get_tree().quit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _tray and (game_up or Updater.busy): to_tray(true)   # keeps the download going / the game watched
		else: quit_client()

## is the game up? Updater.other_pid() = the game's heartbeat file (no process listing); dev: the pid we started
var _poll_t := 0.0
func _process(dt: float) -> void:
	_poll_t += dt
	if _poll_t < 2.0: return
	_poll_t = 0.0
	_beat()
	if in_tray: Engine.max_fps = BUSY_FPS if Updater.busy else TRAY_FPS
	if FileAccess.file_exists(SHOW):
		var go := FileAccess.get_file_as_string(SHOW) == "play"
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SHOW))
		if go and not game_up: play()
		else: show_window()
	var beat := Updater.other_pid() > 0 if Updater.enabled else (_game_pid > 0 and OS.is_process_running(_game_pid))
	_seen_game = _seen_game or beat
	var up := beat or (game_up and not _seen_game and Time.get_ticks_msec() - _play_ms < BOOT_GRACE_MS)
	if up == game_up: return
	game_up = up; _on_info(_info)
	if not up and in_tray: to_tray(false)   # back from the game: no intro replay, no focus grab

func _beat() -> void:
	FileAccess.open(ALIVE, FileAccess.WRITE).store_string(str(OS.get_process_id()))

## ------------------------------------------------------------------ intro hook (hub_intro fills INTRO)
func _intro() -> void:
	stage.modulate.a = 0.0
	var n: Node = load(INTRO).instantiate()
	add_child(n)
	if n.has_signal("finished"): await n.finished
	n.queue_free()
	stage.modulate.a = 1.0

class_name HintText
extends Node3D
## THE ONE HINT (textui-1109, DK-53 — Zeke 11-08 21:19–21:20, headset session): every yellow hint/notice (first entry,
## calibrate, web mode, spleef, mic, updater, …) goes through this. His rules: "one long, long text … head-locked — anything
## at the EDGES of the FOV can never be read" ⇒ SHORT, WRAPPED into a compact block that FITS the view, at the BOTTOM so you
## look DOWN at it (never covering what you're doing), and NOT head-locked full width.
##
## The numbers (research, textui_1109 report): comfortable VR reading text ≈ 1.2–1.8° (Solum 2019; Dingler et al. 1.8°;
## Frontiers 2023 ≈ 1.4°) ⇒ a LINE of LINE_DEG = 2.0° (capitals ≈ 1.4°); a passage narrow enough to read with the eyes alone
## (no head turn: the comfortable eye-only zone is ≈ ±15°) ⇒ MAX_W_DEG = 28° wide; the lower comfort zone 15–25° below eye
## level (Zeke's own number; readers already tilt down to read) ⇒ ELEV_DEG = −20° from the horizon; ~1.1 m away (inside the
## 1–2 m comfortable focus band, closer than most of the world so it reads as "yours").
## PLACEMENT = LAZY-FOLLOW, not head-locked: its height is fixed relative to the HORIZON (look down = it comes up into the
## middle of your view and stays put while you read it); it only turns with you once your head has turned more than
## DEAD_ZONE_DEG away, then glides back (half-life FOLLOW_HL). Its position always rides your head (elevator/locomotion: no lag).
## Desktop/flat: the same words, wrapped to ≤ FLAT_W_FRAC of the window, bottom-centre above the screen edge (flat_rect()).
const DIST := 1.1
const ELEV_DEG := -20.0
const MAX_W_DEG := 28.0
const LINE_DEG := 2.0
const MAX_LINES := 3
const DEAD_ZONE_DEG := 20.0
const FOLLOW_HL := 0.18
const COLOR := Color(1, 0.85, 0.5)            ## the hint yellow players know
const FLAT_W_FRAC := 0.5
const FLAT_BOTTOM_FRAC := 0.12                ## flat: the block's bottom edge this far above the window's bottom

var label: Label3D
var head: Node3D                             ## the camera it follows
var _yaw := 0.0
var _following := false
var _shown_at := 0.0
var _secs := 3.5
var raw_text := ""                           ## the text as asked (before fit() wraps/cuts it) — tests + the probe read this

## metres subtending `deg` (full angle) at `dist`
static func span_m(deg: float, dist := DIST) -> float:
	return 2.0 * dist * tan(deg_to_rad(deg) * 0.5)

static func make(cam: Node3D) -> HintText:
	var h := HintText.new(); h.name = "Hint"; h.head = cam
	h.top_level = true; h.visible = false
	var l := Label3D.new(); l.name = "Words"; TextBoard.exempt(l, "hud")   # in the player's view, not the world
	l.font_size = 40
	var f: Font = ThemeDB.fallback_font
	l.pixel_size = span_m(LINE_DEG) / f.get_height(l.font_size)
	l.outline_size = 8; l.modulate = COLOR; l.no_depth_test = true; l.fixed_size = false
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.width = span_m(MAX_W_DEG) / l.pixel_size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.render_priority = 3; l.outline_render_priority = 2
	h.label = l; h.add_child(l)
	TextBoard.board(l, Color(1.0, 0.75, 0.3), true)
	return h

## the text it will really show: at most MAX_LINES wrapped lines (a longer one is cut with "…" — keep hints SHORT)
static func fit(text: String, l: Label3D) -> String:
	var t := text.strip_edges()
	if lines_of(t, l) <= MAX_LINES: return t
	var words := t.split(" ")
	while words.size() > 1:
		words.remove_at(words.size() - 1)
		var c := " ".join(words) + "…"
		if lines_of(c, l) <= MAX_LINES: return c
	return t.left(24) + "…"

## how many lines `text` wraps to in this label's width
static func lines_of(text: String, l: Label3D) -> int:
	var f: Font = l.font if l.font else ThemeDB.fallback_font
	var sz := f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, l.width, l.font_size)
	return int(round(sz.y / f.get_height(l.font_size)))

func show_text(t: String, secs := 3.5) -> void:
	raw_text = t
	label.text = fit(t, label)
	TextBoard.refit(label)
	_secs = secs; _shown_at = Time.get_ticks_msec() / 1000.0
	if not visible: _yaw = _head_yaw(); _following = false
	visible = true
	_place(0.0)

func hide_text() -> void: visible = false

func _head_yaw() -> float:
	if head == null or not head.is_inside_tree(): return 0.0
	var f := -head.global_transform.basis.z
	return atan2(-f.x, -f.z)

## the hint's world transform for a head at `origin` and a follow yaw `yaw` (pure — the unit tests call it)
static func pose_for(origin: Vector3, yaw: float) -> Transform3D:
	var e := deg_to_rad(ELEV_DEG)
	var dir := Vector3(-sin(yaw) * cos(e), sin(e), -cos(yaw) * cos(e))
	var at := origin + dir * DIST
	var t := Transform3D(Basis(), at)
	return t.looking_at(origin, Vector3.UP, true)        # +Z (the label's readable side) faces the eye, tilted up to it

func _process(dt: float) -> void:
	if not visible: return
	if Time.get_ticks_msec() / 1000.0 - _shown_at > _secs: visible = false; return
	_place(dt)

func _place(dt: float) -> void:
	if head == null or not head.is_inside_tree(): return
	var hy := _head_yaw()
	var off := wrapf(hy - _yaw, -PI, PI)
	if absf(off) > deg_to_rad(DEAD_ZONE_DEG): _following = true
	if _following:
		_yaw = wrapf(_yaw + off * (1.0 - pow(0.5, dt / FOLLOW_HL)), -PI, PI)
		if absf(off) < deg_to_rad(2.0): _following = false
	global_transform = pose_for(head.global_position, _yaw)

## flat/desktop: the hint block's rect in a window of `vp` px (bottom-centre, ≤ FLAT_W_FRAC wide) for a block `h` px tall
static func flat_rect(vp: Vector2, h: float) -> Rect2:
	var w := vp.x * FLAT_W_FRAC
	return Rect2(Vector2((vp.x - w) * 0.5, vp.y * (1.0 - FLAT_BOTTOM_FRAC) - h), Vector2(w, h))

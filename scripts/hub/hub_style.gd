class_name HubStyle
## THE HUB'S STYLE SHEET (hubglass-1128, hub research §5 step 7; Zeke answer 8: dark space + frosted glass).
## One place for colour, type, spacing and motion. Launcher and VR hub screens read only from here.
## Shape rule: glass panels are rounded RADIUS; every button is a full pill.

# Colour = the 11-26 mockups (hub9d_look/scripts/hub_glass.py): cold ink, off-white text, ice-blue accent, light primary pill.
# No pure black or white.
const INK := Color("04060f")
const TEXT := Color("ecf0f8")
const MUTED := Color("a0b0cc")
const DIM := Color("a0acc4")           # inactive tabs
const ACCENT := Color("96cdff")        # progress bar, focus ring
const PILL := Color("e8eefa")          # the primary pill (Play)
const PILL_INK := Color("0a0e1a")      # text on it
const DISC := Color("0e1220")          # the ↗ disc inside it
const ONLINE := Color("78e6b4")
const TAGS := {"NEW": Color("8cc8ff"), "FIX": Color("96e6be"), "FEEL": Color("ffc896"), "PERF": Color("d2aaff")}
const GLASS_TINT := Color(0.07, 0.09, 0.17, 0.42)   # smoky ink glass (the mockups read dark; light frost washed out text over the galaxy core)
const HAIRLINE := Color(1, 1, 1, 0.18)
const SHADOW := Color(0.016, 0.024, 0.07, 0.5)   # tinted, never black

# Spacing (px at 1080p): 4-step scale.
const S1 := 8
const S2 := 16
const S3 := 24
const S4 := 40
const S5 := 64
const RADIUS := 28

# Type (px at 1080p): Unbounded titles, Space Grotesk text, IBM Plex Mono Light meta (mockup sizes).
const SIZE_SMALL := 16
const SIZE_BODY := 24
const SIZE_HEADING := 34
const SIZE_TITLE := 64

# Motion: one signature curve, three durations (research §2.4).
const FAST := 0.18      # hover, press
const BASE := 0.35      # panel state changes
const SLOW := 0.6       # entrances
const STAGGER := 0.07   # between siblings entering
const RISE := 16.0      # px an entrance travels
const BEZIER := Vector4(0.32, 0.72, 0.0, 1.0)

const GROTESK := preload("res://ui/hub/fonts/space_grotesk.ttf")
const UNBOUNDED := preload("res://ui/hub/fonts/unbounded.ttf")
const MONO := preload("res://ui/hub/fonts/plex_mono_light.ttf")

## cubic-bezier(BEZIER) at progress x in 0..1 (Newton on x(t), the CSS timing-function definition).
static func curve(x: float) -> float:
	var t := x
	for i in 6:
		var dx := _bez(t, BEZIER.x, BEZIER.z) - x
		var d := _bez_d(t, BEZIER.x, BEZIER.z)
		if absf(dx) < 1e-5 or absf(d) < 1e-6: break
		t = clampf(t - dx / d, 0.0, 1.0)
	return _bez(t, BEZIER.y, BEZIER.w)

static func _bez(t: float, a: float, b: float) -> float:
	return ((1.0 - 3.0 * b + 3.0 * a) * t + (3.0 * b - 6.0 * a)) * t * t + 3.0 * a * t

static func _bez_d(t: float, a: float, b: float) -> float:
	return (3.0 - 9.0 * b + 9.0 * a) * t * t + (6.0 * b - 12.0 * a) * t + 3.0 * a

## Tween a property with the signature curve.
static func tween(tw: Tween, obj: Object, prop: NodePath, to: Variant, dur := BASE) -> PropertyTweener:
	return tw.tween_property(obj, prop, to, dur).set_custom_interpolator(HubStyle.curve)

static func font(weight: int, spacing := 0, base: Font = GROTESK) -> FontVariation:
	var f := FontVariation.new()
	f.base_font = base
	if base != MONO: f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	f.spacing_glyph = spacing
	return f

static func _box(bg: Color, border := Color.TRANSPARENT, pad_x := S3, pad_y := 12) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.set_corner_radius_all(999)
	b.border_color = border
	b.set_border_width_all(1 if border.a > 0 else 0)
	b.content_margin_left = pad_x; b.content_margin_right = pad_x
	b.content_margin_top = pad_y; b.content_margin_bottom = pad_y
	b.anti_aliasing_size = 1.0
	return b

## The hub Theme. Variations: TitleLabel, HeadingLabel, MutedLabel, MonoLabel, AccentButton (the ONE light primary pill per
## screen), TabButton (flat top-bar tab), GlassPanel (a PanelContainer).
static func theme() -> Theme:
	var th := Theme.new()
	th.default_font = font(400)
	th.default_font_size = SIZE_BODY
	th.set_color("font_color", "Label", TEXT)
	for v in [["TitleLabel", 650, SIZE_TITLE, TEXT, UNBOUNDED], ["HeadingLabel", 600, SIZE_HEADING, TEXT, UNBOUNDED],
			["MutedLabel", 400, SIZE_BODY, MUTED, GROTESK], ["MonoLabel", 300, SIZE_SMALL + 2, MUTED, MONO]]:
		th.set_type_variation(v[0], "Label")
		th.set_font("font", v[0], font(v[1], 0, v[4]))
		th.set_font_size("font_size", v[0], v[2])
		th.set_color("font_color", v[0], v[3])
	var focus := _box(Color.TRANSPARENT, ACCENT)
	focus.expand_margin_left = 3; focus.expand_margin_right = 3; focus.expand_margin_top = 3; focus.expand_margin_bottom = 3
	th.set_font("font", "Button", font(500))
	th.set_font_size("font_size", "Button", 20)
	th.set_stylebox("normal", "Button", _box(Color(1, 1, 1, 0.07), HAIRLINE, 28, 16))
	th.set_stylebox("hover", "Button", _box(Color(1, 1, 1, 0.12), Color(1, 1, 1, 0.26), 28, 16))
	th.set_stylebox("pressed", "Button", _box(Color(1, 1, 1, 0.04), HAIRLINE, 28, 16))
	th.set_stylebox("focus", "Button", focus)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		th.set_color(c, "Button", TEXT)
	th.set_type_variation("AccentButton", "Button")
	th.set_font("font", "AccentButton", font(600))
	th.set_font_size("font_size", "AccentButton", 30)
	for st in [["normal", PILL], ["hover", PILL.lightened(0.5)], ["pressed", PILL.darkened(0.06)]]:
		th.set_stylebox(st[0], "AccentButton", _box(st[1], Color.TRANSPARENT, 40, 20))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		th.set_color(c, "AccentButton", PILL_INK)
	th.set_type_variation("TabButton", "Button")
	var flat := StyleBoxEmpty.new()
	flat.content_margin_left = 20; flat.content_margin_right = 20
	for st in ["normal", "hover", "pressed", "focus"]: th.set_stylebox(st, "TabButton", flat)
	th.set_font_size("font_size", "TabButton", 19)
	th.set_color("font_color", "TabButton", DIM)
	th.set_color("font_hover_color", "TabButton", TEXT)
	th.set_color("font_pressed_color", "TabButton", TEXT)
	th.set_color("font_focus_color", "TabButton", DIM)
	th.set_type_variation("GlassPanel", "PanelContainer")
	var pad := StyleBoxEmpty.new()
	pad.content_margin_left = S4; pad.content_margin_right = S4; pad.content_margin_top = S4; pad.content_margin_bottom = S4
	th.set_stylebox("panel", "GlassPanel", pad)
	th.set_constant("separation", "VBoxContainer", S2)
	th.set_constant("separation", "HBoxContainer", S2)
	return th

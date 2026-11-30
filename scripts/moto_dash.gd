class_name MotoDash
extends Node3D
## THE HOLOGRAPHIC MOTORCYCLE DASH (dash9-1125, list: DK-9B dash — Zeke 11-24: "newer Kawasaki dashboards … but like hologram",
## "a holographic analog look and a holographic electronic look"; the moped "a real little dash, RPM colour blue → orange → red,
## automatic = no gear"). Design: profiles/vr_temple/specs/moto_dash_design_2026-11-24.md §2 (+ state/helpers/blmods_dash_research.md).
## It replaces moto9's ONE cyan Label3D ("NNN MPH G / NNNNN RPM") that sat SUNK in the Cyber Bike's cowling (y 0.767 under a 0.80 top).
##
## THREE STYLES, one component, driven by the bike's live values (feed(): mph, rpm, gear; setup(): redline, shift_rpm, idle):
##   "digital" (§2B, Kawasaki TFT pattern + TRON line work): a CURVED SEGMENTED REV BAR across the top (40 parallelogram segments,
##             each facing the eye on a 0.6 m radius; white/scheme colour → ORANGE from 70 % of the redline → RED from 90 %, stepping,
##             τ 50 ms so a steady throttle doesn't flicker), the WHOLE BAR FLASHES at 4 Hz above shift_rpm (ZX-4RR), GEAR digit
##             top-left, big SPEED centre, a ×1000 tick scale under the bar.
##   "analog"  (§2A, after the H2's analogue tach): a 270° REV RING (0 at 7 o'clock, clockwise), majors every 1000 rpm with
##             numerals (every 2000 on a redline > 10 000), a red band from redline − 10 %, a white-hot NEEDLE on a damped spring
##             (ζ 0.7, ω 25 rad/s ⇒ a slight overshoot), digital speed INSIDE the ring, gear at the ring's lower-right gap; the
##             needle + red band PULSE at 4 Hz above shift_rpm; at ignition the ticks fade in (0.4 s) and the needle SWEEPS to the
##             top and back (0.8 s).
##   "cvt"     (§2C, the moped): one big speed number + MPH + a thin rev band whose COLOUR is the rpm: blue (idle) → orange (the
##             CVT holding ~5–7.5k) → red (≥ 7.6k), blended with a 0.3 s lag. NO gear, NO shift light (automatic).
##
## HOW IT IS DRAWN (cheap — vrgame-performance §4): the dark GLASS plate (one quad, see-through) + ONE MultiMesh of emissive
## strokes (bar segments, ring ticks, the needle, the frame and every digit/letter as a stroke font) ⇒ 2 draw calls per dash, no
## shadows, no textures, one shared shader. Strokes are written only when what they show CHANGES (a digit, the lit count, the
## flash phase, the needle angle) — no per-frame allocations. Parked (nobody riding) = powered off = hidden = 0 draws; a
## visibility range hides it past VIS_END for watchers. Depth: glass, bar/ring, digits on 3 layers 4–8 mm apart (stereo depth).
## No Label3D at all ⇒ nothing for the TextBoard rule to box; every glyph is printed INSIDE the glass (moto_dash_unit DG8 = the
## same "words sit on their screen" rule, per stroke).
##
## THE STRATA LOOK (strata-1125, the DEFAULT — Zeke 11-25 picked dashref's direction A "layered depth hologram": "STRATA needs
## some work — the 3/4 view makes it apparent: numbers off the dashboard. I like the different colors."): chamfered glass PANES on
## three depth layers (back plate Z_BACK, the rev pane Z_MID, the readout tiles Z_FRONT — 24 mm of real stereo depth + parallax),
## and EVERY stroke is printed ON its own pane (coplanar, LIFT = 0), never floated in front of it: dashref's mockup floated the
## speed digits 34 mm proud of their tile, so off-axis they hung off the glass. The rider's VIEW never leans (moto.gd COMFORT) ⇒ at
## a 45° lean the eye is ~70° off the dash's face, and only coplanar print stays on its pane there. Panes are inset so the layers
## frame each other (back plate largest). moto_dash_unit DG13 projects every stroke + its pane from a grid of eye positions (head
## yaw ±25°, pitch ±15°, both eyes, lean ±45°); DG14 checks the framing from the seated range. Per-bike colours stay (STYLE).
## Fallback: LUMEN_DASH_LOOK=flat ⇒ dash9's flat panel (the code path below, kept as a setting).
##
## WHERE: a child of the bike's drawn look (leans with it), above the bars at the per-model MODELS[kind].dash point, turned to face
## the rider's seated eye (Moto.head_point) — measured per model so it clears the cowling (moto_dash_unit DG6: no model triangle
## between the eye and the dash) and reads (DG7: speed numerals ≥ 2° tall at 0.45–0.85 m, facing within 25°).

const VIS_END := 30.0               ## m: past this a watcher doesn't draw the dash
const N_SEG := 40                   ## digital rev-bar segments (§2B)
const ORANGE_AT := 0.70             ## of the redline (§2B, Ninja 650 pattern)
const RED_AT := 0.90
const FLASH_HZ := 4.0               ## shift cue (§2A/§2B; a small centred area ⇒ flash-safe under WCAG 2.3.1's area rule)
const BAR_TAU := 0.05               ## s, rev-bar smoothing (§2B)
const NEEDLE_W := 25.0              ## rad/s needle spring (§2A)
const NEEDLE_Z := 0.7               ## damping ratio ⇒ ~5 % overshoot
const SWEEP_S := 0.8                ## ignition needle sweep
const FADE_S := 0.4                 ## ignition fade-in
const BAND_TAU := 0.3               ## s, moped band colour lag (§2C)
const DIM_AFTER := 20.0             ## s idle + stopped ⇒ dim to DIM_K (§2A "show only what's needed")
const DIM_K := 0.4
const SWEEP_DEG := 270.0
const ARC0 := deg_to_rad(225.0)     ## 0 rpm at 7 o'clock (angle from +X, CCW); the scale runs clockwise
## (motoint-1125, Iris on the dash9 sheet: the needle crossed the speed digits near redline) the analog needle is an OUTER pointer:
## it starts at NEEDLE_R0 (outside the centred speed digits' box, moto_dash_unit DG12) and ends just inside the ring
const RING_R := 0.068               ## m (× k) the analog ring radius
const NEEDLE_R0 := 0.038            ## m (× k) the needle's inner end
const NEEDLE_R1 := 0.064            ## m (× k) the needle's tip
## the moped band (§2C, Zeke): blue at idle, orange while the CVT holds, red near the 8,000 redline
const BLUE := Color(0.25, 0.55, 1.0)
const ORANGE := Color(1.0, 0.55, 0.1)
const RED := Color(1.0, 0.15, 0.1)
const MOPED_BLUE_END := 3000.0
const MOPED_ORANGE_AT := 5000.0
const MOPED_RED_AT := 7600.0

## per bike type: style + colour scheme (lines = the scheme's line colour; low = the rev bar's < 70 % colour)
const STYLE := {
	"street":  {"style": "digital", "lines": Color(0.35, 0.95, 1.0), "low": Color(0.85, 0.97, 1.0)},    # Cyber Bike: cyan TRON
	"sport":   {"style": "digital", "lines": Color(0.85, 0.4, 1.0), "low": Color(0.95, 0.88, 1.0)},     # Neon Shadow Rider: neon violet
	"cruiser": {"style": "analog", "lines": Color(1.0, 0.68, 0.25), "low": Color(1.0, 0.9, 0.75)},     # Ionstorm (orange paint): amber
	"moped":   {"style": "cvt", "lines": Color(0.9, 0.95, 1.0), "low": Color(0.9, 0.95, 1.0)},
	# (skbikes9b-1125) Project MX: STRATA in its OWN colour — the ice-cyan of its headlight / light strips is the Cyber Bike's, so
	# its dash takes the model's other accent, the red of its tail + side lenses (vidro.001), as a hot crimson-pink line colour
	"projmx":  {"style": "digital", "lines": Color(1.0, 0.3, 0.45), "low": Color(1.0, 0.88, 0.9)},
	# Moto Cyberpunk: WRAP (a faceted visor + a floating speed tile) — it fits the small screen between its bars; gold like its rims
	"cyberpunk": {"style": "digital", "lines": Color(1.0, 0.78, 0.25), "low": Color(1.0, 0.95, 0.8)},
	# (bikes9cimp) colours from each model's own lights: CheetaX's cyan rim strips, the Gorilla's orange-red lamps, the chopper's red rims
	"cheetax": {"style": "digital", "lines": Color(0.3, 0.9, 1.0), "low": Color(0.85, 0.97, 1.0)},
	"gorilla": {"style": "digital", "lines": Color(1.0, 0.4, 0.15), "low": Color(1.0, 0.88, 0.8)},
	"alet":    {"style": "digital", "lines": Color(0.35, 0.6, 1.0), "low": Color(0.85, 0.92, 1.0)},   # Alet: police blue
	"cozydino": {"style": "digital", "lines": Color(1.0, 0.85, 0.2), "low": Color(1.0, 0.95, 0.8)},   # its yellow duct trim
	"rocket":  {"style": "digital", "lines": Color(0.95, 0.95, 1.0), "low": Color(0.85, 0.9, 1.0)},
	"madracer": {"style": "digital", "lines": Color(1.0, 0.45, 0.2), "low": Color(1.0, 0.85, 0.75)},  # rust orange
	"semyon":  {"style": "analog", "lines": Color(1.0, 0.25, 0.25), "low": Color(1.0, 0.85, 0.85)},
}

var style := "digital"
## (strata-1125) the LOOK, per bike model (moto.gd MODELS[kind].look; Zeke 11-25: "we can use them too on bikes"): "strata"
## (default, layered glass), "wrap" (a faceted wraparound visor + a floating speed tile), "ghost" (a projected HUD on one soft
## backdrop, placed 1.1 m out by moto.gd), or "flat" (dash9's single panel, the fallback). wrap/ghost are digital-only and have no
## altitude layout yet ⇒ an analog/CVT or a flying dash asked for them builds strata. Env LUMEN_DASH_LOOK overrides (debug/fallback).
const LOOKS := ["strata", "wrap", "ghost", "flat"]
var look := "strata"
const Z_BACK := -0.018              ## m (× k) the back plate's depth (the dash origin = 0; +Z toward the rider)
const Z_MID := -0.006               ## the rev pane / ring face / altitude pane
const Z_FRONT := 0.006              ## the speed + gear tiles
const LIFT := 0.0                   ## strokes sit ON their pane (coplanar print: no parallax off the glass at any angle — DG13; panes
                                    ## write no depth + strokes draw after them, so nothing fights)
## panes: {name, pts: PackedVector2Array (dash-local xy, clockwise), z, layer 0 back / 1 mid / 2 front, cin, cout}
var _panes: Array = []
var _cur_pane := -1                 ## strokes made now belong to this pane (−1 = flat glass)
var _pane_of := PackedInt32Array()  ## each stroke's pane
var _skew := 0.0                    ## italic slant of the 7-seg glyphs (x += y·skew) — strata leans its numerals
var _wt := 1.0                      ## glyph stroke weight factor (strata draws thinner, sharper digits)
var _speed_h := 0.0                 ## the speed digits' cell height (m, × k)
var _nr0 := NEEDLE_R0 * 1.0         ## the analog needle's inner end (m, × k; set in the layout)
var _alt_pad := 0.0                 ## extra top inset of the altitude block (strata: clears its pane's top edge)
var lines := Color(0.35, 0.95, 1.0)
var low := Color(0.85, 0.97, 1.0)
var redline := 10000.0
var shift_rpm := 9200.0
var idle_rpm := 1200.0
var scale_max := 10000.0            ## analog: the ring's top (redline rounded up + 1000)
var size := Vector2(0.22, 0.09)     ## the glass, m (× k)
var k := 1.0
## live values (feed())
var mph := 0.0
var rpm := 0.0
var gear := 1
var powered := false
## (tests / probes) the summary the old Label3D showed — xr_probe "dash", moto_test D3 still read `.text`
var text := ""

# (§2D) the altitude block — only when can_fly (inbox 11-25: "keep the wheeled dashes uncluttered")
const ALT_W := 0.076                ## m (× k) added on the right of the panel (motoint-1125: 68 → 76 mm, the "78" box was cramped)
const ALT_WIN := 20.0               ## m above/below the current altitude shown on the tape
const ALT_STEP := 5.0               ## m between tape ticks (majors every 10)
const VS_UP := 3.0                  ## m/s climb-rate arrow cap (PX4: 3 up)
const VS_DN := 2.0                  ## m/s descent cap (spec §2D)
const HOLD_GREEN := Color(0.3, 1.0, 0.45)
var can_fly := false
var sky_lanes: Array = []
var alt := 0.0                      ## m (feed_alt)
var vs := 0.0                       ## m/s, + up
var holding := false                ## altitude hold engaged (Zeke 11-24 17:38: a button holds the CURRENT altitude)
var alt_target := 0.0
var _ox := 0.0                      ## x shift of the base layout when the block is on
var _alt_hh := 0.0                  ## tape half-height
var _alt_tx := 0.0                  ## tape x
var _alt_ticks := -1                ## first tick slot
var _alt_nt := 0
var _alt_lanes := -1                ## first lane slot (tick + 7-seg digit = 8 strokes each)
var _alt_digits: Array = []         ## current altitude 7-seg slots
var _alt_bug := -1                  ## target chevron (2 strokes)
var _alt_box := -1                  ## the box round the current altitude (4 strokes; live like the rest of the block, lit in _alt_step)
var _alt_vs := -1                   ## climb arrow (3 strokes)
var _alt_word := -1                 ## "ALT" (status)
var _alt_word_n := 0
var _alt0 := -1                     ## first alt stroke (everything after is live)
var _shown_alt := -1
var _lane_seg_y: Array = []
var _bug_y: Array = [0.0, 0.0]

var glass: MeshInstance3D
var mmi: MultiMeshInstance3D
var mm: MultiMesh
var _gm: StandardMaterial3D

# stroke bookkeeping (indices into the MultiMesh)
var _base: PackedColorArray = PackedColorArray()    ## each stroke's own lit colour
var _n := 0
var _bar0 := -1                     ## first bar segment / band segment
var _nbar := 0
var _ring0 := -1                    ## analog: ticks
var _nring := 0
var _red0 := -1                     ## analog: red band ticks (inside the ring list)
var _needle := -1
var _speed_slots: Array = []        ## [first index of a 7-seg digit]…
var _gear_slot := -1                ## 7-seg slot for the gear (+ the N strokes)
var _gear_n0 := -1
var _xf: Array = []                 ## stroke transforms (for re-show after hide)

# state that decides what's drawn (redraw only on change)
var _shown_speed := -1
var _shown_gear := -99
var _shown_lit := -1
var _shown_flash := -1
var _shown_k := -1.0
var _bar := 0.0                     ## smoothed rpm fraction (digital)
var _band := Color(0.25, 0.55, 1.0) ## moped band colour (lagged)
var _shown_band := Color(0, 0, 0, 0)
var _nd_a := 0.0                    ## analog needle angle state (fraction of the scale), velocity
var _nd_v := 0.0
var _shown_nd := -1.0
var _text_key := -1
var _t := 0.0                       ## seconds since power-on
var _idle_t := 0.0
var flash_on := false               ## (tests) the shift cue is lit this instant
var flashing := false               ## (tests) above shift_rpm

# ------------------------------------------------------------------ pure rules (unit-tested)
## the digital bar's zone for a segment at fraction f of the redline: 0 = low colour, 1 = orange, 2 = red
static func zone(f: float) -> int:
	if f >= RED_AT: return 2
	if f >= ORANGE_AT: return 1
	return 0

## the moped's band colour at `r` rpm (before the 0.3 s lag)
static func band_color(r: float) -> Color:
	if r >= MOPED_RED_AT: return RED
	if r >= MOPED_ORANGE_AT: return ORANGE
	if r <= MOPED_BLUE_END: return BLUE
	return BLUE.lerp(ORANGE, (r - MOPED_BLUE_END) / (MOPED_ORANGE_AT - MOPED_BLUE_END))

## how many of n bar segments are lit at fraction f (stepping, never sliding)
static func lit_count(f: float, n: int) -> int:
	return clampi(int(floor(clampf(f, 0.0, 1.0) * n + 0.5)), 0, n)

# ------------------------------------------------------------------ build
## fly = the bike can fly ⇒ the §2D ALTITUDE BLOCK on the right (Zeke 11-25 via Iris: "the FLYING bikes' dash needs space for
## ALTITUDE too"); lanes = the sky-lane altitudes (m) for the labelled lane ticks. Wheeled bikes: fly false ⇒ no block, no extra strokes.
func setup(kind: String, spec: Dictionary, scale_k := 1.0, fly := false, lanes: Array = [], look_arg := "") -> void:
	can_fly = fly; sky_lanes = lanes.duplicate()
	var s: Dictionary = STYLE.get(kind, STYLE.street)
	style = s.style; lines = s.lines; low = s.low; k = scale_k
	var env := OS.get_environment("LUMEN_DASH_LOOK")
	if env in LOOKS: look_arg = env
	look = look_arg if look_arg in LOOKS else "strata"
	if look in ["wrap", "ghost"] and (style != "digital" or fly): look = "strata"
	redline = float(spec.get("redline", 10000.0)); idle_rpm = float(spec.get("idle", 1000.0))
	shift_rpm = float(spec.get("shift_rpm", redline * 0.92))           # §2B default: redline − 8 % (= MotoSim's auto-shift point)
	scale_max = ceilf(redline / 1000.0) * 1000.0 + 1000.0
	name = "Dash"
	size = {"digital": Vector2(0.22, 0.09), "analog": Vector2(0.20, 0.165), "cvt": Vector2(0.15, 0.07)}[style] * k
	if look == "strata": size = {"digital": Vector2(0.24, 0.116), "analog": Vector2(0.196, 0.188), "cvt": Vector2(0.16, 0.088)}[style] * k
	elif look == "wrap": size = Vector2(2.0 * W_R * sin(W_TH), 0.085) * k
	elif look == "ghost": size = Vector2(0.43, 0.216) * k
	_build()
	power(false)

func _build() -> void:
	if look != "flat":
		_build_strata(); return
	_nr0 = NEEDLE_R0 * k
	glass = MeshInstance3D.new(); glass.name = "Glass"
	var q := QuadMesh.new(); glass.mesh = q                     # (size set below, AFTER the altitude block widens the panel)
	_gm = StandardMaterial3D.new(); _gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; _gm.albedo_color = Color(0.01, 0.015, 0.025, 0.78)   # §2A: dark backing (day variant)
	_gm.cull_mode = BaseMaterial3D.CULL_BACK; _gm.disable_receive_shadows = true; _gm.render_priority = 1
	glass.material_override = _gm
	glass.position = Vector3(0, 0, -0.006 * k)                     # the back layer
	_flat(glass); add_child(glass)
	mm = MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
	var strokes: Array = []                                      # [Transform3D, Color]
	_layout(strokes)
	if can_fly: _alt_block(strokes)
	_frame(strokes, lines)
	# (motoint-1125) the glass is sized from the FINAL panel: it used to be set before _alt_block grew `size`, so the altitude
	# strip floated over the bike with no dark backing (dash9 sheet) — moto_dash_unit DG12b checks the quad = size
	q.size = size
	mm.mesh = _unit_quad()
	mm.instance_count = strokes.size()
	_base.resize(strokes.size()); _drawn.resize(strokes.size()); _n = strokes.size()
	for i in strokes.size():
		mm.set_instance_transform(i, strokes[i][0]); _xf.append(strokes[i][0])
		_base[i] = strokes[i][1]; _col(i, Color(0, 0, 0, 0))
	if can_fly:
		_lane_seg_y.clear()
		for i in mini(sky_lanes.size(), 3):
			for sg in 7: _lane_seg_y.append((_xf[_alt_lanes + i * 8 + 1 + sg] as Transform3D).origin.y)
		_bug_y = [(_xf[_alt_bug] as Transform3D).origin.y, (_xf[_alt_bug + 1] as Transform3D).origin.y]
	mmi = MultiMeshInstance3D.new(); mmi.name = "Strokes"; mmi.multimesh = mm
	mmi.material_override = line_material()
	mm.custom_aabb = AABB(Vector3(-size.x, -size.y, -0.02 * k), Vector3(size.x * 2.0, size.y * 2.0, 0.06 * k))
	_flat(mmi); add_child(mmi)

func _flat(g: GeometryInstance3D) -> void:
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	g.visibility_range_end = VIS_END

static var _quad: QuadMesh
static func _unit_quad() -> QuadMesh:
	if _quad == null: _quad = QuadMesh.new(); _quad.size = Vector2(1, 1)
	return _quad

static var _lm: ShaderMaterial
## ONE material for every dash's strokes: unshaded additive light × the stroke's colour (its alpha = brightness), single-sided,
## no depth write, faint object-space scan lines (both eyes see the same line — holo_fx's rule), no fog (a gauge never hazes out)
static func line_material() -> ShaderMaterial:
	if _lm != null: return _lm
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
varying float h;
void vertex() { h = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y; }
void fragment() {
	float scan = 0.9 + 0.1 * sin(h * 1400.0);
	ALBEDO = COLOR.rgb * COLOR.a * 1.6 * scan;
}
"""
	_lm = ShaderMaterial.new(); _lm.shader = sh; _lm.render_priority = 3
	return _lm

# ------------------------------------------------------------------ strokes
## a stroke from a to b (dash-local x/y), width w, depth layer z, colour c
func _seg(out: Array, a: Vector2, b: Vector2, w: float, z: float, c: Color) -> int:
	var d := b - a; var L := d.length()
	var ang := atan2(d.y, d.x)
	var bs := Basis(Vector3(0, 0, 1), ang) * Basis.from_scale(Vector3(maxf(L, 1e-4), w, 1.0))
	var m := (a + b) * 0.5
	return _push(out, Transform3D(bs, Vector3(m.x, m.y, z)), c)

## append a stroke; on a pane its x/y are pane-local and it is laid ON the pane's plane (+ LIFT) whatever depth the caller asked,
## and tagged with the pane
func _push(out: Array, xf: Transform3D, c: Color) -> int:
	if _cur_pane >= 0:
		xf.origin.z = LIFT * k
		xf = (_panes[_cur_pane].xf as Transform3D) * xf
	out.append([xf, c]); _pane_of.append(_cur_pane)
	return out.size() - 1

## 7-segment cell: [a, b, c, d, e, f, g] as unit-cell lines (x 0..0.6, y 0..1)
const SEV := [[Vector2(0, 1), Vector2(0.6, 1)], [Vector2(0.6, 1), Vector2(0.6, 0.5)], [Vector2(0.6, 0.5), Vector2(0.6, 0)],
	[Vector2(0, 0), Vector2(0.6, 0)], [Vector2(0, 0), Vector2(0, 0.5)], [Vector2(0, 0.5), Vector2(0, 1)], [Vector2(0, 0.5), Vector2(0.6, 0.5)]]
const DIGITS := [0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F]     ## bit i = segment i (a..g)
const LETTERS := {
	"M": [[Vector2(0, 0), Vector2(0, 1)], [Vector2(0, 1), Vector2(0.3, 0.55)], [Vector2(0.3, 0.55), Vector2(0.6, 1)], [Vector2(0.6, 1), Vector2(0.6, 0)]],
	"P": [[Vector2(0, 0), Vector2(0, 1)], [Vector2(0, 1), Vector2(0.6, 1)], [Vector2(0.6, 1), Vector2(0.6, 0.5)], [Vector2(0.6, 0.5), Vector2(0, 0.5)]],
	"H": [[Vector2(0, 0), Vector2(0, 1)], [Vector2(0.6, 0), Vector2(0.6, 1)], [Vector2(0, 0.5), Vector2(0.6, 0.5)]],
	"N": [[Vector2(0, 0), Vector2(0, 1)], [Vector2(0, 1), Vector2(0.6, 0)], [Vector2(0.6, 0), Vector2(0.6, 1)]],
	"A": [[Vector2(0, 0), Vector2(0.3, 1)], [Vector2(0.3, 1), Vector2(0.6, 0)], [Vector2(0.12, 0.4), Vector2(0.48, 0.4)]],
	"L": [[Vector2(0, 1), Vector2(0, 0)], [Vector2(0, 0), Vector2(0.6, 0)]],
	"T": [[Vector2(0, 1), Vector2(0.6, 1)], [Vector2(0.3, 1), Vector2(0.3, 0)]],
	"R": [[Vector2(0, 0), Vector2(0, 1)], [Vector2(0, 1), Vector2(0.6, 1)], [Vector2(0.6, 1), Vector2(0.6, 0.5)], [Vector2(0.6, 0.5), Vector2(0, 0.5)], [Vector2(0.2, 0.5), Vector2(0.6, 0)]],
}

## a 7-seg digit slot at `o` (bottom-left), cell height `hgt` ⇒ index of its first stroke (7 strokes)
func _digit_slot(out: Array, o: Vector2, hgt: float, z: float, c: Color) -> int:
	var w := maxf(hgt * 0.09 * _wt, 0.002 if _wt >= 1.0 else 0.0012)
	var gap := w * 0.7
	var first := out.size()
	for s in SEV:
		var a: Vector2 = s[0]; var b: Vector2 = s[1]
		var d: Vector2 = (b - a).normalized() * gap
		var pa := a * hgt + d; var pb := b * hgt - d
		pa.x += pa.y * _skew; pb.x += pb.y * _skew
		_seg(out, o + pa, o + pb, w, z, c)
	return first

## fixed letters (a word), cell height hgt; returns [first, count]
func _word(out: Array, o: Vector2, hgt: float, wd: String, z: float, c: Color) -> Array:
	var first := out.size()
	var w := maxf(hgt * 0.1 * _wt, 0.0015 if _wt >= 1.0 else 0.0009)
	for i in wd.length():
		for s in LETTERS[wd[i]]:
			var pa: Vector2 = (s[0] as Vector2) * hgt; var pb: Vector2 = (s[1] as Vector2) * hgt
			pa.x += pa.y * _skew; pb.x += pb.y * _skew
			_seg(out, o + Vector2(i * 0.85 * hgt, 0) + pa, o + Vector2(i * 0.85 * hgt, 0) + pb, w, z, c)
	return [first, out.size() - first]

func _frame(out: Array, c: Color) -> void:
	var hx := size.x * 0.5 - 0.002 * k; var hy := size.y * 0.5 - 0.002 * k; var w := 0.0012 * k; var z := -0.004 * k
	var cc := Color(c.r, c.g, c.b, 0.45)
	_seg(out, Vector2(-hx, hy), Vector2(hx, hy), w, z, cc); _seg(out, Vector2(-hx, -hy), Vector2(hx, -hy), w, z, cc)
	_seg(out, Vector2(-hx, -hy), Vector2(-hx, hy), w, z, cc); _seg(out, Vector2(hx, -hy), Vector2(hx, hy), w, z, cc)

func _layout(out: Array) -> void:
	var zd := 0.004 * k                                          # digits: the front layer
	match style:
		"digital":
			# the curved segmented bar across the top (§2B): x −0.1…+0.1, rising from 8 to 15 mm, parallelograms with a 1 mm gap
			var x0 := -size.x * 0.5 + 0.01 * k; var x1 := size.x * 0.5 - 0.01 * k
			var pitch := (x1 - x0) / N_SEG; var yb := size.y * 0.5 - 0.027 * k
			_bar0 = out.size(); _nbar = N_SEG
			for i in N_SEG:
				var f := (i + 0.5) / N_SEG
				var hgt := lerpf(0.008, 0.016, f) * k
				var cx := x0 + pitch * (i + 0.5)
				var zc := (0.6 * k) - sqrt(maxf((0.6 * k) * (0.6 * k) - cx * cx, 0.0))     # bowed toward the rider (R 0.6 m)
				var c: Color = [low, ORANGE, RED][zone(f)]
				var bs := Basis(Vector3.UP, -asin(clampf(cx / (0.6 * k), -1.0, 1.0))) * Basis(Vector3(1, 0, 0) * (pitch - 0.001 * k), Vector3(0.25 * hgt, hgt, 0), Vector3(0, 0, 1))
				_push(out, Transform3D(bs, Vector3(cx, yb + hgt * 0.5, zc)), c)
			# the ×1000 scale ticks under the bar
			var t := 0.0
			while t <= redline + 1.0:
				var tx := x0 + (x1 - x0) * (t / redline)
				_seg(out, Vector2(tx, yb - 0.004 * k), Vector2(tx, yb - 0.0015 * k), 0.0012 * k, 0.0, Color(lines.r, lines.g, lines.b, 0.6))
				t += 2000.0 if redline > 10000.0 else 1000.0
			# gear digit top-left (~32 mm), speed centre (30 mm, 3 digits), MPH beside it
			var gh := 0.034 * k
			_gear_slot = _digit_slot(out, Vector2(-size.x * 0.5 + 0.012 * k, -size.y * 0.5 + 0.012 * k), gh, zd, lines)
			_gear_n0 = _word(out, Vector2(-size.x * 0.5 + 0.012 * k, -size.y * 0.5 + 0.012 * k), gh, "N", zd, lines)[0]
			var sh := 0.032 * k; _speed_h = sh
			for i in 3: _speed_slots.append(_digit_slot(out, Vector2(-0.038 * k + i * sh * 0.85, -size.y * 0.5 + 0.012 * k), sh, zd, Color(1, 1, 1)))
			_word(out, Vector2(0.050 * k, -size.y * 0.5 + 0.012 * k), 0.010 * k, "MPH", zd, lines)
		"analog":
			var c0 := Vector2(0, 0.004 * k); var R := RING_R * k
			_ring0 = out.size()
			var step := 500.0
			var r := 0.0
			var red_from := redline * 0.9
			while r <= scale_max + 1.0:
				var a := _ang(r / scale_max)
				var major := fmod(r, 1000.0) < 1.0
				var dir := Vector2(cos(a), sin(a))
				var in_r := R - (0.011 if major else 0.006) * k
				var c := lines if r < red_from else RED
				_seg(out, c0 + dir * in_r, c0 + dir * R, (0.0022 if major else 0.0014) * k, 0.0, c)
				r += step
			_nring = out.size() - _ring0
			# the red band: a thick arc from redline − 10 % to the top (§2A), as short chords
			_red0 = out.size()
			var nb := 10
			for i in nb:
				var fa := (red_from + (scale_max - red_from) * i / nb) / scale_max
				var fb := (red_from + (scale_max - red_from) * (i + 1) / nb) / scale_max
				_seg(out, c0 + Vector2(cos(_ang(fa)), sin(_ang(fa))) * (R + 0.003 * k), c0 + Vector2(cos(_ang(fb)), sin(_ang(fb))) * (R + 0.003 * k), 0.004 * k, 0.0, Color(1.0, 0.3, 0.1))
			# numerals at the majors (×1000; every 2000 on a high-revving bike)
			var every := 2000.0 if redline > 10000.0 else 1000.0
			r = 0.0
			var nh := 0.010 * k
			while r <= scale_max + 1.0:
				var a2 := _ang(r / scale_max)
				var p := c0 + Vector2(cos(a2), sin(a2)) * (R - 0.022 * k)
				var v := int(r / 1000.0)
				var digits := str(v)
				for di in digits.length():
					var o := p + Vector2((di - digits.length() * 0.5) * nh * 0.85 + 0.0 * nh, -nh * 0.5)
					var s0 := _digit_slot(out, o, nh, zd * 0.5, Color(lines.r, lines.g, lines.b, 0.85))
					_set_digit_base(out, s0, int(digits[di]))
				r += every
			# the needle (its transform is set live), speed inside the ring, gear at the lower-right gap, MPH under the speed
			_needle = _seg(out, c0 + Vector2(_nr0, 0), c0 + Vector2(NEEDLE_R1 * k, 0), 0.0028 * k, zd, Color(1.0, 0.97, 0.9))
			var sh := 0.024 * k; _speed_h = sh
			# 3 digits CENTRED on the hub (2 × 0.85 pitch + a 0.6-wide cell = 2.3 cells) — the outer needle never reaches them
			for i in 3: _speed_slots.append(_digit_slot(out, c0 + Vector2(-1.15 * sh + i * sh * 0.85, -0.016 * k), sh, zd, Color(1, 1, 1)))
			_word(out, c0 + Vector2(-0.011 * k, -0.027 * k), 0.008 * k, "MPH", zd, lines)
			var gp := c0 + Vector2(0.036 * k, -0.079 * k)                # the ring's lower-right gap
			_gear_slot = _digit_slot(out, gp, 0.022 * k, zd, lines)
			_gear_n0 = _word(out, gp, 0.022 * k, "N", zd, lines)[0]
		"cvt":
			# the rev colour band across the top (no numbers: §2C), big speed (2 digits) + MPH; no gear, no shift light
			var x0 := -size.x * 0.5 + 0.01 * k; var x1 := size.x * 0.5 - 0.01 * k
			var nb := 20; var pitch := (x1 - x0) / nb
			_bar0 = out.size(); _nbar = nb
			for i in nb:
				var cx := x0 + pitch * (i + 0.5)
				_seg(out, Vector2(cx - pitch * 0.5 + 0.0008 * k, size.y * 0.5 - 0.012 * k), Vector2(cx + pitch * 0.5 - 0.0008 * k, size.y * 0.5 - 0.012 * k), 0.006 * k, 0.0, BLUE)
			var sh := 0.034 * k; _speed_h = sh
			for i in 2: _speed_slots.append(_digit_slot(out, Vector2(-0.034 * k + i * sh * 0.85, -size.y * 0.5 + 0.008 * k), sh, zd, Color(1, 1, 1)))
			_word(out, Vector2(0.032 * k, -size.y * 0.5 + 0.009 * k), 0.010 * k, "MPH", zd, lines)

## (§2D) the altitude block on the right strip: tape + ticks, lane ticks with their number, the current altitude boxed, the hold
## bug + "ALT" (green while holding, dim when manual), the climb-rate arrow. Every stroke here is LIVE (repositioned on change).
func _alt_block(out: Array) -> void:
	var aw := ALT_W * k
	_ox = -aw * 0.5
	for e in out:
		var x: Transform3D = e[0]; x.origin.x += _ox; e[0] = x
	for p in _panes:
		var pts: PackedVector2Array = p.pts
		for i in pts.size(): pts[i].x += _ox
		p.pts = pts
	var xs := size.x * 0.5                                         # the strip's centre (after the glass grows by aw)
	size.x += aw
	var sk := _skew; _skew = 0.0                                   # upright digits in the boxed altitude (DG12b: inside their box)
	if look == "strata":
		# (strata-1125) the strip is its own pane on the mid layer, its bottom-right cut like the back plate's
		var hy := size.y * 0.5 - 0.006 * k
		var x0 := xs - aw * 0.5 - 0.001 * k; var x1 := size.x * 0.5 - 0.003 * k
		_cur_pane = _add_pane("alt", _cham(Vector2((x0 + x1) * 0.5, 0), Vector2((x1 - x0) * 0.5, hy), [0.0, 0.0, 0.024 * k, 0.0]), 1)
	# (motoint-1125) explicit COLUMNS, left → right (the dash9 sheet had the box, the bug and the lane label within ~1 cm):
	#   divider | boxed altitude (3 digits) | hold bug (points right at the tape) | TAPE | ticks + lane ticks + lane number | climb arrow
	var sx0 := xs - aw * 0.5
	_alt_hh = size.y * 0.5 - 0.016 * k - _alt_pad
	var dh := 0.011 * k                                            # altitude digit height
	var bx0 := sx0 + 0.005 * k; var bx1 := bx0 + 2.3 * dh + 0.006 * k; var bh := dh * 0.5 + 0.0035 * k
	_alt_tx = bx1 + 0.009 * k                                      # the tape: room for the bug between the box and it
	var cl := Color(lines.r, lines.g, lines.b, 0.9)
	_seg(out, Vector2(sx0 + 0.002 * k, -size.y * 0.5 + 0.006 * k), Vector2(sx0 + 0.002 * k, size.y * 0.5 - 0.006 * k), 0.001 * k, 0.0, Color(cl.r, cl.g, cl.b, 0.35))   # divider
	_seg(out, Vector2(_alt_tx, -_alt_hh), Vector2(_alt_tx, _alt_hh), 0.0012 * k, 0.0, cl)   # the tape
	_alt0 = out.size()
	_alt_ticks = out.size(); _alt_nt = int(2.0 * ALT_WIN / ALT_STEP) + 2
	for j in _alt_nt: _seg(out, Vector2(_alt_tx, 0), Vector2(_alt_tx + 0.005 * k, 0), 0.0012 * k, 0.0, cl)
	_alt_lanes = out.size()
	for i in mini(sky_lanes.size(), 3):
		_seg(out, Vector2(_alt_tx, 0), Vector2(_alt_tx + 0.009 * k, 0), 0.0014 * k, 0.002 * k, Color(1.0, 0.35, 0.9))
		_digit_slot(out, Vector2(_alt_tx + 0.011 * k, -0.004 * k), 0.008 * k, 0.002 * k, Color(1.0, 0.35, 0.9))
	# the current altitude, boxed at the tape's centre (left of it)
	_alt_box = out.size()
	for sgm in [[Vector2(bx0, -bh), Vector2(bx1, -bh)], [Vector2(bx0, bh), Vector2(bx1, bh)], [Vector2(bx0, -bh), Vector2(bx0, bh)], [Vector2(bx1, -bh), Vector2(bx1, bh)]]:
		_seg(out, sgm[0], sgm[1], 0.001 * k, 0.004 * k, cl)
	_alt_digits.clear()
	for i in 3: _alt_digits.append(_digit_slot(out, Vector2(bx0 + 0.003 * k + i * dh * 0.85, -dh * 0.5), dh, 0.004 * k, Color(1, 1, 1)))
	# the hold bug: a chevron in the gap between the box and the tape, pointing at the tape (dash9's first still had it over the box,
	# its second on the tape's right over the lane number)
	_alt_bug = _seg(out, Vector2(_alt_tx - 0.0065 * k, 0.003 * k), Vector2(_alt_tx - 0.0015 * k, 0), 0.0016 * k, 0.004 * k, HOLD_GREEN)
	_seg(out, Vector2(_alt_tx - 0.0065 * k, -0.003 * k), Vector2(_alt_tx - 0.0015 * k, 0), 0.0016 * k, 0.004 * k, HOLD_GREEN)
	var w0 := out.size()
	_word(out, Vector2(bx0 + 0.003 * k, size.y * 0.5 - 0.0135 * k - _alt_pad), 0.008 * k, "ALT", 0.004 * k, HOLD_GREEN)
	_alt_word = w0; _alt_word_n = out.size() - w0
	# the climb-rate arrow (shaft + 2 head strokes), right of the lane numbers
	_alt_vs = out.size()
	var axx := _alt_tx + (0.021 if look == "strata" else 0.023) * k   # (strata) 2 mm in: the head stays on the strip's pane
	for i in 3: _seg(out, Vector2(axx, 0), Vector2(axx, 0.01 * k), 0.0018 * k, 0.004 * k, Color(1, 1, 1))
	_skew = sk
	# (bikes9cimp) the strip's pane sits 12 mm in front of the back plate and 3–6 mm inside its edge; from the head range (yaw ±25°) it
	# shifts ~6 mm against the plate, so its corner left the plate (DG14 on the first real flyer, alet). The back plate (cut from the
	# final size in _s_back) grows 6 mm a side instead — the strokes and panes stay where DG8/DG11/DG13 pinned them.
	if look == "strata": size += Vector2(0.012, 0.012) * k


## (§2D) the flying values: altitude m, vertical speed m/s, hold engaged + its target (only drawn while holding)
func feed_alt(a: float, v_s: float, hold: bool, target := 0.0) -> void:
	alt = a; vs = v_s; holding = hold; alt_target = target

func _alt_step(kb: float, all: bool) -> void:
	var key := roundi(alt * 10.0) * 100000 + roundi(clampf(vs, -VS_DN, VS_UP) * 10.0) * 100 + (1 if holding else 0) * 7 + roundi(alt_target)
	if key == _shown_alt and not all: return
	_shown_alt = key
	# (motoint-1125) the box outline: every block stroke is LIVE (skipped by step()'s fixed-stroke pass), and nothing lit these 4 —
	# the "78" box was never drawn (moto_dash_unit DG12b)
	for i in 4: _col(_alt_box + i, _lit(_base[_alt_box + i], kb))
	var t0 := ceilf((alt - ALT_WIN) / ALT_STEP) * ALT_STEP
	for j in _alt_nt:
		var val := t0 + j * ALT_STEP
		var y := (val - alt) / ALT_WIN * _alt_hh
		var xf: Transform3D = _xf[_alt_ticks + j]
		var major := is_zero_approx(fmod(absf(val), 10.0))
		var len := (0.007 if major else 0.004) * k
		_xfm(_alt_ticks + j, Transform3D(Basis.from_scale(Vector3(len, 0.0012 * k, 1.0)), Vector3(_alt_tx + len * 0.5, y, xf.origin.z)))
		_col(_alt_ticks + j, _lit(_base[_alt_ticks + j], kb if absf(y) <= _alt_hh else 0.0))
	for i in mini(sky_lanes.size(), 3):
		var y := (float(sky_lanes[i]) - alt) / ALT_WIN * _alt_hh
		var on := absf(y) <= _alt_hh - 0.004 * k
		var i0 := _alt_lanes + i * 8
		var tx: Transform3D = _xf[i0]; tx.origin.y = y; _xfm(i0, tx)
		_col(i0, _lit(_base[i0], kb if on else 0.0))
		for sg in 7:
			var dx0: Transform3D = _xf[i0 + 1 + sg]
			dx0.origin.y = _lane_seg_y[i * 7 + sg] + y
			_xfm(i0 + 1 + sg, dx0)
			var bit: bool = ((int(DIGITS[(i + 1) % 10]) >> sg) & 1) == 1
			_col(i0 + 1 + sg, _lit(_base[i0 + 1 + sg], kb) if (on and bit) else Color(0, 0, 0, 0))
	var av := clampi(roundi(absf(alt)), 0, 999)
	for di in 3:
		var place := int(pow(10, 2 - di))
		_show_digit(_alt_digits[di], -1 if (av < place and di < 2) else (av / place) % 10, kb)
	# hold: the bug at the target (clamped to the tape) + ALT bright green; manual: no bug, ALT dim
	var by := clampf((alt_target - alt) / ALT_WIN * _alt_hh, -_alt_hh, _alt_hh)
	for i in 2:
		var bx: Transform3D = _xf[_alt_bug + i]; bx.origin.y = _bug_y[i] + by; _xfm(_alt_bug + i, bx)
		_col(_alt_bug + i, _lit(_base[_alt_bug + i], kb) if holding else Color(0, 0, 0, 0))
	for i in _alt_word_n: _col(_alt_word + i, _lit(_base[_alt_word + i], kb if holding else kb * 0.25))
	# the climb arrow: length ∝ vs (capped +3 / −2 m/s), head at the tip
	var v := clampf(vs, -VS_DN, VS_UP)
	var L := v / VS_UP * _alt_hh
	var ax: float = (_xf[_alt_vs] as Transform3D).origin.x
	var vis := absf(v) > 0.1
	var sgn := signf(v)
	_xfm(_alt_vs, Transform3D(Basis.from_scale(Vector3(0.0018 * k, maxf(absf(L), 1e-4), 1.0)), Vector3(ax, L * 0.5, (_xf[_alt_vs] as Transform3D).origin.z)))
	var hl := 0.004 * k
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var a := Vector2(ax, L); var b := Vector2(ax + side * hl * 0.7, L - sgn * hl)
		var d := b - a
		_xfm(_alt_vs + 1 + i, Transform3D(Basis(Vector3(0, 0, 1), atan2(d.y, d.x)) * Basis.from_scale(Vector3(d.length(), 0.0016 * k, 1.0)), Vector3((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, (_xf[_alt_vs] as Transform3D).origin.z)))
	for i in 3: _col(_alt_vs + i, _lit(_base[_alt_vs + i], kb) if vis else Color(0, 0, 0, 0))

## analog: angle (rad, from +X CCW) of fraction f of the scale — 0 at 7 o'clock, clockwise through 270°
static func _ang(f: float) -> float: return ARC0 - deg_to_rad(SWEEP_DEG) * clampf(f, -0.05, 1.05)

## (layout time) a fixed numeral: un-lit segments get alpha 0 in their base colour so they never draw
func _set_digit_base(out: Array, first: int, d: int) -> void:
	for s in 7:
		if (DIGITS[d] >> s) & 1 == 0:
			var c: Color = out[first + s][1]; out[first + s][1] = Color(c.r, c.g, c.b, 0.0)

# ------------------------------------------------------------------ live
## the bike's values (called from Moto._draw_state every drawn state; stores only — the redraw is in step())
func feed(speed_mph: float, r: float, g: int, on: bool) -> void:
	mph = speed_mph; rpm = r; gear = g
	if on != powered: power(on)

## (moto9c C2) the steering regime the bike has latched: "steer" (bars steer, < 22 mph) / "lean" (countersteer, > 26 mph). In the
## summary (probes/tests) now; the drawn LEAN/STEER word is OWED (it needs a slot in all four looks under DG8/DG12/DG13) — the rider
## gets the switch as a haptic tick on both grips (motos.gd) meanwhile
var regime := "steer"
func feed_regime(r: String) -> void:
	if r != regime: regime = r; _text_key = -1

## ignition on/off: off = hidden (0 draws); on = the fade-in + needle sweep (§2A motion)
func power(on: bool) -> void:
	powered = on; visible = on; set_process(on)
	_t = 0.0; _idle_t = 0.0; _nd_a = 0.0; _nd_v = 0.0
	_shown_speed = -1; _shown_gear = -99; _shown_lit = -1; _shown_flash = -1; _shown_k = -1.0; _shown_nd = -1.0; _shown_alt = -1
	_shown_band = Color(0, 0, 0, 0); _band = BLUE; _bar = 0.0; _shown_rpm = -1
	if not on:
		for i in _n: _col(i, Color(0, 0, 0, 0))

func _process(dt: float) -> void:
	step(dt)

## one display tick (tests call it with a fixed dt)
func step(dt: float) -> void:
	if not powered: return
	_t += dt
	var f := clampf(rpm / redline, 0.0, 1.2)
	flashing = rpm >= shift_rpm and style != "cvt"
	flash_on = flashing and fmod(_t * FLASH_HZ, 1.0) < 0.5
	# brightness: ignition fade-in, idle dim
	_idle_t = (_idle_t + dt) if (mph < 0.5 and rpm < idle_rpm * 1.3) else 0.0
	var kb := clampf(_t / FADE_S, 0.0, 1.0) * (DIM_K if _idle_t > DIM_AFTER else 1.0)
	kb = snappedf(kb, 0.05)
	var all := kb != _shown_k
	if all: _shown_k = kb
	# frame + fixed strokes (ticks, numerals, words): only when the brightness changes
	if all:
		for i in _n:
			if _is_live(i): continue
			_col(i, _lit(_base[i], kb))
	# speed digits (snap, never tween)
	var sp := clampi(roundi(mph), 0, 999 if _speed_slots.size() >= 3 else 99)
	if sp != _shown_speed or all:
		_shown_speed = sp
		var nd := _speed_slots.size()
		for di in nd:
			var place := int(pow(10, nd - 1 - di))
			var dg := (sp / place) % 10
			var blank := sp < place and di < nd - 1                  # no leading zeros
			_show_digit(_speed_slots[di], -1 if blank else dg, kb)
	# gear (digital/analog): N or 1..6
	if _gear_slot >= 0 and (gear != _shown_gear or all):
		_shown_gear = gear
		_show_digit(_gear_slot, -1 if gear == 0 else clampi(gear, 0, 9), kb)
		for i in 3: _col(_gear_n0 + i, _lit(_base[_gear_n0 + i], kb) if gear == 0 else Color(0, 0, 0, 0))
	if can_fly: _alt_step(kb, all)
	if not _rpm_slots.is_empty():                                      # (wrap) live rpm ×100
		var rv := clampi(roundi(rpm / 100.0), 0, 999)
		if rv != _shown_rpm or all:
			_shown_rpm = rv
			for di in 3:
				var place := int(pow(10, 2 - di))
				_show_digit(_rpm_slots[di], -1 if (rv < place and di == 0) else (rv / place) % 10, kb)
	match style:
		"digital":
			_bar += (f - _bar) * clampf(dt / BAR_TAU, 0.0, 1.0)
			var shown := _bar
			if _t < SWEEP_S: shown = sin(PI * _t / SWEEP_S)          # ignition: the bar fills and empties once
			var lit := lit_count(shown, _nbar)
			var fl := 1 if flash_on else (0 if flashing else -1)
			if lit != _shown_lit or fl != _shown_flash or all:
				_shown_lit = lit; _shown_flash = fl
				for i in _nbar:
					var c: Color
					if flashing: c = _lit(RED.lerp(Color.WHITE, 0.25), kb) if flash_on else Color(0, 0, 0, 0)   # the WHOLE bar flashes
					elif i < lit: c = _lit(_base[_bar0 + i], kb)
					else: c = _lit(_base[_bar0 + i], kb * 0.06)         # unlit: a faint ghost so the bar's shape reads
					_col(_bar0 + i, c)
		"analog":
			var target := clampf(rpm / scale_max, 0.0, 1.05)
			if _t < SWEEP_S: target = sin(PI * _t / SWEEP_S) * (redline / scale_max)     # ignition sweep to the redline and back
			# critically-under-damped spring (ζ 0.7): a slight overshoot, settles in ~0.15 s
			var sub := maxi(1, ceili(dt / 0.004))
			var h := dt / sub
			for i in sub:
				var acc := NEEDLE_W * NEEDLE_W * (target - _nd_a) - 2.0 * NEEDLE_Z * NEEDLE_W * _nd_v
				_nd_v += acc * h; _nd_a += _nd_v * h
			var pulse := (0.35 if not flash_on else 1.0) if flashing else 1.0       # 4 Hz pulse above shift_rpm
			var fl := 1 if flash_on else (0 if flashing else -1)
			if absf(_nd_a - _shown_nd) > 0.0005 or fl != _shown_flash or all:
				_shown_nd = _nd_a; _shown_flash = fl
				var a := _ang(_nd_a)
				var xf: Transform3D = _xf[_needle]
				var L: float = xf.basis.x.length()
				var c0 := Vector3(_ox, 0.004 * k, xf.origin.z)
				var bs := Basis(Vector3(0, 0, 1), a) * Basis.from_scale(Vector3(L, 0.0028 * k, 1.0))
				_xfm(_needle, Transform3D(bs, c0 + Vector3(cos(a), sin(a), 0) * (_nr0 + L * 0.5)))
				_col(_needle, _lit(_base[_needle], kb * pulse))
				for i in 10: _col(_red0 + i, _lit(_base[_red0 + i], kb * pulse))
		"cvt":
			var want := band_color(rpm)
			_band = _band.lerp(want, clampf(dt / BAND_TAU, 0.0, 1.0))
			var lit2 := lit_count(clampf((rpm - 0.0) / redline, 0.0, 1.0), _nbar)
			if _t < SWEEP_S: lit2 = lit_count(sin(PI * _t / SWEEP_S), _nbar)
			var bq := Color(snappedf(_band.r, 0.02), snappedf(_band.g, 0.02), snappedf(_band.b, 0.02))
			if lit2 != _shown_lit or bq != _shown_band or all:
				_shown_lit = lit2; _shown_band = bq
				for i in _nbar:
					_col(_bar0 + i, _lit(bq, kb if i < lit2 else kb * 0.12))
	var key := sp * 1000000 + (gear + 1) * 10000 + roundi(rpm / 10.0)       # the summary string only when it changes (no per-frame alloc)
	if key != _text_key:
		_text_key = key
		text = "%3d MPH   %s\n%5d RPM   %s" % [sp, ("A" if style == "cvt" else ("N" if gear == 0 else str(gear))), roundi(rpm / 10.0) * 10, regime.to_upper()]

func _is_live(i: int) -> bool:
	if _alt0 >= 0 and i >= _alt0: return true
	if _bar0 >= 0 and i >= _bar0 and i < _bar0 + _nbar: return true
	if _needle >= 0 and i == _needle: return true
	if _red0 >= 0 and i >= _red0 and i < _red0 + 10: return true
	for s in _speed_slots + _rpm_slots:
		if i >= int(s) and i < int(s) + 7: return true
	if _gear_slot >= 0 and ((i >= _gear_slot and i < _gear_slot + 7) or (i >= _gear_n0 and i < _gear_n0 + 3)): return true
	return false

var writes := 0                     ## (tests) MultiMesh writes so far — a steady display must add none
var _drawn: PackedColorArray = PackedColorArray()   ## the colour each stroke was last WRITTEN with (the headless server keeps none)
func _col(i: int, c: Color) -> void: mm.set_instance_color(i, c); _drawn[i] = c; writes += 1
func _xfm(i: int, x: Transform3D) -> void: mm.set_instance_transform(i, x); _xf[i] = x; writes += 1

static func _lit(c: Color, b: float) -> Color: return Color(c.r, c.g, c.b, c.a * b)

## a 7-seg slot shows digit d (−1 = blank)
func _show_digit(first: int, d: int, kb: float) -> void:
	for s in 7:
		var on: bool = d >= 0 and ((int(DIGITS[d]) >> s) & 1) == 1
		_col(first + s, _lit(_base[first + s], kb) if on else Color(0, 0, 0, 0))   # off = dark (an LCD ghost read "880" for "0" in the stills)

# ------------------------------------------------------------------ (tests) what is drawn
## the colour a stroke is drawn with right now (alpha = brightness)
func stroke_color(i: int) -> Color: return _drawn[i]
func stroke_xf(i: int) -> Transform3D: return _xf[i]
func bar_range() -> Vector2i: return Vector2i(_bar0, _nbar)
func gear_strokes() -> int: return 0 if _gear_slot < 0 else 10
func alt_strokes() -> int: return 0 if _alt0 < 0 else _n - _alt0
func alt_parts() -> Dictionary: return {"box": _alt_box, "ticks": _alt_ticks, "nt": _alt_nt, "lanes": _alt_lanes, "digits": _alt_digits, "bug": _alt_bug, "vs": _alt_vs, "word": _alt_word, "hh": _alt_hh}
func needle_index() -> int: return _needle
func speed_digit_height() -> float: return _speed_h
## (strata) every pane (dash-local): [{name, pts, z, layer}…] and the pane each stroke is printed on (−1 = the flat glass)
func panes() -> Array: return _panes
func pane_of(i: int) -> int: return _pane_of[i]
## the dash's depth extent (local z, m): what DG6 checks the model against
func depth_range() -> Vector2:
	if _panes.is_empty(): return Vector2(-0.006 * k, 0.004 * k)
	var r := Vector2(INF, -INF)
	for p in _panes:
		for v in p.pts:
			var z: float = ((p.xf as Transform3D) * Vector3(v.x, v.y, 0)).z
			r = Vector2(minf(r.x, z), maxf(r.y, z))
	return r
## every stroke's endpoints in the dash's local frame (for the "inside the glass" guard)
func stroke_ends(i: int) -> Array:
	var xf: Transform3D = _xf[i]
	return [xf * Vector3(-0.5, -0.5, 0), xf * Vector3(0.5, 0.5, 0), xf * Vector3(-0.5, 0.5, 0), xf * Vector3(0.5, -0.5, 0)]


# ------------------------------------------------------------------ (strata-1125) STRATA: layered glass, every stroke on its pane
## Panes first (each readout's tile), then its strokes made with _cur_pane set ⇒ _push puts them ON that pane. The altitude strip
## (flying) shifts the layout left and adds its own pane; the back plate is cut LAST from the final size so it frames everything.
## Draws: the plates (ONE mesh, vertex colours, back → front) + the strokes (one MultiMesh) = 2, as before.
func _build_strata() -> void:
	_skew = 0.16; _wt = 0.72; _alt_pad = 0.003 * k
	_panes.clear(); _pane_of.clear()
	var strokes: Array = []
	match style:
		"digital":
			match look:
				"wrap": _s_wrap(strokes)
				"ghost": _s_ghost(strokes)
				_: _s_digital(strokes)
		"analog": _s_analog(strokes)
		"cvt": _s_cvt(strokes)
	if can_fly: _alt_block(strokes)
	if look == "strata": _s_back(strokes)
	_cur_pane = -1
	# the plates: every pane a filled fan (a soft centre → rim gradient), deepest layer first so the alpha blend stacks right
	var pv := PackedVector3Array(); var pc := PackedColorArray()
	for layer in 3:
		for p in _panes:
			if int(p.layer) != layer: continue
			var pts: PackedVector2Array = p.pts
			var px: Transform3D = p.xf
			var cen := Vector2.ZERO
			var y0 := INF; var y1 := -INF
			for q in pts: cen += q; y0 = minf(y0, q.y); y1 = maxf(y1, q.y)
			cen /= pts.size()
			for i in pts.size():
				var a: Vector2 = pts[i]; var b: Vector2 = pts[(i + 1) % pts.size()]
				pv.append_array([px * Vector3(cen.x, cen.y, 0), px * Vector3(a.x, a.y, 0), px * Vector3(b.x, b.y, 0)])
				if p.has("cbot"):                                      # (wrap) a vertical gradient: dark foot, clear top
					for q in [cen, a, b]: pc.append((p.cbot as Color).lerp(p.ctop, clampf((q.y - y0) / maxf(y1 - y0, 1e-6), 0.0, 1.0)))
				else: pc.append_array([p.cin, p.cout, p.cout])
	glass = MeshInstance3D.new(); glass.name = "Plates"
	var am := ArrayMesh.new(); var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pv; arr[Mesh.ARRAY_COLOR] = pc
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	glass.mesh = am
	_gm = StandardMaterial3D.new(); _gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; _gm.vertex_color_use_as_albedo = true
	_gm.cull_mode = BaseMaterial3D.CULL_DISABLED; _gm.disable_receive_shadows = true; _gm.render_priority = 1
	glass.material_override = _gm
	_flat(glass); add_child(glass)
	mm = MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
	mm.mesh = _unit_quad()
	mm.instance_count = strokes.size()
	_base.resize(strokes.size()); _drawn.resize(strokes.size()); _n = strokes.size()
	for i in strokes.size():
		mm.set_instance_transform(i, strokes[i][0]); _xf.append(strokes[i][0])
		_base[i] = strokes[i][1]; _col(i, Color(0, 0, 0, 0))
	if can_fly:
		_lane_seg_y.clear()
		for i in mini(sky_lanes.size(), 3):
			for sg in 7: _lane_seg_y.append((_xf[_alt_lanes + i * 8 + 1 + sg] as Transform3D).origin.y)
		_bug_y = [(_xf[_alt_bug] as Transform3D).origin.y, (_xf[_alt_bug + 1] as Transform3D).origin.y]
	mmi = MultiMeshInstance3D.new(); mmi.name = "Strokes"; mmi.multimesh = mm
	mmi.material_override = line_material()
	mm.custom_aabb = AABB(Vector3(-size.x, -size.y, -0.03 * k), Vector3(size.x * 2.0, size.y * 2.0, 0.10 * k))
	_flat(mmi); add_child(mmi)

## a pane on layer 0 (back) / 1 (mid) / 2 (front); its glass is tinted with the bike's colour (back densest, front lightest)
## (pane-local xy; xf = pane → dash, default: parallel to the dash at the layer's depth)
func _add_pane(nm: String, pts: Array, layer: int, xf = null) -> int:
	var z: float = [Z_BACK, Z_MID, Z_FRONT][layer] * k
	var tints := [[0.86, 0.05, 0.76, 0.09], [0.55, 0.12, 0.46, 0.16], [0.62, 0.16, 0.5, 0.2]]
	var t: Array = tints[layer]
	var px: Transform3D = xf if xf != null else Transform3D(Basis(), Vector3(0, 0, z))
	_panes.append({"name": nm, "pts": PackedVector2Array(pts), "z": px.origin.z, "xf": px, "layer": layer, "cin": _tint(t[0], t[1]), "cout": _tint(t[2], t[3])})
	return _panes.size() - 1

## a chamfered rectangle (centre, half size, chamfer per corner [tl, tr, br, bl]) as a clockwise point list
static func _cham(cn: Vector2, h: Vector2, ch: Array) -> Array:
	var p: Array = []
	var tl: float = ch[0]; var tr: float = ch[1]; var br: float = ch[2]; var bl: float = ch[3]
	p.append(cn + Vector2(-h.x + tl, h.y)); p.append(cn + Vector2(h.x - tr, h.y))
	if tr > 0.0: p.append(cn + Vector2(h.x, h.y - tr))
	p.append(cn + Vector2(h.x, -h.y + br))
	if br > 0.0: p.append(cn + Vector2(h.x - br, -h.y))
	p.append(cn + Vector2(-h.x + bl, -h.y))
	if bl > 0.0: p.append(cn + Vector2(-h.x, -h.y + bl))
	if tl > 0.0: p.append(cn + Vector2(-h.x, h.y - tl))
	return p
## a regular polygon (n sides, circumradius r) — the analog ring face / hub
static func _ngon(cn: Vector2, r: float, n: int, rot := 0.0) -> Array:
	var p: Array = []
	for i in n:
		var a := rot - TAU * i / n                                   # clockwise
		p.append(cn + Vector2(cos(a), sin(a)) * r)
	return p
func _tint(a: float, m: float) -> Color: return Color(lines.r * m, lines.g * m, lines.b * m * 1.2, a)
func _dim(a: float) -> Color: return Color(lines.r, lines.g, lines.b, a)
## a pane's edge light: its outline inset by `ins` (so the stroke's width stays on the glass), optional bright chamfer edges
func _edge(out: Array, cn: Vector2, h: Vector2, ch: Array, ins: float, w: float, c: Color) -> Array:
	var ich: Array = []
	for v in ch: ich.append(maxf(float(v) - ins * 0.42, 0.0) if float(v) > 0.0 else 0.0)
	var pts := _cham(cn, h - Vector2(ins, ins), ich)
	for i in pts.size(): _seg(out, pts[i], pts[(i + 1) % pts.size()], w, 0.0, c)
	return pts
## a rev-bar segment: a parallelogram (lean = x shift of its top per unit height) centred at c, width w, height h
func _barseg(out: Array, c: Vector2, w: float, h: float, lean: float, col: Color) -> int:
	return _push(out, Transform3D(Basis(Vector3(w, 0, 0), Vector3(lean * h, h, 0), Vector3(0, 0, 1)), Vector3(c.x, c.y, 0.0)), col)
func _bar_col(f: float) -> Color: return [low, ORANGE, RED][zone(f)]

## the back plate: the largest pane, cut from the FINAL size (after the altitude strip) — outline + the two long lit chamfers
func _s_back(out: Array) -> void:
	var h := size * 0.5
	var ch := [0.024 * k, 0.006 * k, 0.024 * k, 0.006 * k] if style != "cvt" else [0.014 * k, 0.004 * k, 0.014 * k, 0.004 * k]
	if style == "analog": ch = [0.030 * k, 0.008 * k, 0.030 * k, 0.008 * k]
	_cur_pane = _add_pane("back", _cham(Vector2.ZERO, h, ch), 0)
	var e := _edge(out, Vector2.ZERO, h, ch, 0.0022 * k, 0.0011 * k, _dim(0.4))
	_seg(out, e[e.size() - 1], e[0], 0.0019 * k, 0.0, _dim(1.0))         # the lit top-left cut
	_seg(out, e[3], e[4], 0.0019 * k, 0.0, _dim(1.0))                   # the lit bottom-right cut

## DIGITAL (Cyber Bike cyan, Neon Shadow Rider violet): the rev SWEEP on its own mid pane across the top (rising, thickening, leaning
## segments + the ×1000 ticks), the big italic SPEED on a front tile, the GEAR boxed on its own front tile at the left
func _s_digital(out: Array) -> void:
	var rch := [0.010 * k, 0.0, 0.010 * k, 0.0]
	_cur_pane = _add_pane("rev", _cham(Vector2(0.004, 0.026) * k, Vector2(0.108, 0.019) * k, rch), 1)
	_bar0 = out.size(); _nbar = N_SEG
	var pitch := 0.200 * k / N_SEG
	for i in N_SEG:
		var f := (i + 0.5) / N_SEG
		var x := -0.100 * k + pitch * (i + 0.5)
		var hh := lerpf(0.006, 0.016, f * f) * k
		var yb := (0.016 + 0.008 * f * f) * k
		_barseg(out, Vector2(x, yb + hh * 0.5), pitch - 0.0011 * k, hh, 0.35, _bar_col(f))
	var t := 0.0
	while t <= redline + 1.0:
		var f2 := t / redline; var x2 := (-0.100 + 0.200 * f2) * k; var yb2 := (0.016 + 0.008 * f2 * f2) * k
		_seg(out, Vector2(x2, yb2 - 0.0055 * k), Vector2(x2, yb2 - 0.0025 * k), 0.001 * k, 0.0, _dim(0.55 if f2 < ORANGE_AT else 0.9))
		t += 2000.0 if redline > 10000.0 else 1000.0
	# the speed tile
	var sc := Vector2(0.012, -0.026) * k; var sh2 := Vector2(0.066, 0.024) * k; var sch := [0.0, 0.012 * k, 0.0, 0.012 * k]
	_cur_pane = _add_pane("speed", _cham(sc, sh2, sch), 2)
	_edge(out, sc, sh2, sch, 0.0016 * k, 0.0009 * k, _dim(0.32))
	var sh := 0.034 * k; _speed_h = sh
	for i in 3: _speed_slots.append(_digit_slot(out, Vector2(-0.046 * k + i * sh * 0.82, -0.043 * k), sh, 0.0, Color(1, 1, 1)))
	_word(out, Vector2(0.044 * k, -0.043 * k), 0.0085 * k, "MPH", 0.0, lines)
	# the gear tile
	var gc := Vector2(-0.090, -0.024) * k; var gh2 := Vector2(0.020, 0.023) * k; var gch := [0.007 * k, 0.0, 0.007 * k, 0.0]
	_cur_pane = _add_pane("gear", _cham(gc, gh2, gch), 2)
	_edge(out, gc, gh2, gch, 0.0018 * k, 0.0012 * k, _dim(0.85))
	var gh := 0.030 * k
	_gear_slot = _digit_slot(out, Vector2(-0.1005, -0.039) * k, gh, 0.0, lines)
	_gear_n0 = _word(out, Vector2(-0.1005, -0.039) * k, gh, "N", 0.0, lines)[0]

## ANALOG (Ionstorm amber), the STRATA way: the ring face (ticks, numerals, red band, the needle) on a mid-layer disc, the speed on
## a front HUB tile inside the needle's reach, the gear on its own front tile in the ring's bottom gap
func _s_analog(out: Array) -> void:
	_skew = 0.10
	var c0 := Vector2(0, 0.004 * k); var R := RING_R * k
	_cur_pane = _add_pane("ring", _ngon(c0, 0.079 * k, 32), 1)
	_ring0 = out.size()
	var r := 0.0
	var red_from := redline * 0.9
	while r <= scale_max + 1.0:
		var a := _ang(r / scale_max)
		var major := fmod(r, 1000.0) < 1.0
		var dir := Vector2(cos(a), sin(a))
		_seg(out, c0 + dir * (R - (0.011 if major else 0.006) * k), c0 + dir * R, (0.0022 if major else 0.0014) * k, 0.0, lines if r < red_from else RED)
		r += 500.0
	_nring = out.size() - _ring0
	_red0 = out.size()
	for i in 10:
		var fa := (red_from + (scale_max - red_from) * i / 10.0) / scale_max
		var fb := (red_from + (scale_max - red_from) * (i + 1) / 10.0) / scale_max
		_seg(out, c0 + Vector2(cos(_ang(fa)), sin(_ang(fa))) * (R + 0.003 * k), c0 + Vector2(cos(_ang(fb)), sin(_ang(fb))) * (R + 0.003 * k), 0.004 * k, 0.0, Color(1.0, 0.3, 0.1))
	var every := 2000.0 if redline > 10000.0 else 1000.0
	r = 0.0
	var nh := 0.010 * k
	while r <= scale_max + 1.0:
		var a2 := _ang(r / scale_max)
		var p := c0 + Vector2(cos(a2), sin(a2)) * (R - 0.020 * k)
		var digits := str(int(r / 1000.0))
		for di in digits.length():
			var o := p + Vector2((di - digits.length() * 0.5) * nh * 0.85 - nh * _skew * 0.5, -nh * 0.5)
			_set_digit_base(out, _digit_slot(out, o, nh, 0.0, Color(lines.r, lines.g, lines.b, 0.85)), int(digits[di]))
		r += every
	_nr0 = 0.044 * k
	_needle = _seg(out, c0 + Vector2(_nr0, 0), c0 + Vector2(NEEDLE_R1 * k, 0), 0.0028 * k, 0.0, Color(1.0, 0.97, 0.9))
	# the hub tile (front): speed digits centred inside the needle's inner end
	_cur_pane = _add_pane("speed", _ngon(c0, 0.037 * k, 8, PI / 8.0), 2)
	var hub: Array = _ngon(c0, 0.0352 * k, 8, PI / 8.0)
	for i in 8: _seg(out, hub[i], hub[(i + 1) % 8], 0.0009 * k, 0.0, _dim(0.32))
	var sh := 0.026 * k; _speed_h = sh
	for i in 3: _speed_slots.append(_digit_slot(out, c0 + Vector2(-1.15 * sh - _skew * sh * 0.5 + i * sh * 0.85, -0.013 * k), sh, 0.0, Color(1, 1, 1)))
	_word(out, c0 + Vector2(-0.011 * k, -0.025 * k), 0.008 * k, "MPH", 0.0, lines)
	# the gear tile in the ring's bottom gap
	var gc := c0 + Vector2(0, -0.064 * k); var gh2 := Vector2(0.015, 0.016) * k; var gch := [0.005 * k, 0.0, 0.005 * k, 0.0]
	_cur_pane = _add_pane("gear", _cham(gc, gh2, gch), 2)
	_edge(out, gc, gh2, gch, 0.0016 * k, 0.0011 * k, _dim(0.85))
	var gp := gc + Vector2(-0.0085 * k, -0.011 * k)
	_gear_slot = _digit_slot(out, gp, 0.022 * k, 0.0, lines)
	_gear_n0 = _word(out, gp, 0.022 * k, "N", 0.0, lines)[0]

## CVT (the moped), restyled STRATA: the rpm colour band on a mid pane (leaning segments), the speed on a front tile; no gear, no flash
func _s_cvt(out: Array) -> void:
	_cur_pane = _add_pane("band", _cham(Vector2(0.002, 0.026) * k, Vector2(0.070, 0.010) * k, [0.006 * k, 0.0, 0.006 * k, 0.0]), 1)
	var nb := 20; var x0 := -0.060 * k; var x1 := 0.062 * k; var pitch := (x1 - x0) / nb
	_bar0 = out.size(); _nbar = nb
	for i in nb: _barseg(out, Vector2(x0 + pitch * (i + 0.5), 0.026 * k), pitch - 0.0014 * k, 0.0065 * k, 0.35, BLUE)
	var sc := Vector2(0.004, -0.014) * k; var sh2 := Vector2(0.060, 0.022) * k; var sch := [0.0, 0.010 * k, 0.0, 0.010 * k]
	_cur_pane = _add_pane("speed", _cham(sc, sh2, sch), 2)
	_edge(out, sc, sh2, sch, 0.0016 * k, 0.0009 * k, _dim(0.32))
	var sh := 0.034 * k; _speed_h = sh
	for i in 2: _speed_slots.append(_digit_slot(out, Vector2(-0.040 * k + i * sh * 0.82, -0.030 * k), sh, 0.0, Color(1, 1, 1)))
	_word(out, Vector2(0.024 * k, -0.030 * k), 0.010 * k, "MPH", 0.0, lines)

## B — WRAP (Neon Shadow Rider): a wraparound visor of W_NF flat glass FACETS on an arc (R 0.36 m, ±28°) bowing toward the rider,
## dark at the foot and clear at the top with a lit top edge (edge-lit acrylic); the 56-segment rev bar runs the whole arc, 8 per
## facet (each segment ON its facet — dashref's curved mockup floated them 4 mm off the glass); speed on a floating front tile at
## the centre; gear boxed on the left wing facet, live rpm ×100 on the right wing facet.
const W_R := 0.36
const W_TH := 0.49                  ## rad, the half arc (±28°)
const W_NF := 7                     ## facets
const W_SEG := 8                    ## rev segments per facet
var _rpm_slots: Array = []          ## (wrap) live rpm ×100 digits
var _shown_rpm := -1
func _wtop(u: float) -> float: return (0.041 - 0.010 * u * u) * k
func _wbot(u: float) -> float: return (-0.044 + 0.022 * u * u) * k
func _s_wrap(out: Array) -> void:
	var dth := 2.0 * W_TH / W_NF
	var L := 2.0 * W_R * k * sin(dth * 0.5)                         # each facet's chord
	var pitch := (L - 0.006 * k) / W_SEG
	var fpanes: Array = []
	for j in W_NF:
		var u0 := -1.0 + 2.0 * j / W_NF; var u1 := -1.0 + 2.0 * (j + 1) / W_NF
		var th := (u0 + u1) * 0.5 * W_TH
		# the facet's frame: centred on its chord (y 0), x along the chord, z = the facet's normal toward the rider
		var at := Vector3(W_R * k * sin(th) * cos(dth * 0.5), 0, W_R * k - W_R * k * cos(th) * cos(dth * 0.5))
		var fx := Transform3D(Basis(Vector3.UP, -th), at)
		var t0 := _wtop(u0); var t1 := _wtop(u1); var b0 := _wbot(u0); var b1 := _wbot(u1)
		var pi := _add_pane("visor%d" % j, [Vector2(-L * 0.5, t0), Vector2(L * 0.5, t1), Vector2(L * 0.5, b1), Vector2(-L * 0.5, b0)], 1, fx)
		_panes[pi].ctop = _tint(0.30, 0.16); _panes[pi].cbot = _tint(0.84, 0.05)
		fpanes.append([pi, t0, t1, b0, b1])
		_cur_pane = pi
		var ex := L * 0.5 - 0.0004 * k
		var lt0 := t0 - 0.0012 * k; var lt1 := t1 - 0.0012 * k
		_seg(out, Vector2(-ex, lt0 + (lt1 - lt0) * (0.5 - ex / L)), Vector2(ex, lt0 + (lt1 - lt0) * (0.5 + ex / L)), 0.0016 * k, 0.0, _dim(0.95))   # the lit top edge
		var lb0 := b0 + 0.0011 * k; var lb1 := b1 + 0.0011 * k
		_seg(out, Vector2(-ex, lb0 + (lb1 - lb0) * (0.5 - ex / L)), Vector2(ex, lb0 + (lb1 - lb0) * (0.5 + ex / L)), 0.0010 * k, 0.0, _dim(0.3))    # a faint foot line
	# the rev bar: 8 leaning segments on each facet, under its top edge
	_bar0 = out.size(); _nbar = W_NF * W_SEG
	for i in _nbar:
		var f := (i + 0.5) / _nbar
		var fp: Array = fpanes[i / W_SEG]
		_cur_pane = fp[0]
		var x := -L * 0.5 + 0.003 * k + pitch * (i % W_SEG + 0.5)
		var top: float = lerpf(fp[1], fp[2], x / L + 0.5) - 0.0045 * k
		var h := (0.0095 + (0.004 if zone(f) == 2 else 0.0)) * k
		_barseg(out, Vector2(x, top - h * 0.5), pitch - 0.0012 * k, h, 0.3, _bar_col(f))
	var t := 0.0
	while t <= redline + 1.0:
		var g := t / redline * _nbar                                      # in segment units along the arc
		var j := mini(int(g) / W_SEG, W_NF - 1)
		var fp: Array = fpanes[j]
		_cur_pane = fp[0]
		var x := -L * 0.5 + 0.003 * k + pitch * (g - j * W_SEG)
		var y2: float = lerpf(fp[1], fp[2], x / L + 0.5) - 0.0045 * k - 0.0145 * k - 0.002 * k
		_seg(out, Vector2(x, y2), Vector2(x, y2 - 0.003 * k), 0.001 * k, 0.0, _dim(0.6))
		t += 2000.0 if redline > 10000.0 else 1000.0
	# speed: a clear tile floating 16 mm in front of the centre facet (its strokes ON the tile)
	var sc := Vector2(0.002, -0.017) * k; var sh2 := Vector2(0.064, 0.020) * k; var sch := [0.0, 0.010 * k, 0.0, 0.010 * k]
	_cur_pane = _add_pane("speed", _cham(sc, sh2, sch), 2, Transform3D(Basis(), Vector3(0, 0, 0.016 * k)))
	_edge(out, sc, sh2, sch, 0.0016 * k, 0.0009 * k, _dim(0.32))
	var sh := 0.032 * k; _speed_h = sh
	for i in 3: _speed_slots.append(_digit_slot(out, Vector2(-0.052 * k + i * sh * 0.82, -0.032 * k), sh, 0.0, Color(1, 1, 1)))
	_word(out, Vector2(0.034 * k, -0.032 * k), 0.0085 * k, "MPH", 0.0, lines)
	# gear: boxed on the left wing facet (1)
	_cur_pane = fpanes[1][0]
	var gb := Vector2(0, -0.006 * k); var gh2 := Vector2(0.016, 0.0175) * k; var gch := [0.006 * k, 0.0, 0.006 * k, 0.0]
	_edge(out, gb, gh2, gch, 0.0012 * k, 0.0012 * k, _dim(0.8))
	var gp := gb + Vector2(-0.0085, -0.0125) * k
	_gear_slot = _digit_slot(out, gp, 0.025 * k, 0.0, lines)
	_gear_n0 = _word(out, gp, 0.025 * k, "N", 0.0, lines)[0]
	# rpm ×100 on the right wing facet (5): "NN.N" + RPM
	_cur_pane = fpanes[W_NF - 2][0]
	var rh := 0.015 * k; var rx := -0.0205 * k
	for i in 3: _rpm_slots.append(_digit_slot(out, Vector2(rx + i * rh * 0.85 + (0.0035 * k if i == 2 else 0.0), -0.006 * k), rh, 0.0, Color(1, 1, 1)))
	_seg(out, Vector2(rx + 2 * rh * 0.85 - 0.0002 * k, -0.006 * k), Vector2(rx + 2 * rh * 0.85 + 0.0016 * k, -0.006 * k), 0.0018 * k, 0.0, Color(1, 1, 1))
	_word(out, Vector2(-0.010 * k, -0.019 * k), 0.0075 * k, "RPM", 0.0, lines)

## C — GHOST: a projected HUD (moto.gd places it 1.1 m out, 12° under the horizon, over the nose): a thin rev ARC over one big italic
## speed figure, the gear bracketed on the left — every stroke ON one soft elliptical backdrop (its rim is the pane's edge).
func _s_ghost(out: Array) -> void:
	var el: Array = []
	for i in 40:
		var a := -TAU * i / 40.0
		el.append(Vector2(cos(a) * 0.215, 0.004 + sin(a) * 0.108) * k)
	_cur_pane = _add_pane("scrim", el, 1)
	_panes[_cur_pane].cin = Color(0.0, 0.008, 0.016, 0.46); _panes[_cur_pane].cout = Color(0.0, 0.008, 0.016, 0.10)
	var c0 := Vector2(0, -0.035) * k; var R := 0.108 * k
	var a0 := deg_to_rad(152.0); var a1 := deg_to_rad(28.0)
	_bar0 = out.size(); _nbar = N_SEG
	for i in N_SEG:
		var f := (i + 0.5) / N_SEG
		var a := lerpf(a0, a1, f)
		var da := absf(a1 - a0) / N_SEG
		var th := lerpf(0.0045, 0.0105, f * f) * k
		var p := c0 + Vector2(cos(a), sin(a)) * (R + th * 0.5)
		_push(out, Transform3D(Basis(Vector3(0, 0, 1), a - PI * 0.5) * Basis.from_scale(Vector3(R * da - 0.0014 * k, th, 1.0)), Vector3(p.x, p.y, 0.0)), _bar_col(f))
	var t := 0.0
	while t <= redline + 1.0:
		var a2 := lerpf(a0, a1, t / redline)
		var dir := Vector2(cos(a2), sin(a2))
		_seg(out, c0 + dir * (R - 0.007 * k), c0 + dir * (R - 0.0025 * k), 0.0012 * k, 0.0, _dim(0.6 if t / redline < ORANGE_AT else 1.0))
		t += 2000.0 if redline > 10000.0 else 1000.0
	var sh := 0.058 * k; _speed_h = sh
	for i in 3: _speed_slots.append(_digit_slot(out, Vector2(-0.075 * k + i * sh * 0.82, -0.062 * k), sh, 0.0, Color(1, 1, 1)))
	_word(out, Vector2(0.078 * k, -0.062 * k), 0.014 * k, "MPH", 0.0, lines)
	var gx := -0.136 * k
	for sgm in [[Vector2(-0.007, -0.068), Vector2(-0.007, -0.016)], [Vector2(-0.007, -0.068), Vector2(-0.001, -0.068)], [Vector2(-0.007, -0.016), Vector2(-0.001, -0.016)],
			[Vector2(0.038, -0.068), Vector2(0.038, -0.016)], [Vector2(0.038, -0.068), Vector2(0.032, -0.068)], [Vector2(0.038, -0.016), Vector2(0.032, -0.016)]]:
		_seg(out, Vector2(gx, 0) + (sgm[0] as Vector2) * k, Vector2(gx, 0) + (sgm[1] as Vector2) * k, 0.0013 * k, 0.0, _dim(0.8))
	_gear_slot = _digit_slot(out, Vector2(gx + 0.003 * k, -0.062 * k), 0.040 * k, 0.0, lines)
	_gear_n0 = _word(out, Vector2(gx + 0.003 * k, -0.062 * k), 0.040 * k, "N", 0.0, lines)[0]

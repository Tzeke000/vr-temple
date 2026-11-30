extends RefCounted
## THE HOLOGRAM BOX — LUMEN's ONE billboard template (city1-1107, Zeke 11-06 22:56–22:58: "ALL billboards = HOLOGRAMS — no
## physical real-world-style ones anywhere, incl. on Aurelion; ONE high-tech hologram BOX template that can show any words +
## pictures; Aurelion gets SPECIAL ones").
##
## What it is: a see-through light VOLUME (a box), not a panel on legs. Its two big faces show a CONTENT CARD (words +
## an optional picture) from one shared atlas texture; every face carries a glowing edge frame, fine scan lines, a bright
## band sweeping up, a flicker, an occasional glitch line — unshaded (the night and the tonemapper can't kill it), drawn
## brighter by night (`city_lights`), see-through (blend_mix, no depth write, no shadows). A projector (a small emitter bar
## or puck, the only solid part — you can land on it / web it) sits under it where it needs one.
##
## COST: ONE ShaderMaterial for every board in the city (the atlas is a uniform on it), the unit box mesh — so the city
## kit batches boards like any other piece (MultiMesh per mesh × material × 110 m cell: a whole district's boards = 1 draw
## per cell) under the kit's visibility ranges. Per-instance data rides in the instance COLOUR: rgb = the tint,
## a = the content card (slot / SLOTS). Stand-alone boards (Aurelion's, the freestanding ones) use `make()` — a 1-instance
## MultiMesh with the same material. The atlas is drawn ONCE by a SubViewport (UPDATE_ONCE) when a renderer exists; a
## headless server never makes it.
##
## CONTENT: `slot(text, sub, picture)` registers a card (same inputs → same slot) and returns its index; `CARDS` = the city's
## default set (Lumen's shops + Aurelion + Zeke's music + spleef — canon names only). Words: any text. Pictures: any Texture2D.
const COLS := 8
const ROWS := 6                             ## (d7c-look-1115) 4 → 6: the atlas hit 32/32 on d7c-hall (police cards); HEADROOM guard: unit/townhall_unit PH4b
const SLOTS := COLS * ROWS
const CELL := Vector2i(384, 192)           ## px a card (the atlas 3072 × 1152 ≈ 14 MB at 6 rows)
## the default cards: [title, sub line, picture path or ""]
const CARDS := [
	["AURELION", "SOUND · VISION · BEYOND", "res://brand/lumen_icon.png"],
	["TZEKE000", "YEAH! — 11.21", ""],
	["BE MY ONE", "OUT NOW", ""],
	["SPLEEF", "LUMEN ARENA · TONIGHT", ""],
	["RESONANCE NOODLES", "OPEN LATE", ""],
	["ECHO", "LISTEN CLOSER", ""],
	["PLANET NINE", "ARCADE · 24H", ""],
	["HERTZ & DAUGHTERS", "HI-FI SINCE 2091", ""],
	["TUNING FORK CAFE", "COFFEE · VINYL", ""],
	["LUMEN 24H", "ALWAYS ON", "res://brand/lumen_icon.png"],
	["BAR 191", "EXPERIMENT NIGHT", ""],
	["NEON DUMPLING", "STEAMED · FRIED", ""],
	["SKYLINE SUSHI", "TOP FLOOR", ""],
	["CORE GYM", "LIFT HEAVY", ""],
	["AURELION VISION", "SEE EVERYTHING", "res://brand/lumen_icon.png"],
	["AURELION SOUND", "HEAR EVERYTHING", "res://brand/lumen_icon.png"],
]
const TINTS := [Color(0.3, 0.9, 1.0), Color(1.0, 0.35, 0.8), Color(0.6, 0.45, 1.0), Color(0.5, 1.0, 0.6), Color(1.0, 0.75, 0.3)]
const SPECIAL := Color(1.0, 0.78, 0.35)          ## Aurelion's gold

static var _mat: ShaderMaterial
static var _special: ShaderMaterial
static var _add: ShaderMaterial                   ## (holo2-1107) the ADDITIVE variant (pure light — the night boards that want it)
static var _clear: ShaderMaterial                 ## (holofix-1107) the old see-through card (no panel) — opt-in now
static var _custom := {}                          ## (holofix-1107) "panel|ink" → a stand-alone board's own panel material
static var _cards: Array = []                     ## [[title, sub, picture path]] by slot
static var _vp: SubViewport
static var _dirty := false
static var _adopted: Array = []                   ## (donut-1110) other shaders that read the atlas (holo_disc.gd): fed with it too

## the shared material (every city board): `special` = Aurelion's (gold double frame, brighter, slower sweep);
## (holo2-1107) `additive` = the optional pure-light variant (blend_add: adds light, never darkens what's behind it)
## (holofix-1107, Zeke 11-07 15:2x "the text and frame blend into the see-through glow — a SOLID-colour background and
## DIFFERENT contrasting words so the text POPS"): every city card is a SOLID TINTED PANEL inside the hologram now — the
## panel = a deep shade of the board's tint (PANEL_SHADE), the words = the tint's complementary hue, bright (ink_for());
## the frame, fresnel rim, scan lines, sweep + glitch stay hologram light round it. `see_through` = the old glow-only card.
const PANEL_SHADE := 0.22
const PANEL_ALPHA := 0.95
static func material(special := false, additive := false, see_through := false) -> ShaderMaterial:
	if _mat == null:
		for c in CARDS: slot(c[0], c[1], c[2])
		_mat = _make(false, false, true); _special = _make(true); _add = _make(false, true); _clear = _make(false)
		_ensure_atlas()
	if additive: return _add
	if special: return _special
	return _clear if see_through else _mat

## (holofix-1107) a stand-alone board's OWN panel colours: a solid `panel` behind the words, the words in `ink` (both opaque
## colours; pick ones that contrast — contrast() measures). Cached per colour pair: boards sharing colours share a material.
static func panel_material(panel: Color, ink: Color) -> ShaderMaterial:
	material()
	var key := "%s|%s" % [panel.to_html(false), ink.to_html(false)]
	if not _custom.has(key):
		var m := _make(false, false, true)
		m.set_shader_parameter("panel_color", Color(panel.r, panel.g, panel.b, 1.0))
		m.set_shader_parameter("ink_color", Color(ink.r, ink.g, ink.b, 1.0))
		if _vp != null and is_instance_valid(_vp) and not _dirty:
			m.set_shader_parameter("content", _vp.get_texture()); m.set_shader_parameter("has_content", 1.0)
		_custom[key] = m
	return _custom[key]

## (donut-1110) a material of ANOTHER hologram shape (holo_disc.gd) that samples this atlas ("content" + "has_content"):
## it gets the atlas now if it's drawn, and again on every redraw — one atlas for every card in the city
static func adopt(m: ShaderMaterial) -> ShaderMaterial:
	material()
	if not _adopted.has(m): _adopted.append(m)
	if _vp != null and is_instance_valid(_vp) and not _dirty:
		m.set_shader_parameter("content", _vp.get_texture()); m.set_shader_parameter("has_content", 1.0)
	return m

## the panel + word colours a city card gets from its tint (the shader's own rule, mirrored here for tests / Label3Ds)
static func panel_for(tint: Color) -> Color:
	return Color(tint.r * PANEL_SHADE, tint.g * PANEL_SHADE, tint.b * PANEL_SHADE)
static func ink_for(tint: Color) -> Color:
	return Color.from_hsv(fposmod(tint.h + 0.5, 1.0), 0.45, 1.0)

## WCAG contrast ratio of two sRGB colours (1 … 21; ≥ 4.5 = readable body text, ≥ 7 = strong): relative luminance of the
## LINEARISED channels
static func contrast(a: Color, b: Color) -> float:
	var la := a.srgb_to_linear().get_luminance(); var lb := b.srgb_to_linear().get_luminance()
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

## a content card's slot (registers it; the atlas is redrawn once on the next frame if it's new)
static func slot(title: String, sub := "", picture := "") -> int:
	for i in _cards.size():
		if _cards[i][0] == title and _cards[i][1] == sub and _cards[i][2] == picture: return i
	if _cards.size() >= SLOTS:                     # (d7c-hall-1115) FULL: the board shows card 0 instead — counted, never silent
		refused.append(title); push_warning("HoloBoard: atlas full (%d slots) — '%s' shows card 0" % [SLOTS, title]); return 0
	_cards.append([title, sub, picture]); _dirty = true
	if _mat != null: _ensure_atlas()
	return _cards.size() - 1

static var refused: Array = []                    ## titles slot() could not register (the atlas was full): must stay EMPTY (unit/roofgap RG4)
static func card_count() -> int: return _cards.size()
## (d7c-look-1115) the atlas grid INTO a shader's code: COLS_N / ROWS_N (holo_board + holo_disc read the same atlas — one source)
static func grid(code: String) -> String: return code.replace("COLS_N", "%.1f" % COLS).replace("ROWS_N", "%.1f" % ROWS)
static func card(i: int) -> Array: return _cards[i] if i >= 0 and i < _cards.size() else []

## the instance colour for a board: tint + the card in alpha (the kit's / make()'s per-instance channel)
static func color(tint: Color, slot_i: int) -> Color:
	return Color(tint.r, tint.g, tint.b, (float(slot_i) + 0.5) / float(SLOTS))

## a stand-alone hologram box under `parent`: centre `at` (parent-local), `size` (x = width, y = height, z = depth), basis
## `rot`; one MultiMesh instance (one draw), no shadows, drawn ≤ `vis` m. Returns the MultiMeshInstance3D.
## (holofix-1107) `mat` = a material of its own (panel_material(): a stand-alone board with its own panel/ink colours)
static func make(parent: Node3D, at: Vector3, size: Vector3, tint: Color, slot_i: int, rot := Basis(), vis := 300.0, special := false, mat: ShaderMaterial = null) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
	mm.mesh = unit_box(); mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D(rot * Basis.from_scale(size), Vector3.ZERO))
	mm.set_instance_color(0, color(tint, slot_i))
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = mat if mat != null else material(special)
	mi.position = at; mi.name = "HoloBox"
	mi.set_meta("holo_box", Transform3D(rot * Basis.from_scale(size), Vector3.ZERO))   # (aurfix-1114) its volume for the structure-overlap guard (MultiMesh transforms read back as identity headless)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis > 0.0: mi.visibility_range_end = vis; mi.visibility_range_end_margin = vis * 0.08; mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	mi.set_meta("holo_board", true)
	parent.add_child(mi)
	return mi

static var _box: BoxMesh
static func unit_box() -> BoxMesh:
	if _box == null: _box = BoxMesh.new(); _box.size = Vector3.ONE
	return _box

static func _make(special: bool, additive := false, panel := false) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = grid(SHADER).replace("SPECIAL_ON", "1" if special else "0").replace("PANEL_ON", "1" if panel else "0").replace("blend_mix", "blend_add" if additive else "blend_mix")
	var m := ShaderMaterial.new(); m.shader = sh
	m.render_priority = 1                                     # after the city's other see-through things (glass): reads on top
	return m

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
global uniform float city_lights;                 // 0 noon … 1 night (daynight.gd)
uniform sampler2D content : source_color, filter_linear, repeat_disable;
uniform float has_content = 0.0;                  // 0 until the atlas is drawn (or headless): procedural glyph rows instead
uniform vec4 panel_color : source_color = vec4(0.0);   // (holofix-1107) a = 0 ⇒ the panel = a deep shade of the tint
uniform vec4 ink_color : source_color = vec4(0.0);     // a = 0 ⇒ the words = the tint's complementary hue, bright
const int SPECIAL = SPECIAL_ON;
const int PANEL = PANEL_ON;                       // (holofix-1107) 1 ⇒ the card is a SOLID panel with contrasting words
const float COLS = COLS_N;
const float PANEL_SHADE = 0.22;                   // = holo_board.gd PANEL_SHADE
const float PANEL_ALPHA = 0.95;
const float ROWS = ROWS_N;
varying vec3 lp;                                  // local position on the unit box (−0.5 … 0.5)
varying vec3 ln;
varying vec3 scl;
varying float seed;
varying vec4 inst;
varying float gl;                                 // (holo2-1107) 1 while THIS board glitches (rare, random per board)
const float GLITCH_MAX = 0.02;                    // m — the most a glitch slides the box (comfort: no big jumps in stereo)
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
vec3 hsv2rgb(vec3 c) { vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0); return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y); }
vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1.0e-10)), d / (q.x + 1.0e-10), q.x);
}
void vertex() {
	scl = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	lp = VERTEX; ln = NORMAL; inst = COLOR;
	seed = fract(sin(dot(MODEL_MATRIX[3].xz + MODEL_MATRIX[3].yy, vec2(12.9898, 78.233))) * 43758.5453);
	// (holo2-1107) THE GLITCH: ~once every 10 s per board (its own seed), 0.15 s long, a STEPPED sideways hop ≤ 2 cm in the
	// board's own frame (the box has 8 corners: the whole volume steps, the content slices in the fragment)
	gl = step(0.988, h21(vec2(floor(TIME / 0.15), seed * 97.0 + 3.0)));
	VERTEX.x += gl * (h21(vec2(floor(TIME / 0.05), seed)) - 0.5) * 2.0 * GLITCH_MAX / max(scl.x, 0.0001);
}
void fragment() {
	vec3 n = normalize(ln);
	vec3 tint = inst.rgb;
	float slot = floor(inst.a * COLS * ROWS);
	// this face's own 2-D coordinates in metres (q: 0 … fs) — the big faces are the ±Z ones (z = the box's thin axis)
	vec2 q; vec2 fs; float big = 0.0; float back = 0.0;
	if (abs(n.z) > 0.5) { q = vec2(lp.x * scl.x, lp.y * scl.y); fs = scl.xy; big = 1.0; back = step(n.z, 0.0); }
	else if (abs(n.x) > 0.5) { q = vec2(lp.z * scl.z, lp.y * scl.y); fs = scl.zy; }
	else { q = vec2(lp.x * scl.x, lp.z * scl.z); fs = scl.xz; }
	q += fs * 0.5;
	float edge = min(min(q.x, fs.x - q.x), min(q.y, fs.y - q.y));
	float fw = SPECIAL == 1 ? min(0.22, 0.07 * min(fs.x, fs.y)) : 0.12;   // (lobby-1107) a SMALL special box (a 0.95 m title) keeps its words
	float frame = 1.0 - smoothstep(fw * 0.6, fw, edge);
	if (SPECIAL == 1 && min(fs.x, fs.y) > 2.5) frame = max(frame, 1.0 - smoothstep(0.05, 0.1, abs(edge - 0.55)));     // Aurelion: a second inner frame (big boards: 0.55 m in crossed a small one's text)
	// the content card (big faces only), mirrored on the back face so it reads from behind too; a glitch line now and then
	vec2 uv = q / fs; uv.y = 1.0 - uv.y;
	if (back > 0.5) uv.x = 1.0 - uv.x;
	// (holo2-1107) the glitch slices the card in stepped bands (UV space — glued to the board) only while the board glitches
	float gband = floor(uv.y * 9.0);
	uv.x += gl * (h21(vec2(gband, floor(TIME / 0.05) + seed)) - 0.5) * 0.03;
	vec2 inset = vec2(0.04, 0.06);
	vec2 cuv = (uv - inset) / (1.0 - 2.0 * inset);
	// the card only on the big face that FACES you (its outside): seen through the box, the far face's mirrored card doubled it
	float inside = step(0.0, cuv.x) * step(cuv.x, 1.0) * step(0.0, cuv.y) * step(cuv.y, 1.0) * big * (FRONT_FACING ? 1.0 : 0.0);
	vec2 cell = vec2(mod(slot, COLS), floor(slot / COLS));
	vec4 card = texture(content, (cell + clamp(cuv, 0.002, 0.998)) / vec2(COLS, ROWS)) * inside * has_content;
	if (gl > 0.5) {                                // the tiny RGB split — ONLY during a glitch (2 more taps, rarely)
		card.r = texture(content, (cell + clamp(cuv + vec2(0.006, 0.0), 0.002, 0.998)) / vec2(COLS, ROWS)).r * inside * has_content;
		card.b = texture(content, (cell + clamp(cuv - vec2(0.006, 0.0), 0.002, 0.998)) / vec2(COLS, ROWS)).b * inside * has_content;
	}
	// (no atlas: rows of glyph blocks — the old holo-ad look — so a headless capture / first frame still reads as an ad)
	float pitch = clamp(fs.y / 6.0, 0.3, 1.4);
	float row = floor(q.y / pitch); float ry = fract(q.y / pitch);
	float glyph = step(0.45, h21(vec2(floor(q.x / (pitch * 0.62) + TIME * (h21(vec2(row, seed)) - 0.5) * 0.6), row + seed * 31.0)))
		* step(0.2, ry) * step(ry, 0.8) * step(0.5, mod(row, 2.0)) * inside * (1.0 - has_content);
	// hologram life: fine scan lines IN OBJECT SPACE (q = metres on this face of the box, ~7 per metre — never SCREEN_UV /
	// FRAGCOORD: screen-space lines differ per eye and shimmer in VR), a bright band sweeping up, a flicker
	float scan = 0.72 + 0.28 * sin(q.y * 44.0 - TIME * 3.0);
	// (holo2-1107) FRESNEL RIM: a face seen edge-on glows brighter — the box's silhouette lights up like a light volume
	float fres = pow(1.0 - clamp(abs(dot(normalize(NORMAL), VIEW)), 0.0, 1.0), 2.5);
	float sweep = 1.0 - smoothstep(0.0, 0.06, abs(fract(uv.y - TIME * (SPECIAL == 1 ? 0.12 : 0.22) + seed) - 0.5));
	float flick = 0.92 + 0.08 * sin(TIME * 31.0 + seed * 50.0) * sin(TIME * 7.0 + seed * 9.0);
	float lum = max(card.a, glyph);
	vec3 ink = mix(tint, card.rgb * mix(vec3(1.0), tint, 0.35), card.a) * (1.0 + sweep * 0.8);
	float bright = mix(1.4, 2.1, city_lights) * (SPECIAL == 1 ? 1.25 : 1.0);
	vec3 col = tint * 0.10 + ink * lum * bright + tint * frame * bright * 1.2 + tint * fres * bright * 0.9;
	ALBEDO = col * scan * flick;
	float vol = big > 0.5 ? 0.16 : 0.07;                     // the light volume itself: faintly there, see-through
	ALPHA = clamp(vol + lum * 0.82 + frame * 0.9 + sweep * 0.06 * big + fres * 0.35, 0.0, 1.0) * scan * flick * mix(0.88, 0.95, city_lights);
	if (PANEL == 1) {
		// (holofix-1107) THE PANEL: inside the frame, on the face that faces you, a SOLID tinted panel (barely see-through) with
		// the words in a CONTRASTING colour on it — the frame / rim / sweep / scan lines stay hologram light round and over it
		float pin = step(0.0, cuv.x) * step(cuv.x, 1.0) * step(0.0, cuv.y) * step(cuv.y, 1.0) * big * (FRONT_FACING ? 1.0 : 0.0) * (1.0 - frame);
		vec3 pc = panel_color.a > 0.5 ? panel_color.rgb : tint * PANEL_SHADE;
		vec3 ik = ink_color.a > 0.5 ? ink_color.rgb : hsv2rgb(vec3(fract(rgb2hsv(tint).x + 0.5), 0.45, 1.0));
		vec3 pcol = mix(pc * (0.9 + 0.1 * scan), ik * mix(1.0, 1.35, city_lights), lum) * flick + tint * sweep * 0.1;
		ALBEDO = mix(ALBEDO, pcol, pin);
		ALPHA = mix(ALPHA, PANEL_ALPHA, pin);
	}
}
"""

# ---------------------------------------------------------------- the content atlas (one SubViewport, drawn once)
static func _ensure_atlas() -> void:
	if DisplayServer.get_name() == "headless" or _mat == null: return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null: return
	if _vp == null or not is_instance_valid(_vp):
		_vp = SubViewport.new(); _vp.name = "HoloAtlas"
		_vp.size = Vector2i(CELL.x * COLS, CELL.y * ROWS)
		_vp.transparent_bg = true; _vp.disable_3d = true
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		tree.root.add_child.call_deferred(_vp)
		_dirty = true
	if _dirty: _redraw.call_deferred()

static func _redraw() -> void:
	if _vp == null or not is_instance_valid(_vp): return
	_dirty = false
	for c in _vp.get_children(): c.queue_free()
	for i in _cards.size():
		var cd: Array = _cards[i]
		var root := Control.new(); root.position = Vector2((i % COLS) * CELL.x, (i / COLS) * CELL.y); root.size = Vector2(CELL)
		_vp.add_child(root)
		var x0 := 8.0
		if String(cd[2]) != "" and ResourceLoader.exists(cd[2]):
			var tr := TextureRect.new(); tr.texture = load(cd[2]); tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED; tr.position = Vector2(10, 16); tr.size = Vector2(CELL.y - 32, CELL.y - 32)
			root.add_child(tr); x0 = float(CELL.y) - 10.0
		var w := float(CELL.x) - x0 - 8.0
		var t := Label.new(); t.text = String(cd[0]); t.position = Vector2(x0, 20); t.size = Vector2(w, 100)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		t.add_theme_font_size_override("font_size", _fit_size(String(cd[0]), w, 80))
		t.add_theme_color_override("font_color", Color.WHITE)
		root.add_child(t)
		if String(cd[1]) != "":
			var s := Label.new(); s.text = String(cd[1]); s.position = Vector2(x0, 122); s.size = Vector2(w, 54)
			s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; s.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			s.add_theme_font_size_override("font_size", _fit_size(String(cd[1]), w, 36))
			s.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
			root.add_child(s)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var tex := _vp.get_texture()
	for m in [_mat, _special, _add, _clear] + _custom.values() + _adopted:
		(m as ShaderMaterial).set_shader_parameter("content", tex)
		(m as ShaderMaterial).set_shader_parameter("has_content", 1.0)

## the largest font size ≤ `mx` whose text fits `w` px — MEASURED with the font the card draws in (lobby-1107: the old
## "~0.6 em a glyph" guess ran capitals ~20 % past the cell, under the special frame / into the next card: "IGHT & HOLOGRAPH")
static func _fit_size(s: String, w: float, mx: int) -> int:
	var f: Font = ThemeDB.fallback_font
	var wd := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 100).x if f else 0.0
	if wd <= 0.0: return clampi(int(w / maxf(1.0, float(s.length()) * 0.6)), 12, mx)
	return clampi(int(100.0 * w * 0.9 / wd), 12, mx)

## (tests) what the template drew: the cards + whether the atlas exists
static func describe() -> Dictionary:
	return {"cards": _cards.size(), "atlas": _vp != null and is_instance_valid(_vp), "slots": SLOTS}

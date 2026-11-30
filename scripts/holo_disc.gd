extends Node3D
## THE CIRCULAR HOLOGRAM BILLBOARD — the DONUT tower's hole (donut-1110, docket DK-31, Zeke: "put a circular hologram
## billboard in the donut building"). A round hologram SCREEN filling the ring's 32 m hole, facing up and down the avenue
## (the ring's axis, ±Z): it reads from the street (the avenue runs straight at it) and from the avenue's sky lane, which
## flies THROUGH the hole.
##   · THE CARDS: the city's ONE content atlas (holo_board.gd — adopt()), so the words/pictures are the same cards every
##     other board shows; the disc cycles its cards (data: "cards" = [[title, sub, picture], …]) with a crossfade
##   · THE LOOK: holo_board's city card, made round — a SOLID tinted panel (PANEL_SHADE, ~0.95 opaque) with the words in the
##     tint's complementary hue, a glowing double rim, a ring of tick marks turning slowly round the rim (≤ 6 °/s: calm
##     in VR), OBJECT-space scan lines (never screen space: they'd differ per eye), a band sweeping up, a flicker, a rare
##     ≤ 2 cm glitch; unshaded, brighter by night (`city_lights`), no fog haze on the words
##   · BOTH FACES read: from behind the card's u is flipped (never mirrored text)
##   · FLY-THROUGH comfort: the panel fades to a faint see-through glow as you come within FADE_FAR m of it (a solid wall
##     rushing at your face in VR is a flinch) — the cars on the avenue's sky lane pass through it
## COST: ONE draw (one QuadMesh, the circle is cut in the shader), no shadows, no collider (the hole stays a clear swing-
## through: city_big_test CB3's rays), drawn ≤ vis_m. The atlas is shared — no new texture.
const HoloBoard := preload("res://scripts/holo_board.gd")
const MAX_CARDS := 4
const CYCLE_S := 8.0                 ## s a card (the default; data "cycle_s")
const FADE_NEAR := 6.0               ## m — within this the panel is a faint glow only …
const FADE_FAR := 30.0               ## … from here in it fades (a car on the sky lane flies through it)
var radius_m := 14.0
var tint := Color(0.3, 0.9, 1.0)
var vis_m := 600.0
var cycle_s := CYCLE_S
var cards: Array = []                ## [[title, sub, picture]]
var slots: Array = []                ## the atlas slot of each card
var mi: MeshInstance3D
var mat: ShaderMaterial

func setup(c: Dictionary) -> Node3D:
	radius_m = float(c.get("radius_m", radius_m)); vis_m = float(c.get("vis_m", vis_m)); cycle_s = maxf(2.0, float(c.get("cycle_s", CYCLE_S)))
	if c.has("tint"): tint = Color(str(c.tint))
	cards = []
	for cd in c.get("cards", []):
		if cd is Array and cd.size() >= 1 and cards.size() < MAX_CARDS:
			cards.append([str(cd[0]), str(cd[1]) if cd.size() > 1 else "", str(cd[2]) if cd.size() > 2 else ""])
	if cards.is_empty(): cards = [["LUMEN 24H", "ALWAYS ON", ""]]
	name = "HoloDisc_" + str(c.get("id", "disc"))
	return self

func _ready() -> void:
	add_to_group("holo_disc")
	slots = []
	HoloBoard.material()               # the template's default cards FIRST: the city kit's card indices (ROOF_CARDS …) are CARDS rows
	for cd in cards: slots.append(HoloBoard.slot(cd[0], cd[1], cd[2]))
	mat = ShaderMaterial.new(); mat.shader = shader(); mat.render_priority = 1
	var sv := [0.0, 0.0, 0.0, 0.0]
	for i in slots.size(): sv[i] = float(slots[i])
	mat.set_shader_parameter("slots", Vector4(sv[0], sv[1], sv[2], sv[3]))
	mat.set_shader_parameter("n_cards", float(slots.size()))
	mat.set_shader_parameter("cycle_s", cycle_s)
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("fade", Vector2(FADE_NEAR, FADE_FAR))
	HoloBoard.adopt(mat)
	var q := QuadMesh.new(); q.size = Vector2(radius_m * 2.0, radius_m * 2.0)
	mi = MeshInstance3D.new(); mi.name = "Disc"; mi.mesh = q; mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = vis_m; mi.visibility_range_end_margin = vis_m * 0.08
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	mi.set_meta("holo_board", true)
	add_child(mi)

## (tests) what it shows + how it's built
## (aurfix-1114) the disc's drawn volume in its own frame (its quad in the local XY plane) — for the structure-overlap guard
func local_bounds() -> AABB:
	return AABB(Vector3(-radius_m, -radius_m, -0.1), Vector3(radius_m * 2.0, radius_m * 2.0, 0.2))

func describe() -> Dictionary:
	return {"radius_m": radius_m, "cards": cards, "slots": slots, "vis_m": vis_m, "draws": 1, "tint": tint}

static var _shader: Shader
static func shader() -> Shader:
	if _shader == null:
		_shader = Shader.new(); _shader.code = HoloBoard.grid(SHADER)
	return _shader

const SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
global uniform float city_lights;                 // 0 noon … 1 night (daynight.gd)
uniform sampler2D content : source_color, filter_linear, repeat_disable;   // holo_board.gd's atlas (adopt())
uniform float has_content = 0.0;
uniform vec4 slots = vec4(0.0);                   // the cards' atlas slots …
uniform float n_cards = 1.0;                      // … how many
uniform float cycle_s = 8.0;
uniform vec3 tint : source_color = vec3(0.3, 0.9, 1.0);
uniform vec2 fade = vec2(6.0, 30.0);              // m: the panel fades out between these as you come close (fly-through)
const float COLS = COLS_N;                         // = holo_board.gd COLS / ROWS / PANEL_SHADE / PANEL_ALPHA
const float ROWS = ROWS_N;
const float PANEL_SHADE = 0.22;
const float PANEL_ALPHA = 0.95;
const float GLITCH_MAX = 0.02;                    // m
varying vec2 lp;                                  // metres on the disc, centre 0
varying float rad;                                // its radius (m)
varying float seed;
varying float gl;
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
vec3 hsv2rgb(vec3 c) { vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0); return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y); }
vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1.0e-10)), d / (q.x + 1.0e-10), q.x);
}
float card_slot(float i) { return i < 0.5 ? slots.x : (i < 1.5 ? slots.y : (i < 2.5 ? slots.z : slots.w)); }
vec4 card(float slot, vec2 cuv) {
	vec2 cell = vec2(mod(slot, COLS), floor(slot / COLS));
	return texture(content, (cell + clamp(cuv, 0.002, 0.998)) / vec2(COLS, ROWS));
}
void vertex() {
	float sx = length(MODEL_MATRIX[0].xyz);
	lp = VERTEX.xy * sx; rad = abs(VERTEX.x) * sx;           // a quad's corner: |x| = its half size
	seed = fract(sin(dot(MODEL_MATRIX[3].xz + MODEL_MATRIX[3].yy, vec2(12.9898, 78.233))) * 43758.5453);
	gl = step(0.988, h21(vec2(floor(TIME / 0.15), seed * 97.0 + 3.0)));
	VERTEX.x += gl * (h21(vec2(floor(TIME / 0.05), seed)) - 0.5) * 2.0 * GLITCH_MAX / max(sx, 0.0001);
}
void fragment() {
	float R = rad;
	float r = length(lp);
	if (r > R) discard;
	float edge = R - r;                                     // m in from the rim
	// the double rim: a bright outer band + a thin inner line; the tick ring between them turns slowly (≤ 6 °/s)
	float rim = 1.0 - smoothstep(0.25, 0.5, edge);
	float inner = 1.0 - smoothstep(0.04, 0.09, abs(edge - 1.25));
	float ang = atan(lp.y, lp.x) + TIME * 0.1 * (FRONT_FACING ? 1.0 : -1.0);
	float ticks = step(0.55, fract(ang / (6.2831853 / 72.0))) * step(0.6, edge) * step(edge, 1.0);
	float frame = max(rim, inner * 0.8);
	// the card: an inscribed 2:1 rectangle (its corners just inside the inner line), u flipped on the back face
	float cr = R - 1.5;
	vec2 half_sz = vec2(cr * 0.894, cr * 0.447);           // 2:1, diagonal = cr
	vec2 uv = lp / half_sz * 0.5 + 0.5; uv.y = 1.0 - uv.y;
	if (!FRONT_FACING) uv.x = 1.0 - uv.x;
	float gband = floor(uv.y * 9.0);
	uv.x += gl * (h21(vec2(gband, floor(TIME / 0.05) + seed)) - 0.5) * 0.03;
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	// the cycle: card i for cycle_s, the last 0.8 s crossfading into the next
	float ph = TIME / cycle_s + seed * 3.0;
	float i0 = mod(floor(ph), max(n_cards, 1.0)); float i1 = mod(i0 + 1.0, max(n_cards, 1.0));
	float xf = smoothstep(1.0 - 0.8 / cycle_s, 1.0, fract(ph));
	vec4 c0 = card(card_slot(i0), uv); vec4 c1 = card(card_slot(i1), uv);
	float lum = mix(c0.a, c1.a, xf) * inside * has_content;
	// hologram life (OBJECT space: lp = metres on the disc)
	float scan = 0.72 + 0.28 * sin(lp.y * 44.0 - TIME * 3.0);
	float sweep = 1.0 - smoothstep(0.0, 0.06, abs(fract((lp.y / (2.0 * R) + 0.5) - TIME * 0.18 + seed) - 0.5));
	float flick = 0.92 + 0.08 * sin(TIME * 31.0 + seed * 50.0) * sin(TIME * 7.0 + seed * 9.0);
	float bright = mix(1.4, 2.1, city_lights);
	// the panel (inside the inner line): a deep shade of the tint, the words in the complementary hue
	float pin = smoothstep(1.3, 1.4, edge);
	vec3 pc = tint * PANEL_SHADE;
	vec3 ik = hsv2rgb(vec3(fract(rgb2hsv(tint).x + 0.5), 0.45, 1.0));
	vec3 pcol = mix(pc * (0.9 + 0.1 * scan), ik * mix(1.0, 1.35, city_lights), lum) * flick + tint * sweep * 0.1;
	vec3 rcol = (tint * 0.1 + tint * frame * bright * 1.2 + tint * ticks * bright * 0.8) * scan * flick;
	ALBEDO = mix(rcol, pcol, pin);
	float ra = clamp(0.16 + frame * 0.9 + ticks * 0.7, 0.0, 1.0) * scan * flick;
	// fly-through: close in, the panel thins to a faint glow (the rim stays)
	float near = smoothstep(fade.x, fade.y, length(VERTEX));
	ALPHA = mix(ra, mix(0.12 + lum * 0.3, PANEL_ALPHA, near), pin);
}
"""

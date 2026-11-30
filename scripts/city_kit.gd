extends RefCounted
## CITY KIT (Zeke 10-29: the city ×8 — "PERFORMANCE IS A HARD CONSTRAINT", Quest-over-PC at 72–90 fps). Every static
## piece of a district goes through here: pieces are BATCHED per (mesh, material, 110 m cell) into ONE MultiMesh each
## (one draw call per batch, frustum-culled + distance-hidden per cell), and every collider is a SIMPLE shape (box /
## cylinder / 8-point convex) on ONE StaticBody3D per district, added through shape owners (no node per shape).
## Few unique materials, shared by every district (static cache below). Colours ride the MultiMesh instance colour;
## the facade shader reads the instance ALPHA as the facade STYLE:
##   1.0 glass curtain wall · 0.75 punched windows (the old city's look) · 0.5 Kowloon (dense small windows, mixed light)
##   0.25 brick + cornices (the police-chase district) · 0.0 no windows (bare concrete/steel)
## Meshes are unit-sized (box 1³ centred, cylinder Ø1 × 1 centred, twisted prism 1³ centred) — the instance basis scales them.
const HoloBoard := preload("res://scripts/holo_board.gd")
const STYLE_GLASS := 1.0
const STYLE_PUNCHED := 0.75
const STYLE_KOWLOON := 0.5
const STYLE_BRICK := 0.25
const STYLE_OLDSTONE := 0.1                ## (city5b-1114) the Town Hall: tall narrow lancet windows (2 floors), string courses
const STYLE_PLAIN := 0.0
## (d7c-look-1115) SURFACE styles: windowless (below the window ladder: plain in the far stand-in) but drawn with a scanned CC0
## texture by the kit facade — a floor/wall gets a real material in the facade batch it already shares (no new draw). OLD STONE
## (windowed) gets the sandstone too. Ranges in the shader: (0.004, 0.014] travertine · (0.014, 0.027] wood · (0.027, 0.04]
## marble · (0.04, 0.0625] sandstone. Textures: textures/<name>/SOURCE.md (Poly Haven / ambientCG, CC0). Guard: standin_lod SL7.
const SURF_TRAVERTINE := 0.008
const SURF_WOOD := 0.02
const SURF_MARBLE := 0.035
const SURF_SANDSTONE := 0.05
const SURF_TEX := {"sandstone": [3.0, 0.38], "marble": [2.4, 0.36], "wood": [1.6, 0.04], "travertine": [2.0, 0.62]}   ## m per tile, linear mean luminance
const TWIST := 1.3962634            ## the twisted tower's turn, base → top (80°)
const TWIST_SEG := 10

var root: Node3D
var body: StaticBody3D
var cell := 110.0                   ## m — batch cell (culling granularity)
var cell_origin := Vector3.ZERO     ## where the cell grid starts (a huge cell + an origin far outside = ONE batch per material)
var vis_end := 0.0                  ## m — cells hidden beyond this (0 = never; fog hides ~400 m+ anyway)
var _batches := {}                  ## key -> {mesh, mat, xf: [], col: [], shadow, vis}
var shapes := 0                     ## colliders added (tests / report)
var made := {}                      ## batch key -> its MultiMeshInstance3D (after flush; city_cars.gd hides one car's instance)
var last_slot := []                 ## [batch key, instance index] of the last _add (city_cars.gd)
var pieces := 0

static var _meshes := {}
static var _mats := {}

## body_in_tree = false (bootchunks-1106): the body is made OUT of the tree and goes in with attach_body() once every shape is on it.
## In the tree, each create_shape_owner rebuilt the body's whole Jolt compound — O(n²): Kowloon's ~2,000 shapes grew its chunks
## 3 → 101 ms. (The same fix regfix-1105 gave the Cars body.)
func _init(parent: Node3D, nm: String, surface := "concrete", body_in_tree := true) -> void:
	root = Node3D.new(); root.name = nm; parent.add_child(root)
	body = StaticBody3D.new(); body.name = nm + "Solid"; body.set_meta("surface", surface); body.set_meta("city", true)
	if body_in_tree: root.add_child(body)

## the body into the tree at the index it would have had (root's first child) — before flush(), so nothing else came between
func attach_body() -> void:
	if body.get_parent() == null: root.add_child(body); root.move_child(body, 0)

# ---------------------------------------------------------------- shared meshes + materials
static func mesh(kind: String) -> Mesh:
	if _meshes.has(kind): return _meshes[kind]
	var m: Mesh
	match kind:
		"box": m = BoxMesh.new()
		"cyl":
			var c := CylinderMesh.new(); c.top_radius = 0.5; c.bottom_radius = 0.5; c.height = 1.0; c.radial_segments = 20; c.rings = 1; m = c
		"pole":
			var c := CylinderMesh.new(); c.top_radius = 0.5; c.bottom_radius = 0.5; c.height = 1.0; c.radial_segments = 6; c.rings = 1
			c.cap_top = false; c.cap_bottom = false; m = c
		"twist": m = _twist_mesh()
	_meshes[kind] = m
	return m

## (kitdrip-1109) a MODEL piece (an imported GLB, e.g. the kit's sci-fi door) batched like any other: its first mesh under the key
## "glb:<path>"; add it with material "model" ⇒ the batch keeps the model's OWN textured materials (no override, the instance
## colour unused). → the key, or "" if the file has no mesh.
static func model_mesh(path: String) -> String:
	var key := "glb:" + path
	if _meshes.has(key): return key
	var ps := load(path) as PackedScene
	if ps == null: return ""
	var inst := ps.instantiate()
	var found := inst.find_children("*", "MeshInstance3D", true, false)
	var m: Mesh = (found[0] as MeshInstance3D).mesh if not found.is_empty() else null
	inst.free()
	if m == null: return ""
	_meshes[key] = m
	return key

## a square prism (1 × 1 × 1, centred) turned TWIST about +Y from bottom to top, TWIST_SEG flat-shaded segments
static func _twist_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]
	for s in TWIST_SEG:
		var y0 := -0.5 + float(s) / TWIST_SEG; var y1 := -0.5 + float(s + 1) / TWIST_SEG
		var a0 := TWIST * float(s) / TWIST_SEG; var a1 := TWIST * float(s + 1) / TWIST_SEG
		for k in 4:
			var c0: Vector2 = corners[k]; var c1: Vector2 = corners[(k + 1) % 4]
			var p00 := Vector3(c0.x, y0, c0.y).rotated(Vector3.UP, a0); var p10 := Vector3(c1.x, y0, c1.y).rotated(Vector3.UP, a0)
			var p01 := Vector3(c0.x, y1, c0.y).rotated(Vector3.UP, a1); var p11 := Vector3(c1.x, y1, c1.y).rotated(Vector3.UP, a1)
			var mid := (p00 + p11) * 0.5; var out := Vector3(mid.x, 0, mid.z).normalized()
			for tri in [[p00, p01, p10], [p10, p01, p11]]:       # Godot's FRONT faces wind CLOCKWISE seen from outside:
				var g: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])   # the right-hand normal must point INWARD
				if g.dot(out) > 0.0: tri = [tri[0], tri[2], tri[1]]; g = -g
				var n := -g.normalized()
				for p in tri: st.set_normal(n); st.add_vertex(p)
	for cap in [[-0.5, 0.0, -1.0], [0.5, TWIST, 1.0]]:
		var ps := []
		for c in corners: ps.append(Vector3(c.x, cap[0], c.y).rotated(Vector3.UP, cap[1]))
		for tri in [[ps[0], ps[1], ps[2]], [ps[0], ps[2], ps[3]]]:
			var g: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
			if g.y * cap[2] > 0.0: tri = [tri[0], tri[2], tri[1]]
			for p in tri: st.set_normal(Vector3(0, cap[2], 0)); st.add_vertex(p)
	return st.commit()

## the twisted prism's segment k as 8 points (unit), for its convex collider
static func twist_seg_points(k: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for e in [k, k + 1]:
		var y := -0.5 + float(e) / TWIST_SEG; var a := TWIST * float(e) / TWIST_SEG
		for c in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
			pts.append(Vector3(c.x, y, c.y).rotated(Vector3.UP, a))
	return pts

## (DK-96) the registry material a kit look IS (a door leaf of "glass" is tempered glass, "steel" is mild steel …)
const REGISTRY_OF := {"concrete": "concrete", "asphalt": "asphalt", "steel": "steel_mild", "glass": "glass_tempered", "car": "steel_mild",
	"facade": "concrete", "facade_round": "concrete", "facade_twist": "concrete"}
static func registry_of(kind: String) -> String:
	return str(REGISTRY_OF.get(kind, kind if load("res://scripts/materials.gd").known(kind) else "concrete"))

static func mat(kind: String) -> Material:
	if _mats.has(kind): return _mats[kind]
	var m: Material
	match kind:
		"facade": m = _facade(0)
		"facade_round": m = _facade(1)
		"facade_twist": m = _facade(2)
		"concrete": m = _std(0.9, 0.0)
		"steel": m = _std(0.45, 0.6)
		"asphalt": m = _std(0.95, 0.0)
		"glass": m = _std(0.08, 0.35)
		"car":
			m = _std(0.35, 0.25)
		"neon":
			var sh := Shader.new()
			sh.code = "shader_type spatial;\nrender_mode unshaded, shadows_disabled;\nglobal uniform float city_lights;\nvoid fragment() { ALBEDO = COLOR.rgb * mix(1.1, 2.2, city_lights); }\n"
			var s := ShaderMaterial.new(); s.shader = sh; m = s
		"holo": m = _holo()
		"holobox": m = HoloBoard.material(false)          # (city1-1107) the ONE hologram billboard template (holo_board.gd)
		"holobox_special": m = HoloBoard.material(true)
		"water":
			var w := StandardMaterial3D.new(); w.albedo_color = Color(0.05, 0.09, 0.12); w.roughness = 0.06; w.metallic = 0.3; m = w
	_mats[kind] = m
	return m

static func _std(rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true; m.albedo_color = Color.WHITE
	m.roughness = rough; m.metallic = metal
	return m

## (flicker-1112) ANTI-ALIASED WINDOWS, shared by every window shader that draws the grid from a coordinate (city_kit facade,
## city.gd's core, the skyline stand-in). Before this a window was a hard step() of fract(u / bay): a far facade's 1–3 px
## windows were sampled, not covered — as the camera moved they blinked in and out, and the per-cell lit pick flipped with
## them (Bee + Zeke 11-11: "the windows flicker while swinging"; measured, harness flicker.sh). Now:
##  · win_pulse() = the EXACT box filter of the periodic window pulse over this pixel's footprint (the pulse's antiderivative
##    differenced over ±½ fwidth): crisp when a window spans many pixels, its coverage average when it's sub-pixel;
##  · win_far() = how sub-pixel the CELL is (0 near … 1 a cell ≤ ~2 px): the caller blends the per-cell lit pick toward the
##    lit FRACTION there, so a far facade glows at its average instead of sparkling.
##  fwidth is per REAL pixel under foveated (VRS) shading (city2.gd's vrs_rate: a coarse tile would fade windows early).
const WIN_AA := """
global uniform float vrs_on;
global uniform sampler2DArray vrs_map;
float win_rate(vec2 suv, int view) {
	if (vrs_on < 0.5) return 1.0;
	ivec3 sz = textureSize(vrs_map, 0);
	float c = texelFetch(vrs_map, ivec3(clamp(ivec2(suv * vec2(sz.xy)), ivec2(0), sz.xy - 1), min(view, sz.z - 1)), 0).r;
	return exp2(floor(c * 2.0 + 0.1));
}
float win_P(float x, float a, float b) { return floor(x) * (b - a) + clamp(fract(x), a, b) - a; }
float win_pulse(float x, float a, float b, float fw) {
	float h = max(fw, 1e-4) * 0.5;
	return clamp((win_P(x + h, a, b) - win_P(x - h, a, b)) / (2.0 * h), 0.0, 1.0);
}
float win_far(float fwx, float fwy) { return clamp(max(fwx, fwy) * 3.0 - 0.4, 0.0, 1.0); }
"""

## windows from position (no textures): floors from WORLD height (every building's floors line up), bays from the
## piece's OWN surface coordinate (box face / cylinder arc / un-twisted face) so rotated + round + twisted towers get
## straight window grids. mapping 0 box, 1 cylinder, 2 twisted prism.
## (d7c-look-1115) THE FACADE STYLES, ONE SOURCE: the kit facade AND the skyline stand-in (city_skyline.gd) paste this block, so a
## style added here draws its windows in BOTH. Before, city5b-1114 added OLD STONE (0.1) to the kit only: the stand-in fell
## through to "plain" and City Hall lost every window the moment the stand-in took over (Zeke VR 11-14 22:39 "only City Hall").
## Needs in scope: float st (style), vec3 wpos, float side. Guard: harness unit/standin_lod_unit SL1/SL2.
const STYLE_SWITCH := """	float fh = 3.6; float bay = 3.0; vec4 wb = vec4(0.28, 0.86, 0.14, 0.86); float lit = 0.62;
	vec3 glass = vec3(0.07, 0.09, 0.13); vec3 litc = vec3(1.0, 0.78, 0.48); float band = 0.0;
	if (st > 0.875) { fh = 3.8; bay = 1.6; wb = vec4(0.06, 0.96, 0.05, 0.95); lit = 0.7; glass = vec3(0.05, 0.1, 0.15); litc = vec3(0.85, 0.9, 1.0); }
	else if (st > 0.625) { }
	else if (st > 0.375) { fh = 2.9; bay = 2.3; wb = vec4(0.3, 0.8, 0.2, 0.8); lit = 0.5; }
	else if (st > 0.125) { fh = 3.4; bay = 2.6; wb = vec4(0.2, 0.84, 0.24, 0.76); lit = 0.66; glass = vec3(0.06, 0.06, 0.07);
		band = step(fract(wpos.y / (fh * 5.0)), 0.06); }
	else if (st > 0.0625) { fh = 7.2; bay = 4.2; wb = vec4(0.12, 0.9, 0.36, 0.64); lit = 0.55; glass = vec3(0.05, 0.045, 0.04);
		litc = vec3(1.0, 0.7, 0.4); band = step(fract(wpos.y / (fh * 3.0)), 0.04); }   // (city5b-1114) OLD STONE: tall narrow lancets, string courses
	else { side = 0.0; }"""

static func _facade(mapping: int) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
const int MAPPING = %d;
const float TWIST = %f;
global uniform float city_lights;   // 0 noon … 1 night (daynight.gd): fewer + dimmer lit windows by day
uniform sampler2D tex_sandstone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_marble : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_wood : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_travertine : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tex_tile = vec4(3.0, 2.4, 1.6, 2.0);   // m per tile: sandstone, marble, wood, travertine
uniform vec4 tex_mean = vec4(0.38, 0.36, 0.04, 0.62);   // their linear mean luminance (the texture adds detail, the colour stays)
varying vec3 wpos;
varying vec3 lpos;
varying vec3 lnrm;
varying flat vec3 scl;   // (flicker-1112) FLAT: per-instance constants (an interpolated origin can land either side of
varying flat vec2 org;   //  floor(org × 0.37) per pixel — a building at x = 0 had its whole lit pattern re-hashed per pixel)
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lpos = VERTEX; lnrm = NORMAL;
	scl = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	org = MODEL_MATRIX[3].xz;
}
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
WIN_AA_HERE
void fragment() {
	vec3 base = COLOR.rgb; float st = COLOR.a;
	vec3 n = normalize(lnrm);
	vec3 p = lpos;
	if (MAPPING == 2) { float a = -TWIST * (p.y + 0.5); p.xz = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * p.xz;
		n.xz = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * n.xz; }
	float side = step(abs(n.y), 0.5);
	float u; float face;
	if (MAPPING == 1) { u = atan(p.z, p.x) * scl.x * 0.5; face = 3.0; }
	else { bool xf = abs(n.x) > abs(n.z); u = xf ? p.z * scl.z : p.x * scl.x; face = xf ? sign(n.x) * 37.0 : sign(n.z) * 71.0; }
STYLE_HERE
	float RATE = win_rate(SCREEN_UV, int(VIEW_INDEX));
	float fwy = fwidth(wpos.y / fh) / RATE; float fwx = fwidth(u / bay) / RATE;
	float win = side * win_pulse(wpos.y / fh, wb.x, wb.y, fwy) * win_pulse(u / bay + 0.5, wb.z, wb.w, fwx) * step(3.2, wpos.y);
	vec2 id = vec2(floor(u / bay + 0.5) + face, floor(wpos.y / fh)) + floor(org * 0.37);
	float r = h21(id);
	float thr = mix(max(lit, 0.9), lit, city_lights);
	float lon = mix(step(thr, r), 1.0 - thr, win_far(fwx, fwy));      // sub-pixel cells: the lit FRACTION, not a pick
	if (st > 0.375 && st < 0.625) litc = mix(vec3(1.0, 0.72, 0.42), mix(vec3(0.6, 0.85, 1.0), vec3(1.0, 0.45, 0.75), step(0.85, h21(id + 7.0))), step(0.6, h21(id + 3.0)));
	vec3 wall = base * (side > 0.5 ? 1.0 : 0.55) * (1.0 - band * 0.35);
	// (d7c-look-1115) the SURFACE styles + OLD STONE: a scanned CC0 texture on the face's own metres (planar on its main axis)
	vec3 an = abs(normalize(lnrm)); vec3 pm = lpos * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec2 tuv = (an.y > an.x && an.y > an.z) ? pm.xz : ((an.x > an.z) ? pm.zy : pm.xy);
	tuv += org * 0.13;
	vec2 tdx = dFdx(tuv); vec2 tdy = dFdy(tuv);
	float rough = 0.85;
	if (st > 0.004 && st <= 0.125) {
		vec4 tex; float tile; float mean;
		if (st > 0.04) { tile = tex_tile.x; mean = tex_mean.x; tex = textureGrad(tex_sandstone, tuv / tile, tdx / tile, tdy / tile); }
		else if (st > 0.027) { tile = tex_tile.y; mean = tex_mean.y; tex = textureGrad(tex_marble, tuv / tile, tdx / tile, tdy / tile); rough = 0.25; }
		else if (st > 0.014) { tile = tex_tile.z; mean = tex_mean.z; tex = textureGrad(tex_wood, tuv / tile, tdx / tile, tdy / tile); rough = 0.55; }
		else { tile = tex_tile.w; mean = tex_mean.w; tex = textureGrad(tex_travertine, tuv / tile, tdx / tile, tdy / tile); rough = 0.6; }
		float lum = dot(tex.rgb, vec3(0.2126, 0.7152, 0.0722));
		wall *= mix(1.0, clamp(lum / max(mean, 0.005), 0.25, 2.0), 0.85);   // the scan's pattern (luminance), the design's colour
	}
	ALBEDO = mix(wall, glass, win);
	ROUGHNESS = mix(rough, 0.12, win);
	METALLIC = win * 0.4;
	EMISSION = win * lon * litc * 0.9 * mix(0.15, 1.0, city_lights);
}
""" % [mapping, TWIST]
	sh.code = sh.code.replace("WIN_AA_HERE", WIN_AA).replace("STYLE_HERE", STYLE_SWITCH)
	var m := ShaderMaterial.new(); m.shader = sh
	var i := 0; var tile := Vector4(); var mean := Vector4()
	for nm in SURF_TEX:                                   # (d7c-look-1115) the surface textures (one load each, shared)
		m.set_shader_parameter("tex_" + nm, load("res://textures/%s/diff.jpg" % nm))
		tile[i] = SURF_TEX[nm][0]; mean[i] = SURF_TEX[nm][1]; i += 1
	m.set_shader_parameter("tex_tile", tile); m.set_shader_parameter("tex_mean", mean)
	return m

## HOLO ADS (Lumen 11-01, "younger cyberpunk"): a thin box drawn see-through + unshaded (additive vanished in the day fog) — a frame, rows of glyph blocks
## that scroll (shop text at a distance), a soft scanline drifting up, a slow shimmer; colour = the instance colour.
## The panel's own face coordinates (its two longest axes, in metres) so every size gets the same glyph pitch.
## Dimmer by day (city_lights). No collider ever: webs pass through to the wall behind.
static func _holo() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
global uniform float city_lights;
varying vec2 fc;
varying vec2 fs;
varying flat float seed;   // (flicker-1112) flat: a per-panel constant
void vertex() {
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 p = VERTEX * s;
	// the panel's face = its two longest local axes (y is always one: the panels stand upright)
	if (s.x > s.z) { fc = vec2(p.x, p.y); fs = vec2(s.x, s.y); } else { fc = vec2(p.z, p.y); fs = vec2(s.z, s.y); }
	seed = fract(sin(dot(MODEL_MATRIX[3].xz, vec2(12.9898, 78.233))) * 43758.5453);
}
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 q = fc + fs * 0.5;                                   // 0 … size (m)
	float edge = min(min(q.x, fs.x - q.x), min(q.y, fs.y - q.y));
	float frame = 1.0 - smoothstep(0.08, 0.16, edge);
	float pitch = clamp(fs.y / 7.0, 0.3, 1.2);                // ~3 text rows + gaps per panel
	float row = floor(q.y / pitch); float ry = fract(q.y / pitch);
	float speed = (h21(vec2(row, seed)) - 0.5) * 0.6;
	float cx = floor(q.x / (pitch * 0.62) + TIME * speed);
	float glyph = step(0.42, h21(vec2(cx, row + seed * 31.0))) * step(0.2, ry) * step(ry, 0.8) * step(0.5, mod(row, 2.0));
	float logo = 1.0 - smoothstep(0.0, 0.08, abs(length(q - vec2(fs.x * 0.2, fs.y * 0.62)) - fs.y * 0.18));
	float scan = 0.65 + 0.35 * smoothstep(0.0, 0.5, abs(fract(q.y * 0.35 - TIME * 0.25) - 0.5));
	float shimmer = 0.9 + 0.1 * sin(TIME * 7.0 + seed * 40.0);
	float inside = step(0.16, edge);
	float a = clamp(frame + inside * (0.22 + glyph * 0.65 + logo * 0.75), 0.0, 1.0) * scan * shimmer;
	vec3 deep = COLOR.rgb * 0.08 + vec3(0.01, 0.015, 0.03);   // the panel's dark ground (reads against a bright day sky)
	ALBEDO = mix(deep, COLOR.rgb * mix(1.35, 1.8, city_lights), smoothstep(0.2, 0.6, a));
	ALPHA = clamp(0.62 + a * 0.38, 0.0, 1.0) * mix(0.85, 0.92, city_lights);
}
"""
	var m := ShaderMaterial.new(); m.shader = sh
	return m

# ---------------------------------------------------------------- pieces
## a box: centre (City-local), size, colour (alpha = facade style), material, solid?, rotation
## `cell_at` (t7d2-draws-1118): batch into the cell of that point instead of the piece's own (one feature = one cell, see _add_in)
func box(c: Vector3, size: Vector3, col: Color, material := "concrete", solid := true, rot := Basis(), shadow := true, vis := -1.0, cell_at = null) -> void:
	# (fix9cworld-1126) a MIRRORED rot (det < 0, e.g. a dressing frame built from a run's left normal) draws a MultiMesh box inside
	# out — Godot flips culling per MeshInstance3D, not per instance: see-through benches/planters. The box is symmetric: un-mirror.
	if rot.determinant() < 0.0: rot = rot * Basis.from_scale(Vector3(1, 1, -1))
	_add("box", material, Transform3D(rot * Basis.from_scale(size), c), col, shadow, vis, cell_at)
	if solid: add_box_shape(c, size, rot)

## a box from a to b (a beam / cable / rail): thickness t (square section), or w × h
func beam(a: Vector3, b: Vector3, t: float, col: Color, material := "steel", solid := true, shadow := true, vis := -1.0, h := -1.0) -> void:
	var d := b - a; var L := d.length()
	if L < 1e-4: return
	var z := d / L
	var up := Vector3.UP if abs(z.y) < 0.95 else Vector3.RIGHT
	var x := up.cross(z).normalized(); var y := z.cross(x)
	box((a + b) * 0.5, Vector3(t, t if h < 0.0 else h, L), col, material, solid, Basis(x, y, z), shadow, vis)

## a vertical cylinder: base-centre-to-top, radius
func cyl(c: Vector3, r: float, h: float, col: Color, material := "concrete", solid := true, shadow := true, vis := -1.0, kind := "cyl") -> void:
	_add(kind, material, Transform3D(Basis.from_scale(Vector3(r * 2.0, h, r * 2.0)), c), col, shadow, vis)
	if solid:
		var s := CylinderShape3D.new(); s.radius = r; s.height = h
		_shape(s, Transform3D(Basis(), c))

## a pole/cable cylinder from a to b (6-sided, no caps)
func pole(a: Vector3, b: Vector3, r: float, col: Color, material := "steel", solid := false, shadow := false, vis := 220.0, cell_at = null) -> void:
	var d := b - a; var L := d.length()
	if L < 1e-4: return
	var y := d / L
	var x := (Vector3.FORWARD if abs(y.z) < 0.9 else Vector3.RIGHT).cross(y).normalized(); var z := x.cross(y)
	_add("pole", material, Transform3D(Basis(x * r * 2.0, y * L, z * r * 2.0), (a + b) * 0.5), col, shadow, vis, cell_at)
	if solid: add_box_shape((a + b) * 0.5, Vector3(r * 2.0, L, r * 2.0), Basis(x, y, z))

## a twisted tower: centre, footprint w, height h, base yaw
func twisted(c: Vector3, w: float, h: float, yaw: float, col: Color) -> void:
	var b := Basis(Vector3.UP, yaw)
	_add("twist", "facade_twist", Transform3D(b * Basis.from_scale(Vector3(w, h, w)), c), col, true, -1.0)
	for k in TWIST_SEG:
		var s := ConvexPolygonShape3D.new()
		var pts := twist_seg_points(k)
		for i in pts.size(): pts[i] = pts[i] * Vector3(w, h, w)
		s.points = pts
		_shape(s, Transform3D(b, c))

## collision only
func add_box_shape(c: Vector3, size: Vector3, rot := Basis()) -> void:
	var s := BoxShape3D.new(); s.size = size
	_shape(s, Transform3D(rot, c))

func _shape(s: Shape3D, xf: Transform3D) -> void:
	var o := body.create_shape_owner(body)
	body.shape_owner_add_shape(o, s); body.shape_owner_set_transform(o, xf)
	shapes += 1

func _add(mesh_kind: String, material: String, xf: Transform3D, col: Color, shadow: bool, vis: float, cell_at = null) -> void:
	_add_in(xf.origin if cell_at == null else cell_at, mesh_kind, material, xf, col, shadow, vis)

## _add with the batch CELL chosen by `cell_at` instead of the piece's own origin (DK-62 rb: every piece of one construction
## site lands in the same shared cell batch, so a site never splits across two cells' ranges)
func _add_in(cell_at: Vector3, mesh_kind: String, material: String, xf: Transform3D, col: Color, shadow: bool, vis: float) -> void:
	# (draw calls: every distinct range splits a batch — quantise to 3 classes: detail 220 m, mid 400 m, the district's)
	if vis > 0.0: vis = 220.0 if vis < 250.0 else (400.0 if vis < 450.0 else -1.0)
	var cx := int(floor((cell_at.x - cell_origin.x) / cell)); var cz := int(floor((cell_at.z - cell_origin.z) / cell))
	var key := "%s|%s|%d|%d|%s|%s" % [mesh_kind, material, cx, cz, shadow, vis]
	if not _batches.has(key): _batches[key] = {"mesh": mesh_kind, "mat": material, "xf": [], "col": [], "shadow": shadow, "vis": vis, "cx": cx, "cz": cz}
	var bt: Dictionary = _batches[key]
	last_slot = [key, bt.xf.size()]
	bt.xf.append(xf); bt.col.append(col)
	pieces += 1

## (rbsky-1112) a FAR-ONLY piece: drawn from `begin` m out to the kit's 400 m detail range, never nearer — the batched stand-in
## of a moving part that only exists as its own node up close (sky_entrance.gd's doors: 11 doors were 22 draws from the gallery
## skywalk; their shut-pose stand-ins share ONE batch per material for every door in the cell). No shadow, no collider.
## `cell_at` (DK-62 rb): batch into the cell of that point instead of the piece's own origin (a crane jib's pieces stay together)
func add_far(mesh_kind: String, material: String, xf: Transform3D, col: Color, begin: float, cell_at = null) -> void:
	var at: Vector3 = xf.origin if cell_at == null else cell_at
	var cx := int(floor((at.x - cell_origin.x) / cell)); var cz := int(floor((at.z - cell_origin.z) / cell))
	var key := "%s|%s|%d|%d|false|far%d" % [mesh_kind, material, cx, cz, int(begin)]
	if not _batches.has(key): _batches[key] = {"mesh": mesh_kind, "mat": material, "xf": [], "col": [], "shadow": false, "vis": 400.0, "begin": begin, "cx": cx, "cz": cz}
	var bt: Dictionary = _batches[key]
	bt.xf.append(xf); bt.col.append(col)
	pieces += 1

## (tests, aurbase-1114) set before a build ⇒ every batch keeps its pieces' transforms as meta "pieces_local" (the headless dummy
## renderer returns an identity for every MultiMesh instance transform: a test can't read them back from the MultiMesh)
static var keep_pieces := false
## build every batch (call once, after all pieces): → number of MultiMeshInstance3D made
func flush() -> int:
	var n := 0
	for key in _batches:
		var bt: Dictionary = _batches[key]
		var centre := Vector3((bt.cx + 0.5) * cell + cell_origin.x, 0, (bt.cz + 0.5) * cell + cell_origin.z)
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
		mm.mesh = mesh(bt.mesh); mm.instance_count = bt.xf.size()
		for i in bt.xf.size():
			var xf: Transform3D = bt.xf[i]
			mm.set_instance_transform(i, Transform3D(xf.basis, xf.origin - centre))
			mm.set_instance_color(i, bt.col[i])
		var mi := MultiMeshInstance3D.new(); mi.multimesh = mm
		if keep_pieces: mi.set_meta("pieces_local", bt.xf.map(func(x): return Transform3D(x.basis, x.origin - centre)))
		if bt.mat != "model": mi.material_override = mat(bt.mat)     # (kitdrip-1109) a model batch keeps its own materials
		mi.name = "%s%s_%s_%d_%d" % ["far_" if bt.get("begin", 0.0) > 0.0 else "", bt.mesh, bt.mat, bt.cx, bt.cz]
		mi.position = centre
		if not bt.shadow: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ve: float = bt.vis if bt.vis >= 0.0 else vis_end
		if ve > 0.0: mi.visibility_range_end = ve; mi.visibility_range_end_margin = ve * 0.08
		# (perf-1105, the 8 ms plan step 3 "no hard pop") the DETAIL classes (220 / 400 m) cross-fade over their margin: Godot draws
		# a batch see-through only while it's inside that band (measured on the Mobile renderer: 1.0 → 0.84 → 0.6 → 0.35 → 0
		# across 95–130 m for a 100 m / 20 m range, custom shader with no ALPHA write). The district class needs none: past
		# city.gd FAR_M the skyline stand-in, drawn the same, takes over under it.
		if ve > 0.0 and ve < 450.0: mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if bt.get("begin", 0.0) > 0.0: mi.visibility_range_begin = bt.begin; mi.visibility_range_begin_margin = bt.begin * 0.08   # (rbsky-1112) add_far
		root.add_child(mi); Solid.decor(mi)
		made[key] = mi
		n += 1
	_batches.clear()
	return n

# ---------------------------------------------------------------- merged meshes for MOVING parts (city_movers.gd)
## the movers' clock: the WALL clock (every peer agrees with no traffic); tests shift it with t_add
static var t_add := 0.0                 ## tests: shift every mover's clock (s)

static func now() -> float: return Time.get_unix_time_from_system() + t_add

## one ArrayMesh from boxes [[Transform3D (basis carries the size), Color], ...] with vertex colours
static func boxes_mesh(list: Array) -> ArrayMesh:
	var src: Array = (mesh("box") as BoxMesh).surface_get_arrays(0)
	var sv: PackedVector3Array = src[Mesh.ARRAY_VERTEX]; var sn: PackedVector3Array = src[Mesh.ARRAY_NORMAL]; var si: PackedInt32Array = src[Mesh.ARRAY_INDEX]
	var v := PackedVector3Array(); var n := PackedVector3Array(); var c := PackedColorArray(); var idx := PackedInt32Array()
	for it in list:
		var xf: Transform3D = it[0]; var col: Color = it[1]
		var base := v.size()
		var nb := xf.basis.inverse().transposed()
		for i in sv.size():
			v.append(xf * sv[i]); n.append((nb * sn[i]).normalized()); c.append(col)
		for i in si: idx.append(base + i)
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = n; arr[Mesh.ARRAY_COLOR] = c; arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

static func bx(c: Vector3, s: Vector3, col: Color, rot := Basis()) -> Array: return [Transform3D(rot * Basis.from_scale(s), c), col]

## a beam a → b as a box item (square section t)
static func bm(a: Vector3, b: Vector3, t: float, col: Color) -> Array:
	var d := b - a; var L := d.length(); var z := d / maxf(L, 1e-5)
	var up := Vector3.UP if abs(z.y) < 0.95 else Vector3.RIGHT
	var x := up.cross(z).normalized(); var y := z.cross(x)
	return [Transform3D(Basis(x, y, z) * Basis.from_scale(Vector3(t, t, L)), (a + b) * 0.5), col]

## a triangular lattice boom along +X from x0 to x1 (bottom chords at z ±w, top chord at height h), panels every `step`
static func lattice(list: Array, x0: float, x1: float, w: float, h: float, step: float, t: float, col: Color) -> void:
	var bl := Vector3(0, 0, -w); var br := Vector3(0, 0, w); var tp := Vector3(0, h, 0)
	for ch in [bl, br, tp]: list.append(bm(Vector3(x0, 0, 0) + ch, Vector3(x1, 0, 0) + ch, t, col))
	var x := x0; var k := 0
	while x < x1 - 0.01:
		var xn: float = min(x + step, x1)
		var a := Vector3(x, 0, 0); var b := Vector3(xn, 0, 0)
		list.append(bm(a + bl, a + br, t * 0.7, col))
		if k % 2 == 0: list.append(bm(a + bl, b + tp, t * 0.6, col)); list.append(bm(a + br, b + tp, t * 0.6, col))
		else: list.append(bm(a + tp, b + bl, t * 0.6, col)); list.append(bm(a + tp, b + br, t * 0.6, col))
		x = xn; k += 1

static func mesh_node(parent: Node3D, list: Array, material := "steel", shadow := true, vis := 480.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.mesh = boxes_mesh(list); mi.material_override = mat(material)
	if not shadow: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis > 0.0: mi.visibility_range_end = vis; mi.visibility_range_end_margin = vis * 0.08
	if vis > 0.0 and vis < 450.0: mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF   # (perf-1105) see flush()
	parent.add_child(mi); Solid.decor(mi)
	return mi

static func body_box(body: CollisionObject3D, c: Vector3, s: Vector3, rot := Basis()) -> void:
	var sh := BoxShape3D.new(); sh.size = s
	var o := body.create_shape_owner(body); body.shape_owner_add_shape(o, sh); body.shape_owner_set_transform(o, Transform3D(rot, c))

## move a kinematic mover (AnimatableBody3D, sync_to_physics): its NODE transform only catches up after the physics step,
## so the commanded pose is kept as meta "cmd_xf" (global) — web anchors ride THAT (web_sling._follow_anchors), i.e. where
## the collider is at the end of this step, not a frame or two behind (10-29 CB6: 18 cm of lag at 7 m/s)
static var frozen := OS.get_environment("IRIS_NO_CITY_MOVERS") == "1"    ## (A/B perf) movers built but never stepped

## how often a mover far from the local camera bothers to move (ticks): full rate within 300 m, every 6th to 600 m,
## every 30th beyond (it's fogged out — and there's no camera at all on the server, whose copies nobody rides)
static func mover_every(n: Node3D) -> int:
	var cam := n.get_viewport().get_camera_3d() if n.is_inside_tree() else null
	if cam == null: return 30
	var d := cam.global_position.distance_to(n.global_position)
	return 1 if d < 300.0 else (6 if d < 600.0 else 30)

static func kin_move(b: Node3D, local_xf: Transform3D) -> void:
	b.transform = local_xf
	var p := b.get_parent() as Node3D
	b.set_meta("cmd_xf", p.global_transform * local_xf if p else local_xf)

static func smooth(x: float) -> float:
	x = clamp(x, 0.0, 1.0); return x * x * (3.0 - 2.0 * x)


extends RefCounted
## REALISTIC ROADS AS PAINTED PIECES (roads-1107; Zeke 11-06 22:23–22:37, lumen_docket.md "ROADS"): "the roads are plain
## solid YELLOW straight lines only — make them look like ACTUAL roads", built from road PIECES the way real roads are
## (straight, left/right turn, T, 4-way …), AMERICAN style: right-hand traffic, yellow centre lines (double solid, or a
## single dashed yellow where passing is allowed), white dashed lane lines, white edge / parking-lane lines, continental
## crosswalks + stop bars at every intersection approach, turn arrows in the approach lanes. Sizes per MUTCD (the same
## constants as RoadKit: 10 cm lines, 3 m dashes / 9 m gaps, 60 cm crosswalk bars; stop bar 45 cm, 1.2 m before the
## crosswalk; lane lines go SOLID for the last 6 m before a stop bar).
##
## The city's streets already exist (the asphalt slab + the sidewalk blocks of city.gd / city_big.gd), so a piece here is
## a PAINTED ROAD SURFACE laid over a street's footprint: a 1 × 1 quad scaled to the piece, drawn by ONE shader that
## computes the asphalt (grain, patches, tyre wear) and every marking from the piece's own metres — no textures (crisp at
## any distance: every line is box-filtered by its pixel footprint, so a far dash fades to its average instead of
## shimmering). ALL the pieces of a network are ONE MultiMesh = ONE draw call, no shadow pass (flat paint casts nothing).
##
## PIECES (local frame: +X along the road, +Z across; right-hand traffic ⇒ +X-bound lanes are on the +Z side):
##   STRAIGHT   L × W: centre line, lane lines, edge/parking lines; flags: an intersection APPROACH at −X / +X end
##              (a 4-way or a T — never a plain bend)
##              (crosswalk + stop bar across the lanes that arrive there + solid lane lines + optional arrows)
##   CROSS      4-way junction box (plain asphalt — US junction boxes are unpainted)
##   TEE        T junction box: open −X, +X, +Z; the closed −Z side keeps its edge line
##   CORNER     90° turn (left OR right — the same piece rotated): open −X and +Z; every line follows the bend
## Network = a list of streets (axis-aligned centre lines with widths/lane plans); `grid()` finds where they meet, picks
## CROSS / TEE / CORNER by the arms that exist, splits each street into STRAIGHT pieces between the junctions, and marks
## the approach ends. Visual only: the slab / sidewalk colliders under it are untouched.
const RoadKit := preload("res://scripts/kit/road_kit.gd")
enum { STRAIGHT, CROSS, TEE, CORNER }
const F_APPROACH_NEG := 1        ## the −X end meets a junction (crosswalk + stop bar for the −X-bound lanes)
const F_APPROACH_POS := 2        ## the +X end …
const F_ARROWS := 4              ## turn arrows in the approach lanes (2 lanes a direction: left lane ↰, right lane ↑)
const F_PARK := 8                ## a parking lane each side (the edge line sits at W/2 − park)
## centre styles (custom.a bits 4–5)
const C_DOUBLE := 0              ## double solid yellow (no passing)
const C_DASHED := 1              ## single dashed yellow (passing allowed — a quiet two-lane street)
const C_NONE := 2
const C_MEDIAN := 3              ## a DIVIDED road: a solid yellow left-edge line each side of the median (c0 = median half + gap)
const PARK_W := 2.3              ## m — a US parking lane is 7–8 ft
const CROSSWALK := 3.0           ## m (along the road) — 10 ft
const STOP_GAP := 1.2            ## m stop bar → crosswalk (4 ft)
const SOLID_APPROACH := 6.0      ## m of solid lane line before a stop bar (Lumen's blocks are short: the rest stays dashed)
const MIN_ARROW_LEN := 22.0      ## a piece shorter than this gets no arrows (they'd crowd the crosswalks; Lumen's blocks: 25.5 m)

static var _mat: ShaderMaterial
static var _quad: PlaneMesh

## the one material (shared by every network)
static func material() -> ShaderMaterial:
	if _mat: return _mat
	var sh := Shader.new(); sh.code = SHADER
	_mat = ShaderMaterial.new(); _mat.shader = sh
	return _mat

static func _mesh() -> PlaneMesh:
	if _quad == null:
		_quad = PlaneMesh.new(); _quad.size = Vector2(1, 1)
	return _quad

## piece record: {type, c (Vector3 centre, y = paint height), yaw, L, W, flags, center, lanes, c0, outer}
##   c0    m from the centre line to where the first lane starts (0 ⇒ 0.15: just past the yellow) — a median's half + gap
##   outer m from the piece's side to the edge line (0 ⇒ PARK_W with F_PARK, else 0.3) — a parking lane or a shoulder
static func piece(type: int, c: Vector3, yaw: float, l: float, w: float, flags := 0, center := C_DOUBLE, lanes := 1, c0 := 0.0, outer := 0.0) -> Dictionary:
	return {"type": type, "c": c, "yaw": yaw, "L": l, "W": w, "flags": flags, "center": center, "lanes": lanes, "c0": c0, "outer": outer}

## pieces → ONE MultiMeshInstance3D (one draw, no shadow). custom = (type, L, W, bits: flags | center << 4 | lanes << 6 |
## c0 in dm << 8 | outer in dm << 16) — exact in a float (< 2^24)
static func build(pieces: Array, nm := "Roads") -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true
	mm.mesh = _mesh(); mm.instance_count = pieces.size()
	for i in pieces.size():
		var p: Dictionary = pieces[i]
		var b := Basis(Vector3.UP, float(p.yaw)) * Basis.from_scale(Vector3(float(p.L), 1.0, float(p.W)))
		mm.set_instance_transform(i, Transform3D(b, p.c))
		var bits := int(p.flags) | (int(p.center) << 4) | (int(p.lanes) << 6) | (clampi(roundi(float(p.get("c0", 0.0)) * 10.0), 0, 255) << 8) \
			| (clampi(roundi(float(p.get("outer", 0.0)) * 10.0), 0, 255) << 16)
		mm.set_instance_custom_data(i, Color(float(p.type), float(p.L), float(p.W), float(bits)))
	var mi := MultiMeshInstance3D.new(); mi.name = nm; mi.multimesh = mm; mi.material_override = material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi

## ---------------------------------------------------------------- the network: streets → pieces
## street: {axis "x" (runs along world X at z = at) | "z" (runs along world Z at x = at), at, from, to (from < to), W,
##          lanes (a direction), park (bool), center (C_*), y (paint height; or a Callable(x, z) → y via `ytop`)}
## Returns {pieces: [...], junctions: [{at: Vector2(x, z), type, arms}], counts: {type: n}}
static func grid(streets: Array, ytop: Callable) -> Dictionary:
	var pieces := []
	var junctions := []
	var cuts := {}                                     # street index -> [[s0, s1], …] (the junction boxes along it, its own coord)
	for i in streets.size(): cuts[i] = []
	const EPS := 0.6
	for i in streets.size():
		var a: Dictionary = streets[i]
		if a.axis != "x": continue
		for j in streets.size():
			var b: Dictionary = streets[j]
			if b.axis != "z": continue
			var x: float = b.at; var z: float = a.at
			var hx: float = float(b.W) * 0.5; var hz: float = float(a.W) * 0.5   # the box: x ± hx (b's width), z ± hz (a's width)
			if x < float(a.from) - EPS or x > float(a.to) + EPS or z < float(b.from) - EPS or z > float(b.to) + EPS: continue
			var arms := {"W": x - hx > float(a.from) + EPS, "E": x + hx < float(a.to) - EPS,
				"N": z - hz > float(b.from) + EPS, "S": z + hz < float(b.to) - EPS}
			var n := 0
			for k in arms: if arms[k]: n += 1
			if n < 2: continue
			var jt := CROSS
			var yaw := 0.0; var lx := hx * 2.0; var wz := hz * 2.0
			if n == 3:
				jt = TEE
				var closed := ""
				for k in arms: if not arms[k]: closed = k
				# canonical TEE: closed −Z (N). Rotations: local −Z → world {N: 0, E: −90°, S: 180°, W: +90°}
				yaw = {"N": 0.0, "E": -PI * 0.5, "S": PI, "W": PI * 0.5}[closed]
			elif n == 2:
				if (arms.W and arms.E) or (arms.N and arms.S): continue      # a straight run through (no junction)
				jt = CORNER
				# canonical CORNER: open −X (W) + +Z (S). Rotating by k·90° about +Y maps W→S→E→N→W
				var open := ""
				for k in ["W", "S", "E", "N"]: if arms[k]: open += k
				yaw = {"WS": 0.0, "SE": PI * 0.5, "EN": PI, "WN": -PI * 0.5}.get(open, 0.0)
			if absf(sin(yaw)) > 0.5: var t := lx; lx = wz; wz = t           # local X runs along world Z: swap the box sides
			var y := float(ytop.call(x, z))
			var thru: Dictionary = a if absf(sin(yaw)) < 0.5 else b         # the street along the piece's local X
			var jf := F_PARK if (jt != CROSS and bool(thru.get("park", false))) else 0
			pieces.append(piece(jt, Vector3(x, y, z), yaw, lx, wz, jf, int(thru.get("center", C_DOUBLE)), int(thru.get("lanes", 1))))
			junctions.append({"at": Vector2(x, z), "type": jt, "arms": arms})
			var stop := jt != CORNER                      # a plain bend has no crosswalk / stop bar
			if arms.W or arms.E: cuts[i].append([x - hx, x + hx, stop])
			if arms.N or arms.S: cuts[j].append([z - hz, z + hz, stop])
	# the straight runs between the junction boxes
	for i in streets.size():
		var s: Dictionary = streets[i]
		var cs: Array = cuts[i]; cs.sort_custom(func(p, q): return p[0] < q[0])
		var runs := []                                   # [s0, s1, junction at s0?, junction at s1?]
		var s0: float = s.from; var j0 := false
		for c in cs:
			if c[0] - s0 > 0.5: runs.append([s0, c[0], j0, bool(c[2])])
			s0 = c[1]; j0 = bool(c[2])
		if float(s.to) - s0 > 0.5: runs.append([s0, float(s.to), j0, false])
		for r in runs:
			var l: float = r[1] - r[0]; var m: float = (r[0] + r[1]) * 0.5
			var flags := (F_PARK if bool(s.get("park", false)) else 0)
			# along x: local +X = world +X (yaw 0); along z: local +X = world +Z (yaw −90°)
			if r[2]: flags |= F_APPROACH_NEG
			if r[3]: flags |= F_APPROACH_POS
			if int(s.get("lanes", 1)) >= 2 and l >= MIN_ARROW_LEN and (r[2] or r[3]): flags |= F_ARROWS
			var c := Vector3(m, 0, s.at) if s.axis == "x" else Vector3(s.at, 0, m)
			c.y = float(s.y) if s.has("y") else float(ytop.call(c.x, c.z))
			pieces.append(piece(STRAIGHT, c, 0.0 if s.axis == "x" else -PI * 0.5, l, float(s.W), flags, int(s.get("center", C_DOUBLE)), int(s.get("lanes", 1)),
				float(s.get("c0", 0.0)), float(s.get("outer", 0.0))))
	var counts := {}
	for p in pieces: counts[p.type] = int(counts.get(p.type, 0)) + 1
	return {"pieces": pieces, "junctions": junctions, "counts": counts}

## ---------------------------------------------------------------- the shader
const SHADER := """
shader_type spatial;
render_mode cull_disabled;
// roads-1107: every marking computed from the piece's own metres (see road_paint.gd). Lines are BOX-FILTERED by their
// pixel footprint (cov / dash): crisp up close, fade to their average far off — no mips, no shimmer.
uniform vec3 asphalt : source_color = vec3(0.19, 0.19, 0.2);
uniform vec3 patch_col : source_color = vec3(0.13, 0.13, 0.14);
uniform vec3 white : source_color = vec3(0.86, 0.86, 0.82);
uniform vec3 yellow : source_color = vec3(0.88, 0.66, 0.12);
varying vec2 lp;          // piece-local metres (x along, y across)
varying vec4 cd;          // type, L, W, bits
varying vec3 wp;

void vertex() {
	cd = INSTANCE_CUSTOM;
	lp = VERTEX.xz * vec2(cd.y, cd.z);
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float h21(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
// coverage of the band |d| < hw over a pixel footprint fw (exact box filter)
float cov(float d, float hw, float fw) {
	fw = max(fw, 1e-4);
	return clamp(min(d + fw * 0.5, hw) - max(d - fw * 0.5, -hw), 0.0, fw) / fw;
}
// coverage of dashes (on for `on` m of every `per` m, starting at 0) over [x − fw/2, x + fw/2]
float dashI(float x, float on, float per) { return floor(x / per) * on + min(mod(x, per), on); }
float dash(float x, float on, float per, float fw) {
	fw = max(fw, 1e-4);
	return (dashI(x + fw * 0.5, on, per) - dashI(x - fw * 0.5, on, per)) / fw;
}
// band coverage along x: inside [a, b]
float span(float x, float a, float b, float fw) { return cov(x - (a + b) * 0.5, (b - a) * 0.5, fw); }
// 2-D SDF coverage (d < 0 inside)
float fill(float d) { float f = max(fwidth(d), 1e-4); return clamp(0.5 - d / f, 0.0, 1.0); }
float sdBox(vec2 p, vec2 b) { vec2 d = abs(p) - b; return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0); }
float sdTri(vec2 p, float w, float l) {   // a head pointing +x: base at x = 0 (half-width w), tip at x = l (a bound, not exact)
	return max(-p.x, (abs(p.y) - w * (1.0 - p.x / l)) * l / sqrt(l * l + w * w));
}
// a lane arrow (x along travel, tip toward +x), MUTCD-ish 5 m: straight (kind 0) or LEFT turn (kind 1, left = −y here)
float arrow(vec2 p, int kind) {
	float d;
	if (kind == 0) {
		d = min(sdBox(p - vec2(-1.0, 0.0), vec2(1.6, 0.11)), sdTri(p - vec2(0.6, 0.0), 0.5, 1.6));
	} else {
		d = sdBox(p - vec2(-1.2, 0.0), vec2(1.3, 0.11));                       // the stem
		d = min(d, sdBox(p - vec2(-0.01, -0.45), vec2(0.11, 0.56)));           // the bend toward the left
		d = min(d, sdTri(vec2(-(p.y + 0.9), p.x + 0.01), 0.5, 1.3));           // the head pointing −y
	}
	return fill(d);
}

void fragment() {
	int type = int(cd.x + 0.5);
	float L = cd.y, W = cd.z;
	int bits = int(cd.w + 0.5);
	int flags = bits & 15;
	int center = (bits >> 4) & 3;
	int lanes = max((bits >> 6) & 3, 1);
	float c0 = float((bits >> 8) & 255) * 0.1;
	float outer = float((bits >> 16) & 255) * 0.1;
	if (c0 <= 0.0) c0 = 0.15;
	float hw = W * 0.5;
	float park = (flags & 8) != 0 ? 2.3 : 0.0;
	float edge = hw - (outer > 0.0 ? outer : (park > 0.0 ? park : 0.3));   // the solid white edge / parking-lane line
	float lw = (edge - c0) / float(lanes);                     // travel lane width
	vec2 p = lp;
	float fx = fwidth(p.x), fy = fwidth(p.y);

	// ---- the asphalt (world space so pieces join seamlessly)
	float n1 = vnoise(wp.xz * 0.35), n2 = vnoise(wp.xz * 2.7 + 7.0), n3 = vnoise(wp.xz * 0.06 + 3.0);
	float far = clamp(fwidth(wp.x) * 3.0, 0.0, 1.0);           // fine grain fades out with distance
	vec3 col = asphalt * (0.9 + 0.12 * n1 + mix(0.1 * (n2 - 0.5), 0.0, far));
	col = mix(col, patch_col, smoothstep(0.62, 0.66, n3) * 0.6);   // repaired patches
	float rough = 0.92;
	float wet = 0.0;
	float paint = 0.0; vec3 pc = white;

	// along/across for the line model: straight = (x, y); corner = (arc length, radial offset)
	vec2 q = p;
	bool lined = type == 0 || type == 3;
	if (type == 3) {   // CORNER: open −X and +Z; arcs about the (−L/2, +W/2) corner
		vec2 c = vec2(-L * 0.5, W * 0.5);
		vec2 r = p - c;
		float rho = length(r);
		float r0 = W * 0.5;
		q = vec2(atan(r.x, -r.y) * r0, r0 - rho);               // across: +y on the outer side of the −X arm (matches straight)
		fx = fwidth(q.x); fy = fwidth(q.y);
	}
	if (lined) {
		float x = q.x, y = q.y;
		float xs = type == 0 ? x + L * 0.5 : x;                 // dash phase from the piece start
		// how far before each approach end the lines stop (the stop bar) — straight pieces only
		float stopN = (type == 0 && (flags & 1) != 0) ? -L * 0.5 + 4.65 : -1e5;
		float stopP = (type == 0 && (flags & 2) != 0) ? L * 0.5 - 4.65 : 1e5;
		float inLines = span(x, stopN, stopP, fx);
		// centre
		float yel = 0.0;
		if (center == 0) yel = max(cov(y - 0.11, 0.05, fy), cov(y + 0.11, 0.05, fy));
		else if (center == 1) yel = cov(y, 0.06, fy) * dash(xs, 3.0, 12.0, fx);
		else if (center == 3) yel = max(cov(y - (c0 - 0.12), 0.06, fy), cov(y + (c0 - 0.12), 0.06, fy));   // divided: left edges
		yel *= inLines;
		// lane lines (dashed; solid for the last 6 m of an approach)
		float wl = 0.0;
		for (int k = 1; k < lanes; k++) {
			float o = c0 + lw * float(k);
			float solidZone = max(span(x, stopP - 6.0, stopP, fx) * step(0.0, y), span(x, stopN, stopN + 6.0, fx) * step(y, 0.0));
			float d = mix(dash(xs, 3.0, 12.0, fx), 1.0, solidZone);
			wl = max(wl, max(cov(y - o, 0.05, fy), cov(y + o, 0.05, fy)) * d);
		}
		// edge / parking lines (solid; parking lines stop at the stop bar, edge lines run to the crosswalk)
		float el = max(cov(y - edge, 0.06, fy), cov(y + edge, 0.06, fy)) * inLines;
		wl = max(wl * inLines, el);
		if (type == 0) {
			// approach at +X end: +X-bound lanes are on +y. Crosswalk [L/2 − 3, L/2], stop bar 1.2 m before it.
			for (int e = 0; e < 2; e++) {
				if ((flags & (e == 0 ? 1 : 2)) == 0) continue;
				float sgn = e == 0 ? -1.0 : 1.0;
				float xe = x * sgn;                                     // +: toward that end
				float cw = span(xe, L * 0.5 - 3.0, L * 0.5 - 0.15, fx);
				// continental bars: 0.6 m bars along the road, 0.6 m gaps, centred on the road
				float bars = dash(y + 0.3, 0.6, 1.2, fy) * span(y, -hw + 0.35, hw - 0.35, fy);
				wl = max(wl, cw * bars);
				// the stop bar across the arriving lanes (the side that travels toward this end: sgn·y > 0)
				float sb = span(xe, L * 0.5 - 3.0 - 1.2 - 0.45, L * 0.5 - 3.0 - 1.2, fx) * span(y * sgn, 0.05, edge + 0.06, fy);
				wl = max(wl, sb);
				// arrows, 7 m back from the stop bar, in each arriving lane
				if ((flags & 4) != 0 && lanes >= 2) {
					vec2 ap = vec2(xe - (L * 0.5 - 3.0 - 1.2 - 7.0), y * sgn);   // travel = +x, lanes at +y (left lane = nearest the centre)
					for (int k = 0; k < lanes; k++) {
						float lc = c0 + lw * (float(k) + 0.5);
						vec2 lp2 = vec2(ap.x, ap.y - lc);
						// left lane: LEFT turn (left of travel = toward the centre = −y here)
						wl = max(wl, arrow(lp2, k == 0 ? 1 : 0));
					}
				}
			}
		}
		// tyre wear: two darker bands per travel lane
		float wear = 0.0;
		for (int k = 0; k < lanes; k++) {
			float lc = c0 + lw * (float(k) + 0.5);
			wear = max(wear, max(cov(abs(y) - lc - 0.85, 0.35, fy), cov(abs(y) - lc + 0.85, 0.35, fy)));
		}
		col *= 1.0 - 0.1 * wear;
		paint = max(yel, wl);
		pc = yel > wl ? yellow : white;
	}
	if (type == 2) {   // TEE: the closed −y side keeps its edge line
		float el = cov(p.y + edge, 0.06, fy);
		paint = el; pc = white;
	}
	float worn = 0.78 + 0.22 * vnoise(wp.xz * 1.9 + 11.0);
	col = mix(col, pc * worn, paint);
	ALBEDO = col;
	ROUGHNESS = mix(rough, 0.7, paint);
	SPECULAR = 0.35;
}
"""

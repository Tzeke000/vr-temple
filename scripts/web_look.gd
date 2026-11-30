extends RefCounted
## WEB LOOKS (Zeke 10-25: "see what you can find that looks like REAL webs … more realistic"). Cheap, VR-friendly:
##   STRAND  = three thin fibres TWISTED round each other (a braided line, like real multi-fibre silk / Insomniac's web
##             lines), drawn along a SAGGING curve: slack rope hangs in a parabola (the catenary's small-sag form — sag
##             depth d from the slack s: arc ≈ L + 8d²/3L ⇒ d = √(3·L·s/8)), a loaded rope runs almost straight. One
##             indexed ArrayMesh per strand (DK-60; was an ImmediateMesh), 3 × ≤18 rings × 4 sides (≈ 430 tris), rebuilt only
##             while it's visible (and, for hanging strands, only when it moved — web_strands.gd _same_draw).
##             Shader: translucent milky white, a soft sheen that moves with the view (silk's glint), faint banding along the
##             fibres; the tube WIDENS with distance to ≥ ~1 px (a 4 mm line is sub-pixel past ~5 m and would shimmer in VR).
##   BLOB    = a flattened lumpy splat + radial threads (a web-ball impact), one shared mesh, per-instance fade.
##   BALL    = a small white wad in flight.
## No textures, no lights, no shadows — every look here is unshaded-ish so it reads in the dark city too.

const FIBRES := 3
const SIDES := 4
const FIBRE_R := 0.0022          ## m — one fibre
const BUNDLE_R := 0.0030         ## m — how far the fibres sit off the centre line
const TWIST_PER_M := 2.2         ## turns per metre (a braided look)
const PX_ANGLE := 0.0011         ## rad — the tube is never thinner than this angle (≈ 1.1 px on a Quest 3 at ~20 px/°)

static var _strand_mat: ShaderMaterial
static var _blob_mat: ShaderMaterial
static var _blob_mesh: ArrayMesh
static var _ball_mesh: SphereMesh

const STRAND_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, shadows_disabled, specular_disabled, ambient_light_disabled;
uniform float px_angle = 0.0011;
uniform vec4 tint : source_color = vec4(0.94, 0.95, 1.0, 1.0);
instance uniform float fade = 1.0;
varying float v_band;
void vertex() {
	// VERTEX = the fibre's centre point, NORMAL = its radial direction, UV2.x = its true radius
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = length(wp - CAMERA_POSITION_WORLD);
	float r = max(UV2.x, d * px_angle);
	VERTEX += NORMAL * r;
	v_band = UV.y;
}
void fragment() {
	float rim = 1.0 - abs(dot(NORMAL, VIEW));
	float band = 0.85 + 0.15 * sin(v_band * 140.0);              // faint fibre banding along the line
	vec3 wn = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float lit = 0.5 + 0.5 * clamp(wn.y * 0.5 + 0.5, 0.0, 1.0);            // sky-lit top, a darker underside (reads on bright walls)
	vec3 wr = reflect(-(INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz, wn);
	float sheen = pow(clamp(wr.y * 0.5 + 0.5, 0.0, 1.0), 8.0);            // silk's glint where it catches the sky
	ALBEDO = tint.rgb * band * lit;
	EMISSION = tint.rgb * (0.10 + 0.6 * sheen + 0.15 * rim) * lit;
	ALPHA = clamp((0.7 + 0.25 * rim) * fade, 0.0, 1.0);
}
"""

const BLOB_SHADER := """
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, shadows_disabled, specular_disabled, ambient_light_disabled;
uniform vec4 tint : source_color = vec4(0.93, 0.94, 0.98, 1.0);
instance uniform float fade = 1.0;
instance uniform float elastic = 0.0;      // 0 STICKY (milky, glossy goo) · 1 ELASTIC (pale-cyan translucent rubber, ring ripples)
instance uniform float net = 0.0;          // 1 = the EXTRA-LARGE ball's NET: radial spokes + concentric rings, open between
varying vec3 lp;
void vertex() { lp = VERTEX; }
void fragment() {
	float rim = 1.0 - abs(dot(NORMAL, VIEW));
	vec3 sticky = vec3(0.97, 0.96, 0.90);                                   // a warm milky white
	vec3 rubber = vec3(0.74, 0.92, 1.00);                                   // pale cyan
	vec3 col = mix(sticky, rubber, elastic) * tint.rgb;
	float r = length(lp.xy) / max(length(vec2(1.0)), 0.001);
	float ring = 0.5 + 0.5 * sin(length(lp.xy) * 260.0);                    // elastic: fine concentric ripples (stretched rubber)
	float gloss = pow(rim, 3.0);                                            // sticky: a wet sheen at the rim
	float shade = 0.8 + 0.2 * COLOR.r;
	ALBEDO = col * shade * mix(1.0, 0.85 + 0.15 * ring, elastic);
	EMISSION = col * (0.22 + 0.3 * rim + gloss * (1.0 - elastic) * 0.5);
	float a = mix(0.85 - 0.25 * rim, 0.55 + 0.2 * ring, elastic);          // rubber is more see-through
	if (net > 0.5) {
		// NET: 16 spokes + rings every ~4 cm (in the unscaled blob's units) — only the threads are drawn
		float ang = atan(lp.y, lp.x);
		float spoke = 1.0 - smoothstep(0.0, 0.10, abs(fract(ang / 6.28318 * 16.0) - 0.5) * 2.0 - 0.80);
		float rr = length(lp.xy) * 40.0;
		float circ = 1.0 - smoothstep(0.0, 0.12, abs(fract(rr) - 0.5) * 2.0 - 0.78);
		float thread = max(spoke, circ);
		if (thread < 0.2) discard;
		a *= thread;
	}
	ALPHA = clamp(a * fade * COLOR.a, 0.0, 1.0);
}
"""
static func strand_material() -> ShaderMaterial:
	if _strand_mat == null:
		var sh := Shader.new(); sh.code = STRAND_SHADER
		_strand_mat = ShaderMaterial.new(); _strand_mat.shader = sh
		_strand_mat.set_shader_parameter("px_angle", PX_ANGLE)
	return _strand_mat

static func blob_material() -> ShaderMaterial:
	if _blob_mat == null:
		var sh := Shader.new(); sh.code = BLOB_SHADER
		_blob_mat = ShaderMaterial.new(); _blob_mat.shader = sh
	return _blob_mat

## a strand node (top-level, world space). update_strand() draws it.
static func make_strand(parent: Node) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.top_level = true
	mi.mesh = ArrayMesh.new()                 # (DK-60) indexed, rebuilt from packed arrays — was an ImmediateMesh (4 calls/vertex)
	mi.material_override = strand_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 2.0
	mi.add_to_group("decor"); parent.add_child(mi)
	mi.global_transform = Transform3D()
	return mi

## from → to; slack = how much longer the rope is than the gap (m, 0 = taut); alpha 0..1; twist0 = phase (animates a
## fading strand). The sag hangs along gravity (perpendicular to the line). floor_y (10-30): slack rope LIES on a floor at
## that height instead of sagging through it (a web stuck to the ground, Zeke 10-29 "it goes through the ground").
## the lowest point of the strand's centre line update_strand draws (tests: does it go under the floor?)
static func lowest_y(from: Vector3, to: Vector3, slack := 0.0, floor_y := -INF) -> float:
	var span := from.distance_to(to)
	if span < 0.02: return minf(from.y, to.y)
	var dir := (to - from) / span
	var down := Vector3.DOWN - dir * Vector3.DOWN.dot(dir)
	down = down.normalized() if down.length() > 0.05 else Vector3.ZERO
	var sag: float = minf(sqrt(3.0 * span * max(slack, 0.0) / 8.0) + span * 0.0025, span * 0.6)
	var lo := INF
	for k in 41:
		var t := k / 40.0
		lo = minf(lo, maxf((from.lerp(to, t) + down * (4.0 * sag * t * (1.0 - t))).y, floor_y))
	return lo

static func update_strand(mi: MeshInstance3D, from: Vector3, to: Vector3, slack := 0.0, alpha := 1.0, twist0 := 0.0, floor_y := -INF) -> void:
	# (DK-60, Zeke VR 11-08 "lag after many webs") the SAME strand as before — FIBRES × (n_seg+1) rings × SIDES, each ring
	# vertex on the fibre's centre line with its outward normal (the shader pushes it out by uv2.x = FIBRE_R) — but INDEXED:
	# each ring vertex is computed once (was 6× per quad, through 4 ImmediateMesh calls each), the triangle list is cached per
	# n_seg. Measured ~400 µs → see --nettest=webmany "one strand redraw".
	var am := mi.mesh as ArrayMesh
	if am == null: am = ArrayMesh.new(); mi.mesh = am
	am.clear_surfaces()
	var span := from.distance_to(to)
	if span < 0.02 or alpha <= 0.01:
		mi.visible = false; return
	mi.visible = true
	mi.set_instance_shader_parameter("fade", alpha)
	var dir := (to - from) / span
	var down := Vector3.DOWN - dir * Vector3.DOWN.dot(dir)
	down = down.normalized() if down.length() > 0.05 else Vector3.ZERO
	var sag: float = sqrt(3.0 * span * max(slack, 0.0) / 8.0) + span * 0.0025          # + a hair of sag even when taut
	sag = min(sag, span * 0.6)
	var n_seg: int = clampi(int(span * 1.2) + 4, 4, 18)
	var side := dir.cross(Vector3.UP); if side.length() < 0.1: side = dir.cross(Vector3.RIGHT)
	side = side.normalized(); var up := side.cross(dir).normalized()
	var nv: int = FIBRES * (n_seg + 1) * SIDES
	var verts := PackedVector3Array(); verts.resize(nv)
	var norms := PackedVector3Array(); norms.resize(nv)
	var uvs := PackedVector2Array(); uvs.resize(nv)
	var uv2s := PackedVector2Array(); uv2s.resize(nv); uv2s.fill(Vector2(FIBRE_R, 0.0))
	var w := 0
	for f in FIBRES:
		var ph0: float = TAU * f / FIBRES + twist0
		for k in n_seg + 1:
			var t := float(k) / n_seg
			var c: Vector3 = from.lerp(to, t) + down * (4.0 * sag * t * (1.0 - t))
			if c.y < floor_y: c.y = floor_y
			var ph: float = ph0 + TAU * TWIST_PER_M * span * t
			var p: Vector3 = c + (side * cos(ph) + up * sin(ph)) * BUNDLE_R * (0.35 + 0.65 * sin(PI * clamp(t * 6.0, 0.0, 1.0)))   # fibres meet at the ends
			var uv := Vector2(0.0, t * span)
			for s in SIDES:
				var a: float = TAU * s / SIDES + ph
				verts[w] = p; norms[w] = side * cos(a) + up * sin(a); uvs[w] = uv
				w += 1
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_NORMAL] = norms; arr[Mesh.ARRAY_TEX_UV] = uvs; arr[Mesh.ARRAY_TEX_UV2] = uv2s
	arr[Mesh.ARRAY_INDEX] = _strand_indices(n_seg)
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

static var _strand_idx := {}
## the triangle list of a strand with n_seg segments (the order the old ImmediateMesh emitted: per fibre, per segment, per side)
static func _strand_indices(n_seg: int) -> PackedInt32Array:
	if _strand_idx.has(n_seg): return _strand_idx[n_seg]
	var idx := PackedInt32Array()
	for f in FIBRES:
		var base: int = f * (n_seg + 1) * SIDES
		for k in range(1, n_seg + 1):
			var pr: int = base + (k - 1) * SIDES; var rr: int = base + k * SIDES
			for s in SIDES:
				var s2: int = (s + 1) % SIDES
				idx.append_array(PackedInt32Array([pr + s, rr + s, rr + s2, pr + s, rr + s2, pr + s2]))
	_strand_idx[n_seg] = idx
	return idx

## the web-ball splat: a lumpy flattened dome (r ≈ 7 cm) + 7 radial threads; +Z = out of the surface. One shared mesh.
static func blob_mesh() -> ArrayMesh:
	if _blob_mesh != null: return _blob_mesh
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new(); rng.seed = 2510
	var R := 0.065; var rings := 5; var segs := 14
	var pts := []
	for i in rings + 1:
		var row := []
		var th := (PI * 0.5) * float(i) / rings
		for j in segs:
			var ph := TAU * j / segs
			var bump := 1.0 + rng.randf_range(-0.16, 0.16)
			var p := Vector3(cos(ph) * sin(th) * R * bump, sin(ph) * sin(th) * R * bump, cos(th) * R * 0.45 * bump)
			row.append(p)
		pts.append(row)
	for i in rings:
		for j in segs:
			var j2 := (j + 1) % segs
			for p in [pts[i][j], pts[i + 1][j], pts[i + 1][j2], pts[i][j], pts[i + 1][j2], pts[i][j2]]:
				st.set_color(Color(1, 1, 1, 1)); st.set_normal((p as Vector3).normalized()); st.add_vertex(p)
	# radial threads splayed onto the surface (thin flat ribbons)
	for k in 7:
		var a := TAU * k / 7.0 + rng.randf_range(-0.2, 0.2)
		var L := rng.randf_range(0.12, 0.2)
		var d := Vector3(cos(a), sin(a), 0.0); var w := Vector3(-sin(a), cos(a), 0.0) * 0.006
		var p0 := d * R * 0.7 + Vector3(0, 0, 0.004); var p1 := d * L + Vector3(0, 0, 0.002)
		for p in [p0 - w, p1 - w * 0.3, p1 + w * 0.3, p0 - w, p1 + w * 0.3, p0 + w]:
			st.set_color(Color(1, 1, 1, 0.8)); st.set_normal(Vector3(0, 0, 1)); st.add_vertex(p)
	_blob_mesh = st.commit()
	return _blob_mesh

## a blob node: place it with global_transform (+Z along the surface normal)
static func make_blob(parent: Node) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = blob_mesh(); mi.material_override = blob_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group("decor"); parent.add_child(mi)
	return mi

static func make_ball(parent: Node) -> MeshInstance3D:
	if _ball_mesh == null:
		_ball_mesh = SphereMesh.new(); _ball_mesh.radius = 0.045; _ball_mesh.height = 0.09; _ball_mesh.radial_segments = 10; _ball_mesh.rings = 6
	var mi := MeshInstance3D.new(); mi.top_level = true
	mi.mesh = _ball_mesh; mi.material_override = blob_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group("decor"); parent.add_child(mi)
	return mi

## a basis whose +Z is n (for blobs)
static func basis_z(n: Vector3) -> Basis:
	n = n.normalized() if n.length() > 0.01 else Vector3.UP
	var x := n.cross(Vector3.UP); if x.length() < 0.1: x = n.cross(Vector3.RIGHT)
	x = x.normalized()
	return Basis(x, n.cross(x).normalized(), n)

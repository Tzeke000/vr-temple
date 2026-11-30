class_name RoadKit
extends RefCounted
## ROAD PUZZLE PIECES (Zeke 10-31: "roads as puzzle pieces — straight 2-lane, 4-way intersection, 4-lane… that snap
## together for custom layouts, reskinnable"). REAL widths (Zeke: always): a 2-lane street is 10 m kerb to kerb (two
## 3.3 m lanes + 1.7 m parking/shoulder — a Manhattan side street), a 4-lane avenue 18 m (four 3.3 m lanes + 2.4 m parking),
## 4.5 m sidewalks with 15 cm kerbs, lane paint to US/MUTCD sizes (10 cm lines, 3 m dashes / 9 m gaps, 60 cm zebra bars).
##
## PIECES (local frame: metres, y 0 = roadway, the sidewalks' top = KERB; every piece's sockets lie on its outline):
##   straight_2 / straight_4   24 m (two dash cycles — dashes line up across pieces)       sockets −Z, +Z
##   crosswalk_2 / crosswalk_4 12 m: zebra + stop lines                                     sockets −Z, +Z
##   cross_2 / cross_4         4-way junction, a T × T square (rounded 3 m kerb corners)    sockets −Z, +X, +Z, −X
##   tee_2 / tee_4             T-junction (the +Z side closed by sidewalk)                  sockets −Z, +X, −X
##   corner_2 / corner_4       90° corner (−Z ⇄ +X)                                         sockets −Z, +X
##   taper_2_4                 lane-change taper, 30 m: 2 lanes at −Z → 4 lanes at +Z        sockets −Z ("2"), +Z ("4")
## A SOCKET = {p (centre of the road edge, y 0), n (outward unit), prof ("2" | "4")}. Two pieces fit when their sockets
## meet head-on with the same profile: Layout.attach() solves the transform; Layout.check() lists any mismatch.
##
## RESKIN: one ShaderMaterial per skin. The mesh carries a surface CLASS per vertex (asphalt / sidewalk / kerb / white /
## yellow paint) — the skin maps classes to colours (+ grain), so a theme (dystopia, futuristic) = a new skin, same meshes.
## RENDER: Layout.build() = ONE MultiMesh per (piece type × 120 m cell) for the whole layout (a 30-piece grid ≈ 10 draws),
## visibility-ranged; COLLIDERS = one StaticBody, a shared trimesh per piece type (paint excluded).
const KERB := 0.15
const WALK := 4.5
const LANE := 3.3
const PROF := {"2": {"lanes": 2, "park": 1.7}, "4": {"lanes": 4, "park": 2.4}}
const CORNER_R := 3.0
const DASH := 3.0
const GAP := 9.0
const LINE_W := 0.1
const CELL := 120.0
const RANGE := 450.0
enum { ASPHALT, WALKWAY, KERBFACE, WHITE, YELLOW }
const TYPES := ["straight_2", "straight_4", "crosswalk_2", "crosswalk_4", "cross_2", "cross_4", "tee_2", "tee_4", "corner_2", "corner_4", "taper_2_4"]
const SKINS := {
	"nyc": {"asphalt": Color(0.17, 0.17, 0.18), "walk": Color(0.6, 0.59, 0.56), "kerb": Color(0.5, 0.49, 0.47), "white": Color(0.9, 0.9, 0.86), "yellow": Color(0.88, 0.7, 0.16), "glow": 0.0},
	"dystopia": {"asphalt": Color(0.1, 0.1, 0.09), "walk": Color(0.33, 0.31, 0.27), "kerb": Color(0.26, 0.24, 0.21), "white": Color(0.55, 0.53, 0.45), "yellow": Color(0.6, 0.45, 0.12), "glow": 0.0},
	"future": {"asphalt": Color(0.08, 0.09, 0.13), "walk": Color(0.72, 0.75, 0.8), "kerb": Color(0.2, 0.75, 0.9), "white": Color(0.35, 0.95, 1.0), "yellow": Color(1.0, 0.3, 0.8), "glow": 2.5},
}
static var _pieces := {}
static var _skins := {}

static func width(prof: String) -> float: return PROF[prof].lanes * LANE + 2.0 * PROF[prof].park
static func total(prof: String) -> float: return width(prof) + 2.0 * WALK

## a piece: {type, mesh, shape (trimesh, no paint), sockets [{p, n, prof}], aabb}
static func piece(type: String) -> Dictionary:
	if _pieces.has(type): return _pieces[type]
	var g := _Geo.new()
	var socks := []
	var pr := type.right(1)
	match type:
		"straight_2", "straight_4":
			_straight(g, pr, 24.0, false); socks = [_s(0, -12, 0, -1, pr), _s(0, 12, 0, 1, pr)]
		"crosswalk_2", "crosswalk_4":
			_straight(g, pr, 12.0, true); socks = [_s(0, -6, 0, -1, pr), _s(0, 6, 0, 1, pr)]
		"cross_2", "cross_4", "tee_2", "tee_4", "corner_2", "corner_4":
			var open := [true, true, true, true]                      # −Z, +X, +Z, −X
			if type.begins_with("tee"): open = [true, true, false, true]
			if type.begins_with("corner"): open = [true, true, false, false]
			_junction(g, pr, open)
			var h := total(pr) * 0.5
			var dirs := [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]
			for i in 4: if open[i]: socks.append(_s(dirs[i].x * h, dirs[i].y * h, dirs[i].x, dirs[i].y, pr))
		"taper_2_4":
			_taper(g, 30.0); socks = [_s(0, -15, 0, -1, "2"), _s(0, 15, 0, 1, "4")]
		_:
			push_warning("RoadKit: no piece " + type); return {}
	var p := {"type": type, "mesh": g.mesh(), "shape": g.shape(), "sockets": socks}
	p.aabb = (p.mesh as Mesh).get_aabb()
	_pieces[type] = p
	return p

static func _s(x: float, z: float, nx: float, nz: float, prof: String) -> Dictionary:
	return {"p": Vector3(x, 0, z), "n": Vector3(nx, 0, nz), "prof": prof}

## the skin's material (cached): a name from SKINS or a dict of the same keys
static func skin(s = "nyc") -> ShaderMaterial:
	var key := str(s)
	if _skins.has(key): return _skins[key]
	var d: Dictionary = SKINS.get(s, SKINS.nyc) if s is String else s
	var m := ShaderMaterial.new(); m.shader = _shader()
	for k in ["asphalt", "walk", "kerb", "white", "yellow"]: m.set_shader_parameter("c_" + k, d[k])
	m.set_shader_parameter("glow", float(d.get("glow", 0.0)))
	_skins[key] = m
	return m

static var _sh: Shader
static func _shader() -> Shader:
	if _sh: return _sh
	_sh = Shader.new()
	_sh.code = """shader_type spatial;
global uniform float city_lights;
uniform vec4 c_asphalt : source_color; uniform vec4 c_walk : source_color; uniform vec4 c_kerb : source_color;
uniform vec4 c_white : source_color; uniform vec4 c_yellow : source_color; uniform float glow = 0.0;
varying vec3 wp; varying float cls;
float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; cls = COLOR.r * 8.0; }
void fragment() {
	int k = int(cls + 0.5);
	vec3 c = c_asphalt.rgb; float r = 0.93;
	if (k == 0) { c *= 0.9 + 0.2 * h21(floor(wp.xz * 6.0)) - 0.06 * h21(floor(wp.xz * 0.7)); }
	else if (k == 1) { vec2 g = abs(fract(wp.xz / 1.5) - 0.5); c = c_walk.rgb * (0.95 + 0.08 * h21(floor(wp.xz / 1.5))) * (min(g.x, g.y) > 0.49 ? 0.8 : 1.0); r = 0.88; }
	else if (k == 2) { c = c_kerb.rgb; r = 0.85; }
	else if (k == 3) { c = c_white.rgb; r = 0.6; EMISSION = c * glow * mix(0.3, 1.0, city_lights); }
	else { c = c_yellow.rgb; r = 0.6; EMISSION = c * glow * mix(0.3, 1.0, city_lights); }
	ALBEDO = c; ROUGHNESS = r;
}
"""
	return _sh

# ---------------------------------------------------------------- geometry
class _Geo:
	var st := SurfaceTool.new()
	var col := PackedVector3Array()
	func _init() -> void: st.begin(Mesh.PRIMITIVE_TRIANGLES)
	func tri(a: Vector3, b: Vector3, c: Vector3, k: int, solid := true) -> void:
		var n := (b - a).cross(c - a)
		if n.length() < 1e-8: return
		n = n.normalized()
		st.set_color(Color(k / 8.0, 0, 0)); st.set_normal(n)
		st.add_vertex(a); st.add_vertex(c); st.add_vertex(b)        # (Godot's front face winds clockwise seen from n: a, c, b)
		if solid: col.append_array([a, c, b])
	## an upward polygon (x/z points, convex or fan-able from p[0]) at height y
	func flat(p: Array, y: float, k: int, solid := true) -> void:
		for i in range(1, p.size() - 1):
			var a := Vector3(p[0].x, y, p[0].y); var b := Vector3(p[i].x, y, p[i].y); var c := Vector3(p[i + 1].x, y, p[i + 1].y)
			if (b - a).cross(c - a).y < 0.0: tri(a, c, b, k, solid)
			else: tri(a, b, c, k, solid)
	func rect(x0: float, z0: float, x1: float, z1: float, y: float, k: int, solid := true) -> void:
		flat([Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1)], y, k, solid)
	## a vertical kerb face from a to b (x/z), facing `out` (x/z)
	func face(a: Vector2, b: Vector2, out: Vector2, y0: float, y1: float, k: int) -> void:
		var q := [Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y)]
		var n: Vector3 = (q[1] - q[0]).cross(q[2] - q[0])
		if Vector2(n.x, n.z).dot(out) < 0.0: q = [q[1], q[0], q[3], q[2]]
		tri(q[0], q[1], q[2], k); tri(q[0], q[2], q[3], k)
	func mesh() -> ArrayMesh: return st.commit()
	func shape() -> ConcavePolygonShape3D:
		var s := ConcavePolygonShape3D.new(); s.backface_collision = true; s.set_faces(col); return s

## the sidewalk band on one side of a straight run: x from a to b (|a| < |b|), z0..z1, kerb face at x = a
static func _walk_band(g: _Geo, a: float, b: float, z0: float, z1: float) -> void:
	g.rect(minf(a, b), z0, maxf(a, b), z1, KERB, WALKWAY)
	g.face(Vector2(a, z0), Vector2(a, z1), Vector2(-signf(a), 0), 0.0, KERB, KERBFACE)
	g.face(Vector2(b, z0), Vector2(b, z1), Vector2(signf(b), 0), 0.0, KERB, KERBFACE)

## lane paint along a straight z0..z1 for a profile (dashes on the GLOBAL 12 m cycle from z0 = −12: pieces line up)
static func _lane_marks(g: _Geo, pr: String, z0: float, z1: float, phase := 0.0) -> void:
	var y := 0.006
	for s in [-1.0, 1.0]:
		g.rect(s * 0.1, z0, s * 0.1 + s * LINE_W, z1, y, YELLOW, false)                           # double yellow
		g.rect(s * PROF[pr].lanes * 0.5 * LANE, z0, s * (PROF[pr].lanes * 0.5 * LANE + LINE_W), z1, y, WHITE, false)   # edge line
		if PROF[pr].lanes == 4:                                                                    # dashed lane line
			var z := z0 - fposmod(z0 - phase, DASH + GAP)
			while z < z1:
				var a := maxf(z, z0); var b := minf(z + DASH, z1)
				if b > a: g.rect(s * (LANE - LINE_W * 0.5), a, s * (LANE + LINE_W * 0.5), b, y, WHITE, false)
				z += DASH + GAP

static func _straight(g: _Geo, pr: String, L: float, crossing: bool) -> void:
	var W := width(pr) * 0.5; var T := total(pr) * 0.5; var h := L * 0.5
	g.rect(-W, -h, W, h, 0.0, ASPHALT)
	_walk_band(g, W, T, -h, h); _walk_band(g, -W, -T, -h, h)
	if not crossing: _lane_marks(g, pr, -h, h, -h); return
	# zebra (60 cm bars, 60 cm gaps, 3 m long) across the middle + a stop line 1.2 m before it on each approach
	var x := -W + 0.5
	while x + 0.6 <= W - 0.4:
		g.rect(x, -1.5, x + 0.6, 1.5, 0.006, WHITE, false); x += 1.2
	g.rect(-W + PROF[pr].park, -3.1, -0.15, -2.7, 0.006, WHITE, false)      # heading +Z keeps right = −X lanes
	g.rect(0.15, 2.7, W - PROF[pr].park, 3.1, 0.006, WHITE, false)          # heading −Z: +X lanes
	_lane_marks(g, pr, -h, -3.3, -12.0); _lane_marks(g, pr, 3.3, h, -12.0)

## a T × T junction square; open = [−Z, +X, +Z, −X] arms
static func _junction(g: _Geo, pr: String, open: Array) -> void:
	var W := width(pr) * 0.5; var T := total(pr) * 0.5
	g.rect(-W, -W, W, W, 0.0, ASPHALT)
	# the 4 sides: an arm (asphalt + a zebra) or closed (sidewalk band with a kerb toward the centre)
	var rot := [Transform2D(0.0, Vector2.ZERO), Transform2D(PI * 0.5, Vector2.ZERO), Transform2D(PI, Vector2.ZERO), Transform2D(-PI * 0.5, Vector2.ZERO)]
	for i in 4:
		var R: Transform2D = rot[i]                                 # maps the −Z side's frame onto side i
		var band := func(x0: float, z0: float, x1: float, z1: float, y: float, k: int, solid: bool):
			g.flat([R * Vector2(x0, z0), R * Vector2(x1, z0), R * Vector2(x1, z1), R * Vector2(x0, z1)], y, k, solid)
		if open[i]:
			band.call(-W, -T, W, -W, 0.0, ASPHALT, true)
			var x := -W + 0.5
			while x + 0.6 <= W - 0.4:
				band.call(x, -W - 3.8, x + 0.6, -W - 0.8, 0.006, WHITE, false); x += 1.2
			band.call(-W + PROF[pr].park, -T + 0.2, -0.15, -T + 0.6, 0.006, WHITE, false)    # stop line: traffic coming in heads +Z, keeps right = −X lanes
		else:
			band.call(-W, -T, W, -W, KERB, WALKWAY, true)
			g.face(R * Vector2(-W, -W), R * Vector2(W, -W), R * Vector2(0, 1), 0.0, KERB, KERBFACE)
	# the 4 corner squares: both neighbours open → a rounded kerb corner; else a plain square (kerb on the open side)
	for i in 4:
		var R: Transform2D = rot[i]
		var a_open: bool = open[i]; var b_open: bool = open[(i + 1) % 4]     # quadrant between side i (−Z) and side i+1 (+X)
		var c0 := Vector2(W, -W)                                    # the kerb corner (inner)
		if a_open and b_open:
			var cen := Vector2(W + CORNER_R, -W - CORNER_R)
			var pts := [Vector2(T, -T), Vector2(W, -T), Vector2(W, -W - CORNER_R)]
			var arc := []
			for s in 9:
				var ang := PI + (s / 8.0) * (PI * 0.5)                # from (W, −W−R) round to (W+R, −W)
				arc.append(cen + Vector2(cos(ang), -sin(ang)) * CORNER_R)
			pts.append_array(arc.slice(1, 8)); pts.append(Vector2(W + CORNER_R, -W)); pts.append(Vector2(T, -W))
			var wp := []
			for p in pts: wp.append(R * p)
			g.flat(wp, KERB, WALKWAY)
			# the asphalt fillet between the square corner and the arc
			var fan := [R * c0]
			for p in arc: fan.append(R * p)
			g.flat(fan, 0.0, ASPHALT)
			g.face(R * Vector2(W, -T), R * Vector2(W, -W - CORNER_R), R * Vector2(-1, 0), 0.0, KERB, KERBFACE)
			for s in 8: g.face(R * arc[s], R * arc[s + 1], R * ((arc[s] + arc[s + 1]) * 0.5 - cen).normalized() * -1.0, 0.0, KERB, KERBFACE)
			g.face(R * Vector2(W + CORNER_R, -W), R * Vector2(T, -W), R * Vector2(0, 1), 0.0, KERB, KERBFACE)
		else:
			g.flat([R * Vector2(W, -T), R * Vector2(T, -T), R * Vector2(T, -W), R * Vector2(W, -W)], KERB, WALKWAY)
			if a_open: g.face(R * Vector2(W, -T), R * Vector2(W, -W), R * Vector2(-1, 0), 0.0, KERB, KERBFACE)
			if b_open: g.face(R * Vector2(W, -W), R * Vector2(T, -W), R * Vector2(0, 1), 0.0, KERB, KERBFACE)

## 2 lanes at −Z → 4 lanes at +Z over L (the kerbs flare out; MUTCD's L = W·S²/60 for a ~40 mph shift is ~30 m)
static func _taper(g: _Geo, L: float) -> void:
	var h := L * 0.5
	var w2 := width("2") * 0.5; var w4 := width("4") * 0.5
	var N := 6
	for i in N:
		var za := -h + L * i / N; var zb := -h + L * (i + 1) / N
		var wa := lerpf(w2, w4, smoothstep(0.0, 1.0, float(i) / N)); var wb := lerpf(w2, w4, smoothstep(0.0, 1.0, float(i + 1) / N))
		g.flat([Vector2(-wa, za), Vector2(wa, za), Vector2(wb, zb), Vector2(-wb, zb)], 0.0, ASPHALT)
		for s in [-1.0, 1.0]:
			g.flat([Vector2(s * wa, za), Vector2(s * (wa + WALK), za), Vector2(s * (wb + WALK), zb), Vector2(s * wb, zb)], KERB, WALKWAY)
			g.face(Vector2(s * wa, za), Vector2(s * wb, zb), Vector2(-s, 0), 0.0, KERB, KERBFACE)
			g.face(Vector2(s * (wa + WALK), za), Vector2(s * (wb + WALK), zb), Vector2(s, 0), 0.0, KERB, KERBFACE)
			g.rect(s * 0.1, za, s * (0.1 + LINE_W), zb, 0.006, YELLOW, false)
			var ea: float = s * lerpf(LANE, 2.0 * LANE, smoothstep(0.0, 1.0, float(i) / N)); var eb: float = s * lerpf(LANE, 2.0 * LANE, smoothstep(0.0, 1.0, float(i + 1) / N))
			g.flat([Vector2(ea, za), Vector2(ea + s * LINE_W, za), Vector2(eb + s * LINE_W, zb), Vector2(eb, zb)], 0.006, WHITE, false)
	# the new inner lanes' dashes start once the road is 4 lanes wide (the last third)
	for s in [-1.0, 1.0]:
		var z := h - L / 3.0
		while z + DASH <= h:
			g.rect(s * (LANE - LINE_W * 0.5), z, s * (LANE + LINE_W * 0.5), z + DASH, 0.006, WHITE, false); z += DASH + GAP

# ---------------------------------------------------------------- layouts
## a set of placed pieces: add / attach (snap) / check / build
class Layout:
	const RK = preload("res://scripts/kit/road_kit.gd")
	var parts := []                     ## [{type, xf: Transform3D}]
	func add(type: String, xf := Transform3D()) -> int:
		parts.append({"type": type, "xf": xf}); return parts.size() - 1
	## world socket j of part i
	func socket(i: int, j: int) -> Dictionary:
		var s: Dictionary = RK.piece(parts[i].type).sockets[j]
		var xf: Transform3D = parts[i].xf
		return {"p": xf * s.p, "n": (xf.basis * s.n).normalized(), "prof": s.prof}
	## snap a new piece's socket `mine` onto part i's socket j (head-on). Returns the new index (-1: profiles differ).
	func attach(i: int, j: int, type: String, mine := 0) -> int:
		var at := socket(i, j)
		var s: Dictionary = RK.piece(type).sockets[mine]
		if s.prof != at.prof: push_warning("RoadKit: %s socket %d is a %s-lane end, not %s" % [type, mine, s.prof, at.prof]); return -1
		var want: Vector3 = -at.n                                            # my socket must face back at theirs
		var yaw := atan2(want.x, want.z) - atan2(s.n.x, s.n.z)
		var b := Basis(Vector3.UP, yaw)
		return add(type, Transform3D(b, at.p - b * s.p))
	## every socket nobody is plugged into: [[part, socket, world p]]
	func open_sockets() -> Array:
		var all := []
		for i in parts.size():
			for j in RK.piece(parts[i].type).sockets.size(): all.append([i, j, socket(i, j)])
		var out := []
		for a in all:
			var mate := false
			for b in all:
				if a[0] != b[0] and a[2].p.distance_to(b[2].p) < 0.05: mate = true
			if not mate: out.append([a[0], a[1], a[2].p])
		return out
	## sockets that touch but don't fit (different profile, or not head-on): [] = a valid layout
	func check() -> Array:
		var bad := []
		for i in parts.size():
			for j in RK.piece(parts[i].type).sockets.size():
				var a := socket(i, j)
				for k in range(i + 1, parts.size()):
					for m in RK.piece(parts[k].type).sockets.size():
						var b := socket(k, m)
						if a.p.distance_to(b.p) < 0.05 and (a.prof != b.prof or a.n.dot(b.n) > -0.999):
							bad.append([i, j, k, m, a.prof, b.prof])
		return bad
	## the layout as nodes under `parent`: MultiMesh per (type × cell), one StaticBody
	func build(parent: Node3D, skin_name = "nyc") -> Node3D:
		var root := Node3D.new(); root.name = "Roads"; parent.add_child(root)
		var groups := {}
		for p in parts:
			var o: Vector3 = p.xf.origin
			var key := [p.type, int(floor(o.x / RK.CELL)), int(floor(o.z / RK.CELL))]
			groups.get_or_add(str(key), {"type": p.type, "xf": []}).xf.append(p.xf)
		var mat := RK.skin(skin_name)
		for k in groups:
			var gr: Dictionary = groups[k]
			var c := Vector3.ZERO
			for x in gr.xf: c += x.origin
			c /= gr.xf.size()
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = RK.piece(gr.type).mesh
			mm.instance_count = gr.xf.size()
			for i in gr.xf.size(): mm.set_instance_transform(i, Transform3D(gr.xf[i].basis, gr.xf[i].origin - c))
			var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = mat; mi.position = c
			mi.visibility_range_end = RK.RANGE; mi.visibility_range_end_margin = 30.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.name = "%s_%d" % [gr.type, root.get_child_count()]
			root.add_child(mi); Solid.decor(mi)
		var body := StaticBody3D.new(); body.name = "RoadsSolid"; body.set_meta("surface", "asphalt"); body.set_meta("city", true)
		for p in parts:
			var cs := CollisionShape3D.new(); cs.shape = RK.piece(p.type).shape; cs.transform = p.xf; body.add_child(cs)
		root.add_child(body)
		return root

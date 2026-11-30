class_name StreetSigns
extends RefCounted
## REAL STREET SIGNS (street-1105, docket W11 — Zeke 11-04 22:34: the street names looked "like a VR test" → real signs
## on corner poles; Lumen's get their own look). Research (street_1105 report, sources there):
##   NYC      white on MUTCD green, mixed case since the 2013 Clearview change, suffix abbreviated and set small ("W 45 St",
##            "6 Av", "Broadway"); NYC Admin Code: a sign for each street on ≥ 2 DIAGONALLY OPPOSITE corners
##   CHICAGO  white on green, a direction prefix (N/S of Madison, E/W of State), the suffix abbreviated, and the street's
##            GRID NUMBER (800 to the mile from State & Madison, e.g. "300 S") — real signs show it at signalled corners
##   SHINJUKU the street's kanji name, and the ward's emblem (a rhombus 新, 1967) at the upper right; plate colour unverified
##   DUBAI    the old area signs were black on white (the 2026 colour-coded scheme is only starting): Arabic over English
##   LUMEN    its own: a dark glass blade, edge-lit cyan top and bottom, the name letter-spaced in Rajdhani, a district
##            colour tick at the end, on a slim black pole with a light strip — the city's neon language, not a copy
## CHEAP: the poles + blades are boxes in the city's existing instance batches (no new draw call); ALL the lettering in a
## city is ONE glyph mesh (quads cut from the font's own glyph cache by the TextServer — correct shaping for Arabic and
## kanji) per font page, i.e. 1–2 draws per city; each glyph collapses to nothing past TEXT_RANGE in its vertex shader.
## The poles are colliders (servers build them too); the lettering is client-only.

const TEXT_RANGE := 70.0          ## m: no lettering drawn past this (a 10 cm letter is ~1 px at 70 m in the headset)
const FONT_PX := 64               ## the glyph cache size the quads are cut from
const POLE_H := 3.3
const BLADE_Y := [3.0, 2.72]      ## the two blades' centres (street A on top, street B under it)
const POLE_R := 0.055

const FONTS := {"latin": "res://assets/fonts/overpass_bold.ttf", "jp": "res://assets/fonts/notosansjp_bold_signs.ttf",
	"ar": "res://assets/fonts/notosansarabic_bold_signs.ttf", "lumen": "res://assets/fonts/rajdhani_bold.ttf"}

## per region: plate colour, lettering colour, pole colour, letter height (cap, m), font
const STYLE := {
	"nyc": {"plate": Color(0.0, 0.42, 0.25), "ink": Color(0.97, 0.97, 0.95), "pole": Color(0.42, 0.44, 0.45), "cap": 0.11, "font": "latin"},
	"chicago": {"plate": Color(0.0, 0.40, 0.24), "ink": Color(0.97, 0.97, 0.95), "pole": Color(0.2, 0.22, 0.2), "cap": 0.10, "font": "latin"},
	"japan": {"plate": Color(0.09, 0.19, 0.45), "ink": Color(0.98, 0.98, 0.98), "pole": Color(0.62, 0.63, 0.62), "cap": 0.12, "font": "jp"},
	"gulf": {"plate": Color(0.96, 0.96, 0.94), "ink": Color(0.05, 0.05, 0.06), "pole": Color(0.7, 0.71, 0.7), "cap": 0.085, "font": "ar"},
	"lumen": {"plate": Color(0.035, 0.045, 0.06), "ink": Color(0.72, 0.97, 1.0), "pole": Color(0.05, 0.05, 0.06), "cap": 0.10, "font": "lumen"},
}
## Dubai's English line (the data has the Arabic names only) — the real names of these Downtown roads
const GULF_EN := {"شارع الشيخ زايد": "Sheikh Zayed Rd", "شارع الشيخ محمد بن راشد": "Sheikh Mohammed bin Rashid Blvd",
	"شارع المستقبل": "Al Mustaqbal St", "شارع المركز المالي": "Financial Centre Rd", "شارع 3": "Street 3"}

const SUFFIX := {"Street": "St", "Avenue": "Av", "Boulevard": "Blvd", "Place": "Pl", "Court": "Ct", "Drive": "Dr", "Road": "Rd",
	"Lane": "Ln", "Plaza": "Plz", "Parkway": "Pkwy", "Terrace": "Ter", "Square": "Sq", "Way": "Way"}
const PREFIX := {"West": "W", "East": "E", "North": "N", "South": "S"}

# ---------------------------------------------------------------- names
## "West 45th Street" → ["W 45", "St"]; "6th Avenue" → ["6", "Av"]; "Broadway" → ["Broadway", ""]
static func nyc_name(n: String) -> Array:
	var w := n.split(" ", false)
	if w.is_empty(): return [n, ""]
	var suf := ""
	if w.size() > 1 and SUFFIX.has(w[w.size() - 1]): suf = SUFFIX[w[w.size() - 1]]; w.remove_at(w.size() - 1)
	var out := []
	for i in w.size():
		var s: String = w[i]
		if i == 0 and w.size() > 1 and PREFIX.has(s): s = PREFIX[s]
		var rx := RegEx.create_from_string("^(\\d+)(st|nd|rd|th)$")
		var m := rx.search(s)
		if m: s = m.get_string(1)                                    # NYC signs drop the ordinal: "W 45 St"
		out.append(s)
	return [" ".join(out), suf]

## Chicago: "South Wabash Avenue" → ["S Wabash", "Ave"] (Chicago keeps "Ave"), ordinals kept ("E 26th St")
static func chicago_name(n: String) -> Array:
	var w := n.split(" ", false)
	var suf := ""
	if w.size() > 1 and SUFFIX.has(w[w.size() - 1]):
		suf = "Ave" if w[w.size() - 1] == "Avenue" else SUFFIX[w[w.size() - 1]]; w.remove_at(w.size() - 1)
	if w.size() > 1 and PREFIX.has(w[0]): w[0] = PREFIX[w[0]]
	return [" ".join(w), suf]

## Chicago's grid number for a street through `p` (local m) running along `d`: 800 numbers to the mile from State &
## Madison (`zero`), rounded to 10 (Wabash ≈ "45 E" → "50 E"; Jackson ≈ "300 S"). x = east, z = south in our frame.
static func chicago_grid(p: Vector2, d: Vector2, zero: Vector2) -> String:
	var off := p - zero
	var ns := absf(d.y) > absf(d.x)                                  # a north–south street: its number is E/W of State
	var m: float = off.x if ns else off.y
	var n := int(roundf(absf(m) / 1609.34 * 800.0 / 10.0) * 10.0)
	if n == 0: return "0"
	return "%d %s" % [n, ("E" if m > 0.0 else "W") if ns else ("S" if m > 0.0 else "N")]

# ---------------------------------------------------------------- where the poles go (real cities)
## The corners: every node two or more NAMED streets share (OSM ways meet on shared nodes) plus true crossings, merged
## within 14 m; per intersection the two most-perpendicular streets A, B; a pole on TWO diagonally opposite corners
## (NYC's rule), each inside a sidewalk block, showing the name of the street arm that corner sits on.
## → [{p: Vector2, arms: [[name, dir: Vector2], [name, dir]]}]
static func plan_corners(data: Dictionary, in_sidewalk: Callable) -> Array:
	var arms_at := {}                                                 # key → {p, arms: [[name, dir, w]]}
	for r in data.get("roads", []):
		var nm := str(r.get("name", ""))
		if str(r.get("cls", "")) in ["service", "motorway"] or nm.contains(":"): continue   # (an UNNAMED street still makes a corner: one blade)
		var pts: Array = r.pts
		for i in pts.size():
			var p := Vector2(pts[i][0], pts[i][1])
			var key := Vector2i(roundi(p.x * 2.0), roundi(p.y * 2.0))
			if not arms_at.has(key): arms_at[key] = {"p": p, "arms": []}
			for j in [i - 1, i + 1]:
				if j < 0 or j >= pts.size(): continue
				var q := Vector2(pts[j][0], pts[j][1])
				if q.distance_to(p) > 0.5: arms_at[key].arms.append([nm, (q - p).normalized(), float(r.get("w", 8.0))])
	# true crossings where the ways don't share a node (Shinjuku, Dubai): both segments' four arms. Not a motorway (grade-separated)
	var segs := []
	for r in data.get("roads", []):
		var nm := str(r.get("name", ""))
		if str(r.get("cls", "")) in ["service", "motorway"] or nm.contains(":"): continue
		var pts: Array = r.pts
		for i in pts.size() - 1:
			segs.append([nm, Vector2(pts[i][0], pts[i][1]), Vector2(pts[i + 1][0], pts[i + 1][1]), float(r.get("w", 8.0))])
	# (triage-1106) candidate pairs from a 40 m grid of the segments' boxes, tested in the SAME (i, j) order as the old
	# all-pairs loop (the first crossing found at a key wins) — that loop + _base() per pair froze a city's boot step
	# 73–669 ms (1,052 segments in Dubai)
	var bases := []; var cells := {}
	for i in segs.size():
		bases.append(_base(segs[i][0]))
		var bb := Rect2(segs[i][1], Vector2.ZERO).expand(segs[i][2])
		for gx in range(floori(bb.position.x / 40.0), floori(bb.end.x / 40.0) + 1):
			for gz in range(floori(bb.position.y / 40.0), floori(bb.end.y / 40.0) + 1):
				var ck := Vector2i(gx, gz)
				if not cells.has(ck): cells[ck] = []
				cells[ck].append(i)
	var pairs := {}
	for ck in cells:
		var l: Array = cells[ck]
		for a in l.size():
			for b in range(a + 1, l.size()):
				var i0: int = mini(l[a], l[b]); var j0: int = maxi(l[a], l[b])
				if i0 != j0: pairs[i0 * segs.size() + j0] = true
	var order := pairs.keys(); order.sort()
	for pk in order:
		var i: int = int(pk) / segs.size(); var j: int = int(pk) % segs.size()
		var s1: Array = segs[i]; var s2: Array = segs[j]
		if bases[i] == bases[j] or (s1[0] == "" and s2[0] == ""): continue
		var x = Geometry2D.segment_intersects_segment(s1[1], s1[2], s2[1], s2[2])
		if x == null: continue
		var p: Vector2 = x
		var key := Vector2i(roundi(p.x * 2.0), roundi(p.y * 2.0))
		if arms_at.has(key): continue
		var arms := []
		for sg in [s1, s2]:
			for e in [sg[1], sg[2]]:
				if (e as Vector2).distance_to(p) > 0.5: arms.append([sg[0], ((e as Vector2) - p).normalized(), sg[3]])
		arms_at[key] = {"p": p, "arms": arms}
	var nodes := []
	for key in arms_at:
		var a: Array = arms_at[key].arms
		var names := {}
		for arm in a: names[_base(arm[0])] = true
		if names.size() >= 2: nodes.append(arms_at[key])             # two streets (≥ 1 named: two unnamed are one base "")
	nodes.sort_custom(func(x, y): return x.arms.size() > y.arms.size())
	var corners := []; var done: Array[Vector2] = []
	for nd in nodes:
		var p: Vector2 = nd.p
		var near := false
		for q in done: if q.distance_to(p) < 14.0: near = true; break
		if near: continue
		var best := []; var bd := 9.0
		for a1 in nd.arms:
			for a2 in nd.arms:
				if _base(a1[0]) == _base(a2[0]): continue
				var dt := absf((a1[1] as Vector2).dot(a2[1]))
				var score := dt + (0.6 if a1[0] == "" or a2[0] == "" else 0.0)      # two NAMED streets first
				if score < bd: bd = score; best = [a1, a2]
		if best.is_empty() or absf((best[0][1] as Vector2).dot(best[1][1])) > 0.6: continue   # (< ~53° apart: a merge, not a corner)
		done.append(p)
		for flip: float in [1.0, -1.0]:                                     # two diagonally opposite corners
			var A: Array = best[0]; var B: Array = best[1]
			var da: Vector2 = A[1] * flip; var db: Vector2 = B[1] * flip
			A = _arm_toward(nd.arms, A[0], da, A); B = _arm_toward(nd.arms, B[0], db, B)
			# walk out along the corner's diagonal from the road widths' kerb guess until a sidewalk (the OSM width is a
			# guess; the real kerb is where the block starts), then 0.7 m onto it — the pole stands back from the kerb
			var diag := (da + db).normalized()
			var t0: float = (float(A[2]) + float(B[2])) * 0.25
			var t := t0
			while t < t0 + 30.0:                                          # (Dubai: 40 m-wide junctions)
				var c: Vector2 = p + diag * t
				if in_sidewalk.call(c):
					var c2: Vector2 = p + diag * (t + 0.7)
					if in_sidewalk.call(c2): corners.append({"p": c2, "arms": [[A[0], da], [B[0], db]]})
					break
				t += 0.35
	return corners

## the arm of the same street (base name) pointing most along `d` — its real name on THAT side ("W 45" vs "E 45")
static func _arm_toward(arms: Array, nm: String, d: Vector2, dflt: Array) -> Array:
	var best: Array = dflt; var bd := 0.3
	for a in arms:
		if _base(a[0]) != _base(nm): continue
		var dt: float = (a[1] as Vector2).dot(d)
		if dt > bd: bd = dt; best = a
	return best

static func _base(n: String) -> String:
	var w := n.split(" ", false)
	if w.size() > 1 and PREFIX.has(w[0]): w.remove_at(0)
	return " ".join(w)

# ---------------------------------------------------------------- the lettering mesh
## lettering items: {text, font, cap (m), at: Transform3D (x right / y up / z out of the face; origin = the run's anchor),
## col, align (0 left, 0.5 centre, 1 right), track (extra m between letters)}. Width of a run (m) — for sizing blades.
static var measure_headless := false   ## tests: shape the text on a headless run too (a server draws no signs: it estimates)
static func run_width(text: String, font_key: String, cap: float, track := 0.0) -> float:
	if (DisplayServer.get_name() == "headless" and not measure_headless) or _font(font_key) == null:
		return text.length() * cap * 0.62 + track * maxi(text.length() - 1, 0)    # (the blades are decor: only the poles are solid)
	var g := _shape(text, font_key)
	return float(g.width) * _scale(font_key, cap) + track * maxi(text.length() - 1, 0)

static var _fonts := {}
static func _font(key: String) -> FontFile:
	if not _fonts.has(key):
		var f: FontFile = load(FONTS[key]) if ResourceLoader.exists(FONTS[key]) else null
		if f: f.generate_mipmaps = true; f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		_fonts[key] = f
	return _fonts[key]

## metres per font pixel so the cap height is `cap` m
static func _scale(font_key: String, cap: float) -> float:
	var ts := TextServerManager.get_primary_interface()
	var f := _font(font_key)
	var capx: float = ts.font_get_ascent(f.get_rids()[0], FONT_PX) * 0.72         # cap height ≈ 0.72 × ascent (Latin)
	return cap / maxf(capx, 1.0)

static func _shape(text: String, font_key: String) -> Dictionary:
	var ts := TextServerManager.get_primary_interface()
	var f := _font(font_key)
	var sh := ts.create_shaped_text()
	ts.shaped_text_add_string(sh, text, f.get_rids(), FONT_PX)
	var glyphs: Array = ts.shaped_text_get_glyphs(sh)
	var w: float = ts.shaped_text_get_width(sh)
	ts.free_rid(sh)
	return {"glyphs": glyphs, "width": w}

## → a MeshInstance3D (one surface per font cache page), or null when there's nothing to draw / no display (a server)
static var enabled := true        ## (A/B + tests) false = no signs at all
static func lettering(items: Array, glow := 0.0, even_headless := false) -> MeshInstance3D:
	if items.is_empty() or (DisplayServer.get_name() == "headless" and not even_headless): return null
	for k in FONTS: if _font(k) == null: return null
	var ts := TextServerManager.get_primary_interface()
	var quads := {}                                                  # [font_rid, page] → {v, uv, c, centre}
	var sz := Vector2i(FONT_PX, 0)
	for it in items:
		var sc := _scale(it.font, float(it.cap))
		var g := _shape(it.text, it.font)
		var track: float = float(it.get("track", 0.0))
		var total: float = float(g.width) * sc + track * maxi(String(it.text).length() - 1, 0)
		var pen := -total * float(it.get("align", 0.5))
		var xf: Transform3D = it.at
		var col: Color = it.col
		for gl in g.glyphs:
			var rid: RID = gl.font_rid; var idx: int = gl.index
			var adv: float = float(gl.advance) * sc
			if idx != 0 and rid.is_valid():
				ts.font_render_glyph(rid, sz, idx)
				var page: int = ts.font_get_glyph_texture_idx(rid, sz, idx)
				var gsz: Vector2 = ts.font_get_glyph_size(rid, sz, idx)
				if page >= 0 and gsz.x > 0.0:
					var off: Vector2 = ts.font_get_glyph_offset(rid, sz, idx) + (gl.offset as Vector2)
					var uvr: Rect2 = ts.font_get_glyph_uv_rect(rid, sz, idx)
					var x0 := pen + off.x * sc; var x1 := x0 + gsz.x * sc
					var y0 := -(off.y + gsz.y) * sc; var y1 := -off.y * sc            # (2D y is down; the baseline at 0)
					var key := [rid, page]
					if not quads.has(key): quads[key] = {"v": PackedVector3Array(), "uv": PackedVector2Array(), "c": PackedColorArray(), "ctr": PackedFloat32Array(), "n": PackedVector3Array()}
					var q: Dictionary = quads[key]
					var corners := [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]
					var uvs := [Vector2(uvr.position.x, uvr.end.y), Vector2(uvr.end.x, uvr.end.y), Vector2(uvr.end.x, uvr.position.y), uvr.position]
					var ctr: Vector3 = xf * Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, 0.0)
					for k in [0, 2, 1, 0, 3, 2]:                              # clockwise seen from +z (Godot front faces)
						q.v.append(xf * Vector3(corners[k].x, corners[k].y, 0.0)); q.uv.append(uvs[k]); q.c.append(col.srgb_to_linear())
						q.ctr.append_array([ctr.x, ctr.y, ctr.z, 0.0]); q.n.append(xf.basis.z.normalized())
			pen += adv + track
	var am := ArrayMesh.new()
	for key in quads:
		var q: Dictionary = quads[key]
		var img: Image = ts.font_get_texture_image(key[0], sz, key[1])
		if img == null or img.is_empty(): continue
		var tsz := Vector2(img.get_width(), img.get_height())
		var uv := PackedVector2Array()
		for u in q.uv: uv.append(u / tsz)
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = q.v; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_COLOR] = q.c; arr[Mesh.ARRAY_CUSTOM0] = q.ctr
		arr[Mesh.ARRAY_NORMAL] = q.n
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		var im := img.duplicate(); im.generate_mipmaps()
		am.surface_set_material(am.get_surface_count() - 1, _mat(ImageTexture.create_from_image(im), glow))
	if am.get_surface_count() == 0: return null
	var mi := MeshInstance3D.new(); mi.name = "SignLettering"; mi.mesh = am
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# not drawn at all (no draw call) once no glyph of it can be in range: the range is from the mesh bounds' centre
	mi.visibility_range_end = am.get_aabb().size.length() * 0.5 + TEXT_RANGE; mi.visibility_range_end_margin = 5.0
	return mi

const SHADER := """
shader_type spatial;
render_mode cull_back, depth_draw_opaque;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic;
uniform float range = 70.0;
uniform float glow = 0.0;
varying vec3 ink;
void vertex() {
	vec3 wc = (MODEL_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;
	if (distance(wc, CAMERA_POSITION_WORLD) > range) VERTEX = CUSTOM0.xyz;     // past the range: the glyph collapses
	ink = COLOR.rgb;
}
void fragment() {
	float a = texture(atlas, UV).a;
	ALBEDO = ink; ROUGHNESS = 0.6; EMISSION = ink * glow;
	ALPHA = a; ALPHA_SCISSOR_THRESHOLD = 0.5;
}
"""
static var _shader: Shader
static func _mat(tex: Texture2D, glow: float) -> ShaderMaterial:
	if _shader == null: _shader = Shader.new(); _shader.code = SHADER
	var m := ShaderMaterial.new(); m.shader = _shader
	m.set_shader_parameter("atlas", tex); m.set_shader_parameter("range", TEXT_RANGE); m.set_shader_parameter("glow", glow)
	return m

# ---------------------------------------------------------------- one pole
## A pole at `base` (local, on the sidewalk) with a blade per arm: arms = [[name (raw), dir: Vector3 (horizontal, the
## street's direction away from the corner's intersection)], …] (≤ 2). `box` = Callable(centre, size, basis, colour, part)
## — part "pole" (solid), "plate", "neon", "edge" — the caller batches it its own way. `extra` (region extras): chicago
## {"zero": Vector2} State & Madison. → the lettering items for this pole (both faces of every blade).
static func pole(base: Vector3, arms: Array, region: String, box: Callable, extra := {}) -> Array:
	var st: Dictionary = STYLE.get(region, STYLE.nyc)
	var cap: float = st.cap
	var items := []
	var top := POLE_H if region != "lumen" else POLE_H + 0.15
	box.call(base + Vector3(0, top * 0.5, 0), Vector3(POLE_R * 2, top, POLE_R * 2), Basis(), st.pole, "pole")
	if region == "lumen":                                             # the light strip up the pole's street side
		box.call(base + Vector3(0, top * 0.5 + 0.2, 0), Vector3(POLE_R * 2.3, top - 0.6, 0.012), Basis(), STYLE.lumen.ink, "neon")
	for i in mini(arms.size(), 2):
		var nm: String = arms[i][0]; var d: Vector3 = arms[i][1]; d.y = 0.0; d = d.normalized()
		if nm == "": continue                                         # an unnamed street: no blade for it
		var lines := _lines(nm, region, base, d, extra)
		var w := 0.0
		for ln in lines: w = maxf(w, float(ln.w))
		var L := clampf(w + cap * 1.6 + POLE_R * 2.0, 0.55, 2.4)
		var H: float = cap * (2.0 if lines.size() == 1 else 3.5)
		var T := 0.025
		var n := d.cross(Vector3.UP).normalized()                      # (x × y = z: a right-handed blade, not inside-out)
		var c := base + Vector3(0, BLADE_Y[i] + (0.1 if region == "lumen" else 0.0), 0) - d * (L * 0.5)   # hangs toward the crossing (its end on the pole)
		var b := Basis(d, Vector3.UP, n)                              # x along the street, z out of the face
		box.call(c, Vector3(L, H, T), b, st.plate, "plate")
		if region == "lumen":
			for sy: float in [-1.0, 1.0]: box.call(c + Vector3(0, sy * (H * 0.5 + 0.006), 0), Vector3(L, 0.012, T + 0.006), b, STYLE.lumen.ink, "neon")
			var tick: Color = extra.get("tick", Color(1.0, 0.3, 0.8))
			for sx: float in [-1.0, 1.0]: box.call(c + n * sx * (T * 0.5 + 0.002) - d * (L * 0.5 - 0.035), Vector3(0.03, H * 0.7, 0.004), b, tick, "neon")
		for face: float in [1.0, -1.0]:
			var fn := n * face
			var fx := Vector3.UP.cross(fn).normalized()               # reading direction on this face
			var o := c + fn * (T * 0.5 + 0.003) - d * POLE_R      # (the lettering centred on the part clear of the pole)
			for k in lines.size():
				var ln: Dictionary = lines[k]
				var yk := -cap * 0.5 if lines.size() == 1 else (cap * 0.25 if k == 0 else -cap * 1.25)
				for r in ln.runs:
					var xf := Transform3D(Basis(fx, Vector3.UP, fn), o + fx * float(r.x) + Vector3.UP * (yk + float(r.dy)))
					items.append({"text": r.text, "font": r.font, "cap": r.cap, "at": xf, "col": r.get("col", st.ink), "align": 0.0, "track": r.get("track", 0.0)})
			if region == "japan":                                     # the ward emblem: a white rhombus with 新 at the right end
				var ex: float = L * 0.5 - cap * 0.75
				box.call(o + fx * ex - fn * 0.001, Vector3(cap * 0.75, cap * 0.75, 0.003), Basis(fn, PI * 0.25) * Basis(fx, Vector3.UP, fn), Color(0.98, 0.98, 0.98), "plate")
				items.append({"text": "新", "font": "jp", "cap": cap * 0.5, "at": Transform3D(Basis(fx, Vector3.UP, fn), o + fx * ex + fn * 0.002 + Vector3.UP * (-cap * 0.25)), "col": st.plate, "align": 0.5})
	return items

## the text runs of one blade, laid out centred: [{w, runs: [{text, font, cap, x (m from the blade centre), dy, …}]}]
static func _lines(nm: String, region: String, base: Vector3, d: Vector3, extra: Dictionary) -> Array:
	var st: Dictionary = STYLE.get(region, STYLE.nyc)
	var cap: float = st.cap
	var runs := []
	match region:
		"nyc":
			var p := nyc_name(nm)
			runs = [{"text": p[0], "font": "latin", "cap": cap}]
			if p[1] != "": runs.append({"text": p[1], "font": "latin", "cap": cap * 0.7, "dy": cap * 0.3, "gap": cap * 0.3})
			return [_lay(runs)]
		"chicago":
			var p := chicago_name(nm)
			var full: String = p[0] + ((" " + p[1]) if p[1] != "" else "")
			var gn := chicago_grid(Vector2(base.x, base.z), Vector2(d.x, d.z), extra.get("zero", Vector2.ZERO))
			runs = [{"text": gn, "font": "latin", "cap": cap * 0.55, "dy": cap * 0.45}, {"text": full, "font": "latin", "cap": cap, "gap": cap * 0.6}]
			return [_lay(runs)]
		"japan":
			var short := nm
			for o in ["(", "（"]: if short.find(o) > 0: short = short.substr(0, short.find(o))   # (OSM's "…線(…交差点)" note: not on a plate)
			return [_lay([{"text": short.strip_edges(), "font": "jp", "cap": cap}], cap * 1.1)]
		"gulf":
			var out := [_lay([{"text": nm, "font": "ar", "cap": cap}])]
			if GULF_EN.has(nm): out.append(_lay([{"text": GULF_EN[nm], "font": "latin", "cap": cap * 0.8}]))
			return out
		"lumen":
			return [_lay([{"text": nm.to_upper(), "font": "lumen", "cap": cap, "track": cap * 0.18}], cap * 0.5)]
	return [_lay([{"text": nm, "font": "latin", "cap": cap}])]

static func _lay(runs: Array, right_pad := 0.0) -> Dictionary:
	var w := 0.0
	for r in runs:
		r.w = run_width(r.text, r.font, float(r.cap), float(r.get("track", 0.0)))
		w += float(r.get("gap", 0.0)) + float(r.w)
	var x := -(w + right_pad) * 0.5
	for r in runs:
		x += float(r.get("gap", 0.0)); r.x = x; x += float(r.w)
		if not r.has("dy"): r.dy = 0.0
	return {"w": w + right_pad, "runs": runs}

# ---------------------------------------------------------------- Lumen's grid
## Lumen's streets (City-local; city.gd core grid + city_big's Heights continue it): the avenue + two side streets
## (+ the Heights' east street) × the cross streets between the block rows. The avenue is LUMEN AVENUE (its name since
## 11-01); the side streets are light words, the cross streets run A→H north from the plaza like a lettered grid.
const LUMEN_NS := [[-37.5, "Prism St"], [0.0, "Lumen Ave"], [37.5, "Halo St"], [75.0, "Spectrum St"]]
const LUMEN_EW := [[33.5, "Arc Way"], [-3.5, "Aurora St"], [-40.5, "Beacon St"], [-77.5, "Corona St"], [-114.5, "Dawn St"],
	[-151.5, "Ember St"], [-188.5, "Flare St"], [-225.5, "Glow St"], [-262.5, "Horizon St"]]
const LUMEN_CORNER := 6.4         ## m from both street centres: on the 0.75 m sidewalk band, clear of the kerb (6.0)
static func lumen_corners(footprints: Array) -> Array:
	var out := []
	for ns in LUMEN_NS:
		for ew in LUMEN_EW:
			var x: float = ns[0]; var z: float = ew[0]
			if x > 60.0 and z > -60.0: continue                    # the east street only through the Heights
			for flip: float in [1.0, -1.0]:
				var p := Vector2(x + LUMEN_CORNER * flip, z + LUMEN_CORNER * flip)
				var blocked := false
				for f in footprints:
					var c: Vector3 = f.c; var s: Vector3 = f.s
					if absf(p.x - c.x) < s.x * 0.5 + 0.15 and absf(p.y - c.z) < s.z * 0.5 + 0.15: blocked = true; break
				if blocked: continue
				# blade A (the N–S street) runs along z, blade B (the cross street) along x — each pointing AWAY from the crossing
				out.append({"p": p, "arms": [[ns[1], Vector2(0, flip)], [ew[1], Vector2(flip, 0)]], "z": z})
	return out

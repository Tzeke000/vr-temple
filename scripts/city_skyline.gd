extends Node3D
## LUMEN'S SKYLINE STAND-IN (perf-1105, the 8 ms plan step 1; Zeke 11-04: "only the player's CURRENT destination at full
## detail"). An HLOD for the whole of Lumen: every BIG piece of the city (≥ BIG m — towers, slabs, the viaduct, bridges,
## the ground) merged into ONE mesh per kit cell, one material, no shadows, built once after the city. city.gd shows
## it and hides the full city (visuals only: colliders, props, movers, the gates keep working) whenever the local player
## isn't in Lumen; inside Lumen it stands in for the cells past FAR_M (the full big pieces end there).
##
## The stand-in is drawn by a copy of the city's own facade shading — the same floors, bays, lit-window hash, day/night
## (`city_lights`), computed from per-vertex data baked here (the facade shaders read the INSTANCE's scale/origin, which a
## merged mesh doesn't have). So a building looks the same in both; what the stand-in lacks is the small stuff (signs,
## holo ads, kerbs, lamps, cars, rooftop clutter, trees), which the full city already hides at 150–400 m.
##
## OCCLUDERS (inside Lumen): every box tower ≥ OCC_MIN_H tall with ≥ OCC_MIN_A m² of footprint becomes an inset occluder
## box (city2.gd's rule), one ArrayOccluder3D per cell; city.gd turns occlusion culling on while you're in Lumen.
const Kit := preload("res://scripts/city_kit.gd")
const CELL := 110.0                  ## m — the city kit's own batch cell (same grid: the far handover lines up)
const BIG := 8.0                     ## m — a piece whose world box is this long on some side joins the stand-in
const OCC_MIN_H := 12.0
const OCC_MIN_A := 150.0
const OCC_INSET := 0.4
## styles carried in CUSTOM0.z: the kit facade's own (0 … 1, COLOR.a in the kit), PLAIN (StandardMaterial3D: lit vertex
## colour), NEON (unshaded glow)
const S_PLAIN := -1.0
const S_NEON := -2.0
const S_INSTANCE := -9.0             ## (build only) a kit facade: the style is the instance colour's alpha

var cells := {}                      ## Vector2i -> MeshInstance3D
var occluders: Array = []            ## OccluderInstance3D
var occ_explicit := 0                ## (skylobby-1114, tests) occluder boxes from builders' "occ_boxes" lists
var pieces := 0
var verts := 0
var build_ms := 0
var _acc := {}                       ## Vector2i -> {v, n, c, cu, uv2, idx}
var _occ := {}                       ## Vector2i -> [PackedVector3Array, PackedInt32Array]
var _unit := {}                      ## mesh rid -> [verts, normals, idx]
var _mat: ShaderMaterial
## (flicker2-1112) NO SURFACE DRAWN TWICE. Every full-city geometry the stand-in copies (GeometryInstance3D -> [home cell, pieces,
## always]) gives ALL its pieces to ONE "home" cell (the one its own box centre is in) and link() makes that cell its Godot
## VISIBILITY PARENT: the engine then draws the full pieces only while the camera is inside the cell's visibility_range_begin and
## the cell only outside it — one distance, one hysteresis, so the two copies never both draw (before: the full pieces ended at
## FAR_M + 30 from THEIR centre and the cell began at FAR_M − 20 from ITS centre ⇒ both drew the same faces 280–330 m out and
## z-fought — measured, harness flicker_zfight.py). A source with NO range (drawn at every distance by design, e.g. the Lumen
## dressing's one-batch-per-material kit) can't hand over: its copy is flagged (vertex COLOR.a = 0) and the stand-in shader
## collapses it while the full city is shown (`full_city`), so in Lumen only the full one draws; out of Lumen only the copy.
var sources := {}                    ## GeometryInstance3D -> [home cell, pieces, always, its range end at build]
var keep_arrays := false             ## (tests) keep each cell's baked arrays in `baked` (a headless renderer can't read a mesh back)
var baked := {}

## city = Lumen's root (city.gd). `skip` = nodes never merged (props, gates, movers, me)
func build(city: Node3D, skip: Array) -> void:
	name = "LumenSkyline"
	var t0 := Time.get_ticks_msec()
	var inv := global_transform.affine_inverse()
	_walk(city, inv, skip)
	_mat = _material()
	for k in _acc:
		var a: Dictionary = _acc[k]
		if a.idx.is_empty(): continue
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = a.v; arr[Mesh.ARRAY_NORMAL] = a.n; arr[Mesh.ARRAY_COLOR] = a.c
		arr[Mesh.ARRAY_CUSTOM0] = a.cu; arr[Mesh.ARRAY_TEX_UV2] = a.uv2; arr[Mesh.ARRAY_INDEX] = a.idx
		if keep_arrays: baked[k] = arr
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		var mi := MeshInstance3D.new(); mi.mesh = m; mi.material_override = _mat; mi.name = "Sky_%d_%d" % [k.x, k.y]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi); Solid.decor(mi)
		cells[k] = mi
		verts += a.v.size()
	for k in _occ:
		var oc := ArrayOccluder3D.new(); oc.set_arrays(_occ[k][0], _occ[k][1])
		var oi := OccluderInstance3D.new(); oi.occluder = oc; oi.name = "Occ_%d_%d" % [k.x, k.y]
		add_child(oi); occluders.append(oi)
	_acc.clear(); _occ.clear(); _unit.clear()
	build_ms = Time.get_ticks_msec() - t0

func _walk(n: Node, inv: Transform3D, skip: Array) -> void:
	if n == self or n in skip or n.get("prop_id") != null or n is RigidBody3D or n is AnimatableBody3D or n is CharacterBody3D: return
	if n is Label3D or n is GPUParticles3D or n is CPUParticles3D: return
	if n.has_meta("no_standin"): return          # (construct-1111) baked near props / a shadows-only proxy: never in the stand-in
	if n.has_meta("occ_boxes") and n is Node3D: _occ_boxes(n as Node3D, inv)   # (skylobby-1114) explicit occluders (city_big sky_occ)
	if n is MultiMeshInstance3D: _mmi(n as MultiMeshInstance3D, inv)
	elif n is MeshInstance3D: _mi(n as MeshInstance3D, inv)
	for ch in n.get_children(): _walk(ch, inv, skip)

## what the full city's material is, as a stand-in style: [style or -1 for "per instance colour alpha", mapping, colour]
func _style(m: Material) -> Array:
	if m == Kit.mat("facade"): return [S_INSTANCE, 0, null]
	if m == Kit.mat("facade_round"): return [S_INSTANCE, 1, null]
	if m == Kit.mat("facade_twist"): return [S_INSTANCE, 2, null]
	if m == Kit.mat("neon"): return [S_NEON, 0, null]
	if Kit._mats.has("bk_facade") and m == Kit._mats["bk_facade"]: return [S_INSTANCE, 0, null]   # (tallcore-1112) the building kit's towers
	if m is StandardMaterial3D:
		var sm := m as StandardMaterial3D
		if sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or sm.albedo_texture != null: return []
		return [S_PLAIN, 0, null if sm.vertex_color_use_as_albedo else sm.albedo_color]
	if m is ShaderMaterial and (m as ShaderMaterial).shader and (m as ShaderMaterial).shader.code.contains("float u = abs(wnrm.x) > 0.5 ? wpos.z : wpos.x;"):
		return [0.75, 3, null]                         # city.gd's core window material (punched windows, world-space bays)
	return []                                          # holo ads, glass, water, anything see-through: not in the stand-in

func _mmi(mi: MultiMeshInstance3D, inv: Transform3D) -> void:
	var mm := mi.multimesh
	if mm == null or mm.mesh == null or mm.transform_format != MultiMesh.TRANSFORM_3D: return
	var st := _style(mi.material_override if mi.material_override else mm.mesh.surface_get_material(0))
	if st.is_empty(): return
	var bb := mm.mesh.get_aabb()
	var base := inv * mi.global_transform
	var home := _home(mi, inv); var always := mi.visibility_range_end <= 0.0
	for i in mm.instance_count:
		var xf: Transform3D = base * mm.get_instance_transform(i)
		if (xf * bb).get_longest_axis_size() < BIG: continue
		var col: Color = st[2] if st[2] != null else (mm.get_instance_color(i) if mm.use_colors else Color.WHITE)
		_src(mi, _piece(mm.mesh, xf, col, st, home, always))

func _mi(mi: MeshInstance3D, inv: Transform3D) -> void:
	if mi.mesh == null or mi.mesh.get_surface_count() == 0: return
	var xf := inv * mi.global_transform
	if (xf * mi.mesh.get_aabb()).get_longest_axis_size() < BIG: return
	var st := _style(mi.material_override if mi.material_override else mi.mesh.surface_get_material(0))
	if st.is_empty(): return
	_src(mi, _piece(mi.mesh, xf, st[2] if st[2] != null else Color.WHITE, st, _home(mi, inv), mi.visibility_range_end <= 0.0))

## the cell a full-city geometry hands over to: the one its own box centre (skyline-local) is in
func _home(gi: GeometryInstance3D, inv: Transform3D) -> Vector2i:
	var c := ((inv * gi.global_transform) * gi.get_aabb()).get_center()
	return Vector2i(int(floor(c.x / CELL)), int(floor(c.z / CELL)))

func _src(gi: GeometryInstance3D, added: bool) -> void:
	if not added: return
	if not sources.has(gi): sources[gi] = [Vector2i.ZERO, 0, gi.visibility_range_end <= 0.0, gi.visibility_range_end]
	sources[gi][0] = _last_home; sources[gi][1] += 1

## (flicker2-1112) after build(): every full-city source with a range hands over to its home cell (Godot HLOD). Its own range
## end, if it was the district class (≥ 450 m, i.e. "until the stand-in takes over"), is cleared: the parent decides. The
## detail classes (220 / 400 m, cross-fading out) keep theirs. Returns {linked, always, kept_end}.
func link() -> Dictionary:
	var st := {"linked": 0, "always": 0, "kept_end": 0}
	for gi in sources:
		var g := gi as GeometryInstance3D
		if not is_instance_valid(g): continue
		if sources[gi][2]: st.always += 1; continue
		var cell: Node = cells.get(sources[gi][0])
		if cell == null: continue
		g.visibility_parent = g.get_path_to(cell)
		if g.visibility_range_end >= 450.0: g.visibility_range_end = 0.0; g.visibility_range_end_margin = 0.0
		else: st.kept_end += 1
		st.linked += 1
	return st

## one piece → its cell's arrays. Per vertex: CUSTOM0 = (u along the facade in m, face id, style, side 0/1),
## UV2 = floor(instance origin xz × 0.37) (the facade's per-building window hash) — exactly what the kit facade shaders compute
var _last_home := Vector2i.ZERO
## `home` = the cell the piece's geometry joins (its source's, see link()); the occluder stays in the piece's own cell
func _piece(mesh: Mesh, xf: Transform3D, col: Color, st: Array, home: Vector2i, always := false) -> bool:
	var u3: Array = _unit_arrays(mesh)
	var sv: PackedVector3Array = u3[0]; var sn: PackedVector3Array = u3[1]; var si: PackedInt32Array = u3[2]
	if sv.is_empty(): return false
	var kp := Vector2i(int(floor(xf.origin.x / CELL)), int(floor(xf.origin.z / CELL)))
	var k := home; _last_home = home
	if not _acc.has(k): _acc[k] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "cu": PackedFloat32Array(), "uv2": PackedVector2Array(), "idx": PackedInt32Array()}
	var a: Dictionary = _acc[k]
	# (packed arrays are copy-on-write: take them OUT of the dictionary while appending, else every piece copies them all)
	var av: PackedVector3Array = a.v; var an: PackedVector3Array = a.n; var ac: PackedColorArray = a.c
	var acu: PackedFloat32Array = a.cu; var auv: PackedVector2Array = a.uv2; var aidx: PackedInt32Array = a.idx
	a.v = null; a.n = null; a.c = null; a.cu = null; a.uv2 = null; a.idx = null
	var style: float = col.a if st[0] == S_INSTANCE else st[0]   # kit facades: the style rides the instance colour's alpha
	var mapping: int = st[1]
	var scl := Vector3(xf.basis.x.length(), xf.basis.y.length(), xf.basis.z.length())
	var gxf := global_transform                         # the facade shaders hash + lay bays in WORLD coordinates
	var go: Vector3 = gxf * xf.origin
	var org := Vector2(go.x, go.z)
	var hsh := Vector2(floor(org.x * 0.37), floor(org.y * 0.37)) if mapping != 3 else Vector2.ZERO
	var nb := xf.basis.inverse().transposed()
	var b0 := av.size()
	for i in sv.size():
		var p: Vector3 = sv[i]; var n: Vector3 = sn[i]
		var w: Vector3 = xf * p
		var wn: Vector3 = (nb * n).normalized()
		var u := 0.0; var face := 0.0; var side := 0.0
		match mapping:
			1:                                             # round tower: arc length
				u = atan2(p.z, p.x) * scl.x * 0.5; face = 3.0; side = 1.0 if absf(n.y) < 0.5 else 0.0
			3:                                             # city.gd core: world-space bays (u offset so fract(u/3 + .5) = fract(u_w/3))
				var wx := absf(wn.x) > 0.5
				var gw: Vector3 = gxf * w
				u = (gw.z if wx else gw.x) - 1.5; face = (signf(wn.x) * 37.0) if wx else (signf(wn.z) * 71.0)
				side = 1.0 if absf(wn.y) < 0.5 else 0.0
			_:                                             # box / twisted prism: the un-twisted local face
				var q := p; var qn := n
				if mapping == 2:
					var ang := -Kit.TWIST * (p.y + 0.5)
					q = Vector3(cos(ang) * p.x + sin(ang) * p.z, p.y, -sin(ang) * p.x + cos(ang) * p.z)
					qn = Vector3(cos(ang) * n.x + sin(ang) * n.z, n.y, -sin(ang) * n.x + cos(ang) * n.z)
				var xface := absf(qn.x) > absf(qn.z)
				u = q.z * scl.z if xface else q.x * scl.x
				face = signf(qn.x) * 37.0 if xface else signf(qn.z) * 71.0
				side = 1.0 if absf(qn.y) < 0.5 else 0.0
		av.append(w); an.append(wn); ac.append(Color(col.r, col.g, col.b, 0.0 if always else 1.0)); auv.append(hsh)
		acu.append_array(PackedFloat32Array([u, face, style, side]))
	for j in si: aidx.append(b0 + j)
	a.v = av; a.n = an; a.c = ac; a.cu = acu; a.uv2 = auv; a.idx = aidx
	pieces += 1
	if mesh == Kit.mesh("box") or mapping == 3: _occluder(kp, xf, scl)
	return true

func _unit_arrays(mesh: Mesh) -> Array:
	var id := mesh.get_rid()
	if _unit.has(id): return _unit[id]
	var arr: Array = (mesh as PrimitiveMesh).get_mesh_arrays() if mesh is PrimitiveMesh else mesh.surface_get_arrays(0)   # (CPU-side for primitives)
	if arr.size() < Mesh.ARRAY_MAX or arr[Mesh.ARRAY_VERTEX] == null:
		_unit[id] = [PackedVector3Array(), PackedVector3Array(), PackedInt32Array()]; return _unit[id]
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty():
		for i in v.size(): idx.append(i)
	if n.size() != v.size(): n.resize(v.size())
	_unit[id] = [v, n, idx]
	return _unit[id]

## an inset occluder box for an upright box piece (rotated about Y only) tall + wide enough
static var OCCLUDE := OS.get_environment("IRIS_NO_LUMEN_OCC") == ""   ## (A/B: Godot culls stereo from ONE combined view — if a
																		##  building ever vanishes in one eye only, this is the switch)
func _occluder(k: Vector2i, xf: Transform3D, scl: Vector3) -> void:
	if not OCCLUDE: return
	if scl.y < OCC_MIN_H or scl.x * scl.z < OCC_MIN_A or scl.x < 2.0 * OCC_INSET + 1.0 or scl.z < 2.0 * OCC_INSET + 1.0: return
	if absf(xf.basis.y.normalized().dot(Vector3.UP)) < 0.999: return
	if xf.origin.y - scl.y * 0.5 > 1.0: return            # ground-standing towers only: never a sky bridge / gantry / ring you fly under
	if not _occ.has(k): _occ[k] = [PackedVector3Array(), PackedInt32Array()]
	var v: PackedVector3Array = _occ[k][0]; var idx: PackedInt32Array = _occ[k][1]
	var b := v.size()
	var hx := 0.5 - OCC_INSET / scl.x; var hz := 0.5 - OCC_INSET / scl.z
	var lo := -0.5; var hi := 0.5 - OCC_INSET / scl.y
	for y in [lo, hi]:
		for c in [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]:
			v.append(xf * Vector3(c.x, y, c.y))
	for i in 4:
		var j := (i + 1) % 4
		idx.append_array([b + i, b + j, b + 4 + j, b + i, b + 4 + j, b + 4 + i])
	idx.append_array([b + 4, b + 5, b + 6, b + 4, b + 6, b + 7])
	_occ[k] = [v, idx]

## (skylobby-1114, DK-112) EXPLICIT occluders a builder lists on its node (meta "occ_boxes" = [[AABB node-local, inset], …]): solid
## pieces the ground-standing rule above can't see — an enterable supertall is cut into pieces round its sky lobbies, every one of
## them elevated (city_big.gd sky_occ). Each is inset on all six faces (it's not on the ground); the builder vouches that it is
## solid and wraps no room.
func _occ_boxes(n: Node3D, inv: Transform3D) -> void:
	if not OCCLUDE: return
	var to := inv * n.global_transform
	for e in n.get_meta("occ_boxes"):
		var bb: AABB = e[0]; var ins: float = e[1]
		var lo := bb.position + Vector3.ONE * ins; var hi := bb.end - Vector3.ONE * ins
		if hi.x <= lo.x or hi.y <= lo.y or hi.z <= lo.z: continue
		var ctr := to * ((lo + hi) * 0.5)
		var k := Vector2i(int(floor(ctr.x / CELL)), int(floor(ctr.z / CELL)))
		if not _occ.has(k): _occ[k] = [PackedVector3Array(), PackedInt32Array()]
		var v: PackedVector3Array = _occ[k][0]; var idx: PackedInt32Array = _occ[k][1]
		var b := v.size()
		for y in [lo.y, hi.y]:
			for c in [Vector2(lo.x, lo.z), Vector2(hi.x, lo.z), Vector2(hi.x, hi.z), Vector2(lo.x, hi.z)]:
				v.append(to * Vector3(c.x, y, c.y))
		for i in 4:
			var j := (i + 1) % 4
			idx.append_array([b + i, b + j, b + 4 + j, b + i, b + 4 + j, b + 4 + i])
		idx.append_array([b + 4, b + 5, b + 6, b + 4, b + 6, b + 7, b, b + 2, b + 1, b, b + 3, b + 2])   # top + bottom (it's in the air)
		_occ[k] = [v, idx]
		occ_explicit += 1

## the city's facade shading, from baked per-vertex data (city_kit.gd _facade + city.gd _window_material, same constants)
func _material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode shadows_disabled;
global uniform float city_lights;
uniform bool full_city = false; // (flicker2-1112) the full city is shown: copies of its no-range pieces (COLOR.a 0) collapse
varying vec3 wpos;
varying float fu;     // u along the facade (m): the only per-face value that INTERPOLATES
varying flat vec3 fd; // face, style, side — (flicker-1112) FLAT: per-face constants. Interpolated, their float error
varying flat vec2 org;//   × the window hash's 43758 = a different lit/unlit pick per PIXEL that changes as the camera moves
void vertex() {       //   (the stand-in's windows sparkled: measured, harness flicker.sh). city2.gd learnt this first.
	if (full_city && COLOR.a < 0.5) { VERTEX = vec3(0.0); }   // zero-area: never rasterised (the full piece draws it)
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	fu = CUSTOM0.x; fd = CUSTOM0.yzw; org = UV2;
}
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
WIN_AA_HERE
void fragment() {
	vec3 base = COLOR.rgb; float st = fd.y;
	if (st < -1.5) { ALBEDO = vec3(0.0); EMISSION = base * mix(1.1, 2.2, city_lights); }
	else if (st < -0.5) { ALBEDO = base; ROUGHNESS = 0.85; }
	else {
		float side = fd.z; float u = fu; float face = fd.x;
STYLE_HERE
		float RATE = win_rate(SCREEN_UV, int(VIEW_INDEX));
		float fwy = fwidth(wpos.y / fh) / RATE; float fwx = fwidth(u / bay) / RATE;
		float win = side * win_pulse(wpos.y / fh, wb.x, wb.y, fwy) * win_pulse(u / bay + 0.5, wb.z, wb.w, fwx) * step(3.2, wpos.y);
		vec2 id = vec2(floor(u / bay + 0.5) + face, floor(wpos.y / fh)) + org;
		float r = h21(id);
		float thr = mix(max(lit, 0.9), lit, city_lights);
		float lon = mix(step(thr, r), 1.0 - thr, win_far(fwx, fwy));   // (flicker-1112) Kit.WIN_AA
		if (st > 0.375 && st < 0.625) litc = mix(vec3(1.0, 0.72, 0.42), mix(vec3(0.6, 0.85, 1.0), vec3(1.0, 0.45, 0.75), step(0.85, h21(id + 7.0))), step(0.6, h21(id + 3.0)));
		vec3 wall = base * (side > 0.5 ? 1.0 : 0.55) * (1.0 - band * 0.35);
		ALBEDO = mix(wall, glass, win);
		ROUGHNESS = mix(0.85, 0.12, win);
		METALLIC = win * 0.4;
		EMISSION = win * lon * litc * 0.9 * mix(0.15, 1.0, city_lights);
	}
}
""".replace("WIN_AA_HERE", Kit.WIN_AA).replace("STYLE_HERE", Kit.STYLE_SWITCH)
	var m := ShaderMaterial.new(); m.shader = sh
	return m

func describe() -> Dictionary:
	return {"cells": cells.size(), "sources": sources.size(), "pieces": pieces, "verts": verts, "occluders": occluders.size(), "occ_explicit": occ_explicit, "build_ms": build_ms}

extends Node
## THE Z-FIGHT AUDIT (flicker3-1113, DK-116 — Zeke 11-12 23:09–23:11 in VR on the live build: the Aurelion lobby's division
## sign "is INSIDE of [the panel] and it's GLITCHING — FLICKERING, almost SEIZURE-ISH" + "the ground OF THE ELEVATOR" flickers
## while the car rides up. His rule: "it needs to be a COUPLE MILLIMETERS AWAY from it — FLOATING ON it, not actually IN the
## thing"). A photosensitivity class, so it is audited world-wide, geometrically (fast, deterministic — no frames):
##   Z1 OVERLAYS FLOAT: every world overlay — a non-billboard Label3D's text, a TextBoard backing (the hologram card behind the
##      words), every hologram box (holo_board MultiMeshes / meshes: each face), every Quad/Plane mesh (decal-like) — against
##      every mesh triangle around it: a PARALLEL triangle (≤ 1.8°) that OVERLAPS it (≥ 1 cm² in its plane) closer than
##      MIN_GAP (2 mm) on either side = coplanar = z-fight. (The lore signs: the label 6 mm off the plinth, its backing 6 mm
##      behind the words ⇒ the card exactly IN the plinth face.)
##   Z2 MOVING PLATFORMS: every lift car (meta lift_car) set at each of its stops — its faces vs the static world's faces that
##      face the SAME way (back-to-back faces can't both be seen) closer than MIN_GAP and overlapping = the floor fights the
##      floor it stops on (the express car's floor sat exactly on the lobby slab).
##   Z3 NO WORLD-SPACE PATTERN ON A MOVING BODY: a shader that reads the WORLD position (MODEL_MATRIX * VERTEX, INV_VIEW_MATRIX
##      * VERTEX, NODE_POSITION_WORLD) on a mesh that rides a moving body (AnimatableBody3D / RigidBody3D / CharacterBody3D /
##      VehicleBody3D, or meta lift_car) slides its pattern across the surface as it moves — the car's marble veins raced
##      across its floor at 45 m/s (≈ 13 vein bands a second past every point). Unless its `object_space` uniform is on, or
##      the shader says `// world-anchored: <why>` (a world PLANE by design, e.g. liquid.gd's level surface — no pattern).
## Pairs whose draw ranges never meet (a near LOD that ends where its far copy begins: the river's surfaces) can't fight.
## Run: --nettest=zfight --buildall=1 (harness zfight.py, Xvfb + the real renderer — the dummy renderer drops MultiMesh data).
## Prints "[zfight] PASS|FAIL <check>" + "[zfight] hit …" lines (the worst first).
const MIN_GAP := 0.002
const PAR := 0.9995
const MIN_AREA := 1e-4
const CELL := 4.0
const FCELL := 0.25              ## (zfight-perf 11-19) per-TRIANGLE broad phase: the 21.8k-tri lift car sat in 1-8 coarse cells, so every world
                                  ## triangle near it was tested against ALL its triangles (Z2 > 20 min on int7d, ~7 min on main)
var T := {}
var info: Array = []
var hits: Array = []          ## [kind, overlay path, geometry path, gap mm, area cm², where]
var ov: Array = []            ## overlays: {c, u, v, n, hu, hv, path, node, aabb}
var grid := {}                ## cell → [overlay index]
var big_ov: Array = []        ## overlays too big for fgrid (always candidates)
var fgrid := {}               ## FCELL cell → [overlay index]

func run(n, _which: String) -> void:
	Engine.max_fps = 0
	var w: Node3D = n.world
	await get_tree().create_timer(1.0).timeout
	var city = w.get_node_or_null("City")
	var big = city.get("big") if city else null
	for i in 900:
		if big and big.built: break
		await get_tree().process_frame; big = city.get("big") if city else null
	if city and city.get("skyline") != null and city.has_method("_lod_apply"):
		city._lod_apply(true); city.set("_lod_t", 1e12)
	var dest = w.get_node_or_null("Destinations")
	if dest:
		dest.set_physics_process(false)
		for id in dest.cities:
			dest.ensure(id)
			var c: Dictionary = dest.cities[id]
			if c.node: c.node.visible = true; c.node.process_mode = Node.PROCESS_MODE_INHERIT; c.shown = true
		if dest.line: dest.line.visible = true; dest.line.process_mode = Node.PROCESS_MODE_INHERIT
	if w.player and w.player is Node3D:
		w.player.set_physics_process(false); (w.player as Node3D).global_position = Vector3(0, 3000, 0)
	for i in 6: await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	var skip: Array = [w.player] if w.player else []
	var lifts := w.find_children("*", "AnimatableBody3D", true, false).filter(func(b): return b.has_meta("lift_car"))
	_collect_overlays(w, skip)
	var ng := _scan_geometry(w, skip)
	var nz1 := hits.size()
	var tags := {}
	for o in ov: tags[o.tag] = int(tags.get(o.tag, 0)) + 1
	info.append("Z1 overlays by kind: %s" % tags)
	info.append("Z1: %d overlays vs %d geometry sources near them, %d ms" % [ov.size(), ng, Time.get_ticks_msec() - t0])
	T["Z1 every overlay (text, text backing, hologram face, quad) floats ≥ %d mm off every parallel surface it covers: %d coplanar (of %d overlays)" % [int(MIN_GAP * 1000), nz1, ov.size()]] = nz1 == 0 and ov.size() > 100
	# Z2
	var z2 := 0; var stops := 0
	var _prof := OS.get_environment("ZFIGHT_PROF") != ""
	if _prof: print("[zfight] prof Z2 %d lift cars" % lifts.size())
	for car in lifts:
		var el = car.get_parent()
		var ys: Array = el.get("ys") if el and el.get("ys") != null else []
		if _prof: print("[zfight] prof Z2 car %s stops %d t=%d" % [car.get_path(), ys.size(), Time.get_ticks_msec()])
		var keep: Vector3 = (car as Node3D).position
		for y in ys:
			(car as Node3D).position = Vector3(keep.x, float(y), keep.z); stops += 1
			z2 += _car_vs_static(w, car as Node3D, skip, "stop y %.2f" % float(y))
		(car as Node3D).position = keep
	if _prof: print("[zfight] prof Z2 done t=%d" % Time.get_ticks_msec())
	T["Z2 every lift car at each of its stops (%d cars, %d stops): no face coplanar with the static world's: %d" % [lifts.size(), stops, z2]] = z2 == 0 and stops > 0
	# Z3
	var z3: Array = _world_space_on_movers(w)
	T["Z3 no world-space pattern on a moving body: %d" % z3.size()] = z3.is_empty()
	for s in z3: print("[zfight] hit Z3 ", s)
	hits.sort_custom(func(a, b): return a[4] > b[4])
	for h in hits.slice(0, 60): print("[zfight] hit %s %s  vs  %s  gap %.1f mm  overlap %.1f cm²  at %s" % h)
	for line in info: print("[zfight] info ", line)
	for k in T: print("[zfight] %s %s" % ["PASS" if T[k] else "FAIL", k])
	print("[zfight] DONE")

# ---------------------------------------------------------------- overlays
func _add(c: Vector3, u: Vector3, v: Vector3, hu: float, hv: float, node: Node, tag: String) -> void:
	if hu <= 1e-4 or hv <= 1e-4: return
	var nrm := u.cross(v)
	if nrm.length() < 1e-6 or not c.is_finite(): return
	var o := {"c": c, "u": u.normalized(), "v": v.normalized(), "n": nrm.normalized(), "hu": hu, "hv": hv, "node": node, "tag": tag}
	var e := u.normalized() * hu; var f := v.normalized() * hv
	var ab := AABB(c, Vector3.ZERO)
	for p in [c + e + f, c + e - f, c - e + f, c - e - f]: ab = ab.expand(p)
	o["aabb"] = ab.grow(MIN_GAP * 2.0)
	var i := ov.size(); ov.append(o)
	for k in _cells(o.aabb): (grid.get_or_add(k, []) as Array).append(i)
	var oab: AABB = o["aabb"]; var fa := (oab.position / FCELL).floor(); var fb := (oab.end / FCELL).floor()
	if (fb.x - fa.x + 1) * (fb.y - fa.y + 1) * (fb.z - fa.z + 1) <= 512:   # big overlays stay coarse-only (found via cand)
		for x in range(int(fa.x), int(fb.x) + 1):
			for y in range(int(fa.y), int(fb.y) + 1):
				for z in range(int(fa.z), int(fb.z) + 1): (fgrid.get_or_add(Vector3i(x, y, z), []) as Array).append(i)
	else: big_ov.append(i)

func _cells(ab: AABB) -> Array:
	var out := []
	var a := (ab.position / CELL).floor(); var b := (ab.end / CELL).floor()
	if (b - a).length() > 64: return out                  # (a huge overlay: skip the cell spray; not a sign)
	for x in range(int(a.x), int(b.x) + 1):
		for y in range(int(a.y), int(b.y) + 1):
			for z in range(int(a.z), int(b.z) + 1): out.append(Vector3i(x, y, z))
	return out

func _skipped(n: Node, skip: Array) -> bool:
	for s in skip:
		if s and (n == s or (s as Node).is_ancestor_of(n)): return true
	return false

var _holo_shaders := {}
## drawn as a hologram: meta holo_board, or a material whose shader is one of the hologram templates (holo_board.gd's cards,
## the city kit's "holo" / "holobox" pieces — batched into kit meshes with no meta of their own)
func _is_holo(gi: GeometryInstance3D) -> bool:
	if gi.has_meta("holo_board"): return true
	if _holo_shaders.is_empty():
		var HB = load("res://scripts/holo_board.gd"); var CK = load("res://scripts/city_kit.gd")
		for m in [HB.material(false), HB.material(true), HB.material(false, true), HB.material(false, false, true), CK.mat("holo"), CK.mat("holobox"), CK.mat("holobox_special")]:
			if m is ShaderMaterial and m.shader: _holo_shaders[m.shader] = true
	var mats: Array = [gi.material_override]
	if gi is MeshInstance3D and (gi as MeshInstance3D).mesh:
		for i in (gi as MeshInstance3D).mesh.get_surface_count(): mats.append((gi as MeshInstance3D).get_active_material(i))
	if gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh and (gi as MultiMeshInstance3D).multimesh.mesh:
		var mm := (gi as MultiMeshInstance3D).multimesh.mesh
		for i in mm.get_surface_count(): mats.append(mm.surface_get_material(i))
	for m in mats:
		if m is ShaderMaterial and (m as ShaderMaterial).shader and _holo_shaders.has((m as ShaderMaterial).shader): return true
	return false

## every triangle of `f` (world) as an overlay (its bounding rectangle in its own plane)
func _tri_overlays(f: PackedVector3Array, node: Node, tag: String) -> void:
	for t in range(0, f.size() - 2, 3):
		var p0 := f[t]; var p1 := f[t + 1]; var p2 := f[t + 2]
		var tn := (p1 - p0).cross(p2 - p0)
		if tn.length_squared() < 1e-10: continue
		tn = tn.normalized()
		var u := (p1 - p0).normalized(); var v := tn.cross(u)
		var us := [0.0, (p1 - p0).dot(u), (p2 - p0).dot(u)]; var vs := [0.0, (p1 - p0).dot(v), (p2 - p0).dot(v)]
		var cu: float = (us.min() + us.max()) * 0.5; var cv: float = (vs.min() + vs.max()) * 0.5
		_add(p0 + u * cu + v * cv, u, v, (us.max() - us.min()) * 0.5, (vs.max() - vs.min()) * 0.5, node, tag)

func _collect_overlays(w: Node, skip: Array) -> void:
	for l in w.find_children("*", "Label3D", true, false):
		var lb := l as Label3D
		if not lb.is_visible_in_tree() or lb.billboard != BaseMaterial3D.BILLBOARD_DISABLED or lb.text.strip_edges() == "": continue
		if _skipped(lb, skip) or lb.has_meta("text_exempt") or not _drawn(lb): continue
		var g := lb.global_transform
		var sz: Vector2 = TextBoard.text_size(lb)
		var off: Vector2 = TextBoard._anchor_offset(lb, sz)
		_add(g * Vector3(off.x, off.y, 0), g.basis.x, g.basis.y, sz.x * 0.5 * g.basis.x.length(), sz.y * 0.5 * g.basis.y.length(), lb, "text")
		var b = lb.get_meta("text_board") if lb.has_meta("text_board") else null
		if b is Node3D and is_instance_valid(b):
			var bs: Vector2 = b.get("size"); var bo: Vector3 = b.get("offset")
			_add(g * bo, g.basis.x, g.basis.y, bs.x * 0.5 * g.basis.x.length(), bs.y * 0.5 * g.basis.y.length(), lb, "backing")
	for gi in w.find_children("*", "GeometryInstance3D", true, false):
		if not (gi as GeometryInstance3D).is_visible_in_tree() or _skipped(gi, skip): continue
		if (gi as GeometryInstance3D).visibility_range_begin > 0.0 or not _drawn(gi): continue
		if _flat_text(gi):                                 # (w8dfixb-1122) BATCHED words (TextMesh) are text overlays too
			_text_mesh_overlays(gi as GeometryInstance3D)
		elif gi is MultiMeshInstance3D and _is_holo(gi):
			var mm: MultiMesh = (gi as MultiMeshInstance3D).multimesh
			if mm == null or mm.mesh == null: continue
			var gx := (gi as Node3D).global_transform
			var cnt := mm.instance_count if mm.visible_instance_count < 0 else mini(mm.visible_instance_count, mm.instance_count)
			var base := mm.mesh.get_faces()
			for i in cnt:
				var xf := gx * mm.get_instance_transform(i)
				if xf.basis.determinant() == 0.0: continue
				if mm.mesh is BoxMesh: _box_faces(xf, mm.mesh.get_aabb(), gi, "holo")
				else: _tri_overlays(xf * base, gi, "holo")
		elif gi is MeshInstance3D and (gi as MeshInstance3D).mesh != null:
			var m := (gi as MeshInstance3D).mesh
			var xf := (gi as Node3D).global_transform
			if _is_holo(gi):
				if m is BoxMesh: _box_faces(xf, m.get_aabb(), gi, "holo")
				else: _tri_overlays(xf * m.get_faces(), gi, "holo")
			elif m is QuadMesh or m is PlaneMesh:
				var ab := m.get_aabb()
				if m is PlaneMesh: _add(xf * ab.get_center(), xf.basis.x, -xf.basis.z, ab.size.x * 0.5 * xf.basis.x.length(), ab.size.z * 0.5 * xf.basis.z.length(), gi, "quad")
				else: _add(xf * ab.get_center(), xf.basis.x, xf.basis.y, ab.size.x * 0.5 * xf.basis.x.length(), ab.size.y * 0.5 * xf.basis.y.length(), gi, "quad")

## (w8dfixb-1122, DK-8D-3) a node in NO camera's cull mask (layers 0) draws nothing — it can't fight anything. rb8d (f718999) made
## every pad's floor-words Label3D such a non-drawing PLACEHOLDER (its place + state; the PadWords TextMesh MultiMesh draws the
## words) and Z1 read the placeholder as a visible overlay lying 0.0 mm IN its own batched copy: 40 "coplanar" pads.
static func _drawn(gi: Node) -> bool:
	return not (gi is VisualInstance3D) or (gi as VisualInstance3D).layers != 0

## a FLAT TextMesh (depth 0) drawn by a MeshInstance3D or a MultiMesh = words printed on something: an overlay, not a surface.
## (An extruded TextMesh is a solid and stays a geometry source.)
static func _flat_text(gi: Node) -> bool:
	var m: Mesh = null
	if gi is MeshInstance3D: m = (gi as MeshInstance3D).mesh
	elif gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh: m = (gi as MultiMeshInstance3D).multimesh.mesh
	return m is TextMesh and (m as TextMesh).depth <= 1e-4

## (w8dfixb-1122) every drawn instance of a flat TextMesh = one "text" overlay (its words' box, in the mesh's own x/y plane).
## Before this a batched word was audited as NOTHING: the pad words / their drop-shade could sit IN the glow disc unseen.
func _text_mesh_overlays(gi: GeometryInstance3D) -> void:
	var gx := gi.global_transform
	var xfs: Array = []
	var m: Mesh
	if gi is MeshInstance3D:
		m = (gi as MeshInstance3D).mesh; xfs.append(gx)
	else:
		var mm: MultiMesh = (gi as MultiMeshInstance3D).multimesh; m = mm.mesh
		var cnt := mm.instance_count if mm.visible_instance_count < 0 else mini(mm.visible_instance_count, mm.instance_count)
		var mirror: Array = gi.get_meta("xf", [])         # (power_temple.mm_xf's CPU mirror: headless can't read a MultiMesh back)
		for i in cnt: xfs.append(gx * (mirror[i] if i < mirror.size() and mirror[i] is Transform3D else mm.get_instance_transform(i)))
	var ab := m.get_aabb()
	for xf: Transform3D in xfs:
		if xf.basis.determinant() == 0.0: continue          # (a zero-scale instance = hidden words)
		_add(xf * ab.get_center(), xf.basis.x, xf.basis.y, ab.size.x * 0.5 * xf.basis.x.length(), ab.size.y * 0.5 * xf.basis.y.length(), gi, "text")

func _box_faces(xf: Transform3D, ab: AABB, node: Node, tag: String) -> void:
	var c := xf * ab.get_center(); var h := ab.size * 0.5
	var X := xf.basis.x; var Y := xf.basis.y; var Z := xf.basis.z
	for s in [-1.0, 1.0]:                                  # (u × v = the face's OUTWARD normal: a hit names the real face)
		_add(c + X * h.x * s, Y * s, Z, h.y * Y.length(), h.z * Z.length(), node, tag)
		_add(c + Y * h.y * s, Z * s, X, h.x * X.length(), h.z * Z.length(), node, tag)
		_add(c + Z * h.z * s, X * s, Y, h.x * X.length(), h.y * Y.length(), node, tag)

# ---------------------------------------------------------------- every mesh triangle near an overlay
func _sources(w: Node, skip: Array, also_skip_overlays := true) -> Array:
	var out := []
	for g in w.find_children("*", "GeometryInstance3D", true, false):
		if g is Label3D or g is SpriteBase3D or g is GPUParticles3D or g is CPUParticles3D: continue
		var gi := g as GeometryInstance3D
		if not gi.is_visible_in_tree() or gi.visibility_range_begin > 0.0 or _skipped(gi, skip) or not _drawn(gi): continue
		if also_skip_overlays and (_is_holo(gi) or _flat_text(gi)): continue
		if gi is MeshInstance3D:
			var m := (gi as MeshInstance3D).mesh
			if m == null or (gi as MeshInstance3D).skin != null: continue
			if m is QuadMesh or m is PlaneMesh: continue
		out.append(gi)
	return out

func _scan_geometry(w: Node, skip: Array) -> int:
	var n := 0
	var _prof := OS.get_environment("ZFIGHT_PROF") != ""
	if _prof: print("[zfight] prof start: %d overlays" % ov.size())
	for gi in _sources(w, skip):
		if _prof: print("[zfight] prof src %s mm=%s" % [gi.get_path(), (gi as MultiMeshInstance3D).multimesh.instance_count if gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh else -1])
		if gi is MeshInstance3D:
			var xf := (gi as Node3D).global_transform
			var ab := xf * (gi as MeshInstance3D).mesh.get_aabb()
			if _prof: print("[zfight] prof   aabb %s xf.o %s det %s" % [ab, xf.origin, xf.basis.determinant()])
			var cand := _near(ab)
			if _prof: print("[zfight] prof   near %d cand" % cand.size())
			if cand.is_empty(): continue
			n += 1
			_tri_vs(xf * (gi as MeshInstance3D).mesh.get_faces(), cand, gi, false)
			if _prof: print("[zfight] prof   tri done")
		elif gi is MultiMeshInstance3D:
			var mm: MultiMesh = (gi as MultiMeshInstance3D).multimesh
			if mm == null or mm.mesh == null: continue
			var gx := (gi as Node3D).global_transform
			if _near(gx * _mm_aabb(mm)).is_empty(): continue
			var base := PackedVector3Array(); var mab := mm.mesh.get_aabb()
			var cnt := mm.instance_count if mm.visible_instance_count < 0 else mini(mm.visible_instance_count, mm.instance_count)
			for i in cnt:
				var xf := gx * mm.get_instance_transform(i)
				if xf.basis.determinant() == 0.0: continue
				var cand := _near(xf * mab)
				if cand.is_empty(): continue
				if base.is_empty(): base = mm.mesh.get_faces()
				n += 1
				_tri_vs(xf * base, cand, gi, false)
	return n

## the overlays whose box meets a triangle's box, via the fine grid (+ the big ones); a big triangle keeps the coarse list
func _near_fine(tab: AABB, cand: Array) -> Array:
	var a := (tab.position / FCELL).floor(); var b := (tab.end / FCELL).floor()
	if (b.x - a.x + 1) * (b.y - a.y + 1) * (b.z - a.z + 1) > 64: return cand
	var out := {}
	for x in range(int(a.x), int(b.x) + 1):
		for y in range(int(a.y), int(b.y) + 1):
			for z in range(int(a.z), int(b.z) + 1):
				for i in fgrid.get(Vector3i(x, y, z), []): out[i] = true
	for i in big_ov: out[i] = true
	return out.keys()

func _mm_aabb(mm: MultiMesh) -> AABB:
	var ab := mm.get_aabb()
	return ab if ab.size != Vector3.ZERO else AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))

func _near(ab: AABB) -> Array:
	var out := {}
	var a := (ab.position / CELL).floor(); var b := (ab.end / CELL).floor()
	var cells := (b.x - a.x + 1) * (b.y - a.y + 1) * (b.z - a.z + 1)
	if cells > 4096:                                       # (a huge mesh: test against overlays directly)
		for i in ov.size():
			if (ov[i].aabb as AABB).intersects(ab): out[i] = true
		return out.keys()
	for x in range(int(a.x), int(b.x) + 1):
		for y in range(int(a.y), int(b.y) + 1):
			for z in range(int(a.z), int(b.z) + 1):
				for i in grid.get(Vector3i(x, y, z), []):
					if (ov[i].aabb as AABB).intersects(ab): out[i] = true
	return out.keys()

## triangles `f` (world) vs overlays `cand`: parallel, within MIN_GAP, overlapping ≥ MIN_AREA
func _tri_vs(f: PackedVector3Array, cand: Array, src: Node, same_facing_only: bool) -> void:
	var seen := {}
	for t in range(0, f.size() - 2, 3):
		var p0 := f[t]; var p1 := f[t + 1]; var p2 := f[t + 2]
		var tn := (p1 - p0).cross(p2 - p0)
		if tn.length_squared() < 1e-12: continue
		tn = tn.normalized()
		var tab := AABB(p0, Vector3.ZERO).expand(p1).expand(p2)
		var tc: Array = cand if cand.size() <= 64 else _near_fine(tab.grow(0.001), cand)
		for i in tc:
			if seen.has(i): continue
			var o: Dictionary = ov[i]
			if o.node == src or not _ranges_meet(o.node, src): continue
			if not (o.aabb as AABB).intersects(tab.grow(0.001)): continue
			var d := tn.dot(o.n)
			if absf(d) < PAR or (same_facing_only and d < 0.0): continue
			var gap := 0.0
			for p in [p0, p1, p2]: gap = maxf(gap, absf((p - o.c).dot(o.n)))
			if gap >= MIN_GAP - 1e-5: continue                # (2.0 mm is a couple of mm: clear)
			var area := _overlap(o, [p0, p1, p2])
			if area < MIN_AREA: continue
			seen[i] = true
			var lc: Vector3 = (o.node as Node3D).global_transform.affine_inverse() * o.c if o.node is Node3D else o.c
			hits.append([o.tag, _p(o.node), _p(src), gap * 1000.0, area * 1e4, "%s n %s (local %s) size %.2f×%.2f; its triangle %s %s %s" % [_fmt(o.c), _fmt(o.n), _fmt(lc), o.hu * 2.0, o.hv * 2.0, _fmt(p0), _fmt(p1), _fmt(p2)]])

## two LOD levels that never draw at the same distance (a near piece's range ends where the far one's begins) can't fight
func _ranges_meet(a, b) -> bool:
	if not (a is GeometryInstance3D and b is GeometryInstance3D): return true
	var ga := a as GeometryInstance3D; var gb := b as GeometryInstance3D
	if ga.visibility_range_end > 0.0 and ga.visibility_range_end <= gb.visibility_range_begin: return false
	if gb.visibility_range_end > 0.0 and gb.visibility_range_end <= ga.visibility_range_begin: return false
	return true

## the area (m²) of triangle `tri` (projected into overlay o's plane) inside o's rectangle
func _overlap(o: Dictionary, tri: Array) -> float:
	var poly: Array = []
	for p in tri:
		var r: Vector3 = p - o.c
		poly.append(Vector2(r.dot(o.u), r.dot(o.v)))
	var hu: float = o.hu; var hv: float = o.hv
	for e in [[Vector2(1, 0), hu], [Vector2(-1, 0), hu], [Vector2(0, 1), hv], [Vector2(0, -1), hv]]:
		poly = _clip(poly, e[0], e[1])
		if poly.size() < 3: return 0.0
	var a := 0.0
	for k in poly.size():
		var q0: Vector2 = poly[k]; var q1: Vector2 = poly[(k + 1) % poly.size()]
		a += q0.x * q1.y - q1.x * q0.y
	return absf(a) * 0.5

func _clip(poly: Array, nrm: Vector2, lim: float) -> Array:      # keep nrm·p ≤ lim
	var out := []
	for k in poly.size():
		var a: Vector2 = poly[k]; var b: Vector2 = poly[(k + 1) % poly.size()]
		var da := nrm.dot(a) - lim; var db := nrm.dot(b) - lim
		if da <= 0.0: out.append(a)
		if (da < 0.0) != (db < 0.0) and absf(da - db) > 1e-12: out.append(a + (b - a) * (da / (da - db)))
	return out

# ---------------------------------------------------------------- Z2: a lift car at a stop vs the static world
func _car_vs_static(w: Node, car: Node3D, skip: Array, where: String) -> int:
	var before := hits.size()
	var saved_ov := ov; var saved_grid := grid; var saved_fgrid := fgrid; var saved_big := big_ov
	ov = []; grid = {}; fgrid = {}; big_ov = []
	for g in car.find_children("*", "MeshInstance3D", true, false):
		var mi := g as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree() or mi.visibility_range_begin > 0.0: continue
		var f := mi.global_transform * mi.mesh.get_faces()
		for t in range(0, f.size() - 2, 3):              # each car triangle = an "overlay" (its bounding rect in its plane)
			var p0 := f[t]; var p1 := f[t + 1]; var p2 := f[t + 2]
			var tn := (p1 - p0).cross(p2 - p0)
			if tn.length_squared() < 1e-10: continue
			tn = tn.normalized()
			var u := (p1 - p0).normalized(); var v := tn.cross(u)
			var us := [0.0, (p1 - p0).dot(u), (p2 - p0).dot(u)]; var vs := [0.0, (p1 - p0).dot(v), (p2 - p0).dot(v)]
			var cu: float = (us.min() + us.max()) * 0.5; var cv: float = (vs.min() + vs.max()) * 0.5
			_add(p0 + u * cu + v * cv, u, v, (us.max() - us.min()) * 0.5, (vs.max() - vs.min()) * 0.5, mi, "car@" + where)
	var cskip := skip.duplicate(); cskip.append(car)
	var _prof := OS.get_environment("ZFIGHT_PROF") != ""
	var _srcs := _sources(w, cskip, false)
	if _prof: print("[zfight] prof Z2 stop %s: %d sources, %d car tris" % [where, _srcs.size(), ov.size()])
	var _pg = null; var _pt := Time.get_ticks_msec()
	for gi in _srcs:
		if _prof:
			var _now := Time.get_ticks_msec()
			if _pg != null and _now - _pt > 150: print("[zfight] prof Z2 SLOW %d ms %s faces=%d" % [_now - _pt, _pg.get_path(), (_pg as MeshInstance3D).mesh.get_faces().size() / 3 if _pg is MeshInstance3D and (_pg as MeshInstance3D).mesh else -1])
			_pg = gi; _pt = _now
		if false and _prof and gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh: print("[zfight] prof Z2 mm %s n=%d aabb0=%s" % [gi.get_path(), (gi as MultiMeshInstance3D).multimesh.instance_count, (gi as MultiMeshInstance3D).multimesh.get_aabb().size == Vector3.ZERO])
		if gi is MeshInstance3D:
			var xf := (gi as Node3D).global_transform
			var cand := _near(xf * (gi as MeshInstance3D).mesh.get_aabb())
			if not cand.is_empty(): _tri_vs(xf * (gi as MeshInstance3D).mesh.get_faces(), cand, gi, true)
		elif gi is MultiMeshInstance3D:
			var mm: MultiMesh = (gi as MultiMeshInstance3D).multimesh
			if mm == null or mm.mesh == null: continue
			var gx := (gi as Node3D).global_transform
			if _near(gx * _mm_aabb(mm)).is_empty(): continue
			var base := mm.mesh.get_faces(); var mab := mm.mesh.get_aabb()
			for i in mm.instance_count:
				var xf := gx * mm.get_instance_transform(i)
				if xf.basis.determinant() == 0.0: continue
				var cand := _near(xf * mab)
				if not cand.is_empty(): _tri_vs(xf * base, cand, gi, true)
	ov = saved_ov; grid = saved_grid; fgrid = saved_fgrid; big_ov = saved_big
	# (one hit per car triangle: collapse to one per (car mesh, static mesh))
	var uniq := {}; var keep := hits.slice(0, before)
	for h in hits.slice(before):
		var k: String = h[1] + "|" + h[2]
		if uniq.has(k): (uniq[k] as Array)[4] += h[4]; continue
		uniq[k] = h; keep.append(h)
	hits = keep
	return hits.size() - before

# ---------------------------------------------------------------- Z3: world-space shader patterns on moving bodies
const WORLD_POS := ["MODEL_MATRIX * vec4(VERTEX", "INV_VIEW_MATRIX * vec4(VERTEX", "NODE_POSITION_WORLD"]
func _world_space_on_movers(w: Node) -> Array:
	var out := []; var seen := {}
	for g in w.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if not _rides_mover(gi): continue
		var mats: Array = [gi.material_override]
		if gi is MeshInstance3D and (gi as MeshInstance3D).mesh:
			for i in (gi as MeshInstance3D).mesh.get_surface_count(): mats.append((gi as MeshInstance3D).get_active_material(i))
		for m in mats:
			var sm := m as ShaderMaterial
			if sm == null or sm.shader == null: continue
			var code := sm.shader.code
			var ws := false
			for k in WORLD_POS: ws = ws or code.contains(k)
			if not ws: continue
			if code.contains("object_space") and bool(sm.get_shader_parameter("object_space")): continue
			if code.contains("world-anchored:"): continue      # (a WORLD plane by design, its reason in the shader: the liquid level)
			var key := _p(gi) + "|" + str(sm.get_instance_id())
			if seen.has(key): continue
			seen[key] = true; out.append("%s (shader reads the world position, its body moves)" % _p(gi))
	return out

func _rides_mover(n: Node) -> bool:
	var p := n.get_parent()
	while p:
		if p.has_meta("lift_car"): return true
		if p is AnimatableBody3D or p is RigidBody3D or p is VehicleBody3D: return true
		p = p.get_parent()
	return false

func _p(n) -> String:
	if n == null or not is_instance_valid(n): return "?"
	var s := str((n as Node).get_path())
	var k := s.find("/World/")
	return s.substr(k + 7) if k >= 0 else s

func _fmt(v: Vector3) -> String: return "(%.2f, %.2f, %.2f)" % [v.x, v.y, v.z]

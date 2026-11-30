extends Node3D
## CITY v2 — a REAL district (Zeke 10-31: "You can model after REAL cities and roads"). Footprints, heights and the
## street grid come from OpenStreetMap (data/city2/<name>.json, made by tools/city2/osm_district.py — map data
## © OpenStreetMap contributors, ODbL; CREDITS.txt); every building is dressed by the seeded generator city2_gen.gd.
## Local frame: metres, +X east, +Z south, origin = the district's centre, ground = y 0 (roadway), sidewalks +0.15.
## Placed + streamed by destinations.gd (a slot in the real-cities row north of our City, reached from the teleport hub);
## scenes/city2_test.tscn shows it alone (stills + render cost, harness city2shots.sh).
##
## RENDER COST (Quest-class, the brief: ≤ the current City):
##   SHELLS   every building's real prism (walls + roof), merged per 60 m cell → ONE draw call per cell; windows/brick/
##            siding drawn by one facade shader in the same bays the modules use (so the LOD swap doesn't jump)
##   MODULES  MultiMesh per (mesh × 60 m × 80 m-high cell × tier) — one material per mesh (surface class in the alpha), two tiers of visibility range:
##              S  (window frames, shopfronts, doors, railings, mullions, AC) ≤ S_RANGE
##              M  (cornices, ledges, parapets, balconies, fire escapes, canopies, tanks, lane marks) ≤ M_RANGE
##            (a MultiMesh is culled + ranged as ONE box, from the camera to its centre — hence the small 3D cells)
##   SHADOWS  only shells + the M-tier parts that stick out (cornices, balconies, canopies, roof units): every shadow
##            caster is drawn again per shadow split — measured 10-31: shadows on every module = 2× the draw calls
##   COLLIDERS one StaticBody: a trimesh per cell for the shells (the exact footprint prisms), the ground + kerbs as a
##            trimesh, a BOX per hangable module (merged along runs) — city2_gen.gd
const Gen := preload("res://scripts/city2_gen.gd")
const Kit := preload("res://scripts/city_kit.gd")
const CELL := 60.0
static var CELL_H := float(OS.get_environment("C2_CELL_H")) if OS.get_environment("C2_CELL_H") != "" else 80.0
const S_RANGE := 70.0
const M_RANGE := 180.0                         ## (the fog has ~75 % of anything by 180 m)
const SHELL_RANGE := 700.0                     ## the fog (density 0.008) has everything by ~450 m
const SHELL_RANGE_TALL := 1400.0               ## a cell with a ≥ TALL_M tower: the skyline through the real cities' thinner fog
const TALL_M := 100.0                          ##   (destinations.gd CITY_FOG) — the far HLOD is the shell itself: walls + roof, no modules
const KERB := 0.15
static var M_SHADOWS := OS.get_environment("C2_M_SHADOWS") != "0"   ## (A/B) M-tier modules cast shadows
const SIDEWALK := Color(0.6, 0.59, 0.56)
const ASPHALT := Color(0.17, 0.17, 0.18)

var data := {}
var gen
var body: StaticBody3D
var built_ms := 0
var _batches := {}
var _shell := {}                               ## cell -> {st: SurfaceTool}
var _shell_col := {}                           ## cell -> PackedVector3Array (collider triangles)
var _shell_top := {}                           ## cell -> its tallest wall top (m): SHELL_RANGE_TALL
var counts := {"batches": 0, "instances": 0, "shells": 0, "shapes": 0, "shell_tris": 0}
static var _mods := {}
const TreeKit := preload("res://scripts/kit/tree_kit.gd")
const Subway := preload("res://scripts/subway.gd")
var city_id := ""                              ## the district id this was built from (its data file's name)
var holes: Array = []                          ## (subway2 11-01) the Row Line's stair openings here: Subway.street_holes()
static var _mats := {}

func build(name_or_path: String, seed := 1031) -> bool:
	var d = _load(name_or_path)
	return d != null and build_data(d, seed)

## build from a district dict (the JSON's shape). ground = false: buildings only (a prefab / kit piece — kit/building_prefab.gd)
func build_data(d: Dictionary, seed := 1031, ground := true) -> bool:
	var t0 := Time.get_ticks_msec()
	_plan(d, seed, ground)
	while _qi < _q.size(): _step()
	built_ms = Time.get_ticks_msec() - t0
	print("city2 build: %d ms (%d steps, worst step #%d %.1f ms)" % [built_ms, _q.size(), worst_step, worst_step_ms])
	return true

## the shaders every district uses, made + compiled NOW (destinations.gd at start, behind the boot cover): the first
## city's first shell / module batch made them inside its build — 40–57 ms frames each on arrival (cities4 hitch probe)
## …and every render PIPELINE they need (mesh format × material — Godot compiles one when an instance first appears: the
## sidewalks' 60 ms and the trees' 85 ms steps): a TINY district (a few of Midtown's buildings, one block, three trees)
## built under the ground at `parent` for 2 s, then freed — once the tree species are ready (a coroutine: never blocks).
static func warm(parent: Node3D = null) -> void:
	facade_mat(); module_mat(true); module_mat(false)
	TreeKit.prefetch()
	if parent == null: return
	LoadGate.hold("city2_warm", "city districts")                                    # (hitch-1111) the loading cover waits for this warm-up
	var tree := parent.get_tree()                                  # (bp-world-1116) held: `parent` may be freed across the awaits
	await TreeKit.warm_species(tree)                               # (the species table on a worker, once the loads are in)
	while not TreeKit.species_ready() and is_instance_valid(parent): await tree.create_timer(0.25).timeout
	if not is_instance_valid(parent): LoadGate.release("city2_warm"); return
	var f := FileAccess.open("res://data/city2/midtown_nyc.json", FileAccess.READ)
	if f == null: LoadGate.release("city2_warm"); return
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	var mini := {"size": 40.0, "region": "nyc", "buildings": d.buildings.slice(0, 6), "blocks": d.blocks.slice(0, 1), "marks": d.marks.slice(0, 4),
		"lamps": d.lamps.slice(0, 2), "grass": d.get("grass", []).slice(0, 1), "trees": [[0, 0, 1.0], [5, 0, 1.0], [10, 0, 1.0], [400, 0, 1.0]]}
	var c := new(); c.name = "City2Warm"; parent.add_child(c); c.position = Vector3(0, -400, 0)
	c.build_data(mini, 7); c.body.process_mode = Node.PROCESS_MODE_DISABLED
	parent.get_tree().create_timer(2.0).timeout.connect(c.queue_free)
	parent.get_tree().create_timer(2.0).timeout.connect(LoadGate.release.bind("city2_warm"))

## THE SAME BUILD SPREAD OVER FRAMES (cities4 11-01: a client's ~0.9 s synchronous Midtown build was a frozen headset on
## arrival). The build is a queue of small steps (a block's sidewalks, a building, a cell's shell, one MultiMesh batch …),
## each ≤ a few ms; this runs them for `budget_ms` per frame and yields. Same steps, same order ⇒ the same city as
## build_data (city2_colliders.gd determinism). The node stays HIDDEN until the last step (no half-built pop-in).
## Returns when done: `await city.build_async(id)`.
func build_async(name_or_path: String, seed := 1031, budget_ms := 4.0) -> bool:
	var d = _load(name_or_path)
	if d == null: return false
	var t0 := Time.get_ticks_msec()
	var was := visible; visible = false
	_plan(d, seed, true)
	frames_used = 0
	while _qi < _q.size():
		var f0 := Time.get_ticks_usec()
		while _qi < _q.size() and Time.get_ticks_usec() - f0 < budget_ms * 1000.0: _step()
		frames_used += 1
		if _qi < _q.size(): await get_tree().process_frame
	visible = was
	built_ms = Time.get_ticks_msec() - t0
	print("city2 build (async): %d ms over %d frames (%d steps, worst step %.1f ms)" % [built_ms, frames_used, _q.size(), worst_step_ms])
	return true

var _q: Array = []                             ## the build's steps (Callables); a step may append more (the flush)
var _qi := 0
var worst_step_ms := 0.0
var worst_step := -1
var slow_steps := []                           ## [[step, ms]] over 8 ms (the hitch probe prints them)
var frames_used := 0

func _plan(d: Dictionary, seed: int, ground: bool) -> void:
	data = d
	name = "City2"
	begin(seed)
	_q = []; _qi = 0; worst_step_ms = 0.0; slow_steps = []
	holes = Subway.street_holes(city_id) if ground else []
	if ground: _ground_steps()
	for b in data.buildings: _q.append(func(): gen.build(b))
	_q.append(func(): _flush_steps())
	_q.append(func(): add_child(body))          # (into the tree AFTER every shape: Jolt rebuilds a body's compound per added shape)

func _step() -> void:
	var t := Time.get_ticks_usec()
	(_q[_qi] as Callable).call(); _qi += 1
	var ms := (Time.get_ticks_usec() - t) / 1000.0
	if ms > worst_step_ms: worst_step_ms = ms; worst_step = _qi - 1
	if ms > 8.0: slow_steps.append([_qi - 1, snappedf(ms, 0.1)])

func _load(name_or_path: String):
	var path := name_or_path if name_or_path.ends_with(".json") else "res://data/city2/%s.json" % name_or_path
	city_id = path.get_file().get_basename()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: push_warning("city2: no district %s" % path); return null
	var d = JSON.parse_string(f.get_as_text())
	return d if typeof(d) == TYPE_DICTIONARY else null

## (kit use) start an empty builder: add buildings with gen.build(b) / add(), then finish() — one batch set for all of them
func begin(seed := 1031) -> void:
	body = StaticBody3D.new(); body.name = "City2Solid"; body.set_meta("surface", "concrete"); body.set_meta("city", true)   # (into the tree AFTER every shape: Jolt rebuilds a body's compound per added shape)
	if data.is_empty(): data = {"buildings": [], "roads": [], "blocks": [], "marks": []}
	gen = Gen.new(); gen.city = self; gen.seed = seed; gen.region = str(data.get("region", "nyc"))
	_q = []; _qi = 0

func finish() -> void:
	_flush_steps()
	while _qi < _q.size(): _step()
	add_child(body)

func describe() -> Dictionary:
	var d := {"name": data.get("name", ""), "buildings": data.get("buildings", []).size(), "roads": data.get("roads", []).size(),
		"built_ms": built_ms, "credit": data.get("credit", "")}
	d.merge(counts); d.merge(gen.stats if gen else {})
	return d

# ---------------------------------------------------------------- ground: roadway, sidewalks + kerbs, lane marks
## (as build steps: build_async spreads them over frames — a block's sidewalk + kerbs, the trees, 300 lamps/marks a step)
var _gv := PackedVector3Array()                ## the sidewalks being built: vertices, normals, colours, collider triangles
var _gn := PackedVector3Array()                ## (members: a lambda captures a PackedArray BY VALUE)
var _gc := PackedColorArray()
var _gcol := PackedVector3Array()

func _ground_steps() -> void:
	_q.append(func():
		var S: float = data.size
		var road := MeshInstance3D.new(); road.name = "Roadway"
		if holes.is_empty():
			var bm := BoxMesh.new(); bm.size = Vector3(S + 60.0, 0.4, S + 60.0); road.mesh = bm
			road.position = Vector3(0, -0.2, 0)
			solid_box(Vector3(0, -0.2, 0), Vector3(S + 60.0, 0.4, S + 60.0))
		else:                                   # (subway2) the road slab with each stair opening's footprint left open
			var H := (S + 60.0) * 0.5
			var rects := [Rect2(-H, -H, 2 * H, 2 * H)]
			for h in holes: rects = _rects_minus(rects, _hole_aabb(h))
			var items := []
			for r: Rect2 in rects:
				var c := Vector3(r.get_center().x, -0.2, r.get_center().y)
				items.append(Kit.bx(c, Vector3(r.size.x, 0.4, r.size.y), Color.WHITE)); solid_box(c, Vector3(r.size.x, 0.4, r.size.y))
			road.mesh = Kit.boxes_mesh(items)
			# (holes-1105) the slab's cut is each opening's AXIS-ALIGNED box, the opening itself is a turned rectangle: on a
			# diagonal stair (Dubai's, ~50°) the box's corners were roadway with NOTHING under it — an 11 m² bottomless hole
			# beside the stair, found by the hole audit. Those corners are road again: the box minus every opening, exactly.
			var fill := PackedVector3Array()
			for h in holes:
				var bb := _hole_aabb(h)
				var q := [bb.position, Vector2(bb.end.x, bb.position.y), bb.end, Vector2(bb.position.x, bb.end.y)]
				for tri0 in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
					for tri in _cut(tri0[0], tri0[1], tri0[2]):
						var p := [Vector3(tri[0].x, 0.0, tri[0].y), Vector3(tri[1].x, 0.0, tri[1].y), Vector3(tri[2].x, 0.0, tri[2].y)]
						if (p[1] - p[0]).cross(p[2] - p[0]).y > 0.0: p = [p[0], p[2], p[1]]      # (front faces: clockwise from above)
						fill.append_array(p)
			if not fill.is_empty():
				var fa := []; fa.resize(Mesh.ARRAY_MAX); fa[Mesh.ARRAY_VERTEX] = fill
				var fn := PackedVector3Array(); fn.resize(fill.size()); fn.fill(Vector3.UP); fa[Mesh.ARRAY_NORMAL] = fn
				var fm := ArrayMesh.new(); fm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, fa)
				var fmi := MeshInstance3D.new(); fmi.name = "RoadwayFill"; fmi.mesh = fm; fmi.material_override = _std(ASPHALT, 0.92)
				add_child(fmi); Solid.decor(fmi)
				_concave(fill)
		road.material_override = _std(ASPHALT, 0.92); add_child(road)
		Solid.decor(road)
		_gcol = PackedVector3Array())
	for blk in data.blocks: _q.append(func(): _sidewalk(blk))
	_q.append(func():                          # (raw arrays: SurfaceTool.commit of Midtown's sidewalks alone was a 50 ms frame)
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = _gv; arr[Mesh.ARRAY_NORMAL] = _gn; arr[Mesh.ARRAY_COLOR] = _gc
		var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new(); mi.name = "Sidewalks"; mi.mesh = am; mi.material_override = _std(Color.WHITE, 0.9, true)
		add_child(mi); Solid.decor(mi)
		_gv = PackedVector3Array(); _gn = PackedVector3Array(); _gc = PackedColorArray())
	_q.append(func(): _concave(_gcol); _gcol = PackedVector3Array())
	_q.append(_grass)
	_q.append(_trees)
	var lamps: Array = data.get("lamps", [])
	for i in range(0, lamps.size(), 300): _q.append(func(): for l in lamps.slice(i, i + 300): _lamp(l))
	var marks: Array = data.marks
	for i in range(0, marks.size(), 300): _q.append(func(): for m in marks.slice(i, i + 300): _mark(m))
	_q.append(_street_signs)                    # (street-1105 W11) the real street-name signs on corner poles

# ---------------------------------------------------------------- street-name signs (street-1105, docket W11)
## Real OSM names on corner poles in the city's own style (StreetSigns): the poles + blades go in this district's
## instance batches (box, M tier — no new draw call), the poles are colliders, all the lettering is ONE glyph mesh.
var signs: Array = []                          ## tests: [{p: Vector3 (local), names: [display]}]
var sign_lettering: MeshInstance3D
func _street_signs() -> void:
	var region := str(data.get("region", "nyc"))
	if not StreetSigns.STYLE.has(region) or not StreetSigns.enabled: return
	var bidx := _building_index()
	# (triage-1106) the blocks' rings packed ONCE into a 20 m grid: the corner walk asks ~0.35 m steps × every corner,
	# and each ask re-packed every ring of every block (Shinjuku: 1.8 s of a single boot step)
	var blk_idx := {}
	for blk in data.blocks:
		var rings := []; var bb := Rect2()
		for k in (blk.rings as Array).size():
			var r := PackedVector2Array()
			for q in blk.rings[k]: r.append(Vector2(q[0], q[1]))
			rings.append(r)
			if k == 0 and r.size() > 0:
				bb = Rect2(r[0], Vector2.ZERO)
				for q in r: bb = bb.expand(q)
		if rings.is_empty(): continue
		var e := {"bb": bb.grow(0.05), "rings": rings}
		for gx in range(floori(bb.position.x / 20.0), floori(bb.end.x / 20.0) + 1):
			for gz in range(floori(bb.position.y / 20.0), floori(bb.end.y / 20.0) + 1):
				var gk := Vector2i(gx, gz)
				if not blk_idx.has(gk): blk_idx[gk] = []
				blk_idx[gk].append(e)
	var in_walk := func(c: Vector2) -> bool:
		var ok := false
		for e in blk_idx.get(Vector2i(floori(c.x / 20.0), floori(c.y / 20.0)), []):
			if not (e.bb as Rect2).has_point(c): continue
			var inside := false
			for k in (e.rings as Array).size():
				if Geometry2D.is_point_in_polygon(c, e.rings[k]): inside = not inside if k > 0 else true
			if inside: ok = true; break
		return ok and not _near_building(bidx, c, 0.35)
	var extra := {}
	if region == "chicago": extra.zero = _chicago_zero()
	var items := []
	var box := func(c: Vector3, size: Vector3, b: Basis, col: Color, part: String) -> void:
		add("box", "metal" if part == "pole" else "sign" if part == "neon" else "trim", Transform3D(b * Basis.from_scale(size), c), col, 2)   # (tier 2 like the lamps: their batches)
		if part == "pole": solid_box(c, size)
	for cn in StreetSigns.plan_corners(data, in_walk):
		var p: Vector2 = cn.p
		var base := Vector3(p.x, KERB, p.y)
		var arms := []
		for a in cn.arms: arms.append([a[0], Vector3(a[1].x, 0, a[1].y)])
		items.append_array(StreetSigns.pole(base, arms, region, box, extra))
		signs.append({"p": base, "names": [cn.arms[0][0], cn.arms[1][0]], "d": [arms[0][1], arms[1][1]]})
	sign_lettering = StreetSigns.lettering(items)
	if sign_lettering: add_child(sign_lettering); Solid.decor(sign_lettering)

## building footprints in a 20 m grid (point tests near the corners)
func _building_index() -> Dictionary:
	var idx := {}
	for b in data.buildings:
		var poly := PackedVector2Array()
		for q in b.p: poly.append(Vector2(q[0], q[1]))
		var bb := Rect2(poly[0], Vector2.ZERO)
		for q in poly: bb = bb.expand(q)
		for gx in range(int(floor(bb.position.x / 20.0)), int(floor(bb.end.x / 20.0)) + 1):
			for gz in range(int(floor(bb.position.y / 20.0)), int(floor(bb.end.y / 20.0)) + 1):
				var k := Vector2i(gx, gz)
				if not idx.has(k): idx[k] = []
				idx[k].append(poly)
	return idx

static func _near_building(idx: Dictionary, c: Vector2, r: float) -> bool:
	for poly in idx.get(Vector2i(int(floor(c.x / 20.0)), int(floor(c.y / 20.0))), []):
		if Geometry2D.is_point_in_polygon(c, poly): return true
		for i in poly.size():
			var a: Vector2 = poly[i]; var b: Vector2 = poly[(i + 1) % poly.size()]
			if Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) < r: return true
	return false

## State & Madison (Chicago's grid zero): where the two meet in the data, else the district centre
func _chicago_zero() -> Vector2:
	var st := []; var md := []
	for r in data.roads:
		var nm := str(r.get("name", ""))
		if nm.ends_with("State Street"): st.append(r)
		elif nm.ends_with("Madison Street"): md.append(r)
	var best := Vector2.ZERO; var bd := INF
	for a in st:
		for b in md:
			for p in a.pts:
				for q in b.pts:
					var d := Vector2(p[0], p[1]).distance_to(Vector2(q[0], q[1]))
					if d < bd: bd = d; best = (Vector2(p[0], p[1]) + Vector2(q[0], q[1])) * 0.5
	return best if bd < 30.0 else Vector2.ZERO

func _sidewalk(blk: Dictionary) -> void:
	var t: Array = blk.tris
	for i in range(0, t.size(), 6):
		var a := Vector3(t[i], KERB, t[i + 1]); var b := Vector3(t[i + 2], KERB, t[i + 3]); var c := Vector3(t[i + 4], KERB, t[i + 5])
		if not holes.is_empty():
			for tri in _cut(Vector2(t[i], t[i + 1]), Vector2(t[i + 2], t[i + 3]), Vector2(t[i + 4], t[i + 5])):
				var p := [Vector3(tri[0].x, KERB, tri[0].y), Vector3(tri[1].x, KERB, tri[1].y), Vector3(tri[2].x, KERB, tri[2].y)]
				_gtri(p[0], p[1], p[2], Vector3.UP, SIDEWALK); _gcol.append_array(p)
			continue
		_gtri(a, b, c, Vector3.UP, SIDEWALK); _gcol.append_array([a, b, c])
	for ring in blk.rings:                                     # the kerb faces (whichever way the ring winds: face OUT of the block)
		var r := PackedVector2Array()
		for p in ring: r.append(Vector2(p[0], p[1]))
		for i in r.size():
			var p0: Vector2 = r[i]; var p1: Vector2 = r[(i + 1) % r.size()]
			var d := p1 - p0
			if d.length() < 0.01: continue
			var n := Vector2(d.y, -d.x).normalized()
			if _in_block(blk, (p0 + p1) * 0.5 + n * 0.05): n = -n
			var q := [Vector3(p0.x, 0, p0.y), Vector3(p1.x, 0, p1.y), Vector3(p1.x, KERB, p1.y), Vector3(p0.x, KERB, p0.y)]
			var nn := Vector3(n.x, 0, n.y)
			_gtri(q[0], q[1], q[2], nn, SIDEWALK * 0.85); _gtri(q[0], q[2], q[3], nn, SIDEWALK * 0.85)
			_gcol.append_array([q[0], q[1], q[2], q[0], q[2], q[3]])

## (subway2 11-01) THE STAIR OPENINGS: a sidewalk triangle minus every opening (an oriented rectangle) → triangles.
## T \ R = ∪ᵢ (T ∩ outside edge i ∩ inside edges < i): disjoint convex pieces (half-plane clips), fanned.
func _cut(a: Vector2, b: Vector2, c: Vector2) -> Array:
	var polys := [[a, b, c]]
	for h in holes:
		var bb := Rect2(a, Vector2.ZERO).expand(b).expand(c)
		if not bb.intersects(_hole_aabb(h)): continue
		var d: Vector2 = h.d; var n := Vector2(-d.y, d.x); var hc: Vector2 = h.c
		var planes := [[d, d.dot(hc) + h.hl], [-d, -d.dot(hc) + h.hl], [n, n.dot(hc) + h.hw], [-n, -n.dot(hc) + h.hw]]   # inside: k·p ≤ o
		var out := []
		for poly in polys:
			for i in 4:
				var piece: Array = _clip(poly, -planes[i][0], -planes[i][1])          # outside plane i
				for j in i: piece = _clip(piece, planes[j][0], planes[j][1])        # inside the earlier ones
				if piece.size() >= 3: out.append(piece)
		polys = out
	var tris := []
	for poly in polys:
		for k in range(1, poly.size() - 1):
			if absf((poly[k] - poly[0]).cross(poly[k + 1] - poly[0])) > 1e-6: tris.append([poly[0], poly[k], poly[k + 1]])
	return tris

## a convex polygon ∩ {p : k·p ≤ o} (Sutherland–Hodgman)
static func _clip(poly: Array, k: Vector2, o: float) -> Array:
	var out := []
	for i in poly.size():
		var p: Vector2 = poly[i]; var q: Vector2 = poly[(i + 1) % poly.size()]
		var dp := k.dot(p) - o; var dq := k.dot(q) - o
		if dp <= 0.0: out.append(p)
		if (dp < 0.0 and dq > 0.0) or (dp > 0.0 and dq < 0.0): out.append(p.lerp(q, dp / (dp - dq)))
	return out

static func _hole_aabb(h: Dictionary) -> Rect2:
	var d: Vector2 = h.d; var n := Vector2(-d.y, d.x)
	var r := Rect2(h.c, Vector2.ZERO)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]: r = r.expand(h.c + d * h.hl * sx + n * h.hw * sy)
	return r.grow(0.02)

static func _rects_minus(rects: Array, h: Rect2) -> Array:
	var out := []
	for r: Rect2 in rects:
		if not r.intersects(h): out.append(r); continue
		var i := r.intersection(h)
		if i.position.x > r.position.x: out.append(Rect2(r.position.x, r.position.y, i.position.x - r.position.x, r.size.y))
		if i.end.x < r.end.x: out.append(Rect2(i.end.x, r.position.y, r.end.x - i.end.x, r.size.y))
		if i.position.y > r.position.y: out.append(Rect2(i.position.x, r.position.y, i.size.x, i.position.y - r.position.y))
		if i.end.y < r.end.y: out.append(Rect2(i.position.x, i.end.y, i.size.x, r.end.y - i.end.y))
	return out

## _tri into the sidewalk arrays (same winding rule: Godot front faces are clockwise)
func _gtri(a: Vector3, b: Vector3, c: Vector3, nn: Vector3, col: Color) -> void:
	var t := [a, b, c] if (b - a).cross(c - a).dot(nn) <= 0.0 else [a, c, b]
	var lc := col.srgb_to_linear()
	for p in t: _gv.append(p); _gn.append(nn); _gc.append(lc)

## parks: grass on the sidewalk level (+1 cm)
func _grass() -> void:
	if data.get("grass", []).is_empty(): return
	var gst := SurfaceTool.new(); gst.begin(Mesh.PRIMITIVE_TRIANGLES)
	for g in data.get("grass", []):
		for i in range(0, g.size(), 6):
			_tri(gst, Vector3(g[i], KERB + 0.01, g[i + 1]), Vector3(g[i + 2], KERB + 0.01, g[i + 3]), Vector3(g[i + 4], KERB + 0.01, g[i + 5]), Vector3.UP, Color(0.3, 0.42, 0.2))
	var gm := MeshInstance3D.new(); gm.name = "Grass"; gm.mesh = gst.commit(); gm.material_override = _std(Color.WHITE, 0.95, true)
	gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(gm); Solid.decor(gm)

## street + park trees: the kit's real CC0 trees (kit/tree_kit.gd — LOD0 / LOD1 / impostor MultiMeshes); the trunk
## colliders stay in this body (one compound). Crowns capped at 3.5 m so a sidewalk tree doesn't fill the street.
func _trees() -> void:
	var pts := []; var sizes := []
	for t in data.get("trees", []):
		pts.append(Vector3(t[0], KERB, t[1])); sizes.append(float(t[2]))
		solid_cyl(Vector3(t[0], KERB + 1.6 * float(t[2]), t[1]), 0.18 * float(t[2]), 3.2 * float(t[2]))
	if not pts.is_empty() and DisplayServer.get_name() != "headless" and OS.get_environment("IRIS_CITY2_NO_TREES") == "":   # (a server/bot draws nothing: colliders only)
		var tk := Node3D.new(); tk.set_script(TreeKit); tk.name = "Trees"; add_child(tk)
		var steps: Array = tk.plant_steps(pts, int(gen.seed) + 7, sizes, 3.5, false)
		_q = _q.slice(0, _qi + 1) + steps + _q.slice(_qi + 1)      # (run next, in order: the same city as a one-go build)

func _lamp(l: Array) -> void:
	var at := Vector3(l[0], KERB, l[1]); var d := Vector3(l[2], 0, l[3])
	add("box", "metal", Transform3D(Basis.from_scale(Vector3(0.16, 8.0, 0.16)), at + Vector3(0, 4.0, 0)), Color(0.22, 0.24, 0.25), 2)
	var arm_c := at + Vector3(0, 7.9, 0) + d * 1.0
	add("box", "metal", Transform3D(Basis(Vector3.UP.cross(d).normalized() * 0.1, Vector3.UP * 0.1, d * 2.0), arm_c), Color(0.22, 0.24, 0.25), 2)
	add("box", "sign", Transform3D(Basis(Vector3.UP.cross(d).normalized() * 0.35, Vector3.UP * 0.14, d * 0.7), at + Vector3(0, 7.8, 0) + d * 1.9), Color(1.0, 0.9, 0.7), 2)
	solid_box(at + Vector3(0, 4.0, 0), Vector3(0.16, 8.0, 0.16))

## a lane mark: a flat box, one MultiMesh per cell (M tier)
func _mark(m: Array) -> void:
	var dir := Vector3(m[2], 0, m[3]); var side := Vector3.UP.cross(dir).normalized()
	var c := Color(0.9, 0.9, 0.86) if int(m[6]) == 0 else Color(0.88, 0.7, 0.16)
	add("box", "paint", Transform3D(Basis(side * float(m[5]), Vector3.UP * 0.012, dir * float(m[4])), Vector3(m[0], 0.006, m[1])), c, 2)

static func _in_block(blk: Dictionary, p: Vector2) -> bool:
	var rings: Array = blk.rings
	var inside := false
	for k in rings.size():
		var r := PackedVector2Array()
		for q in rings[k]: r.append(Vector2(q[0], q[1]))
		if Geometry2D.is_point_in_polygon(p, r): inside = not inside if k > 0 else true
	return inside

# ---------------------------------------------------------------- what the generator calls
func cell_of(p: Vector3) -> Vector3i:
	return Vector3i(int(floor(p.x / CELL)), int(floor(p.y / CELL_H)), int(floor(p.z / CELL)))

## a module instance: mesh kind (MOD below or Kit's box/cyl), material, transform (local), colour, tier:
## 0 = S (≤ S_RANGE, no shadow) · 1 = M (≤ M_RANGE, casts shadows) · 2 = M flat/thin (≤ M_RANGE, no shadow: paint, mullions)
func add(kind: String, material: String, xf: Transform3D, col: Color, tier: int) -> void:
	var cl := cell_of(xf.origin)
	# ONE material per mesh: the surface class rides the instance colour's ALPHA (module_mat) — a cell's boxes of every
	# material are one batch (one draw call), not five
	var key := "%s|%d|%d|%d|%d" % [kind, cl.x, cl.y, cl.z, tier]
	if not _batches.has(key): _batches[key] = {"kind": kind, "cell": cl, "tier": tier, "xf": [], "col": []}
	var bt: Dictionary = _batches[key]
	var lc := col.srgb_to_linear()                              # palettes are authored in sRGB; COLOR is linear
	lc.a = SURF.get(material, 1.0)
	bt.xf.append(xf); bt.col.append(lc)

## surface classes (instance alpha): matte trim/stone/concrete · metal · wood/canvas · lit sign · road paint
const SURF := {"trim": 1.0, "metal": 0.75, "wood": 0.5, "awning": 0.5, "sign": 0.25, "paint": 0.0}

func solid_box(c: Vector3, size: Vector3, rot := Basis()) -> void:
	var s := BoxShape3D.new(); s.size = size
	_shape(s, Transform3D(rot, c))

func solid_cyl(c: Vector3, r: float, h: float) -> void:
	var s := CylinderShape3D.new(); s.radius = r; s.height = h
	_shape(s, Transform3D(Basis(), c))

func _shape(s: Shape3D, xf: Transform3D) -> void:
	var o := body.create_shape_owner(body)
	body.shape_owner_add_shape(o, s); body.shape_owner_set_transform(o, xf)
	counts.shapes += 1

func _concave(tris: PackedVector3Array) -> void:
	if tris.is_empty(): return
	var s := ConcavePolygonShape3D.new(); s.backface_collision = true; s.set_faces(tris)
	_shape(s, Transform3D())

func _shell_st(cell: Vector3i) -> SurfaceTool:
	var k := Vector3i(cell.x, 0, cell.z)
	if not _shell.has(k):
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT); st.set_custom_format(1, SurfaceTool.CUSTOM_RGBA_FLOAT)
		_shell[k] = st; _shell_col[k] = PackedVector3Array()
	return _shell[k]

## one wall of a building's shell: edge a → c (x, z), outward normal n, from y0 to y1; u = metres along the edge
func shell_wall(cell: Vector3i, a: Vector2, c: Vector2, n: Vector2, y0: float, y1: float, P: Dictionary, bay: float) -> void:
	var st := _shell_st(cell)
	var sk := Vector3i(cell.x, 0, cell.z); _shell_top[sk] = maxf(_shell_top.get(sk, 0.0), y1)
	var L := a.distance_to(c)
	var c0 := Color(P.style, P.fh, bay, P.ground_h)
	var c1 := Color(P.top_win, 1.0 if bay <= 0.0 else 0.0, 1.0 if P.shop else 0.0, float(P.rng.seed % 9973))
	var q := [Vector3(a.x, y0, a.y), Vector3(c.x, y0, c.y), Vector3(c.x, y1, c.y), Vector3(a.x, y1, a.y)]
	var uv := [Vector2(0, y0), Vector2(L, y0), Vector2(L, y1), Vector2(0, y1)]
	var nn := Vector3(n.x, 0, n.y)
	var order := [0, 1, 2, 0, 2, 3]
	if (q[1] - q[0]).cross(q[2] - q[0]).dot(nn) > 0.0: order = [0, 2, 1, 0, 3, 2]     # Godot front faces: clockwise
	var lc: Color = P.col.srgb_to_linear()
	for i in order:
		st.set_color(lc); st.set_normal(nn); st.set_uv(uv[i]); st.set_custom(0, c0); st.set_custom(1, c1); st.add_vertex(q[i])
	counts.shell_tris += 2

func shell_roof(cell: Vector3i, ring: PackedVector2Array, y: float, P: Dictionary) -> void:
	_cap(cell, ring, y, Vector3.UP, P)

func shell_floor(cell: Vector3i, ring: PackedVector2Array, y: float, P: Dictionary) -> void:
	_cap(cell, ring, y, Vector3.DOWN, P)

func _cap(cell: Vector3i, ring: PackedVector2Array, y: float, nn: Vector3, P: Dictionary) -> void:
	var st := _shell_st(cell)
	var idx := Geometry2D.triangulate_polygon(ring)
	var c0 := Color(-1.0, 0, 0, 0); var c1 := Color(0, 0, 0, float(P.rng.seed % 9973))
	for i in range(0, idx.size(), 3):
		var tri := [Vector3(ring[idx[i]].x, y, ring[idx[i]].y), Vector3(ring[idx[i + 1]].x, y, ring[idx[i + 1]].y), Vector3(ring[idx[i + 2]].x, y, ring[idx[i + 2]].y)]
		if (tri[1] - tri[0]).cross(tri[2] - tri[0]).dot(nn) > 0.0: tri = [tri[0], tri[2], tri[1]]
		for p in tri:
			st.set_color(P.col.srgb_to_linear()); st.set_normal(nn); st.set_uv(Vector2(p.x, p.z)); st.set_custom(0, c0); st.set_custom(1, c1); st.add_vertex(p)
		counts.shell_tris += 1

## the shell's collider: the full prism (walls from the part's base, roof, underside) into the cell's trimesh
func shell_collider(cell: Vector3i, ring: PackedVector2Array, y0: float, y1: float) -> void:
	_shell_st(cell)
	var k := Vector3i(cell.x, 0, cell.z)
	_occluder(k, ring, y0, y1)
	var col: PackedVector3Array = _shell_col[k]
	for i in ring.size():
		var a: Vector2 = ring[i]; var c: Vector2 = ring[(i + 1) % ring.size()]
		var p := [Vector3(a.x, y0, a.y), Vector3(c.x, y0, c.y), Vector3(c.x, y1, c.y), Vector3(a.x, y1, a.y)]
		col.append_array([p[0], p[1], p[2], p[0], p[2], p[3]])
	var idx := Geometry2D.triangulate_polygon(ring)
	for y in ([y1, y0] if y0 > 0.3 else [y1]):
		for i in idx: col.append(Vector3(ring[i].x, y, ring[i].y))
	_shell_col[k] = col

## OCCLUSION (cities4 11-01: Midtown's side street was 266k tris in VR vs the City's 235k — the blocks BEHIND the street
## wall were all drawn). Each building part ≥ OCC_MIN_H tall and ≥ OCC_MIN_A m² becomes an occluder prism (walls + roof)
## pulled 0.4 m inside its footprint (an occluder must never poke out of what it stands for), one ArrayOccluder3D per
## 60 m cell. destinations.gd turns the viewport's occlusion culling on only inside a real city (Lumen: off, as before).
const OCC_MIN_H := 12.0
const OCC_MIN_A := 150.0
const OCC_INSET := 0.4
var _occ := {}                                 ## cell -> [PackedVector3Array verts, PackedInt32Array idx]
static var OCCLUDE := OS.get_environment("IRIS_CITY2_NO_OCC") == ""   ## (A/B)

func _occluder(k: Vector3i, ring: PackedVector2Array, y0: float, y1: float) -> void:
	if not OCCLUDE or y1 - y0 < OCC_MIN_H or ring.size() < 3: return
	var area := 0.0
	for i in ring.size(): area += ring[i].cross(ring[(i + 1) % ring.size()])
	if absf(area) * 0.5 < OCC_MIN_A: return
	var inset := Geometry2D.offset_polygon(ring, -OCC_INSET)
	if inset.is_empty(): return
	var r: PackedVector2Array = inset[0]
	var tri := Geometry2D.triangulate_polygon(r)
	if tri.is_empty(): return
	if not _occ.has(k): _occ[k] = [PackedVector3Array(), PackedInt32Array()]
	var v: PackedVector3Array = _occ[k][0]; var idx: PackedInt32Array = _occ[k][1]
	var b := v.size(); var n := r.size()
	var lo := y0 + (0.0 if y0 < 0.3 else OCC_INSET); var hi := y1 - OCC_INSET
	for p in r: v.append(Vector3(p.x, lo, p.y))
	for p in r: v.append(Vector3(p.x, hi, p.y))
	for i in n:                                           # walls (occluders are two-sided: winding doesn't matter)
		var j := (i + 1) % n
		idx.append_array([b + i, b + j, b + n + j, b + i, b + n + j, b + n + i])
	for i in tri: idx.append(b + n + i)                   # the roof
	_occ[k] = [v, idx]

func _flush_occluder(k: Vector3i) -> void:
	var oc := ArrayOccluder3D.new(); oc.set_arrays(_occ[k][0], _occ[k][1])
	var oi := OccluderInstance3D.new(); oi.occluder = oc; oi.name = "Occ_%d_%d" % [k.x, k.z]
	add_child(oi)
	counts.occluders = counts.get("occluders", 0) + 1
	_occ.erase(k)

# ---------------------------------------------------------------- build the batches
## one step per shell cell + one per module batch (queued after the buildings, so every key exists)
func _flush_steps() -> void:
	for k in _shell.keys(): _q.append(func(): _flush_shell(k))
	if DisplayServer.get_name() != "headless":
		for k in _occ.keys(): _q.append(func(): _flush_occluder(k))
	for key in _batches.keys(): _q.append(func(): _flush_batch(key))

func _flush_shell(k: Vector3i) -> void:
	var st: SurfaceTool = _shell[k]
	var mi := MeshInstance3D.new(); mi.mesh = st.commit(); mi.material_override = facade_mat()
	mi.name = "Shell_%d_%d" % [k.x, k.z]
	mi.visibility_range_end = SHELL_RANGE_TALL if _shell_top.get(k, 0.0) >= TALL_M else SHELL_RANGE; mi.visibility_range_end_margin = 40.0
	add_child(mi); Solid.decor(mi)
	_concave(_shell_col[k])
	counts.shells += 1
	_shell.erase(k); _shell_col.erase(k)

func _flush_batch(key: String) -> void:
	var bt: Dictionary = _batches[key]
	var cl: Vector3i = bt.cell
	var centre := Vector3((cl.x + 0.5) * CELL, (cl.y + 0.5) * CELL_H, (cl.z + 0.5) * CELL)
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
	mm.mesh = module_mesh(bt.kind); mm.instance_count = bt.xf.size()
	for i in bt.xf.size():
		var xf: Transform3D = bt.xf[i]
		mm.set_instance_transform(i, Transform3D(xf.basis, xf.origin - centre))
		mm.set_instance_color(i, bt.col[i])
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = module_mat(MOD.has(bt.kind))
	mi.name = "%s_%d_%d_%d_%d" % [bt.kind, cl.x, cl.y, cl.z, bt.tier]
	mi.position = centre
	var r: float = S_RANGE if bt.tier == 0 else M_RANGE
	mi.visibility_range_end = r; mi.visibility_range_end_margin = r * 0.08
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF   # (perf-1105) cross-fade over the margin, never a pop
	if bt.tier != 1 or not M_SHADOWS: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi); Solid.decor(mi)
	counts.batches += 1; counts.instances += bt.xf.size()
	_batches.erase(key)

# ---------------------------------------------------------------- 9-slice modules
## Each module is a list of boxes in a UNIT BAY frame (x −0.5…0.5 across the bay, y 0…1 up the floor, z metres OUT of
## the wall): a box corner = an ANCHOR on the unit bay + an offset in METRES. The module shader puts every vertex at
## anchor + offset / instance scale, so a frame keeps 8 cm bars on a 1.6 m or a 4 m bay. [anchor_min, off_min, anchor_max, off_max]
const MOD := {
	"frame_concrete": "frame", "frame_brick": "frame", "frame_stone": "frame", "frame_wood": "frame", "frame_metal": "frame",
	"frame_glass": "frame", "door": "door", "shop": "shop", "rail": "rail"}

static func module_mesh(kind: String) -> Mesh:
	if _mods.has(kind): return _mods[kind]
	var m: Mesh
	if kind == "crown":                                             # a low-poly tree crown (unit, centred)
		var c := SphereMesh.new(); c.radius = 0.5; c.height = 1.0; c.radial_segments = 8; c.rings = 4; m = c
	elif kind == "cone":
		var c := CylinderMesh.new(); c.top_radius = 0.05; c.bottom_radius = 0.5; c.height = 1.0; c.radial_segments = 12; c.rings = 1; m = c
	elif kind == "cyl":
		var c := CylinderMesh.new(); c.top_radius = 0.5; c.bottom_radius = 0.5; c.height = 1.0; c.radial_segments = 14; c.rings = 1; m = c
	elif not MOD.has(kind):
		m = Kit.mesh(kind)
	else:
		m = _nine_mesh(_module_boxes(kind))
	_mods[kind] = m
	return m

static func _module_boxes(kind: String) -> Array:
	var B := []
	match MOD[kind]:
		"frame":
			var st: int = Gen.STYLE_NAMES.find(kind.substr(6))
			var w: Dictionary = Gen.WIN[st]
			var fx: float = w.fw * 0.5; var s: float = w.sill; var hd: float = w.head
			var bar := 0.09 if st != Gen.S_WOOD else 0.13
			var dz := 0.1
			B.append([Vector2(-fx, s), Vector3(-bar, 0, 0), Vector2(-fx, hd), Vector3(0, 0, dz)])          # left jamb
			B.append([Vector2(fx, s), Vector3(0, 0, 0), Vector2(fx, hd), Vector3(bar, 0, dz)])             # right jamb
			var head_h := 0.14 if st != Gen.S_STONE else 0.3
			var head_z := dz if st != Gen.S_STONE else 0.2
			B.append([Vector2(-fx, hd), Vector3(-bar - (0.08 if st == Gen.S_STONE else 0.0), 0, 0), Vector2(fx, hd), Vector3(bar + (0.08 if st == Gen.S_STONE else 0.0), head_h, head_z)])
			B.append([Vector2(-fx, s), Vector3(-bar - 0.05, -0.07, 0), Vector2(fx, s), Vector3(bar + 0.05, 0, 0.17)])   # sill
			if st == Gen.S_CONCRETE or st == Gen.S_WOOD or st == Gen.S_STONE:                 # a centre mullion
				B.append([Vector2(0, s), Vector3(-0.03, 0, 0), Vector2(0, hd), Vector3(0.03, 0, 0.05)])
		"door":                                                                    # 1.3 × 2.45 m door + frame + a glass transom bar
			B.append([Vector2(0, 0), Vector3(-0.65, 0, 0), Vector2(0, 0), Vector3(0.65, 2.45, 0.04)])                # the door
			B.append([Vector2(0, 0), Vector3(-0.8, 0, 0), Vector2(0, 0), Vector3(-0.65, 2.6, 0.14)])
			B.append([Vector2(0, 0), Vector3(0.65, 0, 0), Vector2(0, 0), Vector3(0.8, 2.6, 0.14)])
			B.append([Vector2(0, 0), Vector3(-0.8, 2.45, 0), Vector2(0, 0), Vector3(0.8, 2.6, 0.14)])
			B.append([Vector2(0, 0), Vector3(0.0, 1.0, 0.04), Vector2(0, 0), Vector3(0.05, 1.5, 0.08)])               # the handle bar
		"shop":                                                                    # shopfront: kick plate, frame, transom
			B.append([Vector2(-0.5, 0), Vector3(0, 0, 0), Vector2(0.5, 0.08), Vector3(0, 0, 0.06)])
			B.append([Vector2(-0.45, 0.08), Vector3(-0.1, 0, 0), Vector2(-0.45, 0.8), Vector3(0, 0, 0.1)])
			B.append([Vector2(0.45, 0.08), Vector3(0, 0, 0), Vector2(0.45, 0.8), Vector3(0.1, 0, 0.1)])
			B.append([Vector2(-0.45, 0.8), Vector3(-0.1, 0, 0), Vector2(0.45, 0.8), Vector3(0.1, 0.12, 0.1)])
			B.append([Vector2(-0.45, 0.62), Vector3(0, -0.04, 0), Vector2(0.45, 0.62), Vector3(0, 0.04, 0.06)])
		"rail":                                                                    # top rail + infill panel + end posts (y in metres: scale 1)
			B.append([Vector2(-0.5, 0), Vector3(0, 0.95, -0.03), Vector2(0.5, 0), Vector3(0, 1.0, 0.03)])
			B.append([Vector2(-0.5, 0), Vector3(0, 0.1, -0.01), Vector2(0.5, 0), Vector3(0, 0.95, 0.01)])
			B.append([Vector2(-0.5, 0), Vector3(0, 0, -0.03), Vector2(-0.5, 0), Vector3(0.05, 1.0, 0.03)])
			B.append([Vector2(0.5, 0), Vector3(-0.05, 0, -0.03), Vector2(0.5, 0), Vector3(0, 1.0, 0.03)])
	return B

## boxes → one mesh; UV = each vertex's anchor, VERTEX = its offset in metres (the shader rebuilds the position).
## The face against the wall (z min = 0) is left out.
static func _nine_mesh(boxes: Array) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for bx in boxes:
		var a0: Vector2 = bx[0]; var o0: Vector3 = bx[1]; var a1: Vector2 = bx[2]; var o1: Vector3 = bx[3]
		# corner (i, j, k) ∈ {0,1}³ → anchor + offset
		var corner := func(i: int, j: int, k: int) -> Array:
			return [Vector2(a1.x if i else a0.x, a1.y if j else a0.y), Vector3(o1.x if i else o0.x, o1.y if j else o0.y, o1.z if k else o0.z)]
		var faces := [[Vector3.RIGHT, [[1, 0, 0], [1, 1, 0], [1, 1, 1], [1, 0, 1]]], [Vector3.LEFT, [[0, 0, 1], [0, 1, 1], [0, 1, 0], [0, 0, 0]]],
			[Vector3.UP, [[0, 1, 0], [0, 1, 1], [1, 1, 1], [1, 1, 0]]], [Vector3.DOWN, [[0, 0, 1], [0, 0, 0], [1, 0, 0], [1, 0, 1]]],
			[Vector3.BACK, [[0, 0, 1], [1, 0, 1], [1, 1, 1], [0, 1, 1]]]]
		for f in faces:
			var nn: Vector3 = f[0]; var cs := []
			for ijk in f[1]: cs.append(corner.call(ijk[0], ijk[1], ijk[2]))
			# reference positions (a typical 3 m × 3.5 m bay) only to choose the winding
			var ref := []
			for c in cs: ref.append(Vector3(c[0].x * 3.0, c[0].y * 3.5, 0) + c[1])
			var order := [0, 1, 2, 0, 2, 3]
			if (ref[1] - ref[0]).cross(ref[2] - ref[0]).dot(nn) > 0.0: order = [0, 2, 1, 0, 3, 2]
			for i in order:
				st.set_normal(nn); st.set_uv(cs[i][0]); st.add_vertex(cs[i][1])
	return st.commit()

static func module_mat(nine: bool) -> Material:
	var key := "mod9" if nine else "mod"
	if _mats.has(key): return _mats[key]
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
global uniform float city_lights;   // 0 noon … 1 night (daynight.gd)
%s
void fragment() {
	float a = COLOR.a;   // 1 matte · 0.75 metal · 0.5 wood/canvas · 0.25 lit sign · 0 road paint
	ALBEDO = COLOR.rgb;
	ROUGHNESS = a > 0.875 ? 0.85 : (a > 0.625 ? 0.45 : (a > 0.375 ? 0.92 : (a > 0.125 ? 0.5 : 0.7)));
	METALLIC = a > 0.625 && a < 0.875 ? 0.55 : 0.0;
	EMISSION = a > 0.125 && a < 0.375 ? COLOR.rgb * 0.35 * mix(0.4, 1.0, city_lights) : vec3(0.0);
}
""" % ["""void vertex() {
	vec3 s = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	VERTEX = vec3(UV.x, UV.y, 0.0) + VERTEX / max(s, vec3(1e-4));
}""" if nine else ""]
	var m := ShaderMaterial.new(); m.shader = sh
	_mats[key] = m
	return m

## (cached: a new vertex-colour StandardMaterial3D compiles its shader variant — a 47 ms step in the first city's build)
static func _std(c: Color, rough: float, vcol := false) -> StandardMaterial3D:
	var key := "std|%s|%.2f|%s" % [c.to_html(), rough, vcol]
	if _mats.has(key): return _mats[key]
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.vertex_color_use_as_albedo = vcol
	_mats[key] = m
	return m

static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, nn: Vector3, col: Color) -> void:
	var t := [a, b, c]
	if (b - a).cross(c - a).dot(nn) > 0.0: t = [a, c, b]
	for p in t: st.set_color(col.srgb_to_linear()); st.set_normal(nn); st.add_vertex(p)

static func _quad(st: SurfaceTool, q: Array, nn: Vector3, col: Color) -> void:
	_tri(st, q[0], q[1], q[2], nn, col); _tri(st, q[0], q[2], q[3], nn, col)

# ---------------------------------------------------------------- the facade shader (shells)
## CUSTOM0 = (style, floor height, bay width [0 = no windows], ground-floor height), CUSTOM1 = (top of the top window
## floor, blank wall, shopfront ground floor, building seed); UV = (metres along the edge, height). style −1 = roof.
## Window rects = the frame modules' (city2_gen.gd WIN) — keep the two tables in step.
static func facade_mat() -> ShaderMaterial:
	if _mats.has("facade"): return _mats["facade"]
	var fw := []; var sl := []; var hd := []
	for s in 6:
		var w: Dictionary = Gen.WIN[s]; fw.append("%.3f" % w.fw); sl.append("%.3f" % w.sill); hd.append("%.3f" % w.head)
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
global uniform float city_lights;   // 0 noon … 1 night (daynight.gd)
varying flat vec4 c0;      // FLAT: per-face constants — interpolated, the seed's float error × the hash = per-pixel noise
varying flat vec4 c1;
const float FW[6] = float[](%s);
const float SILL[6] = float[](%s);
const float HEAD[6] = float[](%s);
void vertex() { c0 = CUSTOM0; c1 = CUSTOM1; }
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
// (foveation-1105) the shading rate of this pixel's tile (xr_render.gd's map, the same texture the GPU uses): coarse
// shading makes derivatives 2–4× bigger, which faded every window to its average at the edges of the view ("no lights",
// Zeke 11-04). fw() = fwidth per REAL pixel, whatever the rate — the centre (rate 1) is unchanged.
global uniform float vrs_on;
global uniform sampler2DArray vrs_map;
float vrs_rate(vec2 suv, int view) {
	if (vrs_on < 0.5) return 1.0;
	ivec3 sz = textureSize(vrs_map, 0);
	float c = texelFetch(vrs_map, ivec3(clamp(ivec2(suv * vec2(sz.xy)), ivec2(0), sz.xy - 1), min(view, sz.z - 1)), 0).r;
	return exp2(floor(c * 2.0 + 0.1));
}
#define FWR(x) (fwidth(x) / RATE)
// 1 on a periodic line of width w (fraction of the period), anti-aliased: fades to its average when the period is sub-pixel
float lines(float x, float w, float RATE) {
	float fw = FWR(x);
	float l = smoothstep(w + fw, w, fract(x)) ;
	return mix(l, w, clamp(fw * 1.5 - 0.5, 0.0, 1.0));
}
void fragment() {
	float RATE = vrs_rate(SCREEN_UV, int(VIEW_INDEX));
	float u = UV.x; float v = UV.y; vec3 base = COLOR.rgb;
	if (c0.x < -0.5) {                                             // roof: tar / gravel
		float n = h21(floor(UV * 1.3) + c1.w);
		ALBEDO = vec3(0.26, 0.26, 0.27) * (0.85 + 0.2 * n); ROUGHNESS = 0.95; METALLIC = 0.0;
	} else {
	int st = int(c0.x + 0.5); float fh = c0.y; float bay = c0.z; float gh = c0.w;
	float topw = c1.x; float blank = c1.y; float shop = c1.z; float sd = c1.w;
	vec3 wall = base; float rough = 0.85;
	if (st == 2) {                                                 // brick: running bond, mortar, per-brick shade
		float row = floor(v / 0.077); float bu = u / 0.23 + mod(row, 2.0) * 0.5;
		float shade = mix(1.0, 0.86 + 0.24 * h21(vec2(floor(bu), row) + sd), clamp(1.0 - FWR(bu) * 5.0, 0.0, 1.0));
		float mortar = max(lines(v / 0.077, 0.14, RATE), lines(bu, 0.05, RATE));
		wall = mix(base * shade, vec3(0.72, 0.7, 0.66), mortar * 0.7);
	} else if (st == 5) {                                          // stone: ashlar blocks
		float row = floor(v / 0.6); float bu = u / 1.2 + mod(row, 2.0) * 0.5;
		float shade = mix(1.0, 0.93 + 0.1 * h21(vec2(floor(bu), row) + sd), clamp(1.0 - FWR(bu) * 2.0, 0.0, 1.0));
		wall = base * shade * (1.0 - 0.18 * max(lines(v / 0.6, 0.03, RATE), lines(bu, 0.015, RATE)));
	} else if (st == 0) {                                          // concrete: panel joints per floor + 1.5 m, faint stain
		wall = base * (1.0 - 0.14 * max(lines(v / fh, 0.012, RATE), lines(u / 1.5, 0.012, RATE))) * (0.94 + 0.06 * h21(floor(vec2(u, v) * 0.5) + sd));
	} else if (st == 3) {                                          // wood: lap siding (a shade ramp per 20 cm board)
		wall = base * mix(0.9, 0.78 + 0.22 * fract(v / 0.2), clamp(1.0 - FWR(v / 0.2) * 2.0, 0.0, 1.0));
		rough = 0.9;
	} else if (st == 4) {                                          // metal: corrugated ribs
		wall = base * mix(0.93, 0.86 + 0.14 * sin(u / 0.2 * 6.2832), clamp(1.0 - FWR(u / 0.2) * 2.0, 0.0, 1.0));
		rough = 0.5;
	} else if (st == 1) {                                          // glass curtain: the "wall" is the spandrel glass
		wall = base * 0.55; rough = 0.26;
	}
	float win = 0.0; vec2 id = vec2(0.0);
	if (bay > 0.0 && blank < 0.5) {
		float fx = fract(u / bay); float k = floor(u / bay);
		if (v >= gh && v < topw) {
			float fl = floor((v - gh) / fh); float fy = fract((v - gh) / fh);
			win = step(abs(fx - 0.5), FW[st] * 0.5) * step(SILL[st], fy) * step(fy, HEAD[st]); id = vec2(k, fl + 1.0);
		} else if (v < gh) {
			float fy = v / gh;
			if (shop > 0.5) win = step(abs(fx - 0.5), 0.45) * step(0.08, fy) * step(fy, 0.8);
			else win = step(abs(fx - 0.5), FW[st] * 0.5) * step(SILL[st], fy) * step(fy, HEAD[st]);
			id = vec2(k, 0.0);
		}
	}
	float r = h21(id + sd * 0.013);
	float lit = step(mix(0.9, 0.66, city_lights), r) * (1.0 - step(0.5, shop) * step(v, gh)) + step(0.5, shop) * step(v, gh) * step(0.3, r) * 0.5;
	// sub-pixel windows (far / grazing): blend to the cell's AVERAGE (coverage, 1/3 lit) — no shimmer in the headset
	if (bay > 0.0 && blank < 0.5) {
		float k = clamp(max(FWR(u / bay), FWR(v / fh)) * 3.0 - 0.4, 0.0, 1.0);
		float cov = v < gh && shop > 0.5 ? 0.65 : FW[st] * (HEAD[st] - SILL[st]);
		win = mix(win, cov, k); lit = mix(lit, 0.34, k);
	}
	vec3 glass = st == 1 ? base * 0.35 + vec3(0.04, 0.06, 0.08) : vec3(0.06, 0.08, 0.1) + 0.04 * r;
	vec3 lamp = mix(vec3(1.0, 0.78, 0.5), vec3(0.85, 0.92, 1.0), step(0.85, h21(id + 3.1)));
	ALBEDO = mix(wall, glass, win);
	ROUGHNESS = mix(rough, 0.2, win);           // dielectric glass: metallic glass sparkled per pixel (sky radiance)
	METALLIC = 0.0;
	EMISSION = win * lit * lamp * 0.55 * mix(0.15, 1.0, city_lights);
	}
}
""" % [", ".join(fw), ", ".join(sl), ", ".join(hd)]
	var m := ShaderMaterial.new(); m.shader = sh
	_mats["facade"] = m
	return m

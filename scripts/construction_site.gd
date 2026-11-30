extends RefCounted
## CONSTRUCTION SITES (construct-1111, docket DK-63 — Zeke 11-11: "when a section hasn't been built yet you could just put
## construction stuff there like the cranes and stuff you have already — copy and paste it over and over. And add some new
## cranes, different half-built buildings … orange cones of different types, caution tape and other stuff").
##
##   plan(lot, seed, ceiling)  PURE DATA (no scene): fills one lot rectangle (City-local x/z) believably, the same every time
##                             for the same (lot, seed, ceiling) — every peer builds the same site with no traffic:
##     · HOARDING round the lot (2.4 m, one gate gap 8 m) on posts; dirt + gravel ground
##     · a HALF-BUILT TOWER on one of the building kit's footprints (building_kit.gd FOOTPRINTS, storey FH = 4.2 m, so it
##       matches the towers that will replace it): columns from the ground, concrete floor slabs up to S, an OPEN FRAME (edge
##       beams, no slabs) above them up to F, the concrete CORE rising 2–4 storeys ahead of the slabs with its jump-form on
##       top, CLIMBING SCREENS round the top slab floors, glass on the finished lower floors (some sides), a HOIST. A small lot
##       gets a LOW-RISE frame wrapped in SCAFFOLDING instead.
##     · 1–3 TOWER CRANES: the first one is a copy of the REACTIVE crane (city_movers.gd reactive_crane — the same SlewJib
##       physics as city_big_test CB7: a hang / gentle swing doesn't turn it, a hard swing does, friction stops it, ±40°), the
##       others STATIC (lattice mast + jib + counter-jib + counterweights + trolley + hook, flat-top or hammerhead), each jib
##       swept INSIDE its lot, staggered ≥ 13 m in height where two sweeps overlap, every apex under the lot's ceiling
##     · a MOBILE CRANE (telescopic boom) on some sites, an EXCAVATOR, scaffolding, a site office (ISO 20 ft containers,
##       stacked, with a stair), portable toilets, a skip, rebar / pipe / formwork / pallet stacks, a gravel pile
##     · TRAFFIC CONES of 4 heights (28 / 45 / 71 / 91 cm), channelizer DRUMS, delineator posts, JERSEY barriers (concrete,
##       New-Jersey profile) and WATER-FILLED barriers (orange/white), CAUTION TAPE (black/yellow, sagging) between posts round
##       a hazard area, mobile LIGHT TOWERS, a gate sign
##   place_all(big)            puts a site on every lot that the master plan v3 (scratch/cityplan/plan_master3.py) gives to a
##                             district that isn't built yet AND where the land exists today (city_big.gd BOUNDS minus the
##                             river/holes), on ground nothing stands on (every collider of today's city rasterised), off every
##                             street (city_roads.gd streets()) and keep-out (Aurelion's future base, the existing cranes'
##                             sweeps, the south band DK-62 will move), and UNDER every flying-car leg, shuttle loop, lane
##                             level and pad (city_skylanes.gd) with CAR_R + CLEAR_SKY of air. ENABLED gates it district by
##                             district (DK-64 build order: switch a district off the day it gets built); IRIS_NO_CONSTRUCTION=1
##                             = all off (A/B).
## PERFORMANCE: every piece goes through ONE city_kit.gd Kit (MultiMesh per mesh × material × 110 m cell): cones, drums, posts,
## tape, scaffold tubes, lattice members are instances, not nodes. Small parts cast NO shadow and leave at 220 m; crane lattice
## casts no shadow; the structure (columns, slabs, core) does. Colliders: one box per column line / slab / core / fence run /
## crane mast + jib / container / barrier run — none for cones, tape or scaffold tubes (scaffold boards: one per lift).
## REAL PROPORTIONS (sources in the commit / report): tower-crane jibs 30–80 m (we fit 22–60 m inside the lot), traffic cones
## 28–91 cm (12/18/28/36 in: 18 in low-speed by day, 28–36 in faster / at night — vendor + state MUTCD guides; the exact section
## number varies by edition), drums ≥ 36 in × 18 in (2009 MUTCD Fig. 6F-7), NJ barrier 81 cm tall × 61 cm base in 3 m sections, ISO
## 20 ft container 6.06 × 2.44 × 2.59 m, hoarding 2.4 m, scaffold bays 2.5 m × lifts 2.0 m × 1.2 m wide on 48.3 mm tube,
## caution tape 75 mm wide ~1 m up.
const Kit := preload("res://scripts/city_kit.gd")
const Movers := preload("res://scripts/city_movers.gd")
const BK := preload("res://scripts/building_kit.gd")

const FH := BK.FH                       ## storey (4.2 m, Aurelion's)
const FENCE_H := 2.4
const GATE_W := 8.0
const YARD := 7.0                       ## m of yard kept between the fence and the tower on the gate side (office, stacks)
const CONE_H := [0.28, 0.45, 0.71, 0.91]
const DRUM := Vector2(0.46, 0.95)       ## diameter, height
const JERSEY := Vector3(0.61, 0.81, 3.0)   ## base width, height, section length
const WATER_BAR := Vector3(0.45, 1.0, 2.0)
const CONTAINER := Vector3(6.06, 2.59, 2.44)
const SCAF_BAY := 2.5
const SCAF_LIFT := 2.0
const SCAF_W := 1.2
const TUBE_R := 0.024
const TAPE_Y := 0.86
const JIB_MIN := 22.0
const JIB_MAX := 60.0
const COUNTER_REACTIVE := 15.8          ## the reactive crane's counter-jib + counterweight reach behind the mast (city_movers.gd)
const SLEW_LIMIT := 0.7481              ## rad: SlewJib.limit (40°) + the hinge's 0.05 slack
const CRANE_CLEAR := 8.0                ## the jib's bottom over the highest structure it swings over
const CRANE_STAGGER := 13.0             ## two overlapping sweeps: this far apart in height (the lower crane's A-frame/apex ≈ 11 m + 2 m)
const MIN_SIDE := 27.0                  ## a lot narrower than this gets no site
const MAX_SIDE := 96.0
const CELL := 3.0                       ## placement grid (m)
const STREET_PAD := 1.5                 ## off every street's edge
const LOT_GAP := 6.0                    ## between two sites (an access lane)
const CLEAR_SKY := 6.0                  ## air between a site's top and a flying car's sphere
const DEFAULT_CEILING := 140.0
const VIS_DETAIL := 220.0
## (rest5b-1114, DK-128) MOVING ROOF CRANES — the big city's ONE operator-loop crane (city_movers.gd Crane), SHORTENED, climbing
## out of a half-built tower's core: picks a bundle up in the yard, hoists, slews RIGHT, lowers it into a bay on the top slab,
## unhooks, swings back. MOVING_MAX sites get one (the first that fit, in lot order — the same on every peer).
const MOVING_MAX := 4
const MOVING_JIB_MAX := 45.0            ## shortened (the original's jib is 62 m)
const MOVING_LOAD := 4.0
const MOVING_VIS := 480.0               ## the district's far range (each crane = jib + hook + bundle + trolley draws, cables ≤ 260 m)                ## the bundle's length (fits a bay; the original's is 7 m)
const BAY_CLEAR := 2.6                  ## a set-down bay: this much room round its centre (the bundle's half-diagonal 2.14 + 0.45)
const PICK_CLEAR := 5.0                 ## the yard pick-up spot: a 10 m square nothing else stands on
const VIS_MID := 400.0

## MASTER PLAN v3 (scratch/cityplan/plan_master3.py: D + the grown tall core circle), City-local x/z. First match wins.
const ZONES := [
	["tall_core", "circle", Vector3(18.75, -244.0, 470.0)],
	["civic_center", "rect", Rect2(-420, -680, 840, 350)],
	["west_residential", "rect", Rect2(-950, -330, 615, 610)],
	["financial", "rect", Rect2(335, -330, 615, 610)],
	["tech_campus", "rect", Rect2(-950, -680, 530, 350)],
	["entertainment", "rect", Rect2(420, -680, 530, 350)],
	["south_bank", "rect", Rect2(-950, -1300, 750, 450)],
	["university", "rect", Rect2(-200, -1300, 780, 450)],
	["industry", "rect", Rect2(580, -1300, 370, 450)],
	["medical", "rect", Rect2(-950, -1700, 950, 400)],
	["nature_park", "rect", Rect2(0, -1700, 950, 400)],
]
## DK-64: a district gets FALSE here the day it is built (its sites go, its buildings come). Every one is unbuilt today.
const ENABLED := {"tall_core": true, "civic_center": true, "west_residential": true, "financial": true, "tech_campus": true,
	"entertainment": true, "south_bank": true, "university": true, "industry": true, "medical": true, "nature_park": true}
## built TODAY although the plan gives the land to another district: the south band (interstate, waterfront park + Ferris
## wheel, river, steelworks). (river-1112, DK-62) it moved 360 m south to v3's z (city_big.gd SOUTH_SHIFT): its old land
## (z −318…−678) is the Civic Center's / the tall core's now and gets sites; this rect follows the band (z −938…−668)
const BUILT_TODAY := [Rect2(-335.0, -938.0, 670.0, 270.0)]
## never a site: the CITY PLAZA in front of the gate home (city.gd GATE_LOCAL, the core ground south of its blocks), the
## TEMPLE's yard (a 115 m square round the temple centre, City-local (0, 190): ENTER_R 95 + 20), WEST BOULEVARD over the
## subway + the station's stairwell and rooms (city_big.gd LOOP_W −112, ST_WALL_X −124: x −136…−88)
const NEVER := [Rect2(-88.0, 64.75, 176.0, 57.25), Rect2(-115.0, 75.0, 230.0, 230.0), Rect2(-136.0, -320.0, 48.0, 385.0)]
const OVERSAIL := 20.0                  ## m a jib may swing past its lot (over a street — real cranes oversail), clear of everything

const HOARD := [Color(0.62, 0.5, 0.33, 0.0), Color(0.16, 0.3, 0.55, 0.0), Color(0.2, 0.36, 0.24, 0.0), Color(0.82, 0.82, 0.8, 0.0)]
const CRANE_COL := [Color(0.95, 0.72, 0.08, 0.0), Color(0.92, 0.2, 0.15, 0.0), Color(0.93, 0.93, 0.9, 0.0), Color(0.2, 0.5, 0.85, 0.0)]
const CONCRETE := Color(0.6, 0.59, 0.56, 0.0)
const CORE_COL := Color(0.66, 0.65, 0.62, 0.0)
const STEEL := Color(0.45, 0.47, 0.5, 0.0)
const RUST := Color(0.55, 0.3, 0.18, 0.0)
const DIRT := Color(0.36, 0.28, 0.2, 0.0)
const GRAVEL := Color(0.5, 0.49, 0.46, 0.0)
const WOOD := Color(0.62, 0.48, 0.3, 0.0)
const ORANGE := Color(1.0, 0.38, 0.05, 0.0)
const SAFETY_Y := Color(1.0, 0.82, 0.1, 0.0)
const DARK := Color(0.12, 0.12, 0.13, 0.0)
const GLASS := Color(0.4, 0.48, 0.56, Kit.STYLE_GLASS)
const EDGE_PROUD := 0.02          ## a box collider's sides stand this far past its mesh (holes H4: a ray down an exact side face misses)

# ======================================================================== the recorder (pure data; replayed into a Kit)
class Rec:
	var items: Array = []      ## [mesh kind, material, Transform3D (City-local), Color, shadow, vis]
	var shapes: Array = []     ## [centre, size, Basis] — or [centre, Vector3.ZERO, Basis, PackedVector3Array points] (a convex hull)
	var reactive: Array = []   ## [{top (City-local mast top), heading, jib, col}]
	var movers: Array = []     ## (DK-128) [{ring, theta_a, turn, r_a, r_b, ground_a, ground_b, hook_hi, jib, counter, load_len, col}]
	var labels: Array = []     ## [{at, normal, text}]
	func put(kind: String, mat: String, xf: Transform3D, col: Color, shadow := true, vis := -1.0) -> void:
		items.append([kind, mat, xf, col, shadow, vis])
	func box(c: Vector3, s: Vector3, col: Color, mat := "concrete", solid := false, rot := Basis(), shadow := true, vis := -1.0) -> void:
		put("box", mat, Transform3D(rot * Basis.from_scale(s), c), col, shadow, vis)
		if solid: shapes.append([c, s, rot])
	func beam(a: Vector3, b: Vector3, t: float, col: Color, mat := "steel", solid := false, shadow := true, vis := -1.0) -> void:
		var d := b - a; var L := d.length()
		if L < 1e-4: return
		var z := d / L
		var up := Vector3.UP if absf(z.y) < 0.95 else Vector3.RIGHT
		var x := up.cross(z).normalized(); var y := z.cross(x)
		box((a + b) * 0.5, Vector3(t, t, L), col, mat, solid, Basis(x, y, z), shadow, vis)
	func pole(a: Vector3, b: Vector3, r: float, col: Color, mat := "steel", vis := VIS_DETAIL) -> void:
		var d := b - a; var L := d.length()
		if L < 1e-4: return
		var y := d / L
		var x := (Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).cross(y).normalized(); var z := x.cross(y)
		put("pole", mat, Transform3D(Basis(x * r * 2.0, y * L, z * r * 2.0), (a + b) * 0.5), col, false, vis)
	func model(kind: String, at: Vector3, scale: Vector3, yaw: float, col: Color, mat := "concrete", shadow := false, vis := VIS_DETAIL) -> void:
		put(kind, mat, Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(scale), at), col, shadow, vis)

# ======================================================================== the code meshes (registered into city_kit's cache)
## every custom mesh: unit-ish, origin at the BOTTOM centre, vertex colours (the instance colour multiplies them)
static func ensure_meshes() -> void:
	if Kit._meshes.has("cs_cone"): return
	Kit._meshes["cs_cone"] = _cone_mesh()
	Kit._meshes["cs_drum"] = _drum_mesh()
	Kit._meshes["cs_jersey"] = _jersey_mesh()
	Kit._meshes["cs_tape"] = _tape_mesh()
	Kit._meshes["cs_pile"] = _pile_mesh()
	for fp in BK.FOOTPRINTS:
		var f: Array = BK.FOOTPRINTS[fp]
		Kit._meshes["cs_slab_" + fp] = BK.prism(f[0], f[1], f[2], f[3])

## a lathe: rings [[radius, y, colour], …] round +Y (n sides), capped top + bottom
static func _lathe(st: SurfaceTool, rings: Array, n: int, y_off := 0.0) -> void:
	for i in rings.size() - 1:
		var a: Array = rings[i]; var b: Array = rings[i + 1]
		for s in n:
			var t0 := TAU * s / n; var t1 := TAU * (s + 1) / n
			var p00 := Vector3(cos(t0) * a[0], a[1] + y_off, sin(t0) * a[0]); var p10 := Vector3(cos(t1) * a[0], a[1] + y_off, sin(t1) * a[0])
			var p01 := Vector3(cos(t0) * b[0], b[1] + y_off, sin(t0) * b[0]); var p11 := Vector3(cos(t1) * b[0], b[1] + y_off, sin(t1) * b[0])
			_quad(st, p00, p10, p11, p01, a[2])
	var top: Array = rings[rings.size() - 1]
	for s in n:
		var t0 := TAU * s / n; var t1 := TAU * (s + 1) / n
		_tri(st, Vector3(0, top[1] + y_off, 0), Vector3(cos(t1) * top[0], top[1] + y_off, sin(t1) * top[0]), Vector3(cos(t0) * top[0], top[1] + y_off, sin(t0) * top[0]), top[2], Vector3.UP)

## a quad wound so its face points OUTWARD from the mesh's axis (Godot front faces wind clockwise seen from outside)
static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var m := (a + b + c + d) * 0.25
	var out := (b - a).cross(d - a).normalized()
	var radial := Vector3(m.x, 0, m.z)
	if out.dot(radial) < 0.0: out = -out
	_tri(st, a, b, c, col, out); _tri(st, a, c, d, col, out)

## one triangle facing `out` (Godot's front faces wind CLOCKWISE seen from outside: the right-hand normal points INWARD)
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, out := Vector3.UP) -> void:
	var n := (b - a).cross(c - a)
	if n.dot(out) > 0.0:
		var t := b; b = c; c = t; n = -n
	var nn := (-n).normalized()
	st.set_color(col); st.set_normal(nn); st.add_vertex(a)
	st.set_color(col); st.set_normal(nn); st.add_vertex(b)
	st.set_color(col); st.set_normal(nn); st.add_vertex(c)

static func _box_into(st: SurfaceTool, c: Vector3, s: Vector3, col: Color) -> void:
	var h := s * 0.5
	var P := func(x: float, y: float, z: float) -> Vector3: return c + Vector3(x * h.x, y * h.y, z * h.z)
	for f in [[Vector3.RIGHT], [Vector3.LEFT], [Vector3.UP], [Vector3.DOWN], [Vector3.BACK], [Vector3.FORWARD]]:
		var nrm: Vector3 = f[0]
		var u := Vector3(nrm.y, nrm.z, nrm.x); var v := nrm.cross(u)
		var q := [nrm + u + v, nrm - u + v, nrm - u - v, nrm + u - v]
		var pts := []
		for k in q: pts.append(P.call(k.x, k.y, k.z))
		for tri in [[pts[0], pts[1], pts[2]], [pts[0], pts[2], pts[3]]]:
			var g: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
			if g.dot(nrm) > 0.0: tri = [tri[0], tri[2], tri[1]]
			for p in tri: st.set_color(col); st.set_normal(nrm); st.add_vertex(p)

static func _commit(st: SurfaceTool) -> ArrayMesh:
	return st.commit()

## the traffic cone, 1 m tall (instances scale it to 0.28–0.91 m): a square black base plate + an orange frustum with two
## white retro-reflective bands (MUTCD: the upper 6 in band + a lower 4 in band on 28 in cones)
static func _cone_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box_into(st, Vector3(0, 0.02, 0), Vector3(0.52, 0.04, 0.52), Color(0.08, 0.08, 0.08))
	var o := Color(1.0, 0.36, 0.05); var w := Color(0.95, 0.95, 0.92)
	var r := func(y: float) -> float: return lerpf(0.19, 0.035, y)
	var ys := [[0.04, o], [0.45, w], [0.55, o], [0.62, w], [0.78, o], [1.0, o]]
	var rings := []                                  # band i (ys[i] → ys[i+1]) takes ys[i]'s colour (_lathe colours by the lower ring)
	for i in ys.size(): rings.append([r.call(ys[i][0]), ys[i][0], ys[i][1]])
	_lathe(st, rings, 10)
	return _commit(st)

## the channelizer drum, 1 m (scaled): 4 orange + white bands on a black rubber base ring
static func _drum_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var o := Color(1.0, 0.36, 0.05); var w := Color(0.95, 0.95, 0.92)
	var rings := [[0.5, 0.0, Color(0.08, 0.08, 0.08)], [0.5, 0.08, o], [0.48, 0.25, w], [0.47, 0.4, o], [0.46, 0.55, w], [0.45, 0.7, o], [0.44, 0.85, w], [0.43, 1.0, o]]
	_lathe(st, rings, 12)
	return _commit(st)

## a New-Jersey barrier section: 1 m long along +Z (the instance scales it to 3 m), the real profile (base 0.61, 0.81 tall:
## 3 in vertical, the 55° break at 13 in, then 84° to a 6 in top) extruded
static func _jersey_mesh() -> ArrayMesh:
	var prof := [Vector2(-0.305, 0.0), Vector2(-0.305, 0.076), Vector2(-0.18, 0.33), Vector2(-0.075, 0.81), Vector2(0.075, 0.81), Vector2(0.18, 0.33), Vector2(0.305, 0.076), Vector2(0.305, 0.0)]
	return _extrude(prof, Color(0.72, 0.71, 0.68))

## the water-filled barrier (1 m along +Z, scaled to 2 m): a tapered plastic block (white instances alternate with orange)
static func _water_mesh() -> ArrayMesh:
	var prof := [Vector2(-0.225, 0.0), Vector2(-0.225, 0.2), Vector2(-0.14, 0.85), Vector2(-0.1, 1.0), Vector2(0.1, 1.0), Vector2(0.14, 0.85), Vector2(0.225, 0.2), Vector2(0.225, 0.0)]
	return _extrude(prof, Color(1, 1, 1))

## a profile (x, y) extruded z −0.5 … 0.5, end caps (fan), outward faces
static func _extrude(prof: Array, col: Color) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in prof.size() - 1:
		var a: Vector2 = prof[i]; var b: Vector2 = prof[i + 1]
		var p0 := Vector3(a.x, a.y, -0.5); var p1 := Vector3(b.x, b.y, -0.5); var p2 := Vector3(b.x, b.y, 0.5); var p3 := Vector3(a.x, a.y, 0.5)
		var out := Vector3((a.y - b.y), (b.x - a.x), 0).normalized() * -1.0     # the profile runs bottom-left → top → bottom-right
		for tri in [[p0, p1, p2], [p0, p2, p3]]:
			var g: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
			if g.dot(out) > 0.0: tri = [tri[0], tri[2], tri[1]]
			for p in tri: st.set_color(col); st.set_normal(out); st.add_vertex(p)
	for zc in [-0.5, 0.5]:
		var nrm := Vector3(0, 0, signf(zc))
		for i in range(1, prof.size() - 1):
			var tri := [Vector3(prof[0].x, prof[0].y, zc), Vector3(prof[i].x, prof[i].y, zc), Vector3(prof[i + 1].x, prof[i + 1].y, zc)]
			var g: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
			if g.dot(nrm) > 0.0: tri = [tri[0], tri[2], tri[1]]
			for p in tri: st.set_color(col); st.set_normal(nrm); st.add_vertex(p)
	return _commit(st)

## caution tape: 1 m along +Z, 75 mm tall, 4 black/yellow stripe pairs (two-sided: a thin box per stripe)
static func _tape_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 8:
		var col := Color(1.0, 0.85, 0.05) if i % 2 == 0 else Color(0.05, 0.05, 0.05)
		_box_into(st, Vector3(0, 0, -0.5 + (i + 0.5) / 8.0), Vector3(0.004, 0.075, 1.0 / 8.0), col)
	return _commit(st)

## a gravel/sand pile: a low lathe cone 1 m tall, radius 1
static func _pile_mesh() -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := Color(1, 1, 1)
	_lathe(st, [[1.0, 0.0, c], [0.75, 0.42, c], [0.4, 0.82, c], [0.1, 1.0, c]], 10)
	return _commit(st)

# ======================================================================== ONE SITE
## lot: Rect2 (x, z, w, d) City-local; ceiling: the highest y anything may reach; opts: {reactive: bool, district: String,
## oversail: m a jib may swing past the lot (default 0.6 = none), obstacles: [AABB City-local] its sweep must miss}
## → {rec: Rec, info: {...}}. Pure: the same inputs give the same output.
static func plan(lot: Rect2, seed: int, ceiling := DEFAULT_CEILING, opts := {}) -> Dictionary:
	var rng := RandomNumberGenerator.new(); rng.seed = seed
	var R := Rec.new()
	var info := {"lot": lot, "seed": seed, "ceiling": ceiling, "district": str(opts.get("district", "")), "towers": [], "cranes": [], "kind": ""}
	var gate := rng.randi_range(0, 3)                    # 0 −z side, 1 +x, 2 +z, 3 −x
	info.gate = gate
	_fence(R, rng, lot, gate)
	_ground(R, rng, lot)
	# the building: the biggest kit footprint (×1…1.6) that fits leaving the yard on the gate side + 3 m round the rest
	var inner := lot.grow(-3.5)
	var yard := _side_grow(inner, gate, -YARD)
	var fps := BK.FOOTPRINTS.keys()
	var fp_name: String = fps[rng.randi_range(0, fps.size() - 1)]
	var f: Array = BK.FOOTPRINTS[fp_name]
	var sc := rng.randf_range(1.0, 1.6)
	var w := float(f[0]) * sc; var d := float(f[1]) * sc
	if rng.randf() < 0.5: var t := w; w = d; d = t
	if w > yard.size.x or d > yard.size.y:                # shrink to fit (×0.75 min), else the low-rise frame
		var k := minf(yard.size.x / w, yard.size.y / d)
		w *= k; d *= k
	var fmin := minf(float(f[0]), float(f[1])); var fmax := maxf(float(f[0]), float(f[1]))
	var low := minf(w, d) < fmin * 0.75 or maxf(w, d) < fmax * 0.75 or ceiling < 40.0
	if low:
		fp_name = "rect"; w = minf(yard.size.x, 36.0); d = minf(yard.size.y, 24.0)
	var tc := yard.get_center()
	# push the building away from the gate (towards the far side of the yard)
	var push := Vector2.ZERO
	match gate:
		0: push = Vector2(0, (yard.size.y - d) * 0.5)
		1: push = Vector2(-(yard.size.x - w) * 0.5, 0)
		2: push = Vector2(0, -(yard.size.y - d) * 0.5)
		3: push = Vector2((yard.size.x - w) * 0.5, 0)
	tc += push * rng.randf_range(0.4, 1.0)
	var T := Vector3(tc.x, 0, tc.y)
	var top := 0.0
	var core_deck := -1.0
	var slab_y := -1.0; var bays := []
	if low:
		top = _lowrise(R, rng, T, w, d, minf(ceiling, 30.0), lot.grow(-0.8))
		info.kind = "lowrise"
	else:
		var tt: Array = _tower(R, rng, T, fp_name, w, d, ceiling - 16.0, lot.grow(-0.8))
		top = tt[0]; core_deck = tt[1]; slab_y = tt[2]; bays = tt[3]
		info.kind = "tower"
	info.towers.append({"c": T, "fp": fp_name, "w": w, "d": d, "top": top, "core_deck": core_deck, "slab_y": slab_y, "bays": bays})
	# the cranes
	var ncr := 1 if lot.get_area() < 1500.0 else (2 if lot.get_area() < 4000.0 else 3)
	ncr = mini(ncr, rng.randi_range(1, 3))
	var foot := Rect2(T.x - w * 0.5, T.z - d * 0.5, w, d)
	if bool(opts.get("moving", false)) and info.kind == "tower":    # (DK-128) a MOVING roof crane first, the others as before
		_moving_crane(R, rng, lot, foot, top, ceiling, info, float(opts.get("oversail", 0.6)), opts.get("obstacles", []))
		if not info.cranes.is_empty(): ncr = maxi(1, ncr - 1)
	_cranes(R, rng, lot, foot, top, ceiling, ncr, bool(opts.get("reactive", true)), info, float(opts.get("oversail", 0.6)), opts.get("obstacles", []))
	# the yard: office, toilets, skip, stacks, a mobile crane, an excavator, barriers, cones, tape, lights
	_yard(R, rng, lot, gate, foot, ceiling, info)
	info.top = top
	return {"rec": R, "info": info}

static func _side_grow(r: Rect2, side: int, by: float) -> Rect2:
	match side:
		0: return Rect2(r.position.x, r.position.y - by, r.size.x, r.size.y + by)
		1: return Rect2(r.position.x, r.position.y, r.size.x + by, r.size.y)
		2: return Rect2(r.position.x, r.position.y, r.size.x, r.size.y + by)
		_: return Rect2(r.position.x - by, r.position.y, r.size.x + by, r.size.y)

## the lot's edge as 4 sides: [a, b] (x, z) counter-clockwise from the −z side
static func _sides(lot: Rect2) -> Array:
	var p := lot.position; var e := lot.end
	return [[Vector2(p.x, p.y), Vector2(e.x, p.y)], [Vector2(e.x, p.y), Vector2(e.x, e.y)], [Vector2(e.x, e.y), Vector2(p.x, e.y)], [Vector2(p.x, e.y), Vector2(p.x, p.y)]]

static func _fence(R: Rec, rng: RandomNumberGenerator, lot: Rect2, gate: int) -> void:
	var col: Color = HOARD[rng.randi_range(0, HOARD.size() - 1)]
	var band: Color = [SAFETY_Y, Color(0.9, 0.9, 0.88, 0.0), ORANGE][rng.randi_range(0, 2)]
	var in_l := lot.grow(-0.3)
	var sides := _sides(in_l)
	for i in 4:
		var a: Vector2 = sides[i][0]; var b: Vector2 = sides[i][1]
		var runs := [[a, b]]
		if i == gate:
			var m := (a + b) * 0.5; var u := (b - a).normalized()
			runs = [[a, m - u * GATE_W * 0.5], [m + u * GATE_W * 0.5, b]]
			# the gate posts + a sign over the gap
			for g in [m - u * (GATE_W * 0.5 + 0.15), m + u * (GATE_W * 0.5 + 0.15)]:
				R.box(Vector3(g.x, 1.6, g.y), Vector3(0.3, 3.2, 0.3), DARK, "steel", true, Basis(), true, VIS_MID)
			var nrm := Vector3(-u.y, 0, u.x) * -1.0           # outward (the lot's sides run counter-clockwise seen from +Y)
			R.labels.append({"at": Vector3(m.x, 3.6, m.y) + nrm * 0.1, "normal": nrm, "text": "CONSTRUCTION SITE\nHARD HATS REQUIRED"})
			R.box(Vector3(m.x, 3.6, m.y), Vector3(absf(u.x) * 6.0 + 0.08, 1.3, absf(u.y) * 6.0 + 0.08), Color(0.12, 0.2, 0.35, 0.0), "steel", false, Basis(), false, VIS_MID)
		for rn in runs:
			var p0: Vector2 = rn[0]; var p1: Vector2 = rn[1]
			var L := p0.distance_to(p1)
			if L < 0.5: continue
			var mid := (p0 + p1) * 0.5; var dir := (p1 - p0) / L
			var rot := Basis(Vector3.UP, atan2(-dir.y, dir.x))
			R.box(Vector3(mid.x, FENCE_H * 0.5, mid.y), Vector3(L, FENCE_H, 0.06), col, "concrete", true, rot, true, VIS_MID)
			R.box(Vector3(mid.x, FENCE_H - 0.25, mid.y), Vector3(L, 0.3, 0.08), band, "concrete", false, rot, false, VIS_DETAIL)
			var n := int(L / 3.0)
			for k in n + 1:
				var q := p0 + dir * (L * k / maxf(n, 1))
				R.box(Vector3(q.x, FENCE_H * 0.5 + 0.05, q.y), Vector3(0.1, FENCE_H + 0.1, 0.1), DARK, "steel", false, Basis(), false, VIS_DETAIL)

static func _ground(R: Rec, rng: RandomNumberGenerator, lot: Rect2) -> void:
	var g := lot.grow(-0.4)
	R.box(Vector3(g.get_center().x, 0.015, g.get_center().y), Vector3(g.size.x, 0.03, g.size.y), DIRT, "asphalt", false, Basis(), false, -1.0)
	for i in rng.randi_range(2, 5):
		var w := rng.randf_range(6.0, minf(18.0, g.size.x * 0.5)); var d := rng.randf_range(6.0, minf(18.0, g.size.y * 0.5))
		var rr := Vector2(w, d).length() * 0.5 + 0.1                 # (turned up to ±0.3 rad: its circumscribed circle stays in)
		if g.size.x < rr * 2.0 or g.size.y < rr * 2.0: continue
		var c := Vector2(rng.randf_range(g.position.x + rr, g.end.x - rr), rng.randf_range(g.position.y + rr, g.end.y - rr))
		R.box(Vector3(c.x, 0.035, c.y), Vector3(w, 0.01, d), GRAVEL, "asphalt", false, Basis(Vector3.UP, rng.randf_range(-0.3, 0.3)), false, VIS_MID)

## the half-built tower → [its highest point (y), the top of the core's jump-form deck]
static func _tower(R: Rec, rng: RandomNumberGenerator, T: Vector3, fp: String, w: float, d: float, max_top: float, room := Rect2(-1e6, -1e6, 2e6, 2e6)) -> Array:
	var f: Array = BK.FOOTPRINTS[fp]
	var k := minf(w / float(f[0]), d / float(f[1]))
	var ch := float(f[2]) * k; var rad := float(f[3]) * k
	var planned := clampi(int((max_top - 2.0 * FH) / FH), 6, 40)
	var floors := clampi(int(round(planned * rng.randf_range(0.35, 0.85))), 4, planned)    # the frame's top floor
	var slabs := maxi(2, floors - rng.randi_range(1, 3))                                    # slabs up to here, open frame above
	var core_top := minf((slabs + rng.randi_range(2, 4)) * FH, max_top)
	var steel := rng.randf() < 0.4
	var col_c := RUST if steel else CONCRETE
	var col_t := 0.5 if steel else 0.8
	var frame_h := floors * FH
	# the columns: a grid inside the outline (≈ 8 m bays) + the outline itself, inset 0.6 m
	var ring := BK.ring(w - 1.2, d - 1.2, maxf(ch - 0.6, 0.0), maxf(rad - 0.6, 0.0))
	var cols := []
	var per := 0.0
	for i in ring.size(): per += ring[i].distance_to(ring[(i + 1) % ring.size()])
	var ncol := maxi(8, int(per / 8.0))
	var acc := 0.0; var step := per / ncol; var want := 0.0; var j := 0
	for i in ring.size():
		var a: Vector2 = ring[i]; var b: Vector2 = ring[(i + 1) % ring.size()]
		var L := a.distance_to(b)
		while want <= acc + L and j < ncol:
			cols.append(a.lerp(b, (want - acc) / maxf(L, 1e-4))); j += 1; want = j * step
		acc += L
	var nx := maxi(1, int(round((w - 1.2) / 8.0))); var nz := maxi(1, int(round((d - 1.2) / 8.0)))
	for ix in range(1, nx):
		for iz in range(1, nz):
			var p := Vector2(-(w - 1.2) * 0.5 + (w - 1.2) * ix / nx, -(d - 1.2) * 0.5 + (d - 1.2) * iz / nz)
			if Geometry2D.is_point_in_polygon(p, ring): cols.append(p)
	var cw := minf(w, d) * 0.3                                     # the core (stairs + lifts)
	# (DK-128) the BAYS a moving roof crane may set a bundle down in: bay centres on the top slab, every point within BAY_CLEAR
	# of the centre inside the outline and clear of the column grid, the core's jump-form and the open frame's middle beam
	var bays := []
	var bxs := (w - 1.2) / nx; var bzs := (d - 1.2) / nz
	if minf(bxs, bzs) >= 2.0 * BAY_CLEAR + 0.8:
		var jf := (cw + 1.4) * 0.5 + BAY_CLEAR
		for ix in nx:
			for iz in nz:
				var p := Vector2(-(w - 1.2) * 0.5 + bxs * (ix + 0.5), -(d - 1.2) * 0.5 + bzs * (iz + 0.5))
				if (absf(p.x) < jf and absf(p.y) < jf) or absf(p.y) < BAY_CLEAR + 0.45: continue
				var inside := true
				for q in 8: inside = inside and Geometry2D.is_point_in_polygon(p + Vector2(BAY_CLEAR + 0.4, 0).rotated(q * PI / 4.0), ring)
				if inside: bays.append(Vector2(T.x + p.x, T.z + p.y))
	for p in cols:
		if absf(p.x) < cw * 0.5 + 0.5 and absf(p.y) < cw * 0.5 + 0.5: continue
		R.box(T + Vector3(p.x, frame_h * 0.5, p.y), Vector3(col_t, frame_h, col_t), col_c, "steel" if steel else "concrete", true)
	# the slabs (the kit's own outline prism, 0.3 m), the open frame above them (edge beams round the outline)
	var slab_box := Vector3(w, 0.3, d)
	var slab_hull := PackedVector3Array()
	for q in BK.ring(w, d, ch, rad):
		slab_hull.append(Vector3(q.x, 0.0, q.y)); slab_hull.append(Vector3(q.x, 0.3, q.y))
	for fl in range(1, slabs + 1):
		var y := fl * FH
		R.put("cs_slab_" + fp, "concrete", Transform3D(Basis.from_scale(Vector3(w / float(f[0]), 0.3, d / float(f[1]))), T + Vector3(0, y - 0.3, 0)), CONCRETE, true, -1.0)
		if rad > 0.01 or ch > 0.01: R.shapes.append([T + Vector3(0, y - 0.3, 0), Vector3.ZERO, Basis(), slab_hull])   # (holes H2: the corners)
		else: R.shapes.append([T + Vector3(0, y - 0.15, 0), slab_box, Basis()])
	for fl in range(slabs + 1, floors + 1):
		var y := fl * FH - 0.35
		for i in ring.size():
			var a: Vector2 = ring[i]; var b: Vector2 = ring[(i + 1) % ring.size()]
			if a.distance_to(b) < 0.2: continue
			# (river-1112: CS8 ≤ 160 shapes a site — a ROUND outline's 1–3 open floors were ~24 facet colliders each, up to 185 a
			#  site once the freed south land got 29 lots) a rounded corner's short facets stay decor, like the climbing screens'
			R.beam(T + Vector3(a.x, y, a.y), T + Vector3(b.x, y, b.y), 0.45, RUST if steel else STEEL, "steel", a.distance_to(b) >= 3.0)
		R.beam(T + Vector3(-(w - 1.2) * 0.5, y, 0), T + Vector3((w - 1.2) * 0.5, y, 0), 0.4, RUST if steel else STEEL, "steel", true)
	# the core + its jump-form (a darker deck 3 m tall on top) + the climbing screens round the top 2 slab floors
	R.box(T + Vector3(0, core_top * 0.5, 0), Vector3(cw, core_top, cw), CORE_COL, "concrete", true)
	R.box(T + Vector3(0, core_top + 1.5, 0), Vector3(cw + 1.4, 3.0, cw + 1.4), Color(0.25, 0.27, 0.3, 0.0), "steel", true)
	var scr_col: Color = [SAFETY_Y, Color(0.9, 0.9, 0.88, 0.0), ORANGE][rng.randi_range(0, 2)]       # climbing screens: safety colours
	var outer := BK.ring(w + 0.8, d + 0.8, ch + 0.2 if ch > 0.0 else 0.0, rad + 0.4 if rad > 0.0 else 0.0)
	var s0 := maxi(1, slabs - 2)
	var sy0 := s0 * FH; var sy1 := slabs * FH + 1.5
	for i in outer.size():
		var a: Vector2 = outer[i]; var b: Vector2 = outer[(i + 1) % outer.size()]
		var L := a.distance_to(b)
		if L < 0.2: continue
		var m := (a + b) * 0.5; var u := (b - a) / L
		R.box(T + Vector3(m.x, (sy0 + sy1) * 0.5, m.y), Vector3(L, sy1 - sy0, 0.12), scr_col, "concrete", L >= 3.0, Basis(Vector3.UP, atan2(-u.y, u.x)), true, VIS_MID)   # (solid: holes H2/H4; a rounded corner's short facets stay decor)
	# glass on the finished lower floors, 1–2 faces (square / rect outlines only — the kit's curtain wall comes later)
	var glass_to := int(s0 * rng.randf_range(0.0, 0.6))
	if glass_to >= 2 and rad <= 0.01 and ch <= 0.01:
		var faces := [[Vector3(0, 0, d * 0.5 + 0.15), Vector3(w, 0, 0.3)], [Vector3(-w * 0.5 - 0.15, 0, 0), Vector3(0.3, 0, d)],
			[Vector3(0, 0, -d * 0.5 - 0.15), Vector3(w, 0, 0.3)], [Vector3(w * 0.5 + 0.15, 0, 0), Vector3(0.3, 0, d)]]
		var f0 := rng.randi_range(0, 3)
		for q in rng.randi_range(1, 2):
			var fc: Array = faces[(f0 + q) % 4]
			var sz: Vector3 = fc[1]; sz.y = glass_to * FH
			R.box(T + fc[0] + Vector3(0, glass_to * FH * 0.5, 0), sz, GLASS, "facade", false)
	# the hoist (mast + cage) on the first face with 4.8 m of room to the lot's edge (0 −z, 1 +x, 2 +z, 3 −x)
	var htop := (slabs + 1) * FH
	var hface := -1
	var f0 := rng.randi_range(0, 3)
	for q in 4:
		var fc := (f0 + q) % 4
		var gap: float = [T.z - d * 0.5 - room.position.y, room.end.x - T.x - w * 0.5, room.end.y - T.z - d * 0.5, T.x - w * 0.5 - room.position.x][fc]
		if gap >= 4.8: hface = fc; break
	if hface >= 0:
		var out: Vector3 = [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT][hface]
		var along := Vector3(out.z, 0, -out.x)
		var hb := Basis(Vector3.UP, [PI * 0.5, 0.0, -PI * 0.5, PI][hface])    # the cage's long side (z) along the face
		var face_d: float = d * 0.5 if hface % 2 == 0 else w * 0.5
		var hp := T + out * (face_d + 1.6) + along * ((w if hface % 2 == 0 else d) * 0.2)
		R.box(hp + Vector3(0, htop * 0.5, 0), Vector3(1.2, htop, 1.2), SAFETY_Y, "steel", true, Basis(), false)
		var cage := rng.randi_range(0, slabs) * FH
		R.box(hp + out * 1.6 + Vector3(0, cage + 1.4, 0), Vector3(2.0, 2.6, 3.2), Color(0.85, 0.85, 0.82, 0.0), "steel", true, hb, false, VIS_MID)
	# scaffolding on the lowest 2–4 lifts of one face (the podium's finishing) — not the hoist's, and only with room for it
	var faces := []
	for fc in 4:
		var gap: float = [T.z - d * 0.5 - room.position.y, room.end.x - T.x - w * 0.5, room.end.y - T.z - d * 0.5, T.x - w * 0.5 - room.position.x][fc]
		if fc != hface and gap >= 0.35 + SCAF_W * 2.0 + 0.3: faces.append(fc)
	if not faces.is_empty():
		_scaffold_face(R, T, w, d, faces[rng.randi_range(0, faces.size() - 1)], rng.randi_range(2, 4))
	return [maxf(maxf(frame_h, core_top + 3.0), htop), core_top + 3.0, slabs * FH, bays]

## a low-rise frame (2–5 storeys) wrapped in scaffolding on every side → its top
static func _lowrise(R: Rec, rng: RandomNumberGenerator, T: Vector3, w: float, d: float, max_top: float, room := Rect2(-1e6, -1e6, 2e6, 2e6)) -> float:
	var fh := 3.6
	var n := clampi(rng.randi_range(2, 5), 1, maxi(1, int((max_top - 3.0) / fh)))
	var steel := rng.randf() < 0.5
	var col: Color = RUST if steel else CONCRETE
	var nx := maxi(1, int(round(w / 6.0))); var nz := maxi(1, int(round(d / 6.0)))
	for ix in nx + 1:
		for iz in nz + 1:
			var x := -w * 0.5 + w * ix / nx; var z := -d * 0.5 + d * iz / nz
			R.box(T + Vector3(x, n * fh * 0.5, z), Vector3(0.5, n * fh, 0.5), col, "steel" if steel else "concrete", true)
	for fl in range(1, n + 1):
		if fl < n or rng.randf() < 0.5:
			R.box(T + Vector3(0, fl * fh - 0.15, 0), Vector3(w, 0.3, d), CONCRETE, "concrete", true)
		else:
			for iz in nz + 1: R.box(T + Vector3(0, fl * fh - 0.3, -d * 0.5 + d * iz / nz), Vector3(w, 0.5, 0.35), col, "steel", true)
	var lifts := int(ceil(n * fh / SCAF_LIFT))
	for face in 4:
		var gap: float = [T.z - d * 0.5 - room.position.y, room.end.x - T.x - w * 0.5, room.end.y - T.z - d * 0.5, T.x - w * 0.5 - room.position.x][face]
		if gap >= 0.35 + SCAF_W * 2.0 + 0.3: _scaffold_face(R, T, w, d, face, lifts)
	return n * fh + 1.0

## system scaffold on one face of a w × d footprint (0 −z, 1 +x, 2 +z, 3 −x): two rows of standards every bay, ledgers +
## transoms every lift, a deck of boards on each lift (ONE collider per lift — walkable), toe boards, a brace every 4th bay
static func _scaffold_face(R: Rec, T: Vector3, w: float, d: float, face: int, lifts: int) -> void:
	var L := w if face % 2 == 0 else d
	var nb := maxi(1, int(round(L / SCAF_BAY)))
	var u := Vector3.RIGHT if face % 2 == 0 else Vector3.BACK
	var out: Vector3 = [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT][face]
	var off := (d if face % 2 == 0 else w) * 0.5 + 0.35
	var H := lifts * SCAF_LIFT + 1.0
	var tube := Color(0.62, 0.64, 0.66)
	for row in 2:
		var o: Vector3 = out * (off + row * SCAF_W)
		for i in nb + 1:
			var p: Vector3 = T + o + u * (-L * 0.5 + L * i / nb)
			R.pole(p, p + Vector3(0, H, 0), TUBE_R, tube)
		for lv in range(1, lifts + 1):
			var y := lv * SCAF_LIFT
			R.pole(T + o + u * (-L * 0.5) + Vector3(0, y, 0), T + o + u * (L * 0.5) + Vector3(0, y, 0), TUBE_R, tube)
			R.pole(T + o + u * (-L * 0.5) + Vector3(0, y + 1.0, 0), T + o + u * (L * 0.5) + Vector3(0, y + 1.0, 0), TUBE_R, tube)   # guard rail
	for lv in range(1, lifts + 1):
		var y := lv * SCAF_LIFT
		var c: Vector3 = T + out * (off + SCAF_W * 0.5) + Vector3(0, y - 0.03, 0)
		var size: Vector3 = (u * L + out.abs() * SCAF_W) + Vector3(0, 0.05, 0)
		R.box(c, size, WOOD, "concrete", true, Basis(), false, VIS_DETAIL)
		R.box(c + out * (SCAF_W * 0.5) + Vector3(0, 0.12, 0), u * L + out.abs() * 0.03 + Vector3(0, 0.15, 0), WOOD, "concrete", false, Basis(), false, VIS_DETAIL)
		for i in nb + 1:
			var p := T + u * (-L * 0.5 + L * i / nb) + Vector3(0, y, 0)
			R.pole(p + out * off, p + out * (off + SCAF_W), TUBE_R, tube)
	for i in range(0, nb, 4):
		var a: Vector3 = T + out * (off + SCAF_W) + u * (-L * 0.5 + L * i / nb)
		var b: Vector3 = T + out * (off + SCAF_W) + u * (-L * 0.5 + L * mini(i + 2, nb) / nb) + Vector3(0, minf(H, 2.0 * SCAF_LIFT * 2.0), 0)
		R.pole(a, b, TUBE_R, tube)

# ---------------------------------------------------------------- cranes
## the longest jib (JIB_MIN…JIB_MAX) whose sweep — heading ± `half` (rad; PI = a full circle) at radius L, and the counter
## reach `back` behind — stays inside `lot`; 0 if not even JIB_MIN fits
static func _fit_jib(lot: Rect2, mast: Vector2, heading: float, half: float, back: float, want: float, y0 := 0.0, y1 := 0.0, obs := []) -> float:
	var L := minf(want, JIB_MAX)
	while L >= JIB_MIN:
		if _sweep_inside(lot, mast, heading, half, L, back) and _sweep_clear(mast, heading, half, L, back, y0, y1, obs): return L
		L -= 1.0
	return 0.0

static func _sweep_inside(lot: Rect2, mast: Vector2, heading: float, half: float, L: float, back: float) -> bool:
	var n := 24
	for i in n + 1:
		var a := heading - half + 2.0 * half * i / n
		var dir := Vector2(cos(a), -sin(a))                  # yaw a: local +X → (cos a, −sin a) in x/z (Basis(UP, a) * RIGHT)
		for r in [L, -back]:
			var p: Vector2 = mast + dir * float(r)
			if not lot.has_point(p) or p.x > lot.end.x or p.y > lot.end.y: return false
	return true

## the sweep (every 2 m along the jib + counter-jib, every ~3° across) touches no obstacle AABB between heights y0 … y1
static func _sweep_clear(mast: Vector2, heading: float, half: float, L: float, back: float, y0: float, y1: float, obs: Array) -> bool:
	if obs.is_empty(): return true
	var near := []
	var reach := Rect2(mast - Vector2(L, L), Vector2(L, L) * 2.0).grow(2.0)
	for o in obs:
		var b: AABB = o
		if b.end.y < y0 or b.position.y > y1: continue
		if Rect2(b.position.x, b.position.z, b.size.x, b.size.z).intersects(reach): near.append(Rect2(b.position.x, b.position.z, b.size.x, b.size.z).grow(1.5))
	if near.is_empty(): return true
	var n := maxi(1, int(ceil(2.0 * half / 0.05)))
	for i in n + 1:
		var a := heading - half + 2.0 * half * i / n
		var dir := Vector2(cos(a), -sin(a))
		var r := -back
		while r <= L:
			var p := mast + dir * r
			for q in near: if (q as Rect2).has_point(p): return false
			r += 2.0
	return true

static func _cranes(R: Rec, rng: RandomNumberGenerator, lot: Rect2, foot: Rect2, top: float, ceiling: float, n: int, reactive: bool, info: Dictionary, oversail := 0.6, obs := []) -> void:
	var inl := lot.grow(-0.6)
	var placed: Array = []       # [{m: Vector2, L, back, hook_y, half, heading}]
	var first: int = info.cranes.size()                   # (DK-128) a moving roof crane already stands here ⇒ it is "crane 0"
	for c in info.cranes: placed.append({"m": Vector2(c.mast.x, c.mast.z), "L": c.jib, "back": c.back, "hook_y": c.top, "half": c.half, "heading": c.heading})
	for i in range(first, first + n):
		# up to 8 tries: the mast INSIDE the core (an internal climbing crane — first crane only) or 4.5–6 m off a face; the jib
		# toward the lot's centre, then round the compass in 45° steps until a sweep fits (inside lot + OVERSAIL, clear of every
		# collider in its height band)
		var deck: float = float(info.towers[0].get("core_deck", -1.0)) if not info.towers.is_empty() else -1.0
		var found := false
		var m := Vector2.ZERO; var internal := false; var heading := 0.0; var hook_y := 0.0
		var is_r := false; var half := 0.0; var back := 0.0; var L := 0.0
		for attempt in 8:
			internal = i == 0 and deck > 0.0 and attempt < 3 and rng.randf() < 0.7
			var side := rng.randi_range(0, 3)
			var gap := rng.randf_range(4.5, 6.0)
			m = foot.get_center()
			if not internal:
				match side:
					0: m = Vector2(rng.randf_range(foot.position.x, foot.end.x), foot.position.y - gap)
					1: m = Vector2(foot.end.x + gap, rng.randf_range(foot.position.y, foot.end.y))
					2: m = Vector2(rng.randf_range(foot.position.x, foot.end.x), foot.end.y + gap)
					3: m = Vector2(foot.position.x - gap, rng.randf_range(foot.position.y, foot.end.y))
				if not inl.grow(-2.0).has_point(m): continue
			var clash := false
			for q in placed: if (q.m as Vector2).distance_to(m) < float(q.L) + 3.0: clash = true    # never a mast under a lower jib
			if clash: continue
			hook_y = top + CRANE_CLEAR + rng.randf_range(0.0, 6.0)
			for q in placed:                                     # staggered over any sweep it could overlap
				if (q.m as Vector2).distance_to(m) < float(q.L) + JIB_MAX + 2.0 and absf(float(q.hook_y) - hook_y) < CRANE_STAGGER:
					hook_y = float(q.hook_y) + CRANE_STAGGER
			if hook_y + 12.0 > ceiling: continue
			var air := lot.grow(oversail - 0.6)
			var hy0 := hook_y - 1.5; var hy1 := hook_y + 12.0  # the jib + counterweights + A-frame band
			var to_c := lot.get_center() - m
			var h0 := atan2(-to_c.y, to_c.x) + rng.randf_range(-0.4, 0.4) if to_c.length() > 1.0 else rng.randf() * TAU
			var want := rng.randf_range(40.0, JIB_MAX)
			for hk in 8:
				heading = h0 + [0.0, 0.785, -0.785, 1.571, -1.571, 2.356, -2.356, 3.1416][hk]
				is_r = reactive and i == 0 and want > 46.0          # ≈ 30 % of first cranes are static copies (the rest REACTIVE)
				half = SLEW_LIMIT if is_r else 0.0
				back = COUNTER_REACTIVE
				L = 0.0
				if is_r: L = _fit_jib(air, m, heading, half, back, want, hy0, hy1, obs)
				if L <= 0.0:                                     # the reactive copy doesn't fit (or this one is static)
					is_r = false; half = 0.0
					L = _fit_jib(air, m, heading, 0.0, 12.0, want, hy0, hy1, obs)
					back = clampf(L * 0.3, 10.0, 18.0)
					if L > 0.0: L = _fit_jib(air, m, heading, 0.0, back, L, hy0, hy1, obs)
				if L > 0.0: break
			if L > 0.0: found = true; break
		if not found: continue
		var apex := hook_y + (9.5 if is_r else 12.0)
		if apex > ceiling: continue
		var col: Color = CRANE_COL[rng.randi_range(0, CRANE_COL.size() - 1)]
		var base := Vector3(m.x, deck if internal else 0.0, m.y)
		_mast(R, base, hook_y - base.y, 2.0 if L < 45.0 else 2.4, col, not internal)
		if is_r:
			R.reactive.append({"top": Vector3(m.x, hook_y, m.y), "heading": heading, "jib": L, "col": Color(col.r, col.g, col.b)})
		else:
			# (river-1112) the jib sits ON the mast top, hook_y (absolute) — it was base + hook_y: an INTERNAL crane (mast on the
			# core's deck) floated its jib `deck` m over its own mast (Site12: jib at 127 m over a mast ending at 69 m; apex/ceiling
			# checks used hook_y, so the jib also broke the ceiling — CB16b hit it in a flying-car tube)
			_static_jib(R, rng, Vector3(m.x, hook_y, m.y), heading, L, back, col, hook_y, lot)
		placed.append({"m": m, "L": L, "back": back, "hook_y": hook_y, "half": half, "heading": heading})
		info.cranes.append({"mast": base, "internal": internal, "top": hook_y, "apex": apex, "jib": L, "back": back, "heading": heading, "reactive": is_r, "half": half})

## (DK-128) one MOVING roof crane on a tower site: the mast climbs out of the core's deck (an internal climbing crane), the
## operator loop picks up at A (a yard spot ≥ 6 m off the building, inside the lot) and sets down at B (a top-slab bay); the jib
## is the reach + 2.5 m (≤ MOVING_JIB_MAX), it slews 70°–200° RIGHT, its whole sweep (jib + counter-jib, A → B) stays inside the
## lot + oversail and clear of every obstacle in its height band; the hook parks with the load's bottom ≥ 3 m over the top.
## Fits nothing ⇒ no crane (the site keeps its usual ones). Appends to R.movers + info.cranes (moving: true, pick, drop).
static func _moving_crane(R: Rec, rng: RandomNumberGenerator, lot: Rect2, foot: Rect2, top: float, ceiling: float, info: Dictionary, oversail := 0.6, obs := []) -> void:
	var tw: Dictionary = info.towers[0]
	var deck: float = tw.core_deck; var bays: Array = tw.bays
	if deck <= 0.0 or bays.is_empty(): return
	var m := foot.get_center()
	var ring_y := top + CRANE_CLEAR + 3.0
	var apex := ring_y + 9.85                                     # the cat head (9.5) + its light
	if apex > ceiling: return
	var hook_hi := ring_y - 4.5
	var air := lot.grow(oversail - 0.6)
	var yard := lot.grow(-3.0)
	var picks := []
	for k in 24:                                                   # yard spots round the building, 6–10 m off its outline
		var a := TAU * k / 24.0 + rng.randf_range(-0.1, 0.1)
		var dir := Vector2(cos(a), -sin(a))
		var tmax := 1e9                                            # leave the footprint along dir…
		if absf(dir.x) > 1e-4: tmax = minf(tmax, foot.size.x * 0.5 / absf(dir.x))
		if absf(dir.y) > 1e-4: tmax = minf(tmax, foot.size.y * 0.5 / absf(dir.y))
		var p := m + dir * (tmax + rng.randf_range(6.0, 10.0))
		if yard.grow(-PICK_CLEAR + 3.0).has_point(p) and not foot.grow(6.0).has_point(p): picks.append(p)
	var best := {}
	for p: Vector2 in picks:
		for b: Vector2 in bays:
			var ta := atan2(-(p.y - m.y), p.x - m.x); var tb := atan2(-(b.y - m.y), b.x - m.x)
			var turn := fposmod(ta - tb, TAU)
			if turn < deg_to_rad(70.0) or turn > deg_to_rad(200.0): continue
			var ra := m.distance_to(p); var rb := m.distance_to(b)
			if rb < 4.0: continue
			var L := ceilf(maxf(ra, rb) + 2.5)
			if L > MOVING_JIB_MAX: continue
			var back := clampf(L * 0.35, 10.0, 16.0)
			var mid := ta - turn * 0.5; var half := turn * 0.5 + 0.06
			if not _sweep_inside(air, m, mid, half, L, back): continue
			if not _sweep_clear(m, mid, half, L, back, ring_y - 3.5, apex, obs): continue
			var score := L + rng.randf() * 4.0                    # the shortest reach, a little variety
			if best.is_empty() or score < float(best.score): best = {"p": p, "b": b, "ta": ta, "turn": turn, "ra": ra, "rb": rb, "L": L, "back": back, "mid": mid, "half": half, "score": score}
	if best.is_empty(): return
	var col: Color = CRANE_COL[rng.randi_range(0, CRANE_COL.size() - 1)]
	var base := Vector3(m.x, deck, m.y)
	_mast(R, base, ring_y - deck, 2.0, col, false)
	R.movers.append({"ring": Vector3(m.x, ring_y, m.y), "theta_a": best.ta, "turn": best.turn, "r_a": best.ra, "r_b": best.rb,
		"ground_a": 0.0, "ground_b": float(tw.slab_y), "hook_hi": hook_hi, "jib": best.L, "counter": best.back, "load_len": MOVING_LOAD,
		"col": Color(col.r, col.g, col.b)})
	R.box(Vector3(best.p.x, 0.06, best.p.y), Vector3(8.0, 0.1, 8.0), Color(0.42, 0.42, 0.4, 0.0), "concrete", false, Basis(), false, VIS_DETAIL)   # the laydown pad
	info.cranes.append({"mast": base, "internal": true, "top": ring_y, "apex": apex, "jib": best.L, "back": best.back, "heading": best.mid,
		"reactive": false, "half": best.half, "moving": true, "pick": best.p, "drop": best.b, "hook_hi": hook_hi})

## a tower-crane mast: 4 chords (the members of city_big.gd _mast: 0.22 m chords, 0.12 m braces every 3 m) + ONE box collider + a
## concrete footing
static func _mast(R: Rec, base: Vector3, h: float, w: float, col: Color, footing := true) -> void:
	var hw := w * 0.5
	for cx in [-hw, hw]:
		for cz in [-hw, hw]: R.box(base + Vector3(cx, h * 0.5, cz), Vector3(0.22, h, 0.22), col, "steel", false, Basis(), false, -1.0)
	var y := 0.0; var i := 0
	while y < h - 0.1:
		var y1 := minf(y + 3.0, h)
		for f in 4:
			var a := Vector3(-hw, 0, -hw).rotated(Vector3.UP, f * PI * 0.5); var b := Vector3(hw, 0, -hw).rotated(Vector3.UP, f * PI * 0.5)
			R.beam(base + a + Vector3(0, y if i % 2 == 0 else y1, 0), base + b + Vector3(0, y1 if i % 2 == 0 else y, 0), 0.12, col, "steel", false, false, VIS_MID)
		y = y1; i += 1
	R.shapes.append([base + Vector3(0, h * 0.5, 0), Vector3(w, h, w), Basis()])
	if footing: R.box(base + Vector3(0, 0.6, 0), Vector3(w + 3.0, 1.2, w + 3.0), CONCRETE, "concrete", true)

## a STATIC flat-top / hammerhead jib on a mast top: slewing unit + cab, a triangular lattice jib (L) + counter-jib (back) with
## counterweight blocks, (hammerhead) an A-frame + pendant ties, a trolley + hook block on its line, a red aviation light at
## the tip + apex. ONE collider along the jib, one on the counter-jib.
static func _static_jib(R: Rec, rng: RandomNumberGenerator, top: Vector3, heading: float, L: float, back: float, col: Color, hook_y: float, lot := Rect2(-1e6, -1e6, 2e6, 2e6)) -> void:
	var b := Basis(Vector3.UP, heading)
	var P := func(x: float, y: float, z: float) -> Vector3: return top + b * Vector3(x, y, z)
	R.box(P.call(0, 0.6, 0), Vector3(3.0, 1.2, 3.0), Color(0.3, 0.3, 0.3, 0.0), "steel", true, b, false, -1.0)
	R.box(P.call(1.8, 0.2, 1.9), Vector3(2.3, 2.3, 2.2), Color(0.9, 0.9, 0.88, 0.0), "steel", true, b, false, VIS_MID)
	var y0 := 1.2
	var hh := 1.8; var hw := 0.9
	# jib chords (bottom pair + top) + panels
	for ch in [Vector3(0, 0, -hw), Vector3(0, 0, hw), Vector3(0, hh, 0)]:
		R.beam(P.call(1.5 + ch.x, y0 + ch.y, ch.z), P.call(L + ch.x, y0 + ch.y, ch.z), 0.2, col, "steel", false, false, -1.0)
	var x := 1.5; var k := 0
	while x < L - 0.01:
		var xn := minf(x + 2.5, L)
		R.beam(P.call(x, y0, -hw), P.call(x, y0, hw), 0.12, col, "steel", false, false, VIS_MID)
		var a0: Vector3 = P.call(x, y0, -hw) if k % 2 == 0 else P.call(x, y0 + hh, 0)
		var a1: Vector3 = P.call(xn, y0 + hh, 0) if k % 2 == 0 else P.call(xn, y0, -hw)
		R.beam(a0, a1, 0.1, col, "steel", false, false, VIS_MID)
		var c0: Vector3 = P.call(x, y0, hw) if k % 2 == 0 else P.call(x, y0 + hh, 0)
		var c1: Vector3 = P.call(xn, y0 + hh, 0) if k % 2 == 0 else P.call(xn, y0, hw)
		R.beam(c0, c1, 0.1, col, "steel", false, false, VIS_MID)
		x = xn; k += 1
	R.shapes.append([P.call((L + 1.5) * 0.5, y0 + hh * 0.5, 0), Vector3(L - 1.5, hh + 0.4, hw * 2.0 + 0.2), b])
	# the counter-jib: a flat walkway frame + counterweight slabs at its end
	for z in [-1.0, 1.0]:
		R.beam(P.call(-1.5, y0, z), P.call(-back, y0, z), 0.25, col, "steel", false, false, -1.0)
	R.box(P.call(-back * 0.55, y0 + 0.05, 0), Vector3(back - 2.0, 0.1, 2.0), DARK, "steel", false, b, false, VIS_MID)
	for i in rng.randi_range(3, 5):
		R.box(P.call(-back + 1.2 + i * 0.75, y0 - 1.0, 0), Vector3(0.6, 2.8, 2.6), Color(0.55, 0.55, 0.53, 0.0), "concrete", false, b, false, -1.0)
	R.shapes.append([P.call(-(back + 1.5) * 0.5, y0, 0), Vector3(back - 1.5, 1.2, 2.6), b])
	R.shapes.append([P.call(-back + 2.5, y0 - 1.0, 0), Vector3(4.6, 2.8, 2.6), b])
	# hammerhead: an A-frame + ties to both ends
	if rng.randf() < 0.45:
		var apex: Vector3 = P.call(0, y0 + 9.0, 0)
		for z in [-0.9, 0.9]: R.beam(P.call(0, y0, z), apex, 0.3, col, "steel", false, false, -1.0)
		R.beam(apex, P.call(L * 0.7, y0 + hh, 0), 0.06, DARK, "steel", false, false, VIS_MID)
		R.beam(apex, P.call(-back + 0.5, y0, 0), 0.06, DARK, "steel", false, false, VIS_MID)
		R.box(apex + Vector3(0, 0.3, 0), Vector3(0.35, 0.35, 0.35), Color(1.0, 0.1, 0.05), "neon", false, Basis(), false, -1.0)
	# trolley + hook block + its line down
	var tx := rng.randf_range(L * 0.3, L * 0.95)
	for t in 12:                                     # the hook hangs over the site (the trolley parked inside the lot)
		if lot.grow(-1.0).has_point(Vector2((P.call(tx, 0, 0) as Vector3).x, (P.call(tx, 0, 0) as Vector3).z)): break
		tx = L * (0.95 - 0.06 * (t + 1))
	if not lot.grow(-1.0).has_point(Vector2((P.call(tx, 0, 0) as Vector3).x, (P.call(tx, 0, 0) as Vector3).z)): tx = 2.5
	var hook_drop := rng.randf_range(3.0, CRANE_CLEAR - 2.0)       # the hook hangs clear above the structure (the jib is CRANE_CLEAR over it)
	R.box(P.call(tx, y0 - 0.3, 0), Vector3(1.6, 0.6, 1.8), DARK, "steel", false, b, false, VIS_MID)
	R.pole(P.call(tx, y0 - 0.6, 0), P.call(tx, y0 - hook_drop, 0), 0.03, DARK, "steel", VIS_MID)
	R.box(P.call(tx, y0 - hook_drop - 0.6, 0), Vector3(0.7, 1.2, 0.5), SAFETY_Y, "steel", true, b, false, VIS_DETAIL)   # (holes H4: yellow ⇒ solid)
	R.box(P.call(L - 0.3, y0 + hh + 0.3, 0), Vector3(0.35, 0.35, 0.35), Color(1.0, 0.1, 0.05), "neon", false, Basis(), false, -1.0)

# ---------------------------------------------------------------- the yard
## free spots for yard things: rectangles inside `lot` (0.8 m off the fence) clear of the building + the cranes' footings +
## what's already placed. Tries a few random spots; "" if none.
static func _spot(rng: RandomNumberGenerator, lot: Rect2, taken: Array, size: Vector2, near := Rect2()) -> Vector2:
	var area := lot.grow(-1.2)
	if near.size != Vector2.ZERO: area = near.intersection(area)
	if area.size.x < size.x or area.size.y < size.y: return Vector2(INF, INF)
	for tries in 24:
		var c := Vector2(rng.randf_range(area.position.x + size.x * 0.5, area.end.x - size.x * 0.5), rng.randf_range(area.position.y + size.y * 0.5, area.end.y - size.y * 0.5))
		var r := Rect2(c - size * 0.5, size)
		var ok := true
		for t in taken: if (t as Rect2).intersects(r.grow(0.6)): ok = false; break
		if ok:
			taken.append(r)
			return c
	return Vector2(INF, INF)

static func _yard(R: Rec, rng: RandomNumberGenerator, lot: Rect2, gate: int, foot: Rect2, ceiling: float, info: Dictionary) -> void:
	var taken: Array = [foot.grow(2.6)]
	for c in info.cranes: taken.append(Rect2(Vector2(c.mast.x, c.mast.z) - Vector2(3.0, 3.0), Vector2(6.0, 6.0)))
	for c in info.cranes: if c.has("pick"): taken.append(Rect2(c.pick - Vector2(PICK_CLEAR, PICK_CLEAR), Vector2(PICK_CLEAR, PICK_CLEAR) * 2.0))   # (DK-128) the hook's yard spot
	var sides := _sides(lot)
	var gm: Vector2 = (sides[gate][0] + sides[gate][1]) * 0.5
	var inward := lot.get_center() - gm; inward = Vector2(inward.x if gate % 2 == 1 else 0.0, inward.y if gate % 2 == 0 else 0.0).normalized()
	taken.append(Rect2(gm + inward * 6.0 - Vector2(5.0, 5.0), Vector2(10.0, 10.0)))      # the gate's drive-in kept clear
	# the site office: 1–3 containers, the 2nd stacked on the 1st, an outside stair
	var along := gate % 2 == 0                                                            # containers run along the gate's side
	var csz := Vector2(CONTAINER.x, CONTAINER.z) if along else Vector2(CONTAINER.z, CONTAINER.x)
	var nc := rng.randi_range(1, 3)
	var stair := (Vector2(6.0, 0) if along else Vector2(0, 6.0))                     # the outside stair at the end (both ends reserved)
	var off := _spot(rng, lot, taken, csz + stair + (Vector2(0, 0) if nc < 3 else (Vector2(CONTAINER.x + 0.4, 0) if along else Vector2(0, CONTAINER.x + 0.4))), Rect2(gm + inward * 3.0 - Vector2(22, 22), Vector2(44, 44)))
	if off.x != INF:
		var rot := Basis() if along else Basis(Vector3.UP, PI * 0.5)
		var oc: Color = [Color(0.25, 0.4, 0.6, 0.0), Color(0.85, 0.85, 0.8, 0.0), Color(0.75, 0.55, 0.15, 0.0), Color(0.3, 0.45, 0.3, 0.0)][rng.randi_range(0, 3)]
		var shift := (Vector2(CONTAINER.x + 0.4, 0) if along else Vector2(0, CONTAINER.x + 0.4)) * (0.5 if nc == 3 else 0.0)
		var p0 := off - shift
		R.box(Vector3(p0.x, CONTAINER.y * 0.5, p0.y), CONTAINER, oc, "steel", true, rot, true, VIS_MID)
		if nc >= 2:
			R.box(Vector3(p0.x, CONTAINER.y * 1.5 + 0.02, p0.y), CONTAINER, Color(0.85, 0.85, 0.8, 0.0) if oc.r < 0.8 else Color(0.25, 0.4, 0.6, 0.0), "steel", true, rot, true, VIS_MID)
			var sd := rot * Vector3(CONTAINER.x * 0.5 + 0.7, 0, 0)
			R.beam(Vector3(p0.x, 0.5, p0.y) + sd + rot * Vector3(1.6, 0, 0), Vector3(p0.x, CONTAINER.y, p0.y) + sd + rot * Vector3(0, 0, 0), 0.9, DARK, "steel", false, false, VIS_DETAIL)
		if nc == 3:
			var p1 := off + shift
			R.box(Vector3(p1.x, CONTAINER.y * 0.5, p1.y), CONTAINER, oc, "steel", true, rot, true, VIS_MID)
		var wins := [Vector3(p0.x, CONTAINER.y * 0.6, p0.y)]                             # windows (dark glass strips), one per box
		if nc >= 2: wins.append(Vector3(p0.x, CONTAINER.y * 1.6 + 0.02, p0.y))
		if nc == 3: wins.append(Vector3(off.x + shift.x, CONTAINER.y * 0.6, off.y + shift.y))
		for wp in wins:
			R.box(wp + rot * Vector3(0, 0, CONTAINER.z * 0.5 + 0.01), Vector3(CONTAINER.x * 0.6, 0.8, 0.03), Color(0.15, 0.2, 0.25, 0.0), "glass", false, rot, false, VIS_DETAIL)
	# portable toilets
	var pt := _spot(rng, lot, taken, Vector2(3.8, 1.4))
	if pt.x != INF:
		var tc: Color = [Color(0.2, 0.4, 0.75, 0.0), Color(0.25, 0.55, 0.3, 0.0), Color(0.9, 0.55, 0.15, 0.0)][rng.randi_range(0, 2)]
		var nt := rng.randi_range(2, 3)
		for i in nt:
			R.box(Vector3(pt.x - 1.25 + i * 1.25, 1.15, pt.y), Vector3(1.1, 2.3, 1.1), tc, "concrete", false, Basis(), false, VIS_DETAIL)
		R.shapes.append([Vector3(pt.x - 1.25 + (nt - 1) * 0.625, 1.15, pt.y), Vector3(nt * 1.25, 2.3, 1.1), Basis()])
	# a skip (open-top bin)
	var sk := _spot(rng, lot, taken, Vector2(4.2, 2.0))
	if sk.x != INF:
		var kc: Color = [SAFETY_Y, Color(0.2, 0.35, 0.6, 0.0), Color(0.7, 0.15, 0.1, 0.0)][rng.randi_range(0, 2)]
		R.box(Vector3(sk.x, 0.1, sk.y), Vector3(3.6, 0.2, 1.8), kc, "steel", false, Basis(), false, VIS_DETAIL)
		for e in [[Vector3(0, 0.75, -0.9), Vector3(4.0, 1.5, 0.08)], [Vector3(0, 0.75, 0.9), Vector3(4.0, 1.5, 0.08)], [Vector3(-2.0, 0.75, 0), Vector3(0.08, 1.5, 1.8)], [Vector3(2.0, 0.75, 0), Vector3(0.08, 1.5, 1.8)]]:
			R.box(Vector3(sk.x, 0, sk.y) + e[0], e[1], kc, "steel", false, Basis(), false, VIS_DETAIL)
		R.shapes.append([Vector3(sk.x, 0.75, sk.y), Vector3(4.0, 1.5, 1.9), Basis()])
		R.box(Vector3(sk.x, 1.1, sk.y), Vector3(3.4, 0.6, 1.5), Color(0.4, 0.36, 0.3, 0.0), "concrete", false, Basis(), false, VIS_DETAIL)     # rubble
	# material stacks: rebar (12 m bars, 2–4 bundles on timber bearers), pipes, formwork panels, pallets of blocks
	for s in rng.randi_range(3, 6):
		var kind := rng.randi_range(0, 3)
		match kind:
			0:
				var sp := _spot(rng, lot, taken, Vector2(12.4, 2.4))
				if sp.x == INF: continue
				for bb in [-4.0, 0.0, 4.0]: R.box(Vector3(sp.x + bb, 0.08, sp.y), Vector3(0.15, 0.15, 2.2), WOOD, "concrete", false, Basis(), false, VIS_DETAIL)
				for i in rng.randi_range(2, 4):
					R.box(Vector3(sp.x, 0.3 + (i / 2) * 0.32, sp.y - 0.5 + (i % 2) * 1.0), Vector3(12.0, 0.3, 0.6), RUST, "steel", false, Basis(), false, VIS_DETAIL)
				R.shapes.append([Vector3(sp.x, 0.5, sp.y), Vector3(12.0, 1.0, 2.0), Basis()])
			1:
				var sp := _spot(rng, lot, taken, Vector2(6.4, 2.2))
				if sp.x == INF: continue
				var pc: Color = [Color(0.2, 0.25, 0.6), Color(0.15, 0.15, 0.15), Color(0.85, 0.85, 0.82), Color(0.9, 0.45, 0.1)][rng.randi_range(0, 3)]
				for row in 3:
					for i in 4 - row:
						var z := sp.y - 0.75 + i * 0.5 + row * 0.25
						R.pole(Vector3(sp.x - 3.0, 0.25 + row * 0.43, z), Vector3(sp.x + 3.0, 0.25 + row * 0.43, z), 0.25, pc, "steel", VIS_DETAIL)
				R.shapes.append([Vector3(sp.x, 0.6, sp.y), Vector3(6.0, 1.2, 2.0), Basis()])
			2:
				var sp := _spot(rng, lot, taken, Vector2(2.8, 1.6))
				if sp.x == INF: continue
				var fc: Color = [Color(0.85, 0.65, 0.2, 0.0), Color(0.75, 0.2, 0.15, 0.0), Color(0.3, 0.3, 0.32, 0.0)][rng.randi_range(0, 2)]
				var nh := rng.randi_range(6, 16)
				R.box(Vector3(sp.x, nh * 0.08 * 0.5 + 0.1, sp.y), Vector3(2.4, nh * 0.08, 1.2), fc, "concrete", true, Basis(), false, VIS_DETAIL)
			_:
				var sp := _spot(rng, lot, taken, Vector2(3.6, 2.6))
				if sp.x == INF: continue
				for i in rng.randi_range(2, 4):
					var c := Vector3(sp.x - 0.65 + (i % 2) * 1.3, 0, sp.y - 0.6 + (i / 2) * 1.2)
					R.box(c + Vector3(0, 0.07, 0), Vector3(1.2, 0.14, 1.0), WOOD, "concrete", false, Basis(), false, VIS_DETAIL)
					R.box(c + Vector3(0, 0.6, 0), Vector3(1.1, 0.9, 0.95), Color(0.62, 0.62, 0.6, 0.0), "concrete", false, Basis(), false, VIS_DETAIL)
				R.shapes.append([Vector3(sp.x, 0.5, sp.y), Vector3(2.6, 1.0, 2.4), Basis()])
	# a gravel / sand pile
	var gp := _spot(rng, lot, taken, Vector2(7.0, 7.0))
	if gp.x != INF:
		var r := rng.randf_range(2.2, 3.4)
		var hull := PackedVector3Array()
		for q in 10:
			var a := TAU * q / 10.0
			hull.append(Vector3(cos(a) * r, 0.0, sin(a) * r)); hull.append(Vector3(cos(a) * r * 0.75, r * 0.55 * 0.42, sin(a) * r * 0.75))
			hull.append(Vector3(cos(a) * r * 0.4, r * 0.55 * 0.82, sin(a) * r * 0.4))
		hull.append(Vector3(0, r * 0.55, 0))
		R.shapes.append([Vector3(gp.x, 0.0, gp.y), Vector3.ZERO, Basis(), hull])
		R.model("cs_pile", Vector3(gp.x, 0.0, gp.y), Vector3(r, r * 0.55, r), rng.randf() * TAU, [Color(0.72, 0.62, 0.45, 0.0), GRAVEL, Color(0.4, 0.33, 0.26, 0.0)][rng.randi_range(0, 2)], "concrete", false, VIS_MID)
	# an excavator (tracks, house, cab, boom + stick + bucket) — 60 %
	if rng.randf() < 0.6:
		var ex := _spot(rng, lot, taken, Vector2(9.0, 9.0))
		if ex.x != INF:
			var yaw := rng.randf() * TAU
			var b := Basis(Vector3.UP, yaw)
			var E := Vector3(ex.x, 0, ex.y)
			var ec: Color = [SAFETY_Y, Color(0.95, 0.55, 0.1, 0.0), Color(0.85, 0.15, 0.1, 0.0)][rng.randi_range(0, 2)]
			for z in [-1.3, 1.3]: R.box(E + b * Vector3(0, 0.45, z), Vector3(4.4, 0.9, 0.7), DARK, "steel", false, b, false, VIS_MID)
			var hb := Basis(Vector3.UP, yaw + rng.randf_range(-1.2, 1.2))
			R.box(E + Vector3(0, 1.35, 0), Vector3(3.2, 1.0, 2.6), ec, "steel", false, hb, false, VIS_MID)
			R.box(E + hb * Vector3(0.6, 2.35, -0.75), Vector3(1.4, 1.5, 1.0), ec, "steel", false, hb, false, VIS_MID)
			R.box(E + hb * Vector3(-1.6, 1.55, 0), Vector3(0.9, 1.3, 2.4), Color(0.25, 0.25, 0.25, 0.0), "steel", false, hb, false, VIS_MID)
			var s0 := E + hb * Vector3(1.2, 1.9, 0.3)
			var s1 := E + hb * Vector3(4.2, 4.0, 0.3)
			var s2 := E + hb * Vector3(5.8, 0.8, 0.3)
			R.beam(s0, s1, 0.5, ec, "steel", true, false, VIS_MID)        # (holes H4: the boom + stick are often yellow ⇒ solid)
			R.beam(s1, s2, 0.4, ec, "steel", true, false, VIS_MID)
			R.box(s2 + Vector3(0, -0.15, 0), Vector3(1.0, 0.7, 1.0), DARK, "steel", false, hb, false, VIS_DETAIL)
			R.shapes.append([E + Vector3(0, 1.55, 0), Vector3(4.4, 3.1, 3.4), b])
			# caution tape on posts round it (its swing radius) — the hazard area
			_tape_ring(R, rng, Rect2(ex - Vector2(4.5, 4.5), Vector2(9.0, 9.0)))
	# a mobile crane (telescopic boom) — 45 %, if its boom tip stays in the lot + under the ceiling
	if rng.randf() < 0.45 and not info.cranes.any(func(c): return c.get("moving", false)):   # (DK-128: never under a moving hook's path)
		var mc := _spot(rng, lot, taken, Vector2(13.0, 7.0))
		if mc.x != INF:
			var M := Vector3(mc.x, 0, mc.y)
			var to_f := foot.get_center() - mc
			var yaw := atan2(-to_f.y, to_f.x)
			var b := Basis(Vector3.UP, yaw)
			var ang := rng.randf_range(0.7, 1.15)
			var boom := rng.randf_range(18.0, 34.0)
			var piv := M + b * Vector3(-2.5, 3.4, 0)
			var tip := piv + b * Vector3(cos(ang) * boom, sin(ang) * boom, 0)
			if lot.grow(-1.0).has_point(Vector2(tip.x, tip.z)) and tip.y + 1.0 < ceiling:
				var mcol: Color = [SAFETY_Y, Color(0.85, 0.15, 0.1, 0.0), Color(0.93, 0.93, 0.9, 0.0)][rng.randi_range(0, 2)]
				R.box(M + Vector3(0, 1.2, 0), Vector3(12.0, 1.6, 2.6), mcol, "steel", true, b, false, VIS_MID)
				R.box(M + b * Vector3(5.2, 2.6, -0.6), Vector3(1.6, 1.4, 1.2), mcol, "steel", true, b, false, VIS_MID)
				for wx in [-4.0, -2.5, 2.5, 4.0]:
					for wz in [-1.15, 1.15]: R.box(M + b * Vector3(wx, 0.55, wz), Vector3(1.1, 1.1, 0.45), DARK, "steel", false, b, false, VIS_DETAIL)
				for ox in [-4.5, 3.8]:
					for oz in [-2.6, 2.6]: R.box(M + b * Vector3(ox, 0.35, oz), Vector3(0.5, 0.7, 0.5), DARK, "steel", false, b, false, VIS_DETAIL)   # outriggers
				R.box(M + b * Vector3(-2.5, 2.7, 0), Vector3(3.0, 1.2, 2.4), mcol, "steel", true, b, false, VIS_MID)
				var thick := [0.9, 0.72, 0.56]
				for s in 3:
					var a0 := piv + (tip - piv) * (s / 3.0) * 0.95
					R.beam(a0, piv + (tip - piv) * ((s + 1) / 3.0), thick[s], mcol, "steel", false, false, VIS_MID)
				R.pole(tip, Vector3(tip.x, 2.5, tip.z), 0.025, DARK, "steel", VIS_MID)
				R.box(Vector3(tip.x, 2.0, tip.z), Vector3(0.6, 1.0, 0.4), SAFETY_Y, "steel", true, Basis(), false, VIS_DETAIL)
				R.shapes.append([(piv + tip) * 0.5, Vector3(0.9, 0.9, boom), Basis.looking_at(tip - piv, Vector3.UP)])
				info["mobile_crane"] = {"at": M, "tip": tip}
	# the gate apron: a jersey run along one side of the drive-in + a water-barrier run on the other; cones + drums at the gate
	var gu: Vector2 = (sides[gate][1] - sides[gate][0]).normalized()
	var nb := rng.randi_range(2, 3)
	for sgn in [-1.0, 1.0]:
		var base: Vector2 = gm + gu * sgn * (GATE_W * 0.5 + 1.2) + inward * 1.5
		var water: bool = sgn > 0.0
		var seg := WATER_BAR.z if water else JERSEY.z
		var yaw := atan2(inward.x, inward.y)                     # sections run along `inward` (local +Z → inward)
		var b := Basis(Vector3.UP, yaw)
		for i in nb:
			var p: Vector2 = base + inward * (seg * 0.5 + i * (seg + 0.05))
			if water: R.model("cs_jersey", Vector3(p.x, 0, p.y), Vector3(WATER_BAR.x / JERSEY.x, WATER_BAR.y / JERSEY.y, WATER_BAR.z), yaw, ORANGE if i % 2 == 0 else Color(0.95, 0.95, 0.93, 0.0), "concrete", false, VIS_DETAIL)
			else: R.model("cs_jersey", Vector3(p.x, 0, p.y), Vector3(1, 1, JERSEY.z), yaw, Color(1, 1, 1, 0), "concrete", true, VIS_MID)
		var runc: Vector2 = base + inward * (nb * (seg + 0.05) * 0.5)
		R.shapes.append([Vector3(runc.x, (WATER_BAR.y if water else JERSEY.y) * 0.5, runc.y), Vector3(0.6, WATER_BAR.y if water else JERSEY.y, nb * (seg + 0.05)), b])
		taken.append(Rect2(base - Vector2(1.5, 1.5), Vector2(3, 3)).expand(base + inward * nb * (seg + 0.05)))
	# cones: a taper line each side of the gate, then scattered pairs/rows round the yard (4 heights)
	var cones := 0
	for sgn in [-1.0, 1.0]:
		for i in rng.randi_range(3, 6):
			var p: Vector2 = gm + gu * sgn * (GATE_W * 0.5 - 0.6 - i * 0.25) + inward * (0.8 + i * 1.6)
			_cone(R, rng, p, 2 + rng.randi_range(0, 1)); cones += 1
	for i in rng.randi_range(4, 9):
		var sp := _spot(rng, lot, taken, Vector2(2.0, 2.0))
		if sp.x == INF: continue
		var ty := rng.randi_range(0, 3)
		var n := rng.randi_range(1, 5)
		var dir := Vector2.from_angle(rng.randf() * TAU)
		for k in n:
			_cone(R, rng, sp + dir * (k * 1.1 - n * 0.5) * 0.3, ty); cones += 1
	# drums along the hoarding by the gate (outside the drive-in)
	for i in rng.randi_range(2, 5):
		var sp := _spot(rng, lot, taken, Vector2(1.0, 1.0), Rect2(gm - Vector2(14, 14), Vector2(28, 28)))
		if sp.x == INF: continue
		R.model("cs_drum", Vector3(sp.x, 0, sp.y), Vector3(DRUM.x, DRUM.y, DRUM.x), 0.0, Color(1, 1, 1, 0), "concrete", false, VIS_DETAIL)
	info["cones"] = cones
	# caution tape round a second hazard: a rectangle (an open trench / a stack) — 70 %
	if rng.randf() < 0.7:
		var tz := _spot(rng, lot, taken, Vector2(rng.randf_range(5.0, 9.0), rng.randf_range(4.0, 7.0)))
		if tz.x != INF:
			var r: Rect2 = taken[taken.size() - 1]
			R.box(Vector3(tz.x, 0.04, tz.y), Vector3(r.size.x - 1.2, 0.03, r.size.y - 1.2), Color(0.18, 0.14, 0.1, 0.0), "asphalt", false, Basis(), false, VIS_DETAIL)   # a dark trench patch
			_tape_ring(R, rng, r.grow(-0.2))
	# mobile light towers: trailer + 8 m mast + a 4-lamp bar (lit by night, the city's neon class)
	for i in rng.randi_range(1, 2):
		var lp := _spot(rng, lot, taken, Vector2(3.4, 2.0))
		if lp.x == INF: continue
		var yaw := rng.randf() * TAU
		var b := Basis(Vector3.UP, yaw)
		var L := Vector3(lp.x, 0, lp.y)
		R.box(L + Vector3(0, 0.75, 0), Vector3(2.8, 1.1, 1.5), SAFETY_Y, "steel", true, b, false, VIS_DETAIL)
		R.box(L + Vector3(0, 4.9, 0), Vector3(0.18, 8.2, 0.18), STEEL, "steel", false, b, false, VIS_MID)
		R.box(L + Vector3(0, 9.0, 0), Vector3(1.6, 0.5, 0.25), Color(1.0, 0.95, 0.8), "neon", false, b, false, VIS_MID)

static func _cone(R: Rec, rng: RandomNumberGenerator, p: Vector2, ty: int) -> void:
	var h: float = CONE_H[clampi(ty, 0, 3)]
	var tip := Color(1, 1, 1, 0) if rng.randf() < 0.85 else Color(0.85, 0.8, 0.75, 0)       # a faded one now and then
	R.model("cs_cone", Vector3(p.x, 0.0, p.y), Vector3(h, h, h), rng.randf() * TAU, tip, "concrete", false, VIS_DETAIL)

## caution tape round a rectangle: 91 cm cones at the corners + every ≤ 3 m, tape tied near their tops, sagging 4–7 cm mid-span
static func _tape_ring(R: Rec, rng: RandomNumberGenerator, r: Rect2) -> void:
	var pts := []
	var sides := _sides(r)
	for s in sides:
		var a: Vector2 = s[0]; var b: Vector2 = s[1]
		var n := maxi(1, int(ceil(a.distance_to(b) / 3.0)))
		for i in n: pts.append(a.lerp(b, float(i) / n))
	for p in pts: R.model("cs_cone", Vector3(p.x, 0, p.y), Vector3.ONE * CONE_H[3], rng.randf() * TAU, Color(1, 1, 1, 0), "concrete", false, VIS_DETAIL)   # 91 cm cones carry the tape
	for i in pts.size():
		var a: Vector2 = pts[i]; var b: Vector2 = pts[(i + 1) % pts.size()]
		var m := (a + b) * 0.5
		var A := Vector3(a.x, TAPE_Y, a.y); var B := Vector3(b.x, TAPE_Y, b.y); var M := Vector3(m.x, TAPE_Y - 0.04 - rng.randf() * 0.03, m.y)
		for seg in [[A, M], [M, B]]:
			var p0: Vector3 = seg[0]; var p1: Vector3 = seg[1]
			var d := p1 - p0; var L := d.length()
			var z := d / L; var x := Vector3.UP.cross(z).normalized(); var y := z.cross(x)
			R.put("cs_tape", "concrete", Transform3D(Basis(x, y, z * L), (p0 + p1) * 0.5), Color(1, 1, 1, 0), false, VIS_DETAIL)

# ======================================================================== into the scene
## replays ONE plan ({rec, info}) into its own Kit under `parent` (City-local frame): every batch's cell is the whole site, its
## origin the lot centre (visibility ranges measured from the site, the site culled as one). Materials/ranges normalised to
## few batches: asphalt → concrete, glass → steel, the 400 m class → the district's. → {root, batches, pieces, shapes, reactive}
static func build_one(parent: Node3D, pl: Dictionary, nm: String, far = null, far_shadow = null) -> Dictionary:
	ensure_meshes()
	var R: Rec = pl.rec
	var lot: Rect2 = pl.info.lot
	var k := Kit.new(parent, nm, "metal", false); k.vis_end = 480.0
	var lot_c := Vector3(lot.get_center().x, 0.0, lot.get_center().y)
	var far_n := 0
	k.cell = 4000.0; k.cell_origin = Vector3(lot.get_center().x - 2000.0, 0.0, lot.get_center().y - 2000.0)
	var near_bake := []; var shadow_bake := []
	for it in R.items:
		var mat: String = {"asphalt": "concrete", "glass": "steel"}.get(it[1], it[1])
		var vis: float = it[5]
		var shadow: bool = it[4]
		# (renderbudget A/B 11-11: +23 draws on the avenue) the draw classes, few per site: FAR = the structure (columns, slabs,
		# core, screens: shadowed), the crane lattice + counterweights (no shadow), the dirt yard, the aviation lights; NEAR
		# (≤ 220 m, no shadow) = everything else — the yard, the fence, the office: behind the hoarding from afar anyway
		if vis > 250.0 and vis < 450.0: vis = VIS_DETAIL; shadow = false
		if it[0] == "pole": vis = VIS_DETAIL                       # tubes, pipes + hook lines: detail only (≤ 5 cm across)
		if vis > 0.0 and it[0] == "box": mat = "concrete"           # the near boxes share ONE batch (no metal sheen at that size)
		if vis < 0.0 and not shadow and it[0] == "box" and mat == "concrete" and it[2].origin.y > 1.0: mat = "steel"   # crane counterweights join the lattice batch
		if vis > 0.0 and it[0] in NEAR_BAKE: near_bake.append(it); continue
		if shadow and vis < 0.0:                                          # (RB2 tower_gallery) cast through the ONE proxy instead
			if far_shadow != null: far_shadow.append(it)                  # (DK-62 rb) …the CELL's one proxy
			else: shadow_bake.append(it)
		if (vis < 0.0 or vis >= 450.0) and far != null: far._add_in(lot_c, it[0], mat, it[2], it[3], false, vis); far_n += 1; continue   # (DK-62 rb) FAR CELLS
		k._add(it[0], mat, it[2], it[3], false, vis)
	if not near_bake.is_empty(): _bake(k.root, near_bake, lot, "near_props", false, VIS_DETAIL)
	if not shadow_bake.is_empty(): _bake(k.root, shadow_bake, lot, "shadow_proxy", true, k.vis_end)
	for sh in R.shapes:
		if sh.size() > 3:
			var cv := ConvexPolygonShape3D.new(); cv.points = sh[3]
			k._shape(cv, Transform3D(sh[2], sh[0]))
		# (holes H4 11-11: a ray down a box's exact side face misses in Jolt — the 2.6 m container and the 37.8 m hoist mast
		#  had nothing else under their visible edge within 1 m) every box collider stands EDGE_PROUD past its mesh on the
		#  sides; the top stays flush (no hover)
		else: k.add_box_shape(sh[0], (sh[1] as Vector3) + Vector3(EDGE_PROUD * 2.0, 0.0, EDGE_PROUD * 2.0), sh[2])
	for lb in R.labels:
		var l := Label3D.new(); TextBoard.board(l)          # (textui W2: board() in the label's own statement)
		l.text = lb.text; l.font_size = 64; l.pixel_size = 0.012; l.outline_size = 8
		l.modulate = Color(1, 0.92, 0.6); l.visibility_range_end = 140.0
		l.position = lb.at; var nrm: Vector3 = lb.normal
		l.basis = Basis(Vector3.UP, atan2(nrm.x, nrm.z))
		k.root.add_child(l)
	k.attach_body()
	var pieces := k.pieces + near_bake.size() + far_n; var shapes := k.shapes
	var batches := k.flush() + (1 if not near_bake.is_empty() else 0) + (1 if not shadow_bake.is_empty() else 0)
	var jibs := []
	for rc in R.reactive:
		if far != null: jibs.append(Movers.reactive_crane(k.root, "%sCrane%d" % [nm, jibs.size()], rc.top, rc.heading, rc.jib, rc.col, far, VIS_DETAIL, lot_c))   # (DK-62 rb) far stand-in
		else: jibs.append(Movers.reactive_crane(k.root, "%sCrane%d" % [nm, jibs.size()], rc.top, rc.heading, rc.jib, rc.col))
	var movers := []
	for mv in R.movers:                                  # (DK-128) the moving roof cranes: the big city's Crane, shortened
		var cr = Movers.Crane.new()
		cr.position = mv.ring; cr.top_y = mv.ring.y
		cr.theta_a = mv.theta_a; cr.turn = mv.turn; cr.r_a = mv.r_a; cr.r_b = mv.r_b
		cr.ground_a = mv.ground_a; cr.ground_b = mv.ground_b; cr.hook_hi = mv.hook_hi
		cr.jib_len = mv.jib; cr.counter_len = mv.counter; cr.load_len = mv.load_len; cr.col = mv.col
		cr.vis = MOVING_VIS; cr.shadow = false                         # (the sites' lattice casts no shadow either)
		cr.set_meta("no_standin", true)
		k.root.add_child(cr); cr.build(); cr.name = "%sMovingCrane%d" % [nm, movers.size()]
		movers.append(cr)
	k.root.set_meta("construction_site", true)
	return {"root": k.root, "batches": batches, "pieces": pieces, "shapes": shapes, "reactive": jibs, "movers": movers}

## (renderbudget RB2 11-11: lumen_spleef_floor 112 > 110 — the two sites within 220 m each drew a MultiMesh per small-prop
## kind) the NEAR small props — cones, drums, barriers, the gravel pile, caution tape, scaffold/pipe tubes — baked into ONE
## vertex-coloured mesh a site: 1 draw instead of up to 6. All of them were already no-shadow + ≤ 220 m; the tubes lose
## their steel sheen (≤ 5 cm across: invisible). The near BOXES stay a MultiMesh (holes H4 reads their instance colours).
const NEAR_BAKE := ["cs_cone", "cs_drum", "cs_jersey", "cs_pile", "cs_tape", "pole"]
static var _near_srcs := {}
static var _near_cols := {}
## a mesh kind as a flat triangle list [verts, normals, colours (white if it has none)]
static func _near_src(kind: String) -> Array:
	if _near_srcs.has(kind): return _near_srcs[kind]
	var ar: Array = Kit.mesh(kind).surface_get_arrays(0)
	var sv: PackedVector3Array = ar[Mesh.ARRAY_VERTEX]; var sn: PackedVector3Array = ar[Mesh.ARRAY_NORMAL]
	var sc = ar[Mesh.ARRAY_COLOR]; var has_c: bool = sc != null and (sc as PackedColorArray).size() == sv.size()
	var si = ar[Mesh.ARRAY_INDEX]
	var order := PackedInt32Array()
	if si != null and (si as PackedInt32Array).size() > 0: order = si
	else:
		order.resize(sv.size())
		for i in order.size(): order[i] = i
	var v := PackedVector3Array(); var n := PackedVector3Array(); var c := PackedColorArray()
	v.resize(order.size()); n.resize(order.size()); c.resize(order.size())
	for k in order.size():
		var i: int = order[k]
		v[k] = sv[i]; n[k] = sn[i]; c[k] = (sc[i] as Color) if has_c else Color.WHITE
	_near_srcs[kind] = [v, n, c]
	return _near_srcs[kind]

## (RB2 tower_gallery 11-11, A/B: the sites add 0 colour + 2–4 SHADOW draws there) every shadow-casting far piece — slabs,
## columns, core, beams, screens, facade glass — casts through ONE shadows-only proxy a site (1 shadow draw, was 3–5); the
## visible batches cast nothing and merge with their no-shadow twins. Same silhouettes, same range (the district's 480 m).
## _bake: items → ONE MeshInstance3D under root — near: the vertex-coloured near props (≤ 220 m, no shadow, fading);
## shadow: a SHADOWS_ONLY caster. Neither joins the skyline stand-in (meta no_standin).
static func _bake(root: Node3D, items: Array, lot: Rect2, nm: String, shadow_only: bool, vis: float) -> void:
	# (placement time: packed-array transforms, no per-vertex GDScript) each kind once as a flat triangle list; colour
	# arrays cached per (kind, instance colour) — a site has few distinct colours
	var centre := Vector3(lot.get_center().x, 0.0, lot.get_center().y)
	var v := PackedVector3Array(); var n := PackedVector3Array(); var c := PackedColorArray()
	for it in items:
		var kind: String = it[0]
		var src: Array = _near_src(kind)
		var xf: Transform3D = it[2]; xf.origin -= centre
		v.append_array(xf * (src[0] as PackedVector3Array))
		n.append_array(Transform3D(xf.basis.inverse().transposed(), Vector3.ZERO) * (src[1] as PackedVector3Array))   # (the shader normalises)
		var ck := [kind, it[3]]
		if not _near_cols.has(ck):
			var sc: PackedColorArray = src[2]; var col: Color = it[3]
			var out := PackedColorArray(); out.resize(sc.size())
			for i in sc.size(): out[i] = sc[i] * col                      # (the MultiMesh did vertex colour × instance colour)
			_near_cols[ck] = out
		c.append_array(_near_cols[ck])
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = n; arr[Mesh.ARRAY_COLOR] = c
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new(); mi.name = nm; mi.mesh = m; mi.material_override = Kit.mat("concrete")
	mi.position = centre
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if shadow_only else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = vis; mi.visibility_range_end_margin = vis * 0.08
	if not shadow_only: mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF   # (as the kit's detail class)
	mi.set_meta("no_standin", true)
	root.add_child(mi); Solid.decor(mi)

## (DK-62 renderbudget, river-1112: the freed south land's 29 new sites put lumen_spleef_floor 112 > 110 and lumen_avenue
## 271 > 270 — every site in range drew its OWN far batches: a slab per footprint, the lattice/steel, the facade glass, the
## aviation neons, + a shadow proxy, ~4–5 draws a site from 480 m) the FAR class of every site (vis = the district's 480 m:
## the structure, the crane lattice + counterweights, the yard, the lights) goes into ONE shared kit "SitesFar" batched per
## FAR_CELL square (two lot pitches: 2 × 2 sites of the v3 grid a cell), each site wholly in the cell of its lot centre; the
## cell's shadow-casting pieces cast through ONE shadows-only proxy a cell. Same pieces, same materials, same 480 m range
## (measured from the cell's batch instead of the site); the near class (≤ 220 m) + colliders + reactive cranes stay per site.
const FAR_CELL := 204.0
const FAR_ORIGIN := Vector3(-335.0 - FAR_CELL * 20.0, 0.0, -668.0 - FAR_CELL * 20.0)   ## the v3 lot grid's corner (x −335, z −668)

## every plan built (a frame between sites when spread) under ONE "ConstructionSites" node → totals + [per-site result]
static func build(parent: Node3D, plans: Array, spread := false) -> Dictionary:
	var root := Node3D.new(); root.name = "ConstructionSites"; parent.add_child(root)
	var tot := {"root": root, "batches": 0, "pieces": 0, "shapes": 0, "reactive": [], "built": [], "movers": []}
	var far := Kit.new(root, "SitesFar", "metal", false); far.vis_end = 480.0
	far.cell = FAR_CELL; far.cell_origin = FAR_ORIGIN
	var shadows := {}                                    ## cell → [items] (one shadow proxy a cell)
	for i in plans.size():
		var lot: Rect2 = plans[i].info.lot
		var ck := Vector2i(int(floor((lot.get_center().x - FAR_ORIGIN.x) / FAR_CELL)), int(floor((lot.get_center().y - FAR_ORIGIN.z) / FAR_CELL)))
		if not shadows.has(ck): shadows[ck] = []
		var b := build_one(root, plans[i], "Site%d" % i, far, shadows[ck])
		tot.batches += int(b.batches); tot.pieces += int(b.pieces); tot.shapes += int(b.shapes)
		tot.reactive.append_array(b.reactive); tot.built.append(b); tot.movers.append_array(b.movers)
		if spread and root.is_inside_tree(): await root.get_tree().process_frame
	var nproxy := 0
	for ck in shadows:
		if (shadows[ck] as Array).is_empty(): continue
		var cell := Rect2(FAR_ORIGIN.x + ck.x * FAR_CELL, FAR_ORIGIN.z + ck.y * FAR_CELL, FAR_CELL, FAR_CELL)
		_bake(far.root, shadows[ck], cell, "shadow_proxy_%d_%d" % [ck.x, ck.y], true, far.vis_end); nproxy += 1
	tot.batches += far.flush() + nproxy
	far.body.free()                                      # (no colliders: those stay with each site)
	tot["far"] = far.root
	return tot

# ======================================================================== WHERE: every unbuilt master-plan lot on today's land
static func zone_at(x: float, z: float) -> String:
	for zn in ZONES:
		if zn[1] == "circle":
			var c: Vector3 = zn[2]
			if Vector2(x - c.x, z - c.y).length() <= c.z: return zn[0]
		elif (zn[2] as Rect2).has_point(Vector2(x, z)): return zn[0]
	return ""

static func enabled() -> bool: return OS.get_environment("IRIS_NO_CONSTRUCTION") != "1"
static func moving_enabled() -> bool: return OS.get_environment("IRIS_NO_ROOF_CRANES") != "1"   ## (DK-128) the A/B

## the free grid → lots: thin slivers (a free run shorter than MIN_SIDE across or down) dropped first, then per connected free
## pocket: repeatedly the largest all-free rectangle (≥ MIN_SIDE both ways), cut to ≤ MAX_SIDE, marked used with LOT_GAP round
## it. free: PackedByteArray nx × nz (1 = free), origin (x, z) of cell 0, cell size. Deterministic (pockets in scan order).
## (river-1112) tree: a SceneTree ⇒ a frame is drawn every ~CARVE_SLICE_MS of carving (the spread build, a player's boot):
## the freed south land is one big pocket of ~29 lots, ~0.5 s of carving that was ONE frozen frame. Same lots either way.
const CARVE_SLICE_MS := 8
static func carve(free: PackedByteArray, nx: int, nz: int, origin: Vector2, cell := CELL, tree: SceneTree = null) -> Array:
	var f := free.duplicate()
	var min_c := int(ceil(MIN_SIDE / cell))
	for it in 2:                                   # slivers out: a cell must sit in a ≥ min_c run both ways
		for z in nz:
			var x := 0
			while x < nx:
				if f[z * nx + x] == 0: x += 1; continue
				var x1 := x
				while x1 < nx and f[z * nx + x1] == 1: x1 += 1
				if x1 - x < min_c:
					for k in range(x, x1): f[z * nx + k] = 0
				x = x1
		for x in nx:
			var z := 0
			while z < nz:
				if f[z * nx + x] == 0: z += 1; continue
				var z1 := z
				while z1 < nz and f[z1 * nx + x] == 1: z1 += 1
				if z1 - z < min_c:
					for k in range(z, z1): f[k * nx + x] = 0
				z = z1
	# connected pockets (4-neighbour) → their bounding boxes
	var comp := PackedInt32Array(); comp.resize(nx * nz); comp.fill(-1)
	var boxes := []
	for i in nx * nz:
		if f[i] == 0 or comp[i] >= 0: continue
		var id := boxes.size(); var bb := Rect2i(i % nx, i / nx, 1, 1)
		var st := [i]; comp[i] = id
		while not st.is_empty():
			var c: int = st.pop_back()
			var cx := c % nx; var cz := c / nx
			bb = bb.expand(Vector2i(cx, cz)).expand(Vector2i(cx + 1, cz + 1))
			for nb in [c - 1 if cx > 0 else -1, c + 1 if cx < nx - 1 else -1, c - nx, c + nx]:
				if nb >= 0 and nb < nx * nz and f[nb] == 1 and comp[nb] < 0: comp[nb] = id; st.append(nb)
		boxes.append(bb)
	var lots := []
	for id in boxes.size():
		var bb: Rect2i = boxes[id]
		var w := bb.size.x; var d := bb.size.y
		var g := PackedByteArray(); g.resize(w * d)
		for z in d:
			for x in w:
				var gi := (bb.position.y + z) * nx + bb.position.x + x
				g[z * w + x] = 1 if comp[gi] == id else 0
		for r in await _carve_box(g, w, d, min_c, int(ceil(LOT_GAP / cell)), int(MAX_SIDE / cell), tree):
			var ri: Rect2i = r
			lots.append(Rect2(origin.x + (bb.position.x + ri.position.x) * cell, origin.y + (bb.position.y + ri.position.y) * cell, ri.size.x * cell, ri.size.y * cell))
	return lots

## largest-rectangle-in-a-histogram, repeated, on one pocket's grid → [Rect2i] (cells)
static func _carve_box(f: PackedByteArray, nx: int, nz: int, min_c: int, gap_c: int, max_c: int, tree: SceneTree = null) -> Array:
	var out := []
	var h := PackedInt32Array(); h.resize(nx)
	var st_x := PackedInt32Array(); st_x.resize(nx + 1); var st_h := PackedInt32Array(); st_h.resize(nx + 1)
	var rowfree := PackedInt32Array(); rowfree.resize(nz)          # (river-1112) free cells a row: an empty row ends no rectangle
	for z in nz:
		for x in nx: rowfree[z] += f[z * nx + x]
	var t_slice := Time.get_ticks_msec()
	for guard in 64:
		var best := [0, 0, 0, 0, 0]               # area, x0, z0, w, d (cells)
		h.fill(0)
		for z in nz:
			if rowfree[z] == 0: h.fill(0); continue
			var hmax := 0
			var row := z * nx
			for x in nx:
				var hv := h[x] + 1 if f[row + x] == 1 else 0
				h[x] = hv; hmax = maxi(hmax, hv)
			if hmax < min_c: continue                # (river-1112) no rectangle ≥ min_c tall can end on this row
			var sp := 0                              # the stack as two packed arrays (was an Array of [start, h] pairs: ~3× slower)
			for x in nx + 1:
				var hx := h[x] if x < nx else 0
				var start := x
				while sp > 0 and st_h[sp - 1] >= hx:
					sp -= 1
					var t0: int = st_x[sp]; var hh: int = st_h[sp]
					var ww: int = x - t0
					if ww >= min_c and hh >= min_c:
						var cw := mini(ww, max_c); var ch := mini(hh, max_c)
						if cw * ch > best[0]: best = [cw * ch, t0, z - hh + 1, cw, ch]
					start = t0
				st_x[sp] = start; st_h[sp] = hx; sp += 1
		if best[0] == 0: break
		out.append(Rect2i(best[1], best[2], best[3], best[4]))
		for z in range(maxi(0, best[2] - gap_c), mini(nz, best[2] + best[4] + gap_c)):
			for x in range(maxi(0, best[1] - gap_c), mini(nx, best[1] + best[3] + gap_c)):
				rowfree[z] -= f[z * nx + x]; f[z * nx + x] = 0
		if tree != null and Time.get_ticks_msec() - t_slice >= CARVE_SLICE_MS:
			await tree.process_frame
			t_slice = Time.get_ticks_msec()
	return out

## the highest a site on `lot` may reach: under every flying-car path point / lane level / pad over it (CAR_R + CLEAR_SKY)
static func ceiling_for(lot: Rect2, paths: Array, pads: Array, car_r: float, tubes: Array = [], tube_r := 7.0) -> float:
	var c := DEFAULT_CEILING
	var g := lot.grow(car_r + CLEAR_SKY)
	# (river-1112) the flying cars' vertical TUBES (city_skylanes.gd columns, skylevels-1111): from their foot `lo` up — a site
	# under one stays CLEAR_SKY under its foot (the moved interstate's land had two over it: CB16b's casts hit Site12/Site15)
	for tb in tubes:
		var at: Vector2 = tb.at
		if lot.grow(tube_r + CLEAR_SKY).has_point(at): c = minf(c, float(tb.lo) - CLEAR_SKY)
	for pts in paths:
		for p in pts:
			var v: Vector3 = p
			if g.has_point(Vector2(v.x, v.z)): c = minf(c, v.y - car_r - CLEAR_SKY)
	for pd in pads:
		var t: Vector3 = pd.top; var r: float = float(pd.get("r", 7.0))
		if g.grow(r).has_point(Vector2(t.x, t.z)): c = minf(c, t.y - CLEAR_SKY)
	return c

## the sky paths over the city as point lists (City-local): every leg, every shuttle loop, every lane at its LOWEST level
## (sampled 4 m, ± RAMP_LAT for the ramps beside it)
static func sky_paths(sk) -> Array:
	var out := []
	if sk == null: return out
	for lg in sk.legs: out.append(lg.pts)
	for sh in sk.shuttles: out.append(sh.pts)
	if not sk.levels.is_empty():
		for ln in sk.lanes:
			var line := PackedVector3Array()
			var n := int(ceil(absf(float(ln.b) - float(ln.a)) / 4.0))
			for i in n + 1:
				var u := lerpf(float(ln.a), float(ln.b), float(i) / maxf(n, 1))
				for lat in [-14.0, 0.0, 14.0]:
					line.append(Vector3(float(ln.at) + lat, sk.levels[0], u) if ln.axis == "ns" else Vector3(u, sk.levels[0], float(ln.at) + lat))
			out.append(line)
	return out

## the keep-outs on today's land (x, z rects): Aurelion's future base + its plaza, the existing cranes' sweeps (square
## round each circle), the BUILT_TODAY band, every street (+ STREET_PAD)
static func keepouts(big: Node3D) -> Array:
	var out: Array = BUILT_TODAY.duplicate() + NEVER.duplicate()
	var B = big.get_script()
	out.append(B.get_script_constant_map().get("AURELION_KEEPOUT", Rect2()))
	out.append(B.get_script_constant_map().get("FUTURE_PLAZA", Rect2()))
	out.append_array(big.ground_holes)
	var tc: Dictionary = big.features.get("tallcore", {})           # (tallcore-1112) a BUILT district: no sites on any of its land
	if not tc.is_empty(): out.append(tc.area)
	var fc: Dictionary = big.features.get("crane", {})
	if not fc.is_empty():
		var m: Vector3 = fc.mast; var r := maxf((fc.pick as Vector3).distance_to(m), 50.0) + 12.0
		out.append(Rect2(m.x - r, m.z - r, r * 2.0, r * 2.0))
	for j in big.reactive:
		var p: Vector3 = big.to_local((j as Node3D).global_position)
		var r := 36.0 + 18.0
		out.append(Rect2(p.x - r, p.z - r, r * 2.0, r * 2.0))
	for s in load("res://scripts/city_roads.gd").streets(true):
		var W: float = float(s.W) * 0.5 + STREET_PAD
		var a: float = minf(float(s.from), float(s.to)); var b: float = maxf(float(s.from), float(s.to))
		out.append(Rect2(a, float(s.at) - W, b - a, W * 2.0) if s.axis == "x" else Rect2(float(s.at) - W, a, W * 2.0, b - a))
	return out

## every collider under `root` (static bodies, movers, props) as an AABB in `frame`'s space (rotated shapes → their bounding
## box: conservative). Boxes, cylinders, spheres, capsules, convex hulls; concave/heightmap shapes (ground, river bed) skipped.
static func collider_boxes(root: Node, frame: Node3D) -> Array:
	var out := []
	var inv := frame.global_transform.affine_inverse()
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n.has_meta("construction_site") or n.name == "ConstructionSites": continue     # (find_lots run again: today's land, not the sites)
		if n is Movers.Train: continue          # (river-1112) the circular line's TRAIN moves: where it happens to be at build time must not
		                                        # change the lots (its viaduct + piers are static and still count) — CS9 flaked once lots reached the loop
		for ch in n.get_children(): stack.append(ch)
		if not n is CollisionObject3D: continue
		var co := n as CollisionObject3D
		var bx: Transform3D = inv * co.global_transform
		for o in co.get_shape_owners():
			if co.is_shape_owner_disabled(o): continue
			var ox: Transform3D = bx * co.shape_owner_get_transform(o)
			for si in co.shape_owner_get_shape_count(o):
				var sh := co.shape_owner_get_shape(o, si)
				var local := AABB()
				if sh is BoxShape3D: local = AABB(-(sh as BoxShape3D).size * 0.5, (sh as BoxShape3D).size)
				elif sh is CylinderShape3D: var c := sh as CylinderShape3D; local = AABB(Vector3(-c.radius, -c.height * 0.5, -c.radius), Vector3(c.radius * 2.0, c.height, c.radius * 2.0))
				elif sh is SphereShape3D: var r := (sh as SphereShape3D).radius; local = AABB(Vector3(-r, -r, -r), Vector3(r, r, r) * 2.0)
				elif sh is CapsuleShape3D: var c := sh as CapsuleShape3D; local = AABB(Vector3(-c.radius, -c.height * 0.5, -c.radius), Vector3(c.radius * 2.0, c.height, c.radius * 2.0))
				elif sh is ConvexPolygonShape3D:
					var pts := (sh as ConvexPolygonShape3D).points
					if pts.is_empty(): continue
					local = AABB(pts[0], Vector3.ZERO)
					for p in pts: local = local.expand(p)
				else: continue
				out.append(ox * local)
	return out

## WHERE the sites go (no building): the free grid on today's land → lots, each with its ceiling, seed, district and the
## colliders near it. enabled_over: {district: bool} on top of ENABLED (tests; a district switched off as it gets built).
## → {lots: [{lot, ceiling, seed, district, near}], boxes, parts}
static func find_lots(big: Node3D, enabled_over := {}, spread := false) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var parts := {}
	var en := ENABLED.duplicate(); en.merge(enabled_over, true)
	var B: Rect2 = big.get_script().get_script_constant_map().BOUNDS
	var nx := int(B.size.x / CELL); var nz := int(B.size.y / CELL)
	var free := PackedByteArray(); free.resize(nx * nz)
	var keep := keepouts(big)
	var grid := PackedByteArray(); grid.resize(nx * nz)          # 1 = something stands there (a collider 0.07…40 m up)
	var frame: Node3D = big.get_parent() if big.get_parent() is Node3D else big
	var boxes := collider_boxes(frame, big)
	parts.boxes = (Time.get_ticks_usec() - t0) / 1000.0
	for bb in boxes:
		var ab: AABB = bb
		if ab.end.y < 0.07 or ab.position.y > 40.0: continue
		var x0 := maxi(0, int(floor((ab.position.x - B.position.x) / CELL))); var x1 := mini(nx - 1, int(floor((ab.end.x - B.position.x) / CELL)))
		var z0 := maxi(0, int(floor((ab.position.z - B.position.y) / CELL))); var z1 := mini(nz - 1, int(floor((ab.end.z - B.position.y) / CELL)))
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1): grid[z * nx + x] = 1
	for kr in keep:                                                # keep-outs: every cell a rect touches
		var r: Rect2 = kr
		var x0 := maxi(0, int(floor((r.position.x - B.position.x) / CELL))); var x1 := mini(nx - 1, int(ceil((r.end.x - B.position.x) / CELL)) - 1)
		var z0 := maxi(0, int(floor((r.position.y - B.position.y) / CELL))); var z1 := mini(nz - 1, int(ceil((r.end.y - B.position.y) / CELL)) - 1)
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1): grid[z * nx + x] = 1
	for z in nz:
		for x in nx:
			if grid[z * nx + x] == 1: continue
			var zn := zone_at(B.position.x + (x + 0.5) * CELL, B.position.y + (z + 0.5) * CELL)
			free[z * nx + x] = 1 if zn != "" and bool(en.get(zn, false)) else 0
	parts.grid = (Time.get_ticks_usec() - t0) / 1000.0
	if spread and big.is_inside_tree(): await big.get_tree().process_frame
	var lots: Array = await carve(free, nx, nz, B.position, CELL, big.get_tree() if spread and big.is_inside_tree() else null)
	parts.carve = (Time.get_ticks_usec() - t0) / 1000.0
	var sk = big.get("skylanes")
	var paths := sky_paths(sk)
	var pads: Array = sk.pads if sk else []
	var car_r: float = float(sk.get_script().get_script_constant_map().get("CAR_R", 3.0)) if sk else 3.0
	var tubes: Array = sk.get("columns") if sk and sk.get("columns") != null else []
	var tube_r: float = float(sk.get_script().get_script_constant_map().get("TUNNEL_R", 7.0)) if sk else 7.0
	var out := []
	for lot in lots:
		var r: Rect2 = lot
		var ceil_y := ceiling_for(r.grow(OVERSAIL), paths, pads, car_r, tubes, tube_r)
		if ceil_y < 14.0: continue                       # a flying-car path right over it: no room even for a frame
		var near := []
		var reach := r.grow(OVERSAIL + JIB_MAX)
		for bb in boxes:
			var ab: AABB = bb
			if ab.end.y > 0.07 and Rect2(ab.position.x, ab.position.z, ab.size.x, ab.size.z).intersects(reach): near.append(ab)
		out.append({"lot": r, "ceiling": ceil_y, "near": near, "district": zone_at(r.get_center().x, r.get_center().y),
			"seed": hash([int(round(r.position.x)), int(round(r.position.y)), int(round(r.size.x)), int(round(r.size.y)), "dk63"])})
	return {"lots": out, "boxes": boxes, "parts": parts}

## THE PLACEMENT (city.gd calls it once the big city is built): find_lots → a plan on each → built. spread: yield frames
## between stages + sites (a player's loading cover). → {sites: [info], lots, root, batches, pieces, shapes, reactive, ms, parts}
static func place_all(big: Node3D, spread := false) -> Dictionary:
	var out := {"sites": [], "ms": 0, "lots": []}
	if not enabled(): return out
	var t0 := Time.get_ticks_usec()
	var fl: Dictionary = await find_lots(big, {}, spread)
	var parts: Dictionary = fl.parts
	if spread and big.is_inside_tree(): await big.get_tree().process_frame
	var plans := []
	var nmov := 0
	for L in fl.lots:
		var o := {"district": L.district, "oversail": OVERSAIL, "obstacles": L.near}
		var pl: Dictionary = {}
		if nmov < MOVING_MAX and moving_enabled():         # (DK-128) a moving roof crane on the first MOVING_MAX sites it fits
			o.moving = true
			pl = plan(L.lot, L.seed, L.ceiling, o)
			if (pl.rec as Rec).movers.is_empty(): o.erase("moving"); pl = plan(L.lot, L.seed, L.ceiling, o)
			else: nmov += 1
		else: pl = plan(L.lot, L.seed, L.ceiling, o)
		plans.append(pl)
		out.lots.append(L.lot)
		if spread and big.is_inside_tree(): await big.get_tree().process_frame
	parts.plans = (Time.get_ticks_usec() - t0) / 1000.0
	var built: Dictionary = await build(big, plans, spread)
	parts.build = (Time.get_ticks_usec() - t0) / 1000.0
	for pl in plans: out.sites.append(pl.info)
	out.merge(built)
	out.parts = parts
	out.ms = int((Time.get_ticks_usec() - t0) / 1000)
	return out

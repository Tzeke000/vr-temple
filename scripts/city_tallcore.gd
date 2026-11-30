extends RefCounted
## THE TALL CORE (SOUTH) + THE CIVIC CENTER — master plan v3 BUILD STEP 2 (tallcore-1112; DK-64 — Zeke 11-12: "I would like for
## ONE FULL SECTION of the city to be built"; DK-27 wide sidewalks; DK-39 a TOWN HALL "the MOST intricate/interesting shape,
## very tall AND very large" + a LAW-ENFORCEMENT station; DK-38 skywalks). The land river-1112 freed (the old south band, z
## −322…−668, x −335…335) — inside the master plan's GROWN tall core (gold circle (18.75, −244) r 470) and the CIVIC CENTER
## band (x −420…420, z −680…−330, scratch/cityplan/plan_master3.py). Built as ONE district, end to end:
##   STREETS        a grid that continues the city's: N–S streets on x −300 … 300 every 75 m (x 0 = LUMEN AVENUE's line, x 75
##                  = the existing street down to the bridge flyover's ramp), E–W streets on z −340 / −440 / −540 / −640; 12 m
##                  roads (city_roads.gd paints them: lanes, junctions, crosswalks — tallcore_streets())
##   SIDEWALKS      (DK-27, Zeke 11-07 + 11-11 "most of the city … especially the middle") EVERY side of EVERY street: a 12 m
##                  FINLAND-STYLE sidewalk = as wide as the road — a two-way HOVERBOARD/bike lane (two 2.5 m halves, dashed
##                  divider, lit studs) on the road side + a 7 m walking zone (building_kit.gd _sidewalk: the kit's own piece)
##   BLOCKS         39 × 64 m between the street corridors (road + both sidewalks = 36 m); each holds ONE kit tower
##                  (building_kit.gd: footprint, facade, base, roof, setbacks varied per block, deterministic) on a paved plaza
##   HEIGHTS        THE TALL CORE RULE (Zeke 11-07/11-11): nothing under 50 % of AURELION (tip 1,035 m ⇒ ≥ 518 m — every
##                  tower's ROOF, not just its spire, clears it); taller toward Aurelion (≤ MAX_TOP, ~73 %: the Town Hall
##                  is the district's tallest)
##   SKYWALKS       (DK-38) glass skywalks between facing towers across one street, ≥ 206 m up (the Sky Code's ≥ 10 m over the
##                  CODE band, skycode-1111), never at a setback
##   CIVIC CENTER   a superblock (x −57…57, z −522…−358: Lumen Avenue's line runs into it) — the TOWN HALL in a civic plaza
##                  (reflecting pool, steps, flags, lamps, planters); the POLICE HQ across the x 75 street (block (112.5, −490))
## Construction sites leave every lot of this district (construction_site.gd keepouts: features.tallcore.area);
## IRIS_NO_TALLCORE=1 = the district off (the sites come back: the A/B).
## PERFORMANCE: every piece through city_kit Kits ("TallCore" in 200 m block cells, the ground in the city's 110 m cells — the LOD stand-in hands over on the
## same grid), the kit towers' sections are shared prism meshes (MultiMesh per mesh × material × cell); colliders = simple
## convex prisms / boxes on one body.
const Kit := preload("res://scripts/city_kit.gd")
const BKit := preload("res://scripts/building_kit.gd")
const TreeKit := preload("res://scripts/kit/tree_kit.gd")

const AREA := Rect2(-335.0, -668.0, 670.0, 346.0)          ## x −335…335, z −668…−322 (City-local): the district's land
const EW := [-340.0, -440.0, -540.0, -640.0]                 ## E–W street centres (north → south)
const NS := [-300.0, -225.0, -150.0, -75.0, 0.0, 75.0, 150.0, 225.0, 300.0]   ## N–S street centres
const ROAD_W := 12.0
const WALK_W := BKit.SIDEWALK_W                              ## 12 m = ROAD_W (the Finland rule)
## (tallcore4-1112) the towers' batch cell: 110 m (the stand-in's) split every shared mesh × material ~4× inside the district
## (tallcore_civic 196 / street 207 draws vs 139 / 159 in one cell); 200 m on the block grid = 3 × 2 cells. Origin z −740 puts
## the row boundary on the z −540 street: at −700 it cut the civic superblock (z −522…−358) — the Town Hall in two batches (civic 171)
const TOWER_CELL := 200.0
const CORR := ROAD_W * 0.5 + WALK_W                          ## 18 m: a street's centre line → its blocks' edge
const CIVIC := Rect2(-57.0, -522.0, 114.0, 164.0)           ## the Civic Center superblock
## (t7d2-draws-1118) the compound's OWN-material ground pieces (booth rails + flag poles = steel, the pools = water: nothing else in
## the ground kit uses them at 400 m) batch in ONE ground cell — the superblock straddles the 110 m cell lines (x 0, z −440) and split
## each over 4 cells (2 for the water) = +7 draws at xr/renderbudget tallcore_civic. Concrete + neon stay per cell: the sidewalks'
## own 400 m batches are in every cell already (moving the compound's into one adds no draw there and saves none).
const CIVIC_CELL_AT := Vector3(0.0, 0.0, -440.0)
const RAMP := Rect2(57.0, -668.0, 36.0, 93.0)               ## the bridge flyover's ramp on x 75 (city_big.gd prof: ground at −575)
const STREET_N := -340.0                                     ## the north street (the shuttle tubes at z −335 stand over it, foot 121 m)
const AUR := Vector2(18.75, -244.0)
const AUR_TIP := 1035.0                                      ## stage_tower.gd TOP_Y
const MIN_FRAC := 0.5
const MAX_TOP := 760.0                                       ## the kit towers' tallest roof (73 %): the Town Hall tops them all
const TOWN_HALL_AT := Vector3(0.0, 0.0, -440.0)          ## (city5b-1114) centred on the civic superblock: the front + back mirror
const POLICE_BLOCK := Vector2(112.5, -490.0)
const SKYWALK_MIN_Y := 206.0                                 ## skycode-1111: every walk ≥ 10 m over the CODE band
const PLAZA := Color(0.5, 0.49, 0.47, 0.0)
const PLAZA_CIVIC := Color(0.62, 0.6, 0.56, 0.0)
const GOLD := Color(1.0, 0.78, 0.35)
const POLICE_BLUE := Color(0.15, 0.4, 1.0)
const POLICE_TINT := Color(0.16, 0.26, 0.52)                  ## the Police HQ's facade: a deep police blue (banded, white bands)

## (oldcityB-1114, Zeke 11-14 answer 1B: "rebuild the old city middle on the wider tall-core grid") ONE district builder, MANY
## GRIDS: build(big, grid) lays streets' sidewalks, blocks, kit towers, dressing the same way for every grid. SOUTH = the tall
## core + Civic Center (this file's constants, unchanged); D1 = AURELION SQUARE (research/oldcityB_plan_2026-11-14.md): the
## first old-middle district re-laid on the same 75 m grid — x ±75 streets with 12 m sidewalks both sides, Aurelion's future
## base as a civic-twin SUPERBLOCK (x −57…57, like CIVIC), one kit tower block east of the x 75 street. Its north seam is the
## Heights' z −188.5 street (D2 comes next). IRIS_OLDCITY_D1=1 builds it (city_big voids the Heights lots under it); OFF by
## default until the flying cars are re-planned for it (D1b: pads 2/3/5 + the 818/724 m supertalls stood on those lots).
const SOUTH := {"name": "TallCore", "feature": "tallcore", "district": "tallcore", "area": AREA, "ew": EW, "ns": NS,
	"cell_origin": Vector3(-300.0, 0.0, -740.0), "south": true}
const D1_SQUARE := Rect2(-57.0, -322.0, 114.0, 115.75)      ## AURELION SQUARE: x −57…57, z −322…−206.25 (its north walk to −194.25)
const D1_EAST := Rect2(93.0, -322.0, 33.0, 115.75)          ## the east block: x 93…126 (its east walk to 138: the viaduct at x 140)
const D1_SEAM := -194.25                                     ## the Heights' z −188.5 street's south kerb: D1 ends here (D2 beyond)
const D1_AREA := Rect2(-105.0, -340.0, 245.0, 145.75)       ## x −105…140, z −340…−194.25
const D1 := {"name": "TallCoreD1", "feature": "oldcity_d1", "district": "oldcity_d1", "area": D1_AREA,
	# (oldcityD1b-1114) the east block is OPEN paving: the DONUT + pad 2's garage tower stand on it (city_big.gd D1B_*) — its 760 m kit
	# tower stood under Crosstown 22 (the sky levels could not fit) and out-topped the 724 m nearer Aurelion (the graded skyline)
	"blocks": [{"rect": D1_SQUARE, "row": 0, "col": 0, "square": true}, {"rect": D1_EAST, "row": 0, "col": 2, "open": true}],
	# the x −75 street's WEST side has no block (the strip to the viaduct): its sidewalk as an edge run, building edge x −93
	"edge_walks": [[Vector2(-93.0, -334.0), Vector2(-93.0, D1_SEAM), Vector2(1.0, 0.0)]],
	"edge_paving": [Rect2(-105.0, -334.0, 12.0, 139.75)],
	# 200 m tower cells on street lines: x −125 / 75 (the x 75 street), z −340: no block split
	"cell_origin": Vector3(-125.0, 0.0, -740.0), "south": false}
## D1's roads (12 m, the carriageway between its sidewalks): x −75, x 75 (z −346 … the seam) + the z −340 street across it
static func d1_roads() -> Array:
	return [Rect2(-81.0, -346.0, 12.0, D1_SEAM + 346.0), Rect2(69.0, -346.0, 12.0, D1_SEAM + 346.0), Rect2(-93.0, -346.0, 231.0, 12.0)]
static func d1_on() -> bool:
	return OS.get_environment("IRIS_OLDCITY_D1") == "1" and OS.get_environment("IRIS_NO_TALLCORE") != "1"

## the district's E–W / N–S streets as city_roads.gd records (the paint): [{axis, at, from, to, W, lanes, park, center}]
static func streets(C_DOUBLE: int) -> Array:
	var s := []
	for z in EW:
		var spans := [[AREA.position.x, AREA.end.x]]
		if z == -440.0: spans = [[AREA.position.x, CIVIC.position.x], [CIVIC.end.x, AREA.end.x]]   # T's into the civic plaza
		if z == -640.0: spans = [[AREA.position.x, RAMP.position.x], [RAMP.end.x, AREA.end.x]]     # the flyover ramp crosses it
		for sp in spans:
			s.append({"axis": "x", "at": z, "from": sp[0], "to": sp[1], "W": ROAD_W, "lanes": 1, "park": true, "center": C_DOUBLE})
	for x in NS:
		if x == 75.0: continue                                   # city_roads.gd's x 75 street already runs here (to the ramp foot)
		var a: float = EW[0]; var b: float = EW[-1]
		if x == 0.0: a = CIVIC.position.y                        # Lumen Avenue's line: from the civic plaza's south steps
		s.append({"axis": "z", "at": x, "from": b, "to": a, "W": ROAD_W, "lanes": 2 if x == 0.0 else 1, "park": x != 0.0, "center": C_DOUBLE})
	return s

## the blocks between the corridors: [{rect, row, col}] — the civic superblock's four are one (rect = CIVIC, civic: true)
static func blocks(grid: Dictionary = SOUTH) -> Array:
	if grid.has("blocks"): return (grid.blocks as Array).duplicate(true)
	var out := []
	var civic_done := false
	for j in EW.size() - 1:
		for i in NS.size() - 1:
			var r := Rect2(NS[i] + CORR, EW[j + 1] + CORR, NS[i + 1] - NS[i] - 2.0 * CORR, EW[j] - EW[j + 1] - 2.0 * CORR)
			if CIVIC.encloses(r):
				if not civic_done: out.append({"rect": CIVIC, "row": j, "col": i, "civic": true}); civic_done = true
				continue
			out.append({"rect": r, "row": j, "col": i})
	return out

## the kit spec of block b (deterministic: seeded by its row/col); the Police HQ's block gets the station
static func spec_for(b: Dictionary) -> Dictionary:
	var r: Rect2 = b.rect
	var rng := RandomNumberGenerator.new(); rng.seed = hash(["tallcore", int(b.row), int(b.col)])
	var c := r.get_center()
	var d := c.distance_to(AUR)
	var top := lerpf(MAX_TOP, AUR_TIP * MIN_FRAC + 6.0, clampf((d - 140.0) / 330.0, 0.0, 1.0)) + rng.randf_range(-18.0, 18.0)
	top = clampf(top, AUR_TIP * MIN_FRAC + 4.0, MAX_TOP)
	var fps := ["square", "chamfer", "round", "rect", "chamfer", "square"]
	var fp: String = fps[rng.randi_range(0, fps.size() - 1)]
	var base: String = ["lobby", "valet", "arcade"][rng.randi_range(0, 2)]
	var facade: String = ["curtain", "curtain", "banded", "ledge"][rng.randi_range(0, 3)]
	var roof: String = ["crown", "crown", "garden", "antenna", "terrace"][rng.randi_range(0, 4)]
	var storeys := int(ceil(top / BKit.FH))
	var floors := storeys - int(BKit.BASE_STOREYS[base])
	var setbacks := []
	if rng.randf() < 0.75:                                     # two setbacks high up (never under the skywalks' floors)
		setbacks = [{"floor": int(storeys * rng.randf_range(0.55, 0.65)), "inset": 2.0}, {"floor": int(storeys * rng.randf_range(0.8, 0.88)), "inset": 2.0}]
	var tint := Color(-1, 0, 0)
	if facade == "curtain": tint = [Color(0.12, 0.13, 0.16), Color(0.1, 0.14, 0.18), Color(0.16, 0.14, 0.12), Color(0.08, 0.1, 0.12)][rng.randi_range(0, 3)]
	var face := 0 if int(b.row) % 2 == 0 else 2                # frontage north / south by row (a row's towers line up: skywalks)
	if fp == "rect": face = 1 if int(b.col) % 2 == 0 else 3      # the 32 m side runs along the block's 64 m
	var police := c.distance_to(POLICE_BLOCK) < 1.0
	if police:
		fp = "chamfer"; base = "arcade"; facade = "banded"; roof = "antenna"; face = 3; floors = storeys - int(BKit.BASE_STOREYS[base])
		tint = POLICE_TINT                                     # (d7c-hall-1115) the police BLUE scheme (was a pale grey: read as any office tower)
	return {"footprint": fp, "floors": floors, "facade": facade, "base": base, "roof": roof, "setbacks": setbacks, "seed": int(b.row) * 31 + int(b.col),
		"tint": tint, "walk": false, "face": face, "police": police}

## where a kit tower stands in its block so its lot's FRONT edge sits on the block edge it faces (the sidewalk is the street's)
static func tower_at(r: Rect2, spec: Dictionary) -> Vector3:
	var fp: Array = BKit.FOOTPRINTS[spec.footprint]
	var front := float(BKit.FRONT_MIN[spec.base])
	var c := r.get_center()
	match int(spec.face):
		0: return Vector3(c.x, 0, r.end.y - front - fp[1] * 0.5 - 1.0)
		2: return Vector3(c.x, 0, r.position.y + front + fp[1] * 0.5 + 1.0)
		1: return Vector3(r.end.x - front - fp[1] * 0.5 - 1.0, 0, c.y)
		_: return Vector3(r.position.x + front + fp[1] * 0.5 + 1.0, 0, c.y)

# ======================================================================== the build
var big: Node3D
var k: Kit                       ## the TOWERS + the Town Hall: 200 m block-aligned cells (TOWER_CELL), district range (Lumen's stand-in takes
                                 ## over past FAR_M — a tall cell is ground-centred, city.gd LIFT_Y)
var g: Kit                       ## the GROUND (sidewalks, plazas, trees, lamps): the city's 110 m cells, small detail culled at 220/400 m
var bk                           ## building kit on k (the towers)
var bg                           ## building kit on g (the sidewalk pieces)
var tr: Kit                      ## the street TREES (own kit: hole_audit knows a "tree" crown is non-solid by design — the trunk's planter is)
var ph: Kit                      ## (d7c-hall-1115) the Voss residence's INSIDE + its deck dressing: own kit, so its batches' AABBs sit at
                                 ## 760 m — in k's ground-to-spire cells a box batch's AABB centre is ~380 m up and the 480 m class culled
                                 ## the furniture from inside the penthouse (stills: an empty room)
var st: Kit                      ## (city5b-1114) the street DRESSING's crowns + greenery: ONE cell for the whole district = ONE draw (hole_audit: "Trees")
var info := {}
var grid: Dictionary = SOUTH     ## (oldcityB-1114) which district this builder lays (SOUTH = the tall core, D1 = Aurelion Square)

## (oldcityB-1114) more = further grids (D1) laid with the SAME kits, flushed once: their pieces join the tall core's batches cell
## by cell (a D1 kit of its own drew +59 at the x 75 street, desktop A/B) — each grid keeps its own features[] record
func build(city_big: Node3D, gr: Dictionary = SOUTH, more: Array = []) -> Dictionary:
	big = city_big
	grid = gr
	var nm: String = grid.name
	var t0 := Time.get_ticks_usec()
	# (tallcore4-1112, renderbudget) the towers in 200 m block cells WITH the district range (480 m class): Lumen's
	# skyline stand-in then hands each cell over (skyline.link(): the cell is the batches' visibility parent, ground-centred
	# under the tall towers — city.gd LIFT_Y). Before: ONE 2000 m cell with NO range = "always" for the stand-in, so every
	# tower batch + its shadow drew at full detail from anywhere in Lumen (measured perf_attr: TallCore +24 draws at
	# lumen_avenue, +12 / +11 shadow at lumen_tower_glass, +6 shadow at lumen_river_bank). IRIS_TALLCORE_ONECELL=1 = the old way (A/B)
	k = Kit.new(big, nm, "stone", false); k.vis_end = 480.0
	k.cell = TOWER_CELL; k.cell_origin = grid.cell_origin   # block-aligned: 3 × 2 cells, boundaries on streets (x ±100, z −540): no block split
	if OS.get_environment("IRIS_TALLCORE_CELL") != "": k.cell = float(OS.get_environment("IRIS_TALLCORE_CELL"))   # A/B only
	if OS.get_environment("IRIS_TALLCORE_ONECELL") == "1":
		k.vis_end = 0.0; k.cell = 2000.0; k.cell_origin = Vector3(-1000.0, 0.0, -1500.0)
	g = Kit.new(big, nm + "Ground", "stone", false); g.vis_end = 480.0
	tr = Kit.new(big, nm + "Trees", "stone", false); tr.vis_end = 480.0
	st = Kit.new(big, nm + "StreetTrees", "stone", false); st.vis_end = 0.0; st.cell = 4000.0; st.cell_origin = Vector3(-2000.0, 0.0, -2500.0)
	ph = Kit.new(big, nm + "Residence", "stone", false); ph.vis_end = 480.0; ph.cell = 4000.0; ph.cell_origin = Vector3(-2000.0, 0.0, -2500.0)
	ph.root.set_meta("no_standin", true)   # never a skyline-stand-in source: a linked source hides whenever its ground-centred stand-in
	                                        # cell is past FAR_M − 20 from the camera — i.e. ALWAYS 760 m up (stills: an empty room)
	bk = BKit.new(k); bg = BKit.new(g)
	var first := {}
	for gi in [gr] + more:
		grid = gi
		await _lay(t0)
		if first.is_empty(): first = info
	k.attach_body(); g.attach_body(); tr.attach_body(); st.attach_body(); ph.attach_body()
	var nb := k.flush()
	await _chunk("_tallcore_flush_sky")
	var ng := g.flush() + tr.flush() + st.flush() + ph.flush()
	if not street_trees.is_empty(): _plant_street_trees_later()   # (d7c-street-1115) not awaited: after the cover, like the roof trees
	big.district_info[nm] = {"pieces": k.pieces, "shapes": k.shapes, "batches": nb, "body": k.body}
	big.district_info[nm + "Ground"] = {"pieces": g.pieces, "shapes": g.shapes, "batches": ng, "body": g.body}
	for gi in [gr] + more:
		var inf: Dictionary = big.features[String(gi.feature)]
		inf["ms"] = (Time.get_ticks_usec() - t0) / 1000.0
		inf["batches"] = nb + ng
	grid = gr; info = first
	info["street_trees"] = street_trees                        # (d7c-street-1115) every grid's real trees (the plan; the models: after the cover)
	return first

## one grid's district: its sidewalks, edges, blocks (towers / the square / the Town Hall), skywalks, dressing → features[grid.feature]
func _lay(_t0: int) -> void:
	info = {"area": grid.area, "grid": String(grid.name), "towers": [], "skywalks": [], "sidewalks": [], "blocks": 0, "town_hall": {}, "police": {}, "chunks": [], "dressing": []}
	_sidewalks()
	if grid.south: _edges()
	else: _edge_paving()
	await _chunk("_tallcore_ground")
	Kit.model_mesh(BKit.DOOR_GLB)                              # the kit's door + parts (GLB loads, ~0.2 s the first time — the gallery
	for pid in BKit.PARTS: Kit.model_mesh(BKit.PARTS[pid].glb)  # loads them later anyway): their own chunk, not inside a tower's
	await _chunk("_tallcore_models")
	var tw_by_block := {}
	var n := 0
	for b in blocks(grid):
		var r: Rect2 = b.rect
		info.blocks += 1
		if b.get("square", false):
			_square(r)
			continue
		if b.get("open", false):                               # (oldcityD1b-1114) paved, no kit tower: city_big puts its landmarks on it
			_paving(r, PLAZA)
			continue
		if b.get("civic", false):
			_paving(r, PLAZA_CIVIC)
			_town_hall()
			await _chunk("_tallcore_townhall")
			continue
		n += 1
		if n % 3 == 0: await _chunk("_tallcore_towers")
		_paving(r, PLAZA)
		var spec := spec_for(b)
		var at := tower_at(r, spec)
		var ti: Dictionary = bk.build(spec, at, int(spec.face))
		var t: Dictionary = big._tower(at, Vector3(BKit.FOOTPRINTS[spec.footprint][0], float(ti.roof_y), BKit.FOOTPRINTS[spec.footprint][1]),
			Color(0.3, 0.34, 0.4), "kit_" + String(spec.footprint), String(grid.district))
		t["top"] = float(ti.top_y); t["roof"] = float(ti.roof_y); t["face"] = int(spec.face)
		if int(spec.face) % 2 == 1: t.s = Vector3(t.s.z, t.s.y, t.s.x)
		info.towers.append({"c": at, "roof": float(ti.roof_y), "top": float(ti.top_y), "spec": spec, "tiers": ti.tiers, "block": r})
		tw_by_block[Vector2i(int(b.col), int(b.row))] = info.towers.size() - 1
		if spec.police: _police(at, ti)
		_block_dressing(r, at, spec)
	if grid.south: _skywalks(tw_by_block)
	if OS.get_environment("IRIS_NO_DRESS") != "1": _dress()     # (city5b-1114) the seeded street dressing on every sidewalk (=1: off, the A/B)
	await _chunk("_tallcore_towers")
	big.features[String(grid.feature)] = info

## a build chunk ends: city_big books its time + (spread) lets a frame draw — the district is ~5 chunks, not one long freeze
func _chunk(label: String) -> void:
	info.chunks.append(label)
	if big.has_method("_yield"): await big._yield(label)

func _paving(r: Rect2, col: Color) -> void:
	g.box(Vector3(r.get_center().x, 0.05, r.get_center().y), Vector3(r.size.x, 0.1, r.size.y), col, "concrete", true, Basis(), false, 400.0)

## one Finland sidewalk: building-side edge from a to b (a line on the block edge), the road on the n side
func _walk(a: Vector2, b: Vector2, n: Vector2) -> void:
	var L := a.distance_to(b)
	if L < 2.0: return
	var nz := Vector3(n.x, 0, n.y); var x := Vector3.UP.cross(nz)
	var m := (a + b) * 0.5
	bg._xf = Transform3D(Basis(x, Vector3.UP, nz), Vector3(m.x, 0, m.y))
	var sw: Dictionary = bg._sidewalk(Vector2(-L * 0.5, 0.0), L)
	bg._xf = Transform3D()
	info.sidewalks.append({"a": a, "b": b, "n": n, "len": L, "walk_w": sw.walk_w, "lane_w": sw.lane_w, "dashes": sw.dashes})

## every street side: each block's 4 edges (the N/S edges grown over the corners so the corner squares are paved too)
func _sidewalks() -> void:
	for e in grid.get("edge_walks", []): _walk_cut(e[0], e[1], e[2])
	for b in blocks(grid):
		var r: Rect2 = b.rect
		var g := r.grow(WALK_W)
		# north + south edges (the sidewalk's building side on the block edge, the road beyond)
		_walk_cut(Vector2(g.position.x, r.end.y), Vector2(g.end.x, r.end.y), Vector2(0, 1))
		_walk_cut(Vector2(g.end.x, r.position.y), Vector2(g.position.x, r.position.y), Vector2(0, -1))
		_walk_cut(Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.end.y), Vector2(1, 0))
		_walk_cut(Vector2(r.position.x, r.end.y), Vector2(r.position.x, r.position.y), Vector2(-1, 0))

## a sidewalk run minus the bridge flyover's ramp deck (x 68…82, z −575…−672: it rises out of the x 75 street): a run ALONG the
## ramp's sides that would pass under it is dropped, an E–W run across it is split either side
const RAMP_DECK := Rect2(67.5, -672.5, 15.0, 98.0)
func _walk_cut(a: Vector2, b: Vector2, n: Vector2) -> void:
	var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)); var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y))
	var box := Rect2(lo, hi - lo).expand(lo + n * WALK_W).expand(hi + n * WALK_W)
	if not box.intersects(RAMP_DECK):
		_walk(a, b, n); return
	if absf(n.x) > 0.5: return
	var l0 := RAMP_DECK.position.x; var l1 := RAMP_DECK.end.x
	if b.x > a.x:
		if l0 > a.x: _walk(a, Vector2(l0, a.y), n)
		if b.x > l1: _walk(Vector2(l1, a.y), b, n)
	else:
		if a.x > l1: _walk(a, Vector2(l1, a.y), n)
		if l0 > b.x: _walk(Vector2(l0, a.y), b, n)

## the land's edges (x ±318…335, the south strip z −668…−658 and the north strip z −322…−340's north side): paved promenade +
## planters (the land ends there; the outer districts come later)
func _edges() -> void:
	for xr in [[AREA.position.x, NS[0] - CORR], [NS[-1] + CORR, AREA.end.x]]:
		var w: float = xr[1] - xr[0]
		if w > 1.0: _paving(Rect2(xr[0], EW[-1] - CORR, w, EW[0] - EW[-1] + 2.0 * CORR), PLAZA)
	var south := Rect2(AREA.position.x, AREA.position.y, AREA.size.x, EW[-1] - CORR - AREA.position.y)
	if south.size.y > 1.0: _paving(south, PLAZA)
	var north := Rect2(AREA.position.x, EW[0] + CORR, AREA.size.x, AREA.end.y - EW[0] - CORR)
	if north.size.y > 0.5: _paving(north, PLAZA)
	# street trees along the edge promenades (a planter + a canopy every 15 m) — small detail, 220 m class
	for xr in [NS[0] - CORR - 8.0, NS[-1] + CORR + 8.0]:
		var z := EW[-1] - CORR + 6.0
		while z < EW[0] + CORR - 6.0:
			_tree(Vector3(xr, 0, z)); z += 15.0

## (oldcityB-1114) D1's AURELION SQUARE: no tower of its own — Aurelion stands in it and its future base (75 × 75 m, city_big
## AURELION_FUTURE_BASE) is the plaza city_big already paves (clipped to the square under D1: d1_future_plaza). This paves the
## rest of the superblock to the same 0.10 m top, so the square is one surface edge to edge; its 12 m sidewalks run round it
## like every block's (the dressing scatter on them). The circular line's viaduct crosses it 10 m up (its piers stand on it).
func _square(r: Rect2) -> void:
	var rest := [r]
	if big.has_method("d1_future_plaza"): rest = big._rects_minus([r], big.d1_future_plaza())
	for rr in rest:
		if (rr as Rect2).size.x > 0.5 and (rr as Rect2).size.y > 0.5: _paving(rr, PLAZA_CIVIC)
	info["square"] = {"rect": r, "paved": rest}

## (oldcityB-1114) a non-south grid's open edges (D1: the strip west of the x −75 street's west sidewalk, to the viaduct): paved +
## a tree every 15 m down its middle
func _edge_paving() -> void:
	for e in grid.get("edge_paving", []):
		var r: Rect2 = e
		_paving(r, PLAZA)
		var z := r.position.y + 8.0
		while z < r.end.y - 6.0:
			_tree(Vector3(r.get_center().x, 0, z)); z += 15.0

## (t7d2-draws-1118) the planter (and _block_dressing's bench) in the 400 m class like the street dressing's solid pieces: in the 220 m
## class each was a concrete batch of its own per 110 m ground cell (1–5 pieces: 2 single-planter draws 54–65 m from tallcore_civic)
func _tree(p: Vector3) -> void:
	g.box(p + Vector3(0, 0.35, 0), Vector3(1.6, 0.7, 1.6), Color(0.45, 0.44, 0.42, 0.0), "concrete", true, Basis(), false, BKit.VIS_MID)
	if real_trees():                                           # (d7c-street-1115) a REAL tree (TreeKit) on the planter: see _street_tree
		_street_tree(p + Vector3(0, 0.7, 0), PLAZA_SPECIES, 0.0)
		return
	tr.pole(p + Vector3(0, 0.7, 0), p + Vector3(0, 3.4, 0), 0.12, Color(0.3, 0.22, 0.15, 0.0), "concrete", false, false, 220.0)
	tr.box(p + Vector3(0, 4.4, 0), Vector3(3.0, 2.2, 3.0), Color(0.2, 0.38, 0.18, 0.0), "concrete", false, Basis(Vector3.UP, 0.4), false, 220.0)

# ======================================================================== REAL STREET TREES (d7c-street-1115, Zeke VR 11-14 22:43)
## "the new district uses CUBE placeholder trees — swap in the realistic trees we already have". The planters stay (concrete, solid);
## each tree is a TreeKit model (assets/city_trees: Poly Haven CC0, LOD0 ≤ 6k / LOD1 ≤ 1.2k tris + a 4-view impostor) — ONE
## MultiMesh per species × level × cell, never a node per tree. Sidewalks get BROADLEAF (crown base ~2.6 m at street scale: you walk
## under it), the block plazas JACARANDA (a lower, wider crown: a plaza tree). The trunk's collider is a box in the ground body
## (web anchor, can't walk through it); the crown is non-solid like every tree in Lumen. A crown is capped to STREET_CROWN m so it
## stays over its own sidewalk/plaza (unit/street7c_unit ST3: no crown into a tower). PLANTED AFTER THE LOADING COVER like the
## Lumen roof trees (city_lumen.gd _plant_trees_later: the species table needs the model loads, never inside a boot frame); a
## headless build (server / bots / tests) plants none — the colliders + the plan (info.street_trees) are the same everywhere.
## IRIS_BOX_TREES=1 = the old cube crowns (the A/B).
const STREET_SPECIES := "broadleaf"
const PLAZA_SPECIES := "jacaranda"
const STREET_CROWN := 3.4                                       ## m: the widest crown radius a street/plaza tree may have
const TREE_SEED := 7115
const TREE_IMP_END := 220.0                                     ## the impostors stop here (the ground kit's detail class: 220 m)
static func real_trees() -> bool: return OS.get_environment("IRIS_BOX_TREES") != "1"
## the species' table rows the plan needs WITHOUT loading a model (h, crown radius, trunk radius — the .json sidecars)
static func tree_meta(species: String) -> Dictionary:
	var f := FileAccess.open("res://assets/city_trees/tree_%s.json" % species, FileAccess.READ)
	var d: Dictionary = {}
	if f: d = JSON.parse_string(f.get_as_text())
	return {"h": float(d.get("height_m", 9.0)), "crown": float(d.get("crown_radius_m", 4.0)), "trunk": float(d.get("trunk_radius_m_at_1.3m", 0.25)),
		"crown_base": float(d.get("crown_base_height_m", 3.0))}
var _tree_rng := RandomNumberGenerator.new()
var _tree_seeded := false
## one real tree at p (its foot: the planter's top): the plan entry + the trunk collider; the model goes in at _plant_street_trees
func _street_tree(p: Vector3, species: String, yaw_hint: float) -> void:
	if not _tree_seeded: _tree_rng.seed = TREE_SEED; _tree_seeded = true
	var m := tree_meta(species)
	var s := _tree_rng.randf_range(0.6, 0.72)
	s = minf(s, STREET_CROWN / maxf(float(m.crown), 0.1))
	var yaw := yaw_hint + _tree_rng.randf() * TAU
	var th: float = float(m.h) * 0.4 * s; var tw: float = maxf(float(m.trunk) * s * 2.0, 0.2)
	g.add_box_shape(p + Vector3(0, th * 0.5, 0), Vector3(tw, th, tw))
	street_trees.append({"at": p, "species": species, "s": s, "yaw": yaw, "crown": float(m.crown) * s, "h": float(m.h) * s, "crown_base": float(m.crown_base) * s, "trunk": tw})
var street_trees: Array = []                                    ## [{at, species, s, yaw, crown (m), h, crown_base, trunk}] — every grid's
var street_trees_planted := false

## the models (a player: after the cover; never on a headless build). One TreeKit node for the whole district (its MultiMeshes are
## per species × level × cell — TreeKit.LVL_CELL), impostors capped at TREE_IMP_END like the dressing's detail class
func _plant_street_trees_later() -> void:
	if street_trees.is_empty() or DisplayServer.get_name() == "headless": street_trees_planted = true; return
	var tree := big.get_tree() if big and big.is_inside_tree() else null
	if tree == null: _plant_street_trees(); return
	LoadGate.hold("street_trees", "street trees")
	TreeKit.prefetch()
	await TreeKit.warm_species(tree)
	while not TreeKit.species_ready(): await tree.create_timer(0.25).timeout
	if is_instance_valid(big) and is_instance_valid(g.root):
		var t0 := Time.get_ticks_usec(); _plant_street_trees()
		print("[city] tall core street trees planted: %d trees, %.1f ms" % [street_trees.size(), (Time.get_ticks_usec() - t0) / 1000.0])
	LoadGate.release("street_trees")

func _plant_street_trees() -> void:
	street_trees_planted = true
	if street_trees.is_empty() or DisplayServer.get_name() == "headless": return
	var tk := Node3D.new(); tk.set_script(TreeKit); tk.name = "StreetTreesReal"; g.root.add_child(tk)
	var sp: Array = TreeKit.species()
	var idx := {}
	for i in sp.size(): idx[String(sp[i].name)] = i
	for t in street_trees:
		var i: int = int(idx.get(String(t.species), idx.get(STREET_SPECIES, 0)))
		tk._add(i, t.at, float(t.yaw), float(t.s), false)       # (the trunk colliders are in the ground body already)
	tk._flush()
	for c in tk.get_children():
		if c is GeometryInstance3D and (c as GeometryInstance3D).visibility_range_end > TREE_IMP_END:
			(c as GeometryInstance3D).visibility_range_end = TREE_IMP_END

## a block's plaza: planters + benches + a lamp pair on the open side (the tower's back plaza)
func _block_dressing(r: Rect2, at: Vector3, spec: Dictionary) -> void:
	var back_z := r.position.y + 6.0 if int(spec.face) == 0 else r.end.y - 6.0
	if int(spec.face) % 2 == 1: return
	if absf(back_z - at.z) < 20.0: return
	for sx in [-1.0, 1.0]:
		_tree(Vector3(r.get_center().x + sx * (r.size.x * 0.5 - 4.0), 0, back_z))
	g.box(Vector3(r.get_center().x, 0.25, back_z), Vector3(6.0, 0.5, 0.6), Color(0.35, 0.28, 0.2, 0.0), "concrete", true, Basis(), false, BKit.VIS_MID)   # a bench (400 m class: see _tree)

## glass skywalks (DK-38) across the N–S streets between facing towers of the same row: the two faces' straight lateral line,
## floor ≥ SKYWALK_MIN_Y, below both towers' first setback; every 2nd street, rows 0 + 2 (a pattern, not a web)
func _skywalks(by: Dictionary) -> void:
	var pairs := [[0, 0], [2, 0], [5, 0], [0, 2], [3, 2], [6, 2]]
	for p in pairs:
		var col: int = p[0]; var row: int = p[1]
		if not (by.has(Vector2i(col, row)) and by.has(Vector2i(col + 1, row))): continue
		var A: Dictionary = info.towers[by[Vector2i(col, row)]]; var B: Dictionary = info.towers[by[Vector2i(col + 1, row)]]
		var ca: Vector3 = A.c; var cb: Vector3 = B.c
		var ha := _half_x(A); var hb := _half_x(B)
		var lat := (ca.z + cb.z) * 0.5
		var lim := minf(_first_setback_y(A), _first_setback_y(B)) - 12.0
		var fl := int(ceil(SKYWALK_MIN_Y / BKit.FH)) + (col % 3) * 4
		var y := fl * BKit.FH
		if y > lim: continue
		var pa := Vector3(ca.x + ha, y, lat); var pb := Vector3(cb.x - hb, y, lat)
		if absf(lat - ca.z) > flat_lateral(A) - 2.5 or absf(lat - cb.z) > flat_lateral(B) - 2.5: continue   # on both faces' FLAT part
		# (d7c-street-1115, Zeke VR 11-14 22:41 "a sky bridge he CAN'T WALK INTO" + 23:10/23:11 "every regular city skywalk OPEN TOP"):
		# the SAME open railed module as the supertalls' walks (BKit.skywalk open_top); the Town Hall's stay roofed (distinct)
		var r: Dictionary = BKit.skywalk(k, {"at": pa, "normal": Vector3(1, 0, 0)}, {"at": pb, "normal": Vector3(-1, 0, 0)}, OS.get_environment("IRIS_SKYWALK_ROOF") != "1")
		for e in [[pa, 1.0], [pb, -1.0]]:                     # a lit portal on each face
			var o: Vector3 = e[0] + Vector3(float(e[1]) * 0.3, 0, 0)
			k.box(o + Vector3(0, 3.9, 0), Vector3(0.6, 0.4, 5.0), BKit.GRAPHITE, "steel", false, Basis(), false, 400.0)
			k.box(o + Vector3(0, 3.66, 0), Vector3(0.6, 0.06, 5.0), BKit.CYAN, "neon", false, Basis(), false, 400.0)
		var mid := (pa + pb) * 0.5 + Vector3(0, 1.65, 0)
		big.bridges.append({"at": mid, "size": Vector3(r.len, 4.2, 4.4), "skywalk": true, "tallcore": true})
		info.skywalks.append({"a": pa, "b": pb, "y": y, "floor": fl, "len": r.len, "lateral": r.lateral, "facing": r.facing, "open_top": r.open_top, "w": r.w, "rail_col_h": r.rail_col_h})

## a kit tower's half width along world x / z at its base tier (face turns swap them), its first setback's height
static func _half_x(t: Dictionary) -> float:
	var t0: Dictionary = t.tiers[0]
	return (float(t0.d) if int(t.spec.face) % 2 == 1 else float(t0.w)) * 0.5
static func _first_setback_y(t: Dictionary) -> float:
	return float((t.tiers[0] as Dictionary).f1) * BKit.FH

## the face's flat part along the lateral axis (a chamfer / rounded corner cuts it): how far from the centre a walk may land
static func flat_lateral(t: Dictionary) -> float:
	var t0: Dictionary = t.tiers[0]
	return (float(t0.w) if int(t.spec.face) % 2 == 1 else float(t0.d)) * 0.5 - maxf(float(t0.ch), float(t0.rad))

# ======================================================================== STREET DRESSING (city5b-1114, Zeke 11-14: modular + scattered)
## Zeke's method: ONE of each piece, repeated by a SEEDED RANDOMIZER along every sidewalk (same seed ⇒ the same street on every
## client). Each Finland sidewalk run (building edge a→b, road on n) gets a FURNISHING STRIP in its walking zone's road-side band
## (DRESS_D from the building edge: the 5.2 m clear path stays on the building side, the hoverboard lane + kerb beyond stay clear):
## a LAMP every 4th 6 m slot (regular — lamps aren't random), the other slots a seeded pick: street tree (planter + trunk + crown),
## bench (along the run, seat toward the building), bin, planter box, or nothing. Never within DRESS_END of a run's end (corners
## + crosswalks), never in front of a tower's door (DRESS_DOOR, the valet's car loop wider) or a Town Hall gate. Every piece is a
## shared box/pole in the ground kits' existing batches (no new mesh, no shadow, the 220 m detail class) + a simple box collider.
## dress_plan() is PURE (sidewalks + doors + gates → items): unit/townhall_unit TD1-TD3 rebuild it and check overlap/clearance.
const DRESS_SEED := 1114
const LAMP_GREY := Color(0.2, 0.21, 0.23, 0.0)                ## (one material for the whole street kit: concrete box batches already there)
const DRESS_D := 6.1                                          ## the strip's centre line, m from the building edge (walk zone 0…7)
const DRESS_CLEAR := 5.2                                      ## the clear walking path (building side) nothing may enter
const DRESS_SLOT := 6.0
const DRESS_END := 5.0
const DRESS_DOOR := 9.0
const DRESS_KINDS := {                                        ## footprint along × across the run (m), height
	"lamp": Vector3(0.5, 6.0, 0.5), "tree": Vector3(1.6, 0.7, 1.6), "bench": Vector3(2.0, 0.95, 0.7),
	"bin": Vector3(0.6, 1.0, 0.6), "planter": Vector3(1.8, 0.6, 1.0)}

## the door points of the district's towers ({at: Vector2, r}) + the Town Hall's gates (Vector2)
func _dress_keepouts() -> Array:
	var out := []
	for t in info.towers:
		var r: Rect2 = t.block; var c: Vector3 = t.c
		var p := Vector2(c.x, c.z)
		match int(t.spec.face):
			0: p = Vector2(c.x, r.end.y)
			2: p = Vector2(c.x, r.position.y)
			1: p = Vector2(r.end.x, c.z)
			_: p = Vector2(r.position.x, c.z)
		out.append({"at": p, "r": DRESS_DOOR + (6.0 if str(t.spec.base) == "valet" else 0.0)})
	for g in (info.town_hall as Dictionary).get("gates", []):
		var ga: Vector3 = g.at
		out.append({"at": Vector2(ga.x, ga.z), "r": float(g.half_w) + 6.0})
	# (oldcityB-1114) D1: the circular line's VIADUCT crosses it 10 m up (deck 5 m, a 1.4 m pier every 24 m): no lamp / tree / bench
	# under the deck's edge (a pier may stand anywhere along it) — every 3rd path point inside the district, r 4 m
	if not grid.south and big.get("train_path") != null:
		var a: Rect2 = (grid.area as Rect2).grow(6.0)
		var tp: PackedVector3Array = big.train_path
		for i in range(0, tp.size(), 3):
			var q := Vector2(tp[i].x, tp[i].z)
			if tp[i].y > 2.5 and a.has_point(q): out.append({"at": q, "r": 4.0})
	return out

## PURE: the dressing plan → [{kind, at: Vector3 (ground point), along: Vector2 (unit, the run's direction), n: Vector2, run, d}]
static func dress_plan(sidewalks: Array, keepouts: Array) -> Array:
	var items := []
	var ri := 0
	for sw in sidewalks:
		var a: Vector2 = sw.a; var b: Vector2 = sw.b; var n: Vector2 = sw.n
		var L := a.distance_to(b)
		var u := (b - a) / maxf(L, 1e-4)
		var rng := RandomNumberGenerator.new(); rng.seed = hash([DRESS_SEED, snappedf(a.x, 0.1), snappedf(a.y, 0.1), snappedf(b.x, 0.1), snappedf(b.y, 0.1)])
		var slot := 0
		var s := DRESS_END + DRESS_SLOT * 0.5
		while s <= L - DRESS_END - DRESS_SLOT * 0.5 + 0.01:
			var p := a + u * s + n * DRESS_D
			var kind := ""
			if slot % 4 == 1: kind = "lamp"
			else:
				var x := rng.randf()
				kind = "tree" if x < 0.34 else ("bench" if x < 0.54 else ("bin" if x < 0.64 else ("planter" if x < 0.8 else "")))
			var blocked := false
			for ko in keepouts:
				if p.distance_to(ko.at) < float(ko.r): blocked = true; break
			if kind != "" and not blocked:
				items.append({"kind": kind, "at": Vector3(p.x, 0.16, p.y), "along": u, "n": n, "run": ri, "d": DRESS_D})
			s += DRESS_SLOT; slot += 1
		ri += 1
	return items

## an item's axis-aligned footprint box (for the guards): along/across from its kind, turned to the run
static func dress_aabb(it: Dictionary) -> AABB:
	var sz: Vector3 = DRESS_KINDS[it.kind]
	var u: Vector2 = it.along
	var ex := absf(u.x) * sz.x + absf(u.y) * sz.z; var ez := absf(u.y) * sz.x + absf(u.x) * sz.z
	var at: Vector3 = it.at
	return AABB(Vector3(at.x - ex * 0.5, at.y, at.z - ez * 0.5), Vector3(ex, sz.y, ez))

func _dress() -> void:
	info["dress_keepouts"] = _dress_keepouts()
	var items := dress_plan(info.sidewalks, info.dress_keepouts)
	# RENDER COST (measured: the first version in the 220 m class cost +28 draws at tallcore_civic, +22 at tallcore_street — a new
	# batch per 110 m ground cell): every solid piece goes in the ground kit's 400 m concrete batch the sidewalk slabs already draw,
	# the lit heads in the studs' 400 m neon batch, the greenery in ONE district-wide batch (st) ⇒ ~1 extra draw anywhere
	var V := BKit.VIS_MID
	for it in items:
		var at: Vector3 = it.at; var u: Vector2 = it.along; var n: Vector2 = it.n
		var bas := Basis(Vector3(u.x, 0, u.y), Vector3.UP, Vector3(n.x, 0, n.y))   # x along the run, z toward the road
		match str(it.kind):
			"lamp":
				g.box(at + Vector3(0, 0.15, 0), Vector3(0.5, 0.3, 0.5), LAMP_GREY, "concrete", true, Basis(), false, V)
				g.box(at + Vector3(0, 3.0, 0), Vector3(0.16, 5.8, 0.16), LAMP_GREY, "concrete", true, Basis(), false, V)
				g.box(at + Vector3(0, 5.9, 0) - Vector3(n.x, 0, n.y) * 0.5, Vector3(0.4, 0.2, 1.2), BKit.WARM, "neon", false, bas, false, V)
			"tree":
				g.box(at + Vector3(0, 0.35, 0), Vector3(1.6, 0.7, 1.6), Color(0.45, 0.44, 0.42, 0.0), "concrete", true, Basis(), false, V)
				if real_trees(): _street_tree(at + Vector3(0, 0.7, 0), STREET_SPECIES, 0.0)   # (d7c-street-1115) a real tree, not a cube
				else:
					g.box(at + Vector3(0, 2.05, 0), Vector3(0.24, 2.7, 0.24), Color(0.3, 0.22, 0.15, 0.0), "concrete", true, Basis(), false, V)
					st.box(at + Vector3(0, 4.25, 0), Vector3(3.0, 2.2, 3.0), Color(0.2, 0.38, 0.18, 0.0), "concrete", false, Basis(Vector3.UP, 0.4), false, -1.0)
			"bench":
				g.box(at + Vector3(0, 0.45, 0), Vector3(2.0, 0.1, 0.5), Color(0.42, 0.3, 0.2, 0.0), "concrete", true, bas, false, V)
				g.box(at + Vector3(0, 0.2, 0), Vector3(1.8, 0.4, 0.3), LAMP_GREY, "concrete", true, bas, false, V)
				g.box(at + Vector3(0, 0.75, 0) + Vector3(n.x, 0, n.y) * 0.27, Vector3(2.0, 0.5, 0.08), Color(0.42, 0.3, 0.2, 0.0), "concrete", true, bas, false, V)
			"bin":
				g.box(at + Vector3(0, 0.5, 0), Vector3(0.55, 1.0, 0.55), Color(0.2, 0.24, 0.22, 0.0), "concrete", true, bas, false, V)
			"planter":
				g.box(at + Vector3(0, 0.3, 0), Vector3(1.8, 0.6, 1.0), Color(0.45, 0.44, 0.42, 0.0), "concrete", true, bas, false, V)
				st.box(at + Vector3(0, 0.75, 0), Vector3(1.6, 0.3, 0.8), Color(0.22, 0.4, 0.18, 0.0), "concrete", false, bas, false, -1.0)
		info.dressing.append(it)

# ======================================================================== THE POLICE HQ (DK-39)
## the kit tower on block POLICE_BLOCK (chamfer, banded stone, arcade base, antenna roof) + what makes it a station: a blue +
## white LIGHT BAR round the podium, blue lamps either side of the entrance, a SALLY PORT (the vehicle gate) on the side, the
## shield sign over the door, a flying-car POLICE BAY sign at the podium (later: DK-68 sky parking)
func _police(at: Vector3, ti: Dictionary) -> void:
	var bh: float = ti.base_h
	var t0: Dictionary = ti.tiers[0]
	var hw: float = float(t0.w) * 0.5 + 0.35; var hd: float = float(t0.d) * 0.5 + 0.35
	for i in 2:                                                # the light bar: two bands, blue over white
		var y := bh + 0.5 + i * 0.7
		var col := POLICE_BLUE if i == 1 else Color(0.95, 0.97, 1.0)
		k.box(at + Vector3(0, y, hd), Vector3(hw * 2.0, 0.4, 0.2), col, "neon", false, Basis(), false, 400.0)
		k.box(at + Vector3(0, y, -hd), Vector3(hw * 2.0, 0.4, 0.2), col, "neon", false, Basis(), false, 400.0)
		k.box(at + Vector3(hw, y, 0), Vector3(0.2, 0.4, hd * 2.0), col, "neon", false, Basis(), false, 400.0)
		k.box(at + Vector3(-hw, y, 0), Vector3(0.2, 0.4, hd * 2.0), col, "neon", false, Basis(), false, 400.0)
	var front := at + Vector3(-float(t0.d) * 0.5 - 0.4, 0, 0)       # face 3: the frontage is −X (toward the civic plaza)
	for s in [-1.0, 1.0]:                                      # the blue lamps (the station's mark the world over)
		var p := front + Vector3(-3.5, 0, s * 4.5)
		g.pole(p, p + Vector3(0, 3.2, 0), 0.08, BKit.GRAPHITE, "steel", false, false, 220.0)
		g.box(p + Vector3(0, 3.5, 0), Vector3(0.6, 0.7, 0.6), POLICE_BLUE, "neon", false, Basis(), false, 220.0)
	# the EMBLEM over the door: a plain placeholder (blue field, gold rim) + an empty slot node — the emblem itself is Iris's to
	# design (a decal/material): put it on PoliceEmblemSlot (faces −X, the frontage; 2.0 × 2.4 m, info.police.emblem)
	k.box(front + Vector3(-0.3, bh - 2.0, 0), Vector3(0.3, 2.4, 2.0), POLICE_BLUE, "neon", false, Basis(), false, 400.0)
	k.box(front + Vector3(-0.4, bh - 2.0, 0), Vector3(0.2, 1.4, 1.1), GOLD, "neon", false, Basis(), false, 400.0)
	var em := Node3D.new(); em.name = "PoliceEmblemSlot"; em.position = front + Vector3(-0.52, bh - 2.0, 0); em.rotation = Vector3(0, -PI * 0.5, 0)
	em.set_meta("size", Vector2(2.0, 2.4)); em.set_meta("placeholder", false); em.set_meta("emblem", EMBLEM_POLICE)   # (d7c-look-1115) B: Zeke's pick
	em.set_meta("for", "the Lumen Police emblem (B, the shield crest: assets/police/emblem_police.png)")
	k.root.add_child(em)
	var emb_b: Array = [Transform3D(em.transform.basis * Basis.from_scale(Vector3(1.9, 1.9, 1.0)), em.position)]   # (d7c-look-1115) the slot: 1.9 m square

	# the SALLY PORT: a garage box on the tower's south side with a roll-up door + a red/blue strip
	var sp := at + Vector3(0, 0, -float(t0.d) * 0.5 - 5.0)
	k.box(sp + Vector3(0, 3.0, 0), Vector3(14.0, 6.0, 10.0), Color(0.78, 0.8, 0.84, 0.0), "concrete", true, Basis(), true, -1.0)
	g.box(sp + Vector3(0, 2.4, -5.02), Vector3(8.0, 4.8, 0.1), Color(0.25, 0.27, 0.3, 0.0), "steel", false, Basis(), false, 220.0)
	g.box(sp + Vector3(0, 5.2, -5.08), Vector3(9.0, 0.3, 0.1), POLICE_BLUE, "neon", false, Basis(), false, 220.0)
	# (d7c-vert-1115) the sally port's ROOF = the HQ's upper PARKING DECK (Zeke 11-14 22:44: "the upper parking decks should have
	# stuff — police cars parked there … a group of ~3 always parked"): a solid 1 m parapet round the 14 × 10 m roof, white bay
	# lines, DECK_CARS police cars nose-in (static, never move). Kit boxes in the batches already there (concrete / neon).
	var deck_y := sp.y + 6.0
	for s5: float in [-1.0, 1.0]:
		k.box(sp + Vector3(s5 * 6.9, 6.5, 0), Vector3(0.2, 1.0, 10.0), Color(0.78, 0.8, 0.84, 0.0), "concrete", true, Basis(), false, -1.0)
		k.box(sp + Vector3(0, 6.5, s5 * 4.9), Vector3(13.6, 1.0, 0.2), Color(0.78, 0.8, 0.84, 0.0), "concrete", true, Basis(), false, -1.0)
		g.box(sp + Vector3(s5 * DECK_PITCH * 0.5, 6.01, 0), Vector3(0.12, 0.02, 5.6), Color(0.9, 0.92, 0.95), "neon", false, Basis(), false, 220.0)
	var lb := Label3D.new(); lb.text = "LUMEN POLICE\nHEADQUARTERS"; lb.font_size = 120; lb.outline_size = 16; lb.pixel_size = 0.012
	TextBoard.board(lb); lb.modulate = Color(0.75, 0.85, 1.0); lb.visibility_range_end = 260.0
	lb.position = front + Vector3(-0.6, bh + 3.2, 0); lb.rotation = Vector3(0, -PI * 0.5, 0)
	k.root.add_child(lb)
	# (d7c-look-1115) B either side of the sign: measured off the text (+ its backing's margin + 0.4 m), inside the flat face
	# (chamfer 26 − 2 × 5 ⇒ ±8 m); too wide ⇒ one emblem centred above the sign instead
	var sign_hw := TextBoard.text_size(lb).x * 0.5 + lb.font_size * lb.pixel_size * 0.5 + 0.4
	var ES := 2.2
	if sign_hw + ES <= float(t0.d) * 0.5 - 5.0:
		for s3: float in [-1.0, 1.0]: emb_b.append(Transform3D(em.transform.basis * Basis.from_scale(Vector3(ES, ES, 1.0)), front + Vector3(-0.6, bh + 3.2, s3 * (sign_hw + ES * 0.5))))
	else:
		emb_b.append(Transform3D(em.transform.basis * Basis.from_scale(Vector3(ES, ES, 1.0)), front + Vector3(-0.6, bh + 3.2 + TextBoard.text_size(lb).y * 0.5 + ES * 0.5 + 0.4, 0)))
	# PARKED POLICE CARS (Zeke 22:44: "somewhere for them to actually park"): a row on the north side, two nose-in by the sally
	# port — real car models (city_cars, CC-BY) with a blue/red light bar each; + the AIR UNIT hangar (Zeke 22:46: the garage the
	# flying police car comes out of): an open bay on the south side, the flycar parked on its lit pad. (The door opening + the
	# car flying out on patrol = the next step: the flycar is a parked model for now.)
	var hd2 := float(t0.d) * 0.5
	var parked := []
	for i in 4: parked.append([["police_suv", "charger"][i % 2], at + Vector3(-10.5 + i * 6.5, 0, hd2 + 9.0), PI * 0.5])
	for i in 2: parked.append([["charger", "police_suv"][i], at + Vector3(-12.5 + i * 3.4, 0, -hd2 - 10.0), 0.0])
	for i in DECK_CARS: parked.append([["police_suv", "charger", "police_suv"][i % 3], Vector3(sp.x + (i - (DECK_CARS - 1) * 0.5) * DECK_PITCH, deck_y, sp.z), 0.0])   # (d7c-vert) the roof deck
	var hg := at + Vector3(14.5, 0, -hd2 - 7.5)                     # the AIR UNIT hangar (x 9.5…19.5 off the tower's centre)
	var HG := Vector3(10.0, 6.0, 8.0)
	k.box(hg + Vector3(0, HG.y + 0.2, 0), Vector3(HG.x, 0.4, HG.z), Color(0.78, 0.8, 0.84, 0.0), "concrete", true, Basis(), true, -1.0)   # roof
	k.box(hg + Vector3(0, HG.y * 0.5, HG.z * 0.5 - 0.2), Vector3(HG.x, HG.y, 0.4), Color(0.78, 0.8, 0.84, 0.0), "concrete", true, Basis(), true, -1.0)   # back (tower side)
	for sx: float in [-1.0, 1.0]:
		k.box(hg + Vector3(sx * (HG.x * 0.5 - 0.2), HG.y * 0.5, 0), Vector3(0.4, HG.y, HG.z), Color(0.78, 0.8, 0.84, 0.0), "concrete", true, Basis(), true, -1.0)
	g.box(hg + Vector3(0, HG.y - 0.6, -HG.z * 0.5 + 0.1), Vector3(HG.x - 0.8, 1.2, 0.12), Color(0.25, 0.27, 0.3, 0.0), "steel", false, Basis(), false, 220.0)   # the roll-up door, UP
	g.box(hg + Vector3(0, HG.y + 0.7, -HG.z * 0.5 - 0.05), Vector3(HG.x, 0.3, 0.1), POLICE_BLUE, "neon", false, Basis(), false, 220.0)
	for e in 4:                                                     # the hover pad's square lit frame (box: the neon batch already there)
		var ex := Vector3(2.6, 0, 0).rotated(Vector3.UP, PI * 0.5 * e)
		g.box(hg + Vector3(0, 0.14, 0.4) + ex, (Vector3(0.15, 0.04, 5.35) if e % 2 == 0 else Vector3(5.35, 0.04, 0.15)), POLICE_BLUE, "neon", false, Basis(), false, 220.0)
	# (d7c-vert-1115) the parked flycar IS Zeke's police flying car (props/flycars/police.glb, the one on patrol — was a street
	# charger stand-in), hovering FLYCAR_HOVER m over its pad, its serial on both flanks (flycar_fx.serial_labels), a collider box
	var fly_at := hg + Vector3(0, FLYCAR_HOVER, 0.4)
	parked.append([FLYCAR, fly_at, 0.0, "flycar"])
	var fly := ParkedModel.new(); fly.name = "PoliceFlycarParked"; fly.path = FLYCAR_GLB; fly.serial = FlycarFX.SERIAL_HANGAR; fly.vis = 120.0
	fly.position = fly_at; k.root.add_child(fly)
	k.add_box_shape(fly_at + Vector3(0, FLYCAR_BOX.y * 0.5, 0), FLYCAR_BOX)
	var lb2 := Label3D.new(); lb2.text = "AIR UNIT · SKY PATROL"; lb2.font_size = 64; lb2.pixel_size = 0.01; lb2.outline_size = 0
	TextBoard.board(lb2); lb2.modulate = Color(0.75, 0.85, 1.0); lb2.visibility_range_end = 120.0
	lb2.position = hg + Vector3(0, HG.y + 1.4, -HG.z * 0.5 - 0.1); lb2.rotation = Vector3(0, PI, 0)
	k.root.add_child(lb2)
	var bars := []
	# C: on the hangar's back wall facing out through the open door (2.4 m) + over its AIR UNIT sign (1.6 m) — quad +Z turned to −Z
	var emb_c: Array = [Transform3D(Basis(Vector3.UP, PI) * Basis.from_scale(Vector3(2.4, 2.4, 1.0)), hg + Vector3(0, 3.4, HG.z * 0.5 - 0.42)),
		Transform3D(Basis(Vector3.UP, PI) * Basis.from_scale(Vector3(1.6, 1.6, 1.0)), hg + Vector3(0, HG.y + 2.6, -HG.z * 0.5 - 0.12))]
	for pc in parked:
		var dr: Array = POLICE_DOOR.get(pc[0], [])                # (d7c-look-1115) the emblem on both front doors: B (C on the flycar)
		for s4: float in ([-1.0, 1.0] if not dr.is_empty() else []):
			var cb := Basis(Vector3.UP, float(pc[2])) * Basis(Vector3.UP, s4 * PI * 0.5)   # quad +Z → the door's outward ±X
			var xf := Transform3D(cb * Basis.from_scale(Vector3(dr[2], dr[2], 1.0)), pc[1] + Basis(Vector3.UP, float(pc[2])) * Vector3(s4 * float(dr[0]), float(dr[1]), float(dr[3]) if dr.size() > 3 else 0.25))
			(emb_c if pc.size() > 3 else emb_b).append(xf)
		var b := Basis(Vector3.UP, float(pc[2]))
		if pc[0] == FLYCAR:                                          # (d7c-vert) the flycar's own lamps/bar live in flycar_fx (the patrol car's)
			bars.append({"model": pc[0], "at": pc[1], "yaw": pc[2], "flycar": true}); continue
		big._car(pc[0], pc[1], pc[2], Color.WHITE, at)              # (rb7d-1117) every HQ car in the HQ's cell: one batch per model
		var hgt: float = big.CAR_MODELS[pc[0]][2]
		for s2: float in [-1.0, 1.0]:
			g.box(pc[1] + b * Vector3(s2 * 0.35, hgt + 0.06, 0.15), Vector3(0.62, 0.14, 0.26), Color(0.1, 0.25, 1.0) if s2 < 0.0 else Color(1.0, 0.1, 0.1), "neon", false, b, false, 220.0)
		bars.append({"model": pc[0], "at": pc[1], "yaw": pc[2], "flycar": pc.size() > 3})
	var mb := _emblem_mm(EMBLEM_POLICE, emb_b, 160.0, "PoliceEmblemsB")
	var mc := _emblem_mm(EMBLEM_AIR, emb_c, 120.0, "PoliceEmblemsC")
	info.police = {"at": at, "front": front, "sally_port": sp, "roof": float(ti.roof_y), "top": float(ti.top_y), "cards": ti.get("cards", []),
		"civic": ti.get("civic", ""), "parked": bars, "hangar": {"at": hg, "size": HG, "flycar": {"at": fly_at, "box": FLYCAR_BOX, "serial": FlycarFX.SERIAL_HANGAR}},
		"deck": {"y": deck_y, "at": sp, "size": Vector2(14.0, 10.0), "cars": DECK_CARS}, "emblem": {"node": "PoliceEmblemSlot", "at": em.position}, "sign_hw": sign_hw,
		"emblems": {"B": {"tex": EMBLEM_POLICE, "ok": mb != null, "xf": emb_b}, "C": {"tex": EMBLEM_AIR, "ok": mc != null, "xf": emb_c}}}

## (d7c-look-1115) THE POLICE EMBLEMS (Zeke 11-15 picked Iris's designs): B the shield crest = all police, C hex + wings = the AIR
## UNIT. ONE-FILE SWAP: overwrite the PNG (assets/police/SOURCE.md). Front doors measured off the GLBs (python, the mesh's |x| at
## |z| < 0.5): police_suv door skin x 0.96–0.99 m at y 0.6–1.2; charger 0.94–0.95 m at y 0.5–1.0 — [x, y, emblem size]
const EMBLEM_POLICE := "res://assets/police/emblem_police.png"
const EMBLEM_AIR := "res://assets/police/emblem_air.png"
## (d7c-vert-1115) + Zeke's police FLYCAR (props/flycars/police.glb, trimesh rays: the flank x 0.81–0.82 m at y 0.55–0.7, z −0.6…0.6)
## — [x, y, size, z]: C ahead of the middle (z −0.45), the serial behind it (flycar_fx.SERIAL_AT)
const POLICE_DOOR := {"police_suv": [1.0, 0.95, 0.5], "charger": [0.96, 0.78, 0.44], "police_flycar": [0.83, 0.68, 0.34, -0.45]}
const FLYCAR := "police_flycar"
const FLYCAR_GLB := "res://props/flycars/police.glb"
const FLYCAR_HOVER := 0.3                                     ## m over the hangar floor (its pad frame tops out at 0.16 m)
const FLYCAR_BOX := Vector3(3.6, 1.1, 4.9)                    ## its collider (the glb: 3.97 × 1.21 × 5.0 m incl. the thruster pods)
const DECK_CARS := 3                                          ## police cars on the sally port's roof deck (Zeke: "~3 always parked")
const DECK_PITCH := 4.5                                       ## m between them (cars ≤ 2.28 m wide: ≥ 2.2 m to open a door)
const FlycarFX := preload("res://scripts/flycar_fx.gd")
const ParkedModel := preload("res://scripts/kit/parked_model.gd")
static var _emblem_mats := {}
## one emblem texture at many places = ONE MultiMesh (one draw), a unit quad facing +Z per transform (scaled to size), lit,
## alpha-scissored, a faint glow so it reads at night; no shadows, drawn ≤ vis m; never a stand-in source. null if the PNG won't load
func _emblem_mm(path: String, xforms: Array, vis: float, nm: String) -> MultiMeshInstance3D:
	var tex = load(path) if ResourceLoader.exists(path) else null
	if not tex is Texture2D: push_warning("[tallcore] emblem %s did not load" % path); return null
	if not _emblem_mats.has(path):
		var m := StandardMaterial3D.new(); m.albedo_texture = tex
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; m.alpha_scissor_threshold = 0.5
		m.emission_enabled = true; m.emission_texture = tex; m.emission_energy_multiplier = 0.35
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC; m.roughness = 0.4
		_emblem_mats[path] = m
	var q := QuadMesh.new(); q.size = Vector2.ONE; q.material = _emblem_mats[path]
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = q; mm.instance_count = xforms.size()
	for i in xforms.size(): mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm; mmi.name = nm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = vis; mmi.visibility_range_end_margin = 8.0
	mmi.set_meta("no_standin", true); mmi.set_meta("emblem", path)
	k.root.add_child(mmi)
	return mmi

# ======================================================================== THE TOWN HALL (DK-39)
## "where the laws are made, near the center: the MOST intricate/interesting shape, very tall AND very large" (Zeke 11-07) +
## his 11-13 VR walk-through (city5b-1114): GRAND + HUGE, the seat of HOUSE VOSS — it must read as DIFFERENT from every sci-fi
## tower in Lumen: OLD STONE, medieval-looking (the function is modern government — NO throne room); NOT as tall as Aurelion
## but its ground LOBBY ~4× AURELION'S (stage_tower.gd LOT 25 × 25 = 625 m² ⇒ this hall's lobby 44 × 60 = 2,640 m², 4.2×);
## a GATED compound with GUARD POSTS (empty: Zeke may model the guards); GRAND, SYMMETRICAL FRONT + BACK entrances with grand
## connectors (built once, mirrored); HOLOGRAM STATUES at the front — walking up to the entrance JOHN VOSS (the founder) on
## your RIGHT, the CURRENT RULER (Abel Voss) on your LEFT (the left one changes with each ruler). Zeke makes the two figures
## himself: the pedestals carry a projector + a placeholder glow + a "StatueSlot_*" node where his model goes.
## On the civic superblock, centred on it (City-local (0, −440)), long axis N–S on Lumen Avenue's line, front = north (+Z,
## toward Aurelion), back = south:
##   PLINTH         3 stone steps, 80 × 112 m
##   THE GREAT HALL a 68 × 100 × 30 m sandstone block (punched windows) — crenellated roof, buttresses, 4 corner turrets; inside
##                  THE GRAND LOBBY 44 × 60 m, 24 m tall: two rows of stone piers with pointed arches, three gold chandelier
##                  rings, Voss-red banners between the windows, a red runner door to door, the House seal in gold on the floor
##   PORTALS        front + back: a 14 × 18 m doorway through the 20 m wall (a vaulted passage), flanked by two towers, a
##                  pointed gold-lit arch over it
##   THE HEIGHTS    (kept from tallcore-1112, now stone) four branch towers on the roof's diagonals, tiers turned 22.5° in
##                  turn (560–680 m roofs), the twisted spine to 760 m, the gold HALO, the spire to 840 m (81 % of Aurelion),
##                  glass bridges branch → spine at 260 / 420 / 560 m, the chamber dome on the roof
##   PROCESSIONAL   front + back: a reflecting pool on the axis between two colonnades (columns + lintels) to the gate
##   COMPOUND       a stone wall round the superblock (inside its sidewalks), grand gates N + S (piers + an arch), side gates
##                  E + W where the z −440 streets T into it; GUARD POSTS: 2 sentry booths at each grand gate, 2 at each side
##                  gate — empty, a standing spot each (info.town_hall.guard_posts)
## Every freestanding piece is registered in info.town_hall.parts ({name, kind, aabb}) — unit/townhall_unit checks no two
## overlap (Zeke's class rule: nothing spawns inside anything) + the lobby ≥ 4× Aurelion's + the statue sides + the symmetry.
const TH_PLINTH := Vector2(80.0, 112.0)                       ## x, z
const TH_HALL := Vector3(68.0, 30.0, 100.0)                   ## the great hall block: x, height, z
const TH_PODIUM := 68.0                                       ## (compat: the old octagon's width key — now the hall's x)
const TH_PODIUM_H := 30.0
const TH_LOBBY := Vector3(44.0, 24.0, 60.0)                   ## the grand lobby (clear): x, height, z
const TH_DOOR := Vector2(14.0, 18.0)                          ## each portal's opening: width, height
const AUR_LOBBY_M2 := 625.0                                   ## stage_tower.gd LOT 25 × 25
const TH_BRANCH_W := 20.0
const TH_BRANCH_R := 33.0                                     ## the branch towers' centres off the hall's centre (diagonals)
const TH_BRANCH_TOPS := [560.0, 600.0, 640.0, 680.0]
const TH_SPINE_W := 26.0
const TH_SPINE_TOP := 760.0
const TH_SPIRE_TIP := 840.0
const TH_BRIDGE_Y := [260.0, 420.0, 560.0]
const TH_SIGN_W := 12.5                                       ## the name's width: inside the portal towers' 15 m gap (x ±7.5)
const TH_SIGN_Z := 6.2                                        ## …in front of their fronts (hz + 2 + 3.5 = hz + 5.5)
const STONE := Color(0.82, 0.8, 0.75, 0.0)
const HALL_STONE := Color(0.66, 0.56, 0.42, Kit.STYLE_OLDSTONE)   ## sandstone, tall lancet windows: the old-power look
const CH_SCALE := 4.0                                          ## (d7c-look-1115) the lobby chandeliers: Chandelier 03 is 0.78 × 1.04 m
const CH_TOP := 17.0                                           ## m over the lobby floor: the chandelier's crown (it hangs down from there)
const CH_W := 0.79 * CH_SCALE
const CH_DROP := 1.05 * CH_SCALE
const CH_VIS := 60.0
const HALL_GLASS := HALL_STONE                                ## (compat name)
const VOSS_RED := Color(0.48, 0.06, 0.08, 0.0)
const IRON := Color(0.16, 0.16, 0.17, 0.0)
const MARBLE := Color(0.93, 0.9, 0.85, Kit.SURF_MARBLE)        ## (d7c-look-1115) the lobby floor: polished cream marble (scan: marble_01)
const PIER_STONE := Color(0.8, 0.74, 0.64, Kit.SURF_SANDSTONE)  ## (d7c-look-1115) the lobby piers: dressed sandstone (white_sandstone_blocks_02)
const STATUES := [                                            ## walking up to the FRONT entrance (facing −Z, south): +X = your right
	{"who": "JOHN VOSS", "role": "THE FOUNDER", "side": "right", "x": 18.0},
	{"who": "ABEL VOSS", "role": "RULER OF LUMEN", "side": "left", "x": -18.0},
]

## a freestanding part for the overlap guard (centre, size, axis-aligned)
func _part(nm: String, kind: String, c: Vector3, s: Vector3) -> void:
	info.town_hall.parts.append({"name": nm, "kind": kind, "aabb": AABB(c - s * 0.5, s)})

## a stone box + its part record
func _sbox(nm: String, kind: String, c: Vector3, s: Vector3, col := HALL_STONE, material := "facade", kit: Kit = null) -> void:
	(k if kit == null else kit).box(c, s, col, material, true, Basis(), kit == null, -1.0 if kit == null else 400.0)   # the ground kit: no shadow, the 400 m class (renderbudget)
	if kind != "": _part(nm, kind, c, s)

## (d7c-look-1115) a real MODEL (glTF/GLB) placed at many transforms as ONE MultiMeshInstance3D (all its surfaces in one: a draw per
## material, whatever the count), no shadows, visibility range `vis` — under the kit root, never a skyline-stand-in source.
## The model must be ONE mesh (the Poly Haven / kit convention). null if it can't load (logged).
func _model_mm(path: String, xforms: Array, vis: float, nm: String) -> MultiMeshInstance3D:
	var ps = load(path)
	if not ps is PackedScene: push_warning("[tallcore] model %s did not load" % path); return null
	var inst: Node = (ps as PackedScene).instantiate()
	var mi: MeshInstance3D = inst as MeshInstance3D
	if mi == null:
		var found := inst.find_children("*", "MeshInstance3D", true, false)
		if not found.is_empty(): mi = found[0]
	if mi == null or mi.mesh == null: inst.free(); push_warning("[tallcore] model %s has no mesh" % path); return null
	var mesh: Mesh = mi.mesh
	var base: Transform3D = Transform3D.IDENTITY if mi == inst else mi.transform   # (one level: the glTF root → its mesh node)
	inst.free()
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = mesh; mm.instance_count = xforms.size()
	for i in xforms.size(): mm.set_instance_transform(i, (xforms[i] as Transform3D) * base)
	var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm; mmi.name = nm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = vis; mmi.visibility_range_end_margin = 5.0
	mmi.set_meta("no_standin", true)
	k.root.add_child(mmi)
	return mmi

func _town_hall() -> void:
	var C := TOWN_HALL_AT
	info.town_hall = {"parts": [], "guard_posts": [], "statues": [], "gates": [], "portals": []}
	var hx := TH_HALL.x * 0.5; var hz := TH_HALL.z * 0.5; var H := TH_HALL.y
	var lx := TH_LOBBY.x * 0.5; var lz := TH_LOBBY.z * 0.5
	var dx := TH_DOOR.x * 0.5
	# the plinth: 3 steps (0.5 m each)
	for i in 3:                                                 # (d7c-look-1115) the top step = the lobby floor: polished MARBLE
		var s := Vector3(TH_PLINTH.x - i * 3.0, 0.5, TH_PLINTH.y - i * 3.0)
		k.box(C + Vector3(0, i * 0.5 + 0.25, 0), s, MARBLE if i == 2 else STONE, "facade" if i == 2 else "concrete", true, Basis(), false, -1.0)
	var y0 := 1.5
	_part("plinth", "base", C + Vector3(0, 0.75, 0), Vector3(TH_PLINTH.x, 1.5, TH_PLINTH.y))
	# THE GREAT HALL: the walls' masses round the lobby (each a solid box) + the lobby's ceiling slab
	var yc := y0 + H * 0.5
	_hall_west(C, y0, hx, lx, H)                                # (townlobby-1114) the west mass, the COUNCIL CHAMBER carved into it
	_sbox("hall_e", "", C + Vector3((hx + lx) * 0.5, yc, 0), Vector3(hx - lx, H, TH_HALL.z))
	for s: float in [-1.0, 1.0]:
		var zc := s * (hz + lz) * 0.5; var th := hz - lz
		for sx: float in [-1.0, 1.0]:                                   # the portal's jambs
			_sbox("jamb", "", C + Vector3(sx * (dx + lx) * 0.5, yc, zc), Vector3(lx - dx, H, th))
		var lh := H - TH_DOOR.y                                 # the lintel over the passage
		_sbox("lintel", "", C + Vector3(0, y0 + TH_DOOR.y + lh * 0.5, zc), Vector3(TH_DOOR.x, lh, th))
	var ch := H - TH_LOBBY.y                                    # the lobby's ceiling (the roof slab)
	_sbox("ceiling", "", C + Vector3(0, y0 + TH_LOBBY.y + ch * 0.5, 0), Vector3(TH_LOBBY.x, ch, TH_LOBBY.z))
	_part("great_hall", "hall", C + Vector3(0, yc, 0), Vector3(TH_HALL.x, H, TH_HALL.z))
	var roof := y0 + H
	# the roof: a gold cornice line + CRENELLATIONS (merlons every 4 m round the edge, solid: you can stand between them)
	for e in [[Vector3(0, 0, hz), Vector3(1, 0, 0), TH_HALL.x], [Vector3(0, 0, -hz), Vector3(1, 0, 0), TH_HALL.x],
			[Vector3(hx, 0, 0), Vector3(0, 0, 1), TH_HALL.z], [Vector3(-hx, 0, 0), Vector3(0, 0, 1), TH_HALL.z]]:
		var mid: Vector3 = e[0]; var along: Vector3 = e[1]; var L: float = e[2]
		var out := mid.normalized()
		k.box(C + mid + out * 0.15 + Vector3(0, roof - 2.2, 0), along * L + out.abs() * 0.3 + Vector3(0, 0.35, 0), GOLD, "neon", false, Basis(), false, 400.0)
		var n := int(L / 4.0)
		for i in n:
			var p := mid + along * (-L * 0.5 + 2.0 + i * 4.0) - out * 0.5
			k.box(C + p + Vector3(0, roof + 0.75, 0), along * 2.0 + out.abs() * 1.0 + Vector3(0, 1.5, 0), STONE, "concrete", true, Basis(), false, 400.0)
	# BUTTRESSES down the long sides (stepped: a deep foot, a slimmer upper)
	for sx: float in [-1.0, 1.0]:
		for i in 7:
			var z := -hz + 12.5 + i * 12.5
			var p := C + Vector3(sx * (hx + 1.5), 0, z)
			_sbox("buttress", "attached", p + Vector3(0, y0 + 9.0, 0), Vector3(3.0, 18.0, 2.4), STONE, "concrete")
			k.box(p + Vector3(-sx * 0.6, y0 + 23.0, 0), Vector3(1.8, 10.0, 2.0), STONE, "concrete", true, Basis(), true, -1.0)
	# FOUR CORNER TURRETS (round, a gold band + a crenel cap)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var p := C + Vector3(sx * hx, 0, sz * hz)
			k.cyl(p + Vector3(0, y0 + 21.0, 0), 4.5, 42.0, HALL_STONE, "facade_round", true, true, -1.0)
			k.cyl(p + Vector3(0, y0 + 42.75, 0), 5.2, 1.5, STONE, "concrete", true, true, -1.0)
			k.cyl(p + Vector3(0, y0 + 38.0, 0), 4.7, 0.4, GOLD, "neon", false, false, 400.0)
			_part("turret", "attached", p + Vector3(0, y0 + 21.75, 0), Vector3(10.4, 43.5, 10.4))
	# THE GRAND LOBBY (inside): piers + pointed arches, chandeliers, banners, the runner + the seal
	var fy := y0
	for sx: float in [-1.0, 1.0]:
		var px := sx * 12.0
		var zs := []
		for i in 6: zs.append(-25.0 + i * 10.0)
		for z: float in zs:
			k.cyl(C + Vector3(px, fy + TH_LOBBY.y * 0.5, z), 1.3, TH_LOBBY.y, PIER_STONE, "facade_round", true, true, -1.0)   # (d7c-look) sandstone
			_part("pier", "inner", C + Vector3(px, fy + TH_LOBBY.y * 0.5, z), Vector3(2.6, TH_LOBBY.y, 2.6))
		for i in zs.size() - 1:                                 # the pointed arches between piers (two beams meeting high)
			var a := C + Vector3(px, fy + 16.0, zs[i]); var b := C + Vector3(px, fy + 16.0, zs[i + 1])
			var top := (a + b) * 0.5 + Vector3(0, 5.0, 0)
			k.beam(a, top, 1.2, STONE, "concrete", true, true, -1.0)
			k.beam(top, b, 1.2, STONE, "concrete", true, true, -1.0)
		for z: float in [-25.0, 25.0]:                                 # the end arches across the nave
			var a2 := C + Vector3(-12.0, fy + 16.0, z); var b2 := C + Vector3(12.0, fy + 16.0, z)
			var t2 := (a2 + b2) * 0.5 + Vector3(0, 6.0, 0)
			if sx > 0.0:
				k.beam(a2, t2, 1.2, STONE, "concrete", true, true, -1.0); k.beam(t2, b2, 1.2, STONE, "concrete", true, true, -1.0)
	# three CHANDELIERS (d7c-look-1115, Zeke VR 11-14 22:37 "should look more realistic"): the real Poly Haven Chandelier 03 (CC0,
	# props/chandelier_03/SOURCE.md) ×CH_SCALE on a chain from the ceiling — ONE MultiMesh for all three (2 draws: bronze + glass),
	# no shadows, drawn ≤ CH_VIS m (the civic vantage outside is ~58 m off the nearest). Was: 12 gold beams + 12 lamp boxes a ring.
	var chx: Array = []
	for z: float in [-20.0, 0.0, 20.0]:
		var top := C + Vector3(0, fy + CH_TOP, z)
		chx.append(Transform3D(Basis.from_scale(Vector3.ONE * CH_SCALE), top))
		k.pole(top, C + Vector3(0, fy + TH_LOBBY.y, z), 0.06, IRON, "steel", false, false, -1.0)   # the chain
		_part("chandelier", "inner", top - Vector3(0, CH_DROP * 0.5, 0), Vector3(CH_W, CH_DROP, CH_W))
	var chm := _model_mm("res://props/chandelier_03/chandelier_03.gltf", chx, CH_VIS, "TownHallChandeliers")
	info.town_hall["chandeliers"] = {"n": chx.size(), "model": "chandelier_03", "ok": chm != null, "at": chx.map(func(x): return x.origin)}
	for sx: float in [-1.0, 1.0]:                                       # Voss-red banners on the side walls, a gold hem each
		for i in 5:
			var z := -20.0 + i * 10.0
			var p := C + Vector3(sx * (lx - 0.12), fy + 13.0, z)
			k.box(p, Vector3(0.1, 11.0, 3.2), VOSS_RED, "concrete", false, Basis(), false, 400.0)
			k.box(p + Vector3(-sx * 0.02, -5.3, 0), Vector3(0.1, 0.4, 3.2), GOLD, "neon", false, Basis(), false, -1.0)
	# the red runner door to door + the House seal (a gold ring + cross) in the floor (flush, 2 cm: not a step)
	k.box(C + Vector3(0, fy + 0.01, 0), Vector3(6.0, 0.02, TH_HALL.z), VOSS_RED, "concrete", false, Basis(), false, 400.0)
	for i in 16:
		var a0 := TAU * i / 16.0; var a1 := TAU * (i + 1) / 16.0
		k.beam(C + Vector3(cos(a0) * 7.0, fy + 0.02, sin(a0) * 7.0), C + Vector3(cos(a1) * 7.0, fy + 0.02, sin(a1) * 7.0), 0.5, GOLD, "neon", false, false, -1.0, 0.02)
	_lobby_interior(C, fy)                                      # (townlobby-1114) security, information, counters, chamber, lifts
	info.town_hall["lobby"] = {"size": TH_LOBBY, "m2": TH_LOBBY.x * TH_LOBBY.z, "x_aurelion": TH_LOBBY.x * TH_LOBBY.z / AUR_LOBBY_M2,
		"floor_y": fy, "aabb": AABB(C + Vector3(-lx, fy, -lz), Vector3(TH_LOBBY.x, TH_LOBBY.y, TH_LOBBY.z))}
	# THE PORTALS (front + back, mirrored) + the PROCESSIONAL (pool + colonnades) + the GATES + GUARD POSTS
	for s: float in [1.0, -1.0]:
		_entrance(C, s, y0)
	_compound(C)
	# THE STATUES (front only): pedestal + projector + placeholder glow + a slot for Zeke's model
	for st in STATUES:
		var p := C + Vector3(float(st.x), y0, hz + 3.0)
		_sbox("pedestal", "free", p + Vector3(0, 1.5, 0), Vector3(4.0, 3.0, 4.0), STONE, "concrete")
		k.cyl(p + Vector3(0, 3.1, 0), 1.6, 0.2, GOLD, "neon", true, false, 400.0)
		k.cyl(p + Vector3(0, 6.2, 0), 0.9, 6.0, Color(0.32, 0.62, 0.85), "neon", true, false, 400.0)   # the placeholder glow (neon: shares the dome bands' batch — the holo shader was its own draw); SOLID (holes H2: its top was standable — hard light)
		var slot := Node3D.new(); slot.name = "StatueSlot_" + String(st.who).replace(" ", "")
		slot.position = p + Vector3(0, 3.2, 0); slot.rotation = Vector3(0, 0, 0)   # faces +Z: toward the approach
		slot.set_meta("who", st.who); slot.set_meta("role", st.role)
		k.root.add_child(slot)
		var lb := Label3D.new(); lb.text = "%s\n%s" % [st.who, st.role]; lb.font_size = 72; lb.outline_size = 10; lb.pixel_size = 0.01
		TextBoard.board(lb); lb.modulate = Color(1.0, 0.86, 0.5); lb.visibility_range_end = 120.0
		lb.position = p + Vector3(0, 1.6, 2.06)
		k.root.add_child(lb)
		info.town_hall.statues.append({"who": st.who, "role": st.role, "side": st.side, "at": p + Vector3(0, 3.2, 0), "slot": String(slot.name)})
	# FOUR BRANCH TOWERS on the roof's diagonals: tiers of 40 m turned 22.5° in turn, each tier 1 m narrower (now STONE)
	var oct := func(w: float) -> String:                       # an octagon prism mesh key (building_kit's prism, chamfer = w·0.29)
		var cw := w * 0.2929
		BKit.prism(w, w, cw, 0.0)
		return "bk_prism_%.2f_%.2f_%.2f_%.2f" % [w, w, cw, 0.0]
	var octshape := func(c: Vector3, w: float, ya: float, yb: float, yaw: float) -> void:
		var sh := ConvexPolygonShape3D.new(); var pts := PackedVector3Array()
		for p in BKit.ring(w, w, w * 0.2929, 0.0): pts.append(Vector3(p.x, ya, p.y)); pts.append(Vector3(p.x, yb, p.y))
		sh.points = pts
		k._shape(sh, Transform3D(Basis(Vector3.UP, yaw), c))
	# the chamber dome on the roof (stepped stone drums, gold bands; the spine rises through it)
	var dr := [[24.0, 6.0], [20.0, 5.0], [16.0, 4.0], [13.0, 3.0]]
	var y := roof
	for d in dr:
		k.cyl(C + Vector3(0, y + float(d[1]) * 0.5, 0), float(d[0]), float(d[1]), HALL_STONE, "facade_round", true, true, -1.0)
		k.cyl(C + Vector3(0, y + float(d[1]) - 0.2, 0), float(d[0]) + 0.3, 0.4, GOLD, "neon", false, false, 400.0)
		y += float(d[1])
	var branches := []
	for bi in 4:
		var a := PI * 0.25 + PI * 0.5 * bi
		var bc := C + Vector3(cos(a) * TH_BRANCH_R, 0, sin(a) * TH_BRANCH_R)
		var top: float = TH_BRANCH_TOPS[bi]
		var ty := roof
		var tier := 0
		var w := TH_BRANCH_W
		while ty < top - 0.5:
			var h := minf(40.0, top - ty)
			var yaw := (PI / 8.0) * (tier % 2)
			k._add(oct.call(w), "facade", Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(1, h, 1)), bc + Vector3(0, ty, 0)), HALL_STONE, true, -1.0)
			octshape.call(bc, w, ty, ty + h, yaw)
			k._add(oct.call(w + 0.5), "neon", Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(1, 0.4, 1)), bc + Vector3(0, ty + h - 0.6, 0)), GOLD, false, 400.0)
			ty += h; tier += 1
			if tier % 3 == 0: w = maxf(w - 1.0, 16.0)
		k.box(bc + Vector3(0, top + 3.0, 0), Vector3(w * 0.5, 6.0, w * 0.5), Color(0.6, 0.6, 0.62, 0.0), "concrete", true, Basis(), true, -1.0)   # plant room
		k.pole(bc + Vector3(0, top + 6.0, 0), bc + Vector3(0, top + 30.0, 0), 0.4, BKit.GRAPHITE, "steel", true, true, -1.0)
		k.box(bc + Vector3(0, top + 30.5, 0), Vector3(1.0, 1.0, 1.0), Color(1.0, 0.25, 0.12), "neon", false, Basis(), false, -1.0)
		branches.append({"c": bc, "w": w, "roof": top, "top": top + 31.0})
		var t: Dictionary = big._tower(bc, Vector3(TH_BRANCH_W, top + 6.0, TH_BRANCH_W), HALL_STONE, "townhall_branch", "tallcore")
		t["top"] = top + 31.0; t["roof"] = top
	# THE SPINE: the twisted tower from the roof to TH_SPINE_TOP, the halo, the spire
	var sh2 := TH_SPINE_TOP - roof
	k.twisted(C + Vector3(0, roof + sh2 * 0.5, 0), TH_SPINE_W, sh2, 0.0, HALL_STONE)
	var deck := _penthouse(C)                                  # (d7c-hall-1115) the VOSS PENTHOUSE (2 storeys) + its walkable ROOF DECK
	_voss_lift(C, fy)                                          # (d7c-look-1115) the PENTHOUSE EXPRESS: lobby → the residence on foot
	var hy := deck + 3.0
	var HR := 30.0
	for i in 32:                                               # the HALO: 32 lit segments on a 30 m ring over the spine
		var a0 := TAU * i / 32.0; var a1 := TAU * (i + 1) / 32.0
		k.beam(C + Vector3(cos(a0) * HR, hy, sin(a0) * HR), C + Vector3(cos(a1) * HR, hy, sin(a1) * HR), 1.2, GOLD, "neon", true, false, -1.0)   # solid: you can stand on the halo
	for i in 8:                                                # its 8 spokes from the penthouse's roof edge (they used to run from the
		var a := TAU * i / 8.0                                 # spine's centre — through where the residence now is)
		k.beam(C + Vector3(cos(a) * PH_SPOKE_R, deck - 0.6, sin(a) * PH_SPOKE_R), C + Vector3(cos(a) * HR, hy, sin(a) * HR), 0.8, BKit.GRAPHITE, "steel", true, true, -1.0)
	k.pole(C + Vector3(0, deck, 0), C + Vector3(0, TH_SPIRE_TIP, 0), 0.9, BKit.GRAPHITE, "steel", true, true, -1.0)   # the spire from the deck's middle
	k.box(C + Vector3(0, TH_SPIRE_TIP + 0.8, 0), Vector3(1.6, 1.6, 1.6), Color(1.0, 0.25, 0.12), "neon", true, Basis(), false, -1.0)   # the beacon: solid (holes H2, a 1.6 m drop to the spire)
	var st2: Dictionary = big._tower(C, Vector3(TH_HALL.x, TH_SPINE_TOP + 8.0, TH_HALL.z), HALL_STONE, "townhall", "tallcore")
	st2["top"] = TH_SPIRE_TIP; st2["roof"] = deck; st2["pent"] = TH_SPIRE_TIP - TH_SPINE_TOP - 8.0 + 1.0
	# BRIDGES: every branch tower → the spine at three heights (glass, the kit's skywalk piece)
	var bridges_th := []
	for b in branches:
		var bc: Vector3 = b.c
		var dir := (C - bc); dir.y = 0.0; dir = dir.normalized()
		for by in TH_BRIDGE_Y:
			if by > float(b.roof) - 10.0: continue
			var pa := bc + dir * (float(b.w) * 0.5 - 0.5) + Vector3(0, by, 0)
			var pb := C - dir * (TH_SPINE_W * 0.42) + Vector3(0, by, 0)
			var r: Dictionary = BKit.skywalk(k, {"at": pa, "normal": dir}, {"at": pb, "normal": -dir})
			bridges_th.append({"a": pa, "b": pb, "y": by, "len": r.len})
			big.bridges.append({"at": (pa + pb) * 0.5 + Vector3(0, 1.65, 0), "size": Vector3(4.4, 4.2, r.len), "skywalk": true, "tallcore": true})
	# THE NAME (d7c-hall-1115, Zeke 11-14 22:36: "only CITY readable" — the one-line 29 m sign stood BEHIND the portal towers, whose
	# fronts reach hz + 5.5): two lines, sized to the 15 m between the towers, hung in FRONT of them over the arch
	var lb2 := Label3D.new(); lb2.text = "LUMEN\nCITY HALL"; lb2.font_size = 160; lb2.outline_size = 20
	TextBoard.board(lb2); lb2.modulate = Color(1.0, 0.86, 0.5); lb2.visibility_range_end = 320.0
	var tsz := ThemeDB.fallback_font.get_multiline_string_size(lb2.text, HORIZONTAL_ALIGNMENT_CENTER, -1, lb2.font_size)
	lb2.pixel_size = minf(0.02, TH_SIGN_W / maxf(tsz.x, 1.0)); TextBoard.refit(lb2)
	lb2.position = C + Vector3(0, y0 + TH_DOOR.y + 10.5, hz + TH_SIGN_Z)
	k.root.add_child(lb2)
	info.town_hall["sign"] = {"at": lb2.position, "w": tsz.x * lb2.pixel_size, "h": tsz.y * lb2.pixel_size, "text": lb2.text}
	info.town_hall.merge({"at": C, "podium": TH_HALL.x, "podium_h": TH_PODIUM_H, "hall": TH_HALL, "spine_roof": TH_SPINE_TOP,
		"tip": TH_SPIRE_TIP, "branches": branches, "bridges": bridges_th, "plinth": TH_PLINTH, "style": "stone"})

# ======================================================================== THE PENTHOUSE EXPRESS (d7c-look-1115)
## "the penthouse reachable on foot: a real lift from the lobby". A LiftRide (lift_ride.gd — the Spleef lift's measured,
## server-authoritative ride, NOT a teleport; the Lumen Tower car (tower_elevator.gd) is one server state for ONE tower, a copy is a
## bigger job) inside a GLASS SHAFT: a glass cabin on the lobby's west aisle (north of the chamber, south of the elevator bank), its
## shaft rising beside the spine — the column stands VL_R m off the spine's axis, outside its twisting corners at every height
## (26 m square ⇒ 18.4 m) — to the residence's lower floor, then two slow glides round to the SOUTH face and in through the glass
## (the 80°-turned residence's corner is on the shaft's side). A LOBBY ▼ pad inside rides back down. Rides: unit/townhall_unit TL7.
const VL_AT := Vector2(-17.0, 11.6)                           ## the lobby pad (hall-local x, z): 20.6 m off the axis; 1.3 m past the exhibit case (z 7…9)
const VL_W := 2.4                                             ## the shaft's inside (square)
const VL_V := [48.0, 4.0, 4.0]                                ## per-leg peak m/s: the shaft, the glide round, the glide in
const VL_ROUND := Vector3(-8.0, 0, -15.5)                     ## residence-local: outside the south glass (z −12), mid-bay
const VL_LAND := Vector3(-8.0, 0, -9.0)                       ## …where the ride sets you down (clear of the dining set + hearth)
const VL_DOWN := Vector3(-8.0, 0, -6.4)                       ## the LOBBY ▼ pad (2.6 m on: arriving never re-triggers)
const VL_BACK := Vector2(-15.0, 11.6)                         ## the down ride ends here in the lobby, off the pad
const PadLift := preload("res://scripts/kit/pad_lift.gd")
func _voss_lift(C: Vector3, fy: float) -> void:
	var B := Basis(Vector3.UP, Kit.TWIST)
	var P := C + Vector3(0, TH_SPINE_TOP, 0)
	var ph_y := P.y + 0.1                                      # the residence's lower floor top (feet)
	var pad := C + Vector3(VL_AT.x, fy, VL_AT.y) + Vector3(0, 0.05, 0)
	var top := Vector3(pad.x, ph_y, pad.z)
	var rnd := P + B * VL_ROUND; rnd.y = ph_y
	var land := P + B * VL_LAND; land.y = ph_y
	var dn := P + B * VL_DOWN; dn.y = ph_y
	var back := C + Vector3(VL_BACK.x, fy + 0.05, VL_BACK.y)
	var pl := PadLift.new(); pl.name = "PenthouseExpress"
	pl.add("penthouse express up", [pad, top, rnd, land], 0.9, VL_V)
	pl.add("penthouse express down", [dn, land, rnd, top, pad, back], 0.9, [4.0, 4.0, 4.0, VL_V[0], 4.0])   # …down the shaft, off the pad
	k.root.add_child(pl)
	# the lobby CABIN: glass on 3 sides (solid, 3.2 m), open to the aisle (east), a gold frame + floor disc; the SHAFT above it
	var h := VL_W * 0.5 + 0.06
	var cab := C + Vector3(VL_AT.x, fy, VL_AT.y)
	var GL := Color(0.72, 0.84, 0.92)
	k.box(cab + Vector3(-h, 1.6, 0), Vector3(0.08, 3.2, VL_W + 0.04), GL, "glass", true, Basis(), false, 400.0)   # (between the side walls: no coplanar ends)
	for s: float in [-1.0, 1.0]:
		k.box(cab + Vector3(0, 1.6, s * h), Vector3(VL_W + 0.2, 3.2, 0.08), GL, "glass", true, Basis(), false, 400.0)
		k.box(cab + Vector3(h, 1.6, s * h), Vector3(0.14, 3.2, 0.14), GOLD, "neon", false, Basis(), false, 400.0)   # the opening's posts
	for e in 4:                                                # the frame's head: a RING (the rider rises through its middle)
		var ex := Vector3(h, 0, 0).rotated(Vector3.UP, PI * 0.5 * e)
		k.box(cab + Vector3(0, 3.27, 0) + ex, (Vector3(0.14, 0.12, VL_W + 0.26) if e % 2 == 0 else Vector3(VL_W, 0.12, 0.14)), GOLD, "neon", false, Basis(), false, 400.0)
	k.cyl(cab + Vector3(0, 0.02, 0), 0.9, 0.04, GOLD, "neon", false, false, 400.0)                                    # the pad (flush)
	var shaft_h := ph_y + 3.0 - (fy + 3.3)
	k.box(Vector3(cab.x, fy + 3.3 + shaft_h * 0.5, cab.z), Vector3(VL_W, shaft_h, VL_W), GL, "glass", false, Basis(), false, -1.0)   # the shaft (not solid)
	# (int7d-1117, holes H2) the shaft's TOP is a solid glass lid: its top face was a 763 m surface over the hollow shaft (a 725 m drop)
	k.box(Vector3(cab.x, ph_y + 3.0 + 0.03, cab.z), Vector3(VL_W, 0.06, VL_W), GL, "glass", true, Basis(), false, -1.0)
	_sign("PENTHOUSE EXPRESS ▲\nTHE VOSS RESIDENCE · STAND ON THE GOLD DISC", cab + Vector3(h + 0.08, 3.6, 0), PI * 0.5, 30, 30.0)
	# the residence end: the LOBBY ▼ pad + its sign (inside: the residence kit)
	_ph(B, P, VL_DOWN + Vector3(0, 0.12, 0), Vector3(1.6, 0.02, 1.6), GOLD, "neon", false)
	var lb := Label3D.new(); lb.text = "▼ LOBBY\nSTAND ON THE GOLD PAD"; lb.font_size = 40; lb.pixel_size = 0.01; lb.outline_size = 0
	TextBoard.board(lb); lb.modulate = SIGN_INK; lb.visibility_range_end = 25.0
	lb.position = P + B * (VL_DOWN + Vector3(0, 2.4, 0)); lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y   # (read from the landing + the room)
	k.root.add_child(lb)
	info.town_hall["lift"] = {"pad": pad, "top": top, "round": rnd, "land": land, "down": dn, "back": back, "r_axis": Vector2(VL_AT.x, VL_AT.y).length(),
		"up": "penthouse express up", "dn": "penthouse express down", "shaft": [fy + 3.3, ph_y + 3.0], "node": String(pl.name)}

# ======================================================================== THE VOSS PENTHOUSE + ROOF DECK (d7c-hall-1115)
## Zeke 11-14 22:40 (VR, flying up City Hall): "redo the roof more like AURELION's — a roof you can actually BE ON" + the lore: the
## TOP COUPLE OF FLOORS are where the VOSS FAMILY LIVES. The spine's crown box (14 × 8 × 14, solid) is gone; in its place on the
## spine's top (760 m) stands a 2-storey glass-and-stone residence, square to the spine's twisted top (so it reads as the tower's
## last floors), and its roof is a walkable DECK: a stone parapet + a solid glass railing (every railing blocks a body), planters,
## benches, the spire from its middle, the halo + spokes round it. A stair house on the deck (roofed: no hole from above) leads down
## to the upper floor (study + bedrooms), an open stair to the lower floor (living, dining, kitchen). Every piece a kit box in the
## existing batches (stone facade / concrete / glass / neon): ≈ 0 new draws. info.town_hall.penthouse → unit/townhall_unit TP1–TP4.
const PH_W := 24.0                                            ## the residence's footprint (square, inside the spine's 26 m top)
const PH_FH := 4.6                                            ## a storey (floor to floor)
const PH_SLAB := 0.3
const PH_SPOKE_R := 11.5
const PH_RAIL_H := 1.25
const PH_STAIR := {"run": 0.3, "rise": 0.2}                 ## a step: run, max rise
const PH_WOOD := Color(0.42, 0.28, 0.16, Kit.SURF_WOOD)        ## (d7c-look-1115) scanned dark wood (Poly Haven dark_wood, CC0)
const PH_CREAM := Color(0.86, 0.82, 0.74, 0.0)
const PH_TRAV := Color(0.9, 0.86, 0.78, Kit.SURF_TRAVERTINE)   ## (d7c-look-1115) the upper floor: travertine (ambientCG Travertine009, CC0)

## a residence-local box (B = the spine top's turn)
func _ph(B: Basis, P: Vector3, c: Vector3, s: Vector3, col: Color, material := "concrete", solid := true, vis := -1.0) -> void:   # (vis −1: the district class — a 400 m piece 760 m up never drew: its batch is measured from the ground)
	if material == "concrete" and col.a > 0.0 and col.a < Kit.STYLE_OLDSTONE: material = "facade"   # a SURF_* colour = a textured surface
	var inside := material == "concrete" or material == "neon" or (material == "facade" and col.a > 0.0 and col.a < Kit.STYLE_OLDSTONE)   # (d7c-look) + the textured surfaces
	(ph if inside else k).box(P + B * c, s, col, material, solid, B, false, vis)   # the inside → ph (see var ph)

## one straight stair: from floor y0 up `rise_total`, along +z from z0 (residence-local), steps as solid boxes (each a full block
## down to the floor: no gap to fall through under it)
func _ph_stair(B: Basis, P: Vector3, x: float, w: float, z0: float, y0: float, rise_total: float, dirz: float) -> Dictionary:
	var n := int(ceil(rise_total / float(PH_STAIR.rise)))
	var rise := rise_total / n
	var run: float = PH_STAIR.run
	for i in n:
		var top := y0 + rise * (i + 1)
		_ph(B, P, Vector3(x, (y0 + top) * 0.5, z0 + dirz * (run * i + run * 0.5)), Vector3(w, top - y0, run), PH_CREAM, "concrete")
	return {"x": x, "z0": z0, "z1": z0 + dirz * run * n, "y0": y0, "y1": y0 + rise_total, "steps": n}

## a slab (top at y + PH_SLAB) over the whole footprint minus one opening (residence-local x/z rect)
func _ph_slab(B: Basis, P: Vector3, y: float, o: Rect2) -> void:
	var h := PH_W * 0.5; var yc := y + PH_SLAB * 0.5
	_ph(B, P, Vector3(0, yc, (o.position.y - h) * 0.5), Vector3(PH_W, PH_SLAB, o.position.y + h), PH_TRAV, "facade")
	_ph(B, P, Vector3(0, yc, (o.end.y + h) * 0.5), Vector3(PH_W, PH_SLAB, h - o.end.y), PH_TRAV, "facade")
	_ph(B, P, Vector3((o.position.x - h) * 0.5, yc, o.get_center().y), Vector3(o.position.x + h, PH_SLAB, o.size.y), PH_TRAV, "facade")
	_ph(B, P, Vector3((o.end.x + h) * 0.5, yc, o.get_center().y), Vector3(h - o.end.x, PH_SLAB, o.size.y), PH_TRAV, "facade")

func _penthouse(C: Vector3) -> float:
	var B := Basis(Vector3.UP, Kit.TWIST)                      # square to the twisted spine's top (k.twisted yaw 0, turn TWIST)
	var P := C + Vector3(0, TH_SPINE_TOP, 0)
	var h := PH_W * 0.5
	var f1 := 0.0; var f2 := PH_FH; var rf := PH_FH * 2.0           # floor levels (local y): lower, upper, the roof slab's underside
	var deck := rf + PH_SLAB                                       # the roof deck's top
	# the floors + slabs (solid), each slab with its stair's opening: the LOWER stair (f1 → f2) at x 5.2…7.4 runs +z, the UPPER
	# (f2 → the deck) beside it at x 7.6…9.8 runs −z, so you arrive on the upper floor at the north end and turn round onto the next
	_ph(B, P, Vector3(0, 0.05, 0), Vector3(PH_W, 0.1, PH_W), PH_WOOD)                                            # the lower floor (on the spine)
	_ph_slab(B, P, f2 - PH_SLAB, Rect2(5.1, -6.0, 2.4, 7.0))                                                     # the upper floor's slab
	_ph_slab(B, P, rf, Rect2(7.5, -6.6, 2.4, 7.6))                                                               # the roof slab = the deck
	# the walls: stone corner piers + floor bands, glass between (solid glass: you can't walk off a floor)
	for cx: float in [-1.0, 1.0]:
		for cz: float in [-1.0, 1.0]:
			_ph(B, P, Vector3(cx * (h - 0.6), deck * 0.5, cz * (h - 0.6)), Vector3(1.2, deck, 1.2), HALL_STONE, "facade")     # corner pier
	for e in 4:                                                     # glass + bands per face (axis-aligned in residence-local)
		var along_x := e % 2 == 0
		var sgn := 1.0 if e < 2 else -1.0
		var face := Vector3(0, 0, sgn * (h - 0.3)) if along_x else Vector3(sgn * (h - 0.3), 0, 0)
		var size_l := Vector3(PH_W - 2.4, 1.0, 0.12) if along_x else Vector3(0.12, 1.0, PH_W - 2.4)
		for st: float in [f1, f2]:
			var gh := PH_FH - 0.7
			_ph(B, P, face + Vector3(0, st + 0.1 + gh * 0.5, 0), size_l * Vector3(1, gh, 1), Color(0.55, 0.7, 0.8), "glass", true)
			_ph(B, P, face + Vector3(0, st + PH_FH - 0.3, 0), (size_l + (Vector3(0, 0, 0.5) if along_x else Vector3(0.5, 0, 0))) * Vector3(1, 0.6, 1), HALL_STONE, "facade")   # the floor band
		_ph(B, P, face + Vector3(0, f2 - 0.15, 0) + face.normalized() * 0.31, (size_l * Vector3(1, 0, 1) + Vector3(0, 0.12, 0)) + (Vector3(0, 0, 0.02) if along_x else Vector3(0.02, 0, 0)), GOLD, "neon", false)
	# THE ROOF DECK: stone parapet (0.5 m) + a solid glass railing to 1.25 m on it, planters + benches, a VOSS plaque
	for e in 4:
		var along_x := e % 2 == 0
		var sgn := 1.0 if e < 2 else -1.0
		var face := Vector3(0, 0, sgn * (h - 0.3)) if along_x else Vector3(sgn * (h - 0.3), 0, 0)
		var L := Vector3(PH_W, 0, 0.6) if along_x else Vector3(0.6, 0, PH_W)
		_ph(B, P, face + Vector3(0, deck + 0.25, 0), L + Vector3(0, 0.5, 0), HALL_STONE, "facade")
		_ph(B, P, face + Vector3(0, deck + 0.5 + (PH_RAIL_H - 0.5) * 0.5, 0), (Vector3(PH_W, 0, 0.06) if along_x else Vector3(0.06, 0, PH_W)) + Vector3(0, PH_RAIL_H - 0.5, 0), Color(0.75, 0.85, 0.9), "glass", true)
		_ph(B, P, face + Vector3(0, deck + PH_RAIL_H + 0.03, 0), (Vector3(PH_W, 0, 0.12) if along_x else Vector3(0.12, 0, PH_W)) + Vector3(0, 0.06, 0), GOLD, "neon", false)   # the hand rail
	# deck paving (flush) — (int7d-1117, holes H2) in 4 pieces round the roof slab's stair opening (x 7.5…9.9, z −6.6…1.0): one
	# piece over it drew a floor over the hole (a 4.9 m drop onto the upper floor; the stair house roofs it from above)
	var pv := (PH_W - 1.4) * 0.5; var PAVE := Color(0.5, 0.47, 0.42, 0.0)
	var o0 := Vector2(7.5, -6.6); var o1 := Vector2(9.9, 1.0)
	for r: Rect2 in [Rect2(-pv, -pv, o0.x + pv, 2.0 * pv), Rect2(o1.x, -pv, pv - o1.x, 2.0 * pv), Rect2(o0.x, -pv, o1.x - o0.x, o0.y + pv), Rect2(o0.x, o1.y, o1.x - o0.x, pv - o1.y)]:
		if r.size.x > 0.01 and r.size.y > 0.01:
			_ph(B, P, Vector3(r.get_center().x, deck - 0.01, r.get_center().y), Vector3(r.size.x, 0.02, r.size.y), PAVE, "concrete", false)
	for pc: Vector3 in [Vector3(-8.0, 0, 8.0), Vector3(8.0, 0, 8.0), Vector3(-8.0, 0, -8.0)]:
		_ph(B, P, pc + Vector3(0, deck + 0.45, 0), Vector3(2.4, 0.9, 2.4), STONE)                                         # planter
		_ph(B, P, pc + Vector3(0, deck + 1.4, 0), Vector3(2.0, 1.0, 2.0), Color(0.22, 0.42, 0.2, 0.0), "concrete", true)     # its shrub (solid: holes H2 — a 4 m² top)
	for bz: float in [-3.0, 3.0]:
		_ph(B, P, Vector3(-9.0, deck + 0.225, bz), Vector3(0.6, 0.45, 2.4), PH_WOOD)                                          # benches
	# the STAIR HOUSE over the roof opening (roofed: the deck has no hole from above) — its door in the SOUTH wall, where the upper
	# stair arrives
	var hx0 := 7.2; var hx1 := 10.2; var hz0 := -8.4; var hz1 := 1.3
	var hh := 2.8
	_ph(B, P, Vector3((hx0 + hx1) * 0.5, deck + hh + 0.15, (hz0 + hz1) * 0.5), Vector3(hx1 - hx0 + 0.4, 0.3, hz1 - hz0 + 0.4), HALL_STONE, "facade")   # its roof
	_ph(B, P, Vector3(hx0 + 0.15, deck + hh * 0.5, (hz0 + hz1) * 0.5), Vector3(0.3, hh, hz1 - hz0), HALL_STONE, "facade")                          # west wall
	_ph(B, P, Vector3(hx1 - 0.15, deck + hh * 0.5, (hz0 + hz1) * 0.5), Vector3(0.3, hh, hz1 - hz0), HALL_STONE, "facade")                          # east wall
	_ph(B, P, Vector3((hx0 + hx1) * 0.5, deck + hh * 0.5, hz1 - 0.15), Vector3(hx1 - hx0, hh, 0.3), HALL_STONE, "facade")                          # north wall
	_ph(B, P, Vector3((hx0 + hx1) * 0.5, deck + hh - 0.25, hz0 + 0.15), Vector3(hx1 - hx0, 0.5, 0.3), HALL_STONE, "facade")                        # the door's lintel (S)
	# the stairs
	var s_lo := _ph_stair(B, P, 6.3, 2.2, -6.0, f1, f2, 1.0)                      # lower → upper floor (+z)
	var s_up := _ph_stair(B, P, 8.7, 2.2, 0.9, f2, deck - f2, -1.0)               # upper floor → the deck (−z)
	# railings round the upper floor's stair opening (solid glass): its west side + its south end
	_ph(B, P, Vector3(5.05, f2 + 0.6, -2.5), Vector3(0.06, 1.2, 7.0), Color(0.75, 0.85, 0.9), "glass", true)
	_ph(B, P, Vector3(6.3, f2 + 0.6, -6.05), Vector3(2.5, 1.2, 0.06), Color(0.75, 0.85, 0.9), "glass", true)
	# INSIDE: lower = living (sofa ×2 facing a hearth wall), dining (table + 6 chairs), a kitchen counter; upper = the study (desk),
	# two bedrooms (bed + side tables); warm ceiling light strips; Voss-red rugs + a banner
	# (d7c-look-1115) REAL furniture: the project's licensed models (props/furniture/ASSETS.md, CC-BY, credited) on collider-only boxes
	var sofas: Array = []; var chairs: Array = []
	var hit := func(c: Vector3, sz: Vector3) -> void:            # a collider, no visual (the model is the look)
		var bs := BoxShape3D.new(); bs.size = sz; ph._shape(bs, Transform3D(B, P + B * c))
	var sofa := func(c: Vector3, yaw: float) -> void:
		var R2 := Basis(Vector3.UP, yaw)
		sofas.append(Transform3D(B * R2, P + B * c))
		hit.call(c + R2 * Vector3(0, 0.22, 0), (R2 * Vector3(1.94, 0.44, 0.89)).abs())
		hit.call(c + R2 * Vector3(0, 0.6, -0.36), (R2 * Vector3(1.94, 0.6, 0.18)).abs())
	_ph(B, P, Vector3(-4.0, f1 + 0.12, 3.0), Vector3(7.0, 0.02, 5.0), VOSS_RED, "concrete", false)                     # rug
	sofa.call(Vector3(-4.0, f1, 0.8), 0.0)
	sofa.call(Vector3(-4.0, f1, 5.2), PI)
	_ph(B, P, Vector3(-4.0, f1 + 0.22, 3.0), Vector3(1.6, 0.44, 0.9), PH_WOOD)                                          # coffee table
	_ph(B, P, Vector3(-11.2, f1 + 1.4, 3.0), Vector3(0.6, 2.8, 4.0), HALL_STONE, "facade")                             # the hearth wall
	_ph(B, P, Vector3(-10.85, f1 + 0.6, 3.0), Vector3(0.1, 0.6, 2.0), Color(1.0, 0.55, 0.2), "neon", false)            # the fire
	_ph(B, P, Vector3(-4.0, f1 + 0.75, -6.0), Vector3(4.0, 0.08, 1.4), PH_WOOD)                                         # dining table top
	_ph(B, P, Vector3(-4.0, f1 + 0.36, -6.0), Vector3(3.6, 0.72, 0.6), PH_WOOD)                                         # its pedestal
	for cxz in [-5.4, -4.0, -2.6]:
		for cs: float in [-1.0, 1.0]:
			var cc2 := Vector3(cxz, f1, -6.0 + cs * 1.2)                                                               # chairs (model, facing the table)
			chairs.append(Transform3D(B * Basis(Vector3.UP, 0.0 if cs < 0.0 else PI), P + B * cc2))
			hit.call(cc2 + Vector3(0, 0.23, 0), Vector3(0.5, 0.46, 0.5))
	var fm1 := _model_mm("res://props/furniture/couch_grey_midcentury/couch_grey_midcentury.glb", sofas, 40.0, "VossSofas")
	var fm2 := _model_mm("res://props/furniture/chair_dining/chair_dining.glb", chairs, 40.0, "VossChairs")
	info.town_hall["pent_models"] = {"sofas": sofas.size() if fm1 else 0, "chairs": chairs.size() if fm2 else 0}
	_ph(B, P, Vector3(2.0, f1 + 0.47, -10.6), Vector3(7.0, 0.94, 0.7), PH_CREAM)                                        # kitchen run (south wall)
	_ph(B, P, Vector3(2.0, f1 + 0.96, -10.6), Vector3(7.1, 0.04, 0.75), Color(0.15, 0.15, 0.16, 0.0), "concrete", false)
	_ph(B, P, Vector3(2.0, f1 + 0.47, -7.4), Vector3(4.0, 0.94, 1.0), PH_CREAM)                                         # the island
	# upper floor
	_ph(B, P, Vector3(-4.0, f2 + 0.38, -7.5), Vector3(2.4, 0.08, 1.0), PH_WOOD)                                         # study desk
	_ph(B, P, Vector3(-4.0, f2 + 0.18, -7.5), Vector3(2.2, 0.36, 0.8), PH_WOOD)
	_ph(B, P, Vector3(-4.0, f2 + 1.6, -10.9), Vector3(5.0, 3.2, 0.6), PH_WOOD)                                          # bookcase wall
	for bz: float in [2.5, 8.0]:
		_ph(B, P, Vector3(-7.5, f2 + 0.28, bz), Vector3(2.2, 0.56, 2.4), PH_CREAM)                                      # bed
		_ph(B, P, Vector3(-8.75, f2 + 0.7, bz), Vector3(0.3, 1.4, 2.4), PH_WOOD)                                       # headboard
		_ph(B, P, Vector3(-8.2, f2 + 0.3, bz + 1.6), Vector3(0.6, 0.6, 0.5), PH_WOOD)                                  # side table
	_ph(B, P, Vector3(-1.5, f2 + 2.4, 5.25), Vector3(0.2, 4.6 - 0.3, 6.0), PH_CREAM)                                   # the bedrooms' wall
	_ph(B, P, Vector3(-11.85, f2 + 2.4, -2.0), Vector3(0.05, 3.0, 2.0), VOSS_RED, "concrete", false)                   # the House banner (inside the glass)
	for lvl: float in [f1, f2]:
		for lz: float in [-6.0, 0.0, 6.0]:
			_ph(B, P, Vector3(-3.0, lvl + PH_FH - PH_SLAB - 0.05, lz), Vector3(8.0, 0.06, 0.3), BKit.WARM, "neon", false)
	var lb := Label3D.new(); lb.text = "THE VOSS RESIDENCE\nPRIVATE"; lb.font_size = 64; lb.pixel_size = 0.01; lb.outline_size = 0
	TextBoard.board(lb); lb.modulate = SIGN_INK; lb.visibility_range_end = 30.0
	lb.position = P + B * Vector3((hx0 + hx1) * 0.5, deck + hh + 0.75, hz0 - 0.08); lb.rotation = Vector3(0, Kit.TWIST + PI, 0)
	k.root.add_child(lb)
	info.town_hall["penthouse"] = {"at": P, "basis": B, "w": PH_W, "floors": [P.y + f1 + 0.1, P.y + f2], "deck": P.y + deck,
		"rail_h": PH_RAIL_H, "stairs": [s_lo, s_up], "stair_house": {"x": [hx0, hx1], "z": [hz0, hz1]}}
	return P.y + deck

# ======================================================================== THE LOBBY'S WORKING FLOOR (townlobby-1114, DK-39)
## Zeke 11-14: "research what a modern town hall's lobby + layout looks like" → research/townhall_lobby_2026-11-14.md (Seattle,
## Austin, Utrecht Stadskantoor, San Francisco, Boston, the one-stop-lobby halls; court-planning screening guidance). The pattern:
## entry → SECURITY (x-ray belt + walk-through arch per lane, an accessible lane, the EXIT beside the queue, nothing past it
## without screening) → an INFORMATION desk in the view line + DIRECTORY + queue tickets → the PUBLIC COUNTERS (one-stop: permits,
## clerk/records, treasury, resident services; numbered windows, a LOWERED accessible section) with WAITING benches facing them →
## the COUNCIL CHAMBER off the lobby (public gallery) + the ELEVATORS + a civic EXHIBIT. Both portals are real entrances, so the
## floor is z-SYMMETRIC (built once, mirrored — TH4 holds): screening at BOTH ends, the counters down the EAST aisle, the chamber
## (carved into the west wall's mass, _hall_west) + lifts + exhibit down the WEST aisle. Zeke: the compound wall stays, NO statues
## at the back, the Town Hall stays put. Every piece = a primitive box from a repeated module (one lane ×4, one counter bay ×4, one
## bench ×6, one door ×6), batched into the kit's existing batches (no shadows indoors); plain Label3D signs on kit panels, short
## visibility ranges (draw calls: renderbudget tallcore_lobby). info.town_hall.lobby_plan → unit/townhall_unit TL1–TL5.
const LB_LANES := [{"x": 4.0, "w": 1.2}, {"x": 8.0, "w": 1.5, "accessible": true}]   ## each side of the exit lane, per portal
const LB_ARCH_Z := 25.0                                       ## the screening line (|z| from the hall's centre) — the end piers' line
const LB_BAND := Vector2(21.0, 29.0)                          ## the queue rails' |z| span
const LB_EXIT_HALF := 2.6                                     ## the exit lane down the runner (x ±)
const LB_COUNTER_X := 19.9                                    ## the counters' centre line (front face x 19.4; staff side to the wall)
const LB_BAYS := [                                            ## the one-stop counters, front (z+) → back (z−)
	{"z": 15.0, "dept": "PERMITS & LICENSING", "code": "P", "win": "1–3"},
	{"z": 5.0, "dept": "CITY CLERK\nRECORDS & CERTIFICATES", "code": "C", "win": "4–6"},
	{"z": -5.0, "dept": "TREASURY\nPAYMENTS & TAXES", "code": "T", "win": "7–9"},
	{"z": -15.0, "dept": "RESIDENT SERVICES\n& BUSINESS LICENCES", "code": "R", "win": "10–12"},
]
const CH := {"x0": -33.0, "x1": -23.0, "half_z": 14.0, "h": 12.0, "door_half": 3.0, "door_h": 7.0}   ## the council chamber (hall-local)
const SIGN_INK := Color(1.0, 0.88, 0.6)
const PANEL_DARK := Color(0.07, 0.065, 0.06, 0.0)

## the WEST mass of the great hall (was one solid box) with the COUNCIL CHAMBER carved out of it: a 10 × 28 × 12 m room behind the
## lobby's west wall, its 6 × 7 m doorway on the lobby's cross axis (the old box's outline is unchanged from outside)
func _hall_west(C: Vector3, y0: float, hx: float, lx: float, H: float) -> void:
	var yc := y0 + H * 0.5
	var x0: float = CH.x0; var x1: float = CH.x1; var hz: float = CH.half_z; var ch: float = CH.h
	var dh: float = CH.door_half; var dy: float = CH.door_h
	for s: float in [1.0, -1.0]:                                # north + south of the chamber: full blocks
		var za := hz; var zb := TH_HALL.z * 0.5
		_sbox("hall_w", "", C + Vector3(-(hx + lx) * 0.5, yc, s * (za + zb) * 0.5), Vector3(hx - lx, H, zb - za))
		_sbox("hall_w", "", C + Vector3((x1 - lx) * 0.5, y0 + ch * 0.5, s * (hz + dh) * 0.5), Vector3(-lx - x1, ch, hz - dh))   # the inner wall's jambs
	_sbox("hall_w", "", C + Vector3((-hx + x0) * 0.5, yc, 0), Vector3(x0 + hx, H, 2.0 * hz))              # the outer wall
	# over the chamber — to the LOBBY's face (−lx), not the chamber's (x1): (d7c-hall-1115, Zeke 11-15 "a whole-body-sized hole,
	# look straight down from the roof") the old x0…x1 block left the 1 m inner-wall strip x1…−lx OPEN from the jambs' tops
	# (13.5 m) to the roof, |z| < 14 — a 1 × 28 m slot by the elevators, sky through the lobby's west wall. unit/roofgap RG1 guards it.
	_sbox("hall_w", "", C + Vector3((x0 - lx) * 0.5, y0 + ch + (H - ch) * 0.5, 0), Vector3(-lx - x0, H - ch, 2.0 * hz))
	_sbox("hall_w", "", C + Vector3((x1 - lx) * 0.5, y0 + dy + (ch - dy) * 0.5, 0), Vector3(-lx - x1, ch - dy, 2.0 * dh))   # the door's lintel

## a sign (no outline), facing `yaw` (0 = +Z) — (int5b-1114, DK-54 + textui W2) on a holo BOARD like every other tallcore sign:
## the bare Label3D failed the "no floating words" guard and the billboard INFORMATION / WELCOME floated in the air; the backings
## ride the cell's TextBatch MultiMesh (≈ 0 extra draws)
func _sign(text: String, at: Vector3, yaw: float, px := 64, vis := 40.0, billboard := false) -> void:
	var lb := Label3D.new(); lb.text = text; lb.font_size = px; lb.outline_size = 0; lb.pixel_size = 0.01
	TextBoard.board(lb)
	lb.modulate = SIGN_INK; lb.visibility_range_end = vis; lb.position = at; lb.rotation = Vector3(0, yaw, 0)
	if billboard: lb.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	lb.double_sided = false
	k.root.add_child(lb)

## a lobby piece: kit box (no shadow, the 400 m class: indoors, batched with the banners/runner) + its part record
func _lp(nm: String, kind: String, c: Vector3, s: Vector3, col: Color, material := "concrete", solid := true, part := true) -> void:
	k.box(c, s, col, material, solid, Basis(), false, 400.0)
	if part: _part(nm, kind, c, s)

func _lobby_interior(C: Vector3, fy: float) -> void:
	var F := C + Vector3(0, fy, 0)                             # the lobby floor's centre
	var lx := TH_LOBBY.x * 0.5
	var plan := {"lanes": [], "exits": [], "counters": [], "elevators": [], "exhibits": [], "screen_z": LB_ARCH_Z,
		"band": LB_BAND, "routes": []}
	# ---- SECURITY at each portal (s = +1 front/north, −1 back/south): per side 2 lanes (arch + x-ray belt), rails, a wing panel
	# closing the gap to the arch, an officer podium past the belt; a balustrade on the screening line across each side aisle so
	# nobody walks round it; the EXIT lane down the runner
	for s: float in [1.0, -1.0]:
		var zm := (LB_BAND.x + LB_BAND.y) * 0.5; var zl := LB_BAND.y - LB_BAND.x
		var az := s * LB_ARCH_Z
		for sx: float in [1.0, -1.0]:
			var inner := LB_EXIT_HALF                           # the rail on this lane's inner side
			for ln in LB_LANES:
				var x: float = ln.x; var w: float = ln.w
				var po := w * 0.5 + 0.075                       # the arch's posts
				for side: float in [-1.0, 1.0]:
					k.box(F + Vector3(sx * (x + side * po), 1.15, az), Vector3(0.15, 2.3, 0.6), Color(0.78, 0.78, 0.8, 0.0), "concrete", true, Basis(), false, 400.0)
				k.box(F + Vector3(sx * x, 2.425, az), Vector3(w + 0.3, 0.25, 0.6), Color(0.78, 0.78, 0.8, 0.0), "concrete", true, Basis(), false, 400.0)
				k.box(F + Vector3(sx * x, 2.3, az + s * 0.31), Vector3(w + 0.1, 0.06, 0.02), Color(0.3, 0.9, 0.45), "neon", false, Basis(), false, 400.0)   # the green go-light
				var wa := inner + 0.04; var wb := x - po - 0.075    # the wing panel: inner rail → the arch's inner post
				k.box(F + Vector3(sx * (wa + wb) * 0.5, 0.5, az), Vector3(wb - wa, 1.0, 0.6), IRON, "concrete", true, Basis(), false, 400.0)
				k.box(F + Vector3(sx * (wa + wb) * 0.5, 1.65, az), Vector3(wb - wa, 1.3, 0.04), Color(0.75, 0.85, 0.9), "glass", true, Basis(), false, 400.0)   # glass to the arch's height
				var ax0 := wa; var ax1 := x + po + 0.075
				_part("detector_arch", "inner", F + Vector3(sx * (ax0 + ax1) * 0.5, 1.275, az), Vector3(ax1 - ax0, 2.55, 0.6))
				var bx := x + po + 0.075 + 0.6                   # the x-ray: a roller belt + the scanner housing over it
				_lp("xray_belt", "inner", F + Vector3(sx * bx, 0.4, s * (LB_BAND.x + 1.5 + 2.75)), Vector3(0.9, 0.8, 5.5), Color(0.2, 0.2, 0.22, 0.0))
				_lp("xray_scanner", "inner", F + Vector3(sx * bx, 1.25, az), Vector3(1.1, 0.9, 1.8), Color(0.62, 0.64, 0.68, 0.0))
				k.box(F + Vector3(sx * bx, 1.25, az + s * 0.91), Vector3(0.7, 0.5, 0.02), Color(0.08, 0.08, 0.08, 0.0), "concrete", false, Basis(), false, 400.0)   # the tunnel mouth
				plan.lanes.append({"portal": "front" if s > 0.0 else "back", "x": sx * x, "w": w, "z": az, "accessible": ln.get("accessible", false)})
				inner = 6.0                                     # the next lane's inner rail
			for rx: float in [LB_EXIT_HALF, 6.0, 10.3]:          # the queue rails (stanchion lines): steel-dark, a gold top
				k.box(F + Vector3(sx * rx, 0.5, s * zm), Vector3(0.08, 1.0, zl), IRON, "concrete", true, Basis(), false, 400.0)
				_part("queue_rail", "inner", F + Vector3(sx * rx, 0.5, s * zm), Vector3(0.12, 1.0, zl))   # (the record ≥ 0.1 m: TH5 shrinks every box 5 cm a side)
				k.box(F + Vector3(sx * rx, 1.02, s * zm), Vector3(0.1, 0.04, zl), GOLD, "neon", false, Basis(), false, -1.0)
			_lp("officer_podium", "inner", F + Vector3(sx * 9.5, 0.55, s * (LB_BAND.x + 0.6)), Vector3(0.8, 1.1, 0.8), Color(0.35, 0.3, 0.26, 0.0))
			var ba := 13.4                                      # the balustrade across the side aisle (pier face → the wall)
			k.box(F + Vector3(sx * (ba + lx) * 0.5, 0.45, az), Vector3(lx - ba, 0.9, 0.4), STONE, "concrete", true, Basis(), false, 400.0)
			k.box(F + Vector3(sx * (ba + lx) * 0.5, 0.92, az), Vector3(lx - ba, 0.04, 0.5), GOLD, "neon", false, Basis(), false, -1.0)
			k.box(F + Vector3(sx * (ba + lx) * 0.5, 1.67, az), Vector3(lx - ba, 1.5, 0.04), Color(0.75, 0.85, 0.9), "glass", true, Basis(), false, 400.0)   # a 2.4 m screen: not climbable (xr ledge: 1.6 m = no)
			_part("screen_balustrade", "inner", F + Vector3(sx * (ba + lx) * 0.5, 1.2, az), Vector3(lx - ba, 2.4, 0.5))
		plan.exits.append({"portal": "front" if s > 0.0 else "back", "half_w": LB_EXIT_HALF, "z": az})
		# the sign over the screening line (a dark panel, words both faces: SECURITY toward the door, EXIT toward the hall)
		var pz := s * (LB_BAND.y - 0.4)
		k.box(F + Vector3(0, 4.6, pz), Vector3(20.0, 1.3, 0.1), PANEL_DARK, "concrete", false, Basis(), false, 400.0)
		_sign("SECURITY SCREENING — ALL VISITORS\nBAGS ON THE BELT · STEP-FREE LANE AT THE SIDES", F + Vector3(0, 4.6, pz + s * 0.06), 0.0 if s > 0.0 else PI, 72)
		_sign("◄ EXIT ►", F + Vector3(0, 4.6, pz - s * 0.06), PI if s > 0.0 else 0.0, 96)
	# ---- INFORMATION: a round stone desk on the seal (staff gap on the west), a directory totem + queue-ticket post facing each door
	# (d7c-hall-1115, Zeke 11-14 22:38: "built from separate box pieces — needs ONE real desk in that curved shape") ONE curved desk:
	# a 315° stone arc (r 2.3…3.0, the staff gap on −X) with a gold top lip — drawn as 40 short segments of the kit's BOX in the
	# batches the lobby already has (a mesh of its own = 2 new draws: renderbudget tallcore_civic 176 > 170); its collider stays
	# the 7 boxes
	var gap := PI / 8.0 + 0.06
	var nseg := 40
	for i in nseg:
		var am := lerpf(PI + gap, PI + TAU - gap, (i + 0.5) / nseg)
		var chord := 2.0 * 3.0 * sin((TAU - 2.0 * gap) / nseg * 0.5) + 0.04
		var b := Basis(Vector3.UP, am)
		k.box(F + b * Vector3(2.65, 0.55, 0), Vector3(0.7, 1.1, chord), STONE, "concrete", false, b, false, 400.0)
		k.box(F + b * Vector3(2.665, 1.13, 0), Vector3(0.83, 0.06, chord + 0.03), GOLD, "neon", false, b, false, -1.0)
	for i in 8:
		if i == 4: continue                                     # the staff gap (−X)
		var a := TAU * i / 8.0
		var b := Basis(Vector3.UP, a)
		var d := b * Vector3(1, 0, 0)
		k.add_box_shape(F + d * 2.65 + Vector3(0, 0.55, 0), Vector3(0.7, 1.1, 2.2), b)
	_part("info_desk", "inner", F + Vector3(0, 0.58, 0), Vector3(6.2, 1.16, 6.2))
	plan["info_desk"] = {"at": F, "r": 3.0}
	_sign("INFORMATION\nWELCOME TO LUMEN CITY HALL", F + Vector3(0, 4.4, 0), 0.0, 72, 45.0, true)   # above the totems' tops (2.8 m)
	for s: float in [1.0, -1.0]:
		var tz := s * 6.4
		_lp("directory", "inner", F + Vector3(0, 1.4, tz), Vector3(2.8, 2.8, 0.3), Color(0.2, 0.19, 0.18, 0.0))
		k.box(F + Vector3(0, 1.6, tz + s * 0.16), Vector3(2.5, 2.0, 0.02), Color(0.12, 0.35, 0.5), "neon", false, Basis(), false, 400.0)
		var lr := "◄ WEST  COUNCIL CHAMBER\n◄ WEST  ELEVATORS · EXHIBIT\nSERVICE COUNTERS  EAST ►" if s > 0.0 else "◄ EAST  SERVICE COUNTERS\nCOUNCIL CHAMBER  WEST ►\nELEVATORS · EXHIBIT  WEST ►"
		_sign("DIRECTORY\n\n" + lr, F + Vector3(0, 1.75, tz + s * 0.18), 0.0 if s > 0.0 else PI, 20, 22.0)   # (sized to the 2.5 m screen)
		_lp("ticket_kiosk", "inner", F + Vector3(-1.75, 0.65, tz), Vector3(0.5, 1.3, 0.4), Color(0.62, 0.64, 0.68, 0.0))
		k.box(F + Vector3(-1.75, 1.0, tz + s * 0.21), Vector3(0.36, 0.3, 0.02), Color(0.95, 0.75, 0.3), "neon", false, Basis(), false, 400.0)
	# ---- THE PUBLIC COUNTERS (east aisle): 4 bays × 3 windows, a glass screen, a LOWERED accessible end toward the hall's middle,
	# the department + NOW SERVING sign on the wall over each; WAITING benches facing them
	for bay in LB_BAYS:
		var zc: float = bay.z; var sg := signf(zc)
		var z_low0 := zc - sg * 4.5                             # the end toward z = 0: the lowered section (1.4 m, 0.8 m high)
		var low_c := z_low0 + sg * 0.7
		var main_c := z_low0 + sg * (1.4 + 3.8)
		k.box(F + Vector3(LB_COUNTER_X, 0.4, low_c), Vector3(1.0, 0.8, 1.4), Color(0.55, 0.47, 0.37, 0.0), "concrete", true, Basis(), false, 400.0)
		k.box(F + Vector3(LB_COUNTER_X, 0.55, main_c), Vector3(1.0, 1.1, 7.6), Color(0.55, 0.47, 0.37, 0.0), "concrete", true, Basis(), false, 400.0)
		k.box(F + Vector3(LB_COUNTER_X - 0.05, 1.12, main_c), Vector3(1.1, 0.04, 7.6), GOLD, "neon", false, Basis(), false, -1.0)
		k.box(F + Vector3(LB_COUNTER_X + 0.2, 1.55, main_c), Vector3(0.04, 0.9, 7.6), Color(0.75, 0.85, 0.9), "glass", true, Basis(), false, 400.0)
		for wi in 4:                                            # the window dividers (3 windows)
			k.box(F + Vector3(LB_COUNTER_X, 1.55, main_c - 3.8 + wi * (7.6 / 3.0)), Vector3(0.9, 0.9, 0.06), IRON, "concrete", false, Basis(), false, 400.0)
		_part("counter_bay", "inner", F + Vector3(LB_COUNTER_X, 1.0, zc), Vector3(1.1, 2.0, 9.0))
		k.box(F + Vector3(lx - 0.1, 4.4, zc), Vector3(0.1, 1.6, 8.0), PANEL_DARK, "concrete", false, Basis(), false, 400.0)
		_sign("%s\nNOW SERVING  %s-0%d · WINDOWS %s" % [bay.dept, bay.code, 12 + int(absf(zc)), bay.win], F + Vector3(lx - 0.16, 4.4, zc), -PI * 0.5, 38, 35.0)
		plan.counters.append({"dept": bay.dept, "z": zc, "front_x": LB_COUNTER_X - 0.5, "low": {"z": low_c, "h": 0.8}, "windows": 3})
	for s: float in [1.0, -1.0]:
		for zb: float in [3.0, 9.0, 15.0]:
			var bz := s * zb
			k.box(F + Vector3(15.7, 0.225, bz), Vector3(0.55, 0.45, 4.0), Color(0.45, 0.32, 0.2, 0.0), "concrete", true, Basis(), false, 400.0)
			k.box(F + Vector3(15.37, 0.7, bz), Vector3(0.1, 0.5, 4.0), Color(0.45, 0.32, 0.2, 0.0), "concrete", true, Basis(), false, 400.0)
			_part("waiting_bench", "inner", F + Vector3(15.645, 0.475, bz), Vector3(0.66, 0.95, 4.0))
	# ---- WEST AISLE: the COUNCIL CHAMBER's portal, the ELEVATOR banks, the civic EXHIBIT
	for s: float in [1.0, -1.0]:
		_lp("chamber_pilaster", "inner", F + Vector3(-lx + 0.3, 3.5, s * 3.4), Vector3(0.6, 7.0, 0.8), STONE)   # the head sits ON them
	_lp("chamber_head", "inner", F + Vector3(-lx + 0.3, 7.7, 0), Vector3(0.6, 1.4, 7.6), STONE, "concrete", false)
	k.box(F + Vector3(-lx + 0.62, 7.05, 0), Vector3(0.04, 0.1, 6.0), GOLD, "neon", false, Basis(), false, -1.0)
	_sign("COUNCIL CHAMBER\nPUBLIC GALLERY — OPEN DURING SESSIONS", F + Vector3(-lx + 0.62, 7.75, 0), PI * 0.5, 46, 40.0)
	for s: float in [1.0, -1.0]:
		var zs := [14.5, 17.0, 19.5]
		for zd: float in zs:
			var dz := s * zd
			k.box(F + Vector3(-lx + 0.05, 1.35, dz), Vector3(0.06, 2.7, 1.8), Color(0.32, 0.3, 0.27, 0.0), "concrete", false, Basis(), false, 400.0)   # the doors (shut)
			k.box(F + Vector3(-lx + 0.08, 1.35, dz), Vector3(0.02, 2.7, 0.03), IRON, "concrete", false, Basis(), false, 400.0)              # the doors' meeting line
			k.box(F + Vector3(-lx + 0.08, 2.8, dz), Vector3(0.1, 0.15, 2.1), GOLD, "neon", false, Basis(), false, -1.0)
			for e: float in [-1.0, 1.0]:
				k.box(F + Vector3(-lx + 0.08, 1.4, dz + e * 0.98), Vector3(0.1, 2.8, 0.15), GOLD, "neon", false, Basis(), false, -1.0)
			k.box(F + Vector3(-lx + 0.08, 3.1, dz), Vector3(0.04, 0.2, 0.6), Color(0.95, 0.6, 0.2), "neon", false, Basis(), false, 400.0)   # the floor indicator
		for zb2: float in [15.75, 18.25]:                       # call buttons between the doors
			k.box(F + Vector3(-lx + 0.06, 1.1, s * zb2), Vector3(0.06, 0.25, 0.12), Color(0.95, 0.85, 0.5), "neon", false, Basis(), false, 400.0)
		_part("elevator_bank", "inner", F + Vector3(-lx + 0.08, 1.55, s * 17.0), Vector3(0.16, 3.1, 7.4))
		k.box(F + Vector3(-lx + 0.05, 3.85, s * 17.0), Vector3(0.06, 0.7, 6.0), PANEL_DARK, "concrete", false, Basis(), false, 400.0)
		_sign("ELEVATORS — ALL FLOORS", F + Vector3(-lx + 0.1, 3.85, s * 17.0), PI * 0.5, 40, 35.0)
		plan.elevators.append({"at": F + Vector3(-lx, 0, s * 17.0), "doors": zs.size(), "front": F + Vector3(-lx + 1.5, 0, s * 17.0)})
		# the exhibit: a framed wall panel + a display case
		k.box(F + Vector3(-lx + 0.05, 1.9, s * 8.0), Vector3(0.06, 2.4, 3.2), Color(0.16, 0.13, 0.1, 0.0), "concrete", false, Basis(), false, 400.0)
		k.box(F + Vector3(-lx + 0.07, 3.15, s * 8.0), Vector3(0.06, 0.1, 3.4), GOLD, "neon", false, Basis(), false, -1.0)
		_sign("THE FOUNDING OF LUMEN\nJOHN VOSS, THE FOUNDER" if s > 0.0 else "HOW A LAW IS MADE\nPROPOSAL · COUNCIL DEBATE · VOTE", F + Vector3(-lx + 0.1, 2.2, s * 8.0), PI * 0.5, 40, 20.0)
		_lp("exhibit_case", "inner", F + Vector3(-17.0, 0.5, s * 8.0), Vector3(1.2, 1.0, 2.0), STONE)
		k.box(F + Vector3(-17.0, 1.3, s * 8.0), Vector3(1.1, 0.6, 1.9), Color(0.75, 0.85, 0.9), "glass", true, Basis(), false, 400.0)
		k.box(F + Vector3(-17.0, 1.05, s * 8.0), Vector3(0.5, 0.1, 0.8), GOLD, "neon", false, Basis(), false, -1.0)   # the artefact (a gold charter)
		plan.exhibits.append({"at": F + Vector3(-17.0, 0, s * 8.0)})
	# ---- THE COUNCIL CHAMBER (inside the west mass): a dais with the council's desk + 9 equal seats (NO throne: modern government),
	# the public lectern facing it, the gallery benches either side of the aisle from the door, the Voss-red banner, ceiling lights
	var x0: float = CH.x0; var x1: float = CH.x1; var hz2: float = CH.half_z
	_lp("dais", "chamber", F + Vector3(x0 + 1.5, 0.3, 0), Vector3(3.0, 0.6, 16.0), STONE)
	_lp("council_desk", "chamber", F + Vector3(x0 + 2.55, 1.1, 0), Vector3(0.7, 1.0, 14.0), Color(0.42, 0.28, 0.16, 0.0))
	k.box(F + Vector3(x0 + 2.55, 1.62, 0), Vector3(0.8, 0.04, 14.1), GOLD, "neon", false, Basis(), false, -1.0)
	for i in 9:
		_lp("council_seat", "chamber", F + Vector3(x0 + 1.1, 1.25, -6.0 + i * 1.5), Vector3(0.6, 1.3, 0.6), Color(0.38, 0.08, 0.1, 0.0))
	_lp("lectern", "chamber", F + Vector3(x0 + 5.4, 0.6, 0), Vector3(0.6, 1.2, 0.9), Color(0.42, 0.28, 0.16, 0.0))
	for s: float in [1.0, -1.0]:
		for rx: float in [x1 - 2.6, x1 - 1.2]:
			k.box(F + Vector3(rx, 0.225, s * 8.5), Vector3(0.5, 0.45, 8.0), Color(0.45, 0.32, 0.2, 0.0), "concrete", true, Basis(), false, 400.0)
			k.box(F + Vector3(rx + 0.3, 0.7, s * 8.5), Vector3(0.1, 0.5, 8.0), Color(0.45, 0.32, 0.2, 0.0), "concrete", true, Basis(), false, 400.0)
			_part("gallery_bench", "chamber", F + Vector3(rx + 0.05, 0.475, s * 8.5), Vector3(0.6, 0.95, 8.0))
	k.box(F + Vector3(x0 + 0.05, 6.5, 0), Vector3(0.1, 6.0, 4.0), VOSS_RED, "concrete", false, Basis(), false, 400.0)
	k.box(F + Vector3(x0 + 0.1, 3.6, 0), Vector3(0.06, 0.25, 4.0), GOLD, "neon", false, Basis(), false, -1.0)
	_sign("COUNCIL OF LUMEN", F + Vector3(x0 + 0.12, 10.2, 0), PI * 0.5, 72, 30.0)
	for lxs: float in [x0 + 3.0, x1 - 3.0]:
		k.box(F + Vector3(lxs, CH.h - 0.08, 0), Vector3(0.3, 0.08, 2.0 * hz2 - 2.0), BKit.WARM, "neon", false, Basis(), false, 400.0)
	plan["chamber"] = {"aabb": AABB(F + Vector3(x0, 0, -hz2), Vector3(x1 - x0, CH.h, 2.0 * hz2)), "door": F + Vector3(-lx - 0.5, 0, 0),
		"door_w": 2.0 * float(CH.door_half), "door_h": CH.door_h, "lectern_front": F + Vector3(x0 + 6.3, 0, 0), "seats": 9}
	# ---- the VISITOR ROUTES the guard walks (hall-local, floor level): door → screening lane → the information desk → the counters
	# → the chamber (to the lectern) → the elevators; front through a standard lane, back through the step-free lane
	var rf := [Vector3(4, 0, 56), Vector3(4, 0, 18), Vector3(4, 0, 4), Vector3(4, 0, 0), Vector3(18.5, 0, 0), Vector3(18.5, 0, 17),
		Vector3(18.5, 0, -17), Vector3(18.5, 0, 0), Vector3(4, 0, 0), Vector3(4, 0, -4.5), Vector3(-4, 0, -4.5), Vector3(-4, 0, 0),
		Vector3(x0 + 6.3, 0, 0), Vector3(-20.5, 0, 0), Vector3(-20.5, 0, 17)]
	var rb := [Vector3(-4, 0, -56), Vector3(-4, 0, -31), Vector3(-6.5, 0, -29.6), Vector3(-8, 0, -27.5), Vector3(-8, 0, -18), Vector3(-4, 0, -4.5), Vector3(4, 0, -4.5), Vector3(4, 0, 0), Vector3(18.5, 0, 0),
		Vector3(18.5, 0, -12), Vector3(18.5, 0, 0), Vector3(4, 0, 0), Vector3(4, 0, 4.5), Vector3(-4, 0, 4.5), Vector3(-4, 0, 0),
		Vector3(x0 + 6.3, 0, 0), Vector3(-20.5, 0, 0), Vector3(-20.5, 0, -17)]
	plan.routes = [{"name": "front door → lane +4 → info → counters → chamber → elevators N", "pts": rf},
		{"name": "back door → step-free lane −8 → info → counters → chamber → elevators S", "pts": rb}]
	info.town_hall["lobby_plan"] = plan

## one grand entrance (s = +1 front/north, −1 back/south — built once, mirrored): the portal, the processional (pool between two
## colonnades), flags on the plinth
func _entrance(C: Vector3, s: float, y0: float) -> void:
	var hz := TH_HALL.z * 0.5
	var dx := TH_DOOR.x * 0.5
	var face := C + Vector3(0, 0, s * hz)
	# the portal: two flanking towers + the pointed gold-lit arch over the doorway
	for sx: float in [-1.0, 1.0]:
		var p := face + Vector3(sx * (dx + 4.0), 0, s * 2.0)
		k.cyl(p + Vector3(0, y0 + 19.0, 0), 3.5, 38.0, HALL_STONE, "facade_round", true, true, -1.0)
		k.cyl(p + Vector3(0, y0 + 38.6, 0), 4.0, 1.2, STONE, "concrete", true, true, -1.0)
		_part("portal_tower", "attached", p + Vector3(0, y0 + 19.6, 0), Vector3(8.0, 39.2, 8.0))
	var a := face + Vector3(-dx - 0.6, y0 + TH_DOOR.y - 1.0, s * 0.7); var b := face + Vector3(dx + 0.6, y0 + TH_DOOR.y - 1.0, s * 0.7)
	var top := (a + b) * 0.5 + Vector3(0, 6.0, 0)
	k.beam(a, top, 1.4, STONE, "concrete", true, true, -1.0); k.beam(top, b, 1.4, STONE, "concrete", true, true, -1.0)
	k.beam(a + Vector3(0, -0.9, s * 0.4), top + Vector3(0, -0.9, s * 0.4), 0.3, GOLD, "neon", false, false, 400.0)
	k.beam(top + Vector3(0, -0.9, s * 0.4), b + Vector3(0, -0.9, s * 0.4), 0.3, GOLD, "neon", false, false, 400.0)
	info.town_hall.portals.append({"side": "front" if s > 0.0 else "back", "at": face, "door": TH_DOOR})
	# the processional: plinth edge → the gate (the reflecting pool on the axis, a colonnade each side, lamps on the columns)
	var z0 := s * (TH_PLINTH.y * 0.5 + 4.0)
	var z1 := s * (CIVIC.size.y * 0.5 - 6.0)
	var pc := C + Vector3(0, 0, (z0 + z1) * 0.5)
	var pl := absf(z1 - z0) - 2.0
	g.box(pc + Vector3(0, 0.25, 0), Vector3(9.2, 0.5, pl + 1.2), STONE, "concrete", true, Basis(), false, 400.0)
	g._add("box", "water", Transform3D(Basis.from_scale(Vector3(8.0, 0.05, pl)), pc + Vector3(0, 0.52, 0)), Color(1, 1, 1, 0), false, 400.0, CIVIC_CELL_AT)
	_part("pool", "free", pc + Vector3(0, 0.25, 0), Vector3(9.2, 0.5, pl + 1.2))
	for sx: float in [-1.0, 1.0]:
		var cols := []
		var z := z0
		while absf(z) <= absf(z1) + 0.01:
			var cp := C + Vector3(sx * 12.0, 0, z)
			k.cyl(cp + Vector3(0, 4.5, 0), 0.8, 9.0, STONE, "concrete", true, true, -1.0)
			k.box(cp + Vector3(0, 9.3, 0), Vector3(2.0, 0.6, 2.0), STONE, "concrete", true, Basis(), true, -1.0)
			g.box(cp + Vector3(-sx * 0.85, 6.0, 0), Vector3(0.12, 0.5, 0.5), BKit.WARM, "neon", false, Basis(), false, 400.0)
			_part("column", "free", cp + Vector3(0, 4.8, 0), Vector3(2.0, 9.6, 2.0))
			cols.append(cp)
			z += s * 8.0
		k.beam(cols[0] + Vector3(0, 10.0, 0), cols[-1] + Vector3(0, 10.0, 0), 1.6, STONE, "concrete", true, true, -1.0, 0.8)   # the lintel
	# flags on the plinth's edge (Voss red, gold, the city's cyan), clear of the axis and the statues
	var cols2 := [VOSS_RED + Color(0.3, 0, 0, 0), GOLD, BKit.CYAN, VOSS_RED + Color(0.3, 0, 0, 0)]
	var fi := 0
	for fx: float in [-28.0, -24.0, 24.0, 28.0]:
		var fp := C + Vector3(fx, 1.5, s * (TH_PLINTH.y * 0.5 - 2.0))
		g.pole(fp, fp + Vector3(0, 16.0, 0), 0.15, Color(0.85, 0.85, 0.82, 0.0), "steel", true, false, 400.0, CIVIC_CELL_AT)
		g.box(fp + Vector3(1.6, 14.2, 0), Vector3(3.0, 1.8, 0.05), cols2[fi], "neon", false, Basis(), false, 400.0)
		_part("flag", "free", fp + Vector3(0, 8.0, 0), Vector3(0.6, 16.0, 0.6))
		fi += 1

## the COMPOUND: the wall round the superblock (inside its sidewalks), the grand gates N + S, the side gates E + W, the guard posts
const WALL_IN := 1.5                                          ## the wall's centre line inside the block edge
const WALL_H := 3.2
const WALL_T := 0.9
const GATE_GRAND := 10.0                                      ## half-opening, N + S
const GATE_SIDE := 6.0                                        ## half-opening, E + W (where the z −440 street T's in)
func _compound(_C: Vector3) -> void:
	var hx := CIVIC.size.x * 0.5 - WALL_IN; var hz := CIVIC.size.y * 0.5 - WALL_IN
	var cz := CIVIC.get_center().y
	var runs := []                                             # [a, b] in City-local, wall segments
	for s: float in [-1.0, 1.0]:
		runs.append([Vector3(-hx, 0, cz + s * hz), Vector3(-GATE_GRAND, 0, cz + s * hz)])
		runs.append([Vector3(GATE_GRAND, 0, cz + s * hz), Vector3(hx, 0, cz + s * hz)])
		var gz := -440.0                                       # the side street's line
		runs.append([Vector3(s * hx, 0, cz - hz), Vector3(s * hx, 0, gz - GATE_SIDE)])
		runs.append([Vector3(s * hx, 0, gz + GATE_SIDE), Vector3(s * hx, 0, cz + hz)])
	for r in runs:
		var a: Vector3 = r[0]; var b: Vector3 = r[1]
		var c := (a + b) * 0.5 + Vector3(0, WALL_H * 0.5, 0)
		var sz := (b - a).abs() + Vector3(WALL_T, WALL_H, WALL_T)
		g.box(c, sz, STONE, "concrete", true, Basis(), false, 400.0)
		g.box(c + Vector3(0, WALL_H * 0.5 + 0.1, 0), sz * Vector3(1, 0, 1) + Vector3(0.2, 0.2, 0.2), GOLD, "neon", false, Basis(), false, 400.0)   # the coping line
		_part("wall", "wall", c, sz)
	# the gates: stone piers + (grand) an arch beam overhead; guard booths beside them
	for s: float in [-1.0, 1.0]:
		var gzl := cz + s * hz
		for sx: float in [-1.0, 1.0]:
			var pp := Vector3(sx * (GATE_GRAND + 1.2), 0, gzl)
			_sbox("gate_pier", "pier", pp + Vector3(0, 4.0, 0), Vector3(2.4, 8.0, 2.4), STONE, "concrete", g)
			g.box(pp + Vector3(0, 8.4, 0), Vector3(1.0, 0.8, 1.0), BKit.WARM, "neon", false, Basis(), false, 400.0)
		g.box(Vector3(0, 9.4, gzl), Vector3(2.0 * (GATE_GRAND + 2.4), 1.2, 1.6), STONE, "concrete", true, Basis(), false, 400.0)
		g.box(Vector3(0, 8.7, gzl + s * 0.81), Vector3(2.0 * GATE_GRAND, 0.2, 0.05), GOLD, "neon", false, Basis(), false, 400.0)
		info.town_hall.gates.append({"side": "front" if s > 0.0 else "back", "at": Vector3(0, 0, gzl), "half_w": GATE_GRAND})
		for sx: float in [-1.0, 1.0]:
			_booth(Vector3(sx * 17.0, 0, gzl - s * 3.0), s)
		var sxs := s                                           # the side gates: piers + one booth each (inside, north of the opening)
		var px := sxs * hx
		for sz: float in [-1.0, 1.0]:
			_sbox("gate_pier", "pier", Vector3(px, 3.0, -440.0 + sz * (GATE_SIDE + 1.0)), Vector3(2.0, 6.0, 2.0), STONE, "concrete", g)
		info.town_hall.gates.append({"side": "east" if sxs > 0.0 else "west", "at": Vector3(px, 0, -440.0), "half_w": GATE_SIDE})
		for sz: float in [-1.0, 1.0]:                           # a booth either side of the opening (mirrored front ↔ back)
			_booth(Vector3(px - sxs * 4.0, 0, -440.0 + sz * (GATE_SIDE + 4.5)), 0.0, sxs)

## an EMPTY SENTRY BOOTH (Zeke may model the guards): a roofed kiosk — 4 corner posts, a waist-high counter on the side facing the
## gate's road (`face`), a lit roof edge; its standing spot recorded (info.town_hall.guard_posts)
func _booth(p: Vector3, face_z: float, face_x := 0.0) -> void:
	var W := 3.0; var Hb := 3.2
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			g.box(p + Vector3(sx * (W * 0.5 - 0.15), Hb * 0.5, sz * (W * 0.5 - 0.15)), Vector3(0.3, Hb, 0.3), STONE, "concrete", true, Basis(), false, 400.0)
	g.box(p + Vector3(0, Hb + 0.2, 0), Vector3(W + 0.6, 0.4, W + 0.6), STONE, "concrete", true, Basis(), false, 400.0)
	g.box(p + Vector3(0, Hb - 0.05, 0), Vector3(W + 0.65, 0.12, W + 0.65), GOLD, "neon", false, Basis(), false, 400.0)
	var n := Vector3(face_x, 0, face_z)
	if n.length() < 0.5: n = Vector3(0, 0, 1)
	var along := Vector3(n.z, 0, n.x).abs()
	g.box(p + n * (W * 0.5 - 0.1) + Vector3(0, 0.55, 0), along * (W - 0.6) + n.abs() * 0.2 + Vector3(0, 1.1, 0), IRON, "steel", true, Basis(), false, 400.0, CIVIC_CELL_AT)
	_part("guard_booth", "free", p + Vector3(0, (Hb + 0.4) * 0.5, 0), Vector3(W + 0.6, Hb + 0.4, W + 0.6))
	info.town_hall.guard_posts.append({"at": p, "stand": p + Vector3(0, 0.05, 0), "faces": n, "occupied": false})

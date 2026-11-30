extends Node3D
## THE BIG CITY (Zeke 10-29, in the headset: "make the city about 8× bigger … more like 8 times bigger … get creative with
## the buildings, DO WHAT YOU WANT"). A child of City (City-local frame: +Z toward the temple, +X east). The old core
## (city.gd's grid + city_downtown.gd) is untouched; this grows round it to ~670 × 700 m (≈ 10× the old footprint; 670 × 1060 since river-1112):
##   NORTH "Heights"   x −69…106, z −84…−293: 28 blocks of VARIED towers — box, stepped, round, round-stepped, TWISTED,
##                     ARCH (two slabs + a crown: a 10 m gate to swing through), KEYHOLE (a 10 × 14 m hole through the
##                     middle), pairs + quads with 3 m ALLEYS (wall-jump shafts) — sky bridges between blocks and over the
##                     avenue, and the DONUT TOWER on the avenue: a box base with a standing RING on top (a 32 m hole)
##   KOWLOON           x −128…−314, z −16…−301: Be My One's neon rooftop city — packed mid-rises, 2.5–3.5 m alleys, the
##                     250 m ALLEY RUN (pipes, AC units, signs to dodge), blade signs, rooftop tanks/billboards/walkways
##   PRECINCT          x 160…328, z −18…114: the police-chase city — brick mid-rises + cornices + water towers on a
##                     28 m boulevard; the chase (Zeke's Corvette + police SUVs/Chargers, light bars) frozen on it
##   SITE              x 160…315, z −30…−215: a tower MID-CONSTRUCTION (30 storeys, open floors + girders), the MOVING
##                     crane building it (operator loop), two REACTIVE cranes, a steel frame, the yard
##   (river-1112, DK-62 — Zeke 11-11/11-12: master plan v3 moves the river + interstate further south, the city goes on past
##    it) the whole SOUTH BAND below moved SOUTH_SHIFT = −360 m in z; the land it left (z −318…−678) is the v3 CIVIC CENTER's —
##    plain ground for now, construction sites on it (construction_site.gd)
##   INTERSTATE        z −678…−712, the full width: an elevated 6-lane deck on bents, LOW sign gantries (5 m over the
##                     deck), footbridges, light masts, an on-ramp, a traffic jam
##   WATERFRONT        z −712…−770: the park + the giant FERRIS WHEEL (it turns; webs ride it)
##   RIVER + BRIDGE    z −770…−850: a SUSPENSION BRIDGE (x 75) — the x 75 street leaves the ground at z −575 as the flyover,
##                     rises over the interstate, crosses on two pylons with main cables + suspenders, and lands in…
##   STEELWORKS        z −850…−935: girder structures — a GIRDER GRID cube, a gas-holder frame, lattice pylons, a rail yard
##                     with a gantry crane, warehouses, a chimney, a conveyor truss
##   THE CIRCULAR LINE a 1.26 km loop (viaduct at 10 m round the core; the SUBWAY + an underground station under West
##                     Boulevard) with a 4-car train that runs (city_movers.gd)
##   CARS              ~140 real models (CC-BY, CREDITS.txt) parked through every district + the interstate jam
## PERFORMANCE (hard constraint): every static piece is batched by city_kit.gd (MultiMesh per mesh × material × 110 m
## cell, one StaticBody of simple shapes per district); small detail is hidden past 150–220 m, whole cells past 600 m
## (the fog has them by ~400 m). Measured with harness/xr/xr_cityperf.py.
const Kit := preload("res://scripts/city_kit.gd")
const Movers := preload("res://scripts/city_movers.gd")
const WALK := Color(0.42, 0.41, 0.4, 0.0)
const ASPHALT := Color(0.16, 0.16, 0.17, 0.0)
const CONCRETE := Color(0.55, 0.54, 0.52, 0.0)
const STEEL := Color(0.42, 0.44, 0.47, 0.0)
const DARK := Color(0.2, 0.2, 0.22, 0.0)
const NEON := [Color(1.0, 0.2, 0.6), Color(0.2, 0.9, 1.0), Color(0.65, 0.3, 1.0), Color(1.0, 0.85, 0.2), Color(1.0, 0.25, 0.12), Color(0.3, 1.0, 0.55)]
const BOUNDS := Rect2(-335.0, -938.0, 670.0, 1060.0)       ## x, z, w, d (City-local) — the new ground (river-1112: +360 m south, DK-62)
const GROUND_TOP := 0.0                                   ## buildings stand ON it (the old ground, top −0.04, is cut out: no overlap)
const OLD_GROUND := [Rect2(-88.0, -78.0, 176.0, 200.0), Rect2(88.0, -14.0, 34.0, 86.0)]   ## city.gd + city_downtown.gd ground
# the north grid continues the old one (same columns, same 37 m row pitch)
const NX := [-56.25, -18.75, 18.75, 56.25, 93.75]
const NZ := [-96.0, -133.0, -170.0, -207.0, -244.0, -281.0]
const DONUT2_AT := Vector3(200, 0, -738)       ## (d7c-small-1115) the SECOND donut: the waterfront's east end (see _waterfront)
const DONUT_AT := Vector3(0, 0, -133)          ## (aurspace-1107) was (0, 0, −207): moved two rows south, out of Aurelion's future base
const HEIGHTS_C := Vector3(0, 0, -207)          ## the Heights' height falloff centre + the old donut row (its two avenue blocks were
                                                ## never built: no random draws) — kept so every other block draws as before
# the circular line (rounded rectangle) + the subway under West Boulevard
const LOOP_W := -112.0; const LOOP_E := 140.0; const LOOP_S := 100.0; const LOOP_N := -305.0; const LOOP_R := 30.0
const RAIL_H := 10.0
const SUB_FLOOR := -6.5
const STATION_Z := [-150.0, -100.0]
const BRIDGE_X := 75.0
const BRIDGE_Y := 19.0
const SOUTH_SHIFT := -360.0          ## (river-1112, DK-62) the south band moved this far (z) to master plan v3: river z −850…−770
const RIVER := [-850.0, -770.0]
const INTERSTATE_Z := -335.0 + SOUTH_SHIFT   ## the deck's centre line (−695; v3 −697) — city_roads.gd paints it there
const RIVER_BED := -1.5                ## (holes-1105) the wading SHELF — the banks slope to it over RIVER_BANK_W
const RIVER_WATER := -0.6              ## the water surface (0.9 m over the shelf)
const RIVER_BANK_W := 4.6
const RIVER_CHANNEL := -3.6            ## (water-1105) the deep channel's floor: 3 m of water — you SWIM there
const RIVER_SHELF_TO := 10.0           ## m from each bank edge: the shelf ends, the channel's slope begins…
const RIVER_CHANNEL_AT := 17.25        ## …and reaches the channel floor here (16°: you can walk up it out of the water)
const MOVING_CRANE_MAST := Vector3(231, 0, -118)
const SITE_TOWER := Vector3(205, 0, -125)

var skyline_ring: Array = []     ## (city1-1107) the graded skyline's supertalls round Aurelion (tower dicts, also in `towers`)
var towers: Array = []           ## {c (base centre), s, col, shape, district} — city.gd joins these (describe, pose limit)
var donut_holo: Array = []       ## (donut-1110) the hologram(s) in the donut's hole (holo_places.gd anchor "donut")
var features := {}               ## the swing-through set pieces (tests): donut, arches, keyholes, girder_grid, …
var district_info := {}          ## name -> {pieces, shapes, batches, body}
var bridges: Array = []          ## sky bridges [{at, size}] (box centre + size, City-local; skywalks too, with "skywalk": true)
var skywalks: Array = []         ## (skywalk-1111) the supertalls' skywalks [{a, b (SKYLINE indices), floor, y, len, ends: [pa, pb], axis}]
var crane                         ## Movers.Crane
var reactive: Array = []         ## Movers.SlewJib ×2
var wheel                         ## Movers.Wheel
var train                         ## Movers.Train
var train_path := PackedVector3Array()
var ground_holes: Array = []     ## Rect2 (x, z) — the trench openings, the stairwell, the river
var cars: Array = []             ## [{model, at, yaw}]
var river: Node3D                ## (water-1105) river.gd — the water: surface, current, ripples, buoyancy, swimming
var build_ms := 0

## built in CHUNKS (a district — Kowloon in 4 parts). spread = a frame between chunks: tried 10-29 and REVERTED — it moved
## 30–100 ms hitches into the first second of a session (xr/body graded a 0.4 m/s tap as a 2.5 m/s slap mid-build). All
## at once, right after the world is up (call_deferred from city.gd), is one load stall like the world's own (~0.5 s).
var spread := false              ## (bootchunks-1106) city.gd sets it for a player under the loading cover (see there)
var built := false
var worst_step_ms := 0
var step_ms := {}
var chunks: Array = []           ## (bootchunks-1106) every chunk in order: [label, ms] — the worst one is what a frame freezes for
var _t_mark := 0
func build() -> void:
	name = "BigCity"
	_t_mark = Time.get_ticks_msec()
	_col_task = WorkerThreadPool.add_group_task(_parse_car_col, CAR_MODELS.size(), -1, true, "car colliders")   # (bootchunks-1106) a model per worker, under the districts before _cars
	for step in [_train_path, _ground, _north, _kowloon, _precinct, _eastgate, _site, _interstate, _waterfront, _river_and_bridge,
			_steelworks, _tallcore, _train, _skylanes, _cars, _lumen, _skylanes_done]:   # (lumenfx-1106) the sky plan runs on a worker under _cars + _lumen
		await step.call()
		await _yield(step.get_method())
	built = true
	if OS.get_environment("IRIS_CITY_HASH") == "1": print("[city] big city hash: ", content_hash(), " cars ", cars.size(), " towers ", towers.size(), " features ", var_to_str(features).hash())
	print("[city] big city: %d towers, %d districts, %d ms (worst chunk %d ms%s) %s" % [towers.size(), district_info.size(), build_ms, worst_step_ms, (", %d frames" % frames) if spread else "", step_ms])
	if OS.get_environment("IRIS_CITY_CHUNKS") == "1": print("[city] big city chunks: ", chunks)

## end of a build chunk: book its time, let a frame draw (spread: a player's build under the loading cover — city.gd). Chunks of a
## few ms share a frame: a frame is drawn once SPREAD_MERGE_MS of building has piled up since the last one
const SPREAD_MERGE_MS := 8
var frames := 0                  ## (spread) frames drawn during the build
var _since_frame := 0
func _yield(label: String) -> void:
	var ms := Time.get_ticks_msec() - _t_mark
	build_ms += ms; worst_step_ms = maxi(worst_step_ms, ms); step_ms[label] = int(step_ms.get(label, 0)) + ms
	chunks.append([label, ms])
	_since_frame += ms
	if spread and is_inside_tree() and _since_frame >= SPREAD_MERGE_MS:
		await get_tree().process_frame
		frames += 1; _since_frame = 0
	_t_mark = Time.get_ticks_msec()

func _kit(nm: String, surface := "stone", vis := 480.0, body_in_tree := true) -> Kit:            # (fog density 0.008: 97 % at 450 m)
	var k := Kit.new(self, nm, surface, body_in_tree); k.vis_end = vis
	return k

func _done(nm: String, k: Kit) -> void:
	k.attach_body()
	var p := k.pieces; var s := k.shapes
	district_info[nm] = {"pieces": p, "shapes": s, "batches": k.flush(), "body": k.body}

static func _c(c: Color, style: float) -> Color: return Color(c.r, c.g, c.b, style)

func _tower(c: Vector3, s: Vector3, col: Color, shape: String, district: String) -> Dictionary:
	var t := {"c": c, "s": s, "col": col, "shape": shape, "district": district}
	towers.append(t)
	return t

# ================================================================ GROUND (tiles round the trench openings + the river)
func _ground() -> void:
	var k := _kit("Ground", "stone", 0.0)
	ground_holes = [Rect2(-116.75, -82.7, 9.5, 42.1), Rect2(-116.75, -203.0, 9.5, 37.5),          # the open trenches
		Rect2(-121.5, -146.0, 4.0, 16.0),                                                          # the station stairwell
		Rect2(BOUNDS.position.x, RIVER[0], BOUNDS.size.x, RIVER[1] - RIVER[0])]                    # the river
	var rects := [BOUNDS]
	for h in ground_holes + OLD_GROUND: rects = _rects_minus(rects, h)
	for r in rects:
		var rr: Rect2 = r
		k.box(Vector3(rr.get_center().x, GROUND_TOP - 0.1, rr.get_center().y), Vector3(rr.size.x, 0.2, rr.size.y), ASPHALT, "asphalt")
	_done("Ground", k)

## axis-aligned rectangle subtraction (x, z as Rect2.x/.y)
static func _rects_minus(rects: Array, hole: Rect2) -> Array:
	var out := []
	for r in rects:
		var a: Rect2 = r
		if not a.intersects(hole): out.append(a); continue
		var h := a.intersection(hole)
		if h.position.y > a.position.y: out.append(Rect2(a.position.x, a.position.y, a.size.x, h.position.y - a.position.y))
		if h.end.y < a.end.y: out.append(Rect2(a.position.x, h.end.y, a.size.x, a.end.y - h.end.y))
		if h.position.x > a.position.x: out.append(Rect2(a.position.x, h.position.y, h.position.x - a.position.x, h.size.y))
		if h.end.x < a.end.x: out.append(Rect2(h.end.x, h.position.y, a.end.x - h.end.x, h.size.y))
	return out

# ================================================================ NORTH "Heights" — varied shapes
func _north() -> void:
	var k := _kit("North")
	# (city1-1107) the supertalls in their OWN batches: an 800 m piece in a cell's shared batch made that whole batch's box 800 m
	# tall — visible / in the sun's shadow pass from everywhere (renderbudget: high_back shadow draws 11 → 21, the lobby +19)
	var sky_k := _kit("Skyline")
	if OS.get_environment("IRIS_SKYLINE_SPLIT") != "1": sky_k.cell = 220.0; sky_k.cell_origin = Vector3(-80, 0, -300)   # (skyrb-1111: =1 ⇒ the default 110 m cells, the A/B) (skylevels-1111, RB2) the whole graded skyline (x −57…94, z −282…−94) in ONE cell: one batch per material, not ~4 (the 760 / 683 m towers opened new cells: +7–10 draws on lumen_tower_gallery)
	var rng := RandomNumberGenerator.new(); rng.seed = 71029
	var kinds := ["box", "box", "box", "box", "pair", "pair", "pair", "pair", "pair", "quad", "quad", "quad", "quad",
		"stepped", "stepped", "stepped", "stepped", "round", "round", "round", "roundstep", "twist", "twist", "twist",
		"arch", "arch", "keyhole", "keyhole"]
	# deterministic shuffle
	for i in range(kinds.size() - 1, 0, -1):
		var j := rng.randi_range(0, i); var tmp = kinds[i]; kinds[i] = kinds[j]; kinds[j] = tmp
	features.arches = []; features.keyholes = []; features.twists = []; features.rounds = []
	var boxy: Array = []           # bridgeable towers: {c, hx, hz, h}
	var ki := 0
	for bz in NZ:
		for bx in NX:
			if bz == HEIGHTS_C.z and abs(bx) < 30.0: continue
			var c := Vector3(bx, 0, bz)
			var d := Vector2(bx, bz - HEIGHTS_C.z).length()
			var hmax := lerpf(178.0, 72.0, clampf(d / 170.0, 0.0, 1.0))
			if Vector2(bx, bz).is_equal_approx(TOWER_LOT) and _tower_lot_taken():
				_north_block_void(rng, c, String(kinds[ki % kinds.size()]), hmax, boxy)   # (tower2-1105) Lumen Tower stands here
				ki += 1
				continue
			# (oldcityB-1114) D1 AURELION SQUARE (IRIS_OLDCITY_D1=1): a block under the re-laid district is not built (same draws, a
			# throwaway kit, its bridges flagged void: the rest of the Heights is unchanged) — city_tallcore.gd D1 builds that land
			if in_d1(Vector2(bx, bz), Vector2(12.75, 12.75)):
				_north_block_void(rng, c, String(kinds[ki % kinds.size()]), hmax, boxy, true)
				ki += 1
				continue
			# (aurspace-1107) AURELION'S FUTURE BASE: a block that touches the keep-out is not built (its random draws still happen,
			# into a throwaway kit, so every other block is as before); the plaza paves it (_future_base_plaza)
			if in_future_base(Vector2(bx, bz), Vector2(12.75, 12.75)) or (bz == DONUT_AT.z and abs(bx) < 30.0):
				_north_block_void(rng, c, String(kinds[ki % kinds.size()]), hmax, boxy, true)
				ki += 1
				continue
			var mv := _moved_block(Vector2(bx, bz))
			if mv != "":
				_north_block_void(rng, c, String(kinds[ki % kinds.size()]), hmax, boxy, true)   # the draws as before…
				k.box(c + Vector3(0, 0.03, 0), Vector3(25.5, 0.14, 25.5), WALK, "concrete")
				_moved_building(k, mv, c, hmax)                                                     # …a moved landmark here
				ki += 1
				continue
			var sky_i := _skyline_site(Vector2(bx, bz))
			if sky_i >= 0 and _tower_lot_taken() and OS.get_environment("IRIS_NO_SKYLINE") != "1":
				_north_block_void(rng, c, String(kinds[ki % kinds.size()]), hmax, boxy)   # (city1-1107) a supertall of the graded skyline here
				k.box(c + Vector3(0, 0.03, 0), Vector3(25.5, 0.14, 25.5), WALK, "concrete")
				_supertall(sky_k, SKYLINE[sky_i], sky_i)
				ki += 1
				continue
			k.box(c + Vector3(0, 0.03, 0), Vector3(25.5, 0.14, 25.5), WALK, "concrete")
			_north_block(k, rng, c, String(kinds[ki % kinds.size()]), hmax, boxy)
			ki += 1
	k.box(Vector3(0, 0.03, DONUT_AT.z), Vector3(62.0, 0.14, 25.5), Color(0.5, 0.48, 0.46, 0.0), "concrete")      # the donut plaza
	if d1_on(): _donut(k, D1B_DONUT, true)          # (oldcityD1b-1114) Zeke 11-14: the donut moves — to D1's east block (its old plaza stays, open)
	else: _donut(k, DONUT_AT)
	_sky_bridges(k, rng, boxy)
	_west_row(k)
	_future_base_plaza(k)
	if d1_on(): _d1b_lots(k, sky_k)
	_done("North", k)
	if not skyline_ring.is_empty() and OS.get_environment("IRIS_NO_SKYWALKS") != "1": _skywalks(sky_k)   # (skywalk-1111) in the skyline's own batches (env: the perf A/B)
	if not skywalks.is_empty(): print("[city] skywalks: %d (%s)" % [skywalks.size(), skywalks.map(func(w): return "%.0f m" % w.y)])
	if sky_k.pieces > 0: _done("Skyline", sky_k)
	else: sky_k.root.queue_free()

## (city1-1107) THE GRADED SKYLINE (Zeke 11-06 22:38:40 "Aurelion is so high there is nothing in between — add other TALL
## buildings, not as tall as Aurelion" + 22:5x "60–80 % of Aurelion's height, speckled around, the BIGGER ones CLOSER TO THE
## CENTRE" — also web-swing anchors on the way up). Aurelion's tip is 1,035 m (stage_tower.gd TOP_Y): the one INSIDE the
## flying cars' helix round its west helipad (37 m off) is 79 % (818 m), the ring 83–105 m off 70 / 66 %, the far row 61 %.
## SITES ARE KEEP-OUT CHECKED: every site's footprint (+ CAR_R + 2.5 m) is clear of every sky-lane leg, the helix up to /
## down from the 855 m roof pad and the interstate shuttles up to its top (+ 6 m) — measured on the plan built WITHOUT them
## (harness probes_c1_plan.gd), so the plan with them is the same tour; the sky lanes take them as obstacles anyway and
## CB13 sweeps every leg. Pads, the donut, the arches/keyholes and the last roundstep are never taken. Their blocks' own
## building is voided like Aurelion's (same random draws: the rest of the Heights is unchanged).
## [block (grid x, z), centre (x, z), footprint m, top m (spire tip)]
const SKYLINE := [
	[Vector2(-56.25, -244.0), Vector2(-50.75, -244.0), 14.0, 818.0],   # (aurspace-1107) was (−22.75, −240) 16 m: moved out of the future base
	[Vector2(56.25, -170.0), Vector2(58.25, -172.0), 18.0, 724.0],
	[Vector2(93.75, -207.0), Vector2(93.75, -207.0), 22.0, 724.0],
	[Vector2(93.75, -281.0), Vector2(93.75, -281.0), 22.0, 724.0],
	[Vector2(93.75, -170.0), Vector2(93.75, -170.0), 22.0, 683.0],
	[Vector2(18.75, -96.0), Vector2(18.75, -94.0), 20.0, 631.0],
	[Vector2(56.25, -96.0), Vector2(56.25, -96.0), 22.0, 631.0],
	[Vector2(93.75, -96.0), Vector2(93.75, -96.0), 22.0, 631.0],
	# (skycode-1111, DK-65 — Zeke 11-11: re-route the flying cars so the two SKY AIR lots by Aurelion hold towers ≥ 50 % of it)
	# the Sky Code's lift shafts retired the helix that flew over them, its street legs keep off them: 760 m 74 m out,
	# 683 m 105 m out (the graded skyline: the 818 m one is 70 m out, the 724s 82–107, the 683 105). Appended: SKYWALKS
	# keeps its indices.
	[Vector2(18.75, -170.0), Vector2(18.75, -170.0), 20.0, 760.0],
	[Vector2(-56.25, -170.0), Vector2(-56.25, -170.0), 22.0, 683.0]]
const SKY_SPIRE := 0.07                ## of the top: the spire (the body ends here, its tip is the site's top)
func _skyline_site(b: Vector2) -> int:
	for i in SKYLINE.size():
		if (SKYLINE[i][0] as Vector2).is_equal_approx(b): return i
	return -1

## one supertall: three setback tiers built as NESTED boxes that all stand on the ground (each tier's box runs from the street
## to its own top: the skyline stand-in makes an occluder of every one of them, full height), glass curtain wall, a lit band
## at each setback + the crown, a solid spire (a web anchor at the very top). Solid all the way: webs stick anywhere.
func _supertall(k: Kit, site: Array, idx := -1) -> void:
	var cc: Vector2 = site[1]; var w: float = site[2]; var top: float = site[3]
	var c := Vector3(cc.x, 0, cc.y)
	var body := top * (1.0 - SKY_SPIRE)
	var col := _c(Color(0.34, 0.42, 0.52).lerp(Color(0.5, 0.54, 0.6), fmod(absf(cc.x * 0.37 + cc.y * 0.11), 1.0)), Kit.STYLE_GLASS)
	var tiers := [[w, body * 0.5], [w * 0.8, body * 0.8], [w * 0.6, body]]
	var bands := sky_lobby_bands(idx) if idx >= 0 else []
	# (lobby5b-1114, DK-112) a tower that carries a skywalk is ENTERABLE: its outer tier is cut into solid pieces round a
	# street-lift storey + a sky-lobby storey per walk floor; the inner tiers (hidden inside it down there) start above the
	# top lobby — so no box fills a room, and the skyline stand-in's occluders (one per box piece) never wrap a room.
	var inner_from := 0.0 if bands.is_empty() else float(bands.back().y) + BKit.FH
	for ti in tiers.size():
		var tw: float = tiers[ti][0]; var th: float = tiers[ti][1]
		if bands.is_empty():
			k.box(c + Vector3(0, th * 0.5, 0), Vector3(tw, th, tw), col, "facade")
		elif ti > 0:
			k.box(c + Vector3(0, (inner_from + th) * 0.5, 0), Vector3(tw, th - inner_from, tw), col, "facade")
			_occ(k, AABB(c + Vector3(-tw * 0.5, inner_from, -tw * 0.5), Vector3(tw, th - inner_from, tw)))   # (skylobby-1114) elevated: the stand-in's own rule skips it
		else:
			_sky_tower_base(k, c, tw, th, col, bands, idx)
		k.box(c + Vector3(0, th - 0.6, 0), Vector3(tw + 0.5, 1.2, tw + 0.5), NEON[1] if top > 700.0 else NEON[2], "neon", false, Basis(), false, -1.0)   # the lit band at the setback (non-solid, inside the tier's own solid)
	k.box(c + Vector3(0, body + 4.0, 0), Vector3(w * 0.42, 8.0, w * 0.42), _c(col * 0.8, 0.0), "concrete")          # the crown's plant room (solid)
	k.pole(c + Vector3(0, body + 8.0, 0), c + Vector3(0, top, 0), 0.6, DARK, "steel", true, true, -1.0)               # the spire
	k.box(c + Vector3(0, top + 0.6, 0), Vector3(1.4, 1.2, 1.4), NEON[4], "neon", false, Basis(), false, -1.0)          # its beacon
	var t := _tower(c, Vector3(w, body + 8.0, w), col, "supertall", "skyline")
	t["pent"] = top - body - 8.0 + 1.0       # the spire over the roof (sky lanes: obstacle = s.y + 2 + pent ≥ the tip)
	t["top"] = top
	skyline_ring.append(t)

# ---------------------------------------------------------------- (lobby5b-1114, DK-112) ENTER THE SKYWALKS
## Zeke 11-12 23:06 (VR): "there's got to be a way to ENTER it — if there's a skywalk I want to actually WALK ON it, then ENTER
## and go THROUGH THE BUILDING" + 11-13: OPEN TOP (no roof: fly/swing in and DROP IN), every skywalk END gets a small LOBBY
## inside its tower at that floor (BARE for now; a real FLOOR + CEILING + walls) + PUBLIC ELEVATORS back down (DK-19).
## The MODULAR way: every enterable supertall is the same few pieces —
##   STREET-LIFT STOREY  the ground storey, a lit lift alcove cut into the street face the walk faces (one cab per sky lobby)
##   SKY-LOBBY STOREY    per walk floor: a 0.4 m curtain wall all round with a DOOR GAP where the deck meets the face, a stone
##                       floor flush with the deck, a ceiling with warm light strips, a lift CORE in the middle whose cab faces
##                       the door (walk straight in: door → cab), a bench pair + a low table off the path
##   SOLID PIECES        the tier's facade box between them (the floor under a lobby is the piece below; 0.3 m slab over it)
## The lifts are the teleport hub's pads (destinations.gd): the server checks you stand IN the cab and sends only you —
## "sky_<id>" up from the street, "skyg_<id>" down to the street (Teleport grants it: never an implausible hop).
const SKY_LOBBY_H := 3.9                ## a sky lobby's clear height (the storey 4.2 − a 0.3 m slab)
const SKY_DOOR_W := 4.8                 ## the door gap in the face (the deck is SKYWALK_W 4.4 wide)
const SKY_DOOR_H := 3.6
const SKY_WALL := 0.4                   ## the lobby storey's curtain wall
const SKY_CORE := 6.0                   ## the lift core in the middle (square)
const SKY_CAB := Vector2(2.6, 2.4)      ## a lift cab alcove: width (along the face), depth
const STREET_CAB := Vector2(2.8, 3.0)   ## the street lift alcove per cab (width, depth into the tower)
const SKY_FLOOR := Color(0.62, 0.6, 0.56, 0.0)
var sky_lifts: Array = []               ## [{id, tower, floor, y, sky_pad, ground_pad, sky_spots, ground_spots, n}] (City-local)
var sky_lobbies: Array = []             ## (tests) [{tower, floor, y, c, h, doors: [{n, off}], room: AABB, core: AABB, cab: AABB, props: [AABB]}]
## (skylobby-1114, DK-112) THE ENTERABLE TOWERS' OCCLUDERS. The skyline stand-in makes an occluder only of a box that stands on
## the GROUND (city_skyline.gd _occluder: never a sky bridge you fly under) — cutting the outer tier round the street storey + the
## sky lobbies and starting the inner tiers above the top lobby left the 6 enterable supertalls with NO occluder at all: c5btour
## on the tower's 3060 measured the skywalk deck 63 → 210 draws and a sky lobby 22 → 87 (IRIS_NO_SKYLOBBY=1 → 60 / 22), the
## whole city behind them drawn. So every solid piece of an enterable tower (tiers, the pieces between lobbies, the street
## storey, each lobby's curtain wall + lift core) is listed HERE, [AABB (kit-local), inset], and the stand-in turns them into
## occluders (kit root meta "occ_boxes"). None wraps a room (each is a solid piece; skywalk_unit SW12 checks both).
var sky_occ: Array = []
const SKY_OCC_INSET := 0.4              ## a solid piece's occluder sits this far inside each face (city_skyline OCC_INSET)
const SKY_WALL_OCC_INSET := 0.15        ## a 0.4 m curtain wall's: a 0.1 m sheet in its middle

## the sky-lobby storeys of SKYLINE tower i: [{floor, y, doors: [{n (outward, an axis), off (along the face from the centre), walk}]}]
## by floor (pure: the SKYWALKS table + the sites)
## (DK-112, Zeke 11-13 VR) the walks are OPEN-TOPPED: no glass roof — fly or swing in and drop onto the deck
static func sky_open_top() -> bool:
	return OS.get_environment("IRIS_SKYWALK_ROOF") != "1"

static func sky_lobby_bands(i: int) -> Array:
	if OS.get_environment("IRIS_NO_SKYWALKS") == "1" or OS.get_environment("IRIS_NO_SKYLOBBY") == "1": return []
	var by := {}
	for wi in SKYWALKS.size():
		var sw: Array = SKYWALKS[wi]
		var other := int(sw[1]) if int(sw[0]) == i else (int(sw[0]) if int(sw[1]) == i else -1)
		if other < 0: continue
		var a: Vector2 = SKYLINE[i][1]; var b: Vector2 = SKYLINE[other][1]
		var along_x := absf(b.x - a.x) > absf(b.y - a.y)
		var n := Vector3(signf(b.x - a.x), 0, 0) if along_x else Vector3(0, 0, signf(b.y - a.y))
		var off := ((a.y + b.y) * 0.5 - a.y) if along_x else ((a.x + b.x) * 0.5 - a.x)    # the walk's shared lateral line
		var fl := int(sw[2])
		if not by.has(fl): by[fl] = {"floor": fl, "y": fl * BKit.FH, "doors": []}
		by[fl].doors.append({"n": n, "off": off, "walk": wi})
	var out: Array = by.values()
	out.sort_custom(func(p, q): return p.floor < q.floor)
	# (d7c-vert-1115, Zeke 11-14 22:40 VR: "the tall towers should have REAL ELEVATORS you can ride in and ROOMS inside") + one OFFICE
	# storey OFFICE_UP floors over the top sky lobby: no skywalk door (curtain glass all round — a view), served by its own street cab
	# + cabin ride like every lobby, dressed with ONE desk-pod module instanced in a grid (_office_pods). IRIS_NO_OFFICE=1: off (A/B)
	if not out.is_empty() and OS.get_environment("IRIS_NO_OFFICE") != "1":
		var fo: int = int(out.back().floor) + OFFICE_UP
		out.append({"floor": fo, "y": fo * BKit.FH, "doors": [], "office": true, "n": out[0].doors[0].n})
	return out

const OFFICE_UP := 2                    ## the office storey: this many floors over the tower's top sky lobby
## a band's lift-core facing: its first walk's door, or (an office storey) the tower's street face
static func _band_n(bd: Dictionary) -> Vector3:
	return bd.doors[0].n if not (bd.doors as Array).is_empty() else bd.n

## the face frame of axis n: tangent (a positive axis across it)
static func _tan_of(n: Vector3) -> Vector3:
	return Vector3(absf(n.z), 0, absf(n.x))

## a box in a tower's (n, tangent) frame: u along n, v along the tangent, y up — centre c (the tower's base centre)
static func _uv_box(k: Kit, c: Vector3, n: Vector3, u0: float, u1: float, v0: float, v1: float, y0: float, y1: float, col: Color, mat: String, solid := true, shadow := true, vis := -1.0) -> AABB:
	if u1 - u0 < 0.005 or v1 - v0 < 0.005 or y1 - y0 < 0.005: return AABB()
	var tn := _tan_of(n)
	var ctr := c + n * ((u0 + u1) * 0.5) + tn * ((v0 + v1) * 0.5) + Vector3(0, (y0 + y1) * 0.5, 0)
	var sz := (Vector3(absf(n.x), 0, absf(n.z)) * (u1 - u0) + tn * (v1 - v0)) + Vector3(0, y1 - y0, 0)
	k.box(ctr, sz, col, mat, solid, Basis(), shadow, vis)
	return AABB(ctr - sz * 0.5, sz)

## (skylobby-1114) an enterable tower's solid piece → an occluder for the stand-in (see sky_occ); a piece too thin to hold one is skipped
func _occ(k: Kit, box: AABB, inset := SKY_OCC_INSET) -> void:
	if box.size.x <= 2.0 * inset + 0.05 or box.size.z <= 2.0 * inset + 0.05 or box.size.y <= 2.0 * inset + 0.05: return
	sky_occ.append([box, inset])
	if not k.root.has_meta("occ_boxes"): k.root.set_meta("occ_boxes", sky_occ)

## the outer tier of an enterable supertall: the street-lift storey, then solid pieces round each sky-lobby storey
func _sky_tower_base(k: Kit, c: Vector3, tw: float, th: float, col: Color, bands: Array, idx: int) -> void:
	var h := tw * 0.5
	var n0: Vector3 = bands[0].doors[0].n                       # the street face = the face the lowest walk leaves from
	var nb := bands.size()
	var gw := STREET_CAB.x * nb + 0.4 * (nb - 1)               # the street alcove: one cab per sky lobby, side by side
	var gd := STREET_CAB.y
	var gh := BKit.FH
	_occ(k, _uv_box(k, c, n0, -h, h - gd, -h, h, 0.0, gh, col, "facade"))              # the ground storey round the alcove
	_occ(k, _uv_box(k, c, n0, h - gd, h, -h, -gw * 0.5, 0.0, gh, col, "facade"))
	_occ(k, _uv_box(k, c, n0, h - gd, h, gw * 0.5, h, 0.0, gh, col, "facade"))
	_uv_box(k, c, n0, h - gd, h, -gw * 0.5, gw * 0.5, 0.0, 0.1, SKY_FLOOR, "concrete")                    # the alcove's floor
	_uv_box(k, c, n0, h - 0.5, h, -gw * 0.5 - 0.05, gw * 0.5 + 0.05, gh - 0.4, gh - 0.3, BKit.CYAN, "neon", false, false, -1.0)   # its lit lintel
	var y0 := gh
	for bi in nb:
		var bd: Dictionary = bands[bi]
		var y: float = bd.y
		_occ(k, _uv_box(k, c, n0, -h, h, -h, h, y0, y - 0.1, col, "facade"))             # the solid piece under the lobby
		_sky_lobby(k, c, h, bd, idx)
		y0 = y + SKY_LOBBY_H
		# the street cab for this lobby (its pad: destinations.gd) + the cab in the lobby's core
		var tn := _tan_of(n0)
		var gv := -gw * 0.5 + STREET_CAB.x * 0.5 + bi * (STREET_CAB.x + 0.4)
		var gp := c + n0 * (h - gd * 0.5) + tn * gv + Vector3(0, 0.1, 0)
		if bi > 0: _uv_box(k, c, n0, h - gd, h - 0.3, gv - STREET_CAB.x * 0.5 - 0.4, gv - STREET_CAB.x * 0.5, 0.1, gh - 0.3, col * 0.7, "concrete")   # a fin between cabs (concrete: the tower's existing batch — a steel one was a draw of its own, skylobby-1114)
		var nl: Vector3 = _band_n(bd)
		var sp := c + nl * (SKY_CORE * 0.5 - SKY_CAB.y * 0.5) + Vector3(0, y, 0)
		var id := "%d_%d" % [idx, int(bd.floor)]
		var gs := []; var ss := []
		for dv in [0.0, -1.2, 1.2]:
			gs.append(c + n0 * (h + 1.4) + tn * (gv + dv) + Vector3(0, 0.1, 0))
			ss.append(sp + nl * (SKY_CAB.y * 0.5 + 1.8) + _tan_of(nl) * dv)
		sky_lifts.append({"id": id, "tower": idx, "floor": int(bd.floor), "y": y, "sky_pad": sp, "ground_pad": gp, "sky_spots": ss, "ground_spots": gs, "n": nl, "n0": n0, "office": bool(bd.get("office", false))})
		_sky_lift_ride(k, sky_lifts.back())
	_occ(k, _uv_box(k, c, n0, -h, h, -h, h, y0, th, col, "facade"))                      # the rest of the tier (its slab over the top lobby)

## (d7c-vert-1115, Zeke 11-14 VR: "Street · Public Lift · Ground Floor acts like a TELEPORT" → a REAL ELEVATOR RIDE) each public
## lift = two LiftRides (lift_ride.gd: measured, server-authoritative — never a teleport) in a CLOSED CABIN with sliding doors:
##   UP    step into the street cab → its door closes (a 1 s dwell) → the cabin glides into the tower under the sky cab, rises the
##         shaft at SKY_RIDE_V, stops in the sky cab → its door opens (dwell) → you walk out onto the lobby's arrival spot
##   DOWN  the same backwards: sky cab → down the shaft → out through the street cab onto the sidewalk
## Each landing: a flush cyan pad (the kit's neon box batch) + a "PUBLIC LIFT" board over the cab. Rides: unit/skywalk_unit SW14/SW15.
const SKY_RIDE_V := [1.0, 3.0, 20.0, 1.0, 1.2]          ## per-leg peak m/s: dwell, the glide in, the SHAFT, dwell, the walk out
const SKY_PAD := Vector2(1.6, 0.02)                      ## the landing pad: side, thickness
const PadLift := preload("res://scripts/kit/pad_lift.gd")
var sky_rides: PadLift = null                            ## every public lift's two rides (big-local; registered on every peer)
func _sky_lift_ride(k: Kit, L: Dictionary) -> void:
	if sky_rides == null:
		sky_rides = PadLift.new(); sky_rides.name = "SkyLiftRides"; add_child(sky_rides)
	var gp: Vector3 = L.ground_pad; var sp: Vector3 = L.sky_pad
	var under := Vector3(sp.x, gp.y, sp.z)                   # the shaft's foot, inside the tower under the sky cab
	var up_out: Vector3 = L.sky_spots[0]; var dn_out: Vector3 = L.ground_spots[0]
	var n0: Vector3 = L.n0; var nl: Vector3 = L.n
	sky_rides.add("sky lift up " + str(L.id), [gp, gp, under, sp, sp, up_out], 0.9, SKY_RIDE_V, {"a": n0, "b": nl, "until": 4})
	sky_rides.add("sky lift down " + str(L.id), [sp, sp, under, gp, gp, dn_out], 0.9, [1.0, SKY_RIDE_V[2], SKY_RIDE_V[1], 1.0, 1.2], {"a": nl, "b": n0, "until": 4})
	for pr in [[gp, n0, "PUBLIC LIFT · %s %d m\nSTEP IN" % ["OFFICES" if L.get("office", false) else "SKY LOBBY", roundi(float(L.y))], STREET_CAB.y * 0.5 + 0.06, BKit.FH - 0.85],
			[sp, nl, "PUBLIC LIFT · STREET\nSTEP IN", SKY_CAB.y * 0.5 + 0.06, 3.45]]:
		var at: Vector3 = pr[0]; var n: Vector3 = pr[1]
		k.box(at + Vector3(0, SKY_PAD.y * 0.5 + 0.005, 0), Vector3(SKY_PAD.x, SKY_PAD.y, SKY_PAD.x), BKit.CYAN, "neon", false, Basis(), false, -1.0)
		var lb := Label3D.new(); lb.text = pr[2]; lb.font_size = 36; lb.pixel_size = 0.01; lb.outline_size = 0
		TextBoard.board(lb); lb.modulate = Color(0.75, 0.95, 1.0); lb.visibility_range_end = 30.0
		lb.position = at + n * float(pr[3]) + Vector3(0, float(pr[4]), 0); lb.rotation = Vector3(0, atan2(n.x, n.z), 0)
		lb.set_meta("sky_lift", str(L.id))
		k.root.add_child(lb)

## one sky-lobby storey (floor y … y + SKY_LOBBY_H) inside the half-width-h footprint at c
func _sky_lobby(k: Kit, c: Vector3, h: float, bd: Dictionary, idx: int) -> void:
	var y: float = bd.y; var top := y + SKY_LOBBY_H
	var wall := _c(Color(0.3, 0.38, 0.46), Kit.STYLE_GLASS)
	var rec := {"tower": idx, "floor": int(bd.floor), "y": y, "c": c, "h": h, "doors": bd.doors.map(func(d): return {"n": d.n, "off": d.off}), "props": []}
	# the floor: a stone slab flush with the deck (the solid piece below stops 0.1 m under it)
	k.box(c + Vector3(0, y - 0.05, 0), Vector3(h * 2.0, 0.1, h * 2.0), SKY_FLOOR, "concrete", true, Basis(), true, -1.0)
	# the ceiling: the slab's underside (the piece above starts at `top`) + warm light strips across it
	for s in [-0.62, 0.62]:                                    # (off the core)
		k.box(c + Vector3(s * h, top - 0.03, 0), Vector3(0.3, 0.06, h * 1.6), BKit.WARM, "neon", false, Basis(), false, -1.0)
	# the curtain wall, four sides: ±X full length, ±Z between them (no corner overlap); a door gap where each walk meets the face
	for n in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var ends := Vector2(-h, h) if absf(n.x) > 0.5 else Vector2(-h + SKY_WALL, h - SKY_WALL)
		var tn := _tan_of(n)
		var gaps := []
		for d in bd.doors:
			if (d.n as Vector3).is_equal_approx(n): gaps.append(float(d.off))
		gaps.sort()
		var v := ends.x
		for g in gaps:
			var g0: float = g - SKY_DOOR_W * 0.5; var g1: float = g + SKY_DOOR_W * 0.5
			_occ(k, _uv_box(k, c, n, h - SKY_WALL, h, v, g0, y, top, wall, "facade"), SKY_WALL_OCC_INSET)
			_uv_box(k, c, n, h - SKY_WALL, h, g0, g1, y + SKY_DOOR_H, top, wall, "facade")        # the lintel
			_uv_box(k, c, n, h - SKY_WALL - 0.02, h - SKY_WALL, g0 + 0.1, g1 - 0.1, y + SKY_DOOR_H - 0.06, y + SKY_DOOR_H, BKit.CYAN, "neon", false, false, -1.0)
			v = g1
		_occ(k, _uv_box(k, c, n, h - SKY_WALL, h, v, ends.y, y, top, wall, "facade"), SKY_WALL_OCC_INSET)
	# the lift core: a square in the middle, its cab alcove facing the (first) door — walk straight in from the deck
	var nl: Vector3 = _band_n(bd)
	var S := SKY_CORE * 0.5
	var cw := SKY_CAB.x * 0.5
	var core_col := _c(Color(0.24, 0.23, 0.22), 0.0)
	_occ(k, _uv_box(k, c, nl, -S, S - SKY_CAB.y, -S, S, y, top, core_col, "concrete"))
	_occ(k, _uv_box(k, c, nl, S - SKY_CAB.y, S, -S, -cw, y, top, core_col, "concrete"))
	_occ(k, _uv_box(k, c, nl, S - SKY_CAB.y, S, cw, S, y, top, core_col, "concrete"))
	_uv_box(k, c, nl, S - 0.3, S, -cw - 0.05, cw + 0.05, y + 3.0, y + 3.12, BKit.CYAN, "neon", false, false, -1.0)   # the cab's lit lintel
	rec["core"] = AABB(c + Vector3(-S, y, -S), Vector3(SKY_CORE, SKY_LOBBY_H, SKY_CORE))
	var tl := _tan_of(nl)
	var cab_c := c + nl * (S - SKY_CAB.y * 0.5)
	rec["cab"] = AABB(cab_c - (Vector3(absf(nl.x), 0, absf(nl.z)) * SKY_CAB.y + tl * SKY_CAB.x) * 0.5 + Vector3(0, y, 0), (Vector3(absf(nl.x), 0, absf(nl.z)) * SKY_CAB.y + tl * SKY_CAB.x) + Vector3(0, 2.9, 0))
	# a bench pair + a low table on each side of the door → cab path (only when the lobby has one door: nothing in a path)
	if bd.doors.size() == 1:
		var off: float = bd.doors[0].off
		for sv in [-1.0, 1.0]:
			var vc: float = sv * (h - SKY_WALL - 2.6)
			if absf(vc - off) < SKY_DOOR_W * 0.5 + 2.0: continue
			for su in [-1.6, 1.6]:                              # two of the tested couches facing each other over the table
				var cpos: Vector3 = c + nl * su + _tan_of(nl) * vc + Vector3(0, y, 0)
				var ab := _sky_couch(cpos, -nl * signf(su))
				rec.props.append(ab)
			_uv_box(k, c, nl, -0.5, 0.5, vc - 0.6, vc + 0.6, y, y + 0.4, SKY_FLOOR, "concrete", true, true, -1.0)
			rec.props.append(_uv_aabb(c, nl, -0.5, 0.5, vc - 0.6, vc + 0.6, y, y + 0.4))
	if bd.get("office", false): _office_pods(k, c, h, y, nl, rec)
	rec["office"] = bool(bd.get("office", false))
	rec["room"] = AABB(c + Vector3(-h + SKY_WALL, y, -h + SKY_WALL), Vector3(2.0 * (h - SKY_WALL), SKY_LOBBY_H, 2.0 * (h - SKY_WALL)))
	sky_lobbies.append(rec)

## (d7c-vert-1115) THE OFFICE STOREY's dressing, the MODULAR way (skill modular-city-building: make ONE piece, instance it): ONE
## desk POD — a desk top on a solid modesty panel, a low privacy screen behind it, a dark monitor with a lit edge — placed on a
## grid over the floor, clear of the lift core (+ OFFICE_CORE_GAP), of the lane from the cab to the glass (|v| < OFFICE_LANE: the
## arrival spots stand in it) and of the curtain wall (OFFICE_WALL_GAP). Kit boxes in the batches the lobby already uses.
const OFFICE_POD := Vector2(1.6, 0.8)   ## the desk: width (along v), depth (along u)
const OFFICE_PITCH := Vector2(3.2, 2.6) ## the grid: along u (row to row: a 1.6 m aisle + the chair), along v (pod to pod)
const OFFICE_LANE := 2.6                ## m either side of the cab's axis kept clear (the arrival spots at ±1.2)
const OFFICE_CORE_GAP := 1.5
const OFFICE_WALL_GAP := 1.0
func _office_pods(k: Kit, c: Vector3, h: float, y: float, nl: Vector3, rec: Dictionary) -> void:
	var S := SKY_CORE * 0.5
	var lim := h - SKY_WALL - OFFICE_WALL_GAP
	var desk := _c(Color(0.55, 0.5, 0.44), 0.0); var panel := _c(Color(0.3, 0.32, 0.36), 0.0)
	var n := 0
	var u := -lim + OFFICE_POD.y * 0.5
	while u <= lim - OFFICE_POD.y * 0.5 - 0.9:                  # (the chair space in front of each desk: 0.9 m toward +u)
		var v := -lim + OFFICE_POD.x * 0.5
		while v <= lim - OFFICE_POD.x * 0.5:
			var near_core := absf(u) < S + OFFICE_CORE_GAP + OFFICE_POD.y and absf(v) < S + OFFICE_CORE_GAP + OFFICE_POD.x * 0.5
			var in_lane := u > -S and absf(v) < OFFICE_LANE + OFFICE_POD.x * 0.5
			if not near_core and not in_lane:
				var u0 := u - OFFICE_POD.y * 0.5; var u1 := u + OFFICE_POD.y * 0.5
				var v0 := v - OFFICE_POD.x * 0.5; var v1 := v + OFFICE_POD.x * 0.5
				_uv_box(k, c, nl, u0, u1, v0, v1, y + 0.71, y + 0.75, desk, "concrete", true, true, -1.0)                  # the desk top
				_uv_box(k, c, nl, u0, u0 + 0.06, v0 + 0.05, v1 - 0.05, y, y + 0.71, panel, "concrete", true, true, -1.0)   # its modesty panel
				_uv_box(k, c, nl, u0 - 0.06, u0, v0, v1, y, y + 1.25, panel, "concrete", true, true, -1.0)                 # the privacy screen
				_uv_box(k, c, nl, u0 + 0.1, u0 + 0.14, v - 0.3, v + 0.3, y + 0.75, y + 1.12, Color(0.06, 0.07, 0.08, 0.0), "concrete", false, true, -1.0)   # the monitor (shadowed: the concrete batch already there — SW13)
				_uv_box(k, c, nl, u0 + 0.14, u0 + 0.15, v - 0.27, v + 0.27, y + 0.78, y + 1.09, BKit.CYAN * 0.5, "neon", false, false, -1.0)   # its lit screen
				rec.props.append(_uv_aabb(c, nl, u0 - 0.06, u1, v0, v1, y, y + 1.25))
				n += 1
			v += OFFICE_PITCH.y
		u += OFFICE_PITCH.x
	rec["pods"] = n

## (Zeke 11-13 13:37: "drop in props that already work — a couch, a table") a STATIC copy of the tested grey couch (data/
## furniture.json couch_grey_midcentury: its model, its size; origin bottom-centre, front +Z) facing `front`; ONE box collider
## (a primitive: research/bonelab_prop_collision_2026-11-13.md), drawn ≤ 40 m. Not a grabbable prop (no net entity, 10 lobbies).
const SKY_COUCH := "couch_grey_midcentury"
var _couch_row := {}
func _sky_couch(at: Vector3, front: Vector3) -> AABB:
	if _couch_row.is_empty():
		var j = JSON.parse_string(FileAccess.get_file_as_string("res://data/furniture.json"))
		_couch_row = j.get(SKY_COUCH, {}) if j is Dictionary else {}
	var sz := Vector3(1.936, 0.827, 0.895)
	if _couch_row.get("size") is Array: sz = Vector3(float(_couch_row.size[0]), float(_couch_row.size[1]), float(_couch_row.size[2]))
	var b := Basis(Vector3.UP, atan2(front.x, front.z))
	var g := Node3D.new(); g.name = "SkyCouch%d" % sky_couches; sky_couches += 1
	g.transform = Transform3D(b, at); add_child(g)
	var path := str(_couch_row.get("model", ""))
	var ps = load(path) if path != "" and ResourceLoader.exists(path) else null
	if ps is PackedScene:
		var m: Node = (ps as PackedScene).instantiate(); g.add_child(m)
		for gi in m.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).visibility_range_end = 40.0; (gi as GeometryInstance3D).visibility_range_end_margin = 4.0
			(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sb := StaticBody3D.new(); sb.set_meta("surface", "cotton_fabric"); g.add_child(sb)
	var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = sz; cs.shape = bs; cs.position = Vector3(0, sz.y * 0.5, 0); sb.add_child(cs)
	var ext := (b * Vector3(sz.x, 0, sz.z)).abs()
	return AABB(at - Vector3(ext.x, 0, ext.z) * 0.5, Vector3(ext.x, sz.y, ext.z))
var sky_couches := 0

static func _uv_aabb(c: Vector3, n: Vector3, u0: float, u1: float, v0: float, v1: float, y0: float, y1: float) -> AABB:
	var tn := _tan_of(n); var na := Vector3(absf(n.x), 0, absf(n.z))
	var ctr := c + n * ((u0 + u1) * 0.5) + tn * ((v0 + v1) * 0.5)
	var sz := na * (u1 - u0) + tn * (v1 - v0)
	return AABB(ctr - sz * 0.5 + Vector3(0, y0, 0), sz + Vector3(0, y1 - y0, 0))

## (skywalk-1111, DK-38 — Zeke: "SKYWALKS between buildings (they're very tall)") enclosed glass SKYWALKS between the graded
## skyline's neighbouring supertalls, the building kit's own bridge (BuildingKit.skywalk: steel deck, glass walls + roof, lit
## edges, solid: you stand on its roof, webs stick to any of it) + a lit portal on each tower's face. Real ones set the
## heights: the Petronas Towers' skybridge spans 58 m at floors 41–42 (170 m); Marina Bay Sands' SkyPark crosses its three
## towers at ~200 m; Raffles City Chongqing's "Crystal" links four towers 250 m up. Every deck is on Aurelion's floor grid
## (floor n ⇒ y = n·FH, FH 4.2 m) and ABOVE the flying cars: the sky lanes, the interstate shuttles and the helix to the
## 855 m pad run at 79–170 m round these towers (probes_c1_plan) — so every walk is ≥ 200 m up (skycode-1111: ≥ 206 m — the
## Sky Code keeps 10 m between a walk and every band incl. the CODE band; E2 left the Petronas homage's 168 m). They're in `bridges` too: the sky planner takes them as
## obstacles like every other bridge (its plan is unchanged — skywalk_unit SW3). Pairs face each other across ONE street
## (no diagonals), each deck straight (the shared lateral line lies on both faces), never at a tier's setback band.
## [SKYLINE index a, SKYLINE index b, floor]
const SKYWALKS := [
	# (skycode-1111, Zeke 11-11 "you wouldn't want people getting scared"): every walk keeps ≥ 10 m between it and every flycar
	# band INCLUDING the CODE band (190 m, a sphere top at 193 m) ⇒ every deck underside ≥ 203 m: E1 48 → 49, E2 40 → 51 (the
	# Petronas-height 168 m walk was 4.6 m over the westbound level's car tops)
	[2, 3, 49],      # E1  724 ↔ 724 m over the landing-pad tower between them: 206 m, 52 m long — Marina Bay height
	[2, 4, 51],      # E2  724 ↔ 683 m, 214 m, a 15 m hop (was the Petronas homage at 168 m)
	[1, 4, 52],      # N1  724 ↔ 683 m across the avenue east, 218 m (a shuttle passes under at 130–150 m)
	[5, 6, 50],      # S1  the south row: 631 ↔ 631 m, 210 m
	[6, 7, 56]]      # S2  631 ↔ 631 m, 235 m — the Crystal's height class
const SKYWALK_W := 4.4                 ## BuildingKit.skywalk's deck width
const BKit := preload("res://scripts/building_kit.gd")
## the half-width of supertall `t`'s tier at height y (the three setback tiers of _supertall)
static func supertall_half(t: Dictionary, y: float) -> float:
	var w: float = t.s.x; var body: float = float(t.top) * (1.0 - SKY_SPIRE)
	return w * 0.5 if y < body * 0.5 else (w * 0.4 if y < body * 0.8 else w * 0.3)
## the walks' geometry from the built supertalls (pure: same towers ⇒ same walks) — [{a, b, floor, y, pa, pb, n, along_x}]
static func skywalk_plan(ring: Array) -> Array:
	var by := {}
	for t in ring: by[Vector2(t.c.x, t.c.z)] = t
	var out := []
	for sw in skywalks_list():
		var ta = by.get(skyline_centre(sw[0])); var tb = by.get(skyline_centre(sw[1]))
		if ta == null or tb == null: continue                     # (a site not built: IRIS_NO_SKYLINE / no tower lot)
		var y: float = int(sw[2]) * BKit.FH
		var ca: Vector3 = ta.c; var cb: Vector3 = tb.c
		var along_x := absf(cb.x - ca.x) > absf(cb.z - ca.z)
		var ha := supertall_half(ta, y); var hb := supertall_half(tb, y)
		var lat := ((ca.z + cb.z) if along_x else (ca.x + cb.x)) * 0.5      # one straight deck: the shared lateral line
		var sg := signf((cb.x - ca.x) if along_x else (cb.z - ca.z))
		var pa := Vector3(ca.x + sg * ha, y, lat) if along_x else Vector3(lat, y, ca.z + sg * ha)
		var pb := Vector3(cb.x - sg * hb, y, lat) if along_x else Vector3(lat, y, cb.z - sg * hb)
		out.append({"a": int(sw[0]), "b": int(sw[1]), "floor": int(sw[2]), "y": y, "pa": pa, "pb": pb,
			"n": Vector3(sg, 0, 0) if along_x else Vector3(0, 0, sg), "along_x": along_x})
	return out
func _skywalks(k: Kit) -> void:
	BKit._ensure_materials()
	for w in skywalk_plan(skyline_ring):
		var pa: Vector3 = w.pa; var pb: Vector3 = w.pb; var n: Vector3 = w.n; var along_x: bool = w.along_x; var y: float = w.y
		var r: Dictionary = BKit.skywalk(k, {"at": pa, "normal": n}, {"at": pb, "normal": -n}, sky_open_top())
		for e in [[pa, n], [pb, -n]]:                                         # the portal on each face (non-solid, inside the walk's ends)
			var at: Vector3 = e[0]; var nn: Vector3 = e[1]
			var side := Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
			var o := at + nn * 0.3
			var lw := Vector3(0.6, 0.4, SKYWALK_W + 0.6) if along_x else Vector3(SKYWALK_W + 0.6, 0.4, 0.6)
			k.box(o + Vector3(0, 3.9, 0), lw, BKit.GRAPHITE, "steel", false, Basis(), false, BKit.VIS_MID)
			k.box(o + Vector3(0, 3.66, 0), lw * Vector3(1.0, 0.15, 1.0), BKit.CYAN, "neon", false, Basis(), false, BKit.VIS_MID)
			for sd in [-1.0, 1.0]:
				var pz := Vector3(0.6, 4.1, 0.3) if along_x else Vector3(0.3, 4.1, 0.6)
				k.box(o + side * sd * (SKYWALK_W * 0.5 + 0.15) + Vector3(0, 1.85, 0), pz, BKit.GRAPHITE, "steel", false, Basis(), false, BKit.VIS_MID)
		var mid := (pa + pb) * 0.5 + Vector3(0, 1.65, 0)
		var L: float = r.len
		bridges.append({"at": mid, "size": Vector3(L, 4.2, SKYWALK_W) if along_x else Vector3(SKYWALK_W, 4.2, L), "skywalk": true})
		skywalks.append({"a": w.a, "b": w.b, "floor": w.floor, "y": y, "len": L, "ends": [pa, pb], "axis": "x" if along_x else "z",
			"lateral": r.lateral, "facing": r.facing, "open_top": r.open_top, "w": r.w, "rail_col_h": r.rail_col_h})

## (skywalk-1111, DK-38 — Zeke: "toward the CENTER nothing under 50 % of Aurelion's height") THE TALL CORE. Its centre is
## Aurelion; its radius is the ring the graded skyline stands in: the nearest seven supertalls are 70–106 m off (block
## centres), so CENTRE_R = 110 m takes that whole ring (+ half a street). The master plan v3 draws the GROWN core at 470 m
## (scratch plan_master3.py) — that's the city to come; today's Heights ends ~110 m out on the west (the viaduct, Kowloon)
## and the interstate south, so the rule is enforced on today's ring and grows with the city. Inside it every BUILDING
## (city.towers: the Heights' blocks, the west row, the supertalls) must be ≥ CENTRE_MIN × Aurelion's tip, except the
## deliberate low things (CENTRE_EXEMPT + in_future_base): streets, the interstate, the viaduct, ground, plaza and cars are
## not buildings (not in `towers`). Checked over the GENERATED city (centre_report; harness unit/skywalk_unit SW1).
const CENTRE_R := 110.0
const CENTRE_MIN := 0.5
## lots (block centre, x/z) that stay low inside the core, and why
const CENTRE_EXEMPT := {
	# the landing-pad towers (Zeke 11-01 "7 flying cars … land on a pad"): flat 79–121 m roofs ARE the network (SkyLanes.PAD_WANT)
	Vector2(93.75, -244.0): "flycar landing pad (PAD_WANT 2)",
	Vector2(-90.0, -244.0): "flycar landing pad (PAD_WANT 3)",
	Vector2(-56.25, -207.0): "flycar landing pad (PAD_WANT 5)",
	Vector2(-18.75, -170.0): "flycar landing pad (PAD_WANT 6)",
	# the swing-through set pieces (Zeke 10-29 "a gate to swing through"): an arch is two slabs + a crown, ~75 m
	Vector2(-56.25, -281.0): "the ARCH (swing gate)",
	# (skycode-1111) the two SKY AIR lots (18.75, −170) + (−56.25, −170) are no longer exempt: the Sky Code re-routed the
	# flying cars (lift shafts, street legs) and both are SKYLINE supertalls now (760 / 683 m)
	}
## every building inside the core under CENTRE_MIN × top (Aurelion's tip) that ISN'T exempt: [{c, h, shape, why}] (empty = the rule holds)
static func centre_report(all_towers: Array, aur: Vector2, top: float) -> Dictionary:
	var bad := []; var exempt := []; var ok := []
	for t in all_towers:
		var c := Vector2((t.c as Vector3).x, (t.c as Vector3).z)
		var d := c.distance_to(aur)
		if d < 1.0 or d > CENTRE_R: continue                          # Aurelion itself / outside the core
		var h: float = float(t.get("top", (t.s as Vector3).y))
		var row := {"c": c, "d": d, "h": h, "shape": str(t.get("shape", "")), "district": str(t.get("district", ""))}
		if h >= CENTRE_MIN * top: ok.append(row); continue
		var why := ""
		if in_future_base(c, Vector2((t.s as Vector3).x, (t.s as Vector3).z) * 0.5): why = "Aurelion's future base"
		var ex := centre_exempt()
		for key in ex:
			if (key as Vector2).distance_to(c) < 12.75: why = ex[key]
		row["why"] = why
		if why == "": bad.append(row)
		else: exempt.append(row)
	return {"bad": bad, "exempt": exempt, "tall": ok, "r": CENTRE_R, "min_h": CENTRE_MIN * top}

## (aurspace-1107) AURELION'S FUTURE BASE (Zeke 11-07 15:1x: "maybe the base is about 3x bigger than it is now … for now make
## actual space so it can be three times bigger — some buildings around it need to be moved away and/or deleted"). Aurelion is
## NOT enlarged yet. Today's base = its ground tier, the 25 × 25 m lot (stage_tower.gd LOT, TIERS[0] ±12.5 round AT (18.75, −244)).
## 3× its width and depth, same centre ⇒ 75 × 75 m (9× the area). + a 6 m plaza ring ⇒ the KEEP-OUT, 87 × 87 m: no generator
## builds there (in_future_base — the Heights' blocks, parked cars, sky bridges, the skyline). Every block that touches it is
## cleared (the 8 round Aurelion's lot) and paved as one temporary PLAZA, FUTURE_PLAZA = those blocks' sidewalk squares + the
## streets between them. What stood there: the 818 m supertall → the block west (SKYLINE[0]: the only lot inside the flycar
## helix that clears it + Skyway 1), the DONUT → two rows south (DONUT_AT, the avenue at z −133: its two blocks cleared like the
## old ones), the far-north landing-pad tower + the keyholes (+ the one under the donut's new site) → the new WEST ROW (x −90).
## The SKY TOUR needs ≥ 3/4 of its pad legs on an interstate (CB13i) and pad 2 (93.75, −244) is boxed in by supertalls: with
## the far-north pad west of Skyway 1 the tour only reaches 6/7 if the CENTRE pad moves west too — so the centre pad tower is
## built on the twist block (−18.75, −170) (MOVED_BLOCKS; the twist → the west row) and the old pad tower (18.75, −170) stays
## as a plain tower. Deleted: a stepped tower, 4 pair towers (+ 2 under the donut), 4 sky bridges, ~18 parked cars, Lumen's
## corner signs + kerb glow on the plaza. Every voided lot still makes its random draws (a throwaway kit): the rest of the
## city is unchanged.
const AURELION_BASE := Rect2(6.25, -256.5, 25.0, 25.0)           ## today's base (x, z, w, d City-local)
const AURELION_FUTURE_BASE := Rect2(-18.75, -281.5, 75.0, 75.0)  ## 3× the width + depth, same centre
const AURELION_FUTURE_MARGIN := 6.0                               ## the plaza / sidewalk ring round it
const AURELION_KEEPOUT := Rect2(-24.75, -287.5, 87.0, 87.0)      ## = AURELION_FUTURE_BASE.grow(AURELION_FUTURE_MARGIN)
const FUTURE_PLAZA := Rect2(-31.5, -293.75, 100.5, 99.5)          ## the cleared blocks (x −31.5…69, z −293.75…−194.25), paved
## does a footprint centred at p (half size `half`, x/z) touch Aurelion's future base + its ring? (every generator asks this)
static func in_future_base(p: Vector2, half := Vector2.ZERO) -> bool:
	return Rect2(p - half, half * 2.0).intersects(AURELION_KEEPOUT, false)

## (oldcityB-1114) D1 — AURELION SQUARE re-laid on the tall core's grid (city_tallcore.gd D1, plan research/oldcityB_plan_2026-11-14.md):
## on when IRIS_OLDCITY_D1=1. Does a footprint centred at p (half `half`) reach into its land?
const TC_SCRIPT := "res://scripts/city_tallcore.gd"
static func d1_on() -> bool:
	return OS.get_environment("IRIS_OLDCITY_D1") == "1" and OS.get_environment("IRIS_NO_TALLCORE") != "1"
static func in_d1(p: Vector2, half := Vector2.ZERO) -> bool:
	if not d1_on(): return false
	var a: Rect2 = load(TC_SCRIPT).D1_AREA
	return Rect2(p - half, half * 2.0).intersects(a, false)
## the future base's plaza slab: FUTURE_PLAZA, clipped to Aurelion Square under D1 (its sidewalks + the x 75 street stay theirs)
func d1_future_plaza() -> Rect2:
	if not d1_on(): return FUTURE_PLAZA
	return FUTURE_PLAZA.intersection(load(TC_SCRIPT).D1_SQUARE)

## (oldcityD1b-1114, DK-27 — Zeke 11-14 ~12:5x answers) D1b: what D1 displaced, re-sited ON D1's land so the sky tour is whole
## again (city_skylanes pad_want / extra_bays) and the graded skyline keeps its order:
##   the 818 m HELIX supertall (SKYLINE[0], "bring it back on the new lot") → Aurelion Square's WEST STRIP at (−50, −244): the spot
##     probes_c1_plan proved clear of every sky lane (was −50.75 on the Heights lot; 0.75 m east so its 14 m footprint stays on the
##     square, 5.5 m = CAR_R + 2.5 off Skyway 1's centreline). Its skywalk: N–S to the 683 m at (−56.25, −170) over the seam street.
##   the 3 displaced LANDING-PAD towers ("split them, 2 + 1"): 2 on the west strip (pads 3 + 4/"5"), 1 in the EAST BLOCK (pad 2,
##     the garage) — CENTRE_EXEMPT lots (a pad tower is 50–130 m, a flat roof: never a kit tower).
##   the DONUT ("has to be moved — put it where you can … swing through … the hologram in the middle") → the EAST BLOCK, its ring's
##     axis E–W (the 54 m ring runs along the 115 m block, the hole faces the x 75 street + Aurelion): it REPLACES D1's 760 m kit
##     tower, which stood under Crosstown 22's line (the street-tier levels could not fit: 129 → 192 m, into the skywalks) and was
##     taller than the 724 m nearer Aurelion (the graded skyline: bigger nearer the centre).
## A SECOND DONUT (Zeke: "eventually … another donut building"): NOT built — see research/oldcityD1b_1114/README.md for the site.
const D1B_HELIX := Vector2(-50.0, -244.0)
const D1B_DONUT := Vector3(109.5, 0.0, -235.0)
const D1B_PADS := [[Vector2(-47.5, -216.5), Vector3(18.0, 104.0, 20.0), "flycar landing pad (PAD_WANT 4, D1 west strip)"],
	[Vector2(-47.5, -275.0), Vector3(18.0, 112.0, 20.0), "flycar landing pad (PAD_WANT 3, D1 west strip)"],
	[Vector2(109.5, -280.0), Vector3(20.0, 80.0, 20.0), "flycar landing pad (PAD_WANT 2, D1 east block: the garage)"]]
## the skywalks with D1 on: E1 + E2 lost their 724 m ends (the x 93.75 row is D1's x 75 street now) → H1, the helix ↔ the 683 m
const SKYWALKS_D1 := [[0, 9, 50], [1, 4, 52], [5, 6, 50], [6, 7, 56]]
static func skywalks_list() -> Array: return SKYWALKS_D1 if d1_on() else SKYWALKS
## a skyline site's tower centre (x, z) as built (the helix sits on its D1 lot under D1)
static func skyline_centre(i: int) -> Vector2:
	if i == 0 and d1_on(): return D1B_HELIX
	return SKYLINE[i][1]
## the CENTRE_EXEMPT lots as built: under D1 the Heights' lots it paved over drop out, its pad towers + the donut come in
static func centre_exempt() -> Dictionary:
	if not d1_on(): return CENTRE_EXEMPT
	var out := {}
	for key in CENTRE_EXEMPT: if not in_d1(key, Vector2(12.75, 12.75)): out[key] = CENTRE_EXEMPT[key]
	for pd in D1B_PADS: out[pd[0]] = pd[2]
	out[Vector2(D1B_DONUT.x, D1B_DONUT.z)] = "the DONUT (swing-through + its hologram, D1 east block)"
	return out
## where the donut stands (D1 moves it)
static func donut_site() -> Vector3: return D1B_DONUT if d1_on() else DONUT_AT
func _d1b_lots(k: Kit, sky_k: Kit) -> void:
	var col := _c(Color(0.5, 0.5, 0.53), Kit.STYLE_PUNCHED)
	var made := []
	for pd in D1B_PADS:
		var b: Vector2 = pd[0]; var sz: Vector3 = pd[1]
		var c := Vector3(b.x, 0, b.y)
		k.box(c + Vector3(0, sz.y * 0.5, 0), sz, col, "facade")
		_tower(c, sz, col, "box", "north")
		made.append({"c": c, "s": sz, "what": pd[2]})
	if OS.get_environment("IRIS_NO_SKYLINE") != "1" and _tower_lot_taken():
		_supertall(sky_k, [SKYLINE[0][0], D1B_HELIX, SKYLINE[0][2], SKYLINE[0][3]])
	features.oldcity_d1b = {"pads": made, "helix": Vector3(D1B_HELIX.x, 0, D1B_HELIX.y), "helix_w": SKYLINE[0][2], "donut": D1B_DONUT}

## the landmarks that stood in it, at their new lots: [block (grid x, z), what]
## (skycode-1111) + the city's only ROUNDSTEP stood on the sky-air lot (−56.25, −170) that is a 683 m supertall now: it moves
## (93.5 m, as it was) to the quad block (−56.25, −96), 166 m from Aurelion — outside the tall core (8 quads stay 7)
const MOVED_BLOCKS := {Vector2(-18.75, -170.0): "pad_box_centre", Vector2(-56.25, -96.0): "roundstep"}
func _moved_block(b: Vector2) -> String:
	for key in MOVED_BLOCKS: if (key as Vector2).is_equal_approx(b): return MOVED_BLOCKS[key]
	return ""
func _moved_building(k: Kit, what: String, c: Vector3, _hmax: float) -> void:
	match what:
		"roundstep":                 # (skycode-1111) the stepped glass rounds (_north_block's "roundstep" at its old 93.5 m)
			var col := _c(Color(0.42, 0.52, 0.6), Kit.STYLE_GLASS)
			var y := 0.0
			for t in [[11.0, 0.5], [8.0, 0.3], [5.0, 0.2]]:
				var th: float = 93.5 * float(t[1])
				k.cyl(c + Vector3(0, y + th * 0.5, 0), float(t[0]), th, col, "facade_round")
				y += th
			_tower(c, Vector3(22.0, y, 22.0), col, "roundstep", "north"); features.rounds.append({"c": c, "r": 11.0, "h": y})
		"pad_box_centre":            # the centre landing pad's tower (PAD_WANT[5]): flat roof, the old one's size
			var sz := Vector3(21.0, 121.0, 19.0); var col := _c(Color(0.5, 0.5, 0.53), Kit.STYLE_PUNCHED)
			k.box(c + Vector3(0, sz.y * 0.5, 0), sz, col, "facade")
			_tower(c, sz, col, "box", "north")

## (aurspace-1107) THE WEST ROW: four new lots on the free strip between the Heights (x ≥ −69) and the circular line's viaduct
## (x −112; its NW curve keeps clear: the lots end at x −101), on the grid's rows (the sky interstates run on its streets)
const WEST_ROW_X := -90.0
const WEST_ROW := [[Vector2(-90.0, -170.0), "twist"], [Vector2(-90.0, -207.0), "keyhole"], [Vector2(-90.0, -244.0), "pad_box_far_north"], [Vector2(-90.0, -281.0), "keyhole"]]
const WEST_ROW_LOTS := [Rect2(-101.0, -181.0, 22.0, 22.0), Rect2(-101.0, -218.0, 22.0, 22.0), Rect2(-101.0, -255.0, 22.0, 22.0), Rect2(-101.0, -292.0, 22.0, 22.0)]
func _west_row(k: Kit) -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 110711
	var boxy_w: Array = []         # no sky bridges to them (keeps the rest of the Heights' bridges where they were)
	for wr in WEST_ROW:
		var b: Vector2 = wr[0]; var c := Vector3(b.x, 0, b.y)
		if in_d1(b, Vector2(11.0, 11.0)): continue   # (oldcityB-1114) under D1's x −75 street + sidewalk (the rows after it: no shared draws)
		k.box(c + Vector3(0, 0.03, 0), Vector3(22.0, 0.14, 22.0), WALK, "concrete")
		match String(wr[1]):
			"keyhole", "twist":      # the keyholes from (56.25, −207) + (−18.75, −133), the twist from (−18.75, −170); ≤ 118 m (under the lanes)
				var hmax := lerpf(178.0, 72.0, clampf(Vector2(b.x, b.y - HEIGHTS_C.z).length() / 170.0, 0.0, 1.0))
				_north_block(k, rng, c, String(wr[1]), hmax, boxy_w)
			"pad_box_far_north":     # the far-north landing pad's tower (PAD_WANT[3]; was the 104 m round at (−18.75, −281))
				var sz := Vector3(19.0, 104.0, 19.0); var col := _c(Color(0.42, 0.48, 0.56), Kit.STYLE_GLASS)
				k.box(c + Vector3(0, sz.y * 0.5, 0), sz, col, "facade")
				_tower(c, sz, col, "box", "north")

## the temporary plaza over the cleared blocks: one plain paved slab, Aurelion's lot left to the tower, a thin gold inlay
## tracing the future base's outline, planters + benches (city kit boxes: batched, ~no extra draws)
const PLAZA_STONE := Color(0.47, 0.455, 0.43, 0.0)
const AUR_GOLD := Color(1.0, 0.78, 0.35)
## (aurbase-1114, DK-24) the 75 m BASE IS BUILT now (stage_tower.gd _hall: its floor, walls, roof): with the tower here the
## plaza is paved only ROUND the base (no slab under its marble), the gold outline inlay is gone (the base's walls stand on that
## line) and the planters that stood inside the base (its corners' and the ring round the old lot) sit OUTSIDE its corners
var plaza_planters: Array = []         ## (tests, aurbase-1114) the plaza's planter centres (City-local x/z)
func _future_base_plaza(k: Kit) -> void:
	var built := _tower_lot_taken()
	var lot := AURELION_FUTURE_BASE if built else Rect2(TOWER_LOT - Vector2(12.75, 12.75), Vector2(25.5, 25.5))
	for r in _rects_minus([d1_future_plaza()], lot):          # (oldcityB-1114) clipped to Aurelion Square under D1; (aurbase-1114) round the built base
		var rr: Rect2 = r
		k.box(Vector3(rr.get_center().x, 0.03, rr.get_center().y), Vector3(rr.size.x, 0.14, rr.size.y), PLAZA_STONE, "concrete")
	# (no paver seams: thin lines on a big flat plane shimmered / read as stray white dashes in the stills — a plain slab)
	# the future base's outline: a gold inlay strip (lit, flat, non-solid)
	var fb := AURELION_FUTURE_BASE
	for e in ([] if built else [[Vector2(fb.get_center().x, fb.position.y), Vector2(fb.size.x, 0.35)], [Vector2(fb.get_center().x, fb.end.y), Vector2(fb.size.x, 0.35)],
			[Vector2(fb.position.x, fb.get_center().y), Vector2(0.35, fb.size.y)], [Vector2(fb.end.x, fb.get_center().y), Vector2(0.35, fb.size.y)]]):
		var at: Vector2 = e[0]; var sz: Vector2 = e[1]
		k.box(Vector3(at.x, 0.108, at.y), Vector3(sz.x, 0.012, sz.y), AUR_GOLD, "neon", false, Basis(), false, 260.0)
	# planters (a raised soil bed + a low hedge) + benches facing in, in two rings: round the outline's corners + the lot
	var planters := []
	for sx in [-1.0, 1.0]:
		for sz2 in [-1.0, 1.0]:
			if built:                  # outside the built base's corners (the 12 m plaza ring: the bench + the bed clear its walls)
				planters.append(Vector2(fb.get_center().x + sx * (fb.size.x * 0.5 + 6.5), fb.get_center().y + sz2 * (fb.size.y * 0.5 + 6.5)))
				continue
			planters.append(Vector2(fb.get_center().x + sx * (fb.size.x * 0.5 - 7.0), fb.get_center().y + sz2 * (fb.size.y * 0.5 - 7.0)))
			planters.append(Vector2(TOWER_LOT.x + sx * 21.0, TOWER_LOT.y + sz2 * 21.0))
	plaza_planters = planters.duplicate()
	for pp in planters:
		var pv: Vector2 = pp
		var pc := Vector3(pv.x, 0.1, pv.y)
		k.box(pc + Vector3(0, 0.35, 0), Vector3(4.0, 0.7, 4.0), Color(0.4, 0.39, 0.37, 0.0), "concrete")                     # the bed (solid: sit on its rim)
		k.box(pc + Vector3(0, 0.74, 0), Vector3(3.6, 0.1, 3.6), Color(0.3, 0.24, 0.18, 0.0), "concrete", false, Basis(), false, 160.0)
		k.box(pc + Vector3(0, 1.15, 0), Vector3(3.0, 0.8, 3.0), Color(0.22, 0.38, 0.18, 0.0), "concrete", false, Basis(), true, 200.0)  # the hedge
		# a bench on the planter's side that faces Aurelion
		var to: Vector2 = (TOWER_LOT - (pp as Vector2)).normalized()
		var along_x: bool = absf(to.x) < absf(to.y)
		var side := Vector2(0.0, signf(to.y)) if along_x else Vector2(signf(to.x), 0.0)
		var bc := Vector3(pv.x + side.x * 3.4, 0.1, pv.y + side.y * 3.4)
		var seat := Vector3(3.2, 0.08, 0.5) if along_x else Vector3(0.5, 0.08, 3.2)
		var back := Vector3(3.2, 0.5, 0.06) if along_x else Vector3(0.06, 0.5, 3.2)
		k.box(bc + Vector3(0, 0.44, 0), seat, Color(0.55, 0.38, 0.24, 0.0), "concrete")
		k.box(bc + Vector3(-side.x * 0.26, 0.72, -side.y * 0.26), back, Color(0.55, 0.38, 0.24, 0.0), "concrete")
		for ee in [-1.3, 1.3]:
			var lo := Vector3(ee, 0, 0) if along_x else Vector3(0, 0, ee)
			k.box(bc + lo + Vector3(0, 0.2, 0), Vector3(0.08, 0.4, 0.45) if along_x else Vector3(0.45, 0.4, 0.08), STEEL, "steel")

## (tower2-1105) LUMEN TOWER v2 takes the north block nearest the middle of Lumen (stage_tower.gd AT): that block's building is
## built into a throwaway kit and dropped — the SAME random draws happen, so every other block of the Heights stays as it was
const TOWER_LOT := Vector2(18.75, -244.0)
func _tower_lot_taken() -> bool:
	var core = get_parent()
	return core != null and core.get("towers") != null and (core.towers as Array).any(func(t): return t.get("district", "") == "lumen_tower")

## keep_bridges (aurspace-1107): the lot's bridgeable entries stay in `boxy` flagged void — _sky_bridges still makes its draws
## for them (so every other sky bridge is where it was) but builds no bridge to a building that isn't there
func _north_block_void(rng: RandomNumberGenerator, c: Vector3, kind: String, hmax: float, boxy: Array, keep_bridges := false) -> void:
	var tmp := Kit.new(self, "VoidLot", "concrete")
	var nt := towers.size(); var nb := boxy.size()
	var nf := {}
	for key in ["arches", "keyholes", "twists", "rounds"]: nf[key] = (features[key] as Array).size()
	_north_block(tmp, rng, c, kind, hmax, boxy)
	towers.resize(nt)
	if keep_bridges:
		for i in range(nb, boxy.size()): boxy[i]["void"] = true
	else: boxy.resize(nb)
	for key in nf: (features[key] as Array).resize(nf[key])
	tmp.root.queue_free()

func _ncol(rng: RandomNumberGenerator, glass: bool) -> Color:
	if glass: return _c(Color(0.36, 0.42, 0.5).lerp(Color(0.5, 0.55, 0.6), rng.randf()) * rng.randf_range(0.85, 1.1), Kit.STYLE_GLASS)
	return _c(Color(0.5, 0.5, 0.53).lerp(Color(0.64, 0.57, 0.48), rng.randf()) * rng.randf_range(0.85, 1.08), Kit.STYLE_PUNCHED)

func _north_block(k: Kit, rng: RandomNumberGenerator, c: Vector3, kind: String, hmax: float, boxy: Array) -> void:
	var h: float = maxf(42.0, hmax * rng.randf_range(0.6, 1.0))
	var glass := rng.randf() < 0.55
	var col := _ncol(rng, glass)
	var ax := rng.randf() < 0.5           # an along-X layout (else along Z)
	match kind:
		"box":
			var w := rng.randf_range(17.0, 22.0); var dd := rng.randf_range(17.0, 22.0)
			k.box(c + Vector3(0, h * 0.5, 0), Vector3(w, h, dd), col, "facade")
			var tb := _tower(c, Vector3(w, h, dd), col, "box", "north"); boxy.append({"c": c, "hx": w * 0.5, "hz": dd * 0.5, "h": h})
			if rng.randf() < 0.4:
				k.box(c + Vector3(0, h + 3.0, 0), Vector3(w * 0.45, 6.0, dd * 0.45), _c(col, 0.0), "concrete"); tb["pent"] = 6.0   # (a plant room: no landing pad here)
		"pair":
			for sgn in [-1.0, 1.0]:
				var hh := maxf(40.0, h * rng.randf_range(0.7, 1.0)); var cc := c + (Vector3(sgn * 6.75, 0, 0) if ax else Vector3(0, 0, sgn * 6.75))
				var sz := Vector3(10.5, hh, 21.0) if ax else Vector3(21.0, hh, 10.5)
				var cl := _ncol(rng, glass)
				k.box(cc + Vector3(0, hh * 0.5, 0), sz, cl, "facade")
				_tower(cc, sz, cl, "pair", "north"); boxy.append({"c": cc, "hx": sz.x * 0.5, "hz": sz.z * 0.5, "h": hh})
		"quad":
			for sx in [-1.0, 1.0]:
				for sz2 in [-1.0, 1.0]:
					var hh := maxf(38.0, h * rng.randf_range(0.55, 1.0)); var cc := c + Vector3(sx * 6.75, 0, sz2 * 6.75)
					var cl := _ncol(rng, glass)
					k.box(cc + Vector3(0, hh * 0.5, 0), Vector3(10.5, hh, 10.5), cl, "facade")
					_tower(cc, Vector3(10.5, hh, 10.5), cl, "quad", "north"); boxy.append({"c": cc, "hx": 5.25, "hz": 5.25, "h": hh})
		"stepped":
			var tiers := [[22.0, 0.42], [17.0, 0.26], [12.0, 0.18], [7.0, 0.14]]
			var y := 0.0
			for t in tiers:
				var th: float = h * float(t[1]); var w: float = t[0]
				k.box(c + Vector3(0, y + th * 0.5, 0), Vector3(w, th, w), col, "facade")
				y += th
			k.pole(c + Vector3(0, y, 0), c + Vector3(0, y + 14.0, 0), 0.35, DARK, "steel", true, true, -1.0)         # a spire
			_tower(c, Vector3(22.0, y, 22.0), col, "stepped", "north"); boxy.append({"c": c, "hx": 11.0, "hz": 11.0, "h": h * 0.42})
		"round":
			var r := rng.randf_range(8.5, 11.0); var hh := maxf(70.0, h * rng.randf_range(0.9, 1.05))
			k.cyl(c + Vector3(0, hh * 0.5, 0), r, hh, _c(col, Kit.STYLE_GLASS), "facade_round")
			k.cyl(c + Vector3(0, hh + 1.0, 0), r * 0.75, 2.0, NEON[rng.randi() % NEON.size()], "neon", true, false, 400.0)   # a lit crown (holes-1105: solid — a 13–16 m glowing disc you land on)
			_tower(c, Vector3(r * 2.0, hh + 2.0, r * 2.0), col, "round", "north"); features.rounds.append({"c": c, "r": r, "h": hh})
		"roundstep":
			var y := 0.0
			for t in [[11.0, 0.5], [8.0, 0.3], [5.0, 0.2]]:
				var th: float = h * float(t[1])
				k.cyl(c + Vector3(0, y + th * 0.5, 0), float(t[0]), th, _c(col, Kit.STYLE_GLASS), "facade_round")
				y += th
			_tower(c, Vector3(22.0, y, 22.0), col, "roundstep", "north"); features.rounds.append({"c": c, "r": 11.0, "h": y})
		"twist":
			var w := rng.randf_range(14.0, 16.5); var hh := maxf(90.0, h * rng.randf_range(0.95, 1.05))
			k.twisted(c + Vector3(0, hh * 0.5, 0), w, hh, rng.randf() * TAU, _c(col, Kit.STYLE_GLASS))
			_tower(c, Vector3(w * 1.42, hh, w * 1.42), col, "twist", "north"); features.twists.append({"c": c, "w": w, "h": hh})
		"arch":
			# two 6 m slabs with a 10 m gap and a 14 m crown across the top: a gate in the sky to swing through
			var hh := maxf(60.0, h)
			var along := Vector3(1, 0, 0) if ax else Vector3(0, 0, 1)
			var slab := Vector3(6.0, hh, 22.0) if ax else Vector3(22.0, hh, 6.0)
			for sgn in [-1.0, 1.0]: k.box(c + along * (sgn * 8.0) + Vector3(0, hh * 0.5, 0), slab, col, "facade")
			k.box(c + Vector3(0, hh - 7.0, 0), Vector3(22.0, 14.0, 22.0), col, "facade")
			var open_axis := Vector3(0, 0, 1) if ax else Vector3(1, 0, 0)
			features.arches.append({"c": c, "axis": open_axis, "gap": 10.0, "open_h": hh - 14.0, "h": hh})
			_tower(c, Vector3(22.0, hh, 22.0), col, "arch", "north")
		"keyhole":
			var hh := maxf(70.0, h); var y0 := clampf(hh * 0.42, 26.0, hh - 34.0); var hole_h := 14.0; var hole_w := 10.0
			var across := Vector3(1, 0, 0) if ax else Vector3(0, 0, 1)     # the hole runs ALONG the other axis
			k.box(c + Vector3(0, y0 * 0.5, 0), Vector3(22.0, y0, 22.0), col, "facade")
			k.box(c + Vector3(0, (y0 + hole_h + hh) * 0.5, 0), Vector3(22.0, hh - y0 - hole_h, 22.0), col, "facade")
			var pw := (22.0 - hole_w) * 0.5
			for sgn in [-1.0, 1.0]:
				var ps := Vector3(pw, hole_h, 22.0) if ax else Vector3(22.0, hole_h, pw)
				k.box(c + across * (sgn * (hole_w * 0.5 + pw * 0.5)) + Vector3(0, y0 + hole_h * 0.5, 0), ps, col, "facade")
			for sgn in [-1.0, 1.0]:                                    # glowing frame on both mouths
				var mouth: Vector3 = c + (Vector3(0, 0, 1) if ax else Vector3(1, 0, 0)) * (sgn * 11.05)
				var fr_s := Vector3(hole_w, 0.4, 0.2) if ax else Vector3(0.2, 0.4, hole_w)
				k.box(mouth + Vector3(0, y0, 0), fr_s, NEON[1], "neon", false, Basis(), false, 350.0)
				k.box(mouth + Vector3(0, y0 + hole_h, 0), fr_s, NEON[1], "neon", false, Basis(), false, 350.0)
			features.keyholes.append({"c": c, "axis": Vector3(0, 0, 1) if ax else Vector3(1, 0, 0), "y0": y0, "w": hole_w, "hh": hole_h, "h": hh})
			_tower(c, Vector3(22.0, hh, 22.0), col, "keyhole", "north"); boxy.append({"c": c, "hx": 11.0, "hz": 11.0, "h": y0})

## THE DONUT TOWER (Zeke 10-29: "a rectangle at the bottom and a DONUT/RING at the top, with a hole in the middle he can
## swing through"): a 26 m glass box 72 m tall on the avenue, a standing ring (outer 27, hole 16 m radius, 12 m deep,
## its axis ALONG the avenue so a swing down the canyon goes straight through), a neon rim on both faces of the hole
func _donut(k: Kit, at: Vector3, axis_x := false, key := "donut") -> void:
	var R := Basis(Vector3.UP, PI * 0.5) if axis_x else Basis()          # (oldcityD1b-1114) the ring turned: its hole faces ±X
	var bh := 72.0; var bw := 26.0
	var col := _c(Color(0.42, 0.5, 0.6), Kit.STYLE_GLASS)
	k.box(at + Vector3(0, bh * 0.5, 0), Vector3(bw, bh, bw), col, "facade")
	var ro := 27.0; var ri := 16.0; var depth := 12.0; var segs := 48
	var ring_col := Color(0.78, 0.8, 0.84, Kit.STYLE_PLAIN)       # (a glass grid on 40 wedge boxes read as a sunburst in the stills: plain + lit rims)
	var cy := bh + ro - 1.0                                   # the ring sits 1 m into the base's roof
	var ctr := at + Vector3(0, cy, 0)
	var rm := (ro + ri) * 0.5; var chord := 2.0 * ro * sin(PI / segs) * 1.02
	for i in segs:
		var a := TAU * (i + 0.5) / segs
		var radial := Vector3(cos(a), sin(a), 0); var tang := Vector3(-sin(a), cos(a), 0)
		k.box(ctr + R * (radial * rm), Vector3(chord, ro - ri, depth), ring_col, "facade", true, R * Basis(tang, radial, Vector3(0, 0, 1)))
	for sgn in [-1.0, 1.0]:
		for i in segs:
			var a := TAU * (i + 0.5) / segs
			var radial := Vector3(cos(a), sin(a), 0); var tang := Vector3(-sin(a), cos(a), 0)
			k.box(ctr + R * (radial * (ri + 0.25) + Vector3(0, 0, sgn * (depth * 0.5 + 0.06))), Vector3(2.0 * ri * sin(PI / segs) * 1.05, 0.5, 0.1),
				NEON[0], "neon", false, R * Basis(tang, radial, Vector3(0, 0, 1)), false, 600.0)
	features[key] = {"centre": ctr, "axis": R * Vector3(0, 0, 1), "r_in": ri, "r_out": ro, "depth": depth, "base_h": bh, "at": at}
	# (donut-1110, DK-31) the CIRCULAR HOLOGRAM BILLBOARD in the hole (holo_disc.gd: one draw, no collider — the hole stays a
	# clear swing-through); what it shows + its size = data (holo_content.json "discs", anchor "donut", 'at' from the centre)
	var holo: Array = load("res://scripts/holo_places.gd").spawn("donut", self, ctr)   # (d7c-small-1115: the second donut shows the same disc)
	if axis_x:                                               # the disc's face (local Z) turns with the ring
		for n in holo:
			(n as Node3D).position = ctr + R * ((n as Node3D).position - ctr); (n as Node3D).rotation.y += PI * 0.5
	donut_holo.append_array(holo)
	_tower(at, Vector3(bw, cy + ro, bw * 2.08) if axis_x else Vector3(bw * 2.08, cy + ro, bw), col, "donut", "north" if key == "donut" else "waterfront")

## sky bridges between facing towers of neighbouring blocks (over the streets + the avenue), random heights
func _sky_bridges(k: Kit, rng: RandomNumberGenerator, boxy: Array) -> void:
	var glass := Color(0.55, 0.75, 1.0)
	for i in boxy.size():
		for j in range(i + 1, boxy.size()):
			var a: Dictionary = boxy[i]; var b: Dictionary = boxy[j]
			var ca: Vector3 = a.c; var cb: Vector3 = b.c
			# facing faces: they must overlap ≥ 5 m across the street (pairs/quads sit off the block centre lines)
			var oz: float = minf(ca.z + a.hz, cb.z + b.hz) - maxf(ca.z - a.hz, cb.z - b.hz)
			var ox: float = minf(ca.x + a.hx, cb.x + b.hx) - maxf(ca.x - a.hx, cb.x - b.hx)
			var gx: float = abs(ca.x - cb.x) - a.hx - b.hx; var gz: float = abs(ca.z - cb.z) - a.hz - b.hz
			var along_x: bool = oz >= 5.0 and gx >= 9.0 and gx <= 24.0
			var along_z: bool = ox >= 5.0 and gz >= 9.0 and gz <= 24.0
			if not (along_x or along_z): continue
			var gap: float = gx if along_x else gz
			var top: float = minf(a.h, b.h) - 6.0
			if top < 24.0 or rng.randf() > 0.6: continue
			var y := rng.randf_range(18.0, top)
			if a.get("void", false) or b.get("void", false): continue        # (aurspace-1107) one end isn't built
			var p := Vector3.ZERO; var size := Vector3.ZERO
			if along_x:
				var x0: float = minf(ca.x, cb.x) + (a.hx if ca.x < cb.x else b.hx); var x1: float = x0 + gap
				var zm: float = (maxf(ca.z - a.hz, cb.z - b.hz) + minf(ca.z + a.hz, cb.z + b.hz)) * 0.5
				p = Vector3((x0 + x1) * 0.5, y, zm); size = Vector3(gap + 2.0, 3.0, 3.6)
			else:
				var z0: float = minf(ca.z, cb.z) + (a.hz if ca.z < cb.z else b.hz); var z1: float = z0 + gap
				var xm: float = (maxf(ca.x - a.hx, cb.x - b.hx) + minf(ca.x + a.hx, cb.x + b.hx)) * 0.5
				p = Vector3(xm, y, (z0 + z1) * 0.5); size = Vector3(3.6, 3.0, gap + 2.0)
			k.box(p, size, Color(0.3, 0.32, 0.36, 0.0), "steel")
			for sgn in [-1.0, 1.0]:
				var off := Vector3(0, 0.2, sgn * 1.82) if along_x else Vector3(sgn * 1.82, 0.2, 0)
				var gs := Vector3(size.x - 0.4, 1.0, 0.05) if along_x else Vector3(0.05, 1.0, size.z - 0.4)
				k.box(p + off, gs, glass, "neon", false, Basis(), false, 260.0)
			bridges.append({"at": p, "size": size})

## EASTGATE (10-29): 8 more blocks of the north's varied towers between the site and the interstate (x 166…306)
func _eastgate() -> void:
	var k := _kit("Eastgate")
	var rng := RandomNumberGenerator.new(); rng.seed = 2611
	var kinds := ["round", "pair", "stepped", "twist", "quad", "keyhole", "box", "arch"]
	var boxy: Array = []
	var i := 0
	for bz in [-245.0, -284.0]:
		for bx in [179.0, 217.0, 255.0, 293.0]:
			var c := Vector3(bx, 0, bz)
			k.box(c + Vector3(0, 0.03, 0), Vector3(25.5, 0.14, 25.5), WALK, "concrete")
			_north_block(k, rng, c, kinds[i], 100.0, boxy)
			i += 1
	for t in towers: if t.district == "north" and Vector2(t.c.x, t.c.z).distance_to(Vector2(236, -264)) < 90.0: t.district = "eastgate"
	_sky_bridges(k, rng, boxy)
	_done("Eastgate", k)

# ================================================================ KOWLOON (Be My One's neon rooftop city)
func _kowloon() -> void:
	var k := _kit("Kowloon", "stone", 480.0, false)     # (bootchunks-1106) shapes onto a body out of the tree: one compound build
	var rng := RandomNumberGenerator.new(); rng.seed = 1013
	var pal := [Color(0.62, 0.58, 0.5), Color(0.55, 0.6, 0.58), Color(0.68, 0.55, 0.5), Color(0.5, 0.52, 0.56), Color(0.7, 0.66, 0.55), Color(0.6, 0.5, 0.58)]
	var alley_lo := -199.5; var alley_hi := -196.5             # THE ALLEY RUN (x), straight through every row
	features.alley_run = {"x0": alley_lo, "x1": alley_hi, "z0": -301.0, "z1": 82.0}
	features.kowloon_alleys = []
	var cells: Array = []
	for r in range(-2, 6):                                         # 8 rows, z +82 … −301 (a frame each)
		if r > -2: await _yield("_kowloon")
		var zh := -16.0 - r * 49.0; var zl := zh - 40.0
		for cc in 4:
			var xh := -130.0 - cc * 48.0; var xl := xh - 40.0
			k.box(Vector3((xl + xh) * 0.5, 0.03, (zl + zh) * 0.5), Vector3(41.5, 0.14, 41.5), WALK, "concrete")
			var xsegs := []
			if cc == 1: xsegs = _split(rng, xl, alley_lo, 1, 2) + _split(rng, alley_hi, xh, 1, 2)
			else: xsegs = _split(rng, xl, xh, 2, 3)
			var zsegs := _split(rng, zl, zh, 2, 4)
			for xs in xsegs:
				for zs in zsegs:
					var h := rng.randf_range(22.0, 66.0) if rng.randf() > 0.08 else rng.randf_range(75.0, 96.0)
					var col: Color = pal[rng.randi() % pal.size()] * rng.randf_range(0.7, 1.0)
					var c := Vector3((xs[0] + xs[1]) * 0.5, 0, (zs[0] + zs[1]) * 0.5)
					var sz := Vector3(xs[1] - xs[0], h, zs[1] - zs[0])
					k.box(c + Vector3(0, h * 0.5, 0), sz, _c(col, Kit.STYLE_KOWLOON), "facade")
					var t := _tower(c, sz, col, "kowloon", "kowloon")
					t["block"] = r * 10 + cc
					t["edges"] = {"w": xs[0] <= xl + 0.01, "e": xs[1] >= xh - 0.01, "n": zs[0] <= zl + 0.01, "s": zs[1] >= zh - 0.01}
					cells.append(t)
					_kowloon_roof(k, rng, c, sz)
			for i in xsegs.size() - 1: features.kowloon_alleys.append(snappedf(xsegs[i + 1][0] - xsegs[i][1], 0.01))
			for i in zsegs.size() - 1: features.kowloon_alleys.append(snappedf(zsegs[i + 1][0] - zsegs[i][1], 0.01))
	await _yield("_kowloon")
	for t in cells: _kowloon_signs(k, rng, t)
	await _yield("_kowloon")
	_kowloon_links(k, rng, cells)
	_alley_run(k, rng)
	await _yield("_kowloon")
	_done("Kowloon", k)

## [lo, hi] cut into n_min..n_max pieces with 2.5–3.5 m alleys between
static func _split(rng: RandomNumberGenerator, lo: float, hi: float, n_min: int, n_max: int) -> Array:
	var n := rng.randi_range(n_min, n_max)
	var alleys := []; var tot := 0.0
	for i in n - 1: var a := rng.randf_range(2.5, 3.5); alleys.append(a); tot += a
	var free := hi - lo - tot
	var ws := []; var wsum := 0.0
	for i in n: var w := rng.randf_range(0.8, 1.2); ws.append(w); wsum += w
	var out := []; var x := lo
	for i in n:
		var w: float = free * ws[i] / wsum
		out.append([x, x + w]); x += w
		if i < n - 1: x += alleys[i]
	return out

func _kowloon_roof(k: Kit, rng: RandomNumberGenerator, c: Vector3, sz: Vector3) -> void:
	var top := sz.y
	if rng.randf() < 0.55:                                        # a water tank on a stand
		var tp := c + Vector3(rng.randf_range(-sz.x, sz.x) * 0.25, top, rng.randf_range(-sz.z, sz.z) * 0.25)
		k.box(tp + Vector3(0, 0.6, 0), Vector3(2.6, 1.2, 2.6), DARK, "steel", true, Basis(), true, 260.0)   # (11-01: joins the walkways' range class — one steel batch per cell)
		k.cyl(tp + Vector3(0, 2.4, 0), 1.3, 2.4, Color(0.6, 0.6, 0.62, 0.0), "concrete", true, true, 220.0)
	for i in rng.randi_range(1, 3):                               # AC units
		var ap := c + Vector3(rng.randf_range(-0.4, 0.4) * sz.x, top + 0.45, rng.randf_range(-0.4, 0.4) * sz.z)
		k.box(ap, Vector3(1.2, 0.9, 0.8), Color(0.7, 0.7, 0.68, 0.0), "concrete", false, Basis(), false, 150.0)
	if rng.randf() < 0.4:
		var ap := c + Vector3(rng.randf_range(-0.3, 0.3) * sz.x, top, rng.randf_range(-0.3, 0.3) * sz.z)
		k.pole(ap, ap + Vector3(0, rng.randf_range(4.0, 9.0), 0), 0.08, DARK, "steel", false, false, 200.0)
	if rng.randf() < 0.18 and sz.x > 9.0:                         # (city1-1107) a rooftop HOLOGRAM over its projector bar (was a neon board on a frame)
		var bw := minf(sz.x - 1.0, 9.0)
		_roof_holo(k, c + Vector3(0, top, 0), bw, 3.4, 4.5, NEON[rng.randi() % NEON.size()])

## (city1-1107, Zeke 11-06: "ALL billboards = HOLOGRAMS") a roof hologram: the projector — a low lit bar on the roof (solid:
## you land on it, a web sticks) — and over it THE hologram box (holo_board.gd; light, no collider), centre `lift` m over
## the roof `at`, w × h, its card from the city cycle
var roof_holos: Array = []        ## (tests) [centre] every roof hologram
const ROOF_CARDS := [3, 6, 11, 1, 10, 12, 2, 5, 13, 9]
func _roof_holo(k: Kit, at: Vector3, w: float, h: float, lift: float, tint: Color) -> void:
	k.box(at + Vector3(0, 0.15, 0), Vector3(w * 0.8, 0.3, 0.7), DARK, "steel", true, Basis(), false, 220.0)
	k.box(at + Vector3(0, 0.33, 0), Vector3(w * 0.78, 0.06, 0.5), tint, "neon", false, Basis(), false, 220.0)
	var card: int = ROOF_CARDS[roof_holos.size() % ROOF_CARDS.size()]
	k.box(at + Vector3(0, lift, 0), Vector3(w, h, 0.6), Kit.HoloBoard.color(tint, card), "holobox", false, Basis(), false, 320.0)
	roof_holos.append(at + Vector3(0, lift, 0))

## blade signs off the street faces (lit; solid — they're things to dodge or web), shop boards flush on the facade
func _kowloon_signs(k: Kit, rng: RandomNumberGenerator, t: Dictionary) -> void:
	var c: Vector3 = t.c; var sz: Vector3 = t.s
	for side in ["w", "e", "n", "s"]:
		if not t.edges[side]: continue
		var nrm := {"w": Vector3.LEFT, "e": Vector3.RIGHT, "n": Vector3.FORWARD, "s": Vector3.BACK}[side] as Vector3
		var along := Vector3(0, 0, 1) if side in ["w", "e"] else Vector3(1, 0, 0)
		var face: float = (sz.x if side in ["w", "e"] else sz.z) * 0.5
		var span: float = sz.z * 0.5 if side in ["w", "e"] else sz.x * 0.5
		if rng.randf() < 0.55 and sz.y > 14.0:
			var sh := rng.randf_range(5.0, 9.0); var y := rng.randf_range(5.0, minf(sz.y - sh - 1.0, 30.0)) + sh * 0.5
			var p := c + nrm * (face + 0.9) + along * rng.randf_range(-span + 1.0, span - 1.0) + Vector3(0, y, 0)
			k.box(p, Vector3(1.8, sh, 0.35), DARK, "concrete", true, _face_basis(nrm), true, 260.0)       # sticks OUT 1.8 m, 35 cm thin
			var nc: Color = NEON[rng.randi() % NEON.size()]
			for s2 in [-1.0, 1.0]: k.box(p + along * (s2 * 0.2), Vector3(1.6, sh - 0.4, 0.04), nc, "neon", false, _face_basis(nrm), false, 260.0)
		if rng.randf() < 0.5:
			var p2 := c + nrm * (face + 0.06) + along * rng.randf_range(-span + 3.0, span - 3.0) + Vector3(0, rng.randf_range(3.6, 7.0), 0)
			k.box(p2, Vector3(0.1, 1.2, rng.randf_range(3.0, 6.0)), NEON[rng.randi() % NEON.size()], "neon", false, _face_basis(nrm), false, 260.0)   # (11-01: 200 → the blade signs' range class: one neon batch per cell, not two)

## a basis whose local X = the facade normal (a blade sign sticks OUT along x, is thin across)
static func _face_basis(nrm: Vector3) -> Basis:
	var z := nrm.cross(Vector3.UP).normalized()
	return Basis(nrm, Vector3.UP, z)

## rooftop walkways over the alleys + cables strung across
func _kowloon_links(k: Kit, rng: RandomNumberGenerator, cells: Array) -> void:
	features.walkways = 0
	var by_block := {}                                             # (alley neighbours share a block: pairs per block, not n² — 10-29 334 ms → )
	for t in cells: by_block[t.block] = by_block.get(t.block, []) + [t]
	for blk in by_block:
		_kowloon_links_block(k, rng, by_block[blk])

func _kowloon_links_block(k: Kit, rng: RandomNumberGenerator, cells: Array) -> void:
	for i in cells.size():
		for j in range(i + 1, cells.size()):
			var a: Dictionary = cells[i]; var b: Dictionary = cells[j]
			var ca: Vector3 = a.c; var cb: Vector3 = b.c
			var sa: Vector3 = a.s; var sb: Vector3 = b.s
			var dx: float = abs(ca.x - cb.x) - (sa.x + sb.x) * 0.5; var dz: float = abs(ca.z - cb.z) - (sa.z + sb.z) * 0.5
			var ox: float = minf(ca.x + sa.x * 0.5, cb.x + sb.x * 0.5) - maxf(ca.x - sa.x * 0.5, cb.x - sb.x * 0.5)
			var oz: float = minf(ca.z + sa.z * 0.5, cb.z + sb.z * 0.5) - maxf(ca.z - sa.z * 0.5, cb.z - sb.z * 0.5)
			var across_x: bool = dx > 2.0 and dx < 4.0 and oz > 4.0
			var across_z: bool = dz > 2.0 and dz < 4.0 and ox > 4.0
			if not (across_x or across_z): continue
			var lo: float = minf(sa.y, sb.y)
			var mid := Vector3((ca.x + cb.x) * 0.5, 0, (ca.z + cb.z) * 0.5)
			if across_x: mid.z = (maxf(ca.z - sa.z * 0.5, cb.z - sb.z * 0.5) + minf(ca.z + sa.z * 0.5, cb.z + sb.z * 0.5)) * 0.5
			else: mid.x = (maxf(ca.x - sa.x * 0.5, cb.x - sb.x * 0.5) + minf(ca.x + sa.x * 0.5, cb.x + sb.x * 0.5)) * 0.5
			var gap: float = dx if across_x else dz
			if abs(sa.y - sb.y) < 9.0 and lo > 18.0 and rng.randf() < 0.3:
				var wsz := Vector3(gap + 2.0, 0.3, 1.6) if across_x else Vector3(1.6, 0.3, gap + 2.0)
				k.box(mid + Vector3(0, lo - 0.15, 0), wsz, DARK, "steel", true, Basis(), true, 260.0)
				features.walkways += 1
			for n in 2:                                                # cables strung over the alley (decor)
				var y := rng.randf_range(6.0, maxf(7.0, lo - 3.0))
				var off := rng.randf_range(-2.0, 2.0)
				var p0 := mid + (Vector3(-gap * 0.5, y, off) if across_x else Vector3(off, y, -gap * 0.5))
				var p1 := mid + (Vector3(gap * 0.5, y - rng.randf_range(0.0, 1.5), off + rng.randf_range(-1.0, 1.0)) if across_x else Vector3(off + rng.randf_range(-1.0, 1.0), y - rng.randf_range(0.0, 1.5), gap * 0.5))
				k.pole(p0, p1, 0.03, Color(0.08, 0.08, 0.08, 0.0), "steel", false, false, 110.0)

## THE ALLEY RUN (Zeke 10-29: "TIGHT ALLEYWAYS … train swinging through tight spaces without hitting walls and wall
## jumps"): 3 m wide, 285 m long, walls 22–96 m high; every 7–12 m something to thread — a pipe across, an AC unit out of
## a wall, a hanging lit sign — at heights from 4 to 40 m
func _alley_run(k: Kit, rng: RandomNumberGenerator) -> void:
	var x0: float = features.alley_run.x0; var x1: float = features.alley_run.x1; var xm := (x0 + x1) * 0.5
	var z := 80.0; var n := 0
	while z > -300.0:
		var y := rng.randf_range(4.0, 40.0)
		match rng.randi() % 3:
			0: k.beam(Vector3(x0 - 0.2, y, z), Vector3(x1 + 0.2, y, z), 0.45, Color(0.35, 0.36, 0.38, 0.0), "steel", true, true, 200.0)
			1:
				var sgn := -1.0 if rng.randf() < 0.5 else 1.0
				k.box(Vector3(xm + sgn * 1.05, y, z), Vector3(0.9, 0.75, 1.0), Color(0.72, 0.72, 0.7, 0.0), "concrete", true, Basis(), false, 200.0)   # (11-01: no shadow in a 3 m alley — joins the roof AC units' batch)
			2:
				var sgn := -1.0 if rng.randf() < 0.5 else 1.0
				k.box(Vector3(xm + sgn * 0.85, y, z), Vector3(1.3, 2.4, 0.22), NEON[rng.randi() % NEON.size()], "neon", true, Basis(), false, 200.0)
		n += 1
		z -= rng.randf_range(7.0, 12.0)
	features.alley_run.obstacles = n

# ================================================================ PRECINCT (the police-chase city)
func _precinct() -> void:
	var k := _kit("Precinct")
	var rng := RandomNumberGenerator.new(); rng.seed = 1012
	var brick := [Color(0.52, 0.26, 0.2), Color(0.6, 0.36, 0.26), Color(0.7, 0.6, 0.48), Color(0.45, 0.3, 0.26), Color(0.78, 0.72, 0.6), Color(0.5, 0.42, 0.36)]
	var segs := [[160.0, 208.0], [220.0, 270.0], [282.0, 328.0]]
	features.precinct_tall = 0
	k.box(Vector3(244, 0.2, 48), Vector3(168, 0.4, 2.0), Color(0.45, 0.44, 0.42, 0.0), "concrete")      # the median
	for side in [[-18.0, 28.0], [68.0, 114.0]]:
		var zf: float = side[1] if side[0] < 0.0 else side[0]                        # the facade line on the boulevard
		k.box(Vector3(244, 0.03, zf + (3.0 if side[0] < 0.0 else -3.0)), Vector3(170, 0.14, 6.0), WALK, "concrete")
		var tall_done := false
		for sg in segs:
			var x: float = sg[0]
			while x < sg[1] - 8.0:
				var w := minf(rng.randf_range(14.0, 26.0), sg[1] - x)
				var tall := not tall_done and rng.randf() < 0.3
				var h := rng.randf_range(70.0, 92.0) if tall else rng.randf_range(16.0, 48.0)
				if tall: tall_done = true; features.precinct_tall += 1
				var d: float = side[1] - side[0]
				var c := Vector3(x + w * 0.5, 0, (side[0] + side[1]) * 0.5)
				var col: Color = brick[rng.randi() % brick.size()] * rng.randf_range(0.85, 1.05)
				if tall:                                                           # art-deco setbacks + a crown
					var y := 0.0
					for t in [[1.0, 0.55], [0.75, 0.25], [0.5, 0.2]]:
						var th: float = h * float(t[1])
						k.box(c + Vector3(0, y + th * 0.5, 0), Vector3(w * float(t[0]), th, d * float(t[0])), _c(col, Kit.STYLE_BRICK), "facade")
						y += th
					k.cyl(c + Vector3(0, y + 4.0, 0), 2.0, 8.0, NEON[3], "neon", true, false, 500.0)
				else:
					k.box(c + Vector3(0, h * 0.5, 0), Vector3(w, h, d), _c(col, Kit.STYLE_BRICK), "facade")
				k.box(c + Vector3(0, h + 0.45 if not tall else h * 0.55 + 0.45, 0), Vector3((w if not tall else w) + 1.2, 0.9, d + 1.2), _c(col * 0.7, 0.0), "concrete")   # cornice
				_tower(c, Vector3(w, h, d), col, "brick", "precinct")
				if not tall and rng.randf() < 0.32:                                # an old water tower on the roof
					var tp := c + Vector3(rng.randf_range(-0.25, 0.25) * w, h, rng.randf_range(-0.25, 0.25) * d)
					for lx in [-1.0, 1.0]:
						for lz in [-1.0, 1.0]: k.pole(tp + Vector3(lx * 1.5, 0, lz * 1.5), tp + Vector3(lx * 1.5, 3.6, lz * 1.5), 0.12, DARK, "steel", false, true, 220.0)
					k.cyl(tp + Vector3(0, 5.3, 0), 2.2, 3.4, Color(0.45, 0.33, 0.24, 0.0), "concrete", true, true, 260.0)
				if rng.randf() < 0.2 and not tall:                                 # (city1-1107) a roof HOLOGRAM (was a physical roof billboard)
					_roof_holo(k, c + Vector3(0, h, (d * 0.5 - 1.0) * (1.0 if side[0] > 0.0 else -1.0) * -1.0), minf(w - 2.0, 12.0), 4.0, 5.0, NEON[rng.randi() % NEON.size()])
				x += w + (3.0 if rng.randf() < 0.25 else 0.0)                       # a narrow service alley now and then
		# street lamps along the boulevard
		var lz: float = zf + (2.0 if side[0] < 0.0 else -2.0)
		var x2 := 164.0
		while x2 < 326.0:
			k.box(Vector3(x2, 4.0, lz), Vector3(0.25, 8.0, 0.25), DARK, "steel", true, Basis(), true, 220.0)
			k.box(Vector3(x2, 8.0, lz + (2.0 if side[0] < 0.0 else -2.0) * 0.5), Vector3(0.6, 0.25, 2.2), Color(1.0, 0.85, 0.6), "neon", false, Basis(), false, 220.0)
			x2 += 24.0
	# the PRECINCT itself (a squat 4-storey with its name)
	var pc := Vector3(238, 0, 2)
	k.box(pc + Vector3(0, 7.5, 0), Vector3(26, 15, 18), _c(Color(0.62, 0.6, 0.56), Kit.STYLE_PUNCHED), "facade")
	var lb := Label3D.new(); lb.text = "PRECINCT 9"; lb.font_size = 96; lb.pixel_size = 0.02; lb.outline_size = 10; TextBoard.board(lb)
	lb.position = pc + Vector3(0, 12.0, 9.15); lb.modulate = Color(0.85, 0.9, 1.0); add_child(lb)
	_done("Precinct", k)

# ================================================================ SITE — the tower under construction + the cranes
func _site() -> void:
	var k := _kit("Site", "metal")
	var T := SITE_TOWER; var half := 15.0; var fl := 3.6; var floors := 30; var slabs := 24
	var steel := Color(0.5, 0.52, 0.55, 0.0); var rust := Color(0.55, 0.3, 0.18, 0.0)
	k.box(T + Vector3(0, 0.1, 0), Vector3(34, 0.2, 34), CONCRETE, "concrete")
	for ix in 5:
		for iz in 5:
			var x := T.x - half + ix * 7.5; var z := T.z - half + iz * 7.5
			var perim := ix == 0 or ix == 4 or iz == 0 or iz == 4
			var top := fl * (floors if perim else slabs)
			k.box(Vector3(x, top * 0.5, z), Vector3(0.8, top, 0.8), steel, "steel")
	for f in range(1, floors + 1):
		var y := fl * f
		for e in [[Vector3(0, 0, -half), Vector3(30.8, 0.6, 0.5)], [Vector3(0, 0, half), Vector3(30.8, 0.6, 0.5)],
				[Vector3(-half, 0, 0), Vector3(0.5, 0.6, 30.8)], [Vector3(half, 0, 0), Vector3(0.5, 0.6, 30.8)]]:
			k.box(T + e[0] + Vector3(0, y - 0.3, 0), e[1], rust if f > slabs else steel, "steel")
		if f <= slabs:
			k.box(T + Vector3(0, y - 0.175, 0), Vector3(30.0, 0.35, 30.0), CONCRETE, "concrete")
		else:                                                  # the open skeleton above the last slab: girders to swing through
			k.box(T + Vector3(7.5, y - 0.3, 0), Vector3(0.45, 0.6, 30.0), rust, "steel")
			k.box(T + Vector3(11.25, y - 0.3, -7.5), Vector3(7.5, 0.6, 0.45), rust, "steel")
	k.box(T + Vector3(0, fl * 27 * 0.5, 0), Vector3(8.0, fl * 27, 8.0), Color(0.6, 0.59, 0.57, 0.0), "concrete")   # the core
	# finished part: glass on the south + west faces, floors 1–12 (north + east left open: swing in)
	var gl := _c(Color(0.4, 0.48, 0.56), Kit.STYLE_GLASS)
	k.box(T + Vector3(0, fl * 6, half + 0.3), Vector3(30.0, fl * 12, 0.3), gl, "facade")
	k.box(T + Vector3(-half - 0.3, fl * 6, 0), Vector3(0.3, fl * 12, 30.0), gl, "facade")
	# the hoist (construction elevator) on the east face
	k.box(T + Vector3(half + 1.6, 50.0, 6.0), Vector3(1.6, 100.0, 1.6), Color(0.95, 0.72, 0.08, 0.0), "steel")
	k.box(T + Vector3(half + 3.2, 31.0, 6.0), Vector3(2.0, 2.6, 3.0), Color(0.85, 0.85, 0.82, 0.0), "steel")
	_tower(T, Vector3(30, fl * floors, 30), steel, "construction", "site")
	features.construction = {"centre": T, "floors": floors, "slabs": slabs, "floor_h": fl, "top_slab_y": fl * slabs}
	# THE MOVING CRANE: mast (static lattice) + the operator loop (city_movers.gd)
	var M := MOVING_CRANE_MAST; var top := 128.0
	_mast(k, M, top, 2.4, Color(0.95, 0.72, 0.08, 0.0))
	crane = Movers.Crane.new(); crane.position = M + Vector3(0, top, 0); crane.top_y = top
	crane.theta_a = PI + crane.turn                           # over the yard; slewing RIGHT by 110° reaches the tower (θ = π)
	crane.r_a = 50.0; crane.r_b = 34.0; crane.ground_a = 0.0; crane.ground_b = fl * slabs
	add_child(crane); crane.build()
	var A: Vector3 = M + Basis(Vector3.UP, float(crane.theta_a)) * Vector3.RIGHT * float(crane.r_a)
	features.crane = {"mast": M, "top": top, "pick": A, "drop": M + Basis(Vector3.UP, PI) * Vector3.RIGHT * crane.r_b}
	# the yard round A: bundles, rebar, a site office, fences, lights
	var rng := RandomNumberGenerator.new(); rng.seed = 1029
	for i in 7:
		var p := A + Vector3(rng.randf_range(-14, 14), 0, rng.randf_range(-10, 10))
		if p.distance_to(A) < 6.0: continue
		k.box(p + Vector3(0, 0.55, 0), Vector3(7.0, 1.1, 1.5), Color(0.45, 0.2, 0.12, 0.0), "steel", true, Basis(Vector3.UP, rng.randf() * PI))
	for i in 3: k.box(Vector3(262 + i * 0.0, 1.3 + i * 2.6, -42 + 0.0), Vector3(12.0, 2.6, 2.5), Color(0.25, 0.4, 0.6, 0.0) if i != 1 else Color(0.85, 0.85, 0.8, 0.0), "steel")   # stacked site offices
	for e in [[Vector3(237.5, 1.1, -31), Vector3(155, 2.2, 0.2)], [Vector3(160, 1.1, -122), Vector3(0.2, 2.2, 182)]]:
		k.box(e[0], e[1], Color(0.3, 0.42, 0.3, 0.0), "steel")
	for lp in [Vector3(180, 0, -40), Vector3(300, 0, -40), Vector3(300, 0, -200), Vector3(180, 0, -200)]:
		k.box(lp + Vector3(0, 9.0, 0), Vector3(0.4, 18.0, 0.4), DARK, "steel")
		k.box(lp + Vector3(0, 18.2, 0), Vector3(2.4, 0.6, 0.6), Color(1.0, 0.95, 0.8), "neon", false, Basis(), false, 400.0)
	# a steel frame going up (a parking-structure skeleton) — more girders
	var F := Vector3(290, 0, -90)
	for ix in 4:
		for iz in 3:
			k.box(F + Vector3(-18 + ix * 12, 8.0, -12 + iz * 12), Vector3(0.7, 16.0, 0.7), rust, "steel")
	for lv in [5.5, 11.0, 16.0]:
		for iz in 3: k.box(F + Vector3(0, lv, -12 + iz * 12), Vector3(36.7, 0.6, 0.45), rust, "steel")
		for ix in 4: k.box(F + Vector3(-18 + ix * 12, lv, 0), Vector3(0.45, 0.6, 24.7), rust, "steel")
	features.steel_frame = F
	# TWO REACTIVE CRANES (a real slewing joint each)
	for rc in [[Vector3(285, 0, -175), 72.0, 36.0, PI * 0.8, Color(0.92, 0.2, 0.15)], [Vector3(178, 0, -62), 62.0, 32.0, PI * 0.25, Color(0.2, 0.55, 0.9)]]:
		var at: Vector3 = rc[0]; var ht: float = rc[1]
		_mast(k, at, ht, 2.0, _c(rc[4], 0.0))
		var j = Movers.reactive_crane(self, "ReactiveCrane%d" % reactive.size(), at + Vector3(0, ht, 0), float(rc[3]), float(rc[2]), rc[4])
		reactive.append(j)
	_done("Site", k)

## a tower-crane mast: 4 chords + braces (batched), ONE box collider, a footing
func _mast(k: Kit, base: Vector3, h: float, w: float, col: Color) -> void:
	var hw := w * 0.5
	for cx in [-hw, hw]:
		for cz in [-hw, hw]: k.box(base + Vector3(cx, h * 0.5, cz), Vector3(0.22, h, 0.22), col, "steel", false)
	var y := 0.0; var i := 0
	while y < h - 0.1:
		var y1 := minf(y + 3.0, h)
		for f in 4:
			var a := Vector3(-hw, 0, -hw).rotated(Vector3.UP, f * PI * 0.5); var b := Vector3(hw, 0, -hw).rotated(Vector3.UP, f * PI * 0.5)
			k.beam(base + a + Vector3(0, y if i % 2 == 0 else y1, 0), base + b + Vector3(0, y1 if i % 2 == 0 else y, 0), 0.12, col, "steel", false, false, 260.0)
		y = y1; i += 1
	k.add_box_shape(base + Vector3(0, h * 0.5, 0), Vector3(w, h, w))
	k.box(base + Vector3(0, 0.6, 0), Vector3(w + 3.0, 1.2, w + 3.0), CONCRETE, "concrete")

# ================================================================ INTERSTATE (low technical structure)
func _interstate() -> void:
	var k := _kit("Interstate", "stone")
	var zc := INTERSTATE_Z; var dw := 34.0; var top := 9.0; var x0 := -335.0; var x1 := 335.0
	features.interstate = {"z": zc, "deck_top": top, "width": dw, "gantries": [], "gantry_clear": 5.0}
	var x := x0
	while x < x1 - 0.1:
		var xe := minf(x + 30.0, x1)
		k.box(Vector3((x + xe) * 0.5, top - 0.6, zc), Vector3(xe - x + 0.02, 1.2, dw), Color(0.5, 0.49, 0.47, 0.0), "concrete")
		x = xe
	var bents := []
	for i in 23:
		var bx := x0 + 5.0 + i * 30.0
		if abs(bx) < 8.0 or abs(bx - BRIDGE_X) < 10.0: continue
		bents.append(bx)
	bents.append_array([-12.0, 12.0])
	for bx in bents:
		for zz in [zc - 10.0, zc + 10.0]: k.box(Vector3(bx, (top - 1.2) * 0.5, zz), Vector3(1.8, top - 1.2, 1.8), CONCRETE, "concrete")
		k.box(Vector3(bx, top - 1.8, zc), Vector3(1.6, 1.2, dw - 4.0), CONCRETE, "concrete")
	for zz in [zc - dw * 0.5 + 0.25, zc + dw * 0.5 - 0.25]: k.box(Vector3(0, top + 0.45, zz), Vector3(x1 - x0, 0.9, 0.5), Color(0.6, 0.6, 0.58, 0.0), "concrete")
	k.box(Vector3(0, top + 0.45, zc), Vector3(x1 - x0, 0.9, 0.6), Color(0.6, 0.6, 0.58, 0.0), "concrete")                  # the median barrier
	# (roads-1107) the lane paint (was four plain solid white strips): city_roads.gd paints the deck as a divided road
	# SIGN GANTRIES — the low-hanging stuff: posts on the shoulders, a truss over the lanes, green signs 5 m over the deck
	var green := Color(0.05, 0.36, 0.17, 0.0)
	for gx in [-280.0, -190.0, -100.0, -10.0, 130.0, 220.0, 310.0]:
		for zz in [zc - dw * 0.5 + 0.9, zc + dw * 0.5 - 0.9]: k.box(Vector3(gx, top + 4.75, zz), Vector3(0.6, 9.5, 0.6), STEEL, "steel")
		for yy in [top + 8.6, top + 9.6]: k.box(Vector3(gx, yy, zc), Vector3(0.35, 0.35, dw - 1.2), STEEL, "steel")
		var zz2 := zc - dw * 0.5 + 1.0
		while zz2 < zc + dw * 0.5 - 1.0:
			k.beam(Vector3(gx, top + 8.6, zz2), Vector3(gx, top + 9.6, zz2 + 2.0), 0.12, STEEL, "steel", false, false, 220.0)
			zz2 += 2.0
		for sz in [zc - 9.0, zc + 9.0]:
			k.box(Vector3(gx + 0.3, top + 6.8, sz), Vector3(0.2, 3.6, 8.0), green, "concrete")
			k.box(Vector3(gx + 0.42, top + 6.8, sz), Vector3(0.04, 3.2, 7.6), Color(0.85, 0.95, 0.88), "neon", false, Basis(), false, 220.0)
			k.box(Vector3(gx + 0.44, top + 6.8, sz), Vector3(0.04, 2.8, 7.2), Color(0.06, 0.4, 0.19), "neon", false, Basis(), false, 220.0)
		features.interstate.gantries.append(gx)
	# light masts on the median
	var lx := x0 + 15.0
	while lx < x1:
		if abs(lx - BRIDGE_X) > 16.0:
			k.box(Vector3(lx, top + 5.9, zc), Vector3(0.3, 10.0, 0.3), STEEL, "steel")
			k.box(Vector3(lx, top + 10.8, zc), Vector3(0.25, 0.25, 6.0), STEEL, "steel", false, Basis(), true, 220.0)
			for sz in [zc - 3.0, zc + 3.0]: k.box(Vector3(lx, top + 10.6, sz), Vector3(0.7, 0.2, 0.9), Color(1.0, 0.9, 0.7), "neon", false, Basis(), false, 260.0)
		lx += 30.0
	# FOOTBRIDGES over the deck (towers each side + a truss walkway 6 m over the lanes)
	for fx in [-235.0, 175.0]:
		for zz in [zc - dw * 0.5 - 4.0, zc + dw * 0.5 + 4.0]: k.box(Vector3(fx, (top + 7.0) * 0.5, zz), Vector3(3.5, top + 7.0, 3.5), CONCRETE, "concrete")
		k.box(Vector3(fx, top + 6.6, zc), Vector3(2.6, 0.4, dw + 8.0), STEEL, "steel")
		for sx in [-1.25, 1.25]: k.box(Vector3(fx + sx, top + 7.6, zc), Vector3(0.12, 1.6, dw + 8.0), STEEL, "steel")
	# an on-ramp from the waterfront (north side) up to the deck: ground at x −120 → deck at x −30
	var rz := zc - dw * 0.5 - 6.0
	for i in 6:
		var xa := -120.0 + i * 15.0; var xb := xa + 15.0
		var ya := top * float(i) / 6.0; var yb := top * float(i + 1) / 6.0
		k.beam(Vector3(xa - 0.3, ya - 0.5, rz), Vector3(xb + 0.3, yb - 0.5, rz), 12.0, Color(0.5, 0.49, 0.47, 0.0), "concrete", true, true, -1.0, 1.0)
		if i >= 2: k.box(Vector3(xb, (yb - 1.0) * 0.5, rz), Vector3(1.4, yb - 1.0, 1.4), CONCRETE, "concrete")
	_done("Interstate", k)

# ================================================================ WATERFRONT (the ferris wheel park)
func _waterfront() -> void:
	var k := _kit("Waterfront")
	k.box(Vector3(0, 0.05, -764), Vector3(670, 0.1, 12), Color(0.58, 0.55, 0.5, 0.0), "concrete")          # the promenade
	k.box(Vector3(-130, 0.04, -741), Vector3(340, 0.08, 32), Color(0.24, 0.36, 0.2, 0.0), "concrete")       # the lawn
	var rng := RandomNumberGenerator.new(); rng.seed = 404
	var trees := _kit("WaterfrontTrees", "wood", 240.0)                  # (holes-1105: their own kit — the hole audit knows a crown)
	for i in 34:
		var p := Vector3(rng.randf_range(-295, 30), 0, rng.randf_range(-754, -728))
		if abs(p.x + 120.0) < 22.0: continue
		trees.cyl(p + Vector3(0, 2.0, 0), 0.25, 4.0, Color(0.3, 0.22, 0.15, 0.0), "concrete", true, true, 240.0)
		trees.cyl(p + Vector3(0, 5.5, 0), rng.randf_range(1.8, 2.6), 3.6, Color(0.18, 0.32, 0.16, 0.0), "concrete", false, true, 240.0)
	_done("WaterfrontTrees", trees)
	# THE FERRIS WHEEL: hub 50 m up, R 44 m, A-frame legs both sides
	var hub := Vector3(-120, 50, -745)
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			k.beam(hub + Vector3(sx * 16.0, -50.0, sz * 8.0), hub + Vector3(0, 0, sz * 4.8), 1.1, Color(0.9, 0.9, 0.92, 0.0), "steel")
	k.box(hub, Vector3(1.6, 1.6, 11.0), DARK, "steel")
	k.box(hub + Vector3(0, -49.6, 0), Vector3(16, 0.8, 9), CONCRETE, "concrete")                           # the boarding deck
	wheel = Movers.Wheel.new(); wheel.position = hub; add_child(wheel); wheel.build()
	features.wheel = {"hub": hub, "R": wheel.R}
	# (d7c-small-1115, Zeke 11-15 ~10:4x answer 7: "a SECOND DONUT — copy-paste the donut") the same donut tower (base + ring +
	# neon rims + the hologram disc) on the WATERFRONT's open east end — candidate 2 of research/oldcityD1b_1114 (open sky,
	# outside the tall core: no exemption), ring axis N–S: the hole faces the interstate deck one way and the river + bridge
	# the other, so a swing off the deck goes straight through. Its 54 × 26 m box sits clear of the promenade (z −758…−770),
	# the interstate (z ≥ −712), the lawn + trees (x ≤ 40) and the wheel. Guards: unit/donut2_unit (built, the hole clear,
	# no other building within its box, on dry ground) + structure_overlap SO1/SO7.
	_donut(k, DONUT2_AT, false, "donut2")
	_done("Waterfront", k)

# ================================================================ RIVER + THE SUSPENSION BRIDGE (+ its flyover)
## (d7c-street-1115, Zeke VR 11-14 23:10–23:11: "the RIVER skywalk is OPEN TOP too") THE RIVER WALK — a footbridge across the
## river from the promenade to the steelworks quay, built from THE skywalk module (BuildingKit.skywalk open_top: deck, framed railing,
## one solid rail box a side) three times: a ramp up from the waterfront, the span over the water, a ramp down into the steelworks
## (ramp = the same module tilted, ≤ 8°: you walk it, no stairs). On x RIVER_WALK_X: 45 m east of the suspension bridge's piers, west
## of the warehouses (x ≥ 137) + the second donut (x ≥ 173), east of the lawn (x ≤ 40). Its own kit (the module's box × steel /
## bk_glass / neon batches: a few draws, the 400 m class). Guards: unit/street7c_unit ST4–ST6 (nothing overlaps it, a body walks
## promenade → span → quay and back without falling off or through, the rails stop a body pushed sideways at every station).
## IRIS_NO_RIVER_WALK=1 = off (the A/B).
const RIVER_WALK_X := 120.0
const RIVER_WALK_Y := 3.0                     ## the span's deck top (water −0.6: the deck's underside 2.2 m over a swimmer)
const RIVER_WALK_ENDS := [-762.0, -858.0]     ## the span's ends: on the promenade (z −758…−770) + the steelworks quay (−850…−860)
const RIVER_WALK_RAMP := 22.0                 ## each ramp's run (3 m over 22 m ≈ 7.8°)
func _river_walk() -> void:
	BKit._ensure_materials()
	var rk := _kit("RiverWalk", "metal", 400.0)
	var X := RIVER_WALK_X; var Y := RIVER_WALK_Y
	var zn: float = RIVER_WALK_ENDS[0]; var zs: float = RIVER_WALK_ENDS[1]
	var foot_n := Vector3(X, 0.02, zn + RIVER_WALK_RAMP); var top_n := Vector3(X, Y, zn)
	var top_s := Vector3(X, Y, zs); var foot_s := Vector3(X, 0.02, zs - RIVER_WALK_RAMP)
	var segs := []
	for sg in [[foot_n, top_n, true], [top_n, top_s, false], [top_s, foot_s, true]]:
		var a: Vector3 = sg[0]; var b: Vector3 = sg[1]
		var n := (b - a); n.y = 0.0; n = n.normalized()
		var r: Dictionary = BKit.skywalk(rk, {"at": a, "normal": n}, {"at": b, "normal": -n}, true, bool(sg[2]))
		segs.append({"a": a, "b": b, "ramp": bool(sg[2]), "len": r.len, "slope_deg": r.slope_deg, "w": r.w, "rail_col_h": r.rail_col_h})
	# a pier under the span's middle on the channel floor (a 88 m deck doesn't float): two steel columns + a cap beam, inside the deck's width
	var zm := (zn + zs) * 0.5
	for sx in [-1.0, 1.0]:
		rk.box(Vector3(X + sx * 1.5, (RIVER_CHANNEL + Y - 0.4) * 0.5, zm), Vector3(0.6, Y - 0.4 - RIVER_CHANNEL, 0.6), BKit.GRAPHITE, "steel", true, Basis(), false, 400.0)
	rk.box(Vector3(X, Y - 0.6, zm), Vector3(4.0, 0.4, 0.8), BKit.GRAPHITE, "steel", true, Basis(), false, 400.0)
	features.river_walk = {"x": X, "y": Y, "ends": [top_n, top_s], "feet": [foot_n, foot_s], "segs": segs, "pier_z": zm}
	_done("RiverWalk", rk)

func _river_and_bridge() -> void:
	var k := _kit("River", "stone")
	var zs: float = RIVER[1]; var zn: float = RIVER[0]; var w := BOUNDS.size.x
	# (holes-1105, Zeke 11-04: "fell under the map near the river") the water was a flat plane 2.7 m down between 4 m quay
	# walls: you sank through it to a bed 1.3 m under the surface, inside a pit with steps at four spots — under the map,
	# as far as anyone could see. Now a REAL river bed: banks sloping 18° down from the promenade/steelworks edge to a flat
	# bed RIVER_BED under the middle, the water RIVER_WATER (0.9 m over the bed: thigh-deep, you wade + walk out anywhere).
	# Water physics (swimming, buoyancy) is a separate job — this is the floor under it.
	# (water-1105, Zeke 11-04 W9: "you just sink", wants SWIMMING) the shelf stays (wade in, walk out anywhere) and the middle
	# drops to a CHANNEL 3 m deep (a real river's profile: shallow margins, a deep thalweg) — deep enough to float and dive,
	# its slopes walkable (16°) so a swimmer touches bottom on the way out and walks up onto the shelf and the bank.
	# The water itself is river.gd (surface, current, ripples, buoyancy, swimming): no more flat opaque sheet.
	var bed_c := Color(0.3, 0.27, 0.22, 0.0); var bank_c := Color(0.36, 0.33, 0.26, 0.0)
	var deep_c := Color(0.13, 0.17, 0.15, 0.0)                               # (the deep bed reads dark through the water)
	var zmid := (zs + zn) * 0.5; var half := (zs - zn) * 0.5
	for side in [[zs, -1.0], [zn, 1.0]]:
		var ze: float = side[0]; var sg: float = side[1]
		# the banks: edge (ground level) → the shelf
		k.beam(Vector3(0, -0.2, ze + sg * 0.25), Vector3(0, RIVER_BED - 0.2, ze + sg * (RIVER_BANK_W + 0.25)), w, bank_c, "concrete", true, true, -1.0, 0.4)
		# the shelf (from under the bank's foot to the channel's lip)
		var s0 := RIVER_BANK_W; var s1 := RIVER_SHELF_TO + 0.05      # (+5 cm: meets the channel slope ~1.5 cm high — 0.3 left a 9 cm lip)
		# (waterhaze-1107, Zeke 11-06 "darker the deeper — saves drawing the riverbed/shadows down there") the shelf + channel
		# sit under ≥ 0.9 m of the now MURKY water (river.gd: ≤ 28 % of the bed shows through 0.9 m, < 2 % through the
		# channel): they cast NO sun shadow (the only thing they could shade is more bed; the surface draws no shadows)
		k.box(Vector3(0, RIVER_BED - 0.2, ze + sg * (s0 + s1) * 0.5), Vector3(w, 0.4, s1 - s0), bed_c, "concrete", true, Basis(), false)
		# the channel's side: the shelf's edge → the channel floor (top face = the slope; 0.4 thick like the banks)
		var sl := atan2(RIVER_BED - RIVER_CHANNEL, RIVER_CHANNEL_AT - RIVER_SHELF_TO)
		var up := 0.2 / cos(sl)
		k.beam(Vector3(0, RIVER_BED - up, ze + sg * RIVER_SHELF_TO), Vector3(0, RIVER_CHANNEL - up, ze + sg * RIVER_CHANNEL_AT), w, deep_c.lerp(bed_c, 0.4), "concrete", true, false, -1.0, 0.4)
	k.box(Vector3(0, RIVER_CHANNEL - 0.2, zmid), Vector3(w, 0.4, 2.0 * (half - RIVER_CHANNEL_AT) + 0.6), deep_c, "concrete", true, Basis(), false)   # the channel floor
	features.river = {"bed": RIVER_BED, "channel": RIVER_CHANNEL, "water": RIVER_WATER, "bank_w": RIVER_BANK_W, "z": [zn, zs]}
	if OS.get_environment("IRIS_NO_RIVER_WALK") != "1": _river_walk()
	_done("River", k)
	await _yield("_river_and_bridge")                       # (bootchunks-1106) river.gd's first load = its GDScript compile, ~55–60 ms:
	var rv_gd: Script = load("res://scripts/river.gd")       # a chunk of its own (a threaded load stalls: it needs the main loop to run)
	await _yield("_river_and_bridge")
	var rv := Node3D.new(); rv.set_script(rv_gd); rv.name = "River"
	rv.position = Vector3(0, RIVER_CHANNEL, zmid)
	rv.setup({"half_x": w * 0.5, "half_z": half, "edge_y": 0.0 - RIVER_CHANNEL, "shelf_y": RIVER_BED - RIVER_CHANNEL, "chan_y": 0.0,
		"water_y": RIVER_WATER - RIVER_CHANNEL, "d0": 0.25, "d1": RIVER_BANK_W + 0.25, "d2": RIVER_SHELF_TO, "d3": RIVER_CHANNEL_AT,
		"piers": [Rect2(BRIDGE_X - 12.0, -774.0 - zmid - 3.0, 24.0, 6.0), Rect2(BRIDGE_X - 12.0, -846.0 - zmid - 3.0, 24.0, 6.0)]})
	add_child(rv)
	river = rv
	var b := _kit("Bridge", "stone")
	var X := BRIDGE_X; var Y := BRIDGE_Y; var hw := 7.0
	var road := Color(0.3, 0.3, 0.31, 0.0)
	var prof := [[-575.0, 0.0], [-672.0, Y], [-860.0, Y], [-930.0, 0.0]]           # deck top along z (river-1112: all −360)
	for i in prof.size() - 1:
		var za: float = prof[i][0]; var ya: float = prof[i][1]; var zb: float = prof[i + 1][0]; var yb: float = prof[i + 1][1]
		var n := int(ceil(abs(zb - za) / 24.0))
		for j in n:
			var z0 := lerpf(za, zb, float(j) / n); var z1 := lerpf(za, zb, float(j + 1) / n)
			var y0 := lerpf(ya, yb, float(j) / n); var y1 := lerpf(ya, yb, float(j + 1) / n)
			var dz: float = (z1 - z0) / maxf(absf(z1 - z0), 1e-3) * 0.3
			b.beam(Vector3(X, y0 - 0.6, z0 - dz), Vector3(X, y1 - 0.6, z1 + dz), hw * 2.0, road, "concrete", true, true, -1.0, 1.2)
			for sx in [-hw + 0.25, hw - 0.25]:
				b.beam(Vector3(X + sx, y0 + 0.5, z0 - dz), Vector3(X + sx, y1 + 0.5, z1 + dz), 0.5, Color(0.6, 0.6, 0.58, 0.0), "concrete", true, true, -1.0, 1.0)
	for pz in [-590.0, -614.0, -638.0, -656.0, -674.0, -716.0, -740.0, -760.0, -865.0, -885.0, -905.0]:
		var py := _bridge_y(pz) - 1.2
		if py > 1.5: b.box(Vector3(X, py * 0.5, pz), Vector3(2.0, py, 2.0), CONCRETE, "concrete")
	# the pylons (on piers in the river), the main cables, the suspenders
	var cab := Color(0.25, 0.27, 0.3, 0.0); var tops := 63.5
	for pz in [-774.0, -846.0]:
		b.box(Vector3(X, -1.75, pz), Vector3(24, 4.5, 6), CONCRETE, "concrete")
		for sx in [-8.5, 8.5]: b.box(Vector3(X + sx, (tops + 4.0) * 0.5 - 4.0 + 0.0, pz), Vector3(2.4, tops + 4.0, 2.4), Color(0.75, 0.25, 0.18, 0.0), "steel")
		for yy in [Y - 1.8, tops - 1.5]: b.box(Vector3(X, yy, pz), Vector3(19.4, 1.6, 2.0), Color(0.75, 0.25, 0.18, 0.0), "steel")
	var zm := -810.0; var sag := Y + 2.0
	features.bridge = {"x": X, "deck": Y, "pylons": [-774.0, -846.0], "top": tops, "mid": Vector3(X, sag, zm), "cables": 0, "suspenders": 0}
	for sx in [-7.6, 7.6]:
		var pts := [Vector3(X + sx, Y + 0.6, -746.0)]
		for i in 7: pts.append(Vector3(X + sx, lerpf(Y + 0.6, tops, (i + 1) / 7.0), lerpf(-746.0, -774.0, (i + 1) / 7.0)))
		for i in range(1, 25):
			var z := lerpf(-774.0, -846.0, i / 24.0)
			pts.append(Vector3(X + sx, sag + (tops - sag) * pow((z - zm) / 36.0, 2.0), z))
		for i in 7: pts.append(Vector3(X + sx, lerpf(tops, Y + 0.6, (i + 1) / 7.0), lerpf(-846.0, -874.0, (i + 1) / 7.0)))
		for i in pts.size() - 1:
			b.beam(pts[i], pts[i + 1], 0.7, cab, "steel"); features.bridge.cables += 1
		for z in range(-840, -774, 6):
			var yc := sag + (tops - sag) * pow((float(z) - zm) / 36.0, 2.0)
			b.beam(Vector3(X + sx, Y + 0.3, float(z)), Vector3(X + sx, yc, float(z)), 0.15, cab, "steel"); features.bridge.suspenders += 1
		for az in [-746.0, -874.0]: b.box(Vector3(X + sx, Y + 0.6, az), Vector3(2.4, 2.4, 3.0), CONCRETE, "concrete")
	_done("Bridge", b)

static func _bridge_y(z: float) -> float:
	if z > -575.0: return 0.0
	if z > -672.0: return BRIDGE_Y * (-575.0 - z) / 97.0
	if z > -860.0: return BRIDGE_Y
	return maxf(0.0, BRIDGE_Y * (z + 930.0) / 70.0)

# ================================================================ STEELWORKS (girder structures, beyond the river)
## (tallcore-1112, DK-64 build step 2) THE TALL CORE (south) + THE CIVIC CENTER on the land river-1112 freed (city_tallcore.gd:
## streets + wide sidewalks, 24 kit towers ≥ 50 % of Aurelion, the Town Hall, the Police HQ, skywalks). Before the sky lanes:
## its towers + skywalks are their obstacles. IRIS_NO_TALLCORE=1 = off (the construction sites come back: the A/B).
var tallcore = null
func _tallcore() -> void:
	if OS.get_environment("IRIS_NO_TALLCORE") == "1": return
	tallcore = load("res://scripts/city_tallcore.gd").new()
	# (oldcityB-1114) D1 AURELION SQUARE: the same builder + the same kits (batches shared cell by cell), its own grid + record
	await tallcore.build(self, tallcore.SOUTH, [tallcore.D1] if d1_on() else [])

func _steelworks() -> void:
	var k := _kit("Steelworks", "metal")
	var rust := Color(0.5, 0.28, 0.17, 0.0); var grey := Color(0.45, 0.46, 0.48, 0.0)
	k.box(Vector3(0, 0.05, -855), Vector3(670, 0.1, 10), Color(0.58, 0.55, 0.5, 0.0), "concrete")
	# THE GIRDER GRID: a 32 m steel cube, beams every 8 m in all three directions (75 full-length members)
	var G := Vector3(20, 0, -900); var n := 5; var sp := 8.0
	for i in n:
		for j in n:
			var a := float(i) * sp - 16.0; var bb := float(j) * sp
			k.box(G + Vector3(0, bb + 0.3, a), Vector3(32.6, 0.6, 0.6), rust, "steel")                # along x
			k.box(G + Vector3(a, bb + 0.3, 0), Vector3(0.6, 0.6, 32.6), rust, "steel")                # along z
			var c2 := float(j) * sp - 16.0
			k.box(G + Vector3(a, 16.3, c2), Vector3(0.6, 32.6, 0.6), rust, "steel")                  # columns
	features.girder_grid = {"centre": G + Vector3(0, 16, 0), "size": 32.0, "spacing": sp}
	# a GAS-HOLDER frame: 12 columns on a 22 m circle, 4 ring girders, the bell inside
	var H := Vector3(-215, 0, -900); var R := 22.0
	for i in 12:
		var a := TAU * i / 12.0
		k.box(H + Vector3(cos(a) * R, 23.0, sin(a) * R), Vector3(0.9, 46.0, 0.9), grey, "steel")
	for yy in [12.0, 24.0, 36.0, 46.0]:
		for i in 24:
			var a0 := TAU * i / 24.0; var a1 := TAU * (i + 1) / 24.0
			k.beam(H + Vector3(cos(a0) * R, yy, sin(a0) * R), H + Vector3(cos(a1) * R, yy, sin(a1) * R), 0.6, grey, "steel")
	k.cyl(H + Vector3(0, 11.0, 0), 20.0, 22.0, Color(0.38, 0.42, 0.4, 0.0), "concrete")
	features.gas_holder = {"centre": H, "R": R}
	# two LATTICE PYLONS + their lines
	for P in [Vector3(-110, 0, -890), Vector3(-30, 0, -922)]:
		var legs := [Vector3(-4, 0, -4), Vector3(4, 0, -4), Vector3(4, 0, 4), Vector3(-4, 0, 4)]
		for L in legs: k.beam(P + L, P + L * 0.15 + Vector3(0, 48, 0), 0.5, grey, "steel")
		for yy in [10.0, 20.0, 30.0, 40.0]:
			var f: float = 1.0 - yy / 48.0 * 0.85
			for q in 4: k.beam(P + legs[q] * f + Vector3(0, yy, 0), P + legs[(q + 1) % 4] * f + Vector3(0, yy, 0), 0.3, grey, "steel", true, true, 300.0)   # (holes-1105: solid — a 5 m frame you land on)
		for yy in [32.0, 42.0]: k.box(P + Vector3(0, yy, 0), Vector3(22.0, 0.6, 0.6), grey, "steel")
	for sx in [-10.0, 0.0, 10.0]: k.pole(Vector3(-110 + sx, 31.5, -890), Vector3(-30 + sx, 31.5, -922), 0.05, Color(0.1, 0.1, 0.1, 0.0), "steel", false, false, 300.0)
	# warehouses, a chimney, a conveyor truss
	k.box(Vector3(160, 7, -890), Vector3(46, 14, 24), _c(Color(0.55, 0.56, 0.58), Kit.STYLE_PLAIN), "facade")
	k.box(Vector3(245, 9, -908), Vector3(40, 18, 30), _c(Color(0.6, 0.52, 0.44), Kit.STYLE_PLAIN), "facade")
	k.cyl(Vector3(205, 36, -926), 3.0, 72.0, Color(0.6, 0.58, 0.56, 0.0), "concrete")
	for yy in [60.0, 66.0]: k.cyl(Vector3(205, yy, -926), 3.05, 2.0, Color(0.85, 0.2, 0.15, 0.0), "concrete", false)
	k.beam(Vector3(183, 15.5, -890), Vector3(225, 19.5, -905), 2.6, rust, "steel", true, true, -1.0, 2.6)
	# THE RAIL YARD + its gantry crane
	for i in 6:
		var tx := -322.0 + i * 10.0
		for rx in [-0.75, 0.75]: k.box(Vector3(tx + rx, 0.08, -895), Vector3(0.12, 0.16, 70.0), DARK, "steel", false, Basis(), false, 200.0)
	var rng := RandomNumberGenerator.new(); rng.seed = 575
	for i in 10:
		var tx := -322.0 + (rng.randi() % 6) * 10.0; var tz := rng.randf_range(-922.0, -868.0)
		k.box(Vector3(tx, 2.1, tz), Vector3(3.0, 3.6, 13.0), [Color(0.5, 0.2, 0.15, 0.0), Color(0.2, 0.3, 0.45, 0.0), Color(0.35, 0.35, 0.3, 0.0)][i % 3], "steel")
	for gx in [-330.0, -264.0]:
		for gz in [-888.0, -880.0]: k.beam(Vector3(gx, 0, gz + (-4.0 if gz < -884.0 else 4.0)), Vector3(gx, 22.0, gz), 0.9, Color(0.95, 0.72, 0.08, 0.0), "steel")
	k.box(Vector3(-297, 22.8, -884), Vector3(68.0, 1.6, 2.4), Color(0.95, 0.72, 0.08, 0.0), "steel")
	k.box(Vector3(-290, 21.4, -884), Vector3(3.0, 1.6, 3.0), DARK, "steel")
	_done("Steelworks", k)

# ================================================================ THE CIRCULAR LINE (track + the subway; the train in city_movers)
static func _rail_floor(p: Vector3) -> float:
	if abs(p.x - LOOP_W) < 0.5 and p.z < LOOP_S - LOOP_R and p.z > LOOP_N + LOOP_R:
		var z := p.z
		if z >= 40.0: return RAIL_H
		if z >= -100.0: return lerpf(RAIL_H, SUB_FLOOR, (40.0 - z) / 140.0)
		if z >= -150.0: return SUB_FLOOR
		return lerpf(SUB_FLOOR, RAIL_H, (-150.0 - z) / 125.0)
	return RAIL_H

func _train_path() -> void:
	var pts := PackedVector3Array()
	# counter-clockwise seen from above … the legs + quarter circles, ~1 m apart (rail top heights from _rail_floor)
	var path2 := []
	# east leg north, NE corner, north leg west, NW corner, west leg south, SW corner, south leg east, SE corner
	var legs := [[Vector2(LOOP_E, LOOP_S - LOOP_R), Vector2(LOOP_E, LOOP_N + LOOP_R)], [Vector2(LOOP_E - LOOP_R, LOOP_N), Vector2(LOOP_W + LOOP_R, LOOP_N)],
		[Vector2(LOOP_W, LOOP_N + LOOP_R), Vector2(LOOP_W, LOOP_S - LOOP_R)], [Vector2(LOOP_W + LOOP_R, LOOP_S), Vector2(LOOP_E - LOOP_R, LOOP_S)]]
	# quarter circles: offset (cos t, −sin t)·R — t = 0 east, π/2 north (−Z), π west, 3π/2 south
	var arcs := [[Vector2(LOOP_E - LOOP_R, LOOP_N + LOOP_R), 0.0, PI * 0.5], [Vector2(LOOP_W + LOOP_R, LOOP_N + LOOP_R), PI * 0.5, PI],
		[Vector2(LOOP_W + LOOP_R, LOOP_S - LOOP_R), PI, PI * 1.5], [Vector2(LOOP_E - LOOP_R, LOOP_S - LOOP_R), PI * 1.5, TAU]]
	for i in 4:
		var a: Vector2 = legs[i][0]; var b2: Vector2 = legs[i][1]
		var n := int(ceil(a.distance_to(b2)))
		for j in n: path2.append(a.lerp(b2, float(j) / n))
		var ac: Vector2 = arcs[i][0]; var t0: float = arcs[i][1]; var t1: float = arcs[i][2]
		var m := int(ceil(abs(t1 - t0) * LOOP_R))
		for j in m:
			var t := lerpf(t0, t1, float(j) / m)
			path2.append(ac + Vector2(cos(t), -sin(t)) * LOOP_R)
	for q in path2:
		var p := Vector3(q.x, 0, q.y)
		p.y = _rail_floor(p)
		pts.append(p)
	train_path = pts

## (oldcityB-1114, Zeke's class rule: "nothing overlaps") the viaduct's piers stand OFF every sidewalk + road the tall-core grid
## lays (the tall core's + D1's 12 m Finland sidewalks — a pier in the clear path or the hoverboard lane — and D1's roads): a pier
## that would land on one moves along the line to the nearest clear point (≤ 25 m either way: a corridor is 36 m; the deck then spans the street, as a
## real viaduct does), or is left out. Today only D1 (IRIS_OLDCITY_D1=1) puts a sidewalk under the line: flag off, no pier moves.
const PIER_HALF := 0.7
func _pier_blocked(p: Vector3) -> bool:
	var q := Vector2(p.x, p.z)
	for f in ["tallcore", "oldcity_d1"]:
		for sw in (features.get(f, {}) as Dictionary).get("sidewalks", []):
			var a: Vector2 = sw.a; var b: Vector2 = sw.b; var n: Vector2 = sw.n
			var L := a.distance_to(b)
			if L < 0.1: continue
			var u := (b - a) / L; var r := q - a
			var al := r.dot(u); var ac := r.dot(n)
			if al > -PIER_HALF and al < L + PIER_HALF and ac > -PIER_HALF and ac < 12.0 + PIER_HALF: return true
	if features.has("oldcity_d1"):
		for rr in load(TC_SCRIPT).d1_roads():
			if (rr as Rect2).grow(PIER_HALF).has_point(q): return true
	return false
func _pier_spot(mid: Vector3, i: int) -> Vector3:
	if not _pier_blocked(mid): return mid
	var n := train_path.size()
	for d in range(1, 26):
		for sg in [1, -1]:
			var q := train_path[posmod(i + sg * d, n)]
			if q.y > 2.5 and not _pier_blocked(q): return q
	return Vector3(0, -1, 0)

func _train() -> void:
	var k := _kit("Line", "stone", 480.0, false)        # (bootchunks-1106) shapes onto a body out of the tree (pieces 56 → ~5 ms): see _kowloon
	var n := train_path.size()
	var deck := Color(0.48, 0.47, 0.45, 0.0)
	var step := 6
	var s_acc := 0.0
	features.line = {"length": 0.0, "pillars": 0, "tunnel_m": 0.0, "station": STATION_Z, "pier_at": []}   # (oldcityB-1114) pier_at: the piers' foot centres (1.4 m square) — the sidewalk guards
	var i := 0
	while i < n:
		var j := i + step                                     # (a segment ends early at a GRADE CHANGE: a chord across the kink
		for q in range(i + 1, mini(i + step, n)):             #  sat 13 cm proud of the rails, 10-29 CB10)
			var g0 := train_path[q].y - train_path[q - 1].y; var g1 := train_path[(q + 1) % n].y - train_path[q].y
			if abs(g1 - g0) > 0.01: j = q; break
		var seg_n := j - i
		var a := train_path[i]; var b2 := train_path[j % n]
		var d := b2 - a; var L := d.length()
		var dirn := d / maxf(L, 1e-3)
		var ext := dirn * 0.35
		k.beam(a - ext + Vector3(0, -0.65, 0), b2 + ext + Vector3(0, -0.65, 0), 5.0, deck, "concrete", true, true, -1.0, 1.0)
		var side := Vector3.UP.cross(dirn).normalized()
		for r in [-0.75, 0.75]:
			k.beam(a - ext + side * r + Vector3(0, -0.075, 0), b2 + ext + side * r + Vector3(0, -0.075, 0), 0.12, Color(0.3, 0.3, 0.32, 0.0), "steel", false, false, 160.0, 0.15)
		var mid := (a + b2) * 0.5
		var under: bool = mid.y < 0.5
		if under:                                                   # the trench / tunnel walls (up to the ground's underside)
			var in_station: bool = abs(mid.x - LOOP_W) < 1.0 and mid.z < STATION_Z[1] and mid.z > STATION_Z[0]
			var off := 12.0 if in_station else 5.0
			# THE TRENCH FLOOR, wall to wall (holes-1105: the deck is 5 m wide, the walls stand at ±5 / ±12 and the ground
			# is cut open over the trench — a 2.0–2.25 m strip each side of the rails had NOTHING under it down to the −25 m
			# rescue; Zeke fell through it 11-04). A bed 5 cm under the deck top, following its grade.
			k.beam(a - ext + Vector3(0, -0.7, 0), b2 + ext + Vector3(0, -0.7, 0), off * 2.0 - 0.5, CONCRETE, "concrete", true, true, -1.0, 1.0)
			for sgn in [-1.0, 1.0]:
				var bot := mid.y - 1.15; var top := GROUND_TOP - 0.2
				if in_station and sgn < 0.0:                          # (street-1105 W10) the west wall: built with its doorways in _station_rooms
					_st_wall_z = Vector2(minf(_st_wall_z.x, mid.z - (L + 0.7) * 0.5), maxf(_st_wall_z.y, mid.z + (L + 0.7) * 0.5))
					_st_wall_bot = minf(_st_wall_bot, bot)
					continue
				k.box(Vector3(mid.x + sgn * off, (bot + top) * 0.5, mid.z), Vector3(0.5, top - bot, L + 0.7), CONCRETE, "concrete")
			if mid.y < -4.4:                                          # covered: the tunnel (+ a light strip on its roof)
				features.line.tunnel_m += L
				k.box(Vector3(mid.x, GROUND_TOP - 0.28, mid.z), Vector3(0.5, 0.04, L * 0.6), Color(0.9, 0.95, 1.0), "neon", false, Basis(), false, 120.0)
		elif mid.y > 2.5 and fmod(s_acc, 24.0) < L:                   # a pillar every 24 m
			var pm := _pier_spot(mid, i)                              # (oldcityB-1114) never on a sidewalk / road of the new grid
			if pm.y > 2.5:
				var top2 := pm.y - 1.15
				k.box(Vector3(pm.x, top2 * 0.5, pm.z), Vector3(1.4, top2, 1.4), CONCRETE, "concrete")
				features.line.pillars += 1
				features.line.pier_at.append(Vector3(pm.x, 0.0, pm.z))
		elif mid.y >= 0.5 and mid.y <= 2.5:                           # an embankment where it's nearly at grade
			k.box(Vector3(mid.x, (mid.y - 1.15) * 0.5, mid.z), Vector3(5.0, maxf(mid.y - 1.15, 0.1), L + 0.7), CONCRETE, "concrete")
		s_acc += L
		i += seg_n
	features.line.length = s_acc
	# THE STATION under West Boulevard: platforms both sides, end walls, a stairwell up to the street
	var sz0: float = STATION_Z[0]; var sz1: float = STATION_Z[1]; var pt := SUB_FLOOR + 1.1
	for px in [[-122.0, -116.5], [-107.5, -102.0]]:
		k.box(Vector3((px[0] + px[1]) * 0.5, (SUB_FLOOR - 1.15 + pt) * 0.5, (sz0 + sz1) * 0.5), Vector3(px[1] - px[0], pt - SUB_FLOOR + 1.15, sz1 - sz0), Color(0.6, 0.58, 0.55, 0.0), "concrete")
		k.box(Vector3((px[0] + px[1]) * 0.5, pt + 0.01, (sz0 + sz1) * 0.5), Vector3(0.3, 0.02, sz1 - sz0), Color(1.0, 0.85, 0.2), "neon", false, Basis(), false, 120.0)
	for ez in [sz0, sz1]:
		for ex in [[-124.25, -117.25], [-106.75, -99.75]]:
			k.box(Vector3((ex[0] + ex[1]) * 0.5, (SUB_FLOOR - 1.15 + GROUND_TOP - 0.2) * 0.5, ez), Vector3(ex[1] - ex[0], GROUND_TOP - 0.2 - SUB_FLOOR + 1.15, 0.5), CONCRETE, "concrete")
	var steps := 18
	for s in steps:
		var ytop := lerpf(0.0, pt, float(s + 1) / steps)
		var z := -130.0 - (s + 0.5) * (16.0 / steps)
		k.box(Vector3(-119.5, ytop - 0.15, z), Vector3(4.0, 0.3, 16.0 / steps + 0.02), CONCRETE, "concrete")
	for sx in [-121.75, -117.25]: k.box(Vector3(sx, (pt + GROUND_TOP) * 0.5 - 0.1, -138.0), Vector3(0.5, GROUND_TOP - pt + 0.2, 16.0), CONCRETE, "concrete")
	for e in [[Vector3(-121.5, 0.5, -138.0), Vector3(0.3, 1.0, 16.0)], [Vector3(-117.5, 0.5, -138.0), Vector3(0.3, 1.0, 16.0)], [Vector3(-119.5, 0.5, -146.0), Vector3(4.3, 1.0, 0.3)]]:
		k.box(e[0], e[1], STEEL, "steel")
	_station_rooms(k, pt)
	_done("Line", k)
	if station_lettering: add_child(station_lettering); Solid.decor(station_lettering)
	train = Movers.Train.new(); add_child(train); train.build(train_path)

# ================================================================ THE STATION'S ROOMS (street-1105, docket W10)
## Zeke 11-04 22:30: the tram station "needs a place where you can actually walk into stuff" (shops, a waiting room). Behind
## the WEST platform, under the street (the ground slab is the roof): a WAITING ROOM and two SHOPS (Lumen's own names: a café
## and a 24-hour shop) through doorways in the platform's back wall — like a real underground station's concourse rooms
## (a ticket hall / waiting room off the platform, kiosks in the passages). The 1.75 m strip between the platform and that
## wall (open down to the track bed) is platform now along the rooms. Every floor / wall / counter is a collider (the hole
## audit's floors); lit by emissive ceiling panels (no lights); the old floating "M  WEST BLVD" label is a mounted
## station sign; all the lettering is ONE mesh (StreetSigns.lettering, Lumen's look).
var _st_wall_z := Vector2(INF, -INF)      ## the station's west wall: the z it spans (the trench loop skips it there)
var _st_wall_bot := INF
var station_lettering: MeshInstance3D
var station_rooms := []                   ## tests: [{name, aabb: AABB (City-local, the inside), door: [z0, z1]}]
const ST_WALL_X := -124.0                 ## LOOP_W − 12: the platform's back wall (its centre plane)
const ROOMS := [["WAITING ROOM", -128.5, -113.5, 11.0, -123.0, -119.0], ["TUNING FORK CAFE", -113.0, -107.0, 7.0, -111.0, -109.0],
	["LUMEN 24H", -106.5, -100.75, 7.0, -104.6, -102.6]]   ## name, z0, z1, depth (m west of the wall), door z0, z1
const DOOR_H := 2.7
func _station_rooms(k, pt: float) -> void:
	var top := GROUND_TOP - 0.2
	var ceil_y := pt + 3.6
	var wx := ST_WALL_X; var wt := 0.5
	var wall_col := Color(0.62, 0.6, 0.57, 0.0); var tile := Color(0.78, 0.76, 0.72, 0.0)
	var items := []
	# the platform's back wall, z by z: solid except the doorways (a lintel over each up to the roof)
	if not _st_wall_z.is_finite(): _st_wall_z = Vector2(STATION_Z[0] - 0.35, STATION_Z[1] + 0.35)
	var bot: float = _st_wall_bot if is_finite(_st_wall_bot) else SUB_FLOOR - 1.15
	var cuts := []
	for r in ROOMS: cuts.append([float(r[4]), float(r[5])])
	var z := _st_wall_z.x
	for c in cuts + [[_st_wall_z.y, _st_wall_z.y]]:
		if c[0] > z: k.box(Vector3(wx, (bot + top) * 0.5, (z + c[0]) * 0.5), Vector3(wt, top - bot, c[0] - z), CONCRETE, "concrete")
		if c[1] > c[0]:                                              # the doorway: open to DOOR_H, wall above it, a sill under the floor
			k.box(Vector3(wx, (pt + DOOR_H + top) * 0.5, (c[0] + c[1]) * 0.5), Vector3(wt, top - pt - DOOR_H, c[1] - c[0]), CONCRETE, "concrete")
			k.box(Vector3(wx, (bot + pt) * 0.5, (c[0] + c[1]) * 0.5), Vector3(wt, pt - bot, c[1] - c[0]), CONCRETE, "concrete")
			k.box(Vector3(wx, pt - 0.15, (c[0] + c[1]) * 0.5), Vector3(wt + 0.02, 0.3, c[1] - c[0]), tile, "concrete")       # the threshold (walk over the wall line)
			for e in c: k.box(Vector3(wx + wt * 0.5 + 0.02, pt + DOOR_H * 0.5, e), Vector3(0.04, DOOR_H, 0.08), Color(0.3, 0.95, 1.0), "neon", false, Basis(), false, 120.0)   # lit jambs
		z = c[1]
	# the strip between the platform's edge (−122) and the wall, platform-high, along the rooms (it was open to the track bed)
	var pz0: float = float(ROOMS[0][1]) - 0.5; var pz1 := STATION_Z[1] - 0.25
	k.box(Vector3((-122.0 + wx + wt * 0.5) * 0.5, (bot + pt) * 0.5, (pz0 + pz1) * 0.5), Vector3(-122.0 - wx - wt * 0.5, pt - bot, pz1 - pz0), Color(0.6, 0.58, 0.55, 0.0), "concrete")
	for r in ROOMS:
		var nm: String = r[0]; var z0: float = r[1]; var z1: float = r[2]; var dep: float = r[3]
		var x1 := wx - wt * 0.5; var x0 := x1 - dep                  # inside: x0 … x1
		var cz := (z0 + z1) * 0.5; var lz := z1 - z0
		k.box(Vector3((x0 + x1) * 0.5, pt - 0.15, cz), Vector3(dep + wt * 2.0, 0.3, lz + wt * 2.0), tile, "concrete")                 # floor
		k.box(Vector3((x0 + x1) * 0.5, ceil_y + 0.1, cz), Vector3(dep, 0.2, lz), Color(0.85, 0.85, 0.83, 0.0), "concrete")             # ceiling
		k.box(Vector3(x0 - wt * 0.5, (pt + top) * 0.5, cz), Vector3(wt, top - pt, lz + wt * 2.0), wall_col, "concrete")              # back wall
		for e in [z0 - wt * 0.5, z1 + wt * 0.5]: k.box(Vector3((x0 + x1) * 0.5, (pt + top) * 0.5, e), Vector3(dep, top - pt, wt), wall_col, "concrete")   # side walls
		for q in int(dep / 3.0):                                     # light panels in the ceiling
			k.box(Vector3(x1 - 1.5 - q * 3.0, ceil_y - 0.01, cz), Vector3(0.5, 0.02, lz * 0.7), Color(1.0, 0.96, 0.88), "neon", false, Basis(), false, 120.0)
		station_rooms.append({"name": nm, "aabb": AABB(Vector3(x0, pt, z0), Vector3(dep, ceil_y - pt, lz)), "door": [r[4], r[5]]})
		# the name over the doorway, on the platform side (a dark Lumen plate + a cyan edge)
		var pc := Vector3(wx + wt * 0.5 + 0.06, pt + DOOR_H + 0.45, (float(r[4]) + float(r[5])) * 0.5)
		var cap := 0.2
		var w := StreetSigns.run_width(nm, "lumen", cap, cap * 0.18) + 0.5
		k.box(pc, Vector3(0.08, 0.55, w), Color(0.035, 0.045, 0.06, 0.0), "concrete", false, Basis(), false)
		k.box(pc + Vector3(0.0, -0.29, 0), Vector3(0.1, 0.03, w), Color(0.3, 0.95, 1.0), "neon", false, Basis(), false, 120.0)
		var fn := Vector3.RIGHT; var fx := Vector3.UP.cross(fn)
		items.append({"text": nm, "font": "lumen", "cap": cap, "track": cap * 0.18, "align": 0.5, "col": Color(0.72, 0.97, 1.0),
			"at": Transform3D(Basis(fx, Vector3.UP, fn), pc + fn * 0.045 + Vector3.UP * (-cap * 0.5))})
		match nm:
			"WAITING ROOM":
				for row in 3:                                         # three rows of benches facing the departures board
					var bx := x1 - 2.6 - row * 2.4
					for zb in [cz - 3.6, cz + 3.6]:
						k.box(Vector3(bx, pt + 0.44, zb), Vector3(0.5, 0.08, 4.2), Color(0.55, 0.38, 0.24, 0.0), "concrete")
						k.box(Vector3(bx - 0.26, pt + 0.72, zb), Vector3(0.06, 0.5, 4.2), Color(0.55, 0.38, 0.24, 0.0), "concrete")
						for e in [-1.8, 1.8]: k.box(Vector3(bx, pt + 0.2, zb + e), Vector3(0.45, 0.4, 0.08), STEEL, "steel")
				var bc := Vector3(x0 + 0.06, pt + 2.4, cz)
				k.box(bc, Vector3(0.08, 1.2, 5.0), Color(0.03, 0.035, 0.05, 0.0), "concrete", false, Basis(), false)
				var fn2 := Vector3.RIGHT; var fx2 := Vector3.UP.cross(fn2)
				var lines := ["CIRCULAR LINE  ·  DEPARTURES", "NORTH LOOP      2 MIN", "SOUTH LOOP      6 MIN"]
				for li in lines.size():
					items.append({"text": lines[li], "font": "lumen", "cap": 0.13 if li == 0 else 0.11, "track": 0.02, "align": 0.5,
						"col": Color(1.0, 0.8, 0.35) if li > 0 else Color(0.72, 0.97, 1.0),
						"at": Transform3D(Basis(fx2, Vector3.UP, fn2), bc + fn2 * 0.045 + Vector3.UP * (0.32 - li * 0.3))})
				k.box(Vector3(x1 - 0.6, pt + 0.95, z0 + 0.7), Vector3(0.8, 1.9, 0.9), Color(0.12, 0.13, 0.16, 0.0), "concrete")      # a vending machine
				k.box(Vector3(x1 - 0.18, pt + 1.15, z0 + 0.7), Vector3(0.03, 1.2, 0.7), Color(0.3, 0.95, 1.0), "neon", false, Basis(), false, 120.0)
			"TUNING FORK CAFE":
				k.box(Vector3(x0 + 2.0, pt + 0.525, cz), Vector3(0.7, 1.05, lz - 1.6), Color(0.42, 0.28, 0.18, 0.0), "concrete")        # the counter
				k.box(Vector3(x0 + 2.0, pt + 1.07, cz), Vector3(0.8, 0.04, lz - 1.5), Color(0.85, 0.84, 0.8, 0.0), "concrete")
				k.box(Vector3(x0 + 0.35, pt + 1.6, cz), Vector3(0.4, 1.4, lz - 1.2), Color(0.3, 0.22, 0.16, 0.0), "concrete")           # the back shelves
				k.box(Vector3(x0 + 0.56, pt + 2.4, cz), Vector3(0.02, 0.05, lz - 1.4), Color(1.0, 0.75, 0.3), "neon", false, Basis(), false, 120.0)
				for tz in [cz - 1.5, cz + 1.5]:                             # two high tables
					k.cyl(Vector3(x1 - 2.2, pt + 0.55, tz), 0.06, 1.1, STEEL, "steel")
					k.cyl(Vector3(x1 - 2.2, pt + 1.12, tz), 0.38, 0.04, Color(0.85, 0.84, 0.8, 0.0), "concrete")
			"LUMEN 24H":
				for az in [cz - 1.4, cz + 1.4]:                             # two aisles of shelves
					k.box(Vector3((x0 + x1) * 0.5 - 0.4, pt + 0.8, az), Vector3(dep - 3.4, 1.6, 0.6), Color(0.88, 0.88, 0.9, 0.0), "concrete")
				k.box(Vector3(x0 + 0.4, pt + 1.0, cz), Vector3(0.7, 2.0, lz - 0.8), Color(0.75, 0.8, 0.85, 0.0), "concrete")          # the fridge wall
				k.box(Vector3(x0 + 0.77, pt + 1.0, cz), Vector3(0.02, 1.8, lz - 1.0), Color(0.55, 0.95, 1.0), "neon", false, Basis(), false, 120.0)
				k.box(Vector3(x1 - 1.0, pt + 0.5, z1 - 0.8), Vector3(1.6, 1.0, 0.6), Color(0.2, 0.2, 0.24, 0.0), "concrete")            # the till
	# the station sign over the stairwell (was a floating, outlined, always-facing-you label)
	var sc := Vector3(-119.5, GROUND_TOP + 2.9, -129.7)                # at the street end of the stairs, on two posts
	k.box(sc, Vector3(3.6, 0.6, 0.08), Color(0.035, 0.045, 0.06, 0.0), "concrete", false, Basis(), false)
	for px in [-1.75, 1.75]: k.box(Vector3(sc.x + px, (GROUND_TOP + sc.y) * 0.5, sc.z), Vector3(0.08, sc.y - GROUND_TOP, 0.08), STEEL, "steel")
	k.box(sc + Vector3(0, -0.32, 0), Vector3(3.6, 0.03, 0.1), Color(0.3, 0.95, 1.0), "neon", false, Basis(), false, 120.0)
	for f: float in [1.0, -1.0]:
		var fn3 := Vector3(0, 0, f); var fx3 := Vector3.UP.cross(fn3)
		items.append({"text": "WEST BLVD STATION", "font": "lumen", "cap": 0.24, "track": 0.04, "align": 0.5, "col": Color(0.72, 0.97, 1.0),
			"at": Transform3D(Basis(fx3, Vector3.UP, fn3), sc + fn3 * 0.045 + Vector3.UP * -0.12)})
	station_lettering = StreetSigns.lettering(items, 1.4)
	features.station_rooms = station_rooms

# ================================================================ CARS (real models, batched)
const CAR_MODELS := {"sports": [4.67, 1.98, 1.25], "police_suv": [5.05, 2.28, 1.94], "charger": [5.1, 2.04, 1.71], "taxi": [5.08, 2.08, 1.5],
	"sedan": [4.36, 1.94, 1.34], "hatchback": [3.96, 1.74, 1.36], "suv": [4.62, 2.06, 1.73], "pickup": [5.18, 2.06, 1.7], "boxtruck": [5.86, 2.42, 2.84]}
const TRAFFIC := ["sedan", "hatchback", "suv", "pickup", "taxi", "sedan", "suv"]
const CarLOD := preload("res://scripts/city_cars.gd")
var car_lod                      ## CarLOD (clients): each car near the viewer drawn as its full model
## (bootchunks-1106) _cars was ONE 445–531 ms boot chunk: ~260 ms parsing the nine 1.5 MB <m>.col.json colliders and ~210 ms of
## Jolt building their nine mesh shapes the moment the Cars body entered the space. Now the parse runs on a WorkerThreadPool task
## from the start of build() (pure data: city_cars.gd parse) and each mesh shape is built in a chunk of its own, in a PRIVATE
## physics space (a throwaway body there: Jolt caches the built shape on the Shape3D, so the Cars body reuses it — and the
## world's own space never sees an extra body, so every body id + the solver's contact order are what they were)
var _col_task := -1
var _col_data := {}              ## model -> CarLOD.parse() (written by the tasks under _col_lock; read after they're waited for)
var _col_lock := Mutex.new()
func _parse_car_col(i: int) -> void:
	var m: String = CAR_MODELS.keys()[i]
	var d := CarLOD.parse(m)
	_col_lock.lock(); _col_data[m] = d; _col_lock.unlock()

func _exit_tree() -> void:                     # (a quit mid-build: the parse tasks call into this node)
	if _col_task >= 0: WorkerThreadPool.wait_for_group_task_completion(_col_task); _col_task = -1

func _car_shapes() -> void:
	if _col_task >= 0: WorkerThreadPool.wait_for_group_task_completion(_col_task); _col_task = -1
	for m in CAR_MODELS: if _col_data.has(m): CarLOD.install(m, _col_data[m])
	_col_data.clear()
	var space := PhysicsServer3D.space_create()
	for m in CAR_MODELS:
		await _yield("_cars")
		var sh = CarLOD.shape(m)
		if sh == null: continue
		var b := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_space(b, space)
		PhysicsServer3D.body_add_shape(b, (sh as Shape3D).get_rid())     # in a space ⇒ built now (JoltShape3D::try_build, cached)
		PhysicsServer3D.free_rid(b)
	PhysicsServer3D.free_rid(space)
	await _yield("_cars")

func _cars() -> void:
	await _car_shapes()
	var have := {}
	for m in CAR_MODELS:
		var p := "res://props/city_cars/%s.glb" % m
		if not ResourceLoader.exists(p): continue
		var sc = load(p)
		if sc == null: continue
		var inst: Node = sc.instantiate()
		var mi: MeshInstance3D = null
		for c in inst.find_children("*", "MeshInstance3D", true, false): mi = c; break
		if mi: Kit._meshes["car_" + m] = mi.mesh; have[m] = true
		inst.free()
	var rng := RandomNumberGenerator.new(); rng.seed = 2910
	# north: parked along the east-west streets + the avenue. (roads-1107) RIGHT-HAND traffic (Zeke 11-06: AMERICAN roads):
	# every car faces the way its side of the street drives — they faced UK-style (or at random) before. Same spots, same
	# rng draws (the random facing is still drawn, then ignored), so every other car of the city stays where it was.
	for zs in [-114.5, -151.5, -188.5, -225.5, -262.5]:
		for side in [-1.0, 1.0]:
			var x := -62.0 + rng.randf_range(0, 6)
			while x < 100.0:
				if abs(x) > 8.0 and not (abs(x - BRIDGE_X) < 9.0 and zs < -210.0) and rng.randf() < 0.5: _car(TRAFFIC[rng.randi() % TRAFFIC.size()], Vector3(x, 0, zs + side * 4.6), -PI * 0.5 if side > 0 else PI * 0.5)
				x += rng.randf_range(7.0, 16.0)
	for z in range(-100, -290, -14):
		if abs(float(z) - HEIGHTS_C.z) < 16.0: continue   # (integ5: aurspace kept the old donut row here so the draws stay identical)
		if rng.randf() < 0.55:
			var am: String = TRAFFIC[rng.randi() % TRAFFIC.size()]                 # (the draws in the old argument order)
			var ax := 4.6 * (1.0 if rng.randf() < 0.5 else -1.0); rng.randf()
			_car(am, Vector3(ax, 0, float(z)), 0.0 if ax > 0.0 else PI)    # the east lanes run north
	# kowloon: red taxis everywhere
	for r in range(-2, 6):
		var zst := -16.0 - r * 49.0 - 44.5
		var x := -316.0
		while x < -132.0:
			if rng.randf() < 0.45 and (x < -200.0 or x > -196.0):
				var km: String = "taxi" if rng.randf() < 0.7 else TRAFFIC[rng.randi() % TRAFFIC.size()]
				var kz := 2.2 if rng.randf() < 0.5 else -2.2; rng.randf()
				_car(km, Vector3(x, 0, zst + kz), -PI * 0.5 if kz > 0.0 else PI * 0.5, Color(1.0, 0.35, 0.32) if rng.randf() < 0.7 else Color.WHITE)
			x += rng.randf_range(8.0, 15.0)
	# THE CHASE on the boulevard: the Corvette fleeing west, police behind — and parked cars
	_car("sports", Vector3(212, 0, 44.5), PI * 0.5 + 0.08)
	features.chase = {"lead": Vector3(212, 0, 44.5)}
	var cops := [["police_suv", Vector3(226, 0, 43.0), PI * 0.5 - 0.1], ["charger", Vector3(233, 0, 46.0), PI * 0.5 + 0.15], ["police_suv", Vector3(243, 0, 41.5), PI * 0.5],
		["charger", Vector3(252, 0, 45.0), PI * 0.5 - 0.2], ["police_suv", Vector3(262, 0, 43.5), PI * 0.5 + 0.05]]
	var lights := _kit("Lightbars", "metal", 260.0)
	for c in cops:
		_car(c[0], c[1], c[2])
		var b := Basis(Vector3.UP, float(c[2]))
		var hgt: float = CAR_MODELS[c[0]][2]
		for s2 in [-1.0, 1.0]: lights.box(c[1] + b * Vector3(s2 * 0.35, hgt + 0.06, 0.15), Vector3(0.62, 0.14, 0.26), Color(0.1, 0.25, 1.0) if s2 < 0.0 else Color(1.0, 0.1, 0.1), "neon", false, b, false)
	lights.flush()
	for side in [[36.2, PI * 0.5], [59.8, -PI * 0.5]]:
		var x := 164.0
		while x < 326.0:
			if rng.randf() < 0.45: _car(["police_suv", "charger", "sedan", "taxi", "suv"][rng.randi() % 5], Vector3(x, 0, side[0]), side[1])
			x += rng.randf_range(7.0, 14.0)
	# the interstate jam (both carriageways)
	for lane in [-707.0, -703.0, -699.0, -691.0, -687.0, -683.0]:
		var x := -320.0 + rng.randf_range(0, 20)
		while x < 320.0:
			if abs(x - BRIDGE_X) > 12.0 and rng.randf() < 0.55:
				_car(("boxtruck" if rng.randf() < 0.15 else TRAFFIC[rng.randi() % TRAFFIC.size()]), Vector3(x, 9.0, lane), PI * 0.5 if lane < -695.0 else -PI * 0.5)
			x += rng.randf_range(9.0, 18.0)
	# the site: box trucks by the yard
	_car("boxtruck", Vector3(250, 0, -45), 0.3); _car("boxtruck", Vector3(172, 0, -110), PI * 0.5)
	var k := _kit("Cars", "metal", 220.0)
	var slots := []
	# (regfix-1105) the cores made this ~3,000 shapes on ONE body: added in the tree, every add rebuilt its compound (_cars 0.1 → 4.7 s,
	# one frozen frame at boot). Built off-tree, it's one build when it goes back in.
	var kb_parent := k.body.get_parent(); kb_parent.remove_child(k.body)
	for c in cars:
		var m: String = c.model; var dims: Array = CAR_MODELS[m]
		var b := Basis(Vector3.UP, float(c.yaw))
		var xf := Transform3D(b, c.at)
		if have.has(m): k._add_in(c.get("cell_at", c.at), "car_" + m, "car", xf, c.tint, true, 220.0); slots.append(k.last_slot)
		else: k.box(c.at + Vector3(0, float(dims[2]) * 0.45, 0), Vector3(float(dims[1]), float(dims[2]) * 0.9, float(dims[0])), Color(0.4, 0.42, 0.45, 0.0), "steel", false, b, true, 220.0); slots.append([])
		var col: Array = car_collider(m)
		k._shape(col[0], xf * (col[1] as Transform3D))
		for cb in car_core(m): k._shape(cb[0], xf * (cb[1] as Transform3D))   # (carhole-1105) its inside is solid
	kb_parent.add_child(k.body)
	_done("Cars", k)
	features.cars = {"count": cars.size(), "models": have.keys()}
	if DisplayServer.get_name() != "headless" or OS.get_environment("IRIS_CAR_LOD") == "1":   # (vehicles-1105) near models, per car (clients)
		var list := []
		for i in cars.size():
			var c: Dictionary = cars[i]; var sl: Array = slots[i]
			if sl.is_empty() or not k.made.has(sl[0]): continue
			list.append({"model": c.model, "xf": Transform3D(Basis(Vector3.UP, float(c.yaw)), c.at), "tint": c.tint, "mmi": k.made[sl[0]], "idx": sl[1], "i": i})
		car_lod = CarLOD.new(); car_lod.name = "CarsNear"; add_child(car_lod); car_lod.setup(list)

## (vehicles-1105, Zeke 11-04 "touching a car registers ~1 foot before the car — same as the buttons") street car m's collider:
## [shape, its offset in the car's frame]. Its OWN skin (CarLOD.shape: the car voxel-remeshed watertight at 3 cm, ~2.4k tris,
## one shared static trimesh per model); the old box (0.95 W × 0.84 H × 0.96 L) only if that data is missing — that box stood
## 0.3–0.5 m proud of the hood + boot and out at the mirrors (unit/car_fit_unit.gd measures both)
static func car_collider(m: String) -> Array:
	var sh = CarLOD.shape(m)
	if sh: return [sh, Transform3D()]
	var dims: Array = CAR_MODELS[m]
	var bs := BoxShape3D.new(); bs.size = Vector3(float(dims[1]) * 0.95, float(dims[2]) * 0.84, float(dims[0]) * 0.96)
	return [bs, Transform3D(Basis(), Vector3(0, float(dims[2]) * 0.42, 0))]

## (carhole-1105) the solid core inside car m's skin: [[shape, offset], …] (CarLOD.core) — [] when it collides as the old box
## (already solid)
static func car_core(m: String) -> Array:
	return CarLOD.core(m) if CarLOD.shape(m) else []

## `cell_at` (rb7d-1117): batch the car into the Cars kit cell of THAT point (a group of parked cars = one batch per model, never split
## across two 110 m cells: the Police HQ's 9 cars were 2 cells x 2 models x colour + shadow = +8 draws at xr/renderbudget tallcore_civic)
func _car(model: String, at: Vector3, yaw: float, tint := Color.WHITE, cell_at = null) -> void:
	# (aurspace-1107) none parked on Aurelion's future plaza, on the donut's plaza or round the moved landmarks' new lots
	# (the caller's random draws already happened: every other car is where it was)
	if FUTURE_PLAZA.grow(3.0).has_point(Vector2(at.x, at.z)): return
	if absf(at.x - DONUT_AT.x) < 31.0 + 3.0 and absf(at.z - DONUT_AT.z) < 12.75 + 3.0: return
	for r in WEST_ROW_LOTS: if (r as Rect2).grow(3.0).has_point(Vector2(at.x, at.z)): return
	if at.y < 2.0 and in_d1(Vector2(at.x, at.z), Vector2(3.0, 3.0)): return   # (oldcityB-1114) D1's streets get their own (later)
	cars.append({"model": model, "at": at, "yaw": yaw, "tint": tint})
	if cell_at != null: cars[-1]["cell_at"] = cell_at

# ================================================================ SKY LANES (Lumen 11-01: rare flying cars + landing pads)
const SkyLanes := preload("res://scripts/city_skylanes.gd")
var skylanes                     ## SkyLanes (city_skylanes.gd)
func _skylanes() -> void:
	if OS.get_environment("IRIS_NO_LUMEN") == "1": return            # (A/B perf: Lumen as it was before 11-01)
	skylanes = SkyLanes.new(); skylanes.name = "SkyLanes"; add_child(skylanes)
	var core: Array = get_parent().get("towers") if get_parent() and get_parent().get("towers") != null else []
	skylanes.build(self, towers + core, true)

## (lumenfx-1106) the sky lanes' plan (a WorkerThreadPool task since _skylanes) is in: build its cars
func _skylanes_done() -> void:
	if skylanes and spread:                    # (bootchunks-1106) a player: frames until the plan's worker is done, not a blocking wait
		while not skylanes.plan_ready(): await get_tree().process_frame     # (the client's 4-thread pool: it waited 3.5–3.9 s)
		_t_mark = Time.get_ticks_msec()
	if skylanes: skylanes.finish()

# ================================================================ LUMEN'S DISTRICTS dressed "younger cyberpunk" (city_lumen.gd, 11-01)
const LumenStyle := preload("res://scripts/city_lumen.gd")
var lumen                        ## LumenStyle
func _lumen() -> void:
	if OS.get_environment("IRIS_NO_LUMEN") == "1": return
	lumen = LumenStyle.new(); await lumen.build(self)
	features.lumen = lumen.describe()

# ================================================================ for tests
## (bootchunks-1106) a hash of what the big city BUILT, per top-level child (a district's Kit root, CarsNear, SkyLanes, …): every
## node's name/class/transform in tree order, every MultiMesh's instances (transform + colour) + mesh + material, every body's
## shapes (class, size, faces) + transforms — so a build-speed change can prove it made the same city. IRIS_CITY_HASH=1 prints it.
func content_hash() -> Dictionary:
	var out := {}
	var all := HashingContext.new(); all.start(HashingContext.HASH_MD5)
	var look_all := HashingContext.new(); look_all.start(HashingContext.HASH_MD5)
	for ch in get_children():
		if ch.is_queued_for_deletion(): continue          # (VoidLot: the throwaway lot's kit — gone at the frame's end)
		var h := HashingContext.new(); h.start(HashingContext.HASH_MD5)
		var lk := HashingContext.new(); lk.start(HashingContext.HASH_MD5)
		_hash_node(ch, h, lk)
		var d := h.finish(); all.update(d)
		var dl := lk.finish(); look_all.update(dl)
		var cn := str(ch.name); if cn.begins_with("@"): cn = cn.get_slice("@", 1) + "#%d" % ch.get_index()
		out[cn] = d.hex_encode().substr(0, 8) + "/" + dl.hex_encode().substr(0, 6)
	out["ALL"] = all.finish().hex_encode().substr(0, 12)
	out["LOOK"] = look_all.finish().hex_encode().substr(0, 12)
	return out

## what was BUILT (names, classes, transforms, instances, shapes) → h; how it's DRAWN right now (visible, shadow, ranges,
## material) → look (the city's in/out-of-Lumen switch + the render diet change those at runtime)
static func _hash_node(n: Node, h: HashingContext, look: HashingContext) -> void:
	if n.name == &"RoofTrees": return              # (a player's spread build plants them after the cover: city_lumen.gd)
	if n.name == &"StreetTreesReal": return        # (d7c-street-1115) the tall core's real street trees: planted after the cover too
	var nm := str(n.name)
	var rec: Array = [nm if not nm.begins_with("@") else nm.get_slice("@", 1), n.get_class()]   # (auto names "@Label3D@5315" count every node made before)
	var lrec: Array = []
	if n is Node3D: rec.append((n as Node3D).transform); lrec.append((n as Node3D).visible)
	if n is GeometryInstance3D:
		var g := n as GeometryInstance3D
		lrec.append_array([g.cast_shadow, g.visibility_range_end, g.visibility_range_end_margin, g.visibility_range_fade_mode, str(g.material_override.resource_name if g.material_override else ""), g.material_override.get_class() if g.material_override else ""])
	if n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh:
		var mm := (n as MultiMeshInstance3D).multimesh
		rec.append(mm.instance_count); rec.append(mm.mesh.get_class() if mm.mesh else "")
		if mm.mesh: rec.append(mm.mesh.get_aabb())
		var xs := PackedFloat32Array()
		for i in mm.instance_count:
			var t := mm.get_instance_transform(i); var c := mm.get_instance_color(i) if mm.use_colors else Color()
			xs.append_array([t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z, t.origin.x, t.origin.y, t.origin.z, c.r, c.g, c.b, c.a])
		h.update(xs.to_byte_array())
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var m := (n as MeshInstance3D).mesh
		rec.append(m.get_class()); rec.append(m.get_aabb()); rec.append(m.get_surface_count())
	if n is CollisionObject3D:
		var co := n as CollisionObject3D
		rec.append_array([co.collision_layer, co.collision_mask])
		for o in co.get_shape_owners():
			rec.append(co.shape_owner_get_transform(o))
			for i in co.shape_owner_get_shape_count(o):
				var sh := co.shape_owner_get_shape(o, i)
				rec.append(sh.get_class())
				if sh is BoxShape3D: rec.append((sh as BoxShape3D).size)
				elif sh is CylinderShape3D: rec.append_array([(sh as CylinderShape3D).radius, (sh as CylinderShape3D).height])
				elif sh is ConvexPolygonShape3D: rec.append((sh as ConvexPolygonShape3D).points)
				elif sh is ConcavePolygonShape3D: var f := (sh as ConcavePolygonShape3D).get_faces(); rec.append(f.size()); rec.append(f[0] if f.size() else Vector3()); rec.append(f[f.size() - 1] if f.size() else Vector3())
	if n.has_meta("surface"): rec.append(n.get_meta("surface"))
	h.update(var_to_bytes(rec)); look.update(var_to_bytes(lrec))
	for ch in n.get_children(): _hash_node(ch, h, look)

func describe() -> Dictionary:
	var out := {"towers": towers.size(), "build_ms": build_ms, "worst_step_ms": worst_step_ms, "districts": {}, "bridges": bridges.size(), "cars": cars.size(),
		"line_m": snappedf(float(features.line.length), 0.1) if features.has("line") else 0.0}
	for d in district_info:
		out.districts[d] = {"pieces": district_info[d].pieces, "shapes": district_info[d].shapes, "batches": district_info[d].batches}
	var shapes := {}
	for t in towers: shapes[t.shape] = int(shapes.get(t.shape, 0)) + 1
	out.shapes = shapes
	out.roof_holos = roof_holos.size()                     # (city1-1107)
	out.skyline = skyline_ring.map(func(t): return {"c": [t.c.x, t.c.z], "h": t.s.y, "w": t.s.x})
	out.skywalks = skywalks.map(func(w): return {"a": w.a, "b": w.b, "y": w.y, "len": snappedf(w.len, 0.01)})   # (skywalk-1111)
	return out

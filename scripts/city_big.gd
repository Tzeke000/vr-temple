extends Node3D
## THE BIG CITY (Zeke 10-29, in the headset: "make the city about 8× bigger … more like 8 times bigger … get creative with
## the buildings, DO WHAT YOU WANT"). A child of City (City-local frame: +Z toward the temple, +X east). The old core
## (city.gd's grid + city_downtown.gd) is untouched; this grows round it to ~670 × 700 m (≈ 10× the old footprint):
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
##   INTERSTATE        z −318…−352, the full width: an elevated 6-lane deck on bents, LOW sign gantries (5 m over the
##                     deck), footbridges, light masts, an on-ramp, a traffic jam
##   WATERFRONT        z −352…−410: the park + the giant FERRIS WHEEL (it turns; webs ride it)
##   RIVER + BRIDGE    z −410…−490: a SUSPENSION BRIDGE (x 75) — the flyover from the city rises over the interstate,
##                     crosses on two pylons with main cables + suspenders, and lands in…
##   STEELWORKS        z −490…−575: girder structures — a GIRDER GRID cube, a gas-holder frame, lattice pylons, a rail yard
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
const BOUNDS := Rect2(-335.0, -578.0, 670.0, 700.0)        ## x, z, w, d (City-local) — the new ground
const GROUND_TOP := 0.0                                   ## buildings stand ON it (the old ground, top −0.04, is cut out: no overlap)
const OLD_GROUND := [Rect2(-88.0, -78.0, 176.0, 200.0), Rect2(88.0, -14.0, 34.0, 86.0)]   ## city.gd + city_downtown.gd ground
# the north grid continues the old one (same columns, same 37 m row pitch)
const NX := [-56.25, -18.75, 18.75, 56.25, 93.75]
const NZ := [-96.0, -133.0, -170.0, -207.0, -244.0, -281.0]
const DONUT_AT := Vector3(0, 0, -207)
# the circular line (rounded rectangle) + the subway under West Boulevard
const LOOP_W := -112.0; const LOOP_E := 140.0; const LOOP_S := 100.0; const LOOP_N := -305.0; const LOOP_R := 30.0
const RAIL_H := 10.0
const SUB_FLOOR := -6.5
const STATION_Z := [-150.0, -100.0]
const BRIDGE_X := 75.0
const BRIDGE_Y := 19.0
const RIVER := [-490.0, -410.0]
const MOVING_CRANE_MAST := Vector3(231, 0, -118)
const SITE_TOWER := Vector3(205, 0, -125)

var towers: Array = []           ## {c (base centre), s, col, shape, district} — city.gd joins these (describe, pose limit)
var features := {}               ## the swing-through set pieces (tests): donut, arches, keyholes, girder_grid, …
var district_info := {}          ## name -> {pieces, shapes, batches, body}
var bridges: Array = []          ## sky bridges [{a, b, h}]
var crane                         ## Movers.Crane
var reactive: Array = []         ## Movers.SlewJib ×2
var wheel                         ## Movers.Wheel
var train                         ## Movers.Train
var train_path := PackedVector3Array()
var ground_holes: Array = []     ## Rect2 (x, z) — the trench openings, the stairwell, the river
var cars: Array = []             ## [{model, at, yaw}]
var build_ms := 0

## built in CHUNKS (a district — Kowloon in 4 parts). spread = a frame between chunks: tried 10-29 and REVERTED — it moved
## 30–100 ms hitches into the first second of a session (xr/body graded a 0.4 m/s tap as a 2.5 m/s slap mid-build). All
## at once, right after the world is up (call_deferred from city.gd), is one load stall like the world's own (~0.5 s).
var spread := false
var built := false
var worst_step_ms := 0
var step_ms := {}
var _t_mark := 0
func build() -> void:
	name = "BigCity"
	_t_mark = Time.get_ticks_msec()
	for step in [_train_path, _ground, _north, _kowloon, _precinct, _eastgate, _site, _interstate, _waterfront, _river_and_bridge,
			_steelworks, _train, _cars, _skylanes, _lumen]:
		await step.call()
		await _yield(step.get_method())
	built = true
	print("[city] big city: %d towers, %d districts, %d ms (worst chunk %d ms) %s" % [towers.size(), district_info.size(), build_ms, worst_step_ms, step_ms])

## end of a build chunk: book its time, let a frame draw
func _yield(label: String) -> void:
	var ms := Time.get_ticks_msec() - _t_mark
	build_ms += ms; worst_step_ms = maxi(worst_step_ms, ms); step_ms[label] = int(step_ms.get(label, 0)) + ms
	if spread and is_inside_tree(): await get_tree().process_frame
	_t_mark = Time.get_ticks_msec()

func _kit(nm: String, surface := "stone", vis := 480.0) -> Kit:            # (fog density 0.008: 97 % at 450 m)
	var k := Kit.new(self, nm, surface); k.vis_end = vis
	return k

func _done(nm: String, k: Kit) -> void:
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
			if bz == DONUT_AT.z and abs(bx) < 30.0: continue
			var c := Vector3(bx, 0, bz)
			k.box(c + Vector3(0, 0.03, 0), Vector3(25.5, 0.14, 25.5), WALK, "concrete")
			var d := Vector2(bx, bz - DONUT_AT.z).length()
			var hmax := lerpf(178.0, 72.0, clampf(d / 170.0, 0.0, 1.0))
			_north_block(k, rng, c, String(kinds[ki % kinds.size()]), hmax, boxy)
			ki += 1
	k.box(Vector3(0, 0.03, DONUT_AT.z), Vector3(62.0, 0.14, 25.5), Color(0.5, 0.48, 0.46, 0.0), "concrete")      # the donut plaza
	_donut(k, DONUT_AT)
	_sky_bridges(k, rng, boxy)
	_done("North", k)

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
			k.cyl(c + Vector3(0, hh + 1.0, 0), r * 0.75, 2.0, NEON[rng.randi() % NEON.size()], "neon", false, false, 400.0)   # a lit crown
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
func _donut(k: Kit, at: Vector3) -> void:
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
		k.box(ctr + radial * rm, Vector3(chord, ro - ri, depth), ring_col, "facade", true, Basis(tang, radial, Vector3(0, 0, 1)))
	for sgn in [-1.0, 1.0]:
		for i in segs:
			var a := TAU * (i + 0.5) / segs
			var radial := Vector3(cos(a), sin(a), 0); var tang := Vector3(-sin(a), cos(a), 0)
			k.box(ctr + radial * (ri + 0.25) + Vector3(0, 0, sgn * (depth * 0.5 + 0.06)), Vector3(2.0 * ri * sin(PI / segs) * 1.05, 0.5, 0.1),
				NEON[0], "neon", false, Basis(tang, radial, Vector3(0, 0, 1)), false, 600.0)
	features.donut = {"centre": ctr, "axis": Vector3(0, 0, 1), "r_in": ri, "r_out": ro, "depth": depth, "base_h": bh}
	_tower(at, Vector3(bw * 2.08, cy + ro, bw), col, "donut", "north")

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
	var k := _kit("Kowloon")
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
	if rng.randf() < 0.18 and sz.x > 9.0:                         # a rooftop neon billboard on a frame
		var bp := c + Vector3(0, top + 4.5, 0)
		k.box(bp, Vector3(minf(sz.x - 1.0, 9.0), 3.4, 0.3), NEON[rng.randi() % NEON.size()], "neon", true, Basis(), false, 320.0)
		for sx in [-1.0, 1.0]: k.beam(c + Vector3(sx * 3.0, top, 0), c + Vector3(sx * 3.0, top + 2.8, 0), 0.2, DARK, "steel", false, true, 220.0)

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
				if rng.randf() < 0.2 and not tall:                                 # a roof billboard
					k.box(c + Vector3(0, h + 5.0, (d * 0.5 - 1.0) * (1.0 if side[0] > 0.0 else -1.0) * -1.0), Vector3(minf(w - 2.0, 12.0), 4.0, 0.3), NEON[rng.randi() % NEON.size()], "neon", true, Basis(), false, 320.0)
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
	var lb := Label3D.new(); lb.text = "PRECINCT 9"; lb.font_size = 96; lb.pixel_size = 0.02; lb.outline_size = 10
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
	var zc := -335.0; var dw := 34.0; var top := 9.0; var x0 := -335.0; var x1 := 335.0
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
	for zz in [zc - 9.0, zc - 5.0, zc + 5.0, zc + 9.0]: k.box(Vector3(0, top + 0.006, zz), Vector3(x1 - x0, 0.012, 0.15), Color(0.85, 0.85, 0.8, 0.0), "concrete", false, Basis(), false, 200.0)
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
	k.box(Vector3(0, 0.05, -404), Vector3(670, 0.1, 12), Color(0.58, 0.55, 0.5, 0.0), "concrete")          # the promenade
	k.box(Vector3(-130, 0.04, -381), Vector3(340, 0.08, 32), Color(0.24, 0.36, 0.2, 0.0), "concrete")       # the lawn
	var rng := RandomNumberGenerator.new(); rng.seed = 404
	for i in 34:
		var p := Vector3(rng.randf_range(-295, 30), 0, rng.randf_range(-394, -368))
		if abs(p.x + 120.0) < 22.0: continue
		k.cyl(p + Vector3(0, 2.0, 0), 0.25, 4.0, Color(0.3, 0.22, 0.15, 0.0), "concrete", true, true, 240.0)
		k.cyl(p + Vector3(0, 5.5, 0), rng.randf_range(1.8, 2.6), 3.6, Color(0.18, 0.32, 0.16, 0.0), "concrete", false, true, 240.0)
	# THE FERRIS WHEEL: hub 50 m up, R 44 m, A-frame legs both sides
	var hub := Vector3(-120, 50, -385)
	for sz in [-1.0, 1.0]:
		for sx in [-1.0, 1.0]:
			k.beam(hub + Vector3(sx * 16.0, -50.0, sz * 8.0), hub + Vector3(0, 0, sz * 4.8), 1.1, Color(0.9, 0.9, 0.92, 0.0), "steel")
	k.box(hub, Vector3(1.6, 1.6, 11.0), DARK, "steel")
	k.box(hub + Vector3(0, -49.6, 0), Vector3(16, 0.8, 9), CONCRETE, "concrete")                           # the boarding deck
	wheel = Movers.Wheel.new(); wheel.position = hub; add_child(wheel); wheel.build()
	features.wheel = {"hub": hub, "R": wheel.R}
	_done("Waterfront", k)

# ================================================================ RIVER + THE SUSPENSION BRIDGE (+ its flyover)
func _river_and_bridge() -> void:
	var k := _kit("River", "stone")
	var zs: float = RIVER[1]; var zn: float = RIVER[0]; var w := BOUNDS.size.x
	k.box(Vector3(0, -4.2, (zs + zn) * 0.5), Vector3(w, 0.4, zs - zn), Color(0.28, 0.26, 0.22, 0.0), "concrete")      # the bed (−4)
	for zz in [zs - 0.5, zn + 0.5]: k.box(Vector3(0, -2.03, zz), Vector3(w, 3.94, 1.0), Color(0.45, 0.44, 0.42, 0.0), "concrete")   # quay walls
	k.box(Vector3(0, -2.7, (zs + zn) * 0.5), Vector3(w, 0.02, zs - zn - 2.0), Color.WHITE, "water", false, Basis(), false, 0.0)    # water (waist-deep)
	for sx in [-250.0, -60.0, 140.0, 280.0]:                                         # steps out of the river, both banks
		for bank in [[zs - 1.0, -1.0], [zn + 1.0, 1.0]]:
			for i in 12:
				var y := -4.0 + (i + 1) * 0.333
				k.box(Vector3(sx, y - 0.1665, float(bank[0]) + float(bank[1]) * (5.4 - i * 0.45 - 0.225)), Vector3(3.0, 0.333, 0.45), CONCRETE, "concrete")
	_done("River", k)
	var b := _kit("Bridge", "stone")
	var X := BRIDGE_X; var Y := BRIDGE_Y; var hw := 7.0
	var road := Color(0.3, 0.3, 0.31, 0.0)
	var prof := [[-215.0, 0.0], [-312.0, Y], [-500.0, Y], [-570.0, 0.0]]           # deck top along z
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
	for pz in [-230.0, -254.0, -278.0, -296.0, -314.0, -356.0, -380.0, -400.0, -505.0, -525.0, -545.0]:
		var py := _bridge_y(pz) - 1.2
		if py > 1.5: b.box(Vector3(X, py * 0.5, pz), Vector3(2.0, py, 2.0), CONCRETE, "concrete")
	# the pylons (on piers in the river), the main cables, the suspenders
	var cab := Color(0.25, 0.27, 0.3, 0.0); var tops := 63.5
	for pz in [-414.0, -486.0]:
		b.box(Vector3(X, -1.75, pz), Vector3(24, 4.5, 6), CONCRETE, "concrete")
		for sx in [-8.5, 8.5]: b.box(Vector3(X + sx, (tops + 4.0) * 0.5 - 4.0 + 0.0, pz), Vector3(2.4, tops + 4.0, 2.4), Color(0.75, 0.25, 0.18, 0.0), "steel")
		for yy in [Y - 1.8, tops - 1.5]: b.box(Vector3(X, yy, pz), Vector3(19.4, 1.6, 2.0), Color(0.75, 0.25, 0.18, 0.0), "steel")
	var zm := -450.0; var sag := Y + 2.0
	features.bridge = {"x": X, "deck": Y, "pylons": [-414.0, -486.0], "top": tops, "mid": Vector3(X, sag, zm), "cables": 0, "suspenders": 0}
	for sx in [-7.6, 7.6]:
		var pts := [Vector3(X + sx, Y + 0.6, -386.0)]
		for i in 7: pts.append(Vector3(X + sx, lerpf(Y + 0.6, tops, (i + 1) / 7.0), lerpf(-386.0, -414.0, (i + 1) / 7.0)))
		for i in range(1, 25):
			var z := lerpf(-414.0, -486.0, i / 24.0)
			pts.append(Vector3(X + sx, sag + (tops - sag) * pow((z - zm) / 36.0, 2.0), z))
		for i in 7: pts.append(Vector3(X + sx, lerpf(tops, Y + 0.6, (i + 1) / 7.0), lerpf(-486.0, -514.0, (i + 1) / 7.0)))
		for i in pts.size() - 1:
			b.beam(pts[i], pts[i + 1], 0.7, cab, "steel"); features.bridge.cables += 1
		for z in range(-480, -414, 6):
			var yc := sag + (tops - sag) * pow((float(z) - zm) / 36.0, 2.0)
			b.beam(Vector3(X + sx, Y + 0.3, float(z)), Vector3(X + sx, yc, float(z)), 0.15, cab, "steel"); features.bridge.suspenders += 1
		for az in [-386.0, -514.0]: b.box(Vector3(X + sx, Y + 0.6, az), Vector3(2.4, 2.4, 3.0), CONCRETE, "concrete")
	_done("Bridge", b)

static func _bridge_y(z: float) -> float:
	if z > -215.0: return 0.0
	if z > -312.0: return BRIDGE_Y * (-215.0 - z) / 97.0
	if z > -500.0: return BRIDGE_Y
	return maxf(0.0, BRIDGE_Y * (z + 570.0) / 70.0)

# ================================================================ STEELWORKS (girder structures, beyond the river)
func _steelworks() -> void:
	var k := _kit("Steelworks", "metal")
	var rust := Color(0.5, 0.28, 0.17, 0.0); var grey := Color(0.45, 0.46, 0.48, 0.0)
	k.box(Vector3(0, 0.05, -495), Vector3(670, 0.1, 10), Color(0.58, 0.55, 0.5, 0.0), "concrete")
	# THE GIRDER GRID: a 32 m steel cube, beams every 8 m in all three directions (75 full-length members)
	var G := Vector3(20, 0, -540); var n := 5; var sp := 8.0
	for i in n:
		for j in n:
			var a := float(i) * sp - 16.0; var bb := float(j) * sp
			k.box(G + Vector3(0, bb + 0.3, a), Vector3(32.6, 0.6, 0.6), rust, "steel")                # along x
			k.box(G + Vector3(a, bb + 0.3, 0), Vector3(0.6, 0.6, 32.6), rust, "steel")                # along z
			var c2 := float(j) * sp - 16.0
			k.box(G + Vector3(a, 16.3, c2), Vector3(0.6, 32.6, 0.6), rust, "steel")                  # columns
	features.girder_grid = {"centre": G + Vector3(0, 16, 0), "size": 32.0, "spacing": sp}
	# a GAS-HOLDER frame: 12 columns on a 22 m circle, 4 ring girders, the bell inside
	var H := Vector3(-215, 0, -540); var R := 22.0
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
	for P in [Vector3(-110, 0, -530), Vector3(-30, 0, -562)]:
		var legs := [Vector3(-4, 0, -4), Vector3(4, 0, -4), Vector3(4, 0, 4), Vector3(-4, 0, 4)]
		for L in legs: k.beam(P + L, P + L * 0.15 + Vector3(0, 48, 0), 0.5, grey, "steel")
		for yy in [10.0, 20.0, 30.0, 40.0]:
			var f: float = 1.0 - yy / 48.0 * 0.85
			for q in 4: k.beam(P + legs[q] * f + Vector3(0, yy, 0), P + legs[(q + 1) % 4] * f + Vector3(0, yy, 0), 0.3, grey, "steel", false, true, 300.0)
		for yy in [32.0, 42.0]: k.box(P + Vector3(0, yy, 0), Vector3(22.0, 0.6, 0.6), grey, "steel")
	for sx in [-10.0, 0.0, 10.0]: k.pole(Vector3(-110 + sx, 31.5, -530), Vector3(-30 + sx, 31.5, -562), 0.05, Color(0.1, 0.1, 0.1, 0.0), "steel", false, false, 300.0)
	# warehouses, a chimney, a conveyor truss
	k.box(Vector3(160, 7, -530), Vector3(46, 14, 24), _c(Color(0.55, 0.56, 0.58), Kit.STYLE_PLAIN), "facade")
	k.box(Vector3(245, 9, -548), Vector3(40, 18, 30), _c(Color(0.6, 0.52, 0.44), Kit.STYLE_PLAIN), "facade")
	k.cyl(Vector3(205, 36, -566), 3.0, 72.0, Color(0.6, 0.58, 0.56, 0.0), "concrete")
	for yy in [60.0, 66.0]: k.cyl(Vector3(205, yy, -566), 3.05, 2.0, Color(0.85, 0.2, 0.15, 0.0), "concrete", false)
	k.beam(Vector3(183, 15.5, -530), Vector3(225, 19.5, -545), 2.6, rust, "steel", true, true, -1.0, 2.6)
	# THE RAIL YARD + its gantry crane
	for i in 6:
		var tx := -322.0 + i * 10.0
		for rx in [-0.75, 0.75]: k.box(Vector3(tx + rx, 0.08, -535), Vector3(0.12, 0.16, 70.0), DARK, "steel", false, Basis(), false, 200.0)
	var rng := RandomNumberGenerator.new(); rng.seed = 575
	for i in 10:
		var tx := -322.0 + (rng.randi() % 6) * 10.0; var tz := rng.randf_range(-562.0, -508.0)
		k.box(Vector3(tx, 2.1, tz), Vector3(3.0, 3.6, 13.0), [Color(0.5, 0.2, 0.15, 0.0), Color(0.2, 0.3, 0.45, 0.0), Color(0.35, 0.35, 0.3, 0.0)][i % 3], "steel")
	for gx in [-330.0, -264.0]:
		for gz in [-528.0, -520.0]: k.beam(Vector3(gx, 0, gz + (-4.0 if gz < -524.0 else 4.0)), Vector3(gx, 22.0, gz), 0.9, Color(0.95, 0.72, 0.08, 0.0), "steel")
	k.box(Vector3(-297, 22.8, -524), Vector3(68.0, 1.6, 2.4), Color(0.95, 0.72, 0.08, 0.0), "steel")
	k.box(Vector3(-290, 21.4, -524), Vector3(3.0, 1.6, 3.0), DARK, "steel")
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

func _train() -> void:
	var k := _kit("Line", "stone")
	var n := train_path.size()
	var deck := Color(0.48, 0.47, 0.45, 0.0)
	var step := 6
	var s_acc := 0.0
	features.line = {"length": 0.0, "pillars": 0, "tunnel_m": 0.0, "station": STATION_Z}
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
			for sgn in [-1.0, 1.0]:
				var bot := mid.y - 1.15; var top := GROUND_TOP - 0.2
				k.box(Vector3(mid.x + sgn * off, (bot + top) * 0.5, mid.z), Vector3(0.5, top - bot, L + 0.7), CONCRETE, "concrete")
			if mid.y < -4.4:                                          # covered: the tunnel (+ a light strip on its roof)
				features.line.tunnel_m += L
				k.box(Vector3(mid.x, GROUND_TOP - 0.28, mid.z), Vector3(0.5, 0.04, L * 0.6), Color(0.9, 0.95, 1.0), "neon", false, Basis(), false, 120.0)
		elif mid.y > 2.5 and fmod(s_acc, 24.0) < L:                   # a pillar every 24 m
			var top2 := mid.y - 1.15
			k.box(Vector3(mid.x, top2 * 0.5, mid.z), Vector3(1.4, top2, 1.4), CONCRETE, "concrete")
			features.line.pillars += 1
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
	var sign := Label3D.new(); sign.text = "M  WEST BLVD"; sign.font_size = 72; sign.pixel_size = 0.012; sign.outline_size = 8
	sign.position = Vector3(-119.5, 3.2, -129.6); sign.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y; add_child(sign)
	_done("Line", k)
	train = Movers.Train.new(); add_child(train); train.build(train_path)

# ================================================================ CARS (real models, batched)
const CAR_MODELS := {"sports": [4.67, 1.98, 1.25], "police_suv": [5.05, 2.28, 1.94], "charger": [5.1, 2.04, 1.71], "taxi": [5.08, 2.08, 1.5],
	"sedan": [4.36, 1.94, 1.34], "hatchback": [3.96, 1.74, 1.36], "suv": [4.62, 2.06, 1.73], "pickup": [5.18, 2.06, 1.7], "boxtruck": [5.86, 2.42, 2.84]}
const TRAFFIC := ["sedan", "hatchback", "suv", "pickup", "taxi", "sedan", "suv"]
func _cars() -> void:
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
	# north: parked along the east-west streets + the avenue
	for zs in [-114.5, -151.5, -188.5, -225.5, -262.5]:
		for side in [-1.0, 1.0]:
			var x := -62.0 + rng.randf_range(0, 6)
			while x < 100.0:
				if abs(x) > 8.0 and not (abs(x - BRIDGE_X) < 9.0 and zs < -210.0) and rng.randf() < 0.5: _car(TRAFFIC[rng.randi() % TRAFFIC.size()], Vector3(x, 0, zs + side * 4.6), PI * 0.5 if side > 0 else -PI * 0.5)
				x += rng.randf_range(7.0, 16.0)
	for z in range(-100, -290, -14):
		if abs(float(z) - DONUT_AT.z) < 16.0: continue
		if rng.randf() < 0.55: _car(TRAFFIC[rng.randi() % TRAFFIC.size()], Vector3(4.6 * (1.0 if rng.randf() < 0.5 else -1.0), 0, float(z)), 0.0 if rng.randf() < 0.5 else PI)
	# kowloon: red taxis everywhere
	for r in range(-2, 6):
		var zst := -16.0 - r * 49.0 - 44.5
		var x := -316.0
		while x < -132.0:
			if rng.randf() < 0.45 and (x < -200.0 or x > -196.0): _car("taxi" if rng.randf() < 0.7 else TRAFFIC[rng.randi() % TRAFFIC.size()], Vector3(x, 0, zst + (2.2 if rng.randf() < 0.5 else -2.2)), PI * 0.5 if rng.randf() < 0.5 else -PI * 0.5, Color(1.0, 0.35, 0.32) if rng.randf() < 0.7 else Color.WHITE)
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
	for side in [[36.2, -PI * 0.5], [59.8, PI * 0.5]]:
		var x := 164.0
		while x < 326.0:
			if rng.randf() < 0.45: _car(["police_suv", "charger", "sedan", "taxi", "suv"][rng.randi() % 5], Vector3(x, 0, side[0]), side[1])
			x += rng.randf_range(7.0, 14.0)
	# the interstate jam (both carriageways)
	for lane in [-347.0, -343.0, -339.0, -331.0, -327.0, -323.0]:
		var x := -320.0 + rng.randf_range(0, 20)
		while x < 320.0:
			if abs(x - BRIDGE_X) > 12.0 and rng.randf() < 0.55:
				_car(("boxtruck" if rng.randf() < 0.15 else TRAFFIC[rng.randi() % TRAFFIC.size()]), Vector3(x, 9.0, lane), -PI * 0.5 if lane < -335.0 else PI * 0.5)
			x += rng.randf_range(9.0, 18.0)
	# the site: box trucks by the yard
	_car("boxtruck", Vector3(250, 0, -45), 0.3); _car("boxtruck", Vector3(172, 0, -110), PI * 0.5)
	var k := _kit("Cars", "metal", 220.0)
	for c in cars:
		var m: String = c.model; var dims: Array = CAR_MODELS[m]
		var b := Basis(Vector3.UP, float(c.yaw))
		if have.has(m): k._add("car_" + m, "car", Transform3D(b, c.at), c.tint, true, 220.0)
		else: k.box(c.at + Vector3(0, float(dims[2]) * 0.45, 0), Vector3(float(dims[1]), float(dims[2]) * 0.9, float(dims[0])), Color(0.4, 0.42, 0.45, 0.0), "steel", false, b, true, 220.0)
		k.add_box_shape(c.at + Vector3(0, float(dims[2]) * 0.42, 0), Vector3(float(dims[1]) * 0.95, float(dims[2]) * 0.84, float(dims[0]) * 0.96), b)
	_done("Cars", k)
	features.cars = {"count": cars.size(), "models": have.keys()}

func _car(model: String, at: Vector3, yaw: float, tint := Color.WHITE) -> void:
	cars.append({"model": model, "at": at, "yaw": yaw, "tint": tint})

# ================================================================ SKY LANES (Lumen 11-01: rare flying cars + landing pads)
const SkyLanes := preload("res://scripts/city_skylanes.gd")
var skylanes                     ## SkyLanes (city_skylanes.gd)
func _skylanes() -> void:
	if OS.get_environment("IRIS_NO_LUMEN") == "1": return            # (A/B perf: Lumen as it was before 11-01)
	skylanes = SkyLanes.new(); skylanes.name = "SkyLanes"; add_child(skylanes)
	var core: Array = get_parent().get("towers") if get_parent() and get_parent().get("towers") != null else []
	skylanes.build(self, towers + core)

# ================================================================ LUMEN'S DISTRICTS dressed "younger cyberpunk" (city_lumen.gd, 11-01)
const LumenStyle := preload("res://scripts/city_lumen.gd")
var lumen                        ## LumenStyle
func _lumen() -> void:
	if OS.get_environment("IRIS_NO_LUMEN") == "1": return
	lumen = LumenStyle.new(); lumen.build(self)
	features.lumen = lumen.describe()

# ================================================================ for tests
func describe() -> Dictionary:
	var out := {"towers": towers.size(), "build_ms": build_ms, "worst_step_ms": worst_step_ms, "districts": {}, "bridges": bridges.size(), "cars": cars.size(),
		"line_m": snappedf(float(features.line.length), 0.1) if features.has("line") else 0.0}
	for d in district_info:
		out.districts[d] = {"pieces": district_info[d].pieces, "shapes": district_info[d].shapes, "batches": district_info[d].batches}
	var shapes := {}
	for t in towers: shapes[t.shape] = int(shapes.get(t.shape, 0)) + 1
	out.shapes = shapes
	return out

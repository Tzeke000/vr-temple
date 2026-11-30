extends RefCounted
## LUMEN'S STREETS, PAINTED AS REAL AMERICAN ROADS (roads-1107, Zeke 11-06: "next for the city = make the roads look
## realistic" — road PIECES, American markings; the old core's plain yellow strips are gone). The street NETWORK of the
## old core (city.gd) + the Heights grid that continues it (city_big.gd _north) as street records for road_paint.gd,
## which picks the pieces (4-way / T / corner junctions, straights with crosswalk + stop-bar approaches) and draws them
## all as ONE MultiMesh (one draw call, no shadows).
##   LUMEN AVENUE (x 0)      2 lanes each way, double yellow, white dashed lane lines, turn arrows (the cars on it stand in
##                           the right-hand lanes); broken by the donut plaza (two T junctions)
##   N–S streets (x ±37.5, 75)   1 lane each way + parking both sides, double yellow
##   core cross streets      1 lane each way + parking, double yellow
##   Heights cross streets   1 lane each way + parking, single DASHED yellow (quiet streets: passing allowed)
##   KOWLOON's grid        narrow: 1 lane each way (the red taxis queue in them), double yellow, 21 four-ways
##   PRECINCT boulevard     divided: 3 lanes a side + parking, yellow left-edge lines along the median
##   the INTERSTATE deck    divided: 3 × 4 m lanes a side + shoulders (replaces its plain solid white strips)
##   WEST + NORTH perimeter  1 lane each way + parking, double yellow: the cross streets T into the west one, the N–S
##                           streets into the north one, and the two meet in a real 90° TURN at the north-west corner
## Widths are the gaps between the sidewalk blocks that already exist (12 m N–S, 11.5 m E–W). The numbers below mirror
## city.gd BLOCK_X/BLOCK_Z/BLOCK_HALF and city_big.gd NX/NZ/DONUT_AT/BRIDGE_X (unit/road_paint_unit.gd asserts they match).
const Paint := preload("res://scripts/kit/road_paint.gd")
const CORE_S := 64.75            ## the core's south block edge (BLOCK_Z[0] + 12.75)
const CORE_W := -69.0            ## the grid's west block edge (BLOCK_X[0] − 12.75)
const CORE_E := 69.0
const HEIGHTS_E := 106.5         ## NX[-1] + 12.75
const HEIGHTS_N := -293.75       ## NZ[-1] − 12.75
const DONUT_PLAZA := [-145.75, -120.25]   ## z: the donut plaza across the avenue (city_big.gd: 25.5 deep, DONUT_AT.z −133 —
                                          ## (integ5-1108) aurspace-1107 moved the donut two rows south from −207)
## (integ5-1108) AURELION's future base (city_big.gd AURELION_FUTURE_BASE, aurspace-1107): its streets are the paved plaza
## now — no paint inside it (x0, z0, x1, z1; unit/road_paint_unit.gd asserts it matches city_big's rect)
const FUTURE_BASE := [-18.75, -281.5, 56.25, -206.5]
const RAMP_FOOT := -575.0        ## z: the bridge flyover's ramp leaves the ground on the x 75 street here (city_big.gd prof)
const CORE_Z := [33.5, -3.5, -40.5]
const HEIGHTS_Z := [-77.5, -114.5, -151.5, -188.5, -225.5, -262.5]
const WEST_X := -75.0            ## (perimeter) the WEST street along the grid's west edge (open ground: core slab to −88, then the big slab)
const NORTH_Z := -299.75         ## (perimeter) the NORTH street along the Heights' north edge (under the circular line's viaduct)
const NORTH_E := 60.0            ## …ends before x 75 (the flyover's pier at z −296 stood there until river-1112 moved the ramp south)
const KOWLOON_X := [-174.0, -222.0, -270.0]          ## N–S street centres between the block columns (xh = −130 − 48·c)
const KOWLOON_Z := [37.5, -11.5, -60.5, -109.5, -158.5, -207.5, -256.5]   ## E–W centres between the rows (zh = −16 − 49·r)
const KOWLOON_W := -314.75                           ## the outer block edges (x −130.75 … −313.75 sidewalks + the far kerb)
const KOWLOON_E := -129.25
const KOWLOON_N := -301.75
const KOWLOON_S := 82.75
const OLD_GROUND_N := -78.0      ## city_big.gd OLD_GROUND[0]: north of this the big city's slab (top 0.0); south the core's (top −0.04)

static func streets(with_heights := true) -> Array:
	var s := []
	var north: float = HEIGHTS_N if with_heights else -71.75
	# the avenue
	if with_heights:
		s.append({"axis": "z", "at": 0.0, "from": DONUT_PLAZA[1], "to": CORE_S, "W": 12.0, "lanes": 2, "park": false, "center": Paint.C_DOUBLE})
		s.append({"axis": "z", "at": 0.0, "from": HEIGHTS_N, "to": DONUT_PLAZA[0], "W": 12.0, "lanes": 2, "park": false, "center": Paint.C_DOUBLE})
	else:
		s.append({"axis": "z", "at": 0.0, "from": north, "to": CORE_S, "W": 12.0, "lanes": 2, "park": false, "center": Paint.C_DOUBLE})
	for x in [-37.5, 37.5]:
		s.append({"axis": "z", "at": x, "from": north, "to": CORE_S, "W": 12.0, "lanes": 1, "park": true, "center": Paint.C_DOUBLE})
	var west: float = WEST_X - 6.0 if with_heights else CORE_W
	for z in CORE_Z:
		s.append({"axis": "x", "at": z, "from": west, "to": CORE_E, "W": 11.5, "lanes": 1, "park": true, "center": Paint.C_DOUBLE})
	if with_heights:
		s.append({"axis": "z", "at": 75.0, "from": RAMP_FOOT, "to": -71.75, "W": 12.0, "lanes": 1, "park": true, "center": Paint.C_DOUBLE})
		for z in HEIGHTS_Z:
			s.append({"axis": "x", "at": z, "from": west, "to": HEIGHTS_E, "W": 11.5, "lanes": 1, "park": true,
				"center": Paint.C_DOUBLE if z == HEIGHTS_Z[0] else Paint.C_DASHED})
		s.append({"axis": "z", "at": WEST_X, "from": NORTH_Z - 6.0, "to": CORE_S, "W": 12.0, "lanes": 1, "park": true, "center": Paint.C_DOUBLE})
		s.append({"axis": "x", "at": NORTH_Z, "from": WEST_X - 6.0, "to": NORTH_E, "W": 12.0, "lanes": 1, "park": true, "center": Paint.C_DOUBLE})
		# KOWLOON (city_big.gd _kowloon: 4 × 8 blocks of 41.5 m sidewalk squares on a 48 m (x) × 49 m (z) pitch): narrow
		# 1-lane-each-way streets, no parking (the taxis queue in the lanes), double yellow; 3 N–S × 8 E–W, 21 crossings
		for x in KOWLOON_X:
			s.append({"axis": "z", "at": x, "from": KOWLOON_N, "to": KOWLOON_S, "W": 6.5, "lanes": 1, "park": false, "center": Paint.C_DOUBLE})
		for z in KOWLOON_Z:
			s.append({"axis": "x", "at": z, "from": KOWLOON_W, "to": KOWLOON_E, "W": 7.5, "lanes": 1, "park": false, "center": Paint.C_DOUBLE})
		# DIVIDED roads (straight, no junctions): solid yellow left-edge lines by the median, white dashed lanes, white edge lines
		s.append({"axis": "x", "at": 48.0, "from": 159.0, "to": 329.0, "W": 28.0, "lanes": 3, "c0": 1.3, "outer": 3.2,
			"center": Paint.C_MEDIAN, "y": 0.01})                       # PRECINCT's boulevard (2 m median; parked cars at ±11.8)
		s.append({"axis": "x", "at": -695.0, "from": -335.0, "to": 335.0, "W": 33.0, "lanes": 3, "c0": 2.0, "outer": 2.5,
			"center": Paint.C_MEDIAN, "y": 9.01})                       # the INTERSTATE deck (top 9.0; lanes at ±4/8/12, shoulders; city_big INTERSTATE_Z −695 since river-1112)
		# (tallcore-1112) THE TALL CORE (south) + CIVIC CENTER's grid (city_tallcore.gd: z −340…−640, x −335…335, 12 m roads)
		if OS.get_environment("IRIS_NO_TALLCORE") != "1": s.append_array(load("res://scripts/city_tallcore.gd").streets(Paint.C_DOUBLE))
		s = cut_rect(s, FUTURE_BASE)
		if load("res://scripts/city_tallcore.gd").d1_on(): s = d1_streets(s)
	return s

## (oldcityB-1114) D1 AURELION SQUARE (city_tallcore.gd D1, IRIS_OLDCITY_D1=1) on the tall core's grid: the Heights' streets inside
## the square + the east block are gone (cut at their sidewalks' outer edges: the square x −69…69, the east block x 81…138, both
## z −334 … the seam −194.25), the perimeter NORTH street under the viaduct is gone (the square covers it), the WEST street
## (x −75) runs from the tall core's z −340 street (it began at the north street's corner) and the x 75 street runs through as
## before; the stubs a cut leaves at a kept street (≤ one road wide) are dropped
const D1_CUTS := [[-69.0, -334.0, 69.0, -194.25], [81.0, -334.0, 138.0, -194.25]]
static func d1_streets(s: Array) -> Array:
	var out := []
	for st in s:
		if st.axis == "x" and absf(float(st.at) - NORTH_Z) < 0.01: continue
		if st.axis == "z" and absf(float(st.at) - WEST_X) < 0.01 and absf(float(st.from) - (NORTH_Z - 6.0)) < 0.01:
			var w: Dictionary = st.duplicate(); w.from = -340.0; out.append(w); continue
		out.append(st)
	for r in D1_CUTS: out = cut_rect(out, r)
	var keep := []
	for st in out:
		var L: float = absf(float(st.to) - float(st.from))
		var at: float = float(st.at)
		if L <= 12.5 and st.axis == "x" and at < -194.25 and at > -334.0: continue
		keep.append(st)
	return keep

## (integ5-1108) every street whose centre line runs through the rect [x0, z0, x1, z1] loses that span (split in two when
## it passes right through) — the paint stops at the plaza's edge like the kerbs do
static func cut_rect(s: Array, r: Array) -> Array:
	var out := []
	for st in s:
		var at: float = float(st.at); var a: float = minf(float(st.from), float(st.to)); var b: float = maxf(float(st.from), float(st.to))
		var lo: float = float(r[1]) if st.axis == "z" else float(r[0]); var hi: float = float(r[3]) if st.axis == "z" else float(r[2])
		var c0: float = float(r[0]) if st.axis == "z" else float(r[1]); var c1: float = float(r[2]) if st.axis == "z" else float(r[3])
		if at <= c0 or at >= c1 or b <= lo or a >= hi:
			out.append(st); continue
		for span in [[a, lo], [hi, b]]:
			if span[1] - span[0] > 1.0:
				var p: Dictionary = st.duplicate(); p.from = span[0]; p.to = span[1]; out.append(p)
	return out

## the paint's height: 1 cm over whichever slab is under the piece's centre (the core's top is −0.04, the big city's 0.0;
## a piece within 6 m of the seam sits on the higher one)
static func ytop(x: float, z: float) -> float:
	return -0.03 if (z > OLD_GROUND_N + 6.0 and absf(x) < 88.0) else 0.01

## the network → {node: MultiMeshInstance3D, pieces, junctions, counts}
static func build(with_heights := true) -> Dictionary:
	var g := Paint.grid(streets(with_heights), ytop)
	g.node = Paint.build(g.pieces, "Roads")
	return g

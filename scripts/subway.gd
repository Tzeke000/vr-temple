extends Node3D
## THE ROW LINE — a subway linking the real cities (Zeke 11-01: "SUBWAY LINKING THE CITIES — would be nice"). Twin
## tunnels under the row (z −2000), west → east: Chicago (Monroe) · Dubai (Burj Khalifa / Dubai Mall) · Midtown (42 St–
## Bryant Park) · Tokyo (Tochōmae). Each station sits where the REAL one is (OpenStreetMap: data/subway/row_line.json, made
## by tools/city2/osm_subway.py) and its platform runs along the real track's bearing; the tunnels between them are ours.
## Destinations.gd builds it on every peer (the server too: pads + colliders) and wires the pads into the teleport hub.
## ★ It never connects to Lumen (Zeke 11-01 15:2x: "Lumen's subway stays in Lumen").
##
## SUBWAY v2 (11-01 15:2x, Zeke: "second train = yes", "some subways can have BOTH" stairs and lifts, "materials must look
## like what they are", "tempered glass windows", "real subway train models"):
##  · TWO TRACKS, TWO TRAINS. Right-hand running: eastbound on the +v track (right of travel), westbound on −v. Both trains
##    run the same clock-driven shuttle timetable half a period apart; at each terminal a CROSSOVER before the platform puts
##    the arriving train onto the track it leaves on. The timetable is time-symmetric, so while one train crosses over at one
##    end the other is at the far end — the two can never meet (S3b checks it). Each direction now gets a train every P/2.
##  · PLATFORMS as the real stations (OSM platform ways): an ISLAND between the tracks (Monroe, 42 St, Tochōmae — the tracks
##    spread round it over FLARE m) or a SIDE platform on each track (Burj Khalifa / Dubai Mall).
##  · STAIRS from the sidewalk at a real OSM entrance (a hole cut in the sidewalk + roadway — city2.gd asks street_holes()),
##    down to a passage on top of the station roof (MEZZ_Y), along it, and down a second flight through the roof onto the
##    platform. The street LIFT kiosks stay (server-decided teleport). Every flight is a ≤ 33° ramp collider under real steps.
##  · REAL MATERIALS: CC0 scanned PBR textures (ambientCG, textures/subway/SOURCES.md), world-triplanar so every box gets the
##    right scale with no UVs: cast concrete walls/roof/beams, tiled walls, concrete/terrazzo platforms, yellow tactile edge
##    strips, painted steel columns, rusty rails on concrete ties in ballast.
##  · THE TRAIN: a real CC-BY subway car (props/subway_train, "Subway Car" by crow) — interior, poles, seats, sliding doors;
##    its windows are TEMPERED GLASS (Breaks: material class "tempered_glass", a pane you can't break by hand).
##
## CROSS-SECTION (track-local: u along the line, v across; y above the rail top RAIL_Y):
##   car floor = platform top = FLOOR_H (level boarding) · car 3.26 m wide · platform edge = track centre ± EDGE_V ·
##   tunnel walls = outer track ± WALL_V · roof ROOF_H (the roof slab's top is −3.7 world; the passages sit on it).
## THE TRAINS are pure functions of the shared wall clock — every peer agrees with no traffic. Cars are AnimatableBody3D
## (sync_to_physics): a player standing in one is carried. Doors open only while stopped, on the platform side.
const K := preload("res://scripts/city_kit.gd")
const FarLayer := preload("res://scripts/far_layer.gd")   ## (undercull-1112) the line is an UNDERGROUND SPACE: the ground is a wall
const FOOT := 4.0                           ## the line's footprint grid (m) — under_at() is one lookup a frame
const RAIL_Y := -9.1
const FLOOR_H := 1.1                       ## rail top → car floor = platform top
const PLAT_L := 110.0                      ## platform length (the train: 4 × 16.6 m + 3 × 0.5 m = 68 m)
const PLAT_W := 5.0                        ## a side platform's width
const ISLAND_W := 7.0                      ## an island platform's width
const CAR_W := 3.264                       ## the car model's width (train_built.json)
const EDGE_V := 1.71                       ## track centre → platform edge (car half width 1.632 + an 8 cm gap)
const WALL_V := 2.4                        ## outer track centre → tunnel wall
const TRACK_HS := 2.0                      ## half the track spacing in the tunnels (centres 4.0 m apart: 0.74 m between cars)
const FLARE := 80.0                        ## the tracks spread round an island platform over this (m)
const XO := 100.0                          ## a terminal's crossover length (m)
const ROOF_H := 5.1
const LEAD_M := 20.0                       ## straight track past each platform end before any curve
const TAIL_M := 50.0                       ## tail tunnel past each terminal (+ a buffer stop)
const SEG := 6.0                           ## tunnel pieces along the line (m)
const CELL := 120.0                        ## meshes merged per cell (visibility-ranged)
const VIS := 160.0                         ## tunnel/station draw distance (m) — you only ever see it from inside
const CAR_L := 16.6
const CAR_GAP := 0.5
const CARS := 4
const TRAINS := 2
const CAR_H := 2.55                        ## floor → the roof collider's underside
const CAR_WALL := 1.435                    ## the car's inner wall (x), train_built.json width_walls / 2
const ACCEL := 1.0                         ## m/s² (a real metro: 1.0–1.3)
const VMAX := 22.0                         ## m/s (79 km/h)
const DWELL := 20.0                        ## s at each station
const DOOR_OPEN_AFTER := 1.5               ## s after stopping
const DOOR_CLOSE_BEFORE := 3.0             ## s before leaving
const DOORS := [-5.135, 4.865]             ## door centres along a car (m, the model's), both sides
const DOOR_W := 1.5
const WINDOWS := [[-2.459, -0.306], [0.037, 2.19]]   ## the fixed windows along a car (z), both sides
const WIN_Y := [2.044, 2.737]              ## their sill / head above the rail top
const MODEL := "res://props/subway_train/car.glb"
const MODEL_FAR := "res://props/subway_train/car_far.glb"
const FAR_FROM := 70.0
## stairs + passages (world y: the street is 0, the sidewalk top STREET_Y)
const STREET_Y := 0.15
const MEZZ_Y := -3.5                       ## the passage floor (its slab rests on the station / tunnel roof at −3.7)
const PASS_W := 3.0                        ## passage clear width
const PASS_H := 2.6                        ## passage clear height (ceiling −0.9: under the road slab)
const TREAD := 0.28
const STAIR_CLEAR := 1.7                   ## between the stair's side walls
const OPEN_L := 6.9                        ## the sidewalk opening (osm_subway.py STAIR_L / STAIR_W)
const OPEN_W := 2.3
const PANE_RESPAWN := 60.0                 ## s until a broken window is back (as a prop's respawn)

var data := {}
var stations := []                         ## [{city, name, label, style, layout, at, dir, side, lift, s, stairs: [{c, d}], plan}]
var pts := PackedVector3Array()            ## the line's centreline at rail top, 1 m apart (west → east)
var acc := PackedFloat32Array()            ## arc length at each point
var length := 0.0
var legs := []                             ## the schedule: [{t0, kind: "dwell"|"run", s0, s1, T, station, dep|sg, xo}] one period
var period := 0.0
var body: StaticBody3D
var cars: Array = []                       ## AnimatableBody3D, train-major: train k's are cars[k * CARS + j]
var glass: Array = []                      ## per car: the AnimatableBody3D holding its window panes (tempered glass)
var _panes: Array = []                     ## per car: [{owner (shape owner), box: [Transform3D, size], broken_at}]
var _glass_mesh: Array = []                ## per car: the panes' MeshInstance3D (rebuilt when one breaks)
var _door_shapes: Array = []               ## per car: {-1: [shape owners], 1: [..]} (car-local −x / +x side)
var _door_nodes: Array = []                ## per car: {-1: [leaf nodes], 1: [..]}
var _boards: Array = []                    ## per station: Label3D "next trains"
var doors_open: Array = []                 ## per train: 0 shut, −1 / +1 the side (car-local x) that's open
var openings: Array = []                   ## the street stair openings (world): [{c, d, city}]
var _foot := {}                            ## Vector2i(x / FOOT, z / FOOT) -> true: the tunnels, stations, passages, stairs
var stats := {}

## slot_of: city id -> its slot centre (world). Builds the line, the stations, the stairs, the kiosks + the trains.
func build(slot_of: Dictionary, path := "res://data/subway/row_line.json") -> bool:
	name = "RowLine"
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY: return false
	data = d
	for st in data.stations:
		if not slot_of.has(st.city): continue
		var c: Vector3 = slot_of[st.city]
		var dir := Vector3(cos(float(st.axis)), 0, sin(float(st.axis)))
		var at := c + Vector3(st.x, RAIL_Y, st.z)
		var lift := c + Vector3(st.lift[0], 0, st.lift[1])
		var nv := Vector3(-dir.z, 0, dir.x)                  # +v (right of travel, seen from above with −Z north)
		var side := 1.0 if (lift - at).dot(nv) >= 0.0 else -1.0
		var stairs := []
		for sr in st.get("stairs", []):
			if sr is Dictionary: stairs.append({"c": c + Vector3(sr.x, STREET_Y, sr.z), "d": Vector3(sr.dir[0], 0, sr.dir[1]).normalized()})
		stations.append({"city": st.city, "name": st.name, "label": st.label, "style": st.style, "at": at, "dir": dir,
			"side": side, "lift": lift, "s": 0.0, "layout": str(st.get("layout", "side")), "stairs": stairs})
	stations.sort_custom(func(a, b): return a.at.x < b.at.x)
	if stations.size() < 2: return false
	_orient()
	_centreline()
	_schedule()
	body = StaticBody3D.new(); body.name = "RowLineSolid"; body.set_meta("surface", "concrete"); body.set_meta("city", true)
	var headless := DisplayServer.get_name() == "headless"
	var cells := {}                                          # cell -> [box items] per material
	var mm := {}                                             # cell -> [instance transforms] per (mesh, material)
	_tunnel(cells)
	_track(mm)
	for i in stations.size(): _plan_stairs(i)
	_footprint()
	FarLayer.underground_space(self, under_at, near_opening)   # (undercull-1112) before any mesh/label: layered as they enter
	for i in stations.size():
		_station(i, cells)
		_entrance(i, cells)
	if not headless:
		for key in cells:
			var it: Dictionary = cells[key]
			var holder := Node3D.new(); holder.name = "Cell_%s" % key; holder.position = it.c; add_child(holder)
			_mesh(holder, it.list, it.mat, VIS)
		for key in mm: _multimesh(mm[key])
	add_child(body)
	if not headless: _prewarm_build()
	_train(headless)
	_apply(K.now())
	return true

# ---------------------------------------------------------------- the line
## which way each platform is RUN (its real bearing either way): the combination whose tightest join is widest.
## (Monroe's track is N–S and Dubai's platform start is barely north of Monroe's north end: a cubic join there was a
## 34 m hairpin.)
func _orient() -> void:
	var n := stations.size()
	var best := -1.0; var pick := 0
	for mask in 1 << n:
		var worst := INF
		for i in n - 1:
			var d0: Vector3 = stations[i].dir * (-1.0 if mask & (1 << i) else 1.0)
			var d1: Vector3 = stations[i + 1].dir * (-1.0 if mask & (1 << (i + 1)) else 1.0)
			var j := _join(stations[i].at + d0 * (PLAT_L * 0.5 + LEAD_M), d0, stations[i + 1].at - d1 * (PLAT_L * 0.5 + LEAD_M), d1)
			worst = minf(worst, j.r)
		if worst > best + 0.5: best = worst; pick = mask
	for i in n:
		if pick & (1 << i): stations[i].dir = -stations[i].dir; stations[i].side = -float(stations[i].side)

## a join from b (heading d0) to a2 (heading d1): ARC → STRAIGHT → ARC (a Dubins path: either arc left or right, so an
## S-bend works too), with the WIDEST radius (≤ 1500 m, 10 m steps) for which some such path turns ≤ 200° per arc and is
## ≤ 1.25 × the straight distance (+60 m).
## {r, pts} (r = 0: none found).
static func _join(b: Vector3, d0: Vector3, a2: Vector3, d1: Vector3) -> Dictionary:
	var p := Vector2(b.x, b.z); var q := Vector2(a2.x, a2.z); var u := Vector2(d0.x, d0.z).normalized(); var w := Vector2(d1.x, d1.z).normalized()
	var R := 1500.0
	while R >= 20.0:
		var best = null
		for s1: float in [1.0, -1.0]:
			for s2: float in [1.0, -1.0]:
				var c1 := p + _nrm(u) * R * s1; var c2 := q + _nrm(w) * R * s2
				var D := c2 - c1; var dl := D.length()
				var v: Vector2
				if s1 == s2:
					if dl < 1e-3: continue
					v = D / dl
				else:
					if dl < 2.0 * R: continue
					v = Vector2.from_angle(D.angle() + atan2(2.0 * R * s1, sqrt(dl * dl - 4.0 * R * R)))
				var t1 := c1 - _nrm(v) * R * s1; var t2 := c2 - _nrm(v) * R * s2
				if (t2 - t1).dot(v) < -0.01: continue
				var da1 := fposmod(s1 * (v.angle() - u.angle()), TAU); var da2 := fposmod(s2 * (w.angle() - v.angle()), TAU)
				if da1 > deg_to_rad(200.0) or da2 > deg_to_rad(200.0): continue
				var L := R * (da1 + da2) + t1.distance_to(t2)
				if L > 1.25 * p.distance_to(q) + 60.0: continue      # (a huge radius buys a kilometres-long detour loop)
				if best == null or L < best.L: best = {"L": L, "s1": s1, "s2": s2, "c1": c1, "c2": c2, "v": v, "da1": da1, "da2": da2}
		if best != null:
			var out := [b]
			for arc in [[best.c1, u, best.s1, best.da1], [best.c2, best.v, best.s2, best.da2]]:
				var c: Vector2 = arc[0]; var h0: float = (arc[1] as Vector2).angle(); var sg: float = arc[2]; var da: float = arc[3]
				var m := maxi(1, int(da * R / 2.0))
				for k in m + 1:
					var th := h0 + sg * da * k / m
					var pp := c - _nrm(Vector2.from_angle(th)) * R * sg
					out.append(Vector3(pp.x, b.y, pp.y))
			out.append(a2)
			return {"r": R, "pts": out}
		R -= 10.0
	return {"r": 0.0, "pts": [b, a2]}

static func _nrm(v: Vector2) -> Vector2: return Vector2(-v.y, v.x)

## platform straights at each station (its real axis), fillet joins between (_join), tail tunnels at the ends;
## resampled to 1 m by arc length
func _centreline() -> void:
	var raw := PackedVector3Array()
	var first: Dictionary = stations[0]; var last: Dictionary = stations[-1]
	raw.append(first.at - first.dir * (PLAT_L * 0.5 + LEAD_M + TAIL_M))
	for i in stations.size():
		var st: Dictionary = stations[i]
		var a: Vector3 = st.at - st.dir * (PLAT_L * 0.5 + LEAD_M); var b: Vector3 = st.at + st.dir * (PLAT_L * 0.5 + LEAD_M)
		raw.append(a); raw.append(b)
		if i + 1 < stations.size():
			var nx: Dictionary = stations[i + 1]
			var a2: Vector3 = nx.at - nx.dir * (PLAT_L * 0.5 + LEAD_M)
			var j := _join(b, st.dir, a2, nx.dir)
			for k in range(1, j.pts.size() - 1): raw.append(j.pts[k])
	raw.append(last.at + last.dir * (PLAT_L * 0.5 + LEAD_M + TAIL_M))
	# densify straights + resample by arc length (1 m)
	var dense := PackedVector3Array()
	for i in raw.size() - 1:
		var n := maxi(1, int(ceil(raw[i].distance_to(raw[i + 1]) / 0.5)))
		for k in n: dense.append(raw[i].lerp(raw[i + 1], float(k) / n))
	dense.append(raw[-1])
	var cum := PackedFloat32Array([0.0])
	for i in range(1, dense.size()): cum.append(cum[i - 1] + dense[i].distance_to(dense[i - 1]))
	var total: float = cum[-1]
	pts.clear(); acc.clear()
	var j := 0
	var s := 0.0
	while s <= total:
		while j < dense.size() - 2 and cum[j + 1] < s: j += 1
		var f: float = (s - cum[j]) / maxf(cum[j + 1] - cum[j], 1e-5)
		pts.append(dense[j].lerp(dense[j + 1], f)); acc.append(s)
		s += 1.0
	length = acc[-1]
	for st in stations: st.s = nearest_s(st.at)

## the line at arc length s (clamped): [position, unit tangent]
func at(s: float) -> Array:
	s = clampf(s, 0.0, length)
	var i := mini(int(s), pts.size() - 2)
	var f: float = s - acc[i]
	var d := pts[i + 1] - pts[i]
	return [pts[i] + d * f, d.normalized()]

func nearest_s(p: Vector3) -> float:
	var best := INF; var bs := 0.0
	for i in pts.size():
		var dd := Vector2(pts[i].x - p.x, pts[i].z - p.z).length_squared()
		if dd < best: best = dd; bs = acc[i]
	return bs

## the tightest curve on the CENTRELINE (m) — a 3-point circle every 10 m (test S1: ≥ 150 m)
func min_radius() -> float:
	return _min_r(func(s): return at(s)[0], 0.0, length)

## the tightest curve a TRAIN actually rides (both tracks, the island flares, the terminal crossovers) — test S1c
func track_min_radius() -> float:
	var r := INF
	for ln in [-1.0, 1.0]: r = minf(r, _min_r(func(s): return track_pt(s, ln), 0.0, length))
	for L in legs:
		if L.has("xo"):
			var lo: float = minf(L.xo[0], L.xo[1]) - 20.0; var hi: float = maxf(L.xo[0], L.xo[1]) + 20.0
			r = minf(r, _min_r(func(s): return track_pt(s, _lane(s, L)), lo, hi))
	return r

static func _min_r(f: Callable, s0: float, s1: float) -> float:
	var r := INF
	var s := s0 + 10.0
	while s < s1 - 10.0:
		var a3: Vector3 = f.call(s - 10.0); var b3: Vector3 = f.call(s); var c3: Vector3 = f.call(s + 10.0)
		var a := Vector2(a3.x, a3.z); var b := Vector2(b3.x, b3.z); var c := Vector2(c3.x, c3.z)
		var area := absf((b - a).cross(c - a)) * 0.5
		if area > 1e-3: r = minf(r, a.distance_to(b) * b.distance_to(c) * c.distance_to(a) / (4.0 * area))
		s += 5.0
	return r

## half the distance between the two tracks at s: TRACK_HS in the tunnels, wider round an island platform (smoothstep
## over FLARE m past each end)
func hs(s: float) -> float:
	var h := TRACK_HS
	var wide := ISLAND_W * 0.5 + EDGE_V
	for st in stations:
		if st.layout != "island": continue
		var d := absf(s - float(st.s)) - (PLAT_L * 0.5 + 4.0)
		if d <= 0.0: return wide
		if d < FLARE: h = maxf(h, lerpf(wide, TRACK_HS, K.smooth(d / FLARE)))
	return h

## a point on a track at arc s: lane +1 = the eastbound (+v) track, −1 the westbound one, between = crossing over
func track_pt(s: float, lane: float) -> Vector3:
	var a := at(s); var d: Vector3 = a[1]
	return a[0] + Vector3(-d.z, 0, d.x) * lane * hs(s)

# ---------------------------------------------------------------- the schedule (a pure function of the clock)
## a shuttle: stop at station 0, run to 1, stop, … to the last, then back. A run of distance D with ACCEL/VMAX: a
## trapezoid (or a triangle if D is short). period = Σ runs + Σ dwells. Each leg carries the LANE rule: a dwell stands on
## the track it leaves on (dep), a run keeps to its direction's track (sg) — except the run INTO a terminal, which crosses
## over (xo: the arc span [from, to], ending FLARE m before the platform) onto the track it will leave on.
func _schedule() -> void:
	var order := []
	for i in stations.size(): order.append(i)
	for i in range(stations.size() - 2, 0, -1): order.append(i)
	var last := stations.size() - 1
	legs.clear(); var t := 0.0
	for k in order.size():
		var i: int = order[k]; var j: int = order[(k + 1) % order.size()]
		var s0: float = stations[i].s; var s1: float = stations[j].s
		var sg := signf(s1 - s0)
		legs.append({"t0": t, "kind": "dwell", "s0": s0, "s1": s0, "T": DWELL, "station": i, "dep": sg}); t += DWELL
		var T := run_time(absf(s1 - s0))
		var run := {"t0": t, "kind": "run", "s0": s0, "s1": s1, "T": T, "station": -1, "sg": sg}
		if j == 0 or j == last:
			var e: float = s1 - sg * (PLAT_L * 0.5 + 4.0 + FLARE)
			run["xo"] = [e - sg * XO, e]
		legs.append(run); t += T
	period = t

## the lane (−1 … +1) a car at arc s rides during leg L
static func _lane(s: float, L: Dictionary) -> float:
	if L.kind == "dwell": return float(L.dep)
	var sg: float = L.sg
	if not L.has("xo"): return sg
	var z0: float = L.xo[0]; var z1: float = L.xo[1]
	return lerpf(sg, -sg, K.smooth((s - z0) / (z1 - z0)))

static func run_time(D: float) -> float:
	var da := VMAX * VMAX / ACCEL                          # the distance to reach VMAX and stop again
	if D >= da: return 2.0 * VMAX / ACCEL + (D - da) / VMAX
	return 2.0 * sqrt(D / ACCEL)

## distance covered after time τ of a run of length D (0 … D)
static func run_pos(D: float, tau: float) -> float:
	var T := run_time(D)
	tau = clampf(tau, 0.0, T)
	var vp := minf(VMAX, sqrt(D * ACCEL))                   # peak speed
	var ta := vp / ACCEL
	if tau <= ta: return 0.5 * ACCEL * tau * tau
	if tau >= T - ta: var r := T - tau; return D - 0.5 * ACCEL * r * r
	return 0.5 * ACCEL * ta * ta + vp * (tau - ta)

## train `tr` at clock t (the second train runs the same timetable half a period later):
## {s (centre, arc), v (m/s, signed), station (-1 = running), doors (bool), tau, leg}
func state(t: float, tr := 0) -> Dictionary:
	var tc := fposmod(t + tr * period / TRAINS, period)
	var lo := 0; var hi := legs.size()
	while hi - lo > 1:
		var m := (lo + hi) >> 1
		if float(legs[m].t0) <= tc: lo = m
		else: hi = m
	var L: Dictionary = legs[lo]
	var tau: float = tc - float(L.t0)
	if L.kind == "dwell":
		var open: bool = tau >= DOOR_OPEN_AFTER and tau <= DWELL - DOOR_CLOSE_BEFORE
		return {"s": L.s0, "v": 0.0, "station": L.station, "doors": open, "tau": tau, "leg": L}
	var D: float = absf(float(L.s1) - float(L.s0)); var sg := signf(float(L.s1) - float(L.s0))
	var p := run_pos(D, tau)
	var p2 := run_pos(D, tau + 0.01)
	return {"s": float(L.s0) + sg * p, "v": sg * (p2 - p) / 0.01, "station": -1, "doors": false, "tau": tau, "leg": L}

## which side's doors open (car-local x: −1 / +1; 0 = shut): the platform side — an island is between the tracks
## (opposite the train's lane), a side platform is outside it
func door_side(S: Dictionary) -> int:
	if not S.doors: return 0
	var ln: float = S.leg.dep
	return int(-ln) if stations[S.station].layout == "island" else int(ln)

## seconds until a train next stands with its doors open at station i, leaving in direction `dir` (+1 east / −1 west,
## 0 = either) — 0 while one does
func next_at(i: int, t: float, dir := 0) -> float:
	var best := INF
	for tr in TRAINS:
		var tc := fposmod(t + tr * period / TRAINS, period)
		for L in legs:
			if L.kind != "dwell" or int(L.station) != i or (dir != 0 and int(L.dep) != dir): continue
			var t0 := float(L.t0)
			if tc >= t0 and tc <= t0 + DWELL - DOOR_CLOSE_BEFORE: return 0.0
			best = minf(best, fposmod(t0 - tc, period))
	return best

## the average wait (s) for a train in direction `dir` at station i over a whole period (1 s steps) — test S2b / report
func mean_wait(i: int, dir: int, trains := TRAINS) -> float:
	var sum := 0.0; var n := 0
	var t := 0.0
	while t < period:
		var best := INF
		for tr in trains:
			var tc := fposmod(t + tr * period / TRAINS, period)
			for L in legs:
				if L.kind != "dwell" or int(L.station) != i or int(L.dep) != dir: continue
				var t0 := float(L.t0)
				best = minf(best, 0.0 if (tc >= t0 and tc <= t0 + DWELL - DOOR_CLOSE_BEFORE) else fposmod(t0 - tc, period))
		if best < INF: sum += best; n += 1
		t += 1.0
	return sum / maxi(n, 1)

# ---------------------------------------------------------------- materials (CC0 scans, textures/subway/SOURCES.md)
## [metres per texture repeat, metallic]
const TEX := {"concrete": [2.0, 0.0], "lining": [2.5, 0.0], "floor": [1.6, 0.0], "tile": [0.6, 0.0], "terrazzo": [1.2, 0.0],
	"tactile": [0.6, 0.0], "ballast": [0.9, 0.0], "steel": [1.2, 0.8], "rail": [0.6, 0.85], "dark": [0.8, 0.6], "wood": [1.0, 0.0]}
static var _smats := {}
## the boxes carry real UVs (_uv_mesh: metres along each face, world-anchored) → ONE sample per map; `tri` = world-triplanar
## (the MultiMesh rails/ties: a unit box's own UVs) — 3 samples per map, kept to those few small pixels (VR cityperf 11-01:
## triplanar everywhere put the platform view at 2.0 ms GPU vs 0.87 before)
static func smat(kind: String, tri := false) -> Material:
	if not TEX.has(kind): return K.mat(kind)
	var key := kind + ("_tri" if tri else "")
	if _smats.has(key): return _smats[key]
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true
	var base := "res://textures/subway/" + kind
	m.albedo_texture = load(base + "_albedo.jpg")
	m.normal_enabled = true; m.normal_texture = load(base + "_normal.jpg")
	m.roughness_texture = load(base + "_rough.jpg"); m.roughness = 1.0; m.metallic = float(TEX[kind][1])
	m.uv1_scale = Vector3.ONE / float(TEX[kind][0])
	if tri: m.uv1_triplanar = true; m.uv1_world_triplanar = true; m.uv1_triplanar_sharpness = 8.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_smats[key] = m
	return m

## the windows: TEMPERED GLASS — clear, a faint green edge tint, a sharp reflection
static var _tglass: StandardMaterial3D
static func tempered_mat() -> StandardMaterial3D:
	if _tglass: return _tglass
	var m := StandardMaterial3D.new(); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.78, 0.9, 0.86, 0.07); m.roughness = 0.03; m.metallic = 0.0; m.metallic_specular = 0.75
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_tglass = m
	return m

func _mesh(parent: Node3D, list: Array, mat: String, vis: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.mesh = _uv_mesh(list, parent.position) if TEX.has(mat) else K.boxes_mesh(list); mi.material_override = smat(mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF          # (underground: no shadowed lights)
	mi.visibility_range_end = vis; mi.visibility_range_end_margin = vis * 0.08
	parent.add_child(mi); Solid.decor(mi)
	return mi

func _multimesh(it: Dictionary) -> void:
	var mmesh := MultiMesh.new(); mmesh.transform_format = MultiMesh.TRANSFORM_3D; mmesh.mesh = K.mesh("box")
	mmesh.instance_count = it.xfs.size()
	for k in it.xfs.size(): mmesh.set_instance_transform(k, it.xfs[k])
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mmesh; mi.position = it.c; mi.material_override = smat(it.mat, true)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = float(it.vis); mi.visibility_range_end_margin = float(it.vis) * 0.1
	add_child(mi); Solid.decor(mi)

## K.boxes_mesh + UVs + tangents: each face mapped in METRES along the box's own axes, anchored in the world (origin = the
## mesh node's position) — a wall reads continuous across its pieces and every texture keeps its real size
static func _uv_mesh(list: Array, origin: Vector3) -> ArrayMesh:
	var src: Array = (K.mesh("box") as BoxMesh).surface_get_arrays(0)
	var sv: PackedVector3Array = src[Mesh.ARRAY_VERTEX]; var sn: PackedVector3Array = src[Mesh.ARRAY_NORMAL]; var si: PackedInt32Array = src[Mesh.ARRAY_INDEX]
	var v := PackedVector3Array(); var n := PackedVector3Array(); var c := PackedColorArray(); var uv := PackedVector2Array()
	var tg := PackedFloat32Array(); var idx := PackedInt32Array()
	for it in list:
		var xf: Transform3D = it[0]; var col: Color = it[1]
		var base := v.size()
		var nb := xf.basis.inverse().transposed()
		var ax := xf.basis.x.normalized(); var ay := xf.basis.y.normalized(); var az := xf.basis.z.normalized()
		for i in sv.size():
			var p := xf * sv[i]; var nn := (nb * sn[i]).normalized(); var w := p + origin
			var T: Vector3; var B: Vector3
			if absf(sn[i].x) > 0.5: T = az; B = -ay
			elif absf(sn[i].y) > 0.5: T = ax; B = az
			else: T = ax; B = -ay
			v.append(p); n.append(nn); c.append(col); uv.append(Vector2(w.dot(T), w.dot(B)))
			tg.append_array([T.x, T.y, T.z, 1.0 if nn.cross(T).dot(B) >= 0.0 else -1.0])
		for i in si: idx.append(base + i)
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = n; arr[Mesh.ARRAY_COLOR] = c; arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TANGENT] = tg; arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

# ---------------------------------------------------------------- tunnel + track
func _cell_put(cells: Dictionary, mat: String, item: Array) -> void:
	var p: Vector3 = (item[0] as Transform3D).origin
	var cl := Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))
	# (undercull-1112) a piece reaching street level (a stair's lining, a kiosk) is batched apart from the ones wholly
	# below ground: the below-ground batches draw only from below (far_layer.gd VIS_UNDER), these from both sides
	var b: Basis = (item[0] as Transform3D).basis
	var top := p.y + 0.5 * (absf(b.x.y) + absf(b.y.y) + absf(b.z.y))
	var key := "%d_%d_%s%s" % [cl.x, cl.y, mat, "_st" if top >= FarLayer.GROUND_EPS else ""]
	if not cells.has(key): cells[key] = {"c": Vector3((cl.x + 0.5) * CELL, RAIL_Y, (cl.y + 0.5) * CELL), "list": [], "mat": mat}
	var it: Dictionary = cells[key]
	var xf: Transform3D = item[0]; xf.origin -= it.c
	it.list.append([xf, item[1]])

func _mm_put(mm: Dictionary, mat: String, xf: Transform3D, vis: float) -> void:
	var cl := Vector2i(int(floor(xf.origin.x / CELL)), int(floor(xf.origin.z / CELL)))
	var key := "%d_%d_%s" % [cl.x, cl.y, mat]
	if not mm.has(key): mm[key] = {"c": Vector3((cl.x + 0.5) * CELL, RAIL_Y, (cl.y + 0.5) * CELL), "xfs": [], "mat": mat, "vis": vis}
	var it: Dictionary = mm[key]
	xf.origin -= it.c
	it.xfs.append(xf)

## a box in track-local terms at arc s: centre (u, v, y above the rail top), size (along, across, up) — mesh + collider.
## mat "" = a collider only; solid false = a mesh only.
func _box(cells: Dictionary, s: float, u: float, v: float, y: float, size: Vector3, col: Color, mat := "concrete", solid := true) -> void:
	var a := at(s + u); var p: Vector3 = a[0]; var d: Vector3 = a[1]
	var nv := Vector3(-d.z, 0, d.x)
	_wbox(cells, p + nv * v + Vector3(0, y, 0), Basis(nv, Vector3.UP, -d), Vector3(size.y, size.z, size.x), col, mat, solid)

## a box in the world: centre, basis (unit axes), size along those axes
func _wbox(cells: Dictionary, c: Vector3, bas: Basis, size: Vector3, col: Color, mat := "concrete", solid := true) -> void:
	if mat != "": _cell_put(cells, mat, [Transform3D(bas * Basis.from_scale(size), c), col])
	if solid: K.body_box(body, c, size, bas)

const TUNNEL := Color(0.58, 0.56, 0.53)                  ## (subway-1105: decades of brake dust — NYC tunnels read dark, not fresh)
const BED := Color(0.7, 0.69, 0.67)
const WHITE := Color(1, 1, 1)
func _in_station(s: float) -> int:
	for i in stations.size():
		if absf(s - float(stations[i].s)) <= PLAT_L * 0.5 + 4.0: return i
	return -1

## the twin tunnel: a concrete invert, ballast under each track, cast-concrete walls + roof (the station builds its own
## walls/roof), a work light every 18 m. Walls follow the tracks out round the islands.
func _tunnel(cells: Dictionary) -> void:
	var s := 0.0; var n := 0
	var marks := []                                          # (piece breaks land exactly on the stations' ends)
	for st in stations: marks.append(float(st.s) - PLAT_L * 0.5 - 4.0); marks.append(float(st.s) + PLAT_L * 0.5 + 4.0)
	while s < length - 0.01:
		var L := minf(SEG, length - s)
		for m in marks: if m > s + 0.01 and m < s + L: L = m - s
		var mid := s + L * 0.5
		var si := _in_station(mid)
		var h := hs(mid); var w := h + WALL_V
		var ext := L + 0.25                                  # (a hair longer: no slits on the curves)
		_box(cells, mid, 0, 0, -0.65, Vector3(ext, 2 * w + 0.6, 0.3), BED, "lining", false)        # the invert (top −0.5)
		_box(cells, mid, 0, 0, -0.5, Vector3(ext, 2 * w + 0.6, 0.6), BED, "", true)                 # walkable: the ballast top (−0.2)
		for ln in [-1.0, 1.0]:
			_box(cells, mid, 0, ln * h, -0.35, Vector3(ext, 3.0, 0.3), Color(0.62, 0.6, 0.57) if si < 0 else Color(0.78, 0.76, 0.73), "ballast", false)
		if si < 0:
			for sg in [-1.0, 1.0]:
				_box(cells, mid, 0, sg * (w + 0.15), ROOF_H * 0.5, Vector3(ext, 0.3, ROOF_H + 0.4), TUNNEL, "lining")
				_box(cells, mid, 0, sg * (w - 0.006), 0.45, Vector3(ext, 0.012, 1.3), Color(0.3, 0.28, 0.25), "lining", false)   # (soot: the trains' dust, low on the walls)
			_box(cells, mid, 0, 0, ROOF_H + 0.15, Vector3(ext, 2 * w + 0.6, 0.3), TUNNEL, "lining")
			if n % 3 == 0:
				var sg2 := 1.0 if n % 6 == 0 else -1.0
				_box(cells, mid, 0, sg2 * (w - 0.04), 3.4, Vector3(0.5, 0.08, 0.12), Color(1.0, 0.92, 0.75), "neon", false)
			if n % 25 == 12:                                     # (subway-1105) a block SIGNAL on the right wall of each track
				for sg3 in [-1.0, 1.0]:
					var su: float = -sg3 * 0.5 * L
					_box(cells, mid, su, sg3 * (w - 0.16), 2.3, Vector3(0.28, 0.24, 0.62), Color(0.06, 0.06, 0.06), "lining", false)
					_box(cells, mid, su - sg3 * 0.0, sg3 * (w - 0.29), 2.45, Vector3(0.13, 0.02, 0.13), Color(0.9, 0.12, 0.08) if n % 50 == 12 else Color(0.15, 0.9, 0.35), "neon", false)
					_box(cells, mid, su, sg3 * (w - 0.29), 2.2, Vector3(0.13, 0.02, 0.13), Color(0.12, 0.1, 0.08), "lining", false)
				stats.signals = int(stats.get("signals", 0)) + 2
			if n % 30 == 27:                                     # a BLUE LIGHT (emergency phone + power-off box), ~180 m
				_box(cells, mid, 0, -(w - 0.1), 2.6, Vector3(0.22, 0.12, 0.22), Color(0.15, 0.3, 1.0), "neon", false)
				_box(cells, mid, 0, -(w - 0.12), 1.4, Vector3(0.45, 0.2, 0.7), Color(0.25, 0.3, 0.45), "lining", false)
				stats.blue_lights = int(stats.get("blue_lights", 0)) + 1
		s += L; n += 1
	# buffer stops at both ends (on both tracks)
	for e in [[1.0, 0.0], [-1.0, length]]:
		_box(cells, e[1] + e[0] * 0.3, 0, 0, ROOF_H * 0.5, Vector3(0.6, 2 * (TRACK_HS + WALL_V) + 0.6, ROOF_H + 0.4), TUNNEL, "lining")
		for ln in [-1.0, 1.0]:
			_box(cells, e[1] + e[0] * 2.0, 0, ln * TRACK_HS, 0.8, Vector3(0.6, 2.6, 0.5), Color(0.8, 0.15, 0.1), "steel")
	stats.tunnel_pieces = n

## rails (head + web, foot) and concrete ties on both tracks + the terminals' crossovers — MultiMesh per cell
const GAUGE_H := 0.7175                     ## rail centre ↔ track centre (1435 mm gauge)
func _track(mm: Dictionary) -> void:
	var paths := [[1.0, {}], [-1.0, {}]]
	for L in legs: if L.has("xo"): paths.append([0.0, L])
	for p in paths:
		var L: Dictionary = p[1]
		var s0 := 0.0; var s1 := length
		if not L.is_empty(): s0 = minf(L.xo[0], L.xo[1]); s1 = maxf(L.xo[0], L.xo[1])
		var lane := func(s: float) -> float: return float(p[0]) if L.is_empty() else _lane(s, L)
		var s := s0
		while s < s1 - 0.01:                                    # rails: 3 m pieces
			var e := minf(s + 3.0, s1)
			var a: Vector3 = track_pt(s, lane.call(s)); var b: Vector3 = track_pt(e, lane.call(e))
			var f := (b - a).normalized(); var x := Vector3.UP.cross(-f).normalized()
			var bas := Basis(x, Vector3.UP, -f)
			for side in [-1.0, 1.0]:
				var c: Vector3 = (a + b) * 0.5 + x * side * GAUGE_H
				_mm_put(mm, "rail", Transform3D(bas * Basis.from_scale(Vector3(0.07, 0.13, a.distance_to(b) + 0.02)), c + Vector3(0, -0.065, 0)), 120.0)
				_mm_put(mm, "rail", Transform3D(bas * Basis.from_scale(Vector3(0.15, 0.03, a.distance_to(b) + 0.02)), c + Vector3(0, -0.145, 0)), 120.0)
			s = e
		if not L.is_empty(): continue
		_third_rail(mm, float(p[0]))
		s = s0 + 0.3
		while s < s1:                                           # ties: every 0.75 m
			var a: Vector3 = track_pt(s - 0.1, p[0]); var b: Vector3 = track_pt(s + 0.1, p[0])
			var f := (b - a).normalized(); var x := Vector3.UP.cross(-f).normalized()
			_mm_put(mm, "concrete", Transform3D(Basis(x, Vector3.UP, -f) * Basis.from_scale(Vector3(2.5, 0.18, 0.24)), (a + b) * 0.5 + Vector3(0, -0.25, 0)), 90.0)
			s += 0.75

## (subway-1105) THE THIRD RAIL (NYC: 600 V DC, top-contact, a board over it) on the side AWAY from any platform: outside
## the tracks along the line + round an island, between them at a side-platform station — gapped at the crossovers.
## Insulator blocks every 3 m. Same MultiMesh materials as the rails + ties (no new draws).
func _third_rail(mm: Dictionary, lane: float) -> void:
	var xo := []
	for L in legs: if L.has("xo"): xo.append([minf(L.xo[0], L.xo[1]) - 6.0, maxf(L.xo[0], L.xo[1]) + 6.0])
	var s := 0.0; var n := 0
	while s < length - 0.01:
		var e := minf(s + 3.0, length); var m := (s + e) * 0.5
		var gap := false
		for r in xo: if m > r[0] and m < r[1]: gap = true
		if not gap:
			var si := _in_station(m)
			var out := lane if si < 0 or stations[si].layout == "island" else -lane
			var a: Vector3 = track_pt(s, lane); var b: Vector3 = track_pt(e, lane)
			var f := (b - a).normalized(); var x := Vector3.UP.cross(-f).normalized()
			var bas := Basis(x, Vector3.UP, -f); var ln := a.distance_to(b) + 0.02
			var c: Vector3 = (a + b) * 0.5 + x * out * (GAUGE_H + 0.66)
			_mm_put(mm, "rail", Transform3D(bas * Basis.from_scale(Vector3(0.08, 0.1, ln)), c + Vector3(0, 0.03, 0)), 120.0)
			_mm_put(mm, "concrete", Transform3D(bas * Basis.from_scale(Vector3(0.36, 0.03, ln)), c + x * out * 0.04 + Vector3(0, 0.2, 0)), 90.0)
			_mm_put(mm, "concrete", Transform3D(bas * Basis.from_scale(Vector3(0.14, 0.16, 0.14)), c + Vector3(0, -0.1, 0)), 90.0)
			n += 1
		s = e
	stats.third_rail_pieces = int(stats.get("third_rail_pieces", 0)) + n

# ---------------------------------------------------------------- stations
const STYLE := {
	"mta": {"wall": Color(0.9, 0.93, 0.95), "ftint": Color(0.66, 0.66, 0.65), "band": Color(0.55, 0.16, 0.12), "col": Color(0.32, 0.55, 0.38), "sign": Color(0.05, 0.05, 0.05), "floor": "floor", "column": "steel"},
	"rta": {"wall": Color(0.92, 0.88, 0.8), "band": Color(0.8, 0.62, 0.3), "col": Color(0.85, 0.85, 0.85), "sign": Color(0.1, 0.25, 0.45), "floor": "terrazzo", "column": "concrete"},
	"toei": {"wall": Color(0.96, 0.96, 0.96), "band": Color(0.75, 0.12, 0.45), "col": Color(0.9, 0.9, 0.9), "sign": Color(0.1, 0.1, 0.12), "floor": "terrazzo", "column": "concrete"},
	"cta": {"wall": Color(0.85, 0.88, 0.92), "ftint": Color(0.8, 0.8, 0.79), "band": Color(0.15, 0.45, 0.8), "col": Color(0.88, 0.88, 0.88), "sign": Color(0.08, 0.08, 0.1), "floor": "floor", "column": "concrete"},
}

## half the station's width: track centre → the outer walls' inner face
func _half_w(st: Dictionary) -> float:
	return ISLAND_W * 0.5 + EDGE_V + WALL_V if st.layout == "island" else TRACK_HS + EDGE_V + PLAT_W

## the second flight (passage → platform) + where it opens the station roof: an island's stair runs down its middle, a side
## platform's along its back wall (the lift's side), in the half of the platform nearer the street stair (`side`). Its HEAD
## faces the passage: the passage arrives along the platform's axis from beyond the head (out: the way from the head to
## the passage room B), so the passage never runs over the stair's shaft. The street stair's foot room A is projected
## onto that axis (u_A): far out → the stair descends inward from u_A − 3R; near the middle → it descends outward from
## u_A + 3R. Arrival spots + platform pads are on the OTHER half.
func _plan_stairs(i: int) -> void:
	var st: Dictionary = stations[i]
	var a := at(float(st.s)); var O: Vector3 = a[0]; var du: Vector3 = a[1]
	var hw := _half_w(st)
	var vc := 0.0 if st.layout == "island" else float(st.side) * (hw - OPEN_W * 0.5)
	var n2 := int(ceil((MEZZ_Y - (RAIL_Y + FLOOR_H)) / 0.175))
	var run2 := (n2 - 1) * TREAD
	var R := PASS_W * 0.5 + 0.2
	var u_a := 30.0
	if not st.stairs.is_empty():
		var sr: Dictionary = st.stairs[0]
		u_a = (sr.c + sr.d * (OPEN_L * 0.5 + R) - O).dot(du)
	var side := 1.0 if u_a >= 0.0 else -1.0
	var ua := absf(u_a)
	var uh: float; var out: float
	if ua - 3.0 * R - 0.5 >= 9.0:                                  # descend inward, the passage arriving from outward
		uh = minf(ua - 3.0 * R - 0.5, PLAT_L * 0.5 - 4.5); out = side
	else:                                                          # descend outward, the passage arriving from inward
		uh = clampf(ua + 3.0 * R + 0.5, 4.0, PLAT_L * 0.5 - 4.5 - run2); out = -side
	var u_head := side * uh
	var u_foot := u_head - out * run2                              # (down the stairs = −out)
	var lo := minf(u_head, u_foot); var hi := maxf(u_head, u_foot)
	st.plan = {"vc": vc, "out": out, "side": side, "u_head": u_head, "u_foot": u_foot, "n": n2,
		"hole": [lo - (0.3 if u_foot < u_head else 0.0), hi + (0.3 if u_foot > u_head else 0.0), vc - OPEN_W * 0.5, vc + OPEN_W * 0.5]}
	st.route = _route(i)

## the passage's rooms: A (past the street stair's foot), maybe a corner C, B (beyond the platform stair's head) — C on
## the platform's axis, reached from A straight on / square to the stair / square to the track, whichever is shortest
## with both legs ≥ a room apart (else A → B direct)
func _route(i: int) -> Array:
	var st: Dictionary = stations[i]
	if st.stairs.is_empty(): return []
	var P: Dictionary = st.plan
	var sr: Dictionary = st.stairs[0]; var d1: Vector3 = sr.d; var x1 := Vector3.UP.cross(d1).normalized()
	var a := at(float(st.s)); var O: Vector3 = a[0]; var du: Vector3 = a[1]; var nv := Vector3(-du.z, 0, du.x)
	var R := PASS_W * 0.5 + 0.2
	var A: Vector3 = sr.c + d1 * (OPEN_L * 0.5 + R); A.y = MEZZ_Y
	var outd: Vector3 = du * float(P.out)
	var B: Vector3 = O + du * float(P.u_head) + nv * float(P.vc) + outd * R; B.y = MEZZ_Y
	var route := [A, B]
	var best := INF
	for dd: Vector3 in [d1, x1, -x1, nv, -nv]:
		var den: float = dd.x * outd.z - dd.z * outd.x
		if absf(den) < 1e-3: continue
		var q := B - A
		var t: float = (q.x * outd.z - q.z * outd.x) / den; var w: float = (q.x * dd.z - q.z * dd.x) / den
		if t >= 2.0 * R and w >= 2.0 * R and t + w < best: best = t + w; route = [A, A + dd * t, B]
	return route

## a roof / slab piece over the u span [u0, u1] and v span [v0, v1] at y (centre, above rail), thickness th — with the
## stair hole [hu0, hu1, hv0, hv1] left open
func _slab(cells: Dictionary, s0: float, u0: float, u1: float, v0: float, v1: float, y: float, th: float, hole: Array, col: Color, mat: String, solid := true) -> void:
	if u1 <= hole[0] or u0 >= hole[1]:
		_box(cells, s0, (u0 + u1) * 0.5, (v0 + v1) * 0.5, y, Vector3(u1 - u0, v1 - v0, th), col, mat, solid); return
	for span in [[u0, maxf(u0, hole[0])], [minf(u1, hole[1]), u1]]:
		if span[1] - span[0] > 0.01: _box(cells, s0, (span[0] + span[1]) * 0.5, (v0 + v1) * 0.5, y, Vector3(span[1] - span[0], v1 - v0, th), col, mat, solid)
	var a0 := maxf(u0, hole[0]); var a1 := minf(u1, hole[1])
	for vs in [[v0, hole[2]], [hole[3], v1]]:
		if vs[1] - vs[0] > 0.01: _box(cells, s0, (a0 + a1) * 0.5, (vs[0] + vs[1]) * 0.5, y, Vector3(a1 - a0, vs[1] - vs[0], th), col, mat, solid)

func _station(i: int, cells: Dictionary) -> void:
	var st: Dictionary = stations[i]
	var S: Dictionary = STYLE.get(st.style, STYLE.mta)
	var s0: float = st.s; var isl: bool = st.layout == "island"
	var half := PLAT_L * 0.5; var ue := half + 4.0
	var hw := _half_w(st)
	var hole: Array = st.plan.hole
	var py := FLOOR_H
	var plats := [[-ISLAND_W * 0.5, ISLAND_W * 0.5]] if isl else [[-hw, -(TRACK_HS + EDGE_V)], [TRACK_HS + EDGE_V, hw]]
	var edges := [[-ISLAND_W * 0.5, 1.0], [ISLAND_W * 0.5, -1.0]] if isl else [[-(TRACK_HS + EDGE_V), -1.0], [TRACK_HS + EDGE_V, 1.0]]   # [v, inward]
	var bay := 4.5
	var u := -ue
	while u < ue - 0.01:
		var L := minf(bay, ue - u); var m := u + L * 0.5; var ext := L + 0.02
		for p in plats:                                           # the platform slab (its face toward the track = concrete)
			_box(cells, s0, m, (p[0] + p[1]) * 0.5, (py - 0.8) * 0.5, Vector3(ext, p[1] - p[0], py + 0.8), S.get("ftint", WHITE), S.floor)
		for e in edges:                                           # the yellow tactile warning strip along each edge (60 cm)
			_box(cells, s0, m, e[0] + e[1] * 0.31, py + 0.004, Vector3(ext, 0.6, 0.012), WHITE, "tactile", false)
			_box(cells, s0, m, e[0] + e[1] * 0.005, py - 0.15, Vector3(ext, 0.03, 0.3), Color(0.9, 0.9, 0.88), "concrete", false)   # the edge coping
		for sg in [-1.0, 1.0]:                                    # the outer walls: tiled above the platform
			_box(cells, s0, m, sg * (hw + 0.15), ROOF_H * 0.5 - 0.4, Vector3(ext, 0.3, ROOF_H + 0.8), S.wall, "tile")
			_box(cells, s0, m, sg * (hw - 0.012), py + 2.75, Vector3(ext, 0.03, 0.32), S.band, "tile", false)
			_box(cells, s0, m, sg * (hw - 0.012), py + 0.18, Vector3(ext, 0.03, 0.36), S.band * 0.6, "tile", false)  # (the base course)
		_slab(cells, s0, u, u + L, -hw - 0.3, hw + 0.3, ROOF_H + 0.15, 0.3, hole, Color(0.82, 0.81, 0.79), "concrete")
		u += L
	# concrete BEAMS across the roof every bay (split round the stair hole), COLUMNS by the system's style
	var k := 0
	u = -ue + bay
	while u < ue - 0.5:
		var in_hole: bool = u > hole[0] - 0.3 and u < hole[1] + 0.3
		if in_hole:
			for vs in [[-hw, hole[2]], [hole[3], hw]]:
				if vs[1] - vs[0] > 0.05: _box(cells, s0, u, (vs[0] + vs[1]) * 0.5, ROOF_H - 0.25, Vector3(0.45, vs[1] - vs[0], 0.5), Color(0.8, 0.79, 0.77), "concrete")
		else:
			_box(cells, s0, u, 0, ROOF_H - 0.25, Vector3(0.45, 2 * hw, 0.5), Color(0.8, 0.79, 0.77), "concrete")
		var cvs := []
		if not st.has("plates"): st.plates = []
		match st.style:
			"mta": cvs = [-2.4, 2.4]                                # NYC: painted steel H-columns every 15 ft
			"cta": if k % 2 == 1: cvs = [0.0]
			"toei": if k % 2 == 1: cvs = [-2.0, 2.0]
			"rta": if k % 2 == 1: cvs = [-(hw - 1.4), hw - 1.4]
		for cv in cvs:
			if u > hole[0] - 2.0 and u < hole[1] + 2.0 and absf(cv - float(st.plan.vc)) < 2.6: continue
			var hgt := ROOF_H - 0.5 - py
			if S.column == "steel":
				_box(cells, s0, u, cv, py + hgt * 0.5, Vector3(0.3, 0.3, hgt), S.col, "", true)
				for fl in [-0.135, 0.135]: _box(cells, s0, u + fl, cv, py + hgt * 0.5, Vector3(0.03, 0.3, hgt), S.col, "steel", false)
				_box(cells, s0, u, cv, py + hgt * 0.5, Vector3(0.27, 0.025, hgt), S.col, "steel", false)
				if k % 2 == 0: st.plates.append([u, cv, 0.15])          # (every other column: a black name plate)
			else:
				_box(cells, s0, u, cv, py + hgt * 0.5, Vector3(0.6, 0.6, hgt), S.col, "concrete")
				if k % 4 == 1: st.plates.append([u, cv, 0.3])
		u += bay; k += 1
	# end walls (the tracks run on through): over the platforms
	for e in [-1.0, 1.0]:
		for p in plats:
			_box(cells, s0, e * (ue + 0.2), (p[0] + p[1]) * 0.5, ROOF_H * 0.5, Vector3(0.4, p[1] - p[0] + 0.02, ROOF_H + 0.4), S.wall, "tile")
		if not isl:                                               # a side station is wider than the tunnel: close the gap
			for sg in [-1.0, 1.0]:
				_box(cells, s0, e * (ue + 0.2), sg * (hw + TRACK_HS + WALL_V) * 0.5, ROOF_H * 0.5, Vector3(0.4, hw - TRACK_HS - WALL_V + 0.3, ROOF_H + 0.4), S.wall, "tile")
	# (subway-1105) MOSAIC NAME TABLETS in the trim band, black NAME SIGNS + COLUMN PLATES, hanging DIRECTION + EXIT
	# signs — one atlas texture (tools/city2/subway_signs.py), one mesh per station (they were Label3D: a draw each);
	# benches, grime (leaks, gum, brake dust), the platform's furniture
	_dress(i, cells, hw, plats, edges, isl, py, ue)
	# fluorescent fixtures in each bay over the platforms + the real lights
	var rows := [-1.9, 1.9] if isl else [-(TRACK_HS + EDGE_V + 1.6), TRACK_HS + EDGE_V + 1.6]
	u = -ue + bay * 0.5
	while u < ue:
		for rv in rows:
			if u > hole[0] - 1.0 and u < hole[1] + 1.0 and absf(rv - float(st.plan.vc)) < 2.0: continue
			_box(cells, s0, u, rv, ROOF_H - 0.62, Vector3(2.4, 0.16, 0.05), Color(1.0, 0.98, 0.94), "neon", false)
			_box(cells, s0, u, rv, ROOF_H - 0.57, Vector3(2.5, 0.26, 0.06), Color(0.85, 0.85, 0.85), "steel", false)
		u += bay
	var bd := _label("", 40, Color(1.0, 0.75, 0.2)); var a2 := at(s0 - 10.0 * float(st.plan.side)); var nv2 := Vector3(-a2[1].z, 0, a2[1].x)
	bd.position = a2[0] + nv2 * (0.0 if isl else float(st.side) * (TRACK_HS + EDGE_V + 2.5)) + Vector3(0, py + 3.0, 0); bd.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	add_child(bd); _boards.append(bd)
	if DisplayServer.get_name() != "headless":
		var lv := [0.0] if isl else [-(TRACK_HS + EDGE_V + 2.0), TRACK_HS + EDGE_V + 2.0]
		for v in lv:
			for lu in [-39.0, -13.0, 13.0, 39.0]:
				var l := OmniLight3D.new(); var a3 := at(s0 + lu); var nv3 := Vector3(-a3[1].z, 0, a3[1].x)
				l.position = a3[0] + nv3 * v + Vector3(0, ROOF_H - 0.9, 0)
				l.omni_range = 20.0; l.light_energy = 1.1; l.light_color = Color(1.0, 0.98, 0.95); l.shadow_enabled = false   # (~4000 K LED, NYC 2025)
				l.omni_attenuation = 0.8
				l.distance_fade_enabled = true; l.distance_fade_begin = 90.0; l.distance_fade_length = 30.0
				add_child(l)
	_flight2(i, cells)
	_kiosk(i, cells)

# ---------------------------------------------------------------- the look pass (subway-1105, W10)
## Zeke 11-04 (headset): "the subway/station must be REALISTIC". research/nyc_subway_realism_2026-11-05.md: mosaic name
## tablets in the trim band (Heins & LaFarge / IND), black signs with white Helvetica + a white rule + round line bullets
## (the 1970 MTA Graphic Standards), name plates on every other steel column, wooden slat benches, waist-high stainless
## 3-arm turnstiles + OMNY readers at fare control on the mezzanine level, a covered THIRD RAIL on the side away from the
## platform, signals + blue emergency lights in the tunnel, grime: water leaks down the walls, gum + dirt on the platform,
## black brake dust between the rails. Every sign is ONE atlas (tools/city2/subway_signs.py) → one mesh per station;
## the grime ONE alpha sheet (textures/subway/grime.png, from ambientCG CC0 Leaking003 + ChewingGum001) → one mesh.
const LEAK := [0.0, 0.0, 0.5, 1.0]
const GUM := [0.5, 0.0, 0.5, 1.0]
const DUST := [0.02, 0.0, 0.46, 0.22]
static var _atlas := {}
static var _sign_m: StandardMaterial3D
static var _grime_m: StandardMaterial3D
static func atlas_rect(city: String, key: String) -> Array:
	if _atlas.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/subway/signs_atlas.json"))
		_atlas = d.stations if typeof(d) == TYPE_DICTIONARY else {"_": {}}
	return _atlas.get(city, {}).get(key, [0.9, 0.0, 0.01, 0.01])

static func sign_mat() -> StandardMaterial3D:
	if _sign_m: return _sign_m
	var m := StandardMaterial3D.new(); m.albedo_texture = load("res://textures/subway/signs_atlas.png")
	m.vertex_color_use_as_albedo = true; m.roughness = 0.32; m.metallic_specular = 0.6        # (glazed tile / enamel)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_sign_m = m
	return m

static func grime_mat() -> StandardMaterial3D:
	if _grime_m: return _grime_m
	var m := StandardMaterial3D.new(); m.albedo_texture = load("res://textures/subway/grime.png")
	m.vertex_color_use_as_albedo = true; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED; m.shadow_to_opacity = false
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_grime_m = m
	return m

## a textured quad: centre c (world), facing n, w × h, the image's top along `upv`, atlas rect r [u, v, w, h]
static func _q(list: Array, c: Vector3, n: Vector3, w: float, h: float, r: Array, col := Color.WHITE, upv := Vector3.UP) -> void:
	list.append([c, upv.cross(n).normalized() * (w * 0.5), upv * (h * 0.5), n, r, col])

static func _quad_mesh(list: Array, origin: Vector3) -> ArrayMesh:
	var v := PackedVector3Array(); var nn := PackedVector3Array(); var uv := PackedVector2Array(); var c := PackedColorArray()
	var idx := PackedInt32Array()
	for q in list:
		var b := v.size(); var o: Vector3 = q[0] - origin; var rt: Vector3 = q[1]; var up: Vector3 = q[2]; var r: Array = q[4]
		v.append_array([o - rt - up, o + rt - up, o + rt + up, o - rt + up])
		uv.append_array([Vector2(r[0], r[1] + r[3]), Vector2(r[0] + r[2], r[1] + r[3]), Vector2(r[0] + r[2], r[1]), Vector2(r[0], r[1])])
		for k in 4: nn.append(q[3]); c.append(q[5])
		idx.append_array([b, b + 2, b + 1, b, b + 3, b + 2])
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = nn; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_COLOR] = c; arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _quad_node(list: Array, origin: Vector3, mat: Material, nm: String) -> void:
	if list.is_empty() or DisplayServer.get_name() == "headless": return
	var mi := MeshInstance3D.new(); mi.name = nm; mi.position = origin; mi.mesh = _quad_mesh(list, origin); mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = VIS; mi.visibility_range_end_margin = VIS * 0.08
	add_child(mi); Solid.decor(mi)

## track-local → world at the station: (u along, v across, y above the rail top)
func _tl(s0: float, u: float, v: float, y: float) -> Vector3:
	var a := at(s0 + u); var nv := Vector3(-a[1].z, 0, a[1].x)
	return a[0] + nv * v + Vector3(0, y, 0)

## a sign hung from the ceiling on two rods: a dark box + the atlas face(s) on either side (front: n, back: −n)
func _hang(cells: Dictionary, signs: Array, c: Vector3, n: Vector3, w: float, h: float, front: Array, back: Array, top_y: float) -> void:
	var x := Vector3.UP.cross(n).normalized(); var bas := Basis(x, Vector3.UP, n)
	_wbox(cells, c, bas, Vector3(w + 0.06, h + 0.06, 0.07), Color(0.06, 0.06, 0.06), "dark", false)
	for sg in [-1.0, 1.0]:
		var rp: Vector3 = c + x * sg * (w * 0.38); var rl := top_y - (c.y + h * 0.5)
		if rl > 0.05: _wbox(cells, rp + Vector3(0, h * 0.5 + rl * 0.5, 0), bas, Vector3(0.025, rl, 0.025), Color(0.2, 0.2, 0.2), "dark", false)
	_q(signs, c + n * 0.037, n, w, h, front)
	if not back.is_empty(): _q(signs, c - n * 0.037, -n, w, h, back)

func _dress(i: int, cells: Dictionary, hw: float, plats: Array, edges: Array, isl: bool, py: float, ue: float) -> void:
	var st: Dictionary = stations[i]; var s0: float = st.s; var city: String = st.city
	var a0 := at(s0); var O: Vector3 = a0[0]; var du: Vector3 = a0[1]
	var hole: Array = st.plan.hole
	var rnd := RandomNumberGenerator.new(); rnd.seed = hash(city)
	var signs := []; var grime := []
	var nst := {"tablets": 0, "name_signs": 0, "plates": 0, "hanging": 0, "benches": 0, "grime": 0}
	# the MOSAIC TABLETS in the band + the black NAME SIGNS between them, on both outer walls facing the platforms
	for sg in [-1.0, 1.0]:
		for kk in [-2, -1, 0, 1, 2]:
			var u: float = kk * 22.0
			var a := at(s0 + u); var nv := Vector3(-a[1].z, 0, a[1].x)
			_q(signs, a[0] + nv * sg * (hw - 0.036) + Vector3(0, py + 2.75, 0), -nv * sg, 2.6, 0.65, atlas_rect(city, "tablet")); nst.tablets += 1
			if kk < 2:
				var b := at(s0 + u + 11.0); var nb := Vector3(-b[1].z, 0, b[1].x)
				_box(cells, s0, u + 11.0, sg * (hw - 0.02), py + 2.0, Vector3(3.3, 0.04, 0.44), Color(0.06, 0.06, 0.06), "dark", false)
				_q(signs, b[0] + nb * sg * (hw - 0.042) + Vector3(0, py + 2.0, 0), -nb * sg, 3.2, 0.4, atlas_rect(city, "name")); nst.name_signs += 1
	# NAME PLATES on the columns (both faces, toward the tracks)
	for pl in st.get("plates", []):
		var a := at(s0 + float(pl[0])); var nv := Vector3(-a[1].z, 0, a[1].x)
		for sg in [-1.0, 1.0]:
			var c: Vector3 = a[0] + nv * (float(pl[1]) + sg * (float(pl[2]) + 0.012)) + Vector3(0, py + 1.85, 0)
			_wbox(cells, c, Basis(Vector3.UP.cross(nv * sg).normalized(), Vector3.UP, nv * sg), Vector3(0.6, 0.17, 0.02), Color(0.05, 0.05, 0.05), "dark", false)
			_q(signs, c + nv * sg * 0.012, nv * sg, 0.56, 0.14, atlas_rect(city, "plate")); nst.plates += 1
	# HANGING DIRECTION SIGNS (looking east you read where the eastbound goes) + EXIT over the platform stair's approach
	var hv := [0.0] if isl else [-(TRACK_HS + EDGE_V + 2.6), TRACK_HS + EDGE_V + 2.6]
	for v in hv:
		for u0 in [-18.0, 18.0, -40.0, 40.0]:
			var u: float = u0
			if absf(v - float(st.plan.vc)) < 2.0 and u > hole[0] - 3.0 and u < hole[1] + 3.0: continue
			var a := at(s0 + u); var nv := Vector3(-a[1].z, 0, a[1].x)
			_hang(cells, signs, a[0] + nv * v + Vector3(0, py + 2.55, 0), -a[1], 2.4, 0.3, atlas_rect(city, "dir_e"), atlas_rect(city, "dir_w"), ROOF_H - 0.5)
			nst.hanging += 1
	var g := signf(float(st.plan.u_head) - float(st.plan.u_foot))
	var ue_x: float = float(st.plan.u_foot) - g * 3.0
	var ax := at(s0 + ue_x); var nvx := Vector3(-ax[1].z, 0, ax[1].x)
	_hang(cells, signs, ax[0] + nvx * float(st.plan.vc) + Vector3(0, py + 2.55, 0), -ax[1] * g, 1.6, 0.4, atlas_rect(city, "exit"), [], ROOF_H - 0.5)
	nst.hanging += 1
	# BENCHES: wooden slats on dark steel ends, between the columns, facing a track (never on the arrival spots' line)
	var bv := []
	if isl: bv = [[-float(st.side) * 1.55, -float(st.side)]]
	else: bv = [[-(hw - 0.45), 1.0], [hw - 0.45, -1.0]]
	for b in bv:
		for kb in [3, 7, 11, 15, 19, 23]:
			var u: float = -ue + 4.5 * (kb + 0.5)
			if u > hole[0] - 3.0 and u < hole[1] + 3.0 and absf(float(b[0]) - float(st.plan.vc)) < 2.6: continue
			var a := at(s0 + u); var nv := Vector3(-a[1].z, 0, a[1].x)
			_bench(cells, a[0] + nv * float(b[0]) + Vector3(0, py, 0), nv * float(b[1]))
			nst.benches += 1; st.get_or_add("bench_at", []).append(a[0] + nv * float(b[0]) + Vector3(0, py, 0))
	# GRIME: leaks down the walls from the ceiling, gum + dirt on the platform, brake dust between the rails
	for sg in [-1.0, 1.0]:
		var u := -ue + 1.5
		while u < ue - 1.5:
			var w := rnd.randf_range(1.0, 2.6); var hgt := rnd.randf_range(1.0, 2.2)
			var a := at(s0 + u); var nv := Vector3(-a[1].z, 0, a[1].x)
			_q(grime, a[0] + nv * sg * (hw - 0.045) + Vector3(0, ROOF_H - 0.02 - hgt * 0.5, 0), -nv * sg, w, hgt,
				[rnd.randf_range(0.0, 0.3), 0.0, 0.2, 1.0], Color(1, 1, 1, rnd.randf_range(0.45, 0.9)))
			nst.grime += 1
			u += rnd.randf_range(2.5, 7.0)
	for p in plats:
		for k in 26:
			var u := rnd.randf_range(-ue + 2.0, ue - 2.0); var v := rnd.randf_range(float(p[0]) + 0.8, float(p[1]) - 0.8)
			var a := at(s0 + u); var nv := Vector3(-a[1].z, 0, a[1].x); var sz := rnd.randf_range(0.8, 1.6)
			_q(grime, a[0] + nv * v + Vector3(0, py + 0.003, 0), Vector3.UP, sz, sz, [0.5 + rnd.randf_range(0.0, 0.3), rnd.randf_range(0.0, 0.7), 0.15, 0.3],
				Color(1, 1, 1, 0.75), a[1].rotated(Vector3.UP, rnd.randf() * TAU))
			nst.grime += 1
	for e in edges:                                                   # (worn + dirty where people wait, inside the strip)
		var u := -ue + 2.0
		while u < ue - 2.0:
			var a := at(s0 + u + 2.0); var nv := Vector3(-a[1].z, 0, a[1].x)
			_q(grime, a[0] + nv * (float(e[0]) + float(e[1]) * 0.95) + Vector3(0, py + 0.002, 0), Vector3.UP, 0.7, 4.2, DUST, Color(1, 1, 1, 0.3), a[1])
			u += 4.0; nst.grime += 1
	for ln in [-1.0, 1.0]:
		var u := -ue
		while u < ue:
			var a := at(s0 + u + 3.0); var nv := Vector3(-a[1].z, 0, a[1].x)
			_q(grime, a[0] + nv * (ln * hs(s0 + u + 3.0)) + Vector3(0, -0.195, 0), Vector3.UP, 1.3, 6.1, DUST, Color(1, 1, 1, 0.85), a[1])
			u += 6.0; nst.grime += 1
	if DisplayServer.get_name() != "headless":                       # (the server never loads the textures)
		_quad_node(signs, O, sign_mat(), "Signs_" + city)
		_quad_node(grime, O, grime_mat(), "Grime_" + city)
	for k in nst: stats["%s_%s" % [k, city]] = nst[k]

## (subway-1105) PREWARM: one 1 cm piece of every material the line draws, built by the SAME mesh builders (same vertex
## formats), drawn 0.6 m ahead of the camera for 1.5 s at boot (behind the loading cover) — the station's pipelines exist
## before anyone walks in. Bootprobe (CLEAN_CACHE, tour_subway): the look pass's signs/grime/wood were 4 compiles + a
## 622 ms first-arrival frame without it.
var _prewarm: Node3D
var _pw_t := 0.0
var prewarm_done := false
func _prewarm_build() -> void:
	# (prewarmfix-1125) hidden until a camera exists (it was built at the world origin), then ~1 px on the first-person layer
	_prewarm = Node3D.new(); _prewarm.name = "SubwayPrewarm"; _prewarm.top_level = true; _prewarm.visible = false; add_child(_prewarm)
	var tiny := [[Transform3D(Basis.from_scale(Vector3.ONE * 0.01), Vector3.ZERO), WHITE]]
	for kind in TEX:
		var mi := MeshInstance3D.new(); mi.mesh = _uv_mesh(tiny, Vector3.ZERO); mi.material_override = smat(kind); _prewarm.add_child(mi)
	for kind in ["rail", "concrete"]:
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = K.mesh("box"); mm.instance_count = 1
		mm.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ONE * 0.01), Vector3.ZERO))
		var mmi := MultiMeshInstance3D.new(); mmi.multimesh = mm; mmi.material_override = smat(kind, true); _prewarm.add_child(mmi)
	for kind in ["car", "neon"]:
		var mk := MeshInstance3D.new(); mk.mesh = K.boxes_mesh(tiny); mk.material_override = K.mat(kind); _prewarm.add_child(mk)
	var q := []; _q(q, Vector3.ZERO, Vector3.BACK, 0.01, 0.01, [0.0, 0.0, 0.01, 0.01])
	for m in [sign_mat(), grime_mat()]:
		var mq := MeshInstance3D.new(); mq.mesh = _quad_mesh(q, Vector3.ZERO); mq.material_override = m; _prewarm.add_child(mq)
	for c in _prewarm.get_children(): (c as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _prewarm_tick(dt: float) -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null: return
	_prewarm.global_transform = FxWarm.warm_xform(cam, FxWarm.TINY)
	if not _prewarm.visible: FxWarm.pin(_prewarm, FxWarm.warm_layer(cam)); _prewarm.visible = true
	_pw_t += dt
	if _pw_t > 1.5: _prewarm.queue_free(); _prewarm = null; prewarm_done = true

## a wooden slat bench (NYC: oak slats on cast ends), its seat at 0.45 m, facing n — one collider
func _bench(cells: Dictionary, base: Vector3, n: Vector3) -> void:
	var x := Vector3.UP.cross(n).normalized(); var bas := Basis(x, Vector3.UP, n)
	var L := 2.2
	for k in 3: _wbox(cells, base + n * (0.13 - k * 0.12) + Vector3(0, 0.45, 0), bas, Vector3(L, 0.035, 0.1), Color(0.95, 0.9, 0.85), "wood", false)
	for k in 2:
		var bb := Basis(x, Vector3.UP, n).rotated(x, -0.18)
		_wbox(cells, base - n * 0.2 + Vector3(0, 0.62 + k * 0.16, 0), bb, Vector3(L, 0.1, 0.03), Color(0.95, 0.9, 0.85), "wood", false)
	for sg in [-1.0, 1.0]:
		_wbox(cells, base + x * sg * (L * 0.5 - 0.15) + Vector3(0, 0.38, 0) - n * 0.03, bas, Vector3(0.06, 0.76, 0.42), Color(0.12, 0.12, 0.12), "dark", false)
	_wbox(cells, base + Vector3(0, 0.42, 0) - n * 0.03, bas, Vector3(L, 0.84, 0.44), WHITE, "", true)

## FARE CONTROL across the passage near the platform stair: stainless cabinets, 3-arm turnstiles (the arm turns: no
## collider) + OMNY readers, the wide AutoGate aisle in the middle — the walk route goes through it
func _fare(cells: Dictionary, st: Dictionary) -> void:
	var route: Array = st.route
	if route.size() < 2: return
	var R := PASS_W * 0.5 + 0.2
	for k in range(route.size() - 2, -1, -1):
		var p: Vector3 = route[k]; var q: Vector3 = route[k + 1]
		var f := (q - p).normalized(); var L := p.distance_to(q) - 2.0 * R
		if L < 2.0: continue
		var c := (p + q) * 0.5; var x := Vector3.UP.cross(f).normalized(); var bas := Basis(x, Vector3.UP, f)
		for cab in [[-1.39, 0.22], [-0.6, 0.25], [0.6, 0.25], [1.39, 0.22]]:
			var cc: Vector3 = c + x * float(cab[0]) + Vector3(0, 0.49, 0)
			_wbox(cells, cc, bas, Vector3(float(cab[1]), 0.98, 1.1), Color(0.74, 0.75, 0.77), "car")   # (satin stainless: a textured metal reads BLACK underground — no sky to reflect)
			_wbox(cells, cc + Vector3(0, 0.5, 0) - f * 0.3, bas, Vector3(0.12, 0.03, 0.16), Color(0.05, 0.05, 0.06), "dark", false)
			_wbox(cells, cc + Vector3(0, 0.52, 0) - f * 0.3, bas, Vector3(0.08, 0.005, 0.1), Color(0.25, 0.55, 0.9), "neon", false)
		for av in [-1.0, 1.0]:                                        # the turnstile arms (3-arm, one across the aisle)
			var hub: Vector3 = c + x * av * 0.75 + Vector3(0, 0.88, 0)
			_wbox(cells, hub + x * av * 0.25, bas, Vector3(0.5, 0.04, 0.04), Color(0.8, 0.8, 0.82), "car", false)
			_wbox(cells, hub, bas, Vector3(0.09, 0.09, 0.09), Color(0.7, 0.7, 0.72), "car", false)
		var signs := []                                               # over the line: "↓ To Trains" in, "↑ Exit Street" out
		_hang(cells, signs, c - f * 0.9 + Vector3(0, 2.2, 0), -f, 1.4, 0.35, atlas_rect(st.city, "trains"), atlas_rect(st.city, "exit"), PASS_H + c.y)
		if DisplayServer.get_name() != "headless": _quad_node(signs, c, sign_mat(), "FareSigns_" + str(st.city))
		stats["fare_" + str(st.city)] = 4; st.fare_at = [c, x, f]
		return

## stairs: steps (solid-looking, visual), ONE ramp collider through their nosings, side walls. Frame: head at h (world, on
## the upper floor's edge), descending along f; `n` risers from y_top to y_bot; across = f × up.
func _stair(cells: Dictionary, h: Vector3, f: Vector3, y_top: float, y_bot: float, n: int, mat: String, wall_col: Color, walls_to: float) -> Vector3:
	var x := Vector3.UP.cross(f).normalized()                   # (across)
	var bas := Basis(x, Vector3.UP, f)
	var r := (y_top - y_bot) / n
	for k in range(1, n):                                         # tread k: top y_top − k r, from (k−1)T to kT along f
		var top := y_top - k * r
		var c := h + f * ((k - 0.5) * TREAD); c.y = (top + y_bot - 0.2) * 0.5
		_wbox(cells, c, bas, Vector3(STAIR_CLEAR + 0.02, top - (y_bot - 0.2), TREAD + 0.01), Color(0.86, 0.85, 0.83), mat, false)
		var nc := h + f * ((k - 1) * TREAD + 0.03); nc.y = top + 0.003   # (a dark anti-slip nosing)
		_wbox(cells, nc, bas, Vector3(STAIR_CLEAR, 0.008, 0.05), Color(0.25, 0.25, 0.25), "dark", false)
	var run := (n - 1) * TREAD
	var foot := h + f * run; foot.y = y_bot
	# the ramp: its top plane from the head edge (y_top) to the foot (y_bot) — ≤ 33°, walkable (45° limit)
	var top_h := Vector3(h.x, y_top, h.z)
	var d := foot - top_h; var dl := d.length(); var fd := d / dl
	var nrm := fd.cross(x).normalized()
	if nrm.y < 0.0: nrm = -nrm
	K.body_box(body, (top_h + foot) * 0.5 - nrm * 0.15, Vector3(STAIR_CLEAR, 0.3, dl), Basis(x, nrm, fd))
	# side walls (tiled), from below the steps up to `walls_to` (world y), stepped down with the stair
	for sg in [-1.0, 1.0]:
		for k in range(0, n, 3):
			var u0 := maxf(0.0, (k - 1) * TREAD); var u1 := minf(run + 0.3, (k + 2) * TREAD)
			var topw: float = (y_top - k * r + 1.05) if walls_to < y_top else walls_to     # (a parapet over the steps, or full height)
			var cc: Vector3 = h + f * ((u0 + u1) * 0.5) + x * sg * (STAIR_CLEAR * 0.5 + 0.15); cc.y = (topw + y_bot - 0.2) * 0.5
			_wbox(cells, cc, bas, Vector3(0.3, topw - (y_bot - 0.2), u1 - u0 + 0.01), wall_col, "tile")
		# the handrail: a steel bar 0.9 m above the nosings
		var hc: Vector3 = (top_h + foot) * 0.5 + x * sg * (STAIR_CLEAR * 0.5 - 0.05) + Vector3(0, 0.9, 0)
		_wbox(cells, hc, Basis(x, nrm, fd), Vector3(0.05, 0.05, dl), Color(0.75, 0.75, 0.75), "steel", false)
	return foot

## the platform stair up to the passage (through the station roof) + its enclosure up to the passage ceiling
func _flight2(i: int, cells: Dictionary) -> void:
	var st: Dictionary = stations[i]; var P: Dictionary = st.plan
	var a := at(float(st.s)); var O: Vector3 = a[0]; var du: Vector3 = a[1]; var nv := Vector3(-du.z, 0, du.x)
	var S: Dictionary = STYLE.get(st.style, STYLE.mta)
	var f: Vector3 = -du * float(P.out)                          # down the stairs = toward the platform's middle
	var h: Vector3 = O + du * float(P.u_head) + nv * float(P.vc); h.y = MEZZ_Y
	var py := RAIL_Y + FLOOR_H
	# side walls: on the platform as a parapet 1.05 m above the steps, inside the roof hole up to the passage ceiling
	_stair(cells, h, f, MEZZ_Y, py, int(P.n), S.floor, S.wall, -10.0)
	var x := Vector3.UP.cross(f).normalized(); var bas := Basis(x, Vector3.UP, f)
	var hole: Array = P.hole
	var hl: float = hole[1] - hole[0]
	var hc: Vector3 = O + du * ((hole[0] + hole[1]) * 0.5) + nv * float(P.vc)
	var roof_bot := RAIL_Y + ROOF_H
	for sg in [-1.0, 1.0]:                                        # the shaft's sides (roof underside → passage ceiling)
		var c: Vector3 = hc + x * sg * (STAIR_CLEAR * 0.5 + 0.15); c.y = (roof_bot + MEZZ_Y + PASS_H) * 0.5
		_wbox(cells, c, bas, Vector3(0.3, MEZZ_Y + PASS_H - roof_bot, hl), S.wall, "tile")
	var fe: Vector3 = O + du * (hole[0] if float(P.u_foot) < float(P.u_head) else hole[1]) + nv * float(P.vc); fe.y = (roof_bot + MEZZ_Y + PASS_H) * 0.5
	_wbox(cells, fe - f * -0.15, bas, Vector3(OPEN_W, MEZZ_Y + PASS_H - roof_bot, 0.3), S.wall, "tile")   # (its far end)
	var cc := hc; cc.y = MEZZ_Y + PASS_H + 0.1
	_wbox(cells, cc, bas, Vector3(OPEN_W, 0.2, hl), Color(0.82, 0.81, 0.79), "concrete")
	_wbox(cells, cc - Vector3(0, 0.12, 0), bas, Vector3(0.2, 0.04, hl * 0.8), Color(1.0, 0.98, 0.94), "neon", false)

## the street LIFT kiosk: four posts, a roof, two glass sides, the system's sign (+ NYC's green globes)
func _kiosk(i: int, cells: Dictionary) -> void:
	var st: Dictionary = stations[i]
	var S: Dictionary = STYLE.get(st.style, STYLE.mta)
	var g := Node3D.new(); g.name = "Lift_" + str(st.city); add_child(g); g.position = st.lift + Vector3(0, ground_y(i), 0)
	var dir: Vector3 = st.dir
	g.basis = Basis.looking_at(-dir, Vector3.UP)
	var items := []
	for x in [-1.45, 1.45]:
		for z in [-1.45, 1.45]:
			items.append(K.bx(Vector3(x, 1.5, z), Vector3(0.12, 3.0, 0.12), S.col))
			K.body_box(body, g.position + g.basis * Vector3(x, 1.5, z), Vector3(0.12, 3.0, 0.12), g.basis)
	items.append(K.bx(Vector3(0, 3.08, 0), Vector3(3.3, 0.16, 3.3), S.col))
	K.body_box(body, g.position + g.basis * Vector3(0, 3.08, 0), Vector3(3.3, 0.16, 3.3), g.basis)
	items.append(K.bx(Vector3(0, 3.45, 0), Vector3(2.8, 0.55, 0.12), S.sign))
	if DisplayServer.get_name() != "headless":
		K.mesh_node(g, items, "steel", true, 300.0)
		var glass_items := [K.bx(Vector3(-1.45, 1.5, 0), Vector3(0.04, 2.8, 2.8), Color(0.55, 0.7, 0.75)), K.bx(Vector3(1.45, 1.5, 0), Vector3(0.04, 2.8, 2.8), Color(0.55, 0.7, 0.75))]
		K.mesh_node(g, glass_items, "glass", false, 300.0)
		if st.style == "mta":
			K.mesh_node(g, [K.bx(Vector3(-1.45, 3.3, -1.45), Vector3(0.35, 0.35, 0.35), Color(0.2, 0.9, 0.35)), K.bx(Vector3(1.45, 3.3, -1.45), Vector3(0.35, 0.35, 0.35), Color(0.2, 0.9, 0.35))], "neon", false, 300.0)
	for sgn in [-1.0, 1.0]:
		var lb := _label("SUBWAY ↓\n" + str(st.name) if st.style == "mta" else "METRO ↓\n" + str(st.name), 40, Color.WHITE)
		lb.position = Vector3(0, 3.45, sgn * 0.08); lb.rotation.y = 0.0 if sgn > 0 else PI; lb.visibility_range_end = 150.0
		g.add_child(lb)
	for x in [-1.45, 1.45]: K.body_box(body, g.position + g.basis * Vector3(x, 1.5, 0), Vector3(0.04, 2.8, 2.8), g.basis)

# ---------------------------------------------------------------- the street stair + the passage
## THE STREET STAIR at the real entrance: the opening in the sidewalk (city2.gd cuts it: street_holes), railings on three
## sides with the system's sign (+ NYC's green globes), a flight down to the passage level, then the PASSAGE (a tiled
## corridor on top of the station/tunnel roof) to the head of the platform stair. The route: straight on from the stair
## foot (or square to it) to a corner, then along the track to the platform stair's head.
func _entrance(i: int, cells: Dictionary) -> void:
	var st: Dictionary = stations[i]
	if st.stairs.is_empty(): return
	var S: Dictionary = STYLE.get(st.style, STYLE.mta)
	var sr: Dictionary = st.stairs[0]
	var d1: Vector3 = sr.d; var x1 := Vector3.UP.cross(d1).normalized(); var bas := Basis(x1, Vector3.UP, d1)
	var head: Vector3 = sr.c - d1 * (OPEN_L * 0.5); head.y = STREET_Y
	openings.append({"c": sr.c, "d": d1, "city": st.city})
	var fl: String = S.floor
	# the head landing (a 30 cm strip at street level) + the flight down + the foot landing under the open sky
	var hlc := head + d1 * 0.15; hlc.y = (STREET_Y + MEZZ_Y - 0.2) * 0.5
	_wbox(cells, hlc, bas, Vector3(STAIR_CLEAR + 0.02, STREET_Y - MEZZ_Y + 0.2, 0.3), Color(0.86, 0.85, 0.83), fl)
	var n1 := int(ceil((STREET_Y - MEZZ_Y) / 0.175))
	var top := head + d1 * 0.3
	var foot := _stair(cells, top, d1, STREET_Y, MEZZ_Y, n1, fl, S.wall, STREET_Y)
	var land_l := OPEN_L - 0.3 - (n1 - 1) * TREAD
	var flc := foot + d1 * (land_l * 0.5); flc.y = MEZZ_Y - 0.1
	_wbox(cells, flc, bas, Vector3(OPEN_W, 0.2, land_l + 0.02), Color(0.86, 0.85, 0.83), fl)
	for sg in [-1.0, 1.0]:                                        # (the shaft's sides along the foot landing)
		var c: Vector3 = flc + x1 * sg * (STAIR_CLEAR * 0.5 + 0.15); c.y = (STREET_Y + MEZZ_Y) * 0.5
		_wbox(cells, c, bas, Vector3(0.3, STREET_Y - MEZZ_Y, land_l), S.wall, "tile")
	var far := head + d1 * OPEN_L
	var hdr := far + d1 * 0.15; hdr.y = (STREET_Y + MEZZ_Y + PASS_H) * 0.5   # the header over the passage mouth
	_wbox(cells, hdr, bas, Vector3(OPEN_W, STREET_Y - MEZZ_Y - PASS_H, 0.3), Color(0.82, 0.81, 0.79), "concrete")
	# RAILINGS round the opening (open at the top of the stair) — posts, top + mid rail; one collider per side
	var rail_col := Color(0.12, 0.13, 0.12) if st.style != "mta" else Color(0.1, 0.22, 0.12)
	for side in [[x1, OPEN_L], [-x1, OPEN_L], [d1, OPEN_W]]:
		var nrm: Vector3 = side[0]; var L: float = side[1]
		var along: Vector3 = d1 if nrm != d1 else x1
		var c0: Vector3 = (head + d1 * (OPEN_L * 0.5) + nrm * (OPEN_W * 0.5 - 0.05)) if nrm != d1 else (far - d1 * 0.05)
		c0.y = STREET_Y
		var rb := Basis(Vector3.UP.cross(along).normalized(), Vector3.UP, along)
		K.body_box(body, c0 + Vector3(0, 0.55, 0), Vector3(0.06, 1.1, L), rb)
		_cell_put(cells, "dark", [Transform3D(rb * Basis.from_scale(Vector3(0.05, 0.05, L)), c0 + Vector3(0, 1.07, 0)), rail_col])
		_cell_put(cells, "dark", [Transform3D(rb * Basis.from_scale(Vector3(0.03, 0.03, L)), c0 + Vector3(0, 0.55, 0)), rail_col])
		var np := int(ceil(L / 1.2))
		for k in np + 1:
			var pc := c0 + along * (-L * 0.5 + L * k / np) + Vector3(0, 0.54, 0)
			_cell_put(cells, "dark", [Transform3D(rb * Basis.from_scale(Vector3(0.05, 1.08, 0.05)), pc), rail_col])
	# THE SIGN at the top of the stair: a post + a panel with the station's name (NYC: two green globes on the railing)
	for sg in [-1.0, 1.0]:
		var pc: Vector3 = head + x1 * sg * (OPEN_W * 0.5 - 0.05)
		if st.style == "mta":
			_cell_put(cells, "dark", [Transform3D(bas * Basis.from_scale(Vector3(0.08, 1.9, 0.08)), pc + Vector3(0, 0.95, 0)), rail_col])
			_cell_put(cells, "neon", [Transform3D(bas * Basis.from_scale(Vector3(0.3, 0.3, 0.3)), pc + Vector3(0, 2.05, 0)), Color(0.25, 0.95, 0.4)])
	var sp := head + x1 * (OPEN_W * 0.5 + 0.25) + Vector3(0, 0, 0)
	_wbox(cells, sp + Vector3(0, 1.3, 0), bas, Vector3(0.1, 2.6, 0.1), rail_col, "dark")
	_wbox(cells, sp + Vector3(0, 2.35, 0), bas, Vector3(0.06, 0.55, 1.3), S.sign, "dark", false)
	for sgn in [-1.0, 1.0]:
		var lb := _label(("SUBWAY\n" if st.style == "mta" else "METRO\n") + str(st.name), 30, Color.WHITE)
		lb.position = sp + Vector3(0, 2.35, 0) + x1 * sgn * 0.04; lb.basis = Basis.looking_at(-x1 * sgn, Vector3.UP); lb.visibility_range_end = 150.0
		add_child(lb)
	# THE PASSAGE: rooms at A (past the stair foot), the corner C, B (the platform stair's head); tubes between
	var P: Dictionary = st.plan
	var R := PASS_W * 0.5 + 0.2
	var outd: Vector3 = at(float(st.s))[1] * float(P.out)
	var route: Array = st.route
	var plen := 0.0
	for k in route.size() - 1: plen += (route[k] as Vector3).distance_to(route[k + 1])
	stats["passage_%s" % st.city] = snappedf(plen, 0.1)
	var conns := []                                                # per node: [[dir, open half-width]]
	for k in route.size(): conns.append([])
	conns[0].append([-d1, OPEN_W * 0.5]); conns[-1].append([-outd, OPEN_W * 0.5])
	for k in route.size() - 1:
		var dd: Vector3 = (route[k + 1] - route[k]).normalized()
		conns[k].append([dd, PASS_W * 0.5]); conns[k + 1].append([-dd, PASS_W * 0.5])
		_tube(cells, route[k] + dd * R, route[k + 1] - dd * R, S)
	for k in route.size(): _room(cells, route[k], conns[k], S)
	_fare(cells, st)

## a passage tube from p to q (floor y): floor, tiled walls, ceiling, a light strip (+ a lamp every 12 m)
func _tube(cells: Dictionary, p: Vector3, q: Vector3, S: Dictionary) -> void:
	var L := p.distance_to(q)
	if L < 0.05: return
	var f := (q - p) / L; var x := Vector3.UP.cross(f).normalized(); var bas := Basis(x, Vector3.UP, f)
	var c := (p + q) * 0.5
	_wbox(cells, c + Vector3(0, -0.1, 0), bas, Vector3(PASS_W + 0.6, 0.2, L + 0.02), S.get("ftint", WHITE), S.floor)
	_wbox(cells, c + Vector3(0, PASS_H + 0.1, 0), bas, Vector3(PASS_W + 0.6, 0.2, L + 0.02), Color(0.82, 0.81, 0.79), "concrete")
	for sg in [-1.0, 1.0]:
		_wbox(cells, c + x * sg * (PASS_W * 0.5 + 0.15) + Vector3(0, PASS_H * 0.5, 0), bas, Vector3(0.3, PASS_H, L + 0.02), S.wall, "tile")
		_wbox(cells, c + x * sg * (PASS_W * 0.5 - 0.012) + Vector3(0, 1.35, 0), bas, Vector3(0.03, 0.22, L), S.band, "tile", false)
	_wbox(cells, c + Vector3(0, PASS_H - 0.03, 0), bas, Vector3(0.16, 0.04, L * 0.9), Color(1.0, 0.98, 0.94), "neon", false)
	if DisplayServer.get_name() != "headless":
		var n := maxi(1, int(L / 12.0))
		for k in n: _lamp(p + f * (L * (k + 0.5) / n) + Vector3(0, PASS_H - 0.4, 0), 9.0, 0.45)

## a square passage room at c with its connections [[dir, open half-width]]: floor, ceiling, walls where nothing joins
func _room(cells: Dictionary, c: Vector3, conn: Array, S: Dictionary) -> void:
	var R := PASS_W * 0.5 + 0.2
	var f: Vector3 = conn[0][0]; var x := Vector3.UP.cross(f).normalized(); var bas := Basis(x, Vector3.UP, f)
	_wbox(cells, c + Vector3(0, -0.1, 0), bas, Vector3(2 * R, 0.2, 2 * R), S.get("ftint", WHITE), S.floor)              # (exactly the room: it must not
	_wbox(cells, c + Vector3(0, PASS_H + 0.1, 0), bas, Vector3(2 * R + 0.6, 0.2, 2 * R + 0.6), Color(0.82, 0.81, 0.79), "concrete")   #  overhang a stair)
	for n in [f, -f, x, -x]:
		var t := Vector3.UP.cross(n).normalized()                    # (along this side)
		var open := 0.0
		for cd in conn: if (cd[0] as Vector3).dot(n) > 0.7: open = cd[1]
		var spans := [[-R - 0.3, R + 0.3]] if open == 0.0 else [[-R - 0.3, -open], [open, R + 0.3]]
		for sp in spans:
			if sp[1] - sp[0] < 0.02: continue
			var wc: Vector3 = c + n * (R + 0.15) + t * ((sp[0] + sp[1]) * 0.5) + Vector3(0, PASS_H * 0.5, 0)
			_wbox(cells, wc, Basis(t, Vector3.UP, n), Vector3(sp[1] - sp[0], PASS_H, 0.3), S.wall, "tile")
	if DisplayServer.get_name() != "headless": _lamp(c + Vector3(0, PASS_H - 0.4, 0), 8.0, 0.45)

func _lamp(p: Vector3, rng: float, e: float) -> void:
	var l := OmniLight3D.new(); l.position = p; l.omni_range = rng; l.light_energy = e; l.light_color = Color(1.0, 0.96, 0.9)
	l.shadow_enabled = false; l.distance_fade_enabled = true; l.distance_fade_begin = 50.0; l.distance_fade_length = 15.0
	add_child(l)

## the street level at the kiosk (a sidewalk: the kerb 0.15 + the grass's 1 cm — city2.gd)
func ground_y(_i: int) -> float: return 0.16

## (undercull-1112) p (world) is DOWN in the line: below −1 m over its footprint (tunnels, stations, passages, stairs)
func under_at(p: Vector3) -> bool:
	return p.y < -1.0 and _foot.has(Vector2i(floori(p.x / FOOT), floori(p.z / FOOT)))

func _foot_disc(c: Vector3, r: float) -> void:
	var n := int(ceil(r / FOOT))
	var k0 := Vector2i(floori(c.x / FOOT), floori(c.z / FOOT))
	for dx in range(-n, n + 1):
		for dz in range(-n, n + 1):
			var k := k0 + Vector2i(dx, dz)
			if Vector2((k.x + 0.5) * FOOT - c.x, (k.y + 0.5) * FOOT - c.z).length() <= r + FOOT * 0.75: _foot[k] = true

func _foot_seg(a: Vector3, b: Vector3, r: float) -> void:
	var n := maxi(1, int(ceil(a.distance_to(b) / 2.0)))
	for j in n + 1: _foot_disc(a.lerp(b, float(j) / n), r)

## the footprint: every centreline point (tunnel + flares), each station's box, its passage route, its street stair
func _footprint() -> void:
	_foot.clear()
	for i in range(0, pts.size(), 2): _foot_disc(pts[i], WALL_V + TRACK_HS + 3.0)
	for st in stations:
		var a := at(float(st.s)); var O: Vector3 = a[0]; var du: Vector3 = a[1]
		var hw := _half_w(st) + 4.0
		var nv := Vector3(-du.z, 0, du.x)
		var u := -PLAT_L * 0.5 - 6.0
		while u <= PLAT_L * 0.5 + 6.0:
			_foot_seg(O + du * u - nv * hw, O + du * u + nv * hw, 2.0); u += 3.0
		var route: Array = st.get("route", [])
		for j in route.size() - 1: _foot_seg(route[j], route[j + 1], PASS_W + 2.0)
		for sr in st.stairs:
			_foot_seg((sr.c as Vector3) - (sr.d as Vector3) * OPEN_L, (sr.c as Vector3) + (sr.d as Vector3) * (OPEN_L + 4.0), 3.0)

## the street openings near p (horizontal, m) — destinations.gd keeps the city above drawn while you're in a stair shaft
## or its passage mouth and can look up and out
func near_opening(p: Vector3, r := 9.0) -> bool:
	for o in openings:
		if Vector2(p.x - o.c.x, p.z - o.c.z).length() < r: return true
	return false

## the openings city2.gd cuts out of a district's sidewalk + roadway (district-local x/z): [{c: Vector2, d: Vector2 (down
## the stairs), hl, hw}] — read from the station data, so a city builds its holes without the line existing yet
static var _holes := {}
static func street_holes(city: String, path := "res://data/subway/row_line.json") -> Array:
	if _holes.is_empty():
		var d = JSON.parse_string(FileAccess.get_file_as_string(path))
		_holes["_"] = []
		if typeof(d) == TYPE_DICTIONARY:
			for st in d.stations:
				for sr in st.get("stairs", []):
					if sr is Dictionary:
						if not _holes.has(st.city): _holes[st.city] = []
						_holes[st.city].append({"c": Vector2(sr.x, sr.z), "d": Vector2(sr.dir[0], sr.dir[1]).normalized(), "hl": OPEN_L * 0.5, "hw": OPEN_W * 0.5})
	return _holes.get(city, [])

## where you arrive DOWN on platform i (Destinations "sub_<city>"): along the lift's side of the platform, clear of the
## stair — and the arrival spots along it (never across the track)
func _spot_v(i: int, far := false) -> float:
	var st: Dictionary = stations[i]
	var sd: float = float(st.side) * (-1.0 if far else 1.0)
	return sd * 1.0 if st.layout == "island" else sd * (TRACK_HS + EDGE_V + PLAT_W * 0.4)   # (an island: clear of every system's columns)

func platform_spot(i: int, u := -6.0, far := false) -> Vector3:
	var st: Dictionary = stations[i]
	var a := at(float(st.s) - u * float(st.plan.side)); var nv := Vector3(-a[1].z, 0, a[1].x)   # (u > 0: away from the stair)
	return a[0] + nv * _spot_v(i, far) + Vector3(0, FLOOR_H, 0)

func arrive_spots(i: int) -> Array:
	var out := []
	for u in [12.0, 8.0, 16.0, 4.0, 20.0, 24.0, 28.0, 32.0]: out.append(platform_spot(i, u))
	return out

## the platform's own pads (Destinations wires them): up to the street (the city's pad) and to the hub — on BOTH side
## platforms where the station has two
func platform_pads(i: int) -> Array:
	var st: Dictionary = stations[i]
	var out := [{"at": platform_spot(i, 40.0), "to": st.city, "key": st.city, "label": "↑ STREET\n" + str(st.name)},
		{"at": platform_spot(i, 46.0), "to": "hub", "key": "hub", "label": "TELEPORT HUB\n(the temple)"}]
	if st.layout != "island":
		out.append({"at": platform_spot(i, 40.0, true), "to": st.city, "key": st.city + "_2", "label": "↑ STREET\n" + str(st.name)})
		out.append({"at": platform_spot(i, 46.0, true), "to": "hub", "key": "hub_2", "label": "TELEPORT HUB\n(the temple)"})
	return out

func station_index(city: String) -> int:
	for i in stations.size(): if stations[i].city == city: return i
	return -1

## the walk from the street down to platform i (world points, feet): along the street stair, the passage, the platform
## stair — test S7 walks a capsule along it
func walk_path(i: int) -> Array:
	var st: Dictionary = stations[i]
	if st.stairs.is_empty(): return []
	var sr: Dictionary = st.stairs[0]; var d1: Vector3 = sr.d
	var head: Vector3 = sr.c - d1 * (OPEN_L * 0.5); head.y = STREET_Y
	var P: Dictionary = st.plan
	var a := at(float(st.s)); var O: Vector3 = a[0]; var du: Vector3 = a[1]; var nv := Vector3(-du.z, 0, du.x)
	var path := [head + d1 * 0.12, head + d1 * 0.25]             # (from the stair's own top landing: the sidewalk is the city's)
	var foot := head + d1 * (0.3 + (int(ceil((STREET_Y - MEZZ_Y) / 0.175)) - 1) * TREAD); foot.y = MEZZ_Y
	path.append(foot + d1 * 0.4)
	path.append_array(st.route)
	var h2: Vector3 = O + du * float(P.u_head) + nv * float(P.vc); h2.y = MEZZ_Y
	var f2: Vector3 = -du * float(P.out)
	var ft2 := h2 + f2 * ((int(P.n) - 1) * TREAD); ft2.y = RAIL_Y + FLOOR_H
	path.append(ft2 + f2 * 1.5)
	return path

# ---------------------------------------------------------------- the trains
static var _model: PackedScene
static var _model_far: PackedScene
func _train(headless: bool) -> void:
	if not headless and _model == null and ResourceLoader.exists(MODEL):
		_model = load(MODEL); _model_far = load(MODEL_FAR) if ResourceLoader.exists(MODEL_FAR) else null
	for tr in TRAINS:
		doors_open.append(0)
		for k in CARS: _car(tr, k, headless)

func _car(tr: int, k: int, headless: bool) -> void:
	var idx := tr * CARS + k
	var b := AnimatableBody3D.new(); b.name = "SubwayCar%d_%d" % [tr, k]; b.sync_to_physics = true
	b.collision_layer = Layers.WORLD; b.collision_mask = 0
	b.set_meta("surface", "metal"); b.set_meta("city", true); b.set_meta("mover", true)
	add_child(b)
	var hl := CAR_L * 0.5 - 0.15; var fy := FLOOR_H; var ry := FLOOR_H + CAR_H; var wx := CAR_WALL + 0.05
	# the SHELL (local: −Z forward, y 0 = rail top): floor, roof, end walls, side walls between the doors — the window
	# bands are left to the GLASS body
	K.body_box(b, Vector3(0, fy - 0.15, 0), Vector3(CAR_W - 0.1, 0.3, CAR_L - 0.3))
	K.body_box(b, Vector3(0, ry + 0.1, 0), Vector3(CAR_W - 0.1, 0.2, CAR_L - 0.3))
	for e in [-1.0, 1.0]: K.body_box(b, Vector3(0, (fy + ry) * 0.5, e * hl), Vector3(CAR_W - 0.1, ry - fy, 0.1))
	var cuts := [-hl]
	for dc in DOORS: cuts.append(dc - DOOR_W * 0.5); cuts.append(dc + DOOR_W * 0.5)
	cuts.append(hl)
	var panes := []
	for sx in [-1.0, 1.0]:
		for q in range(0, cuts.size(), 2):
			var z0: float = cuts[q]; var z1: float = cuts[q + 1]
			var wins := []
			for w in WINDOWS: if w[0] >= z0 - 0.01 and w[1] <= z1 + 0.01: wins.append(w)
			if wins.is_empty():
				K.body_box(b, Vector3(sx * wx, (fy + ry) * 0.5, (z0 + z1) * 0.5), Vector3(0.1, ry - fy, z1 - z0)); continue
			K.body_box(b, Vector3(sx * wx, (fy + WIN_Y[0]) * 0.5, (z0 + z1) * 0.5), Vector3(0.1, WIN_Y[0] - fy, z1 - z0))    # below
			K.body_box(b, Vector3(sx * wx, (WIN_Y[1] + ry) * 0.5, (z0 + z1) * 0.5), Vector3(0.1, ry - WIN_Y[1], z1 - z0))    # above
			var zz := z0
			for w in wins:                                                                                            # piers + panes
				if w[0] - zz > 0.01: K.body_box(b, Vector3(sx * wx, (WIN_Y[0] + WIN_Y[1]) * 0.5, (zz + w[0]) * 0.5), Vector3(0.1, WIN_Y[1] - WIN_Y[0], w[0] - zz))
				panes.append([Vector3(sx * wx, (WIN_Y[0] + WIN_Y[1]) * 0.5, (w[0] + w[1]) * 0.5), Vector3(0.12, WIN_Y[1] - WIN_Y[0], w[1] - w[0])])   # (12 cm: a fast thin prop mustn't tunnel)
				zz = w[1]
			if z1 - zz > 0.01: K.body_box(b, Vector3(sx * wx, (WIN_Y[0] + WIN_Y[1]) * 0.5, (zz + z1) * 0.5), Vector3(0.1, WIN_Y[1] - WIN_Y[0], z1 - zz))
	# the GLASS: its own kinematic body (material class "tempered_glass" — Breaks judges hits on it), moved with the car
	var g := AnimatableBody3D.new(); g.name = "SubwayGlass%d_%d" % [tr, k]; g.sync_to_physics = true
	g.collision_layer = Layers.WORLD; g.collision_mask = 0
	g.set_meta("surface", "tempered_glass"); g.set_meta("pane_class", "tempered_glass"); g.set_meta("pane_owner", self)
	g.set_meta("city", true); g.set_meta("mover", true); g.set_meta("car", idx)
	add_child(g)
	var plist := []
	for p in panes:
		var sh := BoxShape3D.new(); sh.size = p[1]
		var o := g.create_shape_owner(g); g.shape_owner_add_shape(o, sh); g.shape_owner_set_transform(o, Transform3D(Basis(), p[0]))
		plist.append({"owner": o, "c": p[0], "size": p[1], "broken_at": -1.0})
	glass.append(g); _panes.append(plist); _glass_mesh.append(null)
	var doors := {-1: [], 1: []}; var dnodes := {-1: [], 1: []}
	for sx in [-1, 1]:
		for dc in DOORS:
			for half in [-1.0, 1.0]:
				var c := Vector3(sx * wx, (fy + ry) * 0.5, dc + half * DOOR_W * 0.25)
				var sh := BoxShape3D.new(); sh.size = Vector3(0.08, ry - fy, DOOR_W * 0.5)
				var o := b.create_shape_owner(b); b.shape_owner_add_shape(o, sh); b.shape_owner_set_transform(o, Transform3D(Basis(), c))
				doors[sx].append(o)
	if not headless:
		if _model:
			var inst: Node3D = _model.instantiate(); inst.name = "Model"; b.add_child(inst)
			for mi in inst.find_children("*", "MeshInstance3D", true, false):
				var nm := str(mi.name)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.visibility_range_end = FAR_FROM if _model_far else VIS
				if nm.begins_with("glass"): mi.visible = false; continue        # (drawn by the glass body: panes can break)
				for si in mi.mesh.get_surface_count():
					var sm: Material = mi.mesh.surface_get_material(si)
					if sm and sm.resource_name == "window_glass": mi.set_surface_override_material(si, tempered_mat())
					elif sm is StandardMaterial3D: mi.set_surface_override_material(si, _car_mat(sm))
				if nm.begins_with("door_"):
					var parts := nm.split("_")                                  # door_<L|R>_<k>_<a|b>
					var sx := -1 if parts[1] == "L" else 1
					mi.set_meta("closed", mi.position); mi.set_meta("slide", (-1.0 if parts[3].begins_with("a") else 1.0) * DOOR_W * 0.5)
					dnodes[sx].append(mi)
			if _model_far:
				var fi: Node3D = _model_far.instantiate(); fi.name = "Far"; b.add_child(fi)
				for mi in fi.find_children("*", "MeshInstance3D", true, false):
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					mi.visibility_range_begin = FAR_FROM; mi.visibility_range_end = VIS * 1.5
		else:
			_fallback_car(b, dnodes, fy, ry, wx)
		var cl := OmniLight3D.new(); cl.position = Vector3(0, ry - 0.4, 0); cl.omni_range = 10.0; cl.light_energy = 1.0   # (the car's own
		cl.light_color = Color(1.0, 0.97, 0.92); cl.shadow_enabled = false                                                  #  light: the
		cl.distance_fade_enabled = true; cl.distance_fade_begin = 60.0; cl.distance_fade_length = 20.0; b.add_child(cl)  #  tunnel's dark)
		if k == 0 or k == CARS - 1:
			K.mesh_node(b, [K.bx(Vector3(0, 0.9, (-1.0 if k == 0 else 1.0) * (CAR_L * 0.5 + 0.02)), Vector3(2.0, 0.2, 0.05), Color(1.0, 0.95, 0.8))], "neon", false, VIS)
		_glass_rebuild(idx)
	cars.append(b); _door_shapes.append(doors); _door_nodes.append(dnodes)

## the model's paint underground: its scanned metal maps make the body a near-perfect mirror — and down here there is no
## sky to mirror (underground_env turns reflections off), so it rendered black. Brushed stainless: metallic ≤ 0.45, rough ≥ 0.35
static var _car_mats := {}
static func _car_mat(src: StandardMaterial3D) -> StandardMaterial3D:
	if _car_mats.has(src): return _car_mats[src]
	var m: StandardMaterial3D = src.duplicate()
	m.metallic = minf(m.metallic, 0.45); m.roughness = maxf(m.roughness, 0.35)
	_car_mats[src] = m
	return m

## (no model file) the old box car with real glass panes
func _fallback_car(b: Node3D, dnodes: Dictionary, fy: float, ry: float, wx: float) -> void:
	var silver := Color(0.72, 0.74, 0.77)
	var vis := []
	vis.append(K.bx(Vector3(0, fy - 0.15, 0), Vector3(CAR_W - 0.1, 0.3, CAR_L - 0.3), Color(0.3, 0.3, 0.32)))
	vis.append(K.bx(Vector3(0, ry + 0.1, 0), Vector3(CAR_W - 0.1, 0.2, CAR_L - 0.3), silver))
	vis.append(K.bx(Vector3(0, 0.5, 0), Vector3(2.4, 0.7, CAR_L - 3.0), Color(0.12, 0.12, 0.13)))
	for sx in [-1.0, 1.0]:
		vis.append(K.bx(Vector3(sx * wx, (fy + WIN_Y[0]) * 0.5, 0), Vector3(0.1, WIN_Y[0] - fy, CAR_L - 0.3), silver))
		vis.append(K.bx(Vector3(sx * wx, (WIN_Y[1] + ry) * 0.5, 0), Vector3(0.1, ry - WIN_Y[1], CAR_L - 0.3), silver))
	K.mesh_node(b, vis, "steel", false, VIS)
	for sx in [-1, 1]:
		for dc in DOORS:
			for half in [-1.0, 1.0]:
				var dm := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.08, ry - fy, DOOR_W * 0.5); dm.mesh = bm
				dm.material_override = K.mat("steel"); dm.position = Vector3(sx * wx, (fy + ry) * 0.5, dc + half * DOOR_W * 0.25)
				dm.set_meta("closed", dm.position); dm.set_meta("slide", half * DOOR_W * 0.5); dm.visibility_range_end = VIS
				b.add_child(dm); dnodes[sx].append(dm)

## the car's window panes as one transparent mesh (the whole ones)
func _glass_rebuild(idx: int) -> void:
	if DisplayServer.get_name() == "headless": return
	var list := []
	for p in _panes[idx]:
		if p.broken_at < 0.0: list.append(K.bx(p.c, Vector3(0.012, p.size.y, p.size.z), WHITE))
	if _glass_mesh[idx]: _glass_mesh[idx].queue_free(); _glass_mesh[idx] = null
	if list.is_empty(): return
	var mi := MeshInstance3D.new(); mi.mesh = K.boxes_mesh(list); mi.material_override = tempered_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mi.visibility_range_end = VIS
	glass[idx].add_child(mi); _glass_mesh[idx] = mi

## TEMPERED GLASS BREAKS (Breaks.pane_hit decided it: only an extreme hit): the pane DICES — a burst of small cubes, the
## shatter sound — and is open until PANE_RESPAWN s later
func pane_break(g: Node, pid: int, at: Vector3) -> void:
	var idx: int = int(g.get_meta("car", -1))
	if idx < 0 or pid < 0 or pid >= _panes[idx].size(): return
	var p: Dictionary = _panes[idx][pid]
	if p.broken_at >= 0.0: return
	p.broken_at = Time.get_ticks_msec() / 1000.0
	(g as CollisionObject3D).shape_owner_set_disabled(p.owner, true)
	_glass_rebuild(idx)
	if DisplayServer.get_name() == "headless": return
	var cp := CPUParticles3D.new(); cp.one_shot = true; cp.amount = 220; cp.lifetime = 2.5; cp.explosiveness = 0.95
	var bm := BoxMesh.new(); bm.size = Vector3(0.012, 0.012, 0.012); cp.mesh = bm
	var pm := StandardMaterial3D.new(); pm.albedo_color = Color(0.85, 0.95, 0.92, 0.6); pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; pm.roughness = 0.05
	cp.material_override = pm
	cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX; cp.emission_box_extents = Vector3(0.02, p.size.y * 0.5, p.size.z * 0.5)
	cp.direction = Vector3(signf(p.c.x), 0, 0); cp.spread = 60.0; cp.initial_velocity_min = 0.3; cp.initial_velocity_max = 2.0
	cp.gravity = Vector3(0, -9.8, 0); cp.local_coords = false
	add_child(cp); cp.global_transform = (g as Node3D).global_transform * Transform3D(Basis(), p.c); cp.emitting = true
	get_tree().create_timer(3.0).timeout.connect(cp.queue_free)
	var imp := get_node_or_null("/root/Impacts")
	if imp: imp.play(at, "glass", 9.0, 3.0, 1.0)

func _pane_respawn() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for idx in _panes.size():
		var changed := false
		for p in _panes[idx]:
			if p.broken_at >= 0.0 and now - p.broken_at > PANE_RESPAWN:
				p.broken_at = -1.0; (glass[idx] as CollisionObject3D).shape_owner_set_disabled(p.owner, false); changed = true
		if changed: _glass_rebuild(idx)

## the pane a thing at world point wp is touching (Impacts: a prop's centre — within 40 cm of the glass), or −1
func pane_near(g: Node, wp: Vector3) -> int:
	return pane_at(int(g.get_meta("car", -1)), (g as Node3D).global_transform.affine_inverse() * wp, 0.4)

## the pane (index) of car idx nearest a local point, or −1 if it isn't on one
func pane_at(idx: int, lp: Vector3, margin := 0.12) -> int:
	for k in _panes[idx].size():
		var p: Dictionary = _panes[idx][k]
		if p.broken_at >= 0.0: continue
		var d: Vector3 = (lp - p.c).abs()
		if d.x < margin and d.y < p.size.y * 0.5 and d.z < p.size.z * 0.5: return k
	return -1

var _tick := 0
var _board_t := 0.0
func _physics_process(dt: float) -> void:
	_tick += 1
	if _prewarm: _prewarm_tick(dt)
	if not K.frozen:
		for tr in TRAINS:
			if _tick % K.mover_every(cars[tr * CARS + 1]) == 0: _apply_train(K.now(), tr)
	_punches(dt)
	_board_t -= dt
	if _board_t <= 0.0:
		_board_t = 0.5
		var t := K.now()
		var east: String = str(stations[-1].name); var west: String = str(stations[0].name)
		for i in _boards.size():
			var txt := ""
			for dir in [1, -1]:
				if (dir == 1 and i == stations.size() - 1) or (dir == -1 and i == 0): continue
				var w := next_at(i, t, dir)
				txt += ("▶ " + east if dir == 1 else "◀ " + west) + ("   NOW BOARDING" if w <= 0.0 else "   %d:%02d" % [int(w) / 60, int(w) % 60]) + "\n"
			(_boards[i] as Label3D).text = txt.strip_edges()
		_pane_respawn()

## every train's cars (+ their glass) and doors at clock t
func _apply(t: float) -> void:
	for tr in TRAINS: _apply_train(t, tr)

func _apply_train(t: float, tr: int) -> void:
	var S := state(t, tr)
	for k in CARS:
		var sc: float = S.s + (k - (CARS - 1) * 0.5) * (CAR_L + CAR_GAP)
		var xf := car_xf(sc, S.leg)
		K.kin_move(cars[tr * CARS + k], xf); K.kin_move(glass[tr * CARS + k], xf)
	var ds := door_side(S)
	if ds != doors_open[tr]:
		doors_open[tr] = ds
		for k in CARS:
			var idx := tr * CARS + k
			var b: AnimatableBody3D = cars[idx]
			for sx in [-1, 1]:
				var open: bool = sx == ds
				for o in _door_shapes[idx][sx]: b.shape_owner_set_disabled(o, open)
				for dm in _door_nodes[idx][sx]:
					var c: Vector3 = dm.get_meta("closed")
					dm.position = c + (Vector3(0, 0, dm.get_meta("slide")) if open else Vector3.ZERO)

## the cars of train tr at clock t (tests / stills)
func train_xfs(t: float, tr: int) -> Array:
	var S := state(t, tr)
	var out := []
	for k in CARS: out.append(car_xf(S.s + (k - (CARS - 1) * 0.5) * (CAR_L + CAR_GAP), S.leg))
	return out

## a car whose centre is at arc sc during leg L: the chord between its bogies (±0.4 L) on the leg's track — local −Z =
## toward +s, local +x = the +v side
func car_xf(sc: float, L: Dictionary = {}) -> Transform3D:
	var sf := sc + CAR_L * 0.4; var sr := sc - CAR_L * 0.4
	var f: Vector3 = track_pt(sf, _lane(sf, L) if not L.is_empty() else 1.0)
	var r: Vector3 = track_pt(sr, _lane(sr, L) if not L.is_empty() else 1.0)
	var fwd := (f - r).normalized()
	var x := Vector3.UP.cross(-fwd).normalized(); var y := (-fwd).cross(x).normalized()
	return Transform3D(Basis(x, y, -fwd), (f + r) * 0.5)

# ---------------------------------------------------------------- PUNCHES on the windows
## my own collision hands (the local player's — every peer judges its own hands): a hand that reaches a pane moving
## toward it is a hit with the hand + forearm's effective mass (Breaks.PUNCH_KG) at its speed relative to the car
var _hand_prev := {}
var _hand_cool := {}
var _hand_v := {}
func _punches(dt: float) -> void:
	if dt <= 0.0 or DisplayServer.get_name() == "headless": return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var near := []
	for idx in cars.size():
		if (cars[idx] as Node3D).global_position.distance_to(cam.global_position) < 14.0: near.append(idx)
	if near.is_empty(): _hand_keep({}); return
	var net := get_node_or_null("/root/Net")                     # (by path: a bare SceneTree test has no autoloads)
	var me = net.world.player if net and net.world else null
	if me == null: return
	var br := get_node_or_null("/root/Breaks")
	var seen := {}
	for h in _hands_of(me):
		if not (h is Node3D): continue
		var hp: Vector3 = (h as Node3D).global_position
		for idx in near:
			var g: Node3D = glass[idx]
			var lp := g.global_transform.affine_inverse() * hp
			var key := "%d_%d" % [h.get_instance_id(), idx]
			seen[key] = true
			var vn := _hand_peak(key, lp, dt)
			if vn < 0.0: continue
			var pid := pane_at(idx, lp)
			if pid < 0 or Time.get_ticks_msec() < int(_hand_cool.get(key, 0)): continue
			if vn < 2.0: continue
			_hand_cool[key] = Time.get_ticks_msec() + 300
			if br: br.pane_punch(g, pid, hp, vn)
	_hand_keep(seen)

## one hand × car sample: its speed toward the side wall, as the peak of the last ~0.1 s (-1 = no previous sample yet).
## (bp-world-1116) only samples from the PREVIOUS tick count: _hand_keep drops every key not seen this tick, so a hand
## that left the 14 m ring (or a car that left it while another stayed) starts fresh — before, its old ~0.1 s of speeds
## (or a seconds-old position divided by one tick's dt) stayed and a STILL hand resting on a pane shattered it.
func _hand_peak(key: String, lp: Vector3, dt: float) -> float:
	var prev = _hand_prev.get(key)
	_hand_prev[key] = lp
	if prev == null: _hand_v.erase(key); return -1.0
	var lv: Vector3 = (lp - (prev as Vector3)) / dt                 # (car-relative: the car's own motion drops out)
	# the speed TOWARD the side wall's plane, kept as the peak of the last ~0.1 s: the glass stops the collision hand,
	# so by the frame it touches, its own speed is already gone
	var sx := signf(lp.x) if absf(lp.x) > 0.01 else 1.0
	var vn_now := -lv.x * signf(lp.x - sx * (CAR_WALL + 0.05)) if absf(absf(lp.x) - CAR_WALL - 0.05) > 0.005 else absf(lv.x)
	var hist: Array = _hand_v.get(key, [])
	hist.push_back(vn_now)
	if hist.size() > 9: hist.pop_front()
	_hand_v[key] = hist
	return hist.max()

## (bp-world-1116) the local player's collision hands, CACHED: a find_children over the whole rig ran every physics tick
## while any train car was within 14 m. Re-searched when the player changes or a cached hand is gone (rig rebuilt).
var _hands_for := 0                       ## the player's instance id the cache is for
var _hands: Array = []
func _hands_of(me: Node) -> Array:
	var stale := _hands_for != me.get_instance_id() or _hands.is_empty()
	for h in _hands: if not is_instance_valid(h): stale = true
	if stale:
		_hands_for = me.get_instance_id(); _hands = me.find_children("CollisionHand", "", true, false)
	return _hands

## forget every hand × car pair not sampled this tick (their history would be stale next time)
func _hand_keep(seen: Dictionary) -> void:
	for k in _hand_prev.keys(): if not seen.has(k): _hand_prev.erase(k)
	for k in _hand_v.keys(): if not seen.has(k): _hand_v.erase(k)

## TESTS (offline bot, harness/tempered.py via the "call" command): hold every train still at clock moment t (or let them
## run again); the first dwell moment (+8 s, doors open) at a station; a window's world centre, outward normal, state
func test_hold(t: float, on := true) -> bool:
	K.frozen = on
	if on: _apply(t)
	return true

func test_dwell(city: String) -> float:
	var i := station_index(city)
	for L in legs: if L.kind == "dwell" and int(L.station) == i: return float(L.t0) + 8.0
	return -1.0

func test_pane(idx: int, pid: int) -> Dictionary:
	var g: Node3D = glass[idx]; var p: Dictionary = _panes[idx][pid]
	var at: Vector3 = g.global_transform * p.c
	var n: Vector3 = (g.global_transform.basis * Vector3(signf(p.c.x), 0, 0)).normalized()
	return {"at": [at.x, at.y, at.z], "n": [n.x, n.y, n.z], "broken": p.broken_at >= 0.0, "cls": str(g.get_meta("pane_class")), "path": str(g.get_path())}

func test_class(idx: int, cls: String) -> bool:
	glass[idx].set_meta("pane_class", cls)
	return true

## UNDERGROUND LIGHT: the world's environment lights everything from the SKY (ambient + reflections) and fogs it — down
## here that washed the tunnel out white and the silver cars mirrored the sky. While you're below ground
## (destinations.gd: feet under UNDER_Y in a real city's slot) the environment swaps to: no fog, a dim neutral ambient,
## no sky reflections — the platform's strip lights + lamps do the lighting. Restored exactly on the way up.
static var _env_saved := {}
static func underground_env(env: Environment, on: bool) -> void:
	if env == null: return
	const KEYS := ["fog_enabled", "ambient_light_source", "ambient_light_color", "ambient_light_energy", "reflected_light_source", "glow_intensity"]
	if on and _env_saved.is_empty():
		for k in KEYS: _env_saved[k] = env.get(k)
		env.fog_enabled = false
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.42, 0.41, 0.38); env.ambient_light_energy = 0.55
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.glow_intensity = 0.35
	elif not on and not _env_saved.is_empty():
		for k in KEYS: env.set(k, _env_saved[k])
		_env_saved.clear()

func _label(t: String, size: int, col: Color) -> Label3D:
	var lb := Label3D.new(); lb.text = t; lb.pixel_size = 0.01; lb.font_size = size; lb.outline_size = 8; lb.modulate = col; TextBoard.board(lb)
	lb.visibility_range_end = VIS
	return lb

func describe() -> Dictionary:
	var d := {"length": snappedf(length, 0.1), "period": snappedf(period, 0.1), "min_radius": snappedf(min_radius(), 0.1),
		"track_min_radius": snappedf(track_min_radius(), 0.1), "shapes": body.get_shape_owners().size() if body else 0,
		"trains": TRAINS, "cars": cars.size(), "openings": openings.size(), "stations": []}
	for st in stations: d.stations.append({"city": st.city, "name": st.name, "s": snappedf(st.s, 0.1), "side": st.side, "layout": st.layout})
	d.merge(stats)
	return d

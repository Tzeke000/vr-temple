extends Node3D
## THE ROW LINE — a subway linking the real cities (Zeke 11-01: "SUBWAY LINKING THE CITIES — would be nice"). One tunnel
## under the row (z −2000), west → east: Chicago (Monroe) · Dubai (Burj Khalifa / Dubai Mall) · Midtown (42 St–Bryant
## Park) · Tokyo (Tochōmae). Each station sits where the REAL one is (OpenStreetMap: data/subway/row_line.json, made by
## tools/city2/osm_subway.py) and its platform runs along the real track's bearing; the tunnels between them are ours.
## Destinations.gd builds it on every peer (the server too: pads + colliders) and wires the pads into the teleport hub.
##
## CROSS-SECTION (track-local: u along the line, v across — +v = the platform side, which is the side the street lift is on):
##   rail top RAIL_Y (−9.1) · car floor = platform top = RAIL_Y + 1.1 (level boarding) · the car is 3.0 m wide (v ±1.5) ·
##   platform edge v 1.6 (a 10 cm gap) → back wall v 6.6 · the far wall v −2.4 · ceiling RAIL_Y + 5.1. Tunnel: walls v ±2.4.
## GETTING THERE: a street LIFT kiosk at the real entrance (or the nearest free sidewalk) asks the authority to send you
## down (Destinations "sub_<city>"); the platform has pads back up to the city's own pad and to the teleport hub. Every hop
## is the hub's server-decided teleport (multiplayer-safe). [Stairs cut through the sidewalk: an open item.]
## THE TRAIN: 4 cars, ONE track, a clock-driven SHUTTLE (like the Lumen line: a pure function of the shared wall clock —
## every peer agrees with no traffic): it stops at each station for DWELL s, doors open only while stopped, trapezoid
## speed profile (ACCEL, VMAX). Cars are AnimatableBody3D (sync_to_physics): a player standing in one is carried.
const K := preload("res://scripts/city_kit.gd")
const RAIL_Y := -9.1
const FLOOR_H := 1.1                       ## rail top → car floor = platform top
const PLAT_L := 110.0                      ## platform length (the train is 4 × 18 m + 3 × 1 m = 75 m)
const PLAT_W := 5.0
const EDGE_V := 1.6
const WALL_V := 2.4                        ## the tunnel's half width (car half width 1.5 + 0.9 clearance)
const ROOF_H := 5.1
const LEAD_M := 20.0                       ## straight track past each platform end before any curve (a car on a curve swings
                                           ## its middle in by L²/8R: 28 cm at 92 m — into a 10 cm platform gap)
const TAIL_M := 50.0                       ## tail tunnel past each terminal (+ a buffer stop)
const SEG := 6.0                           ## tunnel pieces along the line (m)
const CELL := 120.0                        ## meshes merged per cell (visibility-ranged)
const VIS := 160.0                         ## tunnel/station draw distance (m) — you only ever see it from inside
const CAR_L := 18.0
const CAR_GAP := 1.0
const CARS := 4
const CAR_W := 3.0
const CAR_H := 2.4                         ## interior height
const ACCEL := 1.0                         ## m/s² (a real metro: 1.0–1.3)
const VMAX := 22.0                         ## m/s (79 km/h)
const DWELL := 20.0                        ## s at each station
const DOOR_OPEN_AFTER := 1.5               ## s after stopping
const DOOR_CLOSE_BEFORE := 3.0             ## s before leaving
const DOORS := [-4.5, 4.5]                 ## door centres along a car (m), both sides
const DOOR_W := 1.5

var data := {}
var stations := []                         ## [{city, name, label, style, at (world, rail-top centre), dir (unit, along u), side (±1), s (arc), lift (world), plat_mid}]
var pts := PackedVector3Array()            ## the track centreline at rail top, 1 m apart (west → east)
var acc := PackedFloat32Array()            ## arc length at each point
var length := 0.0
var legs := []                             ## the schedule: [{t0, kind: "dwell"|"run", s0, s1, T, station}] over one period
var period := 0.0
var body: StaticBody3D
var cars: Array = []                       ## AnimatableBody3D
var _door_shapes: Array = []               ## per car: shape owner ids of its door panels
var _door_nodes: Array = []                ## per car: door meshes (slide when open)
var _boards: Array = []                    ## per station: Label3D "next train"
var doors_open := false
var stats := {}

## slot_of: city id -> its slot centre (world). Builds the line, the stations, the kiosks + the train.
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
		stations.append({"city": st.city, "name": st.name, "label": st.label, "style": st.style, "at": at, "dir": dir,
			"side": side, "lift": lift, "s": 0.0})
	stations.sort_custom(func(a, b): return a.at.x < b.at.x)
	if stations.size() < 2: return false
	_orient()
	_centreline()
	_schedule()
	body = StaticBody3D.new(); body.name = "RowLineSolid"; body.set_meta("surface", "stone"); body.set_meta("city", true)
	var headless := DisplayServer.get_name() == "headless"
	var cells := {}                                          # cell -> [box items] per material
	_tunnel(cells)
	for i in stations.size(): _station(i, cells)
	if not headless:
		for key in cells:
			var it: Dictionary = cells[key]
			var holder := Node3D.new(); holder.name = "Cell_%s" % key; holder.position = it.c; add_child(holder)
			K.mesh_node(holder, it.list, it.mat, it.mat != "neon", VIS)
	add_child(body)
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

## the tightest curve on the line (m) — a 3-point circle every 10 m (test S1: ≥ 150 m)
func min_radius() -> float:
	var r := INF
	for i in range(10, pts.size() - 10, 5):
		var a := Vector2(pts[i - 10].x, pts[i - 10].z); var b := Vector2(pts[i].x, pts[i].z); var c := Vector2(pts[i + 10].x, pts[i + 10].z)
		var area := absf((b - a).cross(c - a)) * 0.5
		if area < 1e-3: continue
		r = minf(r, a.distance_to(b) * b.distance_to(c) * c.distance_to(a) / (4.0 * area))
	return r

# ---------------------------------------------------------------- the schedule (a pure function of the clock)
## a shuttle: stop at station 0, run to 1, stop, … to the last, then back. A run of distance D with ACCEL/VMAX: a
## trapezoid (or a triangle if D is short). period = Σ runs + Σ dwells.
func _schedule() -> void:
	var order := []
	for i in stations.size(): order.append(i)
	for i in range(stations.size() - 2, 0, -1): order.append(i)
	legs.clear(); var t := 0.0
	for k in order.size():
		var i: int = order[k]; var j: int = order[(k + 1) % order.size()]
		var s0: float = stations[i].s; var s1: float = stations[j].s
		legs.append({"t0": t, "kind": "dwell", "s0": s0, "s1": s0, "T": DWELL, "station": i}); t += DWELL
		var T := run_time(absf(s1 - s0))
		legs.append({"t0": t, "kind": "run", "s0": s0, "s1": s1, "T": T, "station": -1}); t += T
	period = t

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

## the train at clock t: {s (centre, arc), v (m/s, signed), station (-1 = running), doors (bool), next: [[station, in s]..]}
func state(t: float) -> Dictionary:
	var tc := fposmod(t, period)
	var lo := 0; var hi := legs.size()
	while hi - lo > 1:
		var m := (lo + hi) >> 1
		if float(legs[m].t0) <= tc: lo = m
		else: hi = m
	var L: Dictionary = legs[lo]
	var tau: float = tc - float(L.t0)
	if L.kind == "dwell":
		var open: bool = tau >= DOOR_OPEN_AFTER and tau <= DWELL - DOOR_CLOSE_BEFORE
		return {"s": L.s0, "v": 0.0, "station": L.station, "doors": open, "tau": tau}
	var D: float = absf(float(L.s1) - float(L.s0)); var sg := signf(float(L.s1) - float(L.s0))
	var p := run_pos(D, tau)
	var p2 := run_pos(D, tau + 0.01)
	return {"s": float(L.s0) + sg * p, "v": sg * (p2 - p) / 0.01, "station": -1, "doors": false, "tau": tau}

## seconds until the train next STOPS at station i (0 while it stands there with its doors open)
func next_at(i: int, t: float) -> float:
	var tc := fposmod(t, period)
	var best := INF
	for L in legs:
		if L.kind != "dwell" or int(L.station) != i: continue
		var t0 := float(L.t0)
		if tc >= t0 and tc <= t0 + DWELL - DOOR_CLOSE_BEFORE: return 0.0
		var w := fposmod(t0 - tc, period)
		best = minf(best, w)
	return best

# ---------------------------------------------------------------- tunnel + stations
func _cell_put(cells: Dictionary, mat: String, item: Array) -> void:
	var p: Vector3 = (item[0] as Transform3D).origin
	var cl := Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))
	var key := "%d_%d_%s" % [cl.x, cl.y, mat]
	if not cells.has(key): cells[key] = {"c": Vector3((cl.x + 0.5) * CELL, RAIL_Y, (cl.y + 0.5) * CELL), "list": [], "mat": mat}
	var it: Dictionary = cells[key]
	var xf: Transform3D = item[0]; xf.origin -= it.c
	it.list.append([xf, item[1]])

## a box in track-local terms at arc s: centre (u, v, y above rail top), size (along, across, up) — mesh + collider
func _box(cells: Dictionary, s: float, u: float, v: float, y: float, size: Vector3, col: Color, mat := "concrete", solid := true) -> void:
	var a := at(s + u); var p: Vector3 = a[0]; var d: Vector3 = a[1]
	var nv := Vector3(-d.z, 0, d.x)
	var bas := Basis(nv, Vector3.UP, -d)                    # x = across, y = up, z = backwards along the line
	var c := p + nv * v + Vector3(0, y, 0)
	_cell_put(cells, mat, [Transform3D(bas * Basis.from_scale(Vector3(size.y, size.z, size.x)), c), col])
	if solid: K.body_box(body, c, Vector3(size.y, size.z, size.x), bas)

const TUNNEL := Color(0.36, 0.35, 0.34)
const BED := Color(0.22, 0.21, 0.2)
const RAIL := Color(0.45, 0.43, 0.42)
func _in_station(s: float) -> int:
	for i in stations.size():
		if absf(s - float(stations[i].s)) <= PLAT_L * 0.5 + 4.0: return i
	return -1

func _tunnel(cells: Dictionary) -> void:
	var s := 0.0; var n := 0
	var marks := []                                          # (piece breaks land exactly on the stations' ends)
	for st in stations: marks.append(float(st.s) - PLAT_L * 0.5 - 4.0); marks.append(float(st.s) + PLAT_L * 0.5 + 4.0)
	while s < length - 0.01:
		var L := minf(SEG, length - s)
		for m in marks: if m > s + 0.01 and m < s + L: L = m - s
		var mid := s + L * 0.5
		var si := _in_station(mid)
		var side: float = stations[si].side if si >= 0 else 1.0
		var ext := L + 0.25                                  # (a hair longer: no slits on the curves)
		_box(cells, mid, 0, 0, -0.41, Vector3(ext, 2 * WALL_V + 0.6, 0.5), BED)                    # track bed (top 16 cm under the rail top)
		for r in [-0.72, 0.72]:
			_box(cells, mid, 0, r, -0.08, Vector3(ext, 0.08, 0.16), RAIL, "steel", false)         # rails (visual; top = RAIL_Y)
		if si < 0:
			for sg in [-1.0, 1.0]: _box(cells, mid, 0, sg * (WALL_V + 0.15), ROOF_H * 0.5, Vector3(ext, 0.3, ROOF_H + 0.4), TUNNEL)
			_box(cells, mid, 0, 0, ROOF_H + 0.15, Vector3(ext, 2 * WALL_V + 0.6, 0.3), TUNNEL)
			if n % 3 == 0: _box(cells, mid, 0, -(WALL_V - 0.02), 3.2, Vector3(1.2, 0.04, 0.08), Color(0.95, 0.9, 0.75), "neon", false)
		else:
			_box(cells, mid, 0, -side * (WALL_V + 0.15), ROOF_H * 0.5, Vector3(ext, 0.3, ROOF_H + 0.4), TUNNEL)
		s += L; n += 1
	# buffer stops at both ends
	for e in [[1.0, 0.0], [-1.0, length]]:
		_box(cells, e[1] + e[0] * 0.3, 0, 0, ROOF_H * 0.5, Vector3(0.6, 2 * WALL_V + 0.6, ROOF_H + 0.4), TUNNEL)
		_box(cells, e[1] + e[0] * 2.0, 0, 0, 0.8, Vector3(0.6, 2.6, 0.5), Color(0.8, 0.15, 0.1), "steel")
	stats.tunnel_pieces = n

const STYLE := {
	"mta": {"wall": Color(0.88, 0.87, 0.82), "band": Color(0.55, 0.15, 0.1), "col": Color(0.25, 0.42, 0.3), "sign": Color(0.05, 0.05, 0.05)},
	"rta": {"wall": Color(0.82, 0.76, 0.62), "band": Color(0.75, 0.6, 0.3), "col": Color(0.85, 0.85, 0.85), "sign": Color(0.1, 0.25, 0.45)},
	"toei": {"wall": Color(0.86, 0.86, 0.86), "band": Color(0.75, 0.1, 0.45), "col": Color(0.7, 0.7, 0.72), "sign": Color(0.1, 0.1, 0.12)},
	"cta": {"wall": Color(0.7, 0.72, 0.74), "band": Color(0.1, 0.45, 0.8), "col": Color(0.45, 0.47, 0.5), "sign": Color(0.08, 0.08, 0.1)},
}

func _station(i: int, cells: Dictionary) -> void:
	var st: Dictionary = stations[i]
	var S: Dictionary = STYLE.get(st.style, STYLE.mta)
	var s0: float = st.s; var sd: float = st.side
	var half := PLAT_L * 0.5
	var back := EDGE_V + PLAT_W                             # the platform's back wall (v)
	var step := 5.0; var u := -half - 4.0
	while u < half + 4.0:
		var L := minf(step, half + 4.0 - u); var m := u + L * 0.5
		var ext := L + 0.2
		_box(cells, s0, m, sd * (EDGE_V + PLAT_W * 0.5), FLOOR_H * 0.5 - 0.3, Vector3(ext, PLAT_W, FLOOR_H + 0.6), Color(0.62, 0.6, 0.57))   # the platform
		_box(cells, s0, m, sd * (back + 0.15), ROOF_H * 0.5, Vector3(ext, 0.3, ROOF_H + 0.4), S.wall)                # back wall (tiles)
		_box(cells, s0, m, sd * (back - 0.02), 3.0, Vector3(ext, 0.04, 0.5), S.band, "concrete", false)             # the mosaic band
		_box(cells, s0, m, sd * (back - WALL_V) * 0.5, ROOF_H + 0.15, Vector3(ext, back + WALL_V + 0.6, 0.3), Color(0.5, 0.5, 0.5))   # ceiling (far wall → back wall)
		_box(cells, s0, m, sd * (EDGE_V + 0.3), FLOOR_H + 0.005, Vector3(ext, 0.6, 0.01), Color(0.95, 0.8, 0.1), "concrete", false)        # yellow edge
		_box(cells, s0, m, sd * (EDGE_V + PLAT_W * 0.5), ROOF_H - 0.05, Vector3(L * 0.8, 0.25, 0.06), Color(1.0, 0.97, 0.9), "neon", false)  # strip lights
		u += L
	for k in range(-int(half / 9.0), int(half / 9.0) + 1):  # columns (I-beams) along the platform every 9 m
		_box(cells, s0, k * 9.0, sd * (EDGE_V + 2.3), (FLOOR_H + ROOF_H) * 0.5, Vector3(0.35, 0.35, ROOF_H - FLOOR_H), S.col, "steel")
	for e in [-1.0, 1.0]:                                   # platform end walls
		_box(cells, s0, e * (half + 4.0), sd * (EDGE_V + PLAT_W * 0.5 + 0.5), ROOF_H * 0.5, Vector3(0.4, PLAT_W + 1.0, ROOF_H + 0.4), S.wall)
	for k in [-2, -1, 0, 1, 2]:                             # name signs on the back wall (+ across the track)
		var sg := _label(str(st.label).replace("\n", "  ·  ") if k != 0 else str(st.label), 64 if k != 0 else 80, Color.WHITE)
		var a := at(s0 + k * 22.0); var nv := Vector3(-a[1].z, 0, a[1].x)
		sg.position = a[0] + nv * sd * (back - 0.05) + Vector3(0, FLOOR_H + 2.4, 0)
		sg.basis = Basis.looking_at(nv * sd, Vector3.UP)
		add_child(sg)
		_box(cells, s0, k * 22.0, sd * (back - 0.04), FLOOR_H + 2.4, Vector3(5.5 if k != 0 else 7.5, 0.05, 0.9 if k != 0 else 1.4), S.sign, "concrete", false)
	var bd := _label("", 40, Color(1.0, 0.75, 0.2)); var a2 := at(s0 + 6.0); var nv2 := Vector3(-a2[1].z, 0, a2[1].x)
	bd.position = a2[0] + nv2 * sd * (EDGE_V + 2.0) + Vector3(0, FLOOR_H + 3.2, 0); bd.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	add_child(bd); _boards.append(bd)
	if DisplayServer.get_name() != "headless":
		for k in [-1, 1]:                                    # two lamps per platform (the strips do the rest)
			var l := OmniLight3D.new(); var a3 := at(s0 + k * 28.0); var nv3 := Vector3(-a3[1].z, 0, a3[1].x)
			l.position = a3[0] + nv3 * sd * (EDGE_V + 1.5) + Vector3(0, ROOF_H - 0.6, 0)
			l.omni_range = 40.0; l.light_energy = 1.6; l.light_color = Color(1.0, 0.95, 0.85); l.shadow_enabled = false
			l.distance_fade_enabled = true; l.distance_fade_begin = 90.0; l.distance_fade_length = 30.0
			add_child(l)
	_kiosk(i, cells)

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
		var glass := [K.bx(Vector3(-1.45, 1.5, 0), Vector3(0.04, 2.8, 2.8), Color(0.55, 0.7, 0.75)), K.bx(Vector3(1.45, 1.5, 0), Vector3(0.04, 2.8, 2.8), Color(0.55, 0.7, 0.75))]
		K.mesh_node(g, glass, "glass", false, 300.0)
		if st.style == "mta":
			K.mesh_node(g, [K.bx(Vector3(-1.45, 3.3, -1.45), Vector3(0.35, 0.35, 0.35), Color(0.2, 0.9, 0.35)), K.bx(Vector3(1.45, 3.3, -1.45), Vector3(0.35, 0.35, 0.35), Color(0.2, 0.9, 0.35))], "neon", false, 300.0)
	for sgn in [-1.0, 1.0]:
		var lb := _label("SUBWAY ↓\n" + str(st.name) if st.style == "mta" else "METRO ↓\n" + str(st.name), 40, Color.WHITE)
		lb.position = Vector3(0, 3.45, sgn * 0.08); lb.rotation.y = 0.0 if sgn > 0 else PI; lb.visibility_range_end = 150.0
		g.add_child(lb)
	for x in [-1.45, 1.45]: K.body_box(body, g.position + g.basis * Vector3(x, 1.5, 0), Vector3(0.04, 2.8, 2.8), g.basis)

## the street level at the kiosk (a sidewalk: the kerb 0.15 + the grass's 1 cm — city2.gd)
func ground_y(_i: int) -> float: return 0.16

## where you arrive DOWN on platform i (Destinations "sub_<city>"): the platform middle, back from the edge — and the
## arrival spots along it (never across the track)
func platform_spot(i: int, u := -6.0) -> Vector3:
	var st: Dictionary = stations[i]
	var a := at(float(st.s) + u); var nv := Vector3(-a[1].z, 0, a[1].x)
	return a[0] + nv * float(st.side) * (EDGE_V + PLAT_W * 0.62) + Vector3(0, FLOOR_H, 0)

func arrive_spots(i: int) -> Array:
	var out := []
	for u in [-8.0, -4.0, -12.0, 0.0, -16.0, 4.0, -20.0, 8.0]: out.append(platform_spot(i, u))
	return out

## the platform's own pads (Destinations wires them): up to the street (the city's pad) and to the hub
func platform_pads(i: int) -> Array:
	return [{"at": platform_spot(i, 14.0), "to": stations[i].city, "label": "↑ STREET\n" + str(stations[i].name)},
		{"at": platform_spot(i, 20.0), "to": "hub", "label": "TELEPORT HUB\n(the temple)"}]

func station_index(city: String) -> int:
	for i in stations.size(): if stations[i].city == city: return i
	return -1

# ---------------------------------------------------------------- the train
func _train(headless: bool) -> void:
	for k in CARS:
		var b := AnimatableBody3D.new(); b.name = "SubwayCar%d" % k; b.sync_to_physics = true
		b.collision_layer = Layers.WORLD; b.collision_mask = 0
		b.set_meta("surface", "metal"); b.set_meta("city", true); b.set_meta("mover", true)
		add_child(b)
		var hl := CAR_L * 0.5; var hw := CAR_W * 0.5; var fy := FLOOR_H; var ry := FLOOR_H + CAR_H
		# the SHELL (local: −Z forward, y 0 = rail top): floor, roof, end walls, side walls between the doors
		K.body_box(b, Vector3(0, fy - 0.15, 0), Vector3(CAR_W, 0.3, CAR_L))
		K.body_box(b, Vector3(0, ry + 0.1, 0), Vector3(CAR_W, 0.2, CAR_L))
		for e in [-1.0, 1.0]: K.body_box(b, Vector3(0, (fy + ry) * 0.5, e * (hl - 0.05)), Vector3(CAR_W, ry - fy, 0.1))
		var cuts := [-hl]
		for dc in DOORS: cuts.append(dc - DOOR_W * 0.5); cuts.append(dc + DOOR_W * 0.5)
		cuts.append(hl)
		var vis := []
		var silver := Color(0.72, 0.74, 0.77); var band := Color(0.85, 0.35, 0.1)
		for sx in [-1.0, 1.0]:
			for q in range(0, cuts.size(), 2):
				var z0: float = cuts[q]; var z1: float = cuts[q + 1]
				K.body_box(b, Vector3(sx * (hw - 0.05), (fy + ry) * 0.5, (z0 + z1) * 0.5), Vector3(0.1, ry - fy, z1 - z0))
				vis.append(K.bx(Vector3(sx * (hw - 0.05), (fy + ry) * 0.5, (z0 + z1) * 0.5), Vector3(0.1, ry - fy, z1 - z0), silver))
				vis.append(K.bx(Vector3(sx * hw, fy + 1.45, (z0 + z1) * 0.5), Vector3(0.02, 0.75, (z1 - z0) - 0.6), Color(0.08, 0.1, 0.12)))   # windows
				vis.append(K.bx(Vector3(sx * hw, fy + 0.35, (z0 + z1) * 0.5), Vector3(0.025, 0.18, z1 - z0), band))
		vis.append(K.bx(Vector3(0, fy - 0.15, 0), Vector3(CAR_W, 0.3, CAR_L), Color(0.3, 0.3, 0.32)))
		vis.append(K.bx(Vector3(0, ry + 0.1, 0), Vector3(CAR_W, 0.2, CAR_L), silver))
		for e in [-1.0, 1.0]: vis.append(K.bx(Vector3(0, (fy + ry) * 0.5, e * (hl - 0.05)), Vector3(CAR_W, ry - fy, 0.1), silver))
		vis.append(K.bx(Vector3(0, 0.5, 0), Vector3(2.4, 0.7, CAR_L - 3.0), Color(0.12, 0.12, 0.13)))           # bogies/underframe
		for sx in [-1.0, 1.0]:                                                                                  # benches
			for zc in [-hl * 0.5 - 0.6, 0.0, hl * 0.5 + 0.6]:
				vis.append(K.bx(Vector3(sx * (hw - 0.35), fy + 0.25, zc), Vector3(0.5, 0.5, 3.0), Color(0.3, 0.45, 0.65)))
		var doors := []; var dnodes := []
		for sx in [-1.0, 1.0]:
			for dc in DOORS:
				for half in [-1.0, 1.0]:
					var c := Vector3(sx * (hw - 0.05), (fy + ry) * 0.5, dc + half * DOOR_W * 0.25)
					var sh := BoxShape3D.new(); sh.size = Vector3(0.08, ry - fy, DOOR_W * 0.5)
					var o := b.create_shape_owner(b); b.shape_owner_add_shape(o, sh); b.shape_owner_set_transform(o, Transform3D(Basis(), c))
					doors.append(o)
					if not headless:
						var dm := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = sh.size; dm.mesh = bm
						dm.material_override = K.mat("steel"); dm.position = c; dm.set_meta("closed", c); dm.set_meta("slide", half * DOOR_W * 0.5)
						dm.visibility_range_end = VIS; b.add_child(dm); dnodes.append(dm)
		if not headless:
			K.mesh_node(b, vis, "steel", true, VIS)
			K.mesh_node(b, [K.bx(Vector3(0, ry - 0.08, 0), Vector3(0.5, 0.06, CAR_L - 2.0), Color(1.0, 0.97, 0.9))], "neon", false, VIS)
			var cl := OmniLight3D.new(); cl.position = Vector3(0, ry - 0.3, 0); cl.omni_range = 11.0; cl.light_energy = 1.2   # (the car's own
			cl.light_color = Color(1.0, 0.97, 0.9); cl.shadow_enabled = false                                                   #  light: the
			cl.distance_fade_enabled = true; cl.distance_fade_begin = 60.0; cl.distance_fade_length = 20.0; b.add_child(cl)   #  tunnel's dark)
			if k == 0 or k == CARS - 1:
				for e in [-1.0, 1.0]:
					K.mesh_node(b, [K.bx(Vector3(0, 0.9, e * (hl + 0.02)), Vector3(2.0, 0.2, 0.05), Color(1.0, 0.95, 0.8))], "neon", false, VIS)
		cars.append(b); _door_shapes.append(doors); _door_nodes.append(dnodes)

var _tick := 0
var _board_t := 0.0
func _physics_process(dt: float) -> void:
	_tick += 1
	if not K.frozen and _tick % K.mover_every(cars[1] if cars.size() > 1 else self) == 0: _apply(K.now())
	_board_t -= dt
	if _board_t <= 0.0:
		_board_t = 0.5
		var t := K.now()
		for i in _boards.size():
			var w := next_at(i, t)
			(_boards[i] as Label3D).text = "TRAIN NOW BOARDING" if w <= 0.0 else "next train  %d:%02d" % [int(w) / 60, int(w) % 60]

## every car's pose (+ the doors) at clock t
func _apply(t: float) -> void:
	var S := state(t)
	for k in cars.size():
		var sc: float = S.s + (k - (CARS - 1) * 0.5) * (CAR_L + CAR_GAP)
		K.kin_move(cars[k], car_xf(sc))
	if S.doors != doors_open:
		doors_open = S.doors
		for k in cars.size():
			var b: AnimatableBody3D = cars[k]
			for o in _door_shapes[k]: b.shape_owner_set_disabled(o, doors_open)
			for dm in _door_nodes[k]:
				var c: Vector3 = dm.get_meta("closed")
				dm.position = c + (Vector3(0, 0, dm.get_meta("slide")) if doors_open else Vector3.ZERO)

## a car whose centre is at arc sc: the chord between its bogies (±0.4 L) — local −Z = toward +s
func car_xf(sc: float) -> Transform3D:
	var f: Vector3 = at(sc + CAR_L * 0.4)[0]; var r: Vector3 = at(sc - CAR_L * 0.4)[0]
	var fwd := (f - r).normalized()
	var x := Vector3.UP.cross(-fwd).normalized(); var y := (-fwd).cross(x).normalized()
	return Transform3D(Basis(x, y, -fwd), (f + r) * 0.5)

## UNDERGROUND LIGHT: the world's environment lights everything from the SKY (ambient + reflections) and fogs it — down
## here that washed the tunnel out white and the silver cars mirrored the sky. While you're below ground
## (destinations.gd: feet under UNDER_Y in a real city's slot) the environment swaps to: no fog, a dim neutral ambient,
## no sky reflections — the platform's strip lights + 2 lamps do the lighting. Restored exactly on the way up.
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
	var lb := Label3D.new(); lb.text = t; lb.pixel_size = 0.01; lb.font_size = size; lb.outline_size = 8; lb.modulate = col
	lb.visibility_range_end = VIS
	return lb

func describe() -> Dictionary:
	var d := {"length": snappedf(length, 0.1), "period": snappedf(period, 0.1), "min_radius": snappedf(min_radius(), 0.1),
		"shapes": body.get_shape_owners().size() if body else 0, "stations": []}
	for st in stations: d.stations.append({"city": st.city, "name": st.name, "s": snappedf(st.s, 0.1), "side": st.side})
	d.merge(stats)
	return d

extends Node3D
## SKY LANES — the PAD NETWORK (Lumen 11-01; Zeke 10-31 "flying cars exist but are RARE — for the rich", 11-01 "7 flying
## cars, different models, web-able, on a LOOP like the crane/train: land on a pad, sit ~20 s, fly over Lumen, land on a
## DIFFERENT pad"). A child of BigCity (City-local frame: +Z toward the temple, +X east).
##   PADS     8 landing pads on rich rooftops (Glasshouse Heights boxes + glass rounds, one on Lumen Avenue's core)
##   ROUTE    one closed tour pad 0 → 1 → … → 7 → 0. Each LEG: straight up off the pad, a climbing transition out to a
##            cruise height FITTED clear of every tower / bridge / the donut ring (+ CAR_R), straight over the city,
##            descend, straight down onto the next pad. Legs cruise on 3 altitude layers (crossing legs never share one).
##   CARS     7, each a DIFFERENT CC-BY model (props/flycars, SOURCES.md), all on the same tour, spaced lap/7 apart in time:
##            sit DWELL s on a pad, fly the leg, sit on the next pad… ⇒ a pad is never booked by two cars (the gap between
##            two cars at one pad is lap/7 − DWELL − the vertical legs ≥ MIN_GAP — planned + checked here and in CB13e)
## DETERMINISTIC + SERVER-AUTHORITATIVE WITH NO TRAFFIC: a car's pose is a pure function of the shared mover clock
## (CityKit.now() — the cranes/wheel/train use the same one), so every peer + the server agree and nothing is sent.
## WEB-ABLE (Zeke 11-01 "hitch a ride"): each car is an AnimatableBody3D (SKY_CAR layer, two boxes) moved by kin_move every
## physics step BEFORE the players' rigs (priority −50) — a web sticks to it and RIDES it (web_sling._follow_anchors,
## w.avel: the rope works relative to the car, so it carries you like the crane hook / the train). The car is kinematic:
## nothing a player does moves it, and people's bodies pass through it (you ride the STRAND, never the hull: a hull shoving
## a swinging rider launched him + snapped the line). Online the stick is sent as "car:K" + a car-local point (powers.gd): the server checks
## it against ITS OWN clock pose of car K (reach + the point is on that car), every peer draws the strand to its own pose.
## RENDER (clients only — the headless server builds the bodies, no visuals): NEAR (≤ NEAR_END m) the real PBR model
## (≤ 14k tris, auto LODs), FAR (to VIS m) a 1-surface vertex-colour copy (~1.2k tris), nothing beyond; no shadows.
const Kit := preload("res://scripts/city_kit.gd")
const MAX_CARS := 8
const SPEED := 22.0                 ## m/s cruise (~80 km/h)
const VERT := 2.5                   ## m/s at touchdown / lift-off
const VERT_MAX := 6.0               ## m/s the fastest straight up / down
const ACC := 2.5                    ## m/s² — slows into a pad, speeds up out of it
const DWELL := 20.0                 ## s parked on a pad (Zeke: "sit ~20 s")
const HOP := 8.0                    ## m straight up off / down onto a pad before the transition
const SLOPE := 0.6                  ## climb / descent transition (rise per metre)
const CAR_R := 3.0                  ## m — the car's bounding sphere (CB13 sweeps this along every leg)
const MIN_GAP := 6.0                ## s — a pad is empty at least this long between two cars
const VIS := 300.0                  ## m — nothing drawn further out (a 5 m car is ~2 px there in the headset)
const NEAR_END := 70.0              ## m — the real model nearer than this, the vertex-colour copy beyond
const STEP := 1.0                   ## m between baked leg samples
const TURN_ACC := 3.0               ## m/s² — the most a corner of a leg turns the car's velocity (fillet radius v²/a): a sharp
                                    ## corner swung a webbed rider round the car on his short rope and snapped it (11-01)
## the fleet: model (props/flycars/<m>.glb + <m>_far.glb) → [width, length, height] m (world_objects/flycars/build_flycars.py)
const MODELS := {"skyliner": [3.03, 5.6, 1.56], "airspeeder": [3.88, 4.6, 1.03], "atra": [1.88, 5.4, 1.57], "glider": [2.6, 5.2, 1.12],
	"raven": [1.94, 4.9, 1.13], "wedge": [2.89, 4.6, 1.36], "davis": [2.63, 5.0, 1.7]}
const FLEET := ["skyliner", "airspeeder", "atra", "glider", "raven", "wedge", "davis"]
## the pads, in TOUR order (wanted rooftop centres, City-local x/z; the nearest suitable tower is used): Lumen Avenue's
## core → the Heights east → far north-east → far north → west → centre → west → east (every leg ≥ ~80 m)
const PAD_WANT := [Vector2(-18.75, 15.0), Vector2(56.25, -133.0), Vector2(93.75, -244.0), Vector2(-18.75, -281.0),
	Vector2(-56.25, -207.0), Vector2(18.75, -170.0), Vector2(-56.25, -133.0), Vector2(93.75, -133.0)]
const PAD_SHAPES := ["box", "round"]   ## flat roofs (a round's lit crown is the deck's base)

static var current: Node3D          ## the live network (powers.gd: a web on "car:K" is checked / drawn against it)

var pads: Array = []                ## [{top (City-local), r, tower}]
var legs: Array = []                ## [{from, to, pts, tt (s from the leg's lift-off), dur, yaw, cruise_y, pitch, len}]
var lap := 0.0                      ## s — one whole tour (every pad's dwell + every leg)
var starts := PackedFloat32Array()  ## s into the lap when the dwell on legs[i].from begins
var cars: Array = []                ## [{model, off (s), body}]
var conflicts: Array = []           ## planning misses (tests)
var hold_t := -1.0                  ## ≥ 0: every car frozen at this clock time (stills)
var _obs: Array = []                ## AABBs (City-local)
var _donut := {}
var _kit: Kit
var _tick := 0
var placed_t := 0.0                 ## the clock time the cars were last placed at (tests: kinematic = exactly the clock pose)

func build(big: Node3D, all_towers: Array) -> void:
	current = self
	process_physics_priority = -50                        # move BEFORE the players' rigs step their webs (as the crane)
	_obstacles(big, all_towers)
	_kit = Kit.new(self, "SkyPads", "metal"); _kit.vis_end = 300.0     # (per-pad cells: a pad on a 120 m roof isn't drawn from across the city — 11-01 Kowloon street A/B)
	var used := []
	for w in PAD_WANT: _pick_pad(all_towers, w, used)
	_kit.flush()
	if pads.size() >= 2:
		for i in pads.size(): _leg(i, (i + 1) % pads.size())
	_schedule()
	_build_cars()

# ---------------------------------------------------------------- obstacles
func _obstacles(big: Node3D, all_towers: Array) -> void:
	for t in all_towers:
		var c: Vector3 = t.c; var s: Vector3 = t.s
		var shape: String = t.get("shape", "box")
		if shape == "donut": continue                                     # the ring is checked as a ring (below)
		var extra := 2.0 + (14.5 if shape == "stepped" else 0.0) + float(t.get("pent", 0.0))   # spires / plant rooms / crowns
		_obs.append({"box": AABB(Vector3(c.x - s.x * 0.5, c.y, c.z - s.z * 0.5), Vector3(s.x, s.y + extra, s.z)), "t": t})
	for b in big.bridges:
		_obs.append({"box": AABB(b.at - b.size * 0.5, b.size), "t": null})
	var core = big.get_parent()
	if core and "SKY_BRIDGES" in core:
		for sb in core.SKY_BRIDGES: _obs.append({"box": AABB(Vector3(-10.75, sb[1] - 1.2, sb[0] - 1.6), Vector3(21.5, 2.4, 3.2)), "t": null})
	var dn: Dictionary = big.features.get("donut", {})
	if not dn.is_empty():
		var at: Vector3 = Vector3(dn.centre.x, 0, dn.centre.z)
		_obs.append({"box": AABB(at - Vector3(13, 0, 13), Vector3(26, dn.base_h + 1.0, 26)), "t": null})
		_donut = dn

## is a sphere of radius r at p (City-local) clear of every planned obstacle? (skip = towers / pad indices to ignore;
## obs = a pre-filtered list, default all)
func clear_at(p: Vector3, r: float, skip := [], obs = null) -> bool:
	for o in (_obs if obs == null else obs):
		if _skipped(o, skip): continue
		if (o.box as AABB).grow(r).has_point(p): return false
	return not _donut_hit(p, r)

static func _skipped(o: Dictionary, skip: Array) -> bool:
	return (o.t != null and o.t in skip) or (o.has("pad") and o.pad in skip)

func _donut_hit(p: Vector3, r := CAR_R) -> bool:
	if _donut.is_empty(): return false
	var d: Vector3 = p - _donut.centre
	if abs(d.z) >= _donut.depth * 0.5 + r: return false
	var q := Vector2(d.x, d.y).length()
	return q > _donut.r_in - r and q < _donut.r_out + r

# ---------------------------------------------------------------- pads
## the flat-roofed tower (box without a plant room / glass round; roof 50–130 m, ≥ 16 m across) nearest `want`
func _pick_pad(all_towers: Array, want: Vector2, used: Array) -> void:
	var best = null; var bd := INF
	for t in all_towers:
		if not (String(t.get("shape", "box")) in PAD_SHAPES) or t.has("pent") or t in used: continue
		if t.s.y < 50.0 or t.s.y > 130.0 or minf(t.s.x, t.s.z) < 16.0: continue
		var d := Vector2(t.c.x, t.c.z).distance_to(want)
		if d < bd: bd = d; best = t
	if best == null or bd > 40.0: conflicts.append("no pad tower near %s" % want); return
	used.append(best)
	var top: Vector3 = best.c + Vector3(0, best.s.y + 0.5, 0)
	var r := minf(6.0, minf(best.s.x, best.s.z) * 0.5 - 1.5)
	pads.append({"top": top, "r": r, "tower": best})
	# its AIRSPACE (a parked car + the column it lands down) is an obstacle for every other leg — 11-01 CB13f: a leg cruised
	# 5 m over a deck, through the car parked there (legs to / from this pad skip it with its tower)
	# (… and tall enough — deck + HOP + 14 m — that a leg crossing over it passes above the cars coming down onto it: 11-01 two
	#  cars 7.8 m apart over pad 1, a through-leg on the same altitude layer as the descent)
	_obs.append({"box": AABB(top - Vector3(r + 1.0, 0.5, r + 1.0), Vector3(2.0 * r + 2.0, HOP + 14.0, 2.0 * r + 2.0)), "t": null, "pad": pads.size() - 1})
	_kit.cyl(top - Vector3(0, 0.25, 0), r, 0.5, Color(0.2, 0.22, 0.26, 0.0), "concrete", true, false, -1.0)          # the deck (you can land on it; dark so the lit rim + H read)
	var segs := 24
	for i in segs:                                                                              # the lit rim
		var a := TAU * (i + 0.5) / segs
		_kit.box(top + Vector3(cos(a) * (r - 0.25), 0.03, sin(a) * (r - 0.25)), Vector3(0.18, 0.06, 2.0 * r * sin(PI / segs) * 0.7),
			Color(0.3, 0.95, 1.0), "neon", false, Basis(Vector3.UP, -a), false, -1.0)
	for s in [-1.0, 1.0]: _kit.box(top + Vector3(s * 1.1, 0.02, 0), Vector3(0.35, 0.04, 3.2), Color(1.0, 0.85, 0.35), "neon", false, Basis(), false, -1.0)   # the H
	_kit.box(top + Vector3(0, 0.02, 0), Vector3(1.9, 0.04, 0.35), Color(1.0, 0.85, 0.35), "neon", false, Basis(), false, -1.0)
	for k in 4:                                                                                 # corner beacons
		var a := TAU * (k + 0.5) / 4.0
		_kit.box(top + Vector3(cos(a) * (r + 0.3), 0.35, sin(a) * (r + 0.3)), Vector3(0.25, 0.7, 0.25), Color(1.0, 0.2, 0.25), "neon", false, Basis(), false, -1.0)

# ---------------------------------------------------------------- legs
## pad a → pad b: up HOP, a SLOPE transition to the cruise height, straight across, down; cruise height = the lowest on
## this leg's altitude layer that clears every obstacle along the straight line (+ CAR_R); then every sample is checked
## (the transitions too) — a blocked transition gets steeper (at worst straight up / down), a blocked leg climbs higher
func _leg(a: int, b: int) -> void:
	var A: Vector3 = pads[a].top; var B: Vector3 = pads[b].top
	var flat := Vector3(B.x - A.x, 0, B.z - A.z); var D := flat.length(); var dir := flat / maxf(D, 0.01)
	var skip := [pads[a].tower, pads[b].tower, a, b]           # (their towers + their own airspace)
	var line := PackedVector3Array()
	for i in int(ceil(D / STEP)) + 1: line.append(A.lerp(B, minf(1.0, i * STEP / maxf(D, 0.01))))
	var lo := maxf(A.y, B.y) + HOP + 6.0 + 5.0 * float(legs.size() % 3)     # altitude layers 0 / +5 / +10 m
	var Y := _fit_height(line, lo, 200.0, skip)
	var pts := PackedVector3Array()
	var area := AABB(A, Vector3.ZERO).expand(B).grow(CAR_R + 2.0); area.size.y = 1000.0; area.position.y = -10.0
	var near := []
	for o in _obs: if (o.box as AABB).intersects(area) and not (o.has("pad") and (o.pad == a or o.pad == b)): near.append(o)
	var tries := 0
	while Y > 0.0 and tries < 12:
		tries += 1
		var ok := false
		for slope in [SLOPE, 1.5, 1000.0]:                 # (1000 = straight up / down)
			var la := clampf((Y - A.y - HOP) / slope, 0.0, D * 0.4); var lb := clampf((Y - B.y - HOP) / slope, 0.0, D * 0.4)
			var corners := [A, Vector3(A.x, Y - la * slope, A.z), A + dir * la + Vector3(0, Y - A.y, 0),
				B - dir * lb + Vector3(0, Y - B.y, 0), Vector3(B.x, Y - lb * slope, B.z), B]
			pts = _smooth(corners)
			if _leg_bad(pts, a, b, near) == 0: ok = true; break
		if ok: break
		Y = _fit_height(line, Y + 2.0, 200.0, skip)
	if tries >= 12: Y = -1.0
	if Y < 0.0: conflicts.append("leg %d→%d: no clear cruise height" % [a, b]); return
	# time along it: v = min(cruise, √(VERT² + 2·ACC·d)) with d to the nearer end; straight up/down capped at VERT_MAX
	var n := pts.size()
	var dist := PackedFloat32Array(); dist.resize(n); dist[0] = 0.0
	for i in range(1, n): dist[i] = dist[i - 1] + pts[i].distance_to(pts[i - 1])
	var L := dist[n - 1]
	var vel := PackedFloat32Array(); vel.resize(n)
	for i in n:
		var v := minf(SPEED, sqrt(VERT * VERT + 2.0 * ACC * minf(dist[i], L - dist[i])))
		var j := maxi(i, 1)
		if Vector2(pts[j].x - pts[j - 1].x, pts[j].z - pts[j - 1].z).length() < 0.05: v = minf(v, VERT_MAX)
		vel[i] = v
	var tt := PackedFloat32Array(); tt.resize(n); tt[0] = 0.0
	for i in range(1, n): tt[i] = tt[i - 1] + (dist[i] - dist[i - 1]) / maxf(0.5 * (vel[i] + vel[i - 1]), 0.3)
	# nose-down while speeding up, nose-up while slowing (a few degrees: it reads as thrust, not as a drawn line)
	var pitch := PackedFloat32Array(); pitch.resize(n)
	for i in n:
		var j := mini(i + 2, n - 1); var k := maxi(i - 2, 0)
		var dv := (vel[j] - vel[k]) / maxf(tt[j] - tt[k], 1e-3)
		var horiz := Vector2(pts[j].x - pts[k].x, pts[j].z - pts[k].z).length() > 0.1
		pitch[i] = clampf(-dv * 0.035, -0.09, 0.09) if horiz else 0.0
	legs.append({"from": a, "to": b, "pts": pts, "tt": tt, "dur": tt[n - 1], "yaw": atan2(-dir.x, -dir.z), "cruise_y": Y, "pitch": pitch, "len": L})

## corners → samples every STEP m with every corner ROUNDED (a quadratic Bézier fillet of radius v²/TURN_ACC at the speed
## the car has there, ≤ 45 % of either side) — the velocity never turns abruptly, so a rider on a web isn't whipped round
static func _smooth(corners: Array) -> PackedVector3Array:
	var n := corners.size()
	var dist := [0.0]
	for i in range(1, n): dist.append(float(dist[i - 1]) + (corners[i] as Vector3).distance_to(corners[i - 1]))
	var L: float = dist[n - 1]
	var out := PackedVector3Array(); out.append(corners[0])
	var cur: Vector3 = corners[0]
	for i in range(1, n - 1):
		var a: Vector3 = corners[i - 1]; var v: Vector3 = corners[i]; var b: Vector3 = corners[i + 1]
		var din := v - a; var dout := b - v
		if din.length() < 0.01 or dout.length() < 0.01: continue
		var d_end := minf(float(dist[i]), L - float(dist[i]))
		var spd := minf(SPEED, sqrt(VERT * VERT + 2.0 * ACC * d_end))
		var r := minf(spd * spd / TURN_ACC, minf(din.length(), dout.length()) * 0.45)
		var p0 := v - din.normalized() * r; var p2 := v + dout.normalized() * r
		_line_to(out, cur, p0)
		var k := int(ceil(r * 1.6 / STEP))
		for j in range(1, k + 1):
			var u := float(j) / k
			out.append(p0.lerp(v, u).lerp(v.lerp(p2, u), u))
		cur = p2
	_line_to(out, cur, corners[n - 1])
	return out

static func _line_to(out: PackedVector3Array, from: Vector3, to: Vector3) -> void:
	var k := int(ceil(from.distance_to(to) / STEP))
	for j in range(1, k + 1): out.append(from.lerp(to, float(j) / k))

## corners → samples every STEP m (straight segments)
static func _polyline(corners: Array) -> PackedVector3Array:
	var out := PackedVector3Array(); out.append(corners[0])
	for i in range(1, corners.size()):
		var p0: Vector3 = corners[i - 1]; var p1: Vector3 = corners[i]
		var k := int(ceil(p0.distance_to(p1) / STEP))
		for j in range(1, k + 1): out.append(p0.lerp(p1, float(j) / k))
	return out

## samples of a leg inside an obstacle (+ CAR_R). The two pads' own towers only count away from their pad column
## (the car sits ON those roofs at the ends)
func _leg_bad(pts: PackedVector3Array, a: int, b: int, near: Array) -> int:
	var bad := 0
	for p in pts:
		var skip := []
		for pi in [a, b]:
			var pd: Dictionary = pads[pi]
			if Vector2(p.x - pd.top.x, p.z - pd.top.z).length() < pd.r and p.y < pd.top.y + HOP + 0.5: skip.append(pd.tower)
		if not clear_at(p, CAR_R if skip.is_empty() else 0.5, skip, near): bad += 1
	return bad

## the lowest cruise height in [lo, hi] (2 m steps) at which a level path through these (x, z) samples clears every
## obstacle by CAR_R: each sample's blocked height intervals are gathered ONCE (the obstacles over it), then the
## candidate heights are tested against them (≈ 1 ms, not a sphere test per height). −1 = none.
func _fit_height(pts: PackedVector3Array, lo: float, hi: float, skip: Array) -> float:
	var ivs := []                                         # [lo, hi] blocked heights over any sample
	var area := AABB(pts[0], Vector3.ZERO)
	for p in pts: area = area.expand(p)
	area = area.grow(CAR_R + 1.0); area.position.y = -10.0; area.size.y = 1000.0
	for o in _obs:
		if _skipped(o, skip): continue
		if not (o.box as AABB).intersects(area): continue
		var g: AABB = (o.box as AABB).grow(CAR_R)
		for p in pts:
			if p.x > g.position.x and p.x < g.end.x and p.z > g.position.z and p.z < g.end.z: ivs.append(Vector2(g.position.y, g.end.y)); break
	var y := ceilf(lo)
	while y <= hi:
		var ok := true
		for iv in ivs:
			if y > iv.x and y < iv.y: ok = false; break
		if ok and not _donut.is_empty():
			for p in pts:
				if _donut_hit(Vector3(p.x, y, p.z)): ok = false; break
		if ok: return y
		y += 2.0
	return -1.0

# ---------------------------------------------------------------- the timetable
## one lap = Σ (DWELL on pad i + leg i). Car k runs the same lap shifted by k·lap/N — so two cars meet a pad lap/N apart:
## the pad's busy window (the dwell + the straight-down/up columns) must be ≥ MIN_GAP shorter than that
func _schedule() -> void:
	starts.resize(legs.size()); lap = 0.0
	for i in legs.size():
		starts[i] = lap; lap += DWELL + float(legs[i].dur)
	if legs.size() != pads.size(): return
	var n := mini(FLEET.size(), MAX_CARS)
	for k in n: cars.append({"model": FLEET[k], "off": float(k) * lap / n, "body": null})
	var worst := INF
	for i in legs.size():
		var busy := DWELL + column_s(i, true) + column_s((i - 1 + legs.size()) % legs.size(), false)
		worst = minf(worst, lap / n - busy)
	if worst < MIN_GAP: conflicts.append("pads double-booked: gap %.1f s < %.1f s" % [worst, MIN_GAP])

## seconds a leg spends in a pad's column (inside the pad radius + CAR_R, under top + HOP + CAR_R): out = after lift-off
## from its pad, else before landing on its next one
func column_s(li: int, out: bool) -> float:
	var lg: Dictionary = legs[li]; var pts: PackedVector3Array = lg.pts; var tt: PackedFloat32Array = lg.tt
	var pd: Dictionary = pads[lg.from if out else lg.to]
	var s := 0.0
	for i in range(1, pts.size()):
		var p := pts[i]
		if Vector2(p.x - pd.top.x, p.z - pd.top.z).length() < pd.r + CAR_R and p.y < pd.top.y + HOP + CAR_R: s += tt[i] - tt[i - 1]
	return s

## where in the lap → [leg i, s since its dwell began]
func _lap_at(u: float) -> Array:
	var lo := 0; var hi := legs.size()
	while hi - lo > 1:
		var m := (lo + hi) >> 1
		if starts[m] <= u: lo = m
		else: hi = m
	return [lo, u - starts[lo]]

# ---------------------------------------------------------------- poses
## car k's pose at clock t (City-local): parked on pad legs[i].from for DWELL s (turning to the next heading), then leg i
func pose(k: int, t: float) -> Transform3D:
	if legs.is_empty() or k >= cars.size(): return Transform3D()
	var at: Array = _lap_at(fposmod(t + float(cars[k].off), lap)); var i: int = at[0]; var s: float = at[1]
	var lg: Dictionary = legs[i]
	if s < DWELL:
		var y_in: float = legs[(i - 1 + legs.size()) % legs.size()].yaw
		return Transform3D(Basis(Vector3.UP, lerp_angle(y_in, lg.yaw, smoothstep(0.25, 0.75, s / DWELL))), pads[lg.from].top)
	return leg_pose(i, s - DWELL)

## the pose s seconds after lift-off on leg i
func leg_pose(i: int, s: float) -> Transform3D:
	var lg: Dictionary = legs[i]; var tt: PackedFloat32Array = lg.tt; var pts: PackedVector3Array = lg.pts
	var n := pts.size()
	if s >= tt[n - 1]: return Transform3D(Basis(Vector3.UP, lg.yaw), pts[n - 1])
	var lo := 0; var hi := n - 1
	while hi - lo > 1:
		var m := (lo + hi) >> 1
		if tt[m] <= s: lo = m
		else: hi = m
	var f := clampf((s - tt[lo]) / maxf(tt[lo + 1] - tt[lo], 1e-4), 0.0, 1.0)
	var pitch: PackedFloat32Array = lg.pitch
	return Transform3D(Basis(Vector3.UP, lg.yaw) * Basis(Vector3.RIGHT, lerpf(pitch[lo], pitch[lo + 1], f)), pts[lo].lerp(pts[lo + 1], f))

## (powers.gd) car k's world transform at clock t (default now) — what the server checks a web stick against, what peers draw to
func car_world(k: int, t := INF) -> Transform3D:
	return global_transform * pose(k, Kit.now() if t == INF else t)

## which pad car k is parked on at clock t (−1 = in the air) — tests, stills
func parked_on(k: int, t: float) -> int:
	var at: Array = _lap_at(fposmod(t + float(cars[k].off), lap))
	return int(legs[at[0]].from) if float(at[1]) < DWELL else -1

## seconds into car k's lap at clock t → [leg, s since its dwell began] — tests, stills
func phase_of(k: int, t: float) -> Array:
	return _lap_at(fposmod(t + float(cars[k].off), lap))

# ---------------------------------------------------------------- the cars (bodies everywhere, visuals on clients)
func _build_cars() -> void:
	var headless := DisplayServer.get_name() == "headless"
	for k in cars.size():
		var m: String = cars[k].model; var dim: Array = MODELS[m]
		var w: float = dim[0]; var L: float = dim[1]; var h: float = dim[2]
		var b := AnimatableBody3D.new(); b.name = "FlyCar%d_%s" % [k, m]; b.sync_to_physics = true
		b.collision_layer = Layers.SKY_CAR; b.collision_mask = 0          # (webs + props hit it; people's bodies pass through — layers.gd)
		b.set_meta("surface", "metal"); b.set_meta("city", true); b.set_meta("mover", true); b.set_meta("flycar", k)
		add_child(b)
		Kit.body_box(b, Vector3(0, h * 0.32, 0), Vector3(w * 0.8, h * 0.5, L * 0.92))           # the hull
		Kit.body_box(b, Vector3(0, h * 0.72, L * 0.04), Vector3(minf(w * 0.6, 1.6), h * 0.5, L * 0.5))   # the cabin
		cars[k].body = b
		if headless: continue
		for p in ["res://props/flycars/%s.glb" % m, "res://props/flycars/%s_far.glb" % m]:
			if ResourceLoader.exists(p) and not _loading.has(p):
				_loading[p] = false                          # queued: _process requests them ONE at a time
	_far_mat = Kit.mat("car") if not headless else null
	set_process(not _loading.is_empty())
	_place(true)

## the models load on a worker thread (14 GLBs: no hitch at the city build — the bodies, which webs need, exist at once);
## each car gets its looks when its two files are in. ONE load in flight at a time, started only while LoadGate is open
## (client-watchdog-1102: 14 at once during the first frame's pipeline compiles — the 11-02 boot deadlock, load_gate.gd)
var _loading := {}                  ## res path → true while loading, false while queued
var _far_mat: Material
func _process(_d: float) -> void:
	for p in _loading.keys():
		if not _loading[p]: continue
		var st := ResourceLoader.load_threaded_get_status(p)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
		_loading.erase(p)
		if st != ResourceLoader.THREAD_LOAD_LOADED: continue
		var ps := ResourceLoader.load_threaded_get(p) as PackedScene
		if ps == null: continue
		var far: bool = str(p).ends_with("_far.glb")
		for c in cars:
			if str(p).get_file().get_basename() != (c.model + ("_far" if far else "")): continue
			_dress(c.body, ps, far)
	if LoadGate.open():
		for p in _loading.keys():
			if not _loading[p]: ResourceLoader.load_threaded_request(p); _loading[p] = true; break
	if _loading.is_empty(): set_process(false)

## a car's looks: NEAR the real PBR model (≤ NEAR_END m), FAR the vertex-colour copy (to VIS m); no shadows
func _dress(b: Node3D, ps: PackedScene, far: bool) -> void:
	if not far:
		var inst: Node3D = ps.instantiate()
		inst.name = "Near"; b.add_child(inst)
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			var g := mi as MeshInstance3D
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			g.visibility_range_end = NEAR_END; g.visibility_range_end_margin = 4.0
			Solid.decor(g)
		return
	var fs: Node = ps.instantiate()
	var fm: Mesh = null
	for mi in fs.find_children("*", "MeshInstance3D", true, false): fm = (mi as MeshInstance3D).mesh; break
	fs.free()
	if fm == null: return
	var f := MeshInstance3D.new(); f.mesh = fm; f.material_override = _far_mat; f.name = "Far"
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.visibility_range_begin = NEAR_END; f.visibility_range_begin_margin = 4.0
	f.visibility_range_end = VIS; f.visibility_range_end_margin = 10.0
	b.add_child(f); Solid.decor(f)

## (stills / tests) every car's looks are in
func dressed() -> bool: return _loading.is_empty()

func _physics_process(_d: float) -> void:
	_tick += 1
	if not Kit.frozen or hold_t >= 0.0: _place(false)

## every car to its pose now — EVERY tick on a client (7 two-box bodies: next to nothing; 11-01 a car stepped every 6th/30th
## tick by camera distance — Kit.mover_every — jerked a rider's anchor 1 m at a time and snapped the strand); the headless
## server's copies (nobody rides them; webs on cars are checked against the clock pose) only every few ticks
var _headless := DisplayServer.get_name() == "headless"
func _place(all: bool) -> void:
	var t := Kit.now() if hold_t < 0.0 else hold_t
	placed_t = t
	for k in cars.size():
		var b: AnimatableBody3D = cars[k].body
		if not all and hold_t < 0.0 and _headless and _tick % Kit.mover_every(b) != 0: continue
		Kit.kin_move(b, pose(k, t))

## for tests: pads, legs, cars, planning conflicts
func describe() -> Dictionary:
	var ls := []
	for lg in legs: ls.append({"from": lg.from, "to": lg.to, "len_m": snappedf(lg.len, 0.1), "fly_s": snappedf(lg.dur, 0.1), "cruise_y": lg.cruise_y})
	var ps := []
	for p in pads: ps.append({"top": (p.top as Vector3).round(), "r": p.r, "shape": p.tower.get("shape", "box")})
	var ms := []
	for c in cars: ms.append(c.model)
	return {"legs": ls, "pads": ps, "cars": cars.size(), "models": ms, "max_cars": MAX_CARS, "lap_s": snappedf(lap, 0.1), "conflicts": conflicts}

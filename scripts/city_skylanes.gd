extends Node3D
## SKY LANES (Lumen 11-01, Zeke 10-31: "flying cars exist but are RARE — for the rich"). A child of BigCity (City-local
## frame: +Z toward the temple, +X east). A few electric VTOL cars on FIXED lanes over Lumen + LANDING PADS on two rich
## towers of Glasshouse Heights (the north district):
##   AVENUE EXPRESS  a loop up and down the avenue canyon at the DONUT's hole height — both directions thread the hole
##   PAD LANES       a loop round a few Heights blocks from each pad: lift off, cruise, come back, land, sit DWELL s
## RARE: MAX_CARS for the whole city (city_big_test CB13 checks it), most views see 0–2.
## DETERMINISTIC + SERVER-AUTHORITATIVE WITH NO TRAFFIC: a car's pose is a pure function of the shared mover clock
## (CityKit.now() — the cranes/wheel/train use the same one), so every peer + the server agree and nothing is sent.
## PLANNING: each lane's cruise height is fitted at build time against every tower / sky bridge AABB (+ CLEAR m, spires
## counted), the donut's ring as a ring; CB13 then re-checks the whole path with real sphere casts on the colliders.
## RENDER (clients only — the headless server builds no car visuals): ONE merged car mesh, 2 MultiMeshes (paint +
## lights) = 2 draw calls for every car, ≤ MAX_CARS transforms a frame, no shadows, only cars within VIS m are drawn.
## Cars have no colliders (they never touch a player; a web can't stick to one).
const Kit := preload("res://scripts/city_kit.gd")
const MAX_CARS := 8
const SPEED := 22.0                 ## m/s cruise (~80 km/h)
const VERT := 3.0                   ## m/s straight down onto / up off a pad
const ACC := 2.5                    ## m/s² — slows into a pad, speeds up out of it
const DWELL := 25.0                 ## s parked on a pad
const CLEAR := 5.0                  ## m planned clearance round every obstacle box
const CAR_R := 3.0                  ## m — the car's bounding sphere (CB13 sweeps this along every lane)
const VIS := 300.0                  ## m — a 5 m car is ~2 px further out in the headset (11-01: 420 m drew all 4 from Kowloon street, +7k tris)
const TINTS := [Color(0.05, 0.06, 0.08), Color(0.9, 0.9, 0.93), Color(0.72, 0.58, 0.38), Color(0.5, 0.06, 0.1), Color(0.12, 0.2, 0.42)]   ## obsidian, pearl, champagne, wine, midnight
const STEP := 1.0                   ## m between baked lane samples
## Heights street grid (city_big.gd NX / NZ blocks are 25.5 m; the streets run between them)
const PAD_WANT := [Vector2(37.5, -150.0), Vector2(-37.5, -255.0)]

var lanes: Array = []               ## [{name, pts, yaw, bank, t, period, pad (sample index or -1), cruise_y}]
var pads: Array = []                ## [{top (City-local), r, tower}]
var cars: Array = []                ## [{lane, off (s)}]
var conflicts: Array = []           ## planning misses (tests)
var hold_t := -1.0                  ## ≥ 0: every car frozen at this clock time (stills)
var _obs: Array = []                ## AABBs (City-local)
var _donut := {}
var _kit: Kit
var _mm_paint: MultiMesh
var _mm_lit: MultiMesh
var _mi_paint: MultiMeshInstance3D
var _mi_lit: MultiMeshInstance3D

func build(big: Node3D, all_towers: Array) -> void:
	_obstacles(big, all_towers)
	_kit = Kit.new(self, "SkyPads", "metal"); _kit.vis_end = 480.0; _kit.cell = 4000.0; _kit.cell_origin = Vector3(-2000, 0, -2000)   # (both pads: one batch per material)
	var dn: Dictionary = big.features.get("donut", {})
	var y_a: float = dn.centre.y if not dn.is_empty() else 98.0
	# THE AVENUE EXPRESS: north at x +3, south at x −3, bulb turns in the open street past the last Heights row (z −300)
	# and over the arrival plaza (z +110); both legs pass through the donut's hole (r 16 round y_a, x 0)
	_lane("avenue_express", [Vector3(3, y_a, 96), Vector3(3, y_a, -298), Vector3(13, y_a, -307), Vector3(0, y_a, -316),
		Vector3(-13, y_a, -307), Vector3(-3, y_a, -298), Vector3(-3, y_a, 96), Vector3(-13, y_a, 108), Vector3(0, y_a, 120),
		Vector3(13, y_a, 108)], -1, [0.0, 0.5])
	# the PADS + their lanes
	var used := []
	for w in PAD_WANT: _pad_lane(big, w, used)
	_kit.flush()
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

## is a sphere of radius r at p (City-local) clear of every planned obstacle? (skip = a tower dict to ignore)
func clear_at(p: Vector3, r: float, skip = null) -> bool:
	for o in _obs:
		if skip != null and o.t == skip: continue
		if (o.box as AABB).grow(r).has_point(p): return false
	if not _donut.is_empty():
		var d: Vector3 = p - _donut.centre
		if abs(d.z) < _donut.depth * 0.5 + r:
			var q := Vector2(d.x, d.y).length()
			if q > _donut.r_in - r and q < _donut.r_out + r: return false
	return true

# ---------------------------------------------------------------- lanes
## corners (closed loop) → samples every STEP m with the horizontal corners rounded (quadratic Bézier fillets)
func _bake(corners: Array, fillet := 14.0) -> PackedVector3Array:
	var n := corners.size(); var out := PackedVector3Array()
	for i in n:
		var a: Vector3 = corners[(i - 1 + n) % n]; var v: Vector3 = corners[i]; var b: Vector3 = corners[(i + 1) % n]
		var din := v - a; var dout := b - v
		var horiz: bool = abs(din.y) < 0.01 and abs(dout.y) < 0.01
		var r := minf(fillet, minf(din.length(), dout.length()) * 0.5) if horiz else 0.0
		var p0 := v - din.normalized() * r; var p2 := v + dout.normalized() * r
		# the straight from the previous fillet's end to this one's start
		var start: Vector3 = out[out.size() - 1] if out.size() > 0 else p0
		if out.size() > 0:
			var L := start.distance_to(p0); var k := int(ceil(L / STEP))
			for j in range(1, k + 1): out.append(start.lerp(p0, float(j) / k))
		else: out.append(p0)
		if r > 0.0:
			var k2 := int(ceil(r * 1.6 / STEP))
			for j in range(1, k2 + 1):
				var u := float(j) / k2
				out.append(p0.lerp(v, u).lerp(v.lerp(p2, u), u))
	# close the loop back to the first sample
	var L2 := out[out.size() - 1].distance_to(out[0]); var k3 := int(ceil(L2 / STEP))
	var last := out[out.size() - 1]
	for j in range(1, k3): out.append(last.lerp(out[0], float(j) / k3))
	return out

## a lane from corners; pad_corner = the corner index of the pad (−1 none); offs = the cars on it (fractions of a lap)
func _lane(nm: String, corners: Array, pad_corner: int, offs: Array) -> Dictionary:
	var pts := _bake(corners)
	var n := pts.size()
	var pad := -1
	if pad_corner >= 0:
		var best := INF
		for i in n:
			var d: float = pts[i].distance_to(corners[pad_corner])
			if d < best: best = d; pad = i
	# yaw (heading, horizontal), the verticals keep their side's horizontal heading
	var yaw := PackedFloat32Array(); yaw.resize(n)
	var horiz := []
	for i in n:
		var d := pts[(i + 3) % n] - pts[(i - 3 + n) % n]; d.y = 0.0
		horiz.append(d.length() > 1.0)
		yaw[i] = atan2(-d.x, -d.z) if d.length() > 1.0 else 0.0
	for i in n:
		if horiz[i]: continue
		var dirn := -1 if (pad < 0 or _ring_dist(i, pad, n) <= 0) else 1      # before the pad: look back; after: look ahead
		var j := i
		for k in n:
			j = (j + dirn + n) % n
			if horiz[j]: break
		yaw[i] = yaw[j]
	# bank into the turns (v²κ/g, ≤ 22°)
	var bank := PackedFloat32Array(); bank.resize(n)
	for i in n:
		if not horiz[i]: continue
		var dy := wrapf(yaw[(i + 2) % n] - yaw[(i - 2 + n) % n], -PI, PI)
		bank[i] = clampf(atan(SPEED * SPEED * (dy / (4.0 * STEP)) / 9.8), -0.38, 0.38)
	# time along the lane: cruise, slowing into the pad (v² = VERT² + 2·ACC·d), straight down/up at VERT, DWELL on it
	var tt := PackedFloat32Array(); tt.resize(n + 1); tt[0] = 0.0
	for i in n:
		var ds: float = pts[i].distance_to(pts[(i + 1) % n])
		var v := SPEED
		if pad >= 0: v = minf(SPEED, sqrt(VERT * VERT + 2.0 * ACC * _path_dist(pts, i, pad)))
		if not horiz[i] or not horiz[(i + 1) % n]: v = VERT
		tt[i + 1] = tt[i] + ds / maxf(v, 0.5) + (DWELL if i == pad else 0.0)
	var cy := 0.0
	for c in corners: cy = maxf(cy, c.y)
	var ln := {"name": nm, "pts": pts, "yaw": yaw, "bank": bank, "t": tt, "period": tt[n], "pad": pad, "cruise_y": cy}
	lanes.append(ln)
	for o in offs:
		if cars.size() < MAX_CARS: cars.append({"lane": lanes.size() - 1, "off": float(o) * tt[n]})
	# planning check: every sample clear (the pad's own spur is checked against everything but its tower)
	var skip = pads[pads.size() - 1].tower if pad >= 0 and not pads.is_empty() else null
	var area := AABB(pts[0], Vector3.ZERO)
	for p in pts: area = area.expand(p)
	area = area.grow(CAR_R + 1.0)
	var near := []
	for o in _obs:
		if (skip == null or o.t != skip) and (o.box as AABB).intersects(area): near.append((o.box as AABB).grow(CAR_R))
	var bad := 0
	for i in n:
		var hit := _donut_hit(pts[i])
		for g in near:
			if hit: break
			hit = (g as AABB).has_point(pts[i])
		if hit: bad += 1
	if bad > 0: conflicts.append("%s: %d of %d samples inside an obstacle" % [nm, bad, n])
	return ln

static func _ring_dist(i: int, pad: int, n: int) -> int:
	var d := i - pad
	if d > n / 2: d -= n
	elif d < -n / 2: d += n
	return d

## metres along the loop between samples i and j (the shorter way)
static func _path_dist(pts: PackedVector3Array, i: int, j: int) -> float:
	return absf(float(_ring_dist(i, j, pts.size()))) * STEP

## a pad on the box tower (no plant room, roof 50–130 m) nearest `want`, and its lane: up off the pad, out to the street,
## round a loop of Heights blocks at a fitted cruise height, back in, down onto the pad
func _pad_lane(big: Node3D, want: Vector2, used: Array) -> void:
	var best = null; var bd := INF
	for t in big.towers:
		if t.shape != "box" or t.district != "north" or t.has("pent") or t in used: continue
		if t.s.y < 50.0 or t.s.y > 130.0 or minf(t.s.x, t.s.z) < 16.0: continue
		var d := Vector2(t.c.x, t.c.z).distance_to(want)
		if d < bd: bd = d; best = t
	if best == null: conflicts.append("no pad tower near %s" % want); return
	used.append(best)
	var top: Vector3 = best.c + Vector3(0, best.s.y + 0.5, 0)
	_pad(top, best)
	var bx: float = best.c.x; var bz: float = best.c.z
	# loop variants (east/west street first, then north/south): two blocks by one past the pad's own block
	for v in [[1.0, -1.0], [-1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
		var sx: float = v[0]; var sz: float = v[1]
		var ex := bx + sx * 18.75                        # the street beside the pad's block
		var fx := ex - sx * 37.5 * 2.0                   # two blocks across
		var fz := bz + sz * 18.5 + sz * 37.0              # one block on
		var nz := bz - sz * 18.5
		var loop := [Vector3(bx, 0, bz), Vector3(ex, 0, bz), Vector3(ex, 0, fz), Vector3(fx, 0, fz), Vector3(fx, 0, nz),
			Vector3(ex - sx * 4.0, 0, nz), Vector3(ex - sx * 4.0, 0, bz - sz * 3.0), Vector3(bx, 0, bz - sz * 3.0)]
		var Y := _fit_height(_bake(loop), top.y + 14.0, 172.0, best)
		if Y < 0.0: continue
		var corners := [Vector3(bx, top.y, bz)]
		for c in loop: corners.append(Vector3(c.x, Y, c.z))
		corners.append(Vector3(bx, Y, bz))
		var ln := _lane("pad_%d" % (pads.size() - 1), corners, 0, [0.0])
		ln["pad_top"] = top
		return
	conflicts.append("pad lane at %s: no clear cruise height" % Vector2(bx, bz))

## the lowest cruise height in [lo, hi] (2 m steps) at which a level path through these (x, z) samples clears every
## obstacle by CAR_R: each sample's blocked height intervals are gathered ONCE (the obstacles over it), then the
## candidate heights are tested against them (≈ 1 ms, not a sphere test per height). −1 = none.
func _fit_height(pts: PackedVector3Array, lo: float, hi: float, skip) -> float:
	var ivs := []                                         # [lo, hi] blocked heights over any sample
	var area := AABB(pts[0], Vector3.ZERO)
	for p in pts: area = area.expand(p)
	area = area.grow(CAR_R + 1.0); area.position.y = -10.0; area.size.y = 1000.0
	var near := []
	for o in _obs:
		if (skip == null or o.t != skip) and (o.box as AABB).intersects(area): near.append(o.box)
	for b in near:                                        # (each obstacle once: the first sample under it)
		var g: AABB = (b as AABB).grow(CAR_R)
		for p in pts:
			if p.x > g.position.x and p.x < g.end.x and p.z > g.position.z and p.z < g.end.z: ivs.append(Vector2(g.position.y, g.end.y)); break
	var dn_ok := func(y: float) -> bool:
		for p in pts:
			if _donut_hit(Vector3(p.x, y, p.z)): return false
		return true
	var y := ceilf(lo)
	while y <= hi:
		var ok := true
		for iv in ivs:
			if y > iv.x and y < iv.y: ok = false; break
		if ok and (_donut.is_empty() or dn_ok.call(y)): return y
		y += 2.0
	return -1.0

func _donut_hit(p: Vector3) -> bool:
	if _donut.is_empty(): return false
	var d: Vector3 = p - _donut.centre
	if abs(d.z) >= _donut.depth * 0.5 + CAR_R: return false
	var q := Vector2(d.x, d.y).length()
	return q > _donut.r_in - CAR_R and q < _donut.r_out + CAR_R

func _pad(top: Vector3, tower: Dictionary) -> void:
	var r := minf(6.0, minf(tower.s.x, tower.s.z) * 0.5 - 1.5)
	pads.append({"top": top, "r": r, "tower": tower})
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

# ---------------------------------------------------------------- poses
## the car's pose at time t on lane li (City-local; parked on its pad for DWELL s of every lap)
func pose(li: int, t: float) -> Transform3D:
	var ln: Dictionary = lanes[li]
	var tt: PackedFloat32Array = ln.t; var pts: PackedVector3Array = ln.pts; var n := pts.size()
	var u := fposmod(t, float(ln.period))
	var lo := 0; var hi := n
	while hi - lo > 1:
		var m := (lo + hi) >> 1
		if tt[m] <= u: lo = m
		else: hi = m
	var i := lo; var j := (lo + 1) % n
	var seg := tt[lo + 1] - tt[lo]
	var f := 0.0
	var yaw: float = ln.yaw[i]; var bank: float = ln.bank[i]
	if i == ln.pad:                                                                  # parked: turn round slowly on the pad
		var moving := seg - DWELL
		var td := u - tt[lo]
		if td < DWELL:
			var y_out: float = ln.yaw[(i + 4) % n]
			return Transform3D(Basis(Vector3.UP, lerp_angle(yaw, y_out, smoothstep(0.2, 0.8, td / DWELL))), pts[i])
		f = clampf((td - DWELL) / maxf(moving, 1e-4), 0.0, 1.0)
	else: f = clampf((u - tt[lo]) / maxf(seg, 1e-4), 0.0, 1.0)
	var p := pts[i].lerp(pts[j], f)
	yaw = lerp_angle(yaw, ln.yaw[j], f); bank = lerpf(bank, ln.bank[j], f)
	return Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, bank), p)

# ---------------------------------------------------------------- the cars (clients)
func _build_cars() -> void:
	if DisplayServer.get_name() == "headless" or cars.is_empty(): return
	# the car (−Z forward, 4.8 × 2.6 m): a smooth lozenge hull, a dark glass bubble canopy, four ducted fans (torus ducts
	# on struts, a lit ring inside each), skids; the light strips are a second mesh (unshaded neon)
	var P := Color.WHITE; var G := Color(0.04, 0.05, 0.07); var D := Color(0.14, 0.15, 0.17)
	var hull := CapsuleMesh.new(); hull.radius = 0.5; hull.height = 1.0; hull.radial_segments = 14; hull.rings = 3
	var bub := SphereMesh.new(); bub.radius = 0.5; bub.height = 1.0; bub.radial_segments = 14; bub.rings = 6
	var duct := TorusMesh.new(); duct.inner_radius = 0.36; duct.outer_radius = 0.5; duct.rings = 14; duct.ring_segments = 6
	var ring := TorusMesh.new(); ring.inner_radius = 0.33; ring.outer_radius = 0.37; ring.rings = 14; ring.ring_segments = 3
	var box := BoxMesh.new()
	var lie := Basis(Vector3.RIGHT, PI * 0.5)                                # capsule's long axis Y → Z
	var paint := []; var lit := []
	paint.append([hull, Transform3D(Basis.from_scale(Vector3(1.9, 0.62, 4.7)) * lie * Basis.from_scale(Vector3(1, 1, 1)), Vector3(0, 0.72, 0.0)), P])
	paint.append([bub, Transform3D(Basis.from_scale(Vector3(1.45, 0.72, 2.3)), Vector3(0, 1.02, 0.15)), G])
	paint.append([box, Transform3D(Basis.from_scale(Vector3(2.3, 0.08, 0.5)), Vector3(0, 0.98, 2.05)), P])           # rear wing
	for sx in [-1.0, 1.0]:
		paint.append([box, Transform3D(Basis.from_scale(Vector3(0.12, 0.2, 0.55)), Vector3(sx * 1.08, 1.12, 2.05)), P])   # wing fins
		for sz in [-1.0, 1.0]:
			var fc := Vector3(sx * 1.32, 0.62, sz * 1.5)
			paint.append([duct, Transform3D(Basis.from_scale(Vector3(1.0, 1.4, 1.0)), fc), D])
			paint.append([box, Transform3D(Basis.from_scale(Vector3(0.5, 0.1, 0.16)), fc - Vector3(sx * 0.5, 0, 0)), D])   # the strut
			lit.append([ring, Transform3D(Basis(), fc - Vector3(0, 0.06, 0)), Color(0.3, 0.85, 1.0)])
		paint.append([box, Transform3D(Basis.from_scale(Vector3(0.09, 0.07, 3.0)), Vector3(sx * 0.6, 0.1, 0.1)), D])     # skids
		for sz in [-1.0, 1.0]: paint.append([box, Transform3D(Basis.from_scale(Vector3(0.07, 0.34, 0.07)), Vector3(sx * 0.6, 0.28, sz * 0.9)), D])
		lit.append([box, Transform3D(Basis.from_scale(Vector3(0.03, 0.04, 3.4)), Vector3(sx * 0.93, 0.7, 0.1)), Color(0.35, 0.95, 1.0)])   # side lines
		lit.append([box, Transform3D(Basis.from_scale(Vector3(0.42, 0.06, 0.04)), Vector3(sx * 0.42, 0.78, -2.33)), Color(1.0, 0.98, 0.92)])   # head lights
	lit.append([box, Transform3D(Basis.from_scale(Vector3(2.1, 0.07, 0.04)), Vector3(0, 0.98, 2.31)), Color(1.0, 0.12, 0.2)])   # tail bar
	var pm := StandardMaterial3D.new(); pm.vertex_color_use_as_albedo = true; pm.metallic = 0.7; pm.roughness = 0.2
	pm.clearcoat_enabled = true; pm.clearcoat = 0.6; pm.clearcoat_roughness = 0.1
	_mm_paint = _mm(_merge(paint), pm); _mi_paint = get_child(get_child_count() - 1)
	_mm_lit = _mm(_merge(lit), Kit.mat("neon")); _mi_lit = get_child(get_child_count() - 1)
	for i in cars.size(): _mm_lit.set_instance_color(i, Color.WHITE)
	_update()

## primitive meshes [[mesh, xf, colour], …] → ONE ArrayMesh with vertex colours (a whole car = one draw per material)
static func _merge(parts: Array) -> ArrayMesh:
	var v := PackedVector3Array(); var nn := PackedVector3Array(); var c := PackedColorArray(); var idx := PackedInt32Array()
	for it in parts:
		var arr: Array = (it[0] as Mesh).surface_get_arrays(0)
		var xf: Transform3D = it[1]; var nb := xf.basis.inverse().transposed()
		var sv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var sn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var base := v.size()
		for i in sv.size(): v.append(xf * sv[i]); nn.append((nb * sn[i]).normalized()); c.append(it[2])
		for i in (arr[Mesh.ARRAY_INDEX] as PackedInt32Array): idx.append(base + i)
	var out := []; out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = v; out[Mesh.ARRAY_NORMAL] = nn; out[Mesh.ARRAY_COLOR] = c; out[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return m

func _mm(mesh: Mesh, m: Material) -> MultiMesh:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.mesh = mesh
	mm.instance_count = cars.size()
	mm.custom_aabb = AABB(Vector3(-400, 0, -650), Vector3(800, 250, 800))
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); Solid.decor(mi)
	return mm

func _process(_d: float) -> void:
	if _mm_paint: _update()

func _update() -> void:
	var t := Kit.now() if hold_t < 0.0 else hold_t
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var cam_l := to_local(cam.global_position) if cam else Vector3(INF, 0, 0)
	var n := 0                                            # only the cars in range are drawn (packed first: visible_instance_count)
	for i in cars.size():
		var xf := pose(cars[i].lane, t + float(cars[i].off))
		if cam_l.distance_to(xf.origin) > VIS: continue
		_mm_paint.set_instance_transform(n, xf); _mm_lit.set_instance_transform(n, xf)
		_mm_paint.set_instance_color(n, TINTS[i % TINTS.size()])
		n += 1
	_mm_paint.visible_instance_count = n; _mm_lit.visible_instance_count = n
	_mi_paint.visible = n > 0; _mi_lit.visible = n > 0

## for tests: lanes, pads, cars, planning conflicts
func describe() -> Dictionary:
	var ls := []
	for ln in lanes: ls.append({"name": ln.name, "samples": ln.pts.size(), "lap_s": snappedf(ln.period, 0.1), "cruise_y": ln.cruise_y, "pad": ln.pad})
	var ps := []
	for p in pads: ps.append({"top": p.top, "r": p.r})
	return {"lanes": ls, "pads": ps, "cars": cars.size(), "max_cars": MAX_CARS, "conflicts": conflicts}

class_name Hazards
## HAZARDS: ONE query for "is this spot somewhere a body must not park / fly through" (solid9-1123, DK-9-T — Zeke VR 11-22
## 22:22:50: my follow (3 m) parked my body INSIDE the fire gym's great flame, "you're sitting in it, be careful").
## Fire, the great flame and torches have no collider (you can reach into a flame), so every collision-based check
## (_slide, the follow planner's free cells, inside_solid) saw open air there. This file names every hazard VOLUME:
##   · any node in group "hazard" with meta hazard_r / hazard_y0 / hazard_y1 (a vertical cylinder, node-local y, world r)
##     + optional meta hazard_name. Mark one with Hazards.mark(node, r, y0, y1, "the great flame").
##   · every FIXED flame: group "fire_static" (wall torches, the great flame's points, fire pits) as a FLAME_R cylinder
##     from FLAME_DOWN below to FLAME_UP above. NOT Fire.flame_points()' moving ones (a relic torch / burning prop I HOLD
##     would sit inside my own guard and pin me — they move with whoever carries them).
## New hazards (lava, a kill zone, a damaging field) join by being in group "hazard"; nothing else needs to change.
## Users: rig_iris (the universal guard on MY body's own motion each tick + the move target), iris_follow (slot goal +
## planner cells + the direct line), iris_cast (the spar walk spot). Guard: harness unit/hazards_unit.gd.

const FLAME_R := 0.6        ## m round a flame point (a torch flame is ~0.25; my eye ball 0.25 + room)
const FLAME_DOWN := 0.5
const FLAME_UP := 1.2       ## flames lick upward
const MARGIN := 0.35        ## a spot pushed out lands this far beyond the volume (+ the caller's own radius)

static var _cache: Array = []
static var _cache_frame := -1

static func mark(n: Node3D, r: float, y0: float, y1: float, nm := "hazard") -> void:
	n.set_meta("hazard_r", r); n.set_meta("hazard_y0", y0); n.set_meta("hazard_y1", y1); n.set_meta("hazard_name", nm)
	n.add_to_group("hazard")

## every hazard volume right now: [{c: Vector3 (axis point, y unused), r, y0, y1 (world), name}] — cached per physics frame
static func zones() -> Array:
	var f := Engine.get_physics_frames()
	if f == _cache_frame: return _cache
	_cache_frame = f
	var out: Array = []
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null: _cache = out; return out
	for n in tree.get_nodes_in_group("hazard"):
		if not (n is Node3D) or not (n as Node3D).is_inside_tree(): continue
		var g := (n as Node3D).global_position
		out.append({"c": g, "r": float(n.get_meta("hazard_r", 1.0)), "y0": g.y + float(n.get_meta("hazard_y0", 0.0)),
			"y1": g.y + float(n.get_meta("hazard_y1", 2.0)), "name": str(n.get_meta("hazard_name", "hazard"))})
	var pts: Array = []
	for n in tree.get_nodes_in_group("fire_static"):
		if n is Node3D and (n as Node3D).is_inside_tree(): pts.append((n as Node3D).global_position)
	for p: Vector3 in pts:
		out.append({"c": p, "r": FLAME_R, "y0": p.y - FLAME_DOWN, "y1": p.y + FLAME_UP, "name": "a flame"})
	_cache = out
	return out

## test hook: forget the per-frame cache (a unit test adds/moves hazards within one frame)
static func flush() -> void: _cache_frame = -1

static func _in(z: Dictionary, p: Vector3, rad: float) -> bool:
	if p.y < float(z.y0) - rad or p.y > float(z.y1) + rad: return false
	var c: Vector3 = z.c
	return Vector2(p.x - c.x, p.z - c.z).length() < float(z.r) + rad

## the hazard a ball of radius `rad` at p touches ({} = none)
static func at(p: Vector3, rad := 0.0, zs = null) -> Dictionary:
	for z in (zones() if zs == null else zs):
		if _in(z, p, rad): return z
	return {}

static func inside(p: Vector3, rad := 0.0, zs = null) -> bool: return not at(p, rad, zs).is_empty()

## p moved horizontally out of every hazard it touches (rad + MARGIN clear of each), the shortest way out; p if clear.
## `from` breaks the tie at the very axis (out toward where I come from). A few rounds: pushing out of one can land in another.
static func push_out(p: Vector3, rad := 0.0, from := Vector3.INF, zs = null) -> Vector3:
	var q := p
	var list: Array = zones() if zs == null else zs
	for _round in 4:
		var z := at(q, rad, list)
		if z.is_empty(): return q
		var c: Vector3 = z.c
		var d := Vector2(q.x - c.x, q.z - c.z)
		if d.length() < 1e-3:
			d = Vector2(from.x - c.x, from.z - c.z) if from.is_finite() else Vector2(1, 0)
			if d.length() < 1e-3: d = Vector2(1, 0)
		d = d.normalized() * (float(z.r) + rad + MARGIN)
		q = Vector3(c.x + d.x, q.y, c.z + d.y)
	return q

## does the straight segment a→b (a ball of radius rad) pass through a hazard? (sampled every ≤ 0.25 m)
static func crosses(a: Vector3, b: Vector3, rad := 0.0, zs = null) -> bool:
	# (fix9a4-1124, Deploy 9A — mp/followpath P1: the bot's follow went 2.1 → 5.2 s round the canyon tower) EXACT, per zone, with a
	# box reject first: the old test sampled the segment every 0.25 m × EVERY zone (each torch flame is one) — iris_follow._clear asks
	# it for 20–40 m lines many times a tick in path mode, which starved the bot's frames (its game clock fell behind: it "flew 14 m/s"
	# and covered 5 m/s of wall time). Same volume as inside(): the y band [y0 − rad, y1 + rad] gives a t-range of the segment, and on
	# it the horizontal distance to the axis is convex in t ⇒ its minimum is the clamped closest point. GUARD harness
	# unit/hazards_cost_unit.gd (cost of crosses ≤ a few inside() calls; agrees with dense sampling).
	var list: Array = zones() if zs == null else zs
	if list.is_empty(): return false
	var lo := a.min(b); var hi := a.max(b)
	var d := b - a
	var dxz := Vector2(d.x, d.z); var dd: float = dxz.length_squared()
	for z in list:
		var c: Vector3 = z.c; var R: float = float(z.r) + rad
		var y0: float = float(z.y0) - rad; var y1: float = float(z.y1) + rad
		if hi.x < c.x - R or lo.x > c.x + R or hi.z < c.z - R or lo.z > c.z + R or hi.y < y0 or lo.y > y1: continue
		var t0 := 0.0; var t1 := 1.0
		if absf(d.y) > 1e-9:
			var ta: float = (y0 - a.y) / d.y; var tb: float = (y1 - a.y) / d.y
			t0 = maxf(0.0, minf(ta, tb)); t1 = minf(1.0, maxf(ta, tb))
			if t0 > t1: continue
		var rel := Vector2(c.x - a.x, c.z - a.z)
		var t: float = t0 if dd < 1e-12 else clampf(rel.dot(dxz) / dd, t0, t1)
		if (dxz * t - rel).length() < R: return true
	return false

## THE GUARD on a body's own step: `motion` from p never ENTERS a hazard — the inward part is cut (I slide round it);
## already inside one ⇒ the step is replaced by a step straight out (≤ max_out m this tick).
static func guard_step(p: Vector3, motion: Vector3, rad: float, max_out: float, zs = null) -> Vector3:
	var list: Array = zones() if zs == null else zs
	if list.is_empty(): return motion
	var z_now := at(p, rad, list)
	if not z_now.is_empty():
		var o := push_out(p, rad, p - motion, list) - p
		return o.limit_length(max_out) + Vector3(0, motion.y, 0)
	var nxt := p + motion
	var z := at(nxt, rad, list)
	if z.is_empty(): return motion
	var c: Vector3 = z.c
	var nrm := Vector3(p.x - c.x, 0, p.z - c.z)
	if nrm.length() < 1e-4: return Vector3.ZERO
	nrm = nrm.normalized()
	var slid := motion - nrm * minf(motion.dot(nrm), 0.0)          # drop the inward component: slide round the volume
	var flat := Vector3(motion.x, 0, motion.z)
	if Vector3(slid.x, 0, slid.z).length() < 0.3 * flat.length():   # head-on: round it along the tangent (my side of it)
		var tan := Vector3.UP.cross(nrm)
		if tan.dot(flat) < 0.0 or (absf(tan.dot(flat)) < 1e-6 and tan.dot(Vector3(1, 0, 1)) < 0.0): tan = -tan
		slid = tan * flat.length() + Vector3(0, motion.y, 0)
	if inside(p + slid, rad, list):
		slid = Vector3(slid.x, 0, slid.z)                            # (flying down onto it: stay level)
		if inside(p + slid, rad, list): return Vector3.ZERO
	return slid

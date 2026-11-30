extends Node
## (b2gate-1106, tests) xr_probe "elevator" {"track":true}: my VR feet vs the tower car's floor, EVERY physics tick, run after
## the car (−50) and my PlayerBody have stepped (priority 1000). Rider = my feet inside the car's footprint when the ride starts.
var rig: Node
var el: Node
var tw: Node
var on := false
var ticks := 0          ## ticks the car moved with me tracked
var worst := 0.0        ## max |feet − car floor| while moving (m)
var lowest := INF       ## min (feet − car floor) while moving (m): < −0.15 = through the floor
var highest := -INF
var first_bad := -1.0   ## ride-seconds of the first tick past ±0.15 m (−1 = none)
var t := 0.0
var rides := 0
var _was := false
var samples: Array = [] ## [ride-t, car_y, feet−floor] ~4 Hz
var hits: Array = []    ## (diagnosis) on the first off-floor ticks: what my body stands on + the tower's solid boxes in the car's space

## (DK-138, Zeke 11-13 13:28: NO floor under the top stop's open doors) WALK-OUT mode: every physics tick while I walk out of
## the car, is there a floor collider right under my body's CENTRE (a ray 0.3 m above the feet → 0.25 m below)? A 0.3 m gap a
## capsule straddles never drops the body — but it is a hole you SEE, and a smaller body / a step at its edge falls in.
var walk := false
var walk_ticks := 0
var walk_miss := 0                ## ticks with no floor under my centre
var walk_miss_x := []             ## the car-local x of those ticks (where the hole is)
var walk_low := INF               ## lowest feet − the stop's floor while walking (m)
var walk_min_x := INF             ## how far out I got (car-local x; the landing is at x < 8.1)
var walk_y := 0.0
func walk_start(r: Node, e: Node, w: Node, floor_y: float) -> void:
	rig = r; el = e; tw = w; on = false; walk = true; walk_ticks = 0; walk_miss = 0; walk_miss_x = []; walk_low = INF; walk_min_x = INF; walk_y = floor_y

func _walk_tick() -> void:
	var feet: Vector3 = rig.body.global_position
	var sp: PhysicsDirectSpaceState3D = rig.body.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(feet + Vector3(0, 0.3, 0), feet - Vector3(0, 0.25, 0), Layers.WORLD | Layers.BODY_BLOCK)
	q.exclude = [rig.body.get_rid()]
	walk_ticks += 1
	var l: Vector3 = el.to_local(feet)
	walk_min_x = minf(walk_min_x, l.x); walk_low = minf(walk_low, feet.y - walk_y)
	if sp.intersect_ray(q).is_empty() and _no_floor_beside(sp, q, feet):
		walk_miss += 1
		if walk_miss_x.size() < 40: walk_miss_x.append(snappedf(l.x, 0.01))

## (prewarm5a-1114) the roof sill stops at x 8.28 and the car floor starts at 8.30: a DESIGNED 2 cm running clearance (as in any
## lift; the lobby slab has the same edge) — a centre ray landing exactly in that seam is not a hole. A miss counts only when the
## floor is ALSO missing 2.5 cm either side along the walk (car-local x) = a gap wider than 5 cm (H4 samples every 5 cm too).
const SEAM_M := 0.025
func _no_floor_beside(sp: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D, feet: Vector3) -> bool:
	var ax: Vector3 = (el.global_transform.basis.x as Vector3).normalized() * SEAM_M
	for o in [ax, -ax]:
		var q2 := PhysicsRayQueryParameters3D.create(q.from + o, q.to + o, q.collision_mask); q2.exclude = q.exclude
		if not sp.intersect_ray(q2).is_empty(): return false
	return true

func walk_report() -> Dictionary:
	return {"ticks": walk_ticks, "miss": walk_miss, "miss_x": walk_miss_x, "low": snappedf(walk_low, 0.001) if walk_ticks else null, "min_x": snappedf(walk_min_x, 0.01) if walk_ticks else null}

func start(r: Node, e: Node, w: Node) -> void:
	walk = false
	rig = r; el = e; tw = w; on = true; ticks = 0; worst = 0.0; lowest = INF; highest = -INF; first_bad = -1.0; t = 0.0; _was = false; samples = []; hits = []

func _physics_process(dt: float) -> void:
	if walk and el != null and is_instance_valid(rig): _walk_tick(); return
	if not on or el == null or not is_instance_valid(rig): return
	var moving: bool = bool(Lift.state.moving)
	if moving and not _was: t = 0.0
	if not moving and _was: rides += 1
	_was = moving
	if not moving: return
	t += dt
	var feet: Vector3 = rig.body.global_position
	var dz: float = feet.y - el.floor_y_global()
	ticks += 1
	worst = maxf(worst, absf(dz)); lowest = minf(lowest, dz); highest = maxf(highest, dz)
	if absf(dz) > 0.15 and first_bad < 0.0: first_bad = t
	if absf(dz) > 0.15 and hits.size() < 6: hits.append(_what_here(feet, dz))
	if samples.size() < 200 and (ticks % 15 == 1 or absf(dz) > 0.15 and samples.size() < 120): samples.append([snappedf(t, 0.01), snappedf(float(el.car_y), 0.01), snappedf(dz, 0.003)])

func _what_here(feet: Vector3, dz: float) -> Dictionary:
	var gn = rig.body.ground_node
	var l: Vector3 = tw.to_local(feet)
	var boxes := []
	var sb = tw.get_node_or_null("TowerBody")
	if sb:
		for cs in sb.get_children():
			if not (cs is CollisionShape3D and cs.shape is BoxShape3D): continue
			var c: Vector3 = cs.position; var hs: Vector3 = (cs.shape as BoxShape3D).size * 0.5
			if absf(l.x - c.x) < hs.x + 0.5 and absf(l.z - c.z) < hs.z + 0.5 and l.y > c.y - hs.y - 2.5 and l.y < c.y + hs.y + 2.5:
				boxes.append([snappedf(c.x, 0.01), snappedf(c.y, 0.01), snappedf(c.z, 0.01), snappedf(hs.x * 2, 0.01), snappedf(hs.y * 2, 0.01), snappedf(hs.z * 2, 0.01)])
	return {"t": snappedf(t, 0.01), "dz": snappedf(dz, 0.01), "feet_local": [snappedf(l.x, 0.01), snappedf(l.y, 0.01), snappedf(l.z, 0.01)], "car_y": snappedf(float(el.car_y), 0.01),
		"ground": str(gn.name) if gn else "", "vel": snappedf(rig.body.velocity.y, 0.01), "boxes": boxes.slice(0, 8)}

func report() -> Dictionary:
	return {"ticks": ticks, "worst": snappedf(worst, 0.001), "lowest": snappedf(lowest, 0.001) if ticks else null, "highest": snappedf(highest, 0.001) if ticks else null,
		"first_bad_s": snappedf(first_bad, 0.01), "rides": rides, "samples": samples, "hits": hits}

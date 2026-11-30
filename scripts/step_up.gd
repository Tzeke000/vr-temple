class_name StepUp
extends RefCounted
## AUTO STEP-UP (batch3safety-1107, Zeke 11-06 23:08 in the West Boulevard station: "I have to JUMP onto the stairs" — RULE: all
## stairs that exist must be WALKABLE; "any small ledge or stair you walk into, you automatically go up, no jump, for EVERY
## avatar — step height scaled to the avatar's leg length, like the stride-based walk speed").
##
## ONE rule for every body (desktop player_flat.gd, VR movement_stepup.gd): walking on the floor into something whose top is no
## higher than a step (a fraction of MY leg — Gait's hip-joint height — so a giant takes a car bonnet and a child a kerb), with
## room over my head to rise and nothing at that height ahead (a wall, not a step), and a walkable top (≤ ~45°, never the
## slanted lip of a wall), my body goes up onto it. Pure collision queries on the body's own shape (test_move), so a step is
## never taken INTO a wall or a ceiling. The rise is a real body move (the server sees ≤ one step per tick — netsafe's head
## budget is 150 m/s with a 40 m burst). The step puts my centre just over the edge (≤ half my radius + 3 cm forward, along my walk).
##
## Sizes: the station stairs (city_big.gd) are 0.30 m risers, the Row Line's street stairs ~0.18 m, the EDM stage ~0.25 m.
## OF_LEG 0.45 ⇒ the reference leg (0.925 m, a 1.75 m adult) steps 0.42 m (a high stair-step ≈ just under the knee); a 1.5 m
## avatar (leg 0.79) 0.36; a 1.2 m one (leg 0.64) 0.29.

const OF_LEG := 0.45          ## the highest step = this × my leg (hip-joint height)
const LOOK := 0.08            ## m ahead the foot feels for a step (walking slowly a tick's own motion is only ~1.5 cm)
const MIN_NY := 0.7           ## the top's normal · up: walkable (≤ ~45°) — never onto a slanted face / a wall's rounded lip
const MIN_RISE := 0.02        ## lower than this the capsule just slides over it

static func height(leg_m: float) -> float: return OF_LEG * maxf(leg_m, 0.1)

static var last := {}         ## (tests) the last step taken: {rise, h, at}
static var count := 0         ## (tests) steps taken (this process)

## One physics tick, BEFORE the body's own move: `body` (on the floor) is moving `hv` (m/s; only its horizontal part counts) and
## may step `h` m. Returns the rise (m) it was lifted by, 0 = none.
static func step(body: CharacterBody3D, hv: Vector3, h: float, delta: float, up := Vector3.UP) -> float:
	hv = hv - up * hv.dot(up)
	var sp := hv.length()
	if sp < 0.05 or h < MIN_RISE: return 0.0
	var xf := body.global_transform
	var ahead := hv / sp * maxf(sp * delta, LOOK)
	var c := KinematicCollision3D.new()
	if not body.test_move(xf, ahead, c, 0.001): return 0.0         # nothing in the way
	if c.get_normal().dot(up) >= MIN_NY: return 0.0                 # (a floor-ish contact: the slide handles a ramp itself)
	var room := h
	var ch := KinematicCollision3D.new()
	if body.test_move(xf, up * h, ch, 0.001):                       # a ceiling over me: only as high as there is room
		room = ch.get_travel().dot(up) - 0.01
		if room < MIN_RISE: return 0.0
	var feet := xf.origin
	var cp := c.get_position()
	var dir := hv / sp
	# at that height my body must get its CENTRE over the edge (not just touch it): else it's a wall, a step taller than I can,
	# or a slot under a slab I don't fit in
	var over := dir * maxf((cp - feet).dot(dir) + 0.05, LOOK)
	var hi := xf.translated(up * room)
	if body.test_move(hi, over, null, 0.001): return 0.0
	# the TOP: straight down just past where my body touched the obstacle (a capsule's round bottom on the edge would read the
	# edge's slant, not the step's top)
	var probe := cp + dir * 0.05
	probe += up * ((feet - probe).dot(up) + room + 0.02)
	var q := PhysicsRayQueryParameters3D.create(probe, probe - up * (room + 0.06), body.collision_mask, [body.get_rid()])
	var hit := body.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or (hit.normal as Vector3).dot(up) < MIN_NY: return 0.0   # nothing to stand on / not a walkable top
	var rise := ((hit.position as Vector3) - feet).dot(up)
	if rise < MIN_RISE or rise > room: return 0.0
	# ONTO the top: up by the rise and forward toward the edge (only lifted, a round-bottomed capsule
	# with its centre still behind the edge slid back down it before the walk got it over — VR did, every tick: xr/stepup V1)
	# (half the way: the centre half a radius behind the edge rests the round bottom on it at ~20° — a floor — and the walk
	# carries me on; all the way over made a staircase ~45 % faster than the flat)
	var fwd := dir * maxf((cp - feet).dot(dir) * 0.5 + 0.03, 0.0)
	body.global_position += up * (rise + 0.005) + fwd                # tp-guard: locomotion (step-up)
	count += 1
	last = {"rise": snappedf(rise, 0.001), "h": snappedf(h, 0.001), "at": body.global_position}
	return rise

extends RefCounted
## EARTH POWER — the numbers + pure maths of the rocks (6C step E1, earthE1-1114, list: none). No nodes, no physics calls:
## earth_casts.gd (the world side) and the unit suites read everything from here.
## Source of every number: research/rumble_re_2026-11-14.md (RUMBLE's own build, decoded — learn + rewrite, our code):
##   §2.1 rocks (mass, collider size, material, pool) · §2.2 spawning · §2.3 Straight + PieCastFront targeting · §2.4 player
##   impulses (÷ RUMBLE's 40 kg body ⇒ a Δv) · §2.1 lifetime (no timer: hit scenery / leave the map / break) · §3 max ang 7 rad/s.
## Tags as in the RE doc: [data] read from RUMBLE's assets, [inf] an inference / a LUMEN choice (tunable, flagged).
##
## FORCE KINDS (RE §0.6, the thing the kit doc got wrong): a "×m" modifier is a FIXED Δv (Disc up 5.5, Disc forward 14 —
## heavy or light, the same speed); a RAW impulse moves heavier rocks slower (Straight 1800 on a free rock ⇒ Disc 18 m/s,
## Pillar 6.5; 2300 on a GROUNDED rock rail-slides it ⇒ Pillar 8.4). dv_of() is the one place that tells them apart.

## ---------------------------------------------------------------- the rocks [data RE §2.1]
## shape: "cyl" (radius, height — axis up) | "box" (size) | "sphere" (radius). Disc/Ball in RUMBLE are convex MESHES; LUMEN uses
## PRIMITIVES only (bonelab_prop_collision_2026-11-13: never runtime hulls) — Disc = cylinder Ø0.86 × 0.20, Ball = sphere Ø0.80.
const ROCKS := {
	"disc":   {"mass": 100.0, "shape": "cyl", "radius": 0.43, "height": 0.20, "tier": 0, "grounded": false, "ahead": 1.0, "pool": 15},
	"ball":   {"mass": 150.0, "shape": "sphere", "radius": 0.40, "tier": 1, "grounded": false, "ahead": 1.5, "pool": 20},
	"pillar": {"mass": 275.0, "shape": "box", "size": Vector3(0.50, 1.95, 0.50), "tier": 1, "grounded": true, "ahead": 1.5, "pool": 15},
	"cube":   {"mass": 300.0, "shape": "box", "size": Vector3(1.0, 1.0, 1.0), "tier": 2, "grounded": true, "ahead": 1.5, "pool": 20},
	"wall":   {"mass": 400.0, "shape": "box", "size": Vector3(1.30, 2.15, 0.60), "tier": 3, "grounded": true, "ahead": 1.5, "pool": 20},
	## (7A) the JUMP launch pillar (not a cast structure: never in STRUCTURES, never a modifier target, no BODY_BLOCK)
	## (fb8b DK-D8-14, Zeke 11-18) the jump pillar = a USABLE ROCK: "a really ELONGATED TRAPEZOID" = a cone with the tip cut off
	## (shape "frustum": radius = the base, top_radius = the flat top, height); it stands JUMP_TOP_ABOVE out of the ground and is
	## a normal earth rock after its launch (touch timer, every modifier, solid to bodies + hands once the jumper is clear)
	"launch": {"mass": 200.0, "shape": "frustum", "radius": 0.42, "top_radius": 0.26, "height": 2.0, "tier": 1, "grounded": true, "ahead": 0.0, "pool": 8},
	## (fb8b DK-D8-10, Zeke 11-18) the SURFBOARD: the rock you surf on AND the piece left behind (it keeps the board shape). Not a
	## cast structure (never in STRUCTURES); every modifier works on it (a Disc's mass/tier/stun: it IS the surf disc, re-shaped).
	## Collider = a plain box (primitives only); the LOOK tapers the nose + tail inward (taper) — never outside the box.
	"statue": STATUE,
	"board":  {"mass": 100.0, "shape": "box", "size": Vector3(0.56, 0.14, 1.50), "tier": 0, "grounded": false, "ahead": 1.0, "pool": 15, "taper": 0.65},
	## (temple9-1123, DK-9-T, Zeke VR 11-22 22:13:43–22:14:25) NATIVE ROCKS: shapes an earthbender CAN'T cast, standing ready in the
	## earth temple ("native" to it — later the city too), respawning like the gym stock, usable in a fight with every earth move.
	## Never in STRUCTURES / MOVES (nobody casts them); appended LAST so every older kind keeps its ROCKS index (precut seeds).
	"boulder": {"mass": 650.0, "shape": "sphere", "radius": 0.7, "tier": 3, "grounded": false, "ahead": 0.0, "pool": 8, "native": true},
	"slab":    {"mass": 520.0, "shape": "box", "size": Vector3(2.0, 0.45, 1.2), "tier": 3, "grounded": true, "ahead": 0.0, "pool": 8, "native": true},
	"block":   {"mass": 760.0, "shape": "box", "size": Vector3(1.4, 1.4, 1.4), "tier": 3, "grounded": true, "ahead": 0.0, "pool": 8, "native": true},
	"column":  {"mass": 620.0, "shape": "box", "size": Vector3(0.75, 3.0, 0.75), "tier": 3, "grounded": true, "ahead": 0.0, "pool": 8, "native": true},
	"rampart": {"mass": 900.0, "shape": "box", "size": Vector3(2.6, 2.2, 0.7), "tier": 3, "grounded": true, "ahead": 0.0, "pool": 8, "native": true},
}
## (temple9) the native kinds (the ROCKS entries marked native)
static func native_kinds() -> Array:
	var out := []
	for k in ROCKS: if bool((ROCKS[k] as Dictionary).get("native", false)): out.append(k)
	return out
## (fb8b DK-D8-50, Zeke 11-18) the EARTH TEMPLE CENTREPIECE: a rocky obelisk (a big flat-topped cone) on the court's ring. It is
## "just like any piece of rock" (a rock kind: every earth move works on it) and REBUILDS from the ground up, fast, every time it
## is destroyed (broken, sunk, knocked off its spot). Never a cast structure.
const STATUE := {"mass": 600.0, "shape": "frustum", "radius": 0.55, "top_radius": 0.30, "height": 2.6, "tier": 3, "grounded": true, "ahead": 0.0, "pool": 4}
const STATUE_REBUILD_S := 1.5           ## [tune] DK-D8-50: destroyed → it starts rising again this long after
const STATUE_RISE_S := 1.2              ## [tune] … and "morphs up" from under the floor in this long ("fast")
const STATUE_AWAY_M := 1.5              ## [tune] knocked this far off its spot = gone from the plinth (that rock lives on as a normal rock)
const DISC_LIKE := ["disc", "board"]     ## (fb8b) the Disc rules (no stun, the lift-break, the Disc's Kick) hold for the surfboard too
const E1_ROCKS := ["disc", "pillar"]     ## what E1 spawned
## (E2, earthE2-1114) the 5 structures + Straight/Kick/Uppercut/Stomp; (E3, earthE3-1114) + Parry, Hold L/R, Flick, Explode.
## (E4, earthE4-1114) + Jump, Dash (server-checked casts). Sprint is CLIENT-ONLY: RUMBLE's hidden "Sprinting" stack has no
## process at all — the PlayerMovement subsystem reads its pose set directly — so there is nothing for a server to grant.
const STRUCTURES := ["disc", "ball", "pillar", "cube", "wall"]
const MODIFIERS := ["straight", "kick", "uppercut", "stomp", "parry", "hold_left", "hold_right", "flick", "explode"]
const MOVEMENT := ["jump", "dash"]
const MOVES := ["disc", "ball", "pillar", "cube", "wall", "straight", "kick", "uppercut", "stomp", "parry", "hold_left", "hold_right", "flick", "explode", "jump", "dash"]
const FRICTION := 0.2                    ## [data] "Structure Generic": static = dynamic = 0.2
const BOUNCE := 0.0                      ## [data] bounciness 0
const ANG_DAMP := 0.05                   ## [data] angular damping 0.05, no linear damping
const MAX_ANG := 7.0                     ## [data] PhysicsManager max angular speed 7 rad/s
const PER_PLAYER_MAX := 12               ## [inf] RUMBLE has no per-player cap; a LUMEN social-hub guard (RE §4.1), the oldest goes

## ---------------------------------------------------------------- spawning [data RE §2.2]
const SPAWN_AHEAD := 1.5                 ## PointOnFloorInFront: 1.5 m in front (yaw), sampled down onto the floor
const DISC_AHEAD := 1.0                  ## the Disc's ungrounded spawn is 0.5 m nearer (offset z −0.5)
const GROUND_PROBE_UP := 1.0             ## [inf] the floor sample: a ray from this far above the spawn point …
const GROUND_PROBE_DOWN := 2.0           ## … to this far below the caster's feet ("rocks from ANY ground" — Zeke)
const GROUNDED_FEET_SLACK := 0.35        ## [inf] grounded-only casts: floor within this of the feet (a step, a slope, tracking jitter)
const STEP_MAX_R := 1.0                  ## [inf] a spawn into something is stepped ≤ this far (PropGuard.nearest_clear), else refused
                                         ## (RUMBLE: KillStructureIfNotSpawnedFully — a grounded spawn that can't emerge dies)
## Disc [data]: up Δv 5.5 at spawn → wait 0.15 s → forward Δv 14 (horizontal); caster pushback impulse 250 along (0, 0.2, −1)
const DISC_UP_DV := 5.5
const DISC_WAIT_S := 0.15
const DISC_FWD_DV := 14.0
const DISC_RECOIL_I := 250.0
const DISC_RECOIL_DIR := Vector3(0.0, 0.2, -1.0)   ## caster-local: x right, y up, z FORWARD (so −1 = back toward the caster)
## Pillar [inf]: RUMBLE rises it on a joint rail by an acceleration-mode force (multiplier 0.06 — no m/s figure in the data);
## LUMEN = a KINEMATIC rise (no fight with the ground, kit doc §6.6) from fully under the floor to standing on it over RISE_S
const PILLAR_RISE_S := 0.35
const RISE_S := {"pillar": 0.35, "cube": 0.45, "wall": 0.5}

## ---------------------------------------------------------------- Straight [data RE §2.3]
const STRAIGHT_FREE_I := 1800.0          ## raw impulse, horizontal along the caster's look yaw ⇒ Δv = 1800 / m
const STRAIGHT_GROUNDED_I := 2300.0      ## raw impulse, planar, on a ground RAIL ⇒ Δv = 2300 / m
const STRAIGHT_RECOIL_GROUNDED_I := 400.0   ## caster recoil along (0, 0.1, −1) on a grounded target
const STRAIGHT_RECOIL_FREE_I := 275.0       ## … straight back on a free target
const STRAIGHT_RECOIL_GROUNDED_DIR := Vector3(0.0, 0.1, -1.0)
const STRAIGHT_RECOIL_AIR_X := 0.5       ## × 0.5 when the caster is airborne
const RAIL_DRAG := FRICTION * 9.81      ## [inf] m/s² along a rail: a y-locked rock has NO normal force (gravity is locked out), so
                                         ## floor friction never acts — RUMBLE's rail (ground collision off) must slow it by its own
                                         ## means (not traced); LUMEN = the drag friction 0.2 would give on the floor (μ·g ≈ 1.96 m/s²):
                                         ## a Straight-ed Pillar (8.36 m/s) slides ≈ 17.8 m in ≈ 4.3 s. Tune in the headset.
const RAIL_DETACH_V := 0.075             ## a railed rock leaves the rail below this speed (or on a velocity sign flip) ⇒ re-grounds
const DOUBLE_STRAIGHT_S := 0.2           ## [data] two Straights on one rock within 0.2 s …
const DOUBLE_STRAIGHT_DOT := -0.5        ## [data] … whose directions have dot < −0.5 (opposite: the two-player "clap") ⇒ Explode
## ---------------------------------------------------------------- E2: Ball, Kick, Uppercut, Stomp, Explode [data RE §2.2–2.3]
const BALL_UP_DV := 6.3                  ## Ball: ungrounded at 1.5 m, up Δv 6.3 (×m), no forward push (you hit it yourself)
const UP_DV := {"disc": DISC_UP_DV, "ball": BALL_UP_DV}
## Kick: sets FREE (off its rail / out of the ground), then a FIXED Δv up (×m, KickForceList): Disc/Ball 6, Pillar/Cube/Wall 5
const KICK_DV := {"disc": 6.0, "ball": 6.0, "pillar": 5.0, "cube": 5.0, "wall": 5.0, "board": 6.0, "launch": 5.0, "statue": 5.0,
	"boulder": 4.5, "slab": 4.0, "block": 4.0, "column": 4.0, "rampart": 3.5}   ## (temple9) the native rocks: heavier, a slower kick [tune]
## Uppercut: a RAW impulse (up, forward) — grounded (1000, 1000) + a topple torque 0.7 × m about the caster's right axis
## (top goes forward), free (850, 850), no torque. Pillar grounded ⇒ 3.64 up + 3.64 fwd m/s.
const UPPERCUT_GROUNDED_I := Vector2(1000.0, 1000.0)
const UPPERCUT_FREE_I := Vector2(850.0, 850.0)
const UPPERCUT_TORQUE_K := 0.7           ## [data] × m; applied as an ANGULAR IMPULSE [inf: Unity ForceMode not traced — impulse
                                         ## matches the linear part]: Pillar Δω ≈ 2.1 rad/s
## Stomp: FREE rocks only (PieCastFront-Stomp skips grounded ones); the rock's velocity becomes 5 m/s straight down, whatever it
## had ("normalised": the start height doesn't change the speed) [inf: horizontal part cleared]; it turns upright; on landing it
## is STABLE (grounded) again
const STOMP_DV := 5.0
const STOMP_LAND_NY := 0.6               ## [inf] a contact this flat (normal y ≥) under a stomped rock = it landed
## Explode (the Double-Straight result; E3 Explode reuses it): radius 3 m, force 1000; frees grounded rocks; players = knockback only
const EXPLODE_R := 3.0
const EXPLODE_I := 1000.0                ## Δv on a rock = 1000 / m × (1 − d / 3) [inf: Unity AddExplosionForce's linear falloff]
## ---------------------------------------------------------------- targeting: PieCastFront [data RE §2.3]
const TARGET_R := 2.5                    ## structure centre within 2.5 m (horizontal) of the feet
const TARGET_HALF_DEG := 90.0            ## ± 90° around the head yaw (a half circle in front)
const TARGET_MAX_H := 2.4                ## centre ≤ 2.4 m above the feet
## ---------------------------------------------------------------- players [data RE §2.4]
const PLAYER_BODY_KG := 40.0             ## RUMBLE impulses on a player hit each 40 kg body (RigidbodyTarget = Both) ⇒ Δv = I / 40
const PLAYER_MAX_DV := 12.0              ## [inf] cap any one recoil Δv (a hostile/garbled number can't fling anyone)
## ---------------------------------------------------------------- hits, tier, damage [data RE §2.1, §2.4]
const SPEED_TIER := [3.0, 25.0]          ## +1 tier while moving in [3, 25) m/s
const HIT_MIN_SPEED := 4.0               ## [inf] RUMBLE's "velocity factor ≥ 4" (its formula is not traced) ⇒ relative speed ≥ 4 m/s
const REHIT_S := 0.9                     ## the same rock can't hit the same player again for 45 frames at 50 Hz
const PLAYER_R := 0.25                   ## [inf] the hit capsule around a player (RUMBLE: 0.225 m capsule)
const PLAYER_TALL := 1.5                 ## [inf] the capsule runs from the head down this far
const HP := 20                           ## RUMBLE's PlayerHealth (LUMEN's HP lives in damage.gd on dmg6a-1114 — see earth_casts DMG_WIRE)
## ---------------------------------------------------------------- knockback, stun, hitstop [data RE §2.4]
const KNOCK_I := 180.0                   ## a rock hitting a player: impulse 180 ⇒ Δv 4.5 m/s (velocities cleared first) …
const KNOCK_BELOW_I := 300.0             ## … 300 ⇒ 7.5 m/s straight up when hit from BENEATH (a rising/kicked rock under them)
const KNOCK_UP_DEG := 45.0               ## RUMBLE has flat / 45° up / airborne variants; LUMEN uses 45° up [inf: the pick isn't
                                         ## traced; a flat push only scrubs a grounded body along the floor]
const STUN_PER_TIER := 0.7 / 3.0         ## movement off for tier / 3 × 0.7 s × the rock's multiplier …
const STUN_MULT := {"disc": 0.0, "board": 0.0}       ## … the Disc's is 0 (a disc never stuns); every other rock 1
const FREEZE_F := [6.0, 25.0]            ## hitstop frames at tier-sum 1 … 10 (structureCollisionFrameFreezeSample) [inf: linear]
const FREEZE_X := [1.0, 10.0]
const FREEZE_PLAYER_X := 2.0             ## a player hit doubles it
const PHYS_DT := 0.02                    ## RUMBLE's 50 Hz frames ⇒ 0.12 … 0.5 s (× 2 on a player)
const ROCK_HIT_MIN_SPEED := 5.0          ## [data threshold; formula inf] rock-vs-rock "velocity factor" ≥ 5 ⇒ a collision event
const ROCK_REHIT_S := 0.3                ## ricochets ignored for 15 frames
## ---------------------------------------------------------------- lifetime [data RE §2.1]: no timer
const KILL_DROP := 30.0                  ## "leave the map": this far below where it spawned …
const KILL_R := 300.0                    ## … or this far from it (LUMEN's map has no bounds box; [inf])
const SCENERY_NORMAL_Y := 0.6            ## a contact with a STATIC world body whose normal is steeper than this = scenery (a wall,
                                         ## a pillar of the temple) ⇒ the rock dies; flatter = ground it lands/slides on [inf: RUMBLE
                                         ## splits Floor/CombatFloor from Environment by LAYER; LUMEN's floor + walls share WORLD]

## ---------------------------------------------------------------- pure helpers
static func spec(kind: String) -> Dictionary: return ROCKS.get(kind, {})
static func mass(kind: String) -> float: return float(spec(kind).get("mass", 0.0))

## the rock's half height (its centre sits this far above the ground it stands on)
static func half_h(kind: String) -> float:
	var s := spec(kind)
	match str(s.get("shape", "")):
		"cyl", "frustum": return float(s.height) * 0.5
		"sphere": return float(s.radius)
		"box": return (s.size as Vector3).y * 0.5
	return 0.0

## (fb8b DK-D8-14) a frustum's radius at local height y (−h/2 = the base … +h/2 = the flat top)
static func frustum_r(kind: String, y: float) -> float:
	var s := spec(kind)
	var h := maxf(float(s.get("height", 1.0)), 1e-4)
	return lerpf(float(s.get("radius", 0.0)), float(s.get("top_radius", s.get("radius", 0.0))), clampf(y / h + 0.5, 0.0, 1.0))

## (tf7c-1116) the VERTICAL half extent of a rock turned by b (its support along world up): a Pillar LYING on its side is 0.25 high
## to its top, not half_h's 0.975 — the stacking carry read a fallen Pillar's bottom at −0.73 m, never picked it up, and the rising
## Pillar was stepped 0.6 m aside instead (earth_rk7a_unit S6). Upright (b = identity) it equals half_h.
static func half_h_at(kind: String, b: Basis) -> float:
	var s := spec(kind)
	var o := b.orthonormalized()
	match str(s.get("shape", "")):
		"cyl", "frustum":                                           # (a frustum: its base radius — the conservative support)
			var ay := absf(o.y.y)
			return ay * float(s.height) * 0.5 + float(s.radius) * sqrt(maxf(0.0, 1.0 - ay * ay))
		"sphere": return float(s.radius)
		"box":
			var hs := (s.size as Vector3) * 0.5
			return absf(o.x.y) * hs.x + absf(o.y.y) * hs.y + absf(o.z.y) * hs.z
	return 0.0

## yaw-only forward of a head transform (the pose frame's forward, pose_recognizer.yaw_frame)
static func yaw_fwd(head: Transform3D) -> Vector3:
	var f := -head.basis.z; f.y = 0.0
	if f.length() < 1e-4: f = head.basis.y * (1.0 if head.basis.z.y > 0.0 else -1.0); f.y = 0.0
	return f.normalized() if f.length() > 1e-6 else Vector3.FORWARD

## the point on the floor plane the rock is placed over (before the ground sample): feet + fwd × ahead
static func spawn_xz(feet: Vector3, fwd: Vector3, kind: String) -> Vector3:
	return feet + fwd * float(spec(kind).get("ahead", SPAWN_AHEAD))

## the rock's resting transform on ground at height gy: yaw-aligned to the caster (its local −Z = the caster's forward)
static func rest_xf(kind: String, at_xz: Vector3, gy: float, fwd: Vector3) -> Transform3D:
	var b := Basis.looking_at(fwd, Vector3.UP)
	return Transform3D(b, Vector3(at_xz.x, gy + half_h(kind), at_xz.z))

## a caster-local direction (x right, y up, z forward) in world space
static func caster_dir(local: Vector3, fwd: Vector3) -> Vector3:
	var right := fwd.cross(Vector3.UP).normalized()
	return (right * local.x + Vector3.UP * local.y + fwd * local.z).normalized()

## a RUMBLE player impulse ⇒ the Δv LUMEN gives the caster's body (RE §4.2 *): I / 40 along dir, × airborne factor, capped
static func player_dv(impulse: float, local_dir: Vector3, fwd: Vector3, air_x := 1.0) -> Vector3:
	return (caster_dir(local_dir, fwd) * impulse / PLAYER_BODY_KG * air_x).limit_length(PLAYER_MAX_DV)

## Straight on a rock: {dv (world Δv to ADD), rail (bool), recoil (caster Δv)}. grounded = STABLE / already rail-sliding.
static func straight(kind: String, grounded: bool, fwd: Vector3, caster_airborne := false) -> Dictionary:
	var m := mass(kind)
	if m <= 0.0: return {}
	var air := STRAIGHT_RECOIL_AIR_X if caster_airborne else 1.0
	if grounded:
		return {"dv": fwd * (STRAIGHT_GROUNDED_I / m), "rail": true,
			"recoil": player_dv(STRAIGHT_RECOIL_GROUNDED_I, STRAIGHT_RECOIL_GROUNDED_DIR, fwd, air)}
	return {"dv": fwd * (STRAIGHT_FREE_I / m), "rail": false, "recoil": player_dv(STRAIGHT_RECOIL_FREE_I, Vector3(0, 0, -1), fwd, air)}

## PieCastFront: the rock Straight takes. rocks = [{rid, pos, spawning}] ; returns rid or -1. Within TARGET_R horizontally of the
## feet, inside ±90° of the yaw, centre 0 … 2.4 m above the feet, not still spawning; nearest to the look direction (smallest
## angle), ties → nearer. [inf: RUMBLE's pick inside the pie is not traced — angle-first matches "the one you face"]
static func pick_target(feet: Vector3, fwd: Vector3, rocks: Array) -> int:
	var best := -1; var best_a := INF; var best_d := INF
	var cos_half := cos(deg_to_rad(TARGET_HALF_DEG))
	for r in rocks:
		if bool(r.get("spawning", false)): continue
		if bool(r.get("under", false)):                    # (E5) the rock I STAND on is always in front of me (surf it): best
			if best_a > 0.0 or best_d > 0.0: best = int(r.rid); best_a = 0.0; best_d = 0.0
			continue
		var p: Vector3 = r.pos
		var dh := p.y - feet.y
		if dh < -0.3 or dh > TARGET_MAX_H: continue          # (−0.3: a disc lying in a dip still counts)
		var d := Vector3(p.x - feet.x, 0.0, p.z - feet.z)
		var dl := d.length()
		if dl > TARGET_R: continue
		var c := 1.0 if dl < 1e-4 else d.normalized().dot(fwd)
		if c < cos_half - 1e-6: continue
		var a := acos(clampf(c, -1.0, 1.0))
		if a < best_a - 1e-3 or (absf(a - best_a) <= 1e-3 and dl < best_d):
			best = int(r.rid); best_a = a; best_d = dl
	return best

## the rock's tier right now (RE §2.1): base + 1 moving in [3, 25) m/s + 1 grounded/floating
static func tier(kind: String, speed: float, grounded: bool) -> int:
	var t := int(spec(kind).get("tier", 0))
	if speed >= SPEED_TIER[0] and speed < SPEED_TIER[1]: t += 1
	if grounded: t += 1
	return t

## damage of a hit = the tier at impact (RE §2.4). Not applied in E1 (no HP system yet) — a hit marker + a log line.
static func damage(kind: String, speed: float, grounded: bool) -> int: return tier(kind, speed, grounded)

## distance from point p to the player capsule (head → head − PLAYER_TALL), minus nothing (caller compares with radii)
static func dist_to_player(p: Vector3, head: Vector3) -> float:
	var a := head; var b := head - Vector3(0, PLAYER_TALL, 0)
	var ab := b - a; var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)

## the rock's bounding radius (for the hit test and the targeting slack)
static func bound_r(kind: String) -> float:
	var s := spec(kind)
	match str(s.get("shape", "")):
		"cyl", "frustum": return Vector2(float(s.radius), float(s.height) * 0.5).length()
		"sphere": return float(s.radius)
		"box": return (s.size as Vector3).length() * 0.5
	return 0.5

## horizontal radius of the rock (yaw-free: a box's half diagonal on the floor plane)
static func horiz_r(kind: String) -> float:
	var s := spec(kind)
	match str(s.get("shape", "")):
		"cyl", "sphere", "frustum": return float(s.radius)
		"box": return Vector2((s.size as Vector3).x, (s.size as Vector3).z).length() * 0.5
	return 0.5

## does a rock centred at p touch a player whose head is at head? (vertical ranges overlap + horizontal gap ≤ the radii) [inf]
static func touches_player(kind: String, p: Vector3, head: Vector3) -> bool:
	var hh := half_h(kind)
	var top := head.y + 0.15; var bottom := head.y - PLAYER_TALL - 0.2
	if p.y - hh > top or p.y + hh < bottom: return false
	return Vector2(p.x - head.x, p.z - head.z).length() <= PLAYER_R + horiz_r(kind)

# ---------------------------------------------------------------- E2 pure helpers
## Kick: the Δv (world) — a FIXED Δv up, the same for any mass in its band
static func kick_dv(kind: String) -> Vector3: return Vector3.UP * float(KICK_DV.get(kind, 0.0))

## Uppercut: {dv (world), ang (angular IMPULSE, world)} — raw impulse ⇒ heavier = slower; grounded adds the topple
static func uppercut(kind: String, grounded: bool, fwd: Vector3) -> Dictionary:
	var m := mass(kind)
	if m <= 0.0: return {}
	var i: Vector2 = UPPERCUT_GROUNDED_I if grounded else UPPERCUT_FREE_I
	var dv := Vector3.UP * (i.x / m) + fwd * (i.y / m)
	var right := fwd.cross(Vector3.UP).normalized()
	## Godot is right-handed: a rotation about −right turns +Y toward −Z = forward ⇒ the top tips AWAY from the caster
	var ang := -right * (UPPERCUT_TORQUE_K * m) if grounded else Vector3.ZERO
	return {"dv": dv, "ang": ang}

## Stomp: the velocity the rock is SET to (not added)
static func stomp_v() -> Vector3: return Vector3.DOWN * STOMP_DV

## two Straights on one rock make an Explode: within 0.2 s, directions opposite (dot < −0.5)
static func is_double_straight(t0: float, d0: Vector3, t1: float, d1: Vector3) -> bool:
	return absf(t1 - t0) <= DOUBLE_STRAIGHT_S + 1e-6 and d0.normalized().dot(d1.normalized()) < DOUBLE_STRAIGHT_DOT

## the Δv an explosion at c gives a rock of kind at p (0 outside the radius)
static func explode_dv(kind: String, c: Vector3, p: Vector3) -> Vector3:
	var d := p - c; var dl := d.length()
	if dl >= EXPLODE_R or mass(kind) <= 0.0: return Vector3.ZERO
	var dir := d / dl if dl > 1e-3 else Vector3.UP
	return dir * (EXPLODE_I / mass(kind)) * (1.0 - dl / EXPLODE_R)

## the knockback Δv on a player hit by a rock moving at v (from_below: a rock rising into them) — velocities are CLEARED first
static func knockback_dv(v: Vector3, from_below: bool) -> Vector3:
	if from_below: return Vector3.UP * (KNOCK_BELOW_I / PLAYER_BODY_KG)
	var h := Vector3(v.x, 0.0, v.z)
	if h.length() < 1e-3: h = Vector3.FORWARD
	var a := deg_to_rad(KNOCK_UP_DEG)
	return (h.normalized() * cos(a) + Vector3.UP * sin(a)) * (KNOCK_I / PLAYER_BODY_KG)

## the stun (movement off) a hit gives: tier / 3 × 0.7 s × the rock's multiplier (Disc 0)
static func stun_s(kind: String, tier_now: int) -> float:
	return float(tier_now) / 3.0 * 0.7 * float(STUN_MULT.get(kind, 1.0))

## hitstop seconds for a collision whose tiers sum to x (rock-rock); × 2 on a player hit
static func freeze_s(tier_sum: int, player := false) -> float:
	var x := clampf(float(tier_sum), FREEZE_X[0], FREEZE_X[1])
	var f: float = lerpf(FREEZE_F[0], FREEZE_F[1], (x - FREEZE_X[0]) / (FREEZE_X[1] - FREEZE_X[0]))
	return f * PHYS_DT * (FREEZE_PLAYER_X if player else 1.0)

## rock vs rock: who breaks — the LOWER tier; equal ⇒ both [inf: RE §2.4 "Break rule", not traced in asm]
static func breaks(tier_a: int, tier_b: int) -> Array:
	if tier_a == tier_b: return [true, true]
	return [tier_a < tier_b, tier_b < tier_a]

## (hr7a-1116, list 7A — Zeke 11-16 17:3x "the one that you have held can survive a couple of hits") A HELD rock (an earth Hold or
## a hand grip) has DURABILITY: a clash that the tier rule says breaks it is SURVIVED HELD_SURVIVE_HITS times (a crack, a chip, a
## bump of HELD_CRACK_KNOCK m/s); the next such hit breaks it. Hits the tier rule doesn't break with cost nothing. Un-held rocks:
## RUMBLE's tier rule unchanged. The count resets when nobody holds it any more. Server-authoritative (earth_casts._rock_hits).
## LUMEN deviation from RUMBLE (it has no held durability) [inf: 2 hits, 2.5 m/s].
const HELD_SURVIVE_HITS := 2
const HELD_CRACK_KNOCK := 2.5
## a hand grip pulls with only HGRAB_N per hand: a 2.5 m/s bump on a 150 kg Ball carries it ~1.5 m from a still hand ⇒ the grip
## SLIPS (0.6 m / 0.4 s) and the durability resets (earth_rk7a G15c, measured). 1 m/s ≈ 0.24 m out and back [inf]
const HELD_GRIP_KNOCK := 1.0
## → true if this rock really breaks: the tier rule's verdict, unless it is held and has hits left (cracks = hits it already took)
static func held_breaks(would_break: bool, held: bool, cracks: int) -> bool:
	return would_break and not (held and cracks < HELD_SURVIVE_HITS)

## the principal moments of inertia of the rock's primitive (body frame: box x/y/z; cylinder axis = y; sphere)
static func inertia_diag(kind: String) -> Vector3:
	var s := spec(kind); var m := mass(kind)
	match str(s.get("shape", "")):
		"box":
			var z: Vector3 = s.size
			return Vector3(z.y * z.y + z.z * z.z, z.x * z.x + z.z * z.z, z.x * z.x + z.y * z.y) * (m / 12.0)
		"cyl", "frustum":                                           # (a frustum ≈ a cylinder of its mean radius)
			var r := (float(s.radius) + float(s.get("top_radius", s.radius))) * 0.5; var h := float(s.height)
			var ix := m * (3.0 * r * r + h * h) / 12.0
			return Vector3(ix, 0.5 * m * r * r, ix)
		"sphere":
			var i := 0.4 * m * float(s.radius) * float(s.radius)
			return Vector3(i, i, i)
	return Vector3.ONE * maxf(m, 1.0)

# ================================================================ E3 (earthE3-1114): Parry, Hold, Flick, Explode [data RE §2.3]
## PARRY: clears all velocity, FLOAT (no gravity) for 3.0 s, breaks the moment the rock moves faster than 0.1 m/s. One per rock:
## a second Parry on a floating rock CANCELS the float (StopAndDontExecute) instead of stacking. RE §2.3 lists no grounded
## process ⇒ LUMEN targets FREE rocks only (like Stomp) [inf: the "—" read as "not a target"].
const PARRY_S := 3.0
const PARRY_BREAK_V := 0.1
## HOLD (L/R): a velocity PD toward the HOLD POINT on the ray from the lowered head through the holding hand:
##   P = H + n·(hand − H) + ½·n2·unit(hand − H),  H = head + (0, −0.15, 0)        [asm HoldModifier.ConstructHoldPosition]
## n / n2 by mass band ≤150 / ≤300 / ≤450 / >450 (HoldNRangeList / HoldN2RangeList). Output × 2500 (free; anti-gravity on) /
## × 1500 (grounded: slides on a ground rail, y locked). Ends at 8 m/s = THE THROW. HoldLeft (mirrored pose, LEFT hand) and
## HoldRight (normal pose, RIGHT hand) are separate: a second SAME-side hold on a rock cancels the first; a left + a right share.
const HOLD_HEAD_DROP := 0.15
const MASS_BANDS := [150.0, 300.0, 450.0]          ## ≤150 / ≤300 / ≤450 / >450
const HOLD_N := [3.0, 2.5, 2.0, 2.5]
const HOLD_N2 := [0.5, 1.0, 1.5, 2.0]
const HOLD_P := 1.0
const HOLD_D := [Vector3(8, 8, 8), Vector3(9, 9, 9), Vector3(11, 13, 11), Vector3(15, 18, 15)]   ## [data] (y differs for heavy)
const HOLD_GAIN := 2500.0
const HOLD_GROUNDED_GAIN := 1500.0
const HOLD_BREAK_V := 8.0
## THE PD's TIME BASE [inf, flagged]: RUMBLE's PIDController runs in FixedUpdate at 50 Hz; its gains only give a sane hold if the
## D term is per-FRAME (Δerror per 0.02 s step, not per second): per-second D = 8 would damp a Disc with ζ ≈ 20 (a 8 s crawl);
## per-frame gives ζ ≈ 0.3–0.4 for EVERY band (Disc 0.40, Ball 0.37, Pillar 0.27, Wall 0.28) — the consistency is the evidence.
## So LUMEN runs the PD per second at 90 Hz with D_sec = D × 0.02 (RE §4.3 "write them per second"). The I term stays PER
## SECOND: per-frame (I / 0.02) makes the Flick UNSTABLE (Disc: s³ + 1.2 s² + 10 s + 50, Routh 1.2·10 < 50 — the unit suite saw
## a flicked Disc diverge 9 m), and RUMBLE's flick is not unstable ⇒ the integral is per second [inf, flagged].
const PID_FRAME := 0.02
## FLICK: velocity PD P 1, I 0.1, D 6 / 7 / 8.5 by mass (bands ≤150 / ≤300 / >300 [inf: three values, the first bands]) × 1000,
## anti-gravity; ANGULAR PD P 1, I 0.05, D 10, × 6 toward the orientation the two hands set (the rock's up = lower → upper
## hand [inf]); no speed break, no time limit; BREAKS when the rock is 3.5 m from its flick point [inf: "gets 3.5 m away"];
## a re-cast REPLACES the old one (StopAndReplace). Not on grounded rocks [wiki].
const FLICK_P := 1.0
const FLICK_I := 0.1
const FLICK_D := [6.0, 7.0, 8.5]
const FLICK_GAIN := 1000.0
const FLICK_AP := 1.0
const FLICK_AI := 0.05
const FLICK_AD := 10.0
const FLICK_TORQUE := 6.0              ## [inf] applied as an angular ACCELERATION (Unity ForceMode not traced): ζ ≈ 0.24
const FLICK_BREAK_R := 3.5
const PID_I_MAX := 2.0                 ## [inf] the integral is clamped (m·s) — a rock pinned behind a wall can't wind it up
## EXPLODE: marks the rock (permanent); when it BREAKS (a clash, or hitting scenery [inf]) ⇒ the r 3 m / 1000 blast (frees
## grounded rocks, players get knockback only) — the same blast as the Double-Straight.
const EXPLODE_ON := ["broke", "hit scenery"]
const HOLD_LOST_R := 20.0              ## [inf] LUMEN guard: a held rock 20 m from its hold point (pinned, the holder teleported) drops

static func mass_band(m: float, bands := MASS_BANDS) -> int:
	for i in bands.size():
		if m <= float(bands[i]): return i
	return bands.size()

## the HOLD POINT (RE §2.3): head, hand = world positions
static func hold_point(kind: String, head: Vector3, hand: Vector3) -> Vector3:
	var b := mass_band(mass(kind))
	var h := head + Vector3.DOWN * HOLD_HEAD_DROP
	var d := hand - h
	var u := d.normalized() if d.length() > 1e-4 else Vector3.FORWARD
	return h + d * float(HOLD_N[b]) + u * (0.5 * float(HOLD_N2[b]))

## Hold's D gains (per-frame, RUMBLE units) for this rock
static func hold_d(kind: String) -> Vector3: return HOLD_D[mass_band(mass(kind))]
static func flick_d(kind: String) -> float: return float(FLICK_D[mini(mass_band(mass(kind)), 2)])

## one PD step of a hold, per second: the Δv to add this tick. e = point − pos, ev = point's velocity − rock's velocity.
## grounded: × 1500 and horizontal only (the rail). Anti-gravity is NOT in here (gravity_scale 0 while held).
static func hold_dv(kind: String, e: Vector3, ev: Vector3, dt: float, grounded := false) -> Vector3:
	var m := mass(kind)
	if m <= 0.0: return Vector3.ZERO
	var d := hold_d(kind) * PID_FRAME
	var f := (e * HOLD_P + Vector3(d.x * ev.x, d.y * ev.y, d.z * ev.z)) * (HOLD_GROUNDED_GAIN if grounded else HOLD_GAIN)
	if grounded: f.y = 0.0
	return f / m * dt

## one PID step of a flick (ie = the clamped integral of e, in m·s): the Δv to add this tick
static func flick_dv(kind: String, e: Vector3, ev: Vector3, ie: Vector3, dt: float) -> Vector3:
	var m := mass(kind)
	if m <= 0.0: return Vector3.ZERO
	var f := (e * FLICK_P + ie * FLICK_I + ev * (flick_d(kind) * PID_FRAME)) * FLICK_GAIN
	return f / m * dt

## the flick's angular step: rotation error (axis·angle, world) + ω ⇒ the Δω to add this tick (an angular acceleration × 6)
static func flick_dw(err: Vector3, w: Vector3, iw: Vector3, dt: float) -> Vector3:
	return (err * FLICK_AP + iw * FLICK_AI - w * (FLICK_AD * PID_FRAME)) * FLICK_TORQUE * dt

## the orientation a flick turns the rock to: up = from the lower hand to the upper hand, forward = the caster's yaw
static func flick_basis(lower: Vector3, upper: Vector3, fwd: Vector3) -> Basis:
	var up := upper - lower
	up = up.normalized() if up.length() > 1e-3 else Vector3.UP
	var f := fwd - up * fwd.dot(up)
	if f.length() < 1e-3: f = up.cross(Vector3.RIGHT)
	return Basis.looking_at(f.normalized(), up)

## axis × angle that turns basis a into basis b (world)
static func rot_err(a: Basis, b: Basis) -> Vector3:
	var q := (b.orthonormalized() * a.orthonormalized().inverse()).get_rotation_quaternion()
	if q.w < 0.0: q = -q
	var ang := 2.0 * acos(clampf(q.w, -1.0, 1.0))
	var ax := Vector3(q.x, q.y, q.z)
	return Vector3.ZERO if ax.length() < 1e-6 else ax.normalized() * ang

static func parry_breaks(v: Vector3) -> bool: return v.length() > PARRY_BREAK_V
static func hold_throws(v: Vector3) -> bool: return v.length() >= HOLD_BREAK_V

## ================================================================ E4 MOVEMENT: Jump, Dash, Sprint (earthE4-1114, list: none)
## [data] /data/re_work/rumble stacks "Jump" + "RockSlide" (the Dash) + "Sprinting_EMPTY", PlayerMovement + JointControl dumps.
## Jump  : AddForceToPlayerModifier Force 300, ForceMode Impulse, RigidbodyTarget Both, up, ClearActiveRails ⇒ Δv 300/40 = 7.5 m/s
##         up, ADDED (FilterOutAdditiveForce 0) and it ENDS a Dash rail. Grounded only (movement types Normal|Slide), on combat
##         floor or a rock (LUMEN: WORLD or ROCK under the feet — the same ground rule as the structures).
## Dash  : AddForceRailedToPlayerModifier Force 4.5 × mass (MultiplyForceByMass), Impulse ⇒ Δv 4.5 m/s, Horizontal, along the
##         caster's forward (Space 1), on a RAIL whose axis is (0, 0, 4) [inf: the axis length = the rail length ⇒ 4 m], ground
##         collision + the movement PID OFF while railed (no friction, no stick), detach = StartReached | EndReached |
##         VelocityTreshold (0.075 m/s) | VelocitySignFlip (10 frames) | RailOverride (DetachConditions 31; NOT Grounded) and the
##         velocity is KEPT on detach (resetPositionalMomentumOnDetach 0). Grounded only, like Jump.
## Sprint: SprintingPoseSet = [Sprint (Normal), Sprint (Mirrored)], no cooldown. A sprint pose resets a 0.46 s timer and records
##         the heading; while the timer runs and the heading holds (dot ≥ 0.8) the factor grows 0.8/s up to 2.4; otherwise it
##         falls 12/s [inf: the update body isn't traced — this is what the field names + tooltips say]. It multiplies the stick
##         velocity: speed × (1 + factor) [inf: "multiplies", and factor 0 must still walk].
## LUMEN choices: Jump Δv × √(tracking scale) (a body ×s tall jumps ×s high — the A jump's rule); the Dash rail keeps GRAVITY +
## the ground (RUMBLE's joint holds the body level; LUMEN's XR body must stay on its floor — off a ledge you fall, the rail
## carries on horizontally); sprint speed is capped at my avatar's own sprint (Gait) — LUMEN's comfort ceiling.
const JUMP_I := 300.0
const JUMP_DV := JUMP_I / PLAYER_BODY_KG          ## 7.5 m/s
const DASH_DV := 4.5                              ## m/s along the caster's yaw-forward (impulse 4.5 × mass)
const DASH_RAIL_M := 4.0                          ## [inf] the rail axis (0, 0, 4) ⇒ EndReached 4 m along it
const RAIL_FLIP_S := 10 * PHYS_DT                 ## velocitySignFlipFrameCount 10 at 50 Hz ⇒ 0.2 s moving backwards on the rail
const DASH_MAX_S := 2.0                           ## [inf] LUMEN guard: no rail lasts longer (4 m at 4.5 m/s = 0.89 s)
const SPRINT_MAX := 2.4                           ## maxSprintVectorLength
const SPRINT_ACCEL := 0.8                         ## sprintAccelerationRate (per second)
const SPRINT_DECEL := 12.0                        ## sprintDeAccelerationRate (per second)
const SPRINT_DECEL_AFTER := 0.46                  ## sprintDeAccelerationTime: a sprint pose keeps it growing this long
const SPRINT_HEADING_DOT := 0.8                   ## sprintHeadingDeaccelerationDot: turn > ~37° ⇒ it falls

static func jump_dv(tracking_scale := 1.0) -> Vector3: return Vector3.UP * JUMP_DV * sqrt(clampf(tracking_scale, 0.25, 4.0))
static func dash_dv(fwd: Vector3) -> Vector3:
	var f := Vector3(fwd.x, 0.0, fwd.z)
	return (f.normalized() if f.length() > 1e-4 else Vector3.FORWARD) * DASH_DV

## one Dash rail tick (pure). rail = {axis, speed, from, t, back_t}; pos = the body now. → [velocity along the rail (Vector3) or
## null when it detached, why ("" while railed)]. measured_v = the body's real velocity along the axis last tick (a wall stops it).
static func rail_step(rail: Dictionary, pos: Vector3, measured_v: float, dt: float) -> Array:
	var ax: Vector3 = rail.axis
	var along: float = (pos - (rail.from as Vector3)).dot(ax)
	rail.t = float(rail.t) + dt
	if along >= float(rail.get("len", DASH_RAIL_M)): return [null, "end reached"]   # (7A) a HELD dash extends its rail
	if along < -0.05: return [null, "start reached"]
	if float(rail.t) > 0.1 and absf(measured_v) < RAIL_DETACH_V: return [null, "stopped"]
	rail.back_t = float(rail.back_t) + dt if measured_v < 0.0 else 0.0
	if float(rail.back_t) >= RAIL_FLIP_S: return [null, "sign flip"]
	if float(rail.t) > float(rail.get("max_s", DASH_MAX_S)): return [null, "too long"]
	return [ax * float(rail.speed), ""]

## one sprint tick (pure): → [factor, timer]
static func sprint_step(f: float, timer: float, dt: float, heading_ok: bool) -> Array:
	timer = maxf(timer - dt, 0.0)
	if timer > 0.0 and heading_ok: f = minf(f + SPRINT_ACCEL * dt, SPRINT_MAX)
	else: f = maxf(f - SPRINT_DECEL * dt, 0.0)
	return [f, timer]

static func sprint_mult(f: float) -> float: return 1.0 + clampf(f, 0.0, SPRINT_MAX)

# ---------------------------------------------------------------- E5 (earthE5-1114): RIDING ROCKS + FLIGHT
## RUMBLE has NO flight code (RE §E5, kit §2.5): it falls out of two rules — (1) a rock under your feet is castable ground (Jump,
## Dash, structures), (2) a held / flicked / straighted rock you stand on carries you. "Higher hands = a faster rise" emerges
## by itself: the Hold point is set from YOUR head + hand, the rock carries your head up, the point rises with it.
## LUMEN adds the comfort rails (kit §6.7 + skill vrgame-interaction-physics): the camera is never rolled/pitched (carry = the
## rock's LINEAR velocity only, never its spin), a ridden rock's speed is capped, a fast-spinning rock SHEDS its rider.
const RIDE_HEAD_MIN := 0.9               ## [inf] a rider's head is 0.9 … 2.3 m above the rock's top (crouched … tall)
const RIDE_HEAD_MAX := 2.3
const RIDE_EDGE := 0.2                   ## [inf] … and over its footprint (+ 0.2 m: a heel off the edge still stands)
const RIDE_MAX_H := 6.5                  ## [inf] ridden: horizontal speed cap (kit §6.7 starts at 8; 6.5 keeps |v| < Hold's 8 m/s throw
const RIDE_MAX_UP := 4.0                 ##        with the 4 m/s climb on top — the cap itself must never throw a ridden held rock)
const RIDE_MAX_DOWN := 6.0               ## [inf] a ridden rock may fall faster than it climbs, but not freefall-fast
const SHED_W := deg_to_rad(90.0)         ## kit §6.7: a ridden rock spinning above ~90°/s sheds its rider (no carry) instead of turning him
const MOUNT_BREAK_V := 4.0               ## RUMBLE "lift before you fall, or your feet break the rock": feet landing on a FREE rock ≥ 4 m/s
                                         ## relative (downward) ⇒ the rock breaks (kit §6.7)
const REMOUNT_S := 0.6                   ## [inf] a rider back on the SAME rock within this of leaving it = the same ride (the rock's own
                                         ## landing bounce, a hop) — never a new mount, so never "feet broke it" (earthpow R15b)
const DISC_LIFT_BREAK_V := 1.5           ## [inf] "a Disc glides but breaks if you try to gain height": a ridden Disc climbing faster
                                         ## than this breaks
const HEAD_V_GAP_S := 0.3               ## [inf] the server's head-velocity estimate: samples further apart than this …
const HEAD_V_TELEPORT := 30.0            ## … or moving faster than this are a gap / teleport / respawn ⇒ v = 0 (never a "fall" that
                                         ## breaks the rock under a player who just arrived — caught by unit C36, a stale sample)
const RIDE_STRAIGHT_RECOIL := false      ## [inf] Straight-ing the rock you STAND on gives no recoil (you and the rock move as one)

## the top of a rock (its highest point if upright) at centre p
static func top_y(kind: String, p: Vector3) -> float: return p.y + half_h(kind)

const RIDE_LAG_S := 0.2                  ## [inf] the server sees a head ~1–2 stream frames late: a rider who is ALREADY on a moving
                                         ## rock keeps riding within |v_h| × this extra edge (else the lag "steps him off" at speed
                                         ## and his own rock hits him)

## is a player whose head is at `head` standing on a rock of `kind` centred at p? (the server's rider test — heads only;
## extra = more edge slack, for a rider already on it while it moves)
static func on_top(kind: String, p: Vector3, head: Vector3, extra := 0.0) -> bool:
	var dh := head.y - top_y(kind, p)
	if dh < RIDE_HEAD_MIN or dh > RIDE_HEAD_MAX: return false
	return Vector2(head.x - p.x, head.z - p.z).length() <= horiz_r(kind) + RIDE_EDGE + extra

## the ridden comfort cap on a rock velocity (horizontal ≤ RIDE_MAX_H, climb ≤ RIDE_MAX_UP, and — only while hands DRIVE it —
## fall ≤ RIDE_MAX_DOWN). A rock nobody drives falls freely: capping it would make it fall slower than its rider (he'd come off it
## and land on it — earthpow R15b).
static func ride_cap(v: Vector3, driven := true) -> Vector3:
	var h := Vector2(v.x, v.z).limit_length(RIDE_MAX_H)
	return Vector3(h.x, clampf(v.y, -RIDE_MAX_DOWN if driven else -INF, RIDE_MAX_UP), h.y)

const MOUNT_FALLING_V := 1.0             ## [inf] the mount rule is about the PLAYER landing: his head must be falling at least this fast

## does a rider landing on a rock break it? (HE is falling, and his feet meet it ≥ MOUNT_BREAK_V faster than it moves)
static func mount_breaks(rider_v: Vector3, rock_v: Vector3) -> bool:
	return rider_v.y <= -MOUNT_FALLING_V and (rider_v.y - rock_v.y) <= -MOUNT_BREAK_V

## a rock coming UP into a player (≥ MOUNT_BREAK_V faster than him, he isn't falling onto it) is a hit from BENEATH (E2), not a
## mount: he is not its rider (mp/earth2mp: a Disc spawned rising beside the caster's feet "broke under his feet")
## RISE_INTO_V, not MOUNT_BREAK_V: you mount a rock by stepping or landing ONTO it, never by it coming up under you — a Disc
## still rising 1.5…4 m/s as it flew under the caster beside it made him its "rider" and its own lift broke it (mp/earth2mp K5,
## red 2/4 on E5). A rider re-landing on the SAME ride (REMOUNT_S) is not asked this.
const RISE_INTO_V := 1.0                 ## [inf] a rock coming up ≥ this faster than a not-falling head is passing / hitting, not carrying
static func rises_into(rider_v: Vector3, rock_v: Vector3) -> bool:
	return rider_v.y > -MOUNT_FALLING_V and (rock_v.y - rider_v.y) >= RISE_INTO_V

## … and a player going UP away from a rock (≥ RISE_INTO_V faster than it climbs) is not landing on it either: you mount by coming
## DOWN onto a rock or resting on it, never while flying off it (mp/earth2mp K5 run 3: the caster, launched +6.7 m/s, "mounted" a
## Disc sweeping under him at 14 m/s while it rose 4.1 ⇒ lift-break). Not latched: a jump from the floor still lands on the rock.
static func lifts_off(rider_v: Vector3, rock_v: Vector3) -> bool:
	return (rider_v.y - rock_v.y) >= RISE_INTO_V

## what the rock carries its rider with: its LINEAR velocity (never its spin — no roll/pitch of the camera); spinning faster than
## SHED_W ⇒ nothing (the rider is shed: friction alone, he slides off). → [carry velocity, shed?]
static func carry(rock_v: Vector3, rock_w: Vector3) -> Array:
	if rock_w.length() > SHED_W: return [Vector3.ZERO, true]
	return [rock_v, false]

# ================================================================ 7A (e7a-earth-1115, list: 7A) — Zeke's 6C headset test 11-15
## Every constant below is a LUMEN tuning on top of RUMBLE's numbers (which stay above, untouched); the source of each is named.
## LIFETIME (Zeke 21:38/21:46 "pillars took a really long time to go", the 7A brief: "~8 s"). NOTE: this is ZEKE's spec, NOT RUMBLE's
## data — our RE (research/rumble_re_2026-11-14.md §2.1) found NO timer in RUMBLE (returnToPoolTimed = 0; rocks die on the
## Environment layer / out of bounds / breaking), so the "RUMBLE: 8 s" in the 6C test notes was a hypothesis. Every rock
## lives LIFE_S from its birth; a modifier on it (it is being USED) keeps it alive ≥ MOD_KEEP_S more; then it SINKS back into
## the ground over SINK_S (kinematic, no hits) and ends "sank". A held/flicked/parried rock never sinks while it is held.
## (fb8b-earth-1120, DK-D8-7 + DK-D8-63, Zeke 11-18: "if it just disappears after five seconds you can't really use it") — the
## timer now counts from the LAST TOUCH, not from birth: every touch / hold / earthbend / hand grab / standing on it / a palm on
## it, by ANYONE, restarts the full LIFE_S; it sinks only untouched for LIFE_S (or broken). LIFE_S grew 8 → 10.5 ("2–3 s more").
const LIFE_S := 10.5                     ## [tune] DK-D8-7: 8 + 2.5
const MOD_KEEP_S := 4.0                  ## (world stones only now: earth lets go of a world stone this long after its last use)
const SINK_S := 1.0
const SURF_LINGER_S := LIFE_S            ## (DK-D8-9) the board left after a real surf gets the NORMAL earth timer (was 5 s)
const PIECE_SIT_S := 5.0                 ## fracture pieces sit this long, then sink (Zeke: "pieces sit ~5 s then sink")
const PIECE_SINK_S := 1.2
const TOUCH_REACH := 0.12                ## [tune] DK-D8-7: a palm this near a rock's surface counts as touching it
## the life left (s) — < 0 = time to sink. last_touch = the newest of its birth and its last touch.
static func life_left(last_touch: float, now: float, life := LIFE_S) -> float:
	return last_touch + life - now

## (DK-D8-7) is a palm at world point `palm` touching a rock of `kind` with transform xf? (its real shape, + reach)
static func palm_touches(kind: String, xf: Transform3D, palm: Vector3, reach := TOUCH_REACH) -> bool:
	var s := spec(kind)
	if s.is_empty() or not palm.is_finite(): return false
	var l := xf.affine_inverse() * palm
	match str(s.get("shape", "")):
		"sphere": return l.length() <= float(s.radius) + reach
		"cyl":
			var dr := maxf(Vector2(l.x, l.z).length() - float(s.radius), 0.0)
			var dy := maxf(absf(l.y) - float(s.height) * 0.5, 0.0)
			return Vector2(dr, dy).length() <= reach
		"frustum":
			var hh := float(s.height) * 0.5
			var dr := maxf(Vector2(l.x, l.z).length() - frustum_r(kind, clampf(l.y, -hh, hh)), 0.0)
			var dy := maxf(absf(l.y) - hh, 0.0)
			return Vector2(dr, dy).length() <= reach
		"box":
			var hs := (s.size as Vector3) * 0.5
			var d := Vector3(maxf(absf(l.x) - hs.x, 0.0), maxf(absf(l.y) - hs.y, 0.0), maxf(absf(l.z) - hs.z, 0.0))
			return d.length() <= reach
	return false

## HOLD / FLICK, TIGHT (Zeke 22:06: "the trailing is the MECHANIC … he wants it TIGHTER" for Hold AND Flick; 22:0x: use it as a
## SHIELD). RUMBLE's PD (ζ ≈ 0.3, a springy lag) is replaced by a critically-damped velocity FOLLOW: the rock's velocity goes to
## the hold point's velocity + error / TAU, limited by the earth power's acceleration (Zeke 22:10: the rock keeps its real mass;
## EARTHBENDING gives the force) — heavier rocks get less acceleration (√(150/m)), so a Wall still feels heavier than a Disc.
## Same SHAPE as BONELAB / B&S holding (a stiff linear drive with a FORCE CAP — research/bonelab_bas_physics_internals_2026-11-13.md:
## BONELAB chest→hand linear drive spring 40 000 / damper 2 000 / max force 250 × armMult; B&S controller→item 5000 / 100, cap
## 3000 N, damper × max(1, M/2)), but the NUMBERS are LUMEN's: the earth power is far stronger than an arm (Zeke 22:10), so the cap
## is an ACCELERATION (≈ 24 kN on a 150 kg Ball, ≈ 39 kN on the 400 kg Wall) — none of these numbers is BONELAB's or RUMBLE's.
## RUMBLE's own PD lag is the thing Zeke rejected.
const TIGHT_HOLD := true
const HOLD_TAU := 0.07                   ## s: error closes with this time constant (≈ 3 frames at 45 Hz — "rigid", not springy)
const FLICK_TAU := 0.09
const HOLD_ACCEL := 160.0                ## m/s² for a 150 kg rock (Ball); × √(150/m), clamped 70 … 220
static func hold_accel(kind: String) -> float:
	var m := maxf(mass(kind), 1.0)
	return clampf(HOLD_ACCEL * sqrt(150.0 / m), 70.0, 220.0)

## one TIGHT follow step: → the rock's new velocity. v = its velocity now, e = point − rock, pv = the point's velocity.
static func tight_v(kind: String, v: Vector3, e: Vector3, pv: Vector3, dt: float, tau := HOLD_TAU, grounded := false) -> Vector3:
	var want := pv + e / maxf(tau, 1e-3)
	if grounded: want.y = 0.0
	var dv := (want - v).limit_length(hold_accel(kind) * dt)
	var out := v + dv
	if grounded: out.y = 0.0
	return out

## THROW-RELEASE (Zeke 22:04 decision: "releasing a held/flicked rock should FLY OFF WITH THE ARM'S MOMENTUM", Flick too). The
## client tells the server the moment its hands LEAVE the Hold/Flick pose (pose_recognizer.matches_loose); the rock flies off
## at the hold point's velocity (the arm's swing × the hold lever n), capped. A slow release (< RELEASE_MIN_V) is a DROP.
## The old auto-throw (rock ≥ 8 m/s) is replaced by a HAND-speed one: the hand itself ≥ THROW_HAND_V (a natural VR throw is 3–6
## m/s; 8 m/s of rock was what Zeke never reached — 21:50/21:59 "I thought I had thrown it").
const RELEASE_MIN_V := 1.5
const THROW_MAX_V := 22.0
const THROW_HAND_V := 4.5
const RELEASE_LOST_S := 0.12             ## client: the hands must be out of the pose this long (tracking jitter) to release
## (solid9-1123, DK-9-S, Zeke 11-22 22:45–22:46 VR) THE FLICK IS KEPT WHILE YOU STEER, NOT WHILE YOU HOLD ITS CAST POSE: "when I
## raise my hand it gets out of my flick" · "the flick allows me to rotate whatever" · "flick it BEHIND me then WHIPLASH it forward"
## · "it just kind of FALLS OUT of my hands". Root cause: the keep test was the CAST pose (both hands within 2.2 × 0.25 m of the
## flick pose's places, fingers within 76°) ⇒ raising the steering hand ~0.5 m or winding it behind the head left the "pose" ⇒
## after RELEASE_LOST_S a release ⇒ a slow hand = a DROP. Now: kept while EITHER hand is up (≥ FLICK_KEEP_Y × head height —
## anywhere around you: raised, out to the side, behind the head, crossed); you let go by dropping BOTH hands (arms down) or a
## Stomp; and the WHIPLASH throws it — the steering hand (relative to the head) swung ≥ THROW_HAND_V roughly FORWARD (within
## ~60° of where you face, FLICK_WHIP_DOT) — a wind-up backwards/upwards is never a throw.
const FLICK_KEEP_Y := 0.6                ## [tune] × the head height above the floor (1.62 m head ⇒ 0.97 m, above the belt)
const FLICK_WHIP_DOT := 0.5              ## [tune] the swing's direction · your facing (horizontal) at least this ⇒ a forward whip
static func flick_kept(head_y: float, left_y: float, right_y: float) -> bool:
	return maxf(left_y, right_y) >= FLICK_KEEP_Y * maxf(head_y, 0.5)
## hand_v = the steering hand's velocity RELATIVE to the head (m/s); fwd = the caster's facing
static func flick_whip(hand_v: Vector3, fwd: Vector3) -> bool:
	var f := Vector3(fwd.x, 0.0, fwd.z)
	if hand_v.length() < THROW_HAND_V or f.length() < 1e-4: return false
	return hand_v.normalized().dot(f.normalized()) >= FLICK_WHIP_DOT
static func release_v(point_v: Vector3, rock_v: Vector3) -> Vector3:
	if point_v.length() < RELEASE_MIN_V: return rock_v.limit_length(RELEASE_MIN_V)
	return point_v.limit_length(THROW_MAX_V)

## LOOK TARGETING (Zeke 21:59/22:2x: "modifiers target the rock you are LOOKING AT", "aiming = where you LOOK picks the rock, so you
## can do the hand movement off to your left", "outline should track moving targets", ANY rock). → rid or −1. eye = the head, look
## = its forward (with pitch). A rock is a candidate within LOOK_R; its score = the angle from the look ray to the rock's centre
## MINUS its angular radius (a big Wall is easy to look at — 21:57 "all modifiers fail on walls"), must be ≤ LOOK_CONE_DEG.
## Moving and in-flight rocks count (combo: shoot a disc → flick it → grab it). The rock under my feet still wins (surf).
const LOOK_R := 9.0
const LOOK_CONE_DEG := 16.0
static func pick_look(eye: Vector3, look: Vector3, rocks: Array, rising_too := false) -> int:
	if look.length() < 1e-4: return -1
	var lk := look.normalized()
	var best := -1; var best_s := INF
	for r in rocks:
		if bool(r.get("under", false)): return int(r.rid)
		if bool(r.get("spawning", false)) and not rising_too and not bool(r.get("look_spawning", false)): continue
		var d: Vector3 = (r.pos as Vector3) - eye
		var dl := d.length()
		if dl > LOOK_R or dl < 1e-3: continue
		var rad := bound_r(str(r.get("kind", "ball")))
		var ang := rad_to_deg(acos(clampf(d.normalized().dot(lk), -1.0, 1.0)))
		var ar := rad_to_deg(asin(clampf(rad / maxf(dl, rad + 1e-3), 0.0, 1.0)))
		var s := ang - ar
		if s > LOOK_CONE_DEG: continue
		# (rocklook-1122, the 20:44 root cause) a rock my look ray passes INSIDE (ang ≤ ar) is scored by how CENTRAL the ray is in it
		# (ang / ar: 0 = dead centre … 1 = its edge), always ahead of rocks the ray misses. The old "ang − ar" let a near Wall's huge
		# bounding sphere (ar ≈ 55° at 1.5 m) outscore a Ball whose centre I was looking straight at — Zeke's straight "punched HIS
		# wall instead of the ball I had just spawned" while he looked at the ball (powers8d patched it with own_fresh; removed).
		if ang <= ar: s = -1.0 + ang / maxf(ar, 1e-3) + dl * 0.01
		else: s += dl * 0.25                                    # ties (two rocks both in the cone, neither hit): the nearer one
		if s < best_s: best_s = s; best = int(r.rid)
	return best

## (rocklook-1122, DK-8D-3) THE ROCK RULE — ONE rule for every earth move that acts on a rock (Straight, Kick, Uppercut, Stomp,
## Parry, Hold L/R, Flick, Explode) and for EVERY caster: VR, desktop, bots, NPCs, Iris's body, tests (Zeke 11-22 17:4x: "the rock
## that you look at is the one that you do things with … everyone uses the same rule. Nothing changes the rules saying prefer the
## one just spawned"). The server's pick (earth_casts._pick), the caster's prediction and the look outline all call this:
##   1. the rock under my feet (surf / ride it)
##   2. the rock I LOOK at (pick_look: head ray, LOOK_CONE_DEG, LOOK_R) — ANY rock: mine, another player's, the world's. If that rock
##      is still RISING the move has NO target (LOOK_RISING) — it never falls through to some other rock behind or beside it
##   3. nothing in the look cone ⇒ RUMBLE's PieCastFront (pick_target) — unchanged
## There is no owner / kind / age preference anywhere (powers8d's own_fresh "my just-spawned rock first" was removed).
## To use a rock, LOOK at it — aim_head() is how bots, NPCs, Iris's body and tests turn their head onto one.
const LOOK_RISING := -3
static func look_target(eye: Vector3, look: Vector3, feet: Vector3, fwd: Vector3, rocks: Array, pie := true) -> int:
	var rid := pick_look(eye, look, rocks, true)
	if rid != -1:
		for r in rocks:
			if int(r.rid) == rid and bool(r.get("spawning", false)) and not bool(r.get("under", false)): return LOOK_RISING
		return rid
	return pick_target(feet, fwd, rocks) if pie else -1

## a head at `eye` LOOKING at `at` (yaw + pitch) — the way a non-VR caster aims the rock rule. yaw_fwd(aim_head(e, a)) = the flat
## direction to `at`; the pose recogniser reads the yaw frame only, so a pitched head strikes the same poses.
static func aim_head(eye: Vector3, at: Vector3) -> Transform3D:
	var d := at - eye
	if d.length() < 1e-3: return Transform3D(Basis(), eye)
	var up := Vector3.UP if absf(d.normalized().y) < 0.995 else Vector3.BACK
	return Transform3D(Basis.looking_at(d.normalized(), up), eye)

## JUMP = A ROCK PILLAR LAUNCH (Zeke 21:34 "a PILLAR OF ROCK shoots up under you and launches you", 22:1x "+1 m more height",
## "the forward angle scales with your RUN SPEED", "must NEVER DAMAGE the jumper"). The pillar is a real (short) rock that rises
## fast under the feet and sinks again; the launch Δv is what a +1 m higher jump needs, tilted forward by the run speed.
const JUMP_EXTRA_M := 4.0               ## [tune] (fb8b DK-D8-13, Zeke: "THREE more METRES higher than now") 1.0 → 4.0
const JUMP_TILT_MAX_DEG := 35.0
const JUMP_TILT_RUN_V := 6.0             ## m/s horizontal at which the launch tilt is full
const JUMP_PILLAR_LIFE_S := LIFE_S     ## (fb8b DK-D8-14) a normal earth rock now: the touch timer (was 1.2 s)
const JUMP_SOLID_S := 0.45              ## [tune] DK-D8-14: after its rise, the pillar turns SOLID (bodies stand on it, hands stop) …
## … but ONLY once no player is inside it (earthpow R11b: a fixed delay turned it solid around a jumper who hadn't left — Jolt's
## depenetration fired him up at 30 m/s, 47 m). A player = the capsule head → head − PLAYER_TALL − 0.2 (the feet), PLAYER_R wide.
static func player_inside(kind: String, xf: Transform3D, head: Vector3) -> bool:
	var hh := half_h(kind)
	var top := xf.origin.y + hh; var bottom := xf.origin.y - hh
	var feet_y := head.y - PLAYER_TALL - 0.2
	if feet_y > top - 0.02 or head.y < bottom: return false                 # standing ON it (or above / below) is fine
	return Vector2(head.x - xf.origin.x, head.z - xf.origin.z).length() < horiz_r(kind) + PLAYER_R + 0.05
## (fb8b DK-D8-13) SHOVE must climb as high as LAUNCH (the same jump, a different feel): its pillar speed v = travel / rise has to
## reach √(2 g (h_launch − JUMP_TOP_ABOVE)) ⇒ rise = travel / that (2.87 + 4 = 6.87 m, travel 1.0 m ⇒ 0.0877 s);
## earth_jump_mode_unit J4 (the maths) + earth_8b_unit B3 (a real body, both modes) hold it there.
const JUMP_PILLAR_RISE_S := 0.1914      ## (DK-D8-14: travel 2.0 m, top 1.3 m above ⇒ v 10.45 m/s; was 0.0877 for the 1.0 m box)
static func jump_launch_dv(tracking_scale: float, hvel: Vector3) -> Vector3:
	var base := JUMP_DV * sqrt(clampf(tracking_scale, 0.25, 4.0))
	var h0 := base * base / (2.0 * 9.81)
	var up := sqrt(2.0 * 9.81 * (h0 + JUMP_EXTRA_M * sqrt(clampf(tracking_scale, 0.25, 4.0))))
	var hv := Vector3(hvel.x, 0.0, hvel.z)
	var k := clampf(hv.length() / JUMP_TILT_RUN_V, 0.0, 1.0)
	if k < 1e-3: return Vector3.UP * up
	var tilt := deg_to_rad(JUMP_TILT_MAX_DEG * k)
	return (Vector3.UP * cos(tilt) + hv.normalized() * sin(tilt)) * up
## the tilt (rad) the launch pillar leans along the run direction (the same k)
static func jump_tilt(hvel: Vector3) -> float:
	return deg_to_rad(JUMP_TILT_MAX_DEG * clampf(Vector2(hvel.x, hvel.z).length() / JUMP_TILT_RUN_V, 0.0, 1.0))

## JUMP MODE "shove" (Zeke 11-16 12:5x — Settings ▸ Powers ▸ Earth jump: Launch | Shove): no set launch speed — the launch PILLAR's
## top physically pushes the feet. Its top rises from 2·hh − JUMP_TOP_ABOVE below the floor to JUMP_TOP_ABOVE above it in
## JUMP_PILLAR_RISE_S (earth_casts._jump_pillar), so it meets the feet at t_contact and carries them at its own speed v along its
## (run-tilted) axis until t_end, then lets go: the body flies with what the pillar gave it (≈ 8.3 m/s ⇒ ~3.5 m + the 0.25 m push).
const JUMP_TOP_ABOVE := 1.3            ## [tune] (fb8b DK-D8-14 "taller") the pillar's flat top ends this far above the floor (was 0.25)
static func shove_profile() -> Dictionary:
	var hh := half_h("launch")
	var travel := 2.0 * hh
	var v := travel / JUMP_PILLAR_RISE_S
	return {"v": v, "t_contact": JUMP_PILLAR_RISE_S * (travel - JUMP_TOP_ABOVE) / travel, "t_end": JUMP_PILLAR_RISE_S, "push_m": JUMP_TOP_ABOVE}
## the pillar's axis for a run velocity (up, leaned INTO the run by jump_tilt) — the push direction
static func pillar_axis(hvel: Vector3) -> Vector3:
	var hv := Vector3(hvel.x, 0.0, hvel.z)
	var tilt := jump_tilt(hvel)
	if tilt <= 0.0 or hv.length() < 1e-3: return Vector3.UP
	return (Vector3.UP * cos(tilt) + hv.normalized() * sin(tilt)).normalized()

## DASH, HOLDABLE + TAPERING (Zeke 22:06: "a big burst at the start, like something shoved you from behind, then holding keeps you
## going with speed slowly TAPERING off"; a ROCK BURST erupts behind). Burst DASH_BURST_V, then while the Dash pose is still held
## (loosely) the rail is extended and its speed decays toward DASH_HOLD_MIN_V with DASH_TAPER_TAU; ≤ DASH_HOLD_MAX_S.
const DASH_BURST_V := 7.0
const DASH_TAPER_TAU := 1.1
const DASH_HOLD_MIN_V := 3.0
const DASH_HOLD_MAX_S := 3.0
static func dash_speed(t: float, held: bool) -> float:
	if not held: return DASH_BURST_V if t < 0.15 else maxf(DASH_DV, DASH_BURST_V * exp(-(t - 0.15) / 0.35))
	return maxf(DASH_HOLD_MIN_V, DASH_BURST_V * exp(-t / DASH_TAPER_TAU))

## SURF (Zeke 22:2x: "with earth equipped, ANY sprint automatically becomes the earth sprint — like SURFING on the ground … a rock
## disc under your feet … ALWAYS GROUND-BOUND"). Earth sprint factor ≥ SURF_ON_F, or the stick run speed ≥ SURF_ON_V ⇒ a disc rides
## under the feet (a look only, the feet stay on the ground); stopping ⇒ a REAL disc is left there for SURF_LINGER_S.
const SURF_ON_V := 3.2                   ## (no longer a surf gate since solid9-1123 DK-9-S — kept for reference/tests) m/s horizontal (LUMEN's arm-swing run tops ~3–4.5; walking is ~1.4)
const SURF_OFF_S := 0.35                 ## below the speed this long = stopped
## (fb8b-earth-1120, DK-D8-8) SURF NEEDS THE PLAYER'S OWN FORWARD INTENT — speed alone started it, and a Disc/Straight RECOIL (a
## backward jolt up to PLAYER_MAX_DV 12 m/s) crossed SURF_ON_V ⇒ a surf disc under him, surfing BACKWARDS. Zeke's spec: the
## JOYSTICK COMPLETELY FORWARD **and** actually SPRINTING (the earth arm-pump sprint) THAT way — all of: stick forward ≥
## SURF_STICK_FWD with little sideways, sprint factor ≥ SURF_SPRINT_F, horizontal speed ≥ SURF_ON_V, and moving along the
## look-forward the stick points (dot ≥ SURF_ALIGN_DOT). A recoil is never forward + never a stick ⇒ never a surf.
const SURF_STICK_FWD := 0.85             ## [tune] stick y (forward) at least this ("completely forward", with slack for the stick's ring)
const SURF_STICK_SIDE := 0.5             ## [tune] … and |x| at most this
const SURF_SPRINT_F := 0.05              ## [tune] the earth sprint factor must be running (arm pump), not just the stick
const SURF_ALIGN_DOT := 0.8              ## [tune] the body's horizontal velocity within ~37° of the stick's forward
## (solid9-1123, DK-9-S, Zeke 11-23 01:2x) SURF STARTS ON THE SPRINT INPUT, NOT ON A SPEED: "surfing must not depend on reaching a
## speed — it starts whenever you SPRINT: stick forward + stick pressed, OR stick forward + the arm-swing sprint motion". The old
## gate also wanted horizontal speed ≥ SURF_ON_V (3.2 m/s) and ONLY the earth arm-pump pose (sprint_f) as the sprint ⇒ the normal
## sprint (stick click / arm swing, movement_armswing) never surfed, and a slow ramp never got there. Now: stick fully forward +
## `sprint` (a bool = the sprint INPUT, or a float = the earth sprint factor ≥ SURF_SPRINT_F) ⇒ surf, from a standstill too.
## The recoil guard stays (DK-D8-8), as a DIRECTION check only: once the body moves faster than SURF_GUARD_V it must move the way
## you look (a recoil/knock is backwards or sideways); slower, it must at least not move backwards; standing still, the input decides.
const SURF_GUARD_V := 1.5                ## [tune] m/s — below this only "not backwards" is checked (you're just starting to sprint)
const SURF_STILL_V := 0.3                ## [tune] m/s — below this no direction at all (standing: the board faces the look)
static func surf_wants(stick: Vector2, sprint, hv: Vector3, look_fwd: Vector3) -> bool:
	var on: bool = bool(sprint) if sprint is bool else float(sprint) >= SURF_SPRINT_F
	if stick.y < SURF_STICK_FWD or absf(stick.x) > SURF_STICK_SIDE or not on: return false
	var h := Vector3(hv.x, 0.0, hv.z)
	var f := Vector3(look_fwd.x, 0.0, look_fwd.z)
	if f.length() < 1e-4: return false
	if h.length() < SURF_STILL_V: return true                         # (near) standing: the input alone (the board faces the look)
	var d := h.normalized().dot(f.normalized())
	if d < 0.0: return false                                           # moving AGAINST the look = a shove, never your sprint
	return h.length() < SURF_GUARD_V or d >= SURF_ALIGN_DOT
const SURF_MULT := 1.35                  ## surfing = faster than the plain run (the earth carries you) — the CAP: × your avatar's run
## (fb8b DK-D8-11, Zeke 11-18 "almost DOUBLE") SURF SPEED. Measured from the code, not the docket's guess: the top earth sprint
## was walk (the stick's max, Gait) × sprint_mult 3.4 ≈ 4.76 m/s — the cap (run 8 × SURF_MULT 1.35 = 10.8) NEVER binds, so raising
## SURF_MULT alone changes nothing. The lever is a surf multiplier on the stick velocity while SURFING (sprint_mult()):
## 4.76 → 9.5 m/s; it stays under the cap for every avatar size (both scale with √leg) — earth_8b_unit G4 checks that.
const SURF_SPEED_X := 2.0                ## [tune] DK-D8-11
## the top ground speed (m/s) the earth sprint gives: the stick at walk speed × the sprint × (surfing: SURF_SPEED_X), capped at
## run × SURF_MULT (power_web_vr._earth_move's rule, as a number)
static func earth_top_speed(walk: float, run: float, surfing: bool, sprint_factor := SPRINT_MAX) -> float:
	return minf(walk * sprint_mult(sprint_factor) * (SURF_SPEED_X if surfing else 1.0), maxf(run * SURF_MULT, walk))

## STACKING (Zeke 21:32 "spawning an earth pillar UNDER another pillar should LIFT that pillar up with it"; RUMBLE: a structure
## summoned under another pushes it up). [data, /data/re_work/rumble/stacks_compact.txt, read 11-15 night]: EVERY SpawnStructure*
## Modifier has UnGroundedOverlappingGroundedStructures=1 (what the new rock overlaps is UN-GROUNDED = freed), and the grounded rises
## are JOINT-driven, physical (JointControl, SpawnForceMultiplier Pillar 0.1 / Cube 0.18 / Wall 0.05, ForceMode 5) with
## KillStructureIfNotSpawnedFully=1 — so in RUMBLE the freed rock is pushed up by physics. LUMEN's rise is kinematic, so the carry
## below (push what stands in the column up onto the riser's top) is the stand-in for the joint push [inf: the joint's exact force
## vs a heavy rock on top — a Wall on a Pillar — is NOT traced; the kill-if-not-spawned-fully case is not modelled]. A rock is CARRIED when its footprint overlaps the riser's (horizontal centre distance < the sum of the two
## horizontal radii × STACK_OVERLAP) and its bottom is within STACK_BAND of the riser's final top … or below it.
const STACK_OVERLAP := 0.85
const STACK_BAND := 0.35
## (rk7a, list 7A) RUMBLE STACKING — WHERE a new rock goes [data, /data/re_work/rumble/stacks_compact.txt + dump/
## RUMBLE.MoveSystem.TargetPointOnFloor.json, read 11-16]: every structure cast targets PointOnFloorInFront (1.5 m ahead,
## FloorSampleMask 768 = the FLOOR layers only, IgnoreStructureTargets 1).
##  · GROUNDED (Pillar/Cube/Wall, SpawnStructureGroundedModifier, NO UseGroundSample): rises from the FLOOR, never from a rock top —
##    what stands there is un-grounded + pushed up on top (stack_carries / the carry) ⇒ PILLAR ON PILLAR = a tower.
##  · UNGROUNDED (Disc/Ball, SpawnStructureNonGroundedModifier UseGroundSample=1, AboveGroundSampleMask 17408 = bit 10 + Move, i.e.
##    STRUCTURES INCLUDED, AboveGroundSpawnFlags 4 = refuse only Environment) ⇒ the sample lands on a rock's TOP ⇒ BALL ON WALL,
##    DISC ON PILLAR.
##  · the cast gate's floor mask 16896 = CombatFloor + Move ⇒ you may cast STANDING on a rock (the grounded floor sample then
##    reaches the real floor under the rock: RIDE_PROBE_EXTRA).
const STACK_PROBE_UP := 2.6              ## [inf] Disc/Ball rock-top sample starts this far above the feet (a Wall is 2.15 tall)
const RIDE_PROBE_EXTRA := 2.5            ## [inf] standing on a rock: the grounded floor sample reaches this much further down
const STACK_EDGE := 0.04                 ## [inf] a stacked rock's centre keeps this inside the top's edge
## LUMEN [inf]: a Ball/Disc sampled onto a rock top is SLID INTO the top's footprint (a sphere on a 0.5 m Pillar top only stays
## if its centre is over the top; RUMBLE's Ball is a lumpy convex mesh that sits, ours is a true sphere that would roll off).
## top_xf = the rock's transform, at = the sampled point. Returns the clamped point (same y).
static func stack_place(top_kind: String, top_xf: Transform3D, kind: String, at: Vector3) -> Vector3:
	var s := spec(top_kind)
	var own := minf(horiz_r(kind), 0.25)
	var bo := top_xf.basis.orthonormalized()
	var l := bo.transposed() * (at - top_xf.origin)
	match str(s.get("shape", "")):
		"box":
			var hs := (s.size as Vector3) * 0.5
			var mx := maxf(0.0, hs.x - minf(own, hs.x) - STACK_EDGE)
			var mz := maxf(0.0, hs.z - minf(own, hs.z) - STACK_EDGE)
			l.x = clampf(l.x, -mx, mx); l.z = clampf(l.z, -mz, mz)
		"cyl", "frustum":                                           # (a frustum: its flat TOP is what you stack on)
			var lim := maxf(0.0, float(s.get("top_radius", s.radius)) - own - STACK_EDGE)
			var v := Vector2(l.x, l.z)
			if v.length() > lim: v = v.normalized() * lim if v.length() > 1e-6 else Vector2.ZERO
			l.x = v.x; l.z = v.y
		_:
			l.x = 0.0; l.z = 0.0                                        # a ball top: dead centre (and it will still roll — RUMBLE too)
	var w := top_xf.origin + bo * l
	return Vector3(w.x, at.y, w.z)
## a rock top is flat enough to stack on (a tipped-over Pillar's side is fine — a box face — but a top tilted > 35° is not)
const STACK_MAX_TILT_DEG := 35.0
static func stackable_top(normal: Vector3) -> bool:
	return normal.normalized().dot(Vector3.UP) >= cos(deg_to_rad(STACK_MAX_TILT_DEG))
static func stack_carries(riser_kind: String, riser_xz: Vector3, riser_top_y: float, kind: String, p: Vector3, bottom_y: float) -> bool:
	var dh := Vector2(p.x - riser_xz.x, p.z - riser_xz.z).length()
	if dh > (horiz_r(riser_kind) + horiz_r(kind)) * STACK_OVERLAP: return false
	return bottom_y <= riser_top_y + STACK_BAND and bottom_y >= riser_top_y - half_h(riser_kind) * 2.0 - 0.3

## (rk7a, list 7A) HAND GRAB — earth rocks are REAL heavy objects your HANDS can take (Zeke 7A §6: "solid to hands AND GRABBABLE
## BY HAND (heavy), earthbending supplies the force"). The server stays the rock's ONE authority (the modifiers, the life, the
## stream all live there); a grabbing hand is a FORCE-LIMITED SPRING from the hand to the grab point on the rock, every hand
## (yours, a friend's) SUMS = co-op. Shape = B&S's controller→item position drive [research/bonelab_bas_physics_internals_2026-11-13
## §1.1: spring 5000, damper 100, cap 3000 N]; the CAP is LUMEN's own Strength rule instead (strength.gd: one hand lifts ≈ 32 kg
## × G at Strength 1.0 / an 80 kg body — "too heavy to lift by hand", Zeke 11-05) ⇒ a hand drags a Ball, four hands lift a Disc,
## nobody lifts a Wall — but a rock an earth HOLD carries (anti-gravity) goes where your hands push it.
const HGRAB_K := 5000.0                  ## N/m   [B&S controller→item position spring]
const HGRAB_D := 100.0                   ## N·s/m [B&S damper]
const HGRAB_N := 32.0 * 9.80665          ## N per hand [LUMEN strength.gd one-hand lift 32 kg × G ≈ 314 N]
const HGRAB_REACH := 0.30                ## [inf] server: the palm must be this near the rock's surface (stream latency + tracking)
const HGRAB_SLIP_M := 0.6                ## [inf] the hand this far from its grab point …
const HGRAB_SLIP_S := 0.4                ## … this long ⇒ the grip slips (BONELAB/B&S break a grip joint on force; ours on stretch)
const HGRAB_MAX_PER_ROCK := 8            ## [inf] four people, two hands each
## one hand's pull on its grab point p (velocity v_p) toward the hand
static func hand_force(hand: Vector3, p: Vector3, v_p: Vector3) -> Vector3:
	return (HGRAB_K * (hand - p) - HGRAB_D * v_p).limit_length(HGRAB_N)
## a GROUNDED rock is planted (RUMBLE's ground joint); hands TIP it over when their horizontal pull × the grab height beats its
## weight's righting moment (m g × half the narrowest footprint) ⇒ two hands at the top tip a Pillar (or a Wall across its thin side); a Cube needs five.
static func half_footprint(kind: String) -> float:
	var s := spec(kind)
	match str(s.get("shape", "")):
		"box": return minf((s.size as Vector3).x, (s.size as Vector3).z) * 0.5
		"cyl", "sphere", "frustum": return float(s.radius)
	return 0.25
static func hands_tip(kind: String, f_h: float, height: float) -> bool: return hands_tip_moment(kind, f_h * maxf(height, 0.0))
static func hands_tip_moment(kind: String, tau_h: float) -> bool:
	return tau_h > mass(kind) * 9.80665 * half_footprint(kind)

## BREAKING (Zeke 22:15 "rocks break only above an impact SPEED — a light tap must NOT break them"; glass breakables: energy vs
## toughness). A rock-vs-rock event still follows RUMBLE's tier rule, but a break also needs ½ m v² ≥ TOUGH_J × mass … i.e. a
## relative speed ≥ BREAK_V. Pieces: FRACTURE_N chunks, glass-style prebaked (deterministic per rid).
const BREAK_V := 6.5
const FRACTURE_N := 6
static func can_break(rel_speed: float) -> bool: return rel_speed >= BREAK_V

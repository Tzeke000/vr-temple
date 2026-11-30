class_name LegCatch
extends RefCounted
## LEDGES (docket P3, Zeke 11-04 22:43, his "real physics" version): a jump keeps the run-up momentum (no air steering — the
## bodies have none), and when my shins meet a ledge in the air my LEGS CATCH IT: a knee comes up onto the top and the
## leg steps me up and onto it. Research (street_1105 report): a Boneworks-style physics body jumps with its legs and has no
## "magical force"; character controllers catch ledges at the apex with a step height (the "mantle height on the way down").
## Here the reach is what a leg can do from where my feet ARE in the air (a high step ≈ 0.55 m above the feet: knee to
## hip height), so a standing jump (XR 3.0 m/s ⇒ feet +0.46 m) lands a box ≈ 1 m high and a waist-high wall is a mantle
## for the hands instead. The step only goes ON in the direction I'm actually moving, or pressing against the face I
## touch — open air never steers.
## Used by player_flat.gd (desktop) and movement_legcatch.gd (VR). Pure collision queries on the body's own shape.
##
## SIZE (street-1105 after avatarscale/stride-1105): the numbers below are for a body of the reference size. `s` = the body's
## size ÷ that (VR: rig_xr.tracking_scale — avatar eye ÷ my real eye; XR Tools already makes my capsule ×s). A body ×s tall
## is dynamically similar (Gait's Froude scaling): LENGTHS ×s (a leg reaches ×s high, ×s far ahead), SPEEDS ×√s (the leg
## lifts and steps ×√s faster — the same scaling as its walk and jump take-off), TIMES ×√s. The momentum over the top is
## the RUN-UP's: the faster of my speed now and my speed at take-off (the face I hit can already have braked me this tick).

const REACH := 0.55            ## m: the highest top a leg can get onto, above where my feet are right now
const MIN_RISE := 0.12         ## m: lower than this the capsule just slides over it (or the floor step handles it)
const TOUCH := 0.14            ## m: a face this close in front counts as "my shins are against it" (standing jump)
const RISE_MPS := 2.6          ## how fast the leg lifts me (≈ a quick stair step; the XR jump itself is 3.0 m/s)
const STEP_MPS := 1.3          ## the slowest I step on over the top (a standing jump-and-step has no run-up)
const MAX_FALL := 4.0          ## m/s: falling faster than this the leg can't catch (a drop, not a step)

## A ledge my leg can catch, moving `dir` (horizontal unit vector) from where the body is now: {} or
## {rise: m above the feet, top: Vector3 (point on the walkable top), dir}. `ahead` = how far ahead it looks (m).
static func find(body: CharacterBody3D, dir: Vector3, ahead: float, s := 1.0) -> Dictionary:
	dir.y = 0.0
	if dir.length() < 0.01: return {}
	dir = dir.normalized()
	s = _s(s)
	var reach := REACH * s; var min_rise := MIN_RISE * s
	var xf := body.global_transform
	var fwd := dir * maxf(ahead, 0.05)
	if not body.test_move(xf, fwd): return {}                           # nothing in front: open air never steers
	# the TOP: rays down just past my front (r ≈ 0.2–0.3), from a leg's reach above my feet (a ray that starts inside a
	# taller wall hits nothing ⇒ too tall for a leg: the hands' mantle)
	var space := body.get_world_3d().direct_space_state
	var top := Vector3.INF
	for past: float in [0.3, 0.45, 0.6]:
		var probe: Vector3 = xf.origin + Vector3.UP * (reach + 0.05 * s) + dir * (ahead + past * s)
		var q := PhysicsRayQueryParameters3D.create(probe, probe + Vector3.DOWN * (reach + 0.05 * s - min_rise * 0.5), body.collision_mask)
		q.exclude = [body.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty() or (hit.normal as Vector3).y < 0.7: continue
		top = hit.position; break
	if not top.is_finite(): return {}
	var need := top.y - xf.origin.y
	if need < min_rise or need > reach: return {}
	# room to get up there: no ceiling over me for the rise, and free to go on over the top once risen (a slot = no)
	var up := Vector3.UP * (need + 0.03 * s)
	if body.test_move(xf, up): return {}
	if body.test_move(xf.translated(up), fwd + dir * 0.25 * s): return {}
	return {"rise": need, "top": top, "dir": dir}

## The direction (or ZERO) the legs would go: my momentum if I have some, else the way I push against a face I touch, else
## the way I RAN before I jumped (`run_up`, my take-off velocity): a face I hit low on the way up eats my momentum, and a
## jump timed a little late meets it below a leg's reach — but I ran at it and jumped, so at the apex my legs still go for
## the top. (Only a face within TOUCH counts — find() needs one — so open air still never steers.)
## → [dir, ahead]
static func intent(hv: Vector3, wish: Vector3, delta: float, s := 1.0, run_up := Vector3.ZERO) -> Array:
	hv.y = 0.0; wish.y = 0.0; run_up.y = 0.0
	s = _s(s)
	if hv.length() > 0.4 * sqrt(s): return [hv.normalized(), hv.length() * delta + TOUCH * s]
	if wish.length() > 0.1: return [wish.normalized(), TOUCH * s]
	if run_up.length() > 0.4 * sqrt(s): return [run_up.normalized(), TOUCH * s]
	return [Vector3.ZERO, 0.0]

## One step of an active catch (both bodies): the velocity to move with, or Vector3.INF when it's done.
## st = {t, rise_to (feet y to reach), dir, fwd (m/s on over the top), from (start pos)}
static func step_velocity(body: CharacterBody3D, st: Dictionary, delta: float) -> Vector3:
	st.t = float(st.t) + delta
	var y := body.global_position.y
	var dir: Vector3 = st.dir
	var moved := (body.global_position - (st.from as Vector3)).dot(dir)
	var sc := float(st.get("s", 1.0))
	var risen := y >= float(st.rise_to) - 0.01 * sc
	if float(st.t) > 0.6 * sqrt(sc) or (risen and moved > 0.35 * sc): return Vector3.INF
	var vy := 0.0 if risen else minf(RISE_MPS * sqrt(sc), (float(st.rise_to) + 0.01 * sc - y) / delta)
	return dir * float(st.fwd) + (st.side as Vector3) + Vector3.UP * vy   # the momentum along the ledge stays

## `run_up` = my horizontal velocity at take-off (ZERO if unknown): the step goes on at the run-up's speed even when the face
## already braked `hv` this tick
static func start(body: CharacterBody3D, c: Dictionary, hv: Vector3, s := 1.0, run_up := Vector3.ZERO) -> Dictionary:
	var dir: Vector3 = c.dir
	s = _s(s)
	hv.y = 0.0; run_up.y = 0.0
	return {"t": 0.0, "rise_to": (c.top as Vector3).y + 0.02 * s, "dir": dir, "s": s,
		"fwd": maxf(maxf(hv.dot(dir), run_up.dot(dir)), STEP_MPS * sqrt(s)),
		"from": body.global_position, "side": hv - dir * hv.dot(dir), "rise": c.rise}

## falling faster than this the leg can't catch (m/s, a body ×s)
static func max_fall(s := 1.0) -> float: return MAX_FALL * sqrt(_s(s))

static func _s(s: float) -> float: return clampf(s, 0.25, 4.0) if is_finite(s) else 1.0

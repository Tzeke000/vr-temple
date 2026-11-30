extends RefCounted
## MY GLIDE GETS UNSTUCK (bm7a_botmove-1116, 7A §8 — Zeke 11-15 21:2x in the city: "your body got STUCK ON A BUILDING while
## moving"). The follow controller has its own A* + time-to-impact (iris_follow.gd); a plain {"cmd":"move"} glide flew a
## straight line and pressed on whatever wall was in it forever. Now a progress watch on the glide, then an escalating way out
## — the ladder companion AI uses (wall-follow "bug" detour → plan → vertical → recovery hop), each rung bounded in time:
##   1   SIDE: follow the wall on the freer side — a fan of level feelers on THAT side picks the next detour point ≤ DETOUR_M
##       off, again and again, until the straight line to the target is clear (then the target), ≤ SIDE_S
##   2   PATH: the follow mode's A* (a planner = an idle iris_follow instance: plan_begin / plan_tick / plan_aim) to the
##       target; I fly its farthest straight-line point until I'm there or it stalls
##   3   RISE: straight up (as far as is free, ≤ RISE_M) — over a wall / roof edge, then the target again
##   4   OTHER SIDE: the wall-follow again on the side rung 1 didn't take, ≤ SIDE_S × 1.6
##   5   HOP: a teleport to the target when it's a free spot ≤ HOP_MAX_M away (a "short" hop the server's head check takes —
##       net.gd _tp_claim_ok; a longer one would be refused), else I GIVE UP: the move ends where I am + an event says why.
##       Never a silent press on a wall.
## Feelers are a hair SLIMMER than my eye (the rig's free_along): pressed on a wall, a full-size feeler starts touching it and
## reads every direction as blocked.
## Whole ladder ≤ GIVE_UP_S from the first stall. PURE of the world: the rig hands in callables (unit/unstick_unit drives a fake
## wall map): free_along(a, u, len) -> metres free, free_at(p) -> bool; planner optional.
const STUCK_S := 1.0                 ## this long with < PROG_FRAC of the wanted motion actually made ⇒ stuck
const PROG_FRAC := 0.3
const DETOUR_M := 3.0
const DETOUR_MIN_M := 1.2            ## a feeler freer than this is worth flying
const DETOUR_S := 2.5                ## a detour not reached in this long ⇒ the next rung
const SIDE_S := 6.0                  ## a wall-follow (rung 1) this long without a clear line ⇒ the next rung (rung 4: × 1.6)
const PLAN_WAIT_S := 3.0             ## the A* search may take this long (a few ms a tick) before I give the rung up
const PATH_S := 20.0                 ## …and flying its path this long
const RISE_M := 4.0
const HOP_MAX_M := 6.0
const GIVE_UP_S := 30.0              ## the whole ladder, first stall → resolved or given up
const RESOLVE_M := 1.0               ## (tf7c-1116) an episode is RESOLVED only once I'm this much nearer the target than at its first
                                     ## stall: a moment of free flight that gets me nowhere (down off a rise inside a sealed room) used to
                                     ## reset the ladder to rung 1 — first_t with it — so GIVE_UP_S never fired: 9 "resolved" laps in 34 s,
                                     ## no hop, no give-up = the silent press forever (unstick_unit U3; class guard U7)
const FAN_DEG := [45.0, -45.0, 70.0, -70.0, 90.0, -90.0, 120.0, -120.0, 150.0, -150.0]
const RUNG_NAMES := ["", "side", "path", "rise", "other side", "hop"]

var free_along: Callable              ## (a: Vector3, u: Vector3, len: float) -> float
var free_at: Callable                 ## (p: Vector3) -> bool
var planner = null                    ## plan_begin(me, target) · plan_tick() -> 0 working / 1 ready / −1 failed · plan_aim(me) -> Vector3|null
var detour := Vector3.INF            ## where I'm flying instead of the target (INF = the target)
var rung := 0                        ## 0 fine · 1 side · 2 path · 3 rise · 4 other side · 5 hop / give up
var side_sign := 0                   ## the wall-follow side rung 1 took (+1 / −1: the feelers' turn sign)
var side_t := -1.0                   ## when the current wall-follow began
var stuck_t := 0.0
var first_t := -1.0                  ## when this stuck episode began (my clock)
var stall_d := INF                   ## (tf7c) my distance to the target at the episode's first stall
var rung_t := -1.0                   ## when the current rung / detour began
var pathing := false
var t := 0.0                         ## my own clock (sum of deltas — testable)
var last_why := ""
var stats := {"stalls": 0, "sidesteps": 0, "paths": 0, "path_fail": 0, "rises": 0, "hops": 0, "gave_up": 0, "resolved": 0, "longest_s": 0.0}

func _init(fa: Callable, ft: Callable, pl = null) -> void:
	free_along = fa; free_at = ft; planner = pl

func reset(resolved := true) -> void:
	if rung > 0 and resolved:
		stats.resolved += 1; stats.longest_s = maxf(float(stats.longest_s), t - first_t)
	detour = Vector3.INF; rung = 0; stuck_t = 0.0; first_t = -1.0; rung_t = -1.0; pathing = false; side_sign = 0; side_t = -1.0; stall_d = INF

## where to glide this tick. me / target: positions; wanted / got: last tick's asked + actual motion. Returns
## {aim: Vector3, act: "" | "hop" | "give_up", why?, rung}. The caller does the hop / give-up (it owns teleports + events).
func tick(me: Vector3, target: Vector3, wanted: Vector3, got: Vector3, delta: float) -> Dictionary:
	t += delta
	if me.distance_to(target) < 0.3:
		reset(); return _out(target, "")
	var stalled: bool = wanted.length() > 1e-3 and got.length() < wanted.length() * PROG_FRAC
	if stalled: stuck_t += delta
	elif got.length() > wanted.length() * 0.6: stuck_t = maxf(stuck_t - delta * 2.0, 0.0)
	if first_t >= 0.0 and t - first_t > GIVE_UP_S:
		pathing = false; detour = Vector3.INF; rung = 4
		return _climb(me, target, "out of time")
	# the rung in hand
	if pathing:
		var ps: int = planner.plan_tick()
		if ps == 0:
			if t - rung_t > PLAN_WAIT_S: pathing = false; stats.path_fail += 1; return _climb(me, target, "the search took too long")
			return _out(me, "")                                    # thinking: hold still a moment
		if ps < 0: pathing = false; stats.path_fail += 1; return _climb(me, target, "no path")
		var a = planner.plan_aim(me)
		if a == null or t - rung_t > PATH_S: pathing = false; return _climb(me, target, "path ran out")
		if stuck_t >= STUCK_S: pathing = false; return _climb(me, target, "stalled on the path")
		return _out(a, "")
	if detour != Vector3.INF:
		if me.distance_to(detour) < 0.4:
			var siding: bool = (rung == 1 or rung == 4) and side_sign != 0
			if siding and not clear_to(me, target):
				detour = Vector3.INF
				if t - side_t >= SIDE_S * (1.6 if rung == 4 else 1.0):
					return _climb(me, target, "the wall goes on")    # (straight on up the ladder — not back along the wall)
				var nd = sidestep(me, target, side_sign)          # WALL-FOLLOW: the next detour on the same side
				if nd == null: return _climb(me, target, "cornered")
				detour = nd; rung_t = t; stats.sidesteps += 1
				return _out(detour, "")
			detour = Vector3.INF; stuck_t = 0.0; rung_t = t        # reached + clear: the target again
		elif t - rung_t > DETOUR_S or stuck_t >= STUCK_S:
			detour = Vector3.INF; return _climb(me, target, "couldn't reach the detour")
		else: return _out(detour, "")
	# flying free toward the target again after a rung: the episode is over
	if rung > 0 and not stalled and stuck_t <= 0.0 and rung_t >= 0.0 and t - rung_t > 0.6 and me.distance_to(target) < stall_d - RESOLVE_M: reset()
	if stuck_t < STUCK_S: return _out(target, "")
	return _climb(me, target, "stalled")

func _climb(me: Vector3, target: Vector3, why: String) -> Dictionary:
	stuck_t = 0.0
	if first_t < 0.0: first_t = t; stats.stalls += 1; stall_d = me.distance_to(target)
	rung += 1; rung_t = t; last_why = why
	if rung == 1:
		var d = sidestep(me, target, 0)
		if d != null:
			var to := target - me; to.y = 0.0
			side_sign = 1 if (to.normalized() if to.length() > 0.05 else Vector3.FORWARD).signed_angle_to(Vector3(d.x - me.x, 0, d.z - me.z), Vector3.UP) >= 0.0 else -1
			detour = d; side_t = t; stats.sidesteps += 1
			return _out(detour, "")
		rung = 2
	if rung == 2:
		if planner != null:
			planner.plan_begin(me, target); pathing = true; stats.paths += 1
			return _out(me, "")
		rung = 3
	if rung == 3:
		var up: float = float(free_along.call(me, Vector3.UP, RISE_M))
		if up > 0.8:
			detour = me + Vector3.UP * (up - 0.3); stats.rises += 1
			return _out(detour, "")
		rung = 4
	if rung == 4:
		side_sign = -side_sign if side_sign != 0 else 1
		var d2 = sidestep(me, target, side_sign)
		if d2 != null:
			detour = d2; side_t = t; stats.sidesteps += 1
			return _out(detour, "")
		rung = 5
	var took := t - first_t
	if me.distance_to(target) <= HOP_MAX_M and free_at.call(target):
		stats.hops += 1
		var o := _out(target, "hop"); o["why"] = "stuck %.1f s — side/path/rise didn't get me past; a short hop" % took
		reset(); return o
	stats.gave_up += 1
	var g := _out(me, "give_up")
	g["why"] = "stuck %.1f s — no way round (%s), nothing free above, the target is %.0f m off%s" % [took, why, me.distance_to(target),
		"" if free_at.call(target) else " and not a free spot"]
	reset(false); return g

func _out(aim: Vector3, act: String) -> Dictionary: return {"aim": aim, "act": act, "rung": rung}

## is the straight line to the target (its first ≤ 4 m) free?
func clear_to(me: Vector3, target: Vector3) -> bool:
	var tl := target - me
	var span := minf(tl.length(), 4.0)
	return span < 0.05 or float(free_along.call(me, tl.normalized(), span)) >= span - 0.05

## the freest level feeler round the way to the target that still points roughly my way: a detour point, or null.
## sign 0 = either side; +1 / −1 = only the feelers turning that way (a wall-follow keeps its side). Angles are rotations
## about UP (positive = counter-clockwise seen from above), matching signed_angle_to in _climb.
func sidestep(me: Vector3, target: Vector3, sign := 0):
	var to := target - me; to.y = 0.0
	var u := to.normalized() if to.length() > 0.05 else Vector3.FORWARD
	var best = null; var best_s := -INF
	for yd in FAN_DEG:
		if sign != 0 and signf(yd) != float(sign): continue
		var d := u.rotated(Vector3.UP, deg_to_rad(yd))
		var f: float = float(free_along.call(me, d, DETOUR_M))
		if f < DETOUR_MIN_M: continue
		var p := me + d * (f - 0.2)
		var tl := target - p
		var span := minf(tl.length(), 8.0)
		var clear_on: float = float(free_along.call(p, tl.normalized(), span)) / span if span > 0.05 else 1.0
		var s: float = d.dot(u) * 0.6 + (f / DETOUR_M) * 0.4 + clear_on * 1.2
		if s > best_s: best_s = s; best = p
	return best

func status() -> Dictionary:
	return {"rung": rung, "step": RUNG_NAMES[clampi(rung, 0, 5)], "pathing": pathing,
		"detour": [detour.x, detour.y, detour.z] if detour != Vector3.INF else null, "last": last_why, "stats": stats.duplicate()}

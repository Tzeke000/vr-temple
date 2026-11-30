extends RefCounted
## MY FOLLOW MODE (Zeke 10-29, in the big city: "that really cool city and we can BOTH TRAVERSE IT TOGETHER"). Runs INSIDE
## my body (rig_iris.gd), every physics tick.
## (irisbody-1105, Zeke's spec 11-04 22:38: "go the SHORTEST way to where he is THAT SECOND … you have depth perception,
## you know how fast you are going, so you know if you are going to collide" — and 22:49: "when you are already
## FOLLOWING somebody, you should just TELEPORT WITH whoever you are following"). The old controller traced his
## breadcrumb trail; a wall between us with no reachable crumb left me "stuck" for good (11-04: 3974/3974 ticks pressed
## on a NYC building, 1886 m from him, no way out). Now — the way companion AI is usually built (path to a point NEAR the
## player and re-path as they move; local avoidance on top; a recovery teleport on a stuck timer / distance, to a
## validated spot beside them, never onto them):
##  · WHERE HE IS comes from the network (his newest pose + when it landed), never my eyes — out of sight is fine.
##    His velocity + acceleration from his last ~0.25 s of poses, PREDICTED to now: P = p + v·T + ½·a·T².
##  · MY SPOT is DIST from where he is NOW, LEVEL with his head line: behind-beside his travel while he moves, on the level
##    line toward me while he's still (bm7a 11-16: never over his head, never in a fast mover's path — see SLOT_DEG).
##  · CLEAR straight line (a sphere cast, the world only) ⇒ pure pursuit, his speed fed forward ("direct").
##  · BLOCKED ⇒ a SHORTEST PATH: A* over a 2 m grid around the two of us (cells free of the world at my size, any height —
##    round the building or over it, whichever is shorter), searched a few ms a tick, re-planned as he moves; I fly the
##    farthest path point I can reach in a straight line ("path").
##  · TIME-TO-IMPACT (every mode): I cast my own sphere ahead along where I'm about to fly, as far as I need to stop at
##    my speed (v²/2a + a reaction time). Something there ⇒ I steer to the clearest nearby direction (a fan of feelers
##    scored by how close to my way they are), or slow to what I can stop in — I turn BEFORE the wall, not on it.
##  · STUCK (no progress for STUCK_S, no path, or INSIDE a building's shell — a city building is a hollow mesh, so its
##    inside is an empty room with no door): first up-and-over, then I TELEPORT to a free spot beside him (behind him by
##    preference, in his line of sight, not on a teleport pad, not inside anything). Teleports ≥ TP_COOLDOWN_S apart.
##  · HE TELEPORTS (a pose hop: city gate, hub pad, rescue) ⇒ I teleport WITH him (that city built first on my side).
##  · Too close (he stopped, or turned back toward me) ⇒ I hold and ease back to DIST·HOLD_K; I never pass him.
##  · Gaze: along where I'm flying while I travel fast (Zeke 11-15), at him when I'm slow / holding / beside him.
##  · Status effects (bm7a): slowed ⇒ my speeds × the slow (like any player); FROZEN ⇒ I stop dead (knocks still move me).
## My normal slide (rig_iris._slide) still runs on top, so I can never pass THROUGH anything while flying.
## Control: {"cmd":"follow","name":"Zeke","dist":3} · {"cmd":"follow","on":false} · {"cmd":"follow"} = status.
const LEAD_S := 0.05                 ## one-way network latency guess, on top of the pose's measured age
const KP := 2.0                      ## 1/s: how hard I close a position error
const MAX_MPS := 24.0                ## thruster flat out (his web-swing sprint is ≥ 15 m/s; a fling more)
const ACCEL := 16.0                  ## m/s² speeding up
const BRAKE := 26.0                  ## m/s² slowing down / turning
## (d7c-small-1115, Zeke VR 11-14 22:47: "you lag behind when I fly with fire") — MAX_MPS is my CRUISE cap; when HE is faster
## I match him: cap = max(MAX_MPS, his speed × MATCH_K + MATCH_ADD_MPS), never above TOP_MPS (fire flight 2 jets = 36 m/s,
## fire_power.gd FLY_MAX_SPEED×2; web_sling MAX_SPEED 42 is a fling peak). Speeding up gets FAST_ACCEL while he's that fast
## (two jets = 28 m/s² thrust). Still behind by CATCHUP_FAST_M for CATCHUP_FAST_S while he's fast ⇒ teleport beside him
## (allowed for my body) — unit/follow_speed_unit.
const MATCH_K := 1.2
const MATCH_ADD_MPS := 4.0
const TOP_MPS := 48.0
const FAST_ACCEL := 45.0              ## my drone body out-accelerates a 2-jet launch (28 m/s²) or a web fling
const FAST_BRAKE := 60.0              ## …and stops harder when he stops out of fast flight (no flying through him on a landing)
const FAST_HOLD_S := 2.0              ## s the fast accel/brake stay on after he was last fast
const CLOSE_K := 6.0                  ## 1/s: the closing guard's back-off per metre inside the kept gap (at speed only)
const HEADWAY_S := 0.2                ## at speed the kept gap grows by his speed × this (36 m/s ⇒ +7 m: room to stop)
const CATCHUP_FAST_M := 60.0
const CATCHUP_FAST_S := 3.0
const TURN_MPS := 13.0               ## at most this through a 90° path bend
const FF_M := 8.0                    ## his velocity is fed forward fully when I'm on my spot, fading to 0 at this far off
const HOLD_K := 0.85                 ## closer than DIST × this ⇒ hold + ease back…
const HOLD_OUT_M := 0.05             ## …out to DIST less this, then the direct controller settles me on DIST (follow-1110)
const CLEAR_MARGIN := 0.12
const STALE_S := 2.5                 ## no pose from him for this long ⇒ I hover where I am ("lost")
const TELEPORT_M := 4.0              ## a pose hop this big at > TELEPORT_MPS = his teleport (gate, pad, rescue)
const TELEPORT_MPS := 45.0
# shortest path (A*)
const CELL := 2.0                    ## grid cell (m) — streets are ≥ 6 m; doors/gaps finer than this are the slide's job
const OCC_R := 0.55                  ## a cell is free if a ball this big at its centre touches nothing (my eye 0.25 + room)
const PLAN_MS := 2.5                 ## search time per tick
const PLAN_NODES := 12000            ## expansions per plan, then give up (⇒ up-and-over / teleport)
const PLAN_REACH_M := 160.0          ## a plan reaches this far toward my spot (re-planned as I go)
const PLAN_PAD := 24.0               ## the search box: me + the goal, this much round them…
const PLAN_UP := 60.0                ## …and this much above the higher of us (over a building is allowed)
const REPLAN_S := 0.7
# time to impact
const REACT_S := 0.3                 ## reaction time on top of my stopping distance
const FEEL_YAW := [25.0, -25.0, 50.0, -50.0, 80.0, -80.0, 120.0, -120.0]
const FEEL_PITCH := [0.0, 30.0, -30.0, 60.0]
# stuck → escape
const STUCK_S := 2.5                 ## no progress this long ⇒ up-and-over
const OVER_S := 3.0                  ## …tried this long ⇒ teleport beside him
const CATCHUP_M := 400.0             ## no straight way + this far ⇒ teleport beside him (no 2 km flights round a city)
const TP_COOLDOWN_S := 4.0
const INSIDE_EVERY := 0.5
## (follow-1110, DK-61 — Zeke 11-09: "follow <name> at 1 m / 5 m / 3.2 m", any value) the gap is an INPUT, clamped:
## ≥ 1 m — his smallest example; my eye is a 0.25 m ball and rig_iris slows me inside PERSONAL_M (0.6 m) of a face, so
##   closer than ~1 m I'd be in his face / brushing his head (HOLD_K eases me back at 0.85 × the gap = 0.85 m);
## ≤ 30 m — the old cap, kept (no new reason; past it I'm not "with" anyone, and a teleport beside him is capped at
##   TP_SPOT_MAX_M anyway). Out-of-range asks are clamped AND said so in the reply ("clamped"), never silently.
const DIST_MIN_M := 1.0
const DIST_MAX_M := 30.0
const DIST_DEFAULT_M := 3.0
const TP_SPOT_MAX_M := 8.0           ## a teleport lands ≤ this from his head (net.gd TP_FOLLOW_M = 10 refuses farther)
## (bm7a_botmove-1116, 7A §8 — Zeke 11-15 20:50 "you ended up DIRECTLY ABOVE me", 21:15 "your follow at 2 m got in my way
## while skating"): MY SPOT is a SLOT — level with his head line (+ my asked height), BEHIND-BESIDE his travel direction
## while he moves (SLOT_DEG off his trail, on the side I'm already on), and on the level line toward me while he's still.
## It used to be DIST back along the 3-D line toward me: from above him that spot was above him, and the hold eased me
## "away" — straight UP. A fast mover (skater / sprinter) owns a CORRIDOR ahead of him: inside it I YIELD sideways out of
## it (never "back away" down his path). Never in his OVERHEAD CONE (pure: in_overhead_cone).
const SLOT_DEG := 35.0               ## behind-beside: this far off his trail line (0 = right on his trail, 90 = abreast)
const TURN_IN_MPS2 := 8.0            ## (f8) his lateral accel TOWARD my side that folds the slot onto his trail (see slot_goal)
const MOVING_MPS := 1.0              ## he's "travelling" (slot behind his travel) above this horizontal speed
const SIDE_HYST_M := 0.6             ## I switch sides only when this far over his trail line on the other side
const CORRIDOR_MPS := 2.0            ## a fast mover: his path ahead is a corridor I keep out of
const CORRIDOR_S := 2.0              ## …this many seconds of his travel ahead
const CORRIDOR_HALF_M := 1.6         ## …this wide each side of his line (a skater swerves; my eye is 0.5 m)
const CORRIDOR_UP_M := 2.5           ## …and this high/low of his head line
const YIELD_MAX_MPS := 10.0
const CONE_R0_M := 0.9               ## the overhead cone: within this of his head line horizontally…
const CONE_K := 0.6                  ## …widening this much per metre above it
const CONE_UP_M := 0.25              ## …from this far over his head up
const FACE_TRAVEL_MPS := 2.5         ## faster than this (and not holding) ⇒ my eye faces where I'm flying
const FACE_HIM_DEG := 35.0           ## …unless he's within this of my travel direction (then I'm looking at him anyway)
## (f8-follow-1116) PERSONAL SPACE: inside the gap I also fly straight OUT from him (level), SPACE_K × how far inside. The slot is
## 35° off his trail, so its correction is mostly ALONG his travel — on the inside of his turn (he curves toward my side) it
## barely pushed me out and he swept me to 1.84 m of a 4 m gap (mp/follow F8; follow_dist_unit D7). The pre-bm7a goal sat on
## the line toward me, so its whole error was this term. SPACE_K 4 (= 2 × KP): KP alone left the 3.2 m right-turn case at
## 1.92 m (D7 floor 1.92); 4 → 1.99, and 2.81 m at 4 m (the pre-bm7a goal: 2.08 / 2.88).
const SPACE_K := 4.0
static func space_v(me: Vector3, P: Vector3, d: float) -> Vector3:
	var away := Vector3(me.x - P.x, 0, me.z - P.z)
	var g := me.distance_to(P)
	if g >= d or away.length() < 0.05: return Vector3.ZERO
	return away.normalized() * SPACE_K * (d - g)

var rig                              ## rig_iris.gd
var active := false
var who := ""                        ## display name (case-insensitive match)
var dist := 3.0
var height := 0.0                    ## extra height over his head line (m)
var look := true                     ## I manage my own gaze while following
var _fv := Vector3.ZERO              ## my follow velocity (the controller's state)
var _last_raw := Vector3.INF
var _last_raw_t := -1.0
var _v := Vector3.ZERO
var _a := Vector3.ZERO
var mode := "off"                    ## direct | path | plan | over | teleport | hold | yield | frozen | lost | gone | off
var _aim := Vector3.ZERO
var _lost_since := -1.0
var _path: Array[Vector3] = []       ## the current shortest path (me → my spot), waypoints
var _path_goal := Vector3.INF
var _path_t := -99.0
var _search = null                   ## an A* search under way (Dictionary) or null
var _plan_failed_t := -99.0
var _prog_t := 0.0                   ## progress watch: when I last got ≥ 1 m nearer my spot
var _prog_best := INF
var _prog_pos := Vector3.INF
var _over_since := -1.0
var _fast_hold := 0.0
var _fast_far_since := -1.0            ## (d7c-small-1115) seconds he's been fast + far ahead of me (catch-up hop timer; <0 = not)
var _tp_busy := false
var _tp_last := -99.0
var _inside_t := 0.0
var _side := 0                       ## (bm7a) which side of his trail my slot is on: +1 right, −1 left, 0 = not chosen
var face := "him"                    ## (bm7a) where my eye was put this tick: him | travel
var stats := {"ticks": 0, "direct": 0, "path": 0, "plan": 0, "over": 0, "hold": 0, "lost": 0, "teleport": 0,
	"max_mps": 0.0, "teleports_with": 0, "teleports_unstuck": 0, "plans": 0, "plan_fail": 0, "plan_ms_max": 0.0,
	"avoid_steers": 0, "avoid_brakes": 0, "blocked_ticks": 0, "max_actual_mps": 0.0, "inside": 0,
	"yield": 0, "frozen": 0, "cone_fix": 0, "face_travel": 0}

# ---------------------------------------------------------------- (bm7a) the slot — PURE (unit/follow_slot_unit drives these)
## is `p` in the overhead cone of a head at `head`? (above his head line, horizontally within a cone widening upward)
static func in_overhead_cone(p: Vector3, head: Vector3) -> bool:
	var up := p.y - head.y
	if up < CONE_UP_M: return false
	return Vector2(p.x - head.x, p.z - head.z).length() < CONE_R0_M + CONE_K * up

## is `p` inside a fast mover's corridor? (he's at `head` moving `v`; horizontal speed ≥ CORRIDOR_MPS)
static func in_corridor(p: Vector3, head: Vector3, v: Vector3) -> bool:
	var vh := Vector3(v.x, 0, v.z)
	var s := vh.length()
	if s < CORRIDOR_MPS: return false
	var t := vh / s
	var rel := p - head
	if absf(rel.y) > CORRIDOR_UP_M: return false
	var relh := Vector3(rel.x, 0, rel.z)
	var along := relh.dot(t)
	if along < -0.5 or along > s * CORRIDOR_S + 1.0: return false
	return (relh - t * along).length() < CORRIDOR_HALF_M

## my slot: [goal, side]. P = his (predicted) head line incl. my height; v = his velocity; me = where I am; d = the gap;
## side_prev = last tick's side (hysteresis); fwd = his facing (horizontal) for when nothing else says which way.
## Moving ⇒ behind-beside his TRAVEL (SLOT_DEG off it, my side). Still ⇒ level toward me (from right overhead: behind his
## facing). The goal is level with P; an asked height h adds a horizontal floor (≥ CONE math) so it can't sit over him.
## (f8-follow-1116) acc = his acceleration: while he TURNS TOWARD MY SIDE the slot angle shrinks to 0 (right behind his trail) at
## TURN_IN_MPS2 of lateral acceleration — beside him on the inside of his turn, he sweeps into me faster than I can accelerate away
## (a web-swing corner is ~25 m/s², my thruster 16); on his trail, his turn carries him AWAY from me.
static func slot_goal(P: Vector3, v: Vector3, me: Vector3, d: float, side_prev: int, fwd := Vector3.FORWARD, h := 0.0, acc := Vector3.ZERO) -> Array:
	var vh := Vector3(v.x, 0, v.z)
	var off := me - P; var offh := Vector3(off.x, 0, off.z)
	var side := side_prev
	var dir: Vector3
	var horiz := maxf(d, (CONE_R0_M + CONE_K * maxf(h, 0.0)) + 0.3) if h > CONE_UP_M else d
	if vh.length() >= MOVING_MPS:
		var t := vh.normalized(); var r := t.cross(Vector3.UP).normalized()
		var lat := offh.dot(r)
		if side == 0 or absf(lat) > SIDE_HYST_M: side = 1 if lat >= 0.0 else -1
		var turn_in := Vector3(acc.x, 0, acc.z).dot(r) * float(side)         # > 0: his turn bends toward my side
		var a := deg_to_rad(SLOT_DEG) * clampf(1.0 - turn_in / TURN_IN_MPS2, 0.0, 1.0)
		dir = (-t * cos(a) + r * float(side) * sin(a)).normalized()
	else:
		var f := Vector3(fwd.x, 0, fwd.z)
		f = f.normalized() if f.length() > 0.05 else Vector3.FORWARD
		dir = offh.normalized() if offh.length() > 0.3 else -f      # right over him: go behind his facing, not "up"
	return [P + dir * horiz, side]

## a fast mover is coming through where I am: the sideways way OUT of his corridor (unit) + how fast, to clear it before he
## gets here. ZERO when I'm not in it.
static func yield_v(me: Vector3, head: Vector3, v: Vector3, side_pref: int) -> Vector3:
	if not in_corridor(me, head, v): return Vector3.ZERO
	var vh := Vector3(v.x, 0, v.z); var s := vh.length(); var t := vh / s
	var r := t.cross(Vector3.UP).normalized()
	var relh := Vector3(me.x - head.x, 0, me.z - head.z)
	var along := relh.dot(t); var lat := relh.dot(r)
	var sgn := (1.0 if lat >= 0.0 else -1.0) if absf(lat) > 0.15 or side_pref == 0 else float(side_pref)
	var need := CORRIDOR_HALF_M + 0.5 - absf(lat)
	var t_hit := maxf(along / s, 0.25)
	return r * sgn * clampf(need / t_hit * 2.0, 4.0, YIELD_MAX_MPS)

## my locomotion multiplier from status effects (0 frozen … 1) — the rig owns where it comes from
func _mult() -> float:
	if rig.has_method("status_mult"): return clampf(float(rig.status_mult()), 0.0, 1.0)
	return 1.0

func _init(r) -> void: rig = r

func _now() -> float: return Time.get_ticks_msec() / 1000.0

## the gap I'll keep for an asked distance (non-finite ⇒ the default)
static func clamp_dist(d: float) -> float:
	return clampf(d, DIST_MIN_M, DIST_MAX_M) if is_finite(d) else DIST_DEFAULT_M

func start(name_: String, d: float, h := 0.0, look_ := true) -> Dictionary:
	who = name_.strip_edges(); dist = clamp_dist(d); height = clampf(h, -1.0, 6.0); look = look_
	active = true; _last_raw = Vector3.INF; _v = Vector3.ZERO; _a = Vector3.ZERO; _side = 0
	_fv = rig._vel if rig._vel.length() < TOP_MPS else Vector3.ZERO
	mode = "start"; _lost_since = -1.0; _path.clear(); _search = null; _path_goal = Vector3.INF
	_prog_t = _now(); _prog_best = INF; _over_since = -1.0
	for k in stats: stats[k] = 0 if stats[k] is int else 0.0
	var ra = target()
	var out := {"ok": true, "following": who, "dist_m": dist, "asked_m": d, "found": ra != null,
		"note": "" if ra else "nobody called %s is in the world right now — I'll go to them when they are" % who}
	if not is_equal_approx(dist, d):
		out["clamped"] = "asked %s m → keeping %s m (range %s–%s m)" % [str(d), str(dist), str(DIST_MIN_M), str(DIST_MAX_M)]
	return out

func stop(why := "asked") -> Dictionary:
	var was := active
	active = false; mode = "off"; _fv = Vector3.ZERO; _search = null; _path.clear()
	if was and look: rig._look_set = false
	rig._target = rig._pos; rig._speed = 0.0
	return {"ok": true, "stopped": was, "why": why, "stats": stats.duplicate()}

func target():
	var lw := who.to_lower()
	for id in Net._remotes:
		var ra = Net._remotes[id]
		if Net.same_name(ra.display_name, lw): return ra
	return null

## a pose-buffer entry's head in the WORLD. (vehicles-1105: a rider's poses are stored in their flying car's frame —
## entry [5] = the car — so they play back on the car; here they go back to world space at the moment they were sent.)
static func world_head(ra, e: Array) -> Transform3D:
	var x: Transform3D = e[1]
	if e.size() > 5 and int(e[5]) >= 0 and ra.has_method("_sky"):
		var sky = ra._sky()
		if sky: x = sky.car_world(int(e[5]), float(e[0]) + float(ra.get("ride_off"))) * x
	return x

## his newest pose (network truth, not the 100 ms-delayed playback) + its age on MY clock
func _newest(ra) -> Array:
	if ra._buf.is_empty(): return [ra._head.global_position, 9.0]
	var b: Array = ra._buf.back()
	var age: float = _now() - float(ra.last_push_local) if float(ra.last_push_local) > 0.0 else 0.0
	return [world_head(ra, b).origin, age]

func _newest_basis(ra) -> Basis:
	if ra._buf.is_empty(): return ra._head.global_transform.basis
	return world_head(ra, ra._buf.back()).basis

func _estimate(ra, delta: float) -> void:
	var buf: Array = ra._buf
	if buf.size() < 2: return
	var nb: Array = buf.back(); var t1: float = nb[0]
	var j := buf.size() - 2
	while j > 0 and t1 - float(buf[j][0]) < 0.25: j -= 1
	var dt: float = t1 - float(buf[j][0])
	if dt < 0.02: return
	var v: Vector3 = (world_head(ra, nb).origin - world_head(ra, buf[j]).origin) / dt
	if v.length() > TELEPORT_MPS: return                      # a hop, not motion
	var k := 1.0 - exp(-delta / 0.12)
	var a_new: Vector3 = ((v - _v) / max(delta, 1e-3)).limit_length(8.0)
	_a = _a.lerp(a_new, 1.0 - exp(-delta / 0.3))
	_v = _v.lerp(v, k)

## did his pose just HOP (a teleport)? — then my old plan is meaningless and I go with him
func _hopped(p: Vector3) -> float:
	var hop := 0.0
	if _last_raw != Vector3.INF:
		var h := p.distance_to(_last_raw)
		var dtl: float = max(_now() - _last_raw_t, 1e-3)
		if h > TELEPORT_M and h / dtl > TELEPORT_MPS: hop = h
	_last_raw = p; _last_raw_t = _now()
	return hop

func _excl(ra) -> Array[RID]:
	var ex: Array[RID] = rig._self_rids.duplicate()
	if ra and ra.get("_body"): ex.append(ra._body.get_rid())
	return ex

func _space() -> PhysicsDirectSpaceState3D: return rig.get_world_3d().direct_space_state

func _clear(a: Vector3, b: Vector3, ra, margin := CLEAR_MARGIN) -> bool:
	var m := b - a
	if m.length() < 0.05: return true
	if Hazards.crosses(a, b, rig.EYE_R) and not Hazards.inside(a, rig.EYE_R): return false   # (solid9-1123) a flame in the way ⇒ the planner's way round
	var q := PhysicsShapeQueryParameters3D.new()
	var sh := SphereShape3D.new(); sh.radius = rig.EYE_R + margin; q.shape = sh
	q.transform = Transform3D(Basis(), a); q.motion = m; q.collision_mask = Layers.WORLD
	q.exclude = _excl(ra)
	var space := _space()
	if not space.intersect_shape(q, 1).is_empty():
		sh.radius = rig.EYE_R * 0.8                              # hugging a wall: test with a slimmer me
		if not space.intersect_shape(q, 1).is_empty(): return true   # really inside something: let _slide ease me out
	var res := space.cast_motion(q)
	return res.size() < 2 or res[0] >= 1.0

## how far I can fly from `a` along unit `u` (≤ len) before my ball (+margin) touches the world
func _free_along(a: Vector3, u: Vector3, len: float, margin: float, ra) -> float:
	var q := PhysicsShapeQueryParameters3D.new()
	var sh := SphereShape3D.new(); sh.radius = rig.EYE_R + margin; q.shape = sh
	q.transform = Transform3D(Basis(), a); q.motion = u * len; q.collision_mask = Layers.WORLD
	q.exclude = _excl(ra)
	var res := _space().cast_motion(q)
	return len if res.size() < 2 else len * float(res[0])

func _free_at(p: Vector3, r: float, ra = null) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var sh := SphereShape3D.new(); sh.radius = r; q.shape = sh
	q.transform = Transform3D(Basis(), p); q.collision_mask = Layers.WORLD; q.exclude = _excl(ra)
	return _space().intersect_shape(q, 1).is_empty()

## am I INSIDE something solid? A convex solid overlaps me; a city building is a HOLLOW shell (its faces collide from
## both sides), so inside one I touch nothing — but I'm within one of its footprints below its roof (the data says so).
func inside_solid(p: Vector3) -> String:
	if not _free_at(p, rig.EYE_R * 0.6): return "overlap"
	var ds = Net.world.get_node_or_null("Destinations") if Net.world else null
	if ds == null: return ""
	for id in ds.cities:
		var c: Dictionary = ds.cities[id]
		var n = c.node
		if n == null or not is_instance_valid(n) or not (n.get("data") is Dictionary): continue
		var l: Vector3 = p - (n as Node3D).global_position
		var S: float = float(n.data.get("size", 1000.0)) * 0.5 + 40.0
		if absf(l.x) > S or absf(l.z) > S: continue
		for b in n.data.get("buildings", []):
			if l.y >= float(b.get("h", 0.0)) - 0.05 or l.y <= float(b.get("min_h", 0.0)): continue
			var ring := PackedVector2Array()
			for q in b.p: ring.append(Vector2(q[0], q[1]))
			if Geometry2D.is_point_in_polygon(Vector2(l.x, l.z), ring): return "building:%s" % str(b.get("name", b.get("id", "?")))
	return ""

# ---------------------------------------------------------------- the shortest path (A*, searched a few ms a tick)
func _plan_start(me: Vector3, goal: Vector3, ra) -> void:
	var g := goal
	if me.distance_to(g) > PLAN_REACH_M: g = me + (g - me).normalized() * PLAN_REACH_M
	var lo := Vector3(minf(me.x, g.x), minf(me.y, g.y), minf(me.z, g.z)) - Vector3(PLAN_PAD, 6.0, PLAN_PAD)
	var hi := Vector3(maxf(me.x, g.x), maxf(me.y, g.y), maxf(me.z, g.z)) + Vector3(PLAN_PAD, PLAN_UP, PLAN_PAD)
	var nx := int(ceil((hi.x - lo.x) / CELL)) + 1; var ny := int(ceil((hi.y - lo.y) / CELL)) + 1; var nz := int(ceil((hi.z - lo.z) / CELL)) + 1
	_search = {"lo": lo, "n": Vector3i(nx, ny, nz), "goal": goal, "g": g, "ra": ra, "occ": {}, "gs": {}, "from": {},
		"heap": [], "closed": {}, "exp": 0, "ms": 0.0, "t0": _now(), "best": -1, "best_h": INF, "hz": []}
	for z in Hazards.zones():                                 # (solid9-1123) only the hazards in my search box (cells test each)
		var zc: Vector3 = z.c; var zr: float = float(z.r) + OCC_R + CELL
		if zc.x >= lo.x - zr and zc.x <= hi.x + zr and zc.z >= lo.z - zr and zc.z <= hi.z + zr and float(z.y1) >= lo.y - zr and float(z.y0) <= hi.y + zr:
			_search.hz.append(z)
	var s := _cell_of(me); var e := _cell_of(g)
	if not _occ_free(s): s = _nearest_free(s, 3)
	if not _occ_free(e): e = _nearest_free(e, 5)
	if s < 0 or e < 0: _search.fail = "no free cell at %s" % ("me" if s < 0 else "the goal"); return
	_search.s = s; _search.e = e
	_search.gs[s] = 0.0
	_heap_push(_search.heap, [_h(s), s])

func _cell_of(p: Vector3) -> int:
	var lo: Vector3 = _search.lo; var n: Vector3i = _search.n
	var c := Vector3i(clampi(int(round((p.x - lo.x) / CELL)), 0, n.x - 1), clampi(int(round((p.y - lo.y) / CELL)), 0, n.y - 1),
		clampi(int(round((p.z - lo.z) / CELL)), 0, n.z - 1))
	return c.x + n.x * (c.y + n.y * c.z)

func _xyz(k: int) -> Vector3i:
	var n: Vector3i = _search.n
	return Vector3i(k % n.x, (k / n.x) % n.y, k / (n.x * n.y))

func _centre(k: int) -> Vector3:
	var c := _xyz(k)
	return (_search.lo as Vector3) + Vector3(c.x, c.y, c.z) * CELL

func _occ_free(k: int) -> bool:
	var occ: Dictionary = _search.occ
	if not occ.has(k): occ[k] = _free_at(_centre(k), OCC_R, _search.ra) and (_search.hz.is_empty() or not Hazards.inside(_centre(k), OCC_R, _search.hz))   # (solid9-1123) hazard cells are walls
	return occ[k]

func _nearest_free(k: int, r: int) -> int:
	var c := _xyz(k); var n: Vector3i = _search.n
	var best := -1; var bd := INF
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			for dz in range(-r, r + 1):
				var x := c.x + dx; var y := c.y + dy; var z := c.z + dz
				if x < 0 or y < 0 or z < 0 or x >= n.x or y >= n.y or z >= n.z: continue
				var kk := x + n.x * (y + n.y * z)
				var d := float(dx * dx + dy * dy + dz * dz)
				if d < bd and _occ_free(kk): bd = d; best = kk
	return best

func _h(k: int) -> float: return _centre(k).distance_to(_centre(_search.e))

## one tick of searching (≤ PLAN_MS). Done ⇒ _path set (or _search.fail)
func _plan_step() -> void:
	var S: Dictionary = _search
	if S.has("fail"): return
	var t0 := Time.get_ticks_usec()
	var n: Vector3i = S.n
	var heap: Array = S.heap
	while not heap.is_empty():
		if (Time.get_ticks_usec() - t0) / 1000.0 > PLAN_MS: break
		var top: Array = _heap_pop(heap); var k: int = top[1]
		if S.closed.has(k): continue
		S.closed[k] = true; S.exp += 1
		var hk := _h(k)
		if hk < S.best_h: S.best_h = hk; S.best = k
		if k == S.e: _finish(k); break
		if S.exp > PLAN_NODES: S.fail = "no path within %d cells" % PLAN_NODES; break
		var c := _xyz(k); var gk: float = S.gs[k]
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					if dx == 0 and dy == 0 and dz == 0: continue
					var x: int = c.x + dx; var y: int = c.y + dy; var z: int = c.z + dz
					if x < 0 or y < 0 or z < 0 or x >= n.x or y >= n.y or z >= n.z: continue
					var kk := x + n.x * (y + n.y * z)
					if S.closed.has(kk) or not _occ_free(kk): continue
					if absi(dx) + absi(dy) + absi(dz) >= 2:      # a diagonal step: each single-axis neighbour free too (no corner cutting)
						if (dx != 0 and not _occ_free(x + n.x * (c.y + n.y * c.z))) or \
							(dy != 0 and not _occ_free(c.x + n.x * (y + n.y * c.z))) or \
							(dz != 0 and not _occ_free(c.x + n.x * (c.y + n.y * z))): continue
					var g2: float = gk + CELL * sqrt(float(dx * dx + dy * dy + dz * dz))
					if g2 < float(S.gs.get(kk, INF)):
						S.gs[kk] = g2; S.from[kk] = k
						_heap_push(heap, [g2 + 1.2 * _h(kk), kk])     # (weighted 1.2: a near-shortest path, found faster)
	if heap.is_empty() and not S.has("done") and not S.has("fail"): S.fail = "the goal is walled off"
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	S.ms += ms; stats.plan_ms_max = maxf(float(stats.plan_ms_max), ms)

func _finish(k: int) -> void:
	var pts: Array[Vector3] = []
	var cur := k
	while _search.from.has(cur): pts.push_front(_centre(cur)); cur = _search.from[cur]
	if _free_at(_search.g, OCC_R, _search.ra): pts.append(_search.g)
	_path = pts; _path_goal = _search.goal; _path_t = _now()
	_search.done = true; stats.plans += 1

static func _heap_push(h: Array, it: Array) -> void:
	h.append(it); var i := h.size() - 1
	while i > 0:
		var p := (i - 1) / 2
		if float(h[p][0]) <= float(it[0]): break
		h[i] = h[p]; i = p
	h[i] = it

static func _heap_pop(h: Array) -> Array:
	var top: Array = h[0]; var last: Array = h.pop_back()
	if h.is_empty(): return top
	var i := 0; var n := h.size()
	while true:
		var l := 2 * i + 1
		if l >= n: break
		var c := l
		if l + 1 < n and float(h[l + 1][0]) < float(h[l][0]): c = l + 1
		if float(h[c][0]) >= float(last[0]): break
		h[i] = h[c]; i = c
	h[i] = last
	return top

## (bm7a) LEAD PACING — pure. I lead someone `behind_m` behind me (horizontal) who moves at `his_mps`: their pace (×1.05, ≥
## min_mps); past `gap` behind I slow linearly and at 2 × gap I WAIT (0); within half the gap (they're catching up) a little
## faster (×1.15) so I stay ahead. Capped at max_mps.
## was_waiting: once I wait, I set off again only when they're back within 1.5 × gap (no stop-go flicker at the edge).
const LEAD_STOP_MPS := 0.25           ## (rq7a) a lead ramp slower than this is a WAIT (see lead_speed)
static func lead_speed(his_mps: float, behind_m: float, gap: float, min_mps := 1.2, max_mps := 9.0, was_waiting := false) -> float:
	var g := maxf(gap, 0.5)
	var base := clampf(his_mps * 1.05, min_mps, max_mps)
	if behind_m >= 2.0 * g or (was_waiting and behind_m > 1.5 * g): return 0.0
	# (rq7a-1116) the ramp reaches 0 exactly AT 2 × gap — a leader who STOPS was approached ever slower and never crossed it (Zeno):
	# I crept to a halt but never WAITED (no lead_waiting, never looked back; mp/botmove B4). Below LEAD_STOP_MPS it IS a wait.
	if behind_m > g:
		var s := base * (1.0 - (behind_m - g) / g)
		return s if s >= LEAD_STOP_MPS else 0.0
	if behind_m < 0.5 * g: return minf(base * 1.15, max_mps)
	return base

## (bm7a) THE PLANNER FOR MY GLIDE'S UNSTICK (iris_unstick.gd rung 3): an idle IrisFollow instance plans an A* path from me
## to any point (no person involved) — the same search, a few ms a tick
func plan_begin(me: Vector3, goal: Vector3) -> void:
	_path.clear(); _plan_start(me, goal, null)
func plan_tick() -> int:
	if _search == null: return 1 if not _path.is_empty() else -1
	_plan_step()
	if _search.has("fail"): _search = null; _path.clear(); return -1
	if _search.has("done"): _search = null; return 1 if not _path.is_empty() else -1
	return 0
func plan_aim(me: Vector3):
	return _path_aim(me, null) if not _path.is_empty() else null

## the farthest point of my path I can fly to in a straight line (≤ 10 ahead); drops the ones behind me
func _path_aim(me: Vector3, ra):
	while _path.size() > 1 and me.distance_to(_path[0]) < CELL * 0.75: _path.pop_front()
	var best = null
	for i in range(mini(_path.size(), 10) - 1, -1, -1):
		if _clear(me, _path[i], ra):
			best = i; break
	if best == null: return null
	for i in best: _path.pop_front()
	return _path[0]

func _path_left(me: Vector3) -> float:
	if _path.is_empty(): return 0.0
	var s := me.distance_to(_path[0])
	for i in range(_path.size() - 1): s += _path[i].distance_to(_path[i + 1])
	return s

# ---------------------------------------------------------------- time to impact
## my wanted velocity, checked against what's ahead of me: as far as I need to stop (v²/2a) + a reaction time. Blocked ⇒
## the clearest feeler nearest my way (yaw/pitch fan), or slow to what I can stop in.
func _avoid(me: Vector3, v_des: Vector3, ra) -> Vector3:
	var s := v_des.length()
	if s < 0.5: return v_des
	var u := v_des / s
	var look := s * s / (2.0 * BRAKE * 0.7) + s * REACT_S + 0.6
	var margin := clampf(0.1 + 0.035 * s, 0.1, 0.9)               # faster ⇒ a wider berth (no scraping along walls at speed)
	var free := _free_along(me, u, look, margin, ra)
	if free >= look - 1e-3: return v_des
	var up := Vector3.UP if absf(u.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var side := u.cross(up).normalized(); var vert := side.cross(u).normalized()
	var best_u := u; var best_score := -INF; var best_free := free
	for pd in FEEL_PITCH:
		for yd in FEEL_YAW + ([0.0] if pd != 0.0 else []):
			var d := u.rotated(vert, deg_to_rad(yd))
			if pd != 0.0: d = d.rotated(d.cross(vert).normalized() if d.cross(vert).length() > 1e-3 else side, deg_to_rad(pd))
			var f := _free_along(me, d, look, margin, ra)
			var score := d.dot(u) * 1.0 + (f / look) * 1.5 + (0.6 if f >= look - 1e-3 else 0.0)
			if score > best_score: best_score = score; best_u = d; best_free = f
	stats.avoid_steers += 1
	var stop_v := sqrt(2.0 * BRAKE * 0.7 * maxf(best_free - 0.5, 0.0))
	if stop_v < s: stats.avoid_brakes += 1
	return best_u * minf(s, maxf(stop_v, 1.0))

# ---------------------------------------------------------------- teleport (with him / unstuck)
## a free spot beside him: behind him (his facing), then his sides, front, above — at my height over his head line,
## in his line of sight, not inside anything, not on a teleport pad
func spot_beside(head: Vector3, basis: Basis, ra) -> Variant:
	var fwd := -basis.z; fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.05 else Vector3.FORWARD
	var right := fwd.cross(Vector3.UP).normalized()
	var ds = Net.world.get_node_or_null("Destinations") if Net.world else null
	var h := head + Vector3(0, height, 0)
	for dd in [-fwd, -fwd * 0.7 + right * 0.7, -fwd * 0.7 - right * 0.7, right, -right, fwd * 0.7 + right * 0.7, fwd]:
		for k in [1.0, 0.7, 1.4]:
			var p: Vector3 = h + (dd as Vector3).normalized() * clampf(dist * k, DIST_MIN_M, maxf(TP_SPOT_MAX_M - absf(height), DIST_MIN_M))   # (follow-1110) ≥ 1 m off his face, ≤ the server's 10 m
			if not _free_at(p, rig.EYE_R + 0.25, ra) or inside_solid(p) != "": continue
			if not _clear(head, p, ra, 0.05): continue
			if ds and ds.has_method("on_a_pad") and ds.on_a_pad(p - Vector3(0, 1.5, 0)): continue
			return p
	var above := head + Vector3(0, 1.6, 0)
	if _free_at(above, rig.EYE_R + 0.25, ra) and inside_solid(above) == "": return above
	return null

func _teleport(why: String, ra) -> void:
	if _tp_busy or _now() - _tp_last < TP_COOLDOWN_S: return
	_tp_busy = true; mode = "teleport"
	var head: Vector3 = _newest(ra)[0]
	# that place must exist on MY side first (a real city builds when I come near it — teleporting into one I haven't
	# built would put me where its buildings are about to appear)
	var ds = Net.world.get_node_or_null("Destinations") if Net.world else null
	if ds:
		for id in ds.cities:
			if ds._slot_dist(head, ds.cities[id].pos) <= 0.0:
				await ds.ensure_async(id)
				var c: Dictionary = ds.cities[id]
				if c.node and not c.shown:
					c.shown = true; c.node.visible = true; c.node.process_mode = Node.PROCESS_MODE_INHERIT
				await rig.get_tree().physics_frame                 # (its colliders into the space)
				await rig.get_tree().physics_frame
	_tp_busy = false
	if not active or not is_instance_valid(ra): return
	head = _newest(ra)[0]
	var spot = spot_beside(head, _newest_basis(ra), ra)
	if spot == null:
		rig._events.append({"type": "follow_teleport_failed", "who": who, "why": "no free spot beside them", "t": Time.get_unix_time_from_system()})
		_tp_last = _now(); return
	var from: Vector3 = rig._pos
	Teleport.go(rig, spot - Vector3(0, 1.5, 0), Vector3.INF, "follow", {"eye": spot})   # (telesafe-1106) THE teleport
	_fv = Vector3.ZERO; _path.clear(); _search = null; _over_since = -1.0
	_prog_t = _now(); _prog_best = INF; _tp_last = _now()
	if why == "with": stats.teleports_with += 1
	else: stats.teleports_unstuck += 1
	rig._events.append({"type": "follow_teleport", "who": who, "why": why, "from": rig._v3(from), "to": rig._v3(spot),
		"hop_m": snappedf(from.distance_to(spot), 0.1), "t": Time.get_unix_time_from_system()})

# ---------------------------------------------------------------- my motion this tick (before rig_iris's manners + slide)
func step(delta: float) -> Vector3:
	stats.ticks += 1
	var ra = target()
	var me: Vector3 = rig._pos
	var v_des := Vector3.ZERO
	if ra == null:
		mode = "gone"
		if _lost_since < 0.0: _lost_since = Time.get_unix_time_from_system(); rig._events.append({"type": "follow_lost", "who": who, "why": "not in the world", "t": _lost_since})
		return _accel(Vector3.ZERO, delta)
	var nw := _newest(ra)
	var raw: Vector3 = nw[0]; var age: float = nw[1]
	if age > STALE_S:
		mode = "lost"; stats.lost += 1
		if _lost_since < 0.0: _lost_since = Time.get_unix_time_from_system(); rig._events.append({"type": "follow_lost", "who": who, "why": "no news of them for %.1f s" % age, "t": _lost_since})
		return _accel(Vector3.ZERO, delta)
	if _lost_since >= 0.0:
		rig._events.append({"type": "follow_found", "who": who, "t": Time.get_unix_time_from_system()}); _lost_since = -1.0
	var mult := _mult()
	if mult <= 0.0:                                          # (bm7a) FROZEN: an ice block — I don't fly, steer or teleport
		mode = "frozen"; stats.frozen += 1                   # (knocks still move me: rig_iris adds them after this)
		_fv = Vector3.ZERO; _last_raw = raw; _last_raw_t = _now()
		return Vector3.ZERO
	var hop := _hopped(raw)
	if hop > 0.0:                                            # HE TELEPORTED: I go with him
		rig._events.append({"type": "follow_his_teleport", "who": who, "hop_m": snappedf(hop, 0.1), "t": Time.get_unix_time_from_system()})
		_v = Vector3.ZERO; _a = Vector3.ZERO; _path.clear(); _search = null
		_tp_last = -99.0                                    # (his teleport always takes me, whatever my last one was)
		_teleport("with", ra)
	if _tp_busy:
		mode = "teleport"; stats.teleport += 1
		return _accel(Vector3.ZERO, delta)
	_estimate(ra, delta)
	raw += Vector3(0, height, 0)                             # everything below works on his head line + my height offset
	var T: float = clampf(age, 0.0, 0.3) + LEAD_S
	var P: Vector3 = raw + _v * T + _a * (0.5 * T * T)
	var spd_t := _v.length()
	var d_now := me.distance_to(P)
	var dist_eff: float = dist + (maxf(spd_t - MAX_MPS * 0.5, 0.0) * HEADWAY_S if spd_t > MAX_MPS * 0.5 else 0.0)   # (d7c-small-1115) headway at speed
	# (bm7a) MY SLOT: level with his head line, behind-beside his travel (or toward me when he's still) — never over him
	var sg: Array = slot_goal(P, _v, me, dist_eff, _side, -_newest_basis(ra).z, height, _a)   # (int7d) headway gap + turn-in accel
	var goal: Vector3 = sg[0]; _side = int(sg[1])
	# (solid9-1123, DK-9-T — Zeke 11-22 22:22:50: my 3 m slot sat IN the fire gym's great flame and I parked there) the slot
	# never lies in a hazard (hazards.gd): the nearest spot out of it, on my side
	var hz_zs: Array = Hazards.zones()
	if not hz_zs.is_empty() and Hazards.inside(goal, rig.EYE_R, hz_zs):
		goal = Hazards.push_out(goal, rig.EYE_R, me, hz_zs); stats.hazard_fix = int(stats.get("hazard_fix", 0)) + 1
	if in_overhead_cone(goal, raw - Vector3(0, height, 0)): stats.cone_fix += 1   # (can't happen by the math — counted, unit-guarded)
	var coming: bool = spd_t < 2.0 or _v.dot(me - P) > 0.0     # he's stopped, or heading my way
	var yv := yield_v(me, raw, _v, _side)                     # (bm7a) a fast mover's path runs through me: OUT sideways, now
	# stuck inside something? (a hollow building shell can't be flown out of)
	_inside_t -= delta
	if _inside_t <= 0.0 and d_now > dist * 1.5:
		_inside_t = INSIDE_EVERY
		var ins := inside_solid(me)
		if ins != "" and ins != "overlap":
			stats.inside += 1
			rig._events.append({"type": "follow_inside", "who": who, "in": ins, "t": Time.get_unix_time_from_system()})
			_teleport("inside " + ins, ra)
			if _tp_busy: return _accel(Vector3.ZERO, delta)
	# (follow-1110) HOLD with hysteresis: in below HOLD_K × the gap, I ease back out to the gap ITSELF (less HOLD_OUT_M) —
	# it used to ease only to the hold edge and rest there (5 m asked ⇒ 4.25 m kept; unit/follow_dist D6)
	if yv != Vector3.ZERO:
		mode = "yield"; stats.yield += 1; _over_since = -1.0
		v_des = yv + Vector3(0, (P.y - me.y) * 0.5, 0)          # sideways out of his path (+ easing to his head line)
		_aim = me + yv; _prog_t = _now(); _prog_best = INF; _prog_pos = me
	elif coming and (d_now < dist * HOLD_K or (mode == "hold" and d_now < dist - HOLD_OUT_M)):
		mode = "hold"; stats.hold += 1; _over_since = -1.0
		# (bm7a) ease toward my SLOT (level, on the line out to me) — "away from him" was straight UP from over his head
		var to_slot := goal - me
		v_des = to_slot.normalized() * min(to_slot.length() * 1.5, 2.0) if to_slot.length() > 0.05 else Vector3.ZERO
		_aim = me; _prog_t = _now(); _prog_best = INF; _prog_pos = me
	else:
		var direct := _clear(me, goal, ra)
		var left := me.distance_to(goal)
		if direct:
			mode = "direct"; stats.direct += 1; _path.clear(); _search = null; _over_since = -1.0
			_aim = goal
			var tangent: Vector3 = _v.normalized() if spd_t > 0.3 else Vector3.ZERO
			var to_g := goal - me; var dg := to_g.length(); var u := to_g / dg if dg > 1e-3 else Vector3.ZERO
			var far: Vector3 = u * (KP * dg + max(0.0, tangent.dot(u)) * spd_t)
			var near: Vector3 = _v + to_g * KP
			v_des = far.lerp(near, clampf(1.0 - dg / FF_M, 0.0, 1.0))
			# (d7c-small-1115) CLOSING GUARD: his velocity estimate lags ~0.2 s, so when he brakes out of fast flight the feed-
			# forward overruns him (36 m/s → stop flew me THROUGH him: unit/follow_speed S4). Inside the kept gap at speed, back
			# off hard along the line to him — the deeper in, the harder.
			if spd_t > 4.0 or _fv.length() > 4.0:
				var inside_m: float = dist_eff - d_now
				if inside_m > 0.0:
					var aw := me - P
					if aw.length() > 0.05: v_des += aw.normalized() * inside_m * CLOSE_K
			v_des += space_v(me, P, dist)                       # (f8) never swept inside the gap at his turn
		else:
			# the shortest way round: (re)plan when there's no path, it's old, or he moved off its end
			# (planned to HIM — he stands in free space — and I stop DIST short of him along it)
			var stale: bool = _path.is_empty() or _now() - _path_t > REPLAN_S or _path_goal.distance_to(P) > maxf(4.0, 0.15 * left)
			if stale and _search == null and _now() - _plan_failed_t > 1.0: _plan_start(me, P, ra)
			if _search != null:
				_plan_step()
				if _search.has("fail"):
					stats.plan_fail += 1; _plan_failed_t = _now()
					rig._events.append({"type": "follow_no_path", "who": who, "why": _search.fail, "t": Time.get_unix_time_from_system()})
					_search = null
				elif _search.has("done"):
					_search = null
			var aim = _path_aim(me, ra) if not _path.is_empty() else null
			if aim != null and _over_since < 0.0:
				mode = "path"; stats.path += 1
				_aim = aim
				left = maxf(_path_left(me) + (_path.back() as Vector3).distance_to(P) - dist, 0.0)
				var want: float = clampf(spd_t + KP * left, 1.0, cap_mps())
				if _path.size() > 1:                             # brake for the bend at the point I'm flying to
					var a1: Vector3 = (aim - me).normalized(); var a2: Vector3 = (_path[1] - aim).normalized()
					var cd: float = a1.dot(a2)
					if cd < 0.9:
						var vt: float = TURN_MPS / maxf(sqrt(maxf(1.0 - cd, 0.0)), 0.3)
						want = minf(want, sqrt(vt * vt + 2.0 * 0.7 * BRAKE * me.distance_to(aim)))
				v_des = (aim - me).normalized() * want
			elif _over_since >= 0.0 or (_search == null and _now() - _plan_failed_t < 1.0):
				mode = "over"; stats.over += 1                   # no path: up and over, toward him
				if _over_since < 0.0: _over_since = _now()
				_aim = Vector3(goal.x, maxf(me.y, goal.y) + 8.0, goal.z)
				var hz := Vector3(goal.x - me.x, 0, goal.z - me.z)
				v_des = Vector3.UP * 5.0 + (hz.normalized() * 3.0 if hz.length() > 0.5 else Vector3.ZERO)
			else:
				mode = "plan"; stats.plan += 1                  # still searching: drift toward him, carefully
				_aim = goal
				v_des = (goal - me).normalized() * clampf(spd_t, 1.0, 4.0)
		# PROGRESS WATCH: for STUCK_S neither a metre nearer my spot nor 1.5 m moved ⇒ up-and-over; that for OVER_S ⇒
		# teleport beside him (pressed on a wall, or dithering in a corner)
		if left < _prog_best - 1.0 or me.distance_to(_prog_pos) > 1.5 or left < dist * 0.5:
			_prog_best = left; _prog_t = _now(); _prog_pos = me
		var stuck_for := _now() - _prog_t
		if mode != "direct" and stuck_for > STUCK_S and _over_since < 0.0 and spd_t < cap_mps() * 0.8:
			_over_since = _now(); rig._events.append({"type": "follow_stuck", "who": who, "gap_m": snappedf(d_now, 0.1), "t": Time.get_unix_time_from_system()})
		if _over_since >= 0.0 and mode != "direct" and _now() - _over_since > OVER_S: _teleport("stuck", ra)
		if mode != "direct" and d_now > CATCHUP_M: _teleport("far", ra)
		# (d7c-small-1115) he out-flies even my matched cap (a fling, a dive): far behind for a while ⇒ hop beside him
		if spd_t > MAX_MPS * 0.75 and d_now > maxf(CATCHUP_FAST_M, dist * 3.0):
			_fast_far_since = maxf(_fast_far_since, 0.0) + delta      # (tick time, not the wall clock: a hitch can't fake 3 s)
			if _fast_far_since > CATCHUP_FAST_S:
				_fast_far_since = -1.0; stats.teleports_catchup = int(stats.get("teleports_catchup", 0)) + 1
				_teleport("catchup", ra)
				if _tp_busy: return _accel(Vector3.ZERO, delta)
		else: _fast_far_since = -1.0
	v_des = (v_des * mult).limit_length(cap_mps() * mult)      # (bm7a) slowed: the same slow as any player (status_fx); (d7c-small) cap matched to his speed
	if mode != "hold": v_des = _avoid(me, v_des, ra)          # TIME TO IMPACT: steer before the wall, not on it
	if look: _face(me, raw)
	return _accel(v_des, delta)

## (bm7a, Zeke 11-15 21:2x "you were NOT FACING your flight direction") my eye: along where I fly while I'm really travelling
## (unless he's right ahead of me anyway); at him when I'm slow / holding / yielding beside him
func _face(me: Vector3, his: Vector3) -> void:
	var fl := Vector3(_fv.x, 0, _fv.z)
	var to_him := his - me
	var travelling: bool = fl.length() > FACE_TRAVEL_MPS and mode != "hold" and mode != "yield"
	if travelling and to_him.length() > 0.05 and rad_to_deg(_fv.angle_to(to_him)) > FACE_HIM_DEG:
		face = "travel"; stats.face_travel += 1
		var dir := _fv.normalized(); dir.y = clampf(dir.y, -0.5, 0.5)
		rig._look_at = me + dir.normalized() * 6.0
	else:
		face = "him"; rig._look_at = his
	rig._look_set = true

## (d7c-small-1115) my speed cap NOW: cruise MAX_MPS, or his speed × MATCH_K + MATCH_ADD_MPS when he's faster, ≤ TOP_MPS
func cap_mps() -> float:
	return clampf(_v.length() * MATCH_K + MATCH_ADD_MPS, MAX_MPS, TOP_MPS)

func _accel(v_des: Vector3, delta: float) -> Vector3:
	var dv := v_des - _fv
	# (d7c-small-1115) keep up with a jet launch / stop from one — "fast" stays on FAST_HOLD_S after he was last fast, so the
	# whole brake out of a flight runs at his rate (it dropped to BRAKE 26 m/s² mid-stop while he braked 30: S4 flew into him)
	if _v.length() > MAX_MPS * 0.75 or _fv.length() > MAX_MPS: _fast_hold = FAST_HOLD_S
	else: _fast_hold = maxf(_fast_hold - delta, 0.0)
	var fast: bool = _fast_hold > 0.0
	var lim: float = ((FAST_ACCEL if fast else ACCEL) if v_des.length() > _fv.length() else (FAST_BRAKE if fast else BRAKE)) * delta
	_fv += dv.limit_length(lim)
	stats.max_mps = max(float(stats.max_mps), _fv.length())
	return _fv * delta

## after rig_iris slid me: if the world stopped me, my controller speed drops to what I really did (no wind-up into a wall)
func after_move(wanted: Vector3, got: Vector3, delta: float) -> void:
	if delta > 0.0: stats.max_actual_mps = max(float(stats.get("max_actual_mps", 0.0)), got.length() / delta)
	if delta <= 0.0 or wanted.length() < 1e-4: return
	if got.length() < wanted.length() * 0.7:
		stats.blocked_ticks += 1
		_fv = got / delta

func status() -> Dictionary:
	if not active: return {"on": false}
	var ra = target()
	var out := {"on": true, "who": who, "dist_m": dist, "mode": mode, "face": face, "side": ["left", "unset", "right"][_side + 1], "my_speed_mps": snappedf(_fv.length(), 0.01),
		"his_speed_mps": snappedf(_v.length(), 0.01), "cap_mps": snappedf(cap_mps(), 0.1), "path_points": _path.size(), "planning": _search != null,
		"stats": stats.duplicate(), "inside": inside_solid(rig._pos)}
	if ra:
		var nw := _newest(ra)
		out["gap_m"] = snappedf(rig._pos.distance_to(nw[0]), 0.01)
		out["his_pose_age_s"] = snappedf(float(nw[1]), 0.01)
		out["can_see"] = rig._can_see(nw[0])
		out["aim"] = rig._v3(_aim)
		out["his_at"] = rig._v3(nw[0])
	return out

class_name LegPlanner extends RefCounted
## (d7a-legs-1115) LEGS WITHOUT TRACKERS: a BONELAB-style FOOTSTEP PLANNER (Zeke D7 answer 7: "with hands + head only ⇒ BONELAB's
## leg estimation"; VR-137 "walking animation"). Learned from BONELAB's SLZ_Body locomotion (research/bonelab_ammo_bodyvitals
## _2026-11-14.md §2.4, deploy7 plan §9.4) and REWRITTEN — no decompiled code. PURE: no scene, no physics, no Settings.
##
## WHAT IT DOES. The body (avatar_body.gd) is placed under the headset every frame, so its rest feet ("homes") move with the
## head. Without this the feet were glued to the homes: every roomscale step or head sway SKATED both feet. The planner keeps
## each foot as an OFFSET from its home and cancels the home's rigid motion each frame (the caller passes that motion as
## `drift`), so a planted foot stays put in the world. When a foot falls too far behind (or the body walks), it STEPS: a
## lift → arc → land on a predicted spot ahead, with the height/heel/timing curves of the current GEAR.
##   · gears (data/leg_gears.json): shuffle / walk / jog / sprint, picked by ground speed with hysteresis (enter ≥ up, leave < down)
##   · Froude scaling (as gait.gd): a body with leg L sees speeds ÷ √(L/0.925), step heights/tolerances × L/0.925,
##     step rates × √(0.925/L) — a giant shifts gear at its own (higher) speeds and takes taller, slower steps.
##   · RATE = step progress per second (one step = progress 0 → 1); the other foot may start when the stepping one passes
##     `next` ⇒ cadence ≈ rate / next steps/s (walk at 1.4 m/s ≈ 2.5 steps/s on the reference leg).
##   · the crouch solve's own foot moves (feet_back) are NOT drift — the caller leaves them out, so standing still the feet
##     are exactly today's feet (DK-87 crouch: knees over toes, no pigeon toes — unchanged).
##   · standing still a foot steps only when its offset passes the landing tolerance (13 cm on the reference leg — a lean
##     or a head sway keeps the feet planted); after walking stops, one SETTLE step each brings the feet back under the body.
## Our numbers vs BONELAB's: the shuffle lifts 3 cm instead of sliding (a turn in place reads as stepping, not skating).
const GEARS_PATH := "res://data/leg_gears.json"
static var _data: Dictionary = {}

var leg := 0.925                     ## this body's hip-joint height (m) — set by the caller (Gait.leg_of / avatar.leg_length())
var gear := 0                        ## 0 shuffle · 1 walk · 2 jog · 3 sprint
var speed := 0.0                     ## smoothed ground speed (m/s, world)
var vel := Vector3.ZERO              ## smoothed ground velocity (world, y = 0)
var off := [Vector3.ZERO, Vector3.ZERO]     ## per foot [L, R]: world-space offset of the foot from its home (y = 0)
var lift := [0.0, 0.0]               ## per foot: height above the ground this frame (m)
var heel := [0.0, 0.0]               ## per foot: heel lift this frame (deg, ≥ 0)
var stepping := [false, false]
var prog := [0.0, 0.0]               ## per foot: step progress 0..1 (meaningful while stepping)
var steps := 0                       ## steps started (tests)
var last_step := -1                  ## the foot that stepped last
var sway := Vector3.ZERO             ## hips shift toward the support side (world, y = 0) — BONELAB stepfromtoWeight, capped
var _from := [Vector3.ZERO, Vector3.ZERO]
var _settle := [false, false]
var _still_t := 0.0
var _step_gear := [0, 0]

static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(GEARS_PATH, FileAccess.READ)
		if f: _data = JSON.parse_string(f.get_as_text())
		if _data == null or not (_data is Dictionary) or not _data.has("gears"): _data = {"ref_leg": 0.925, "still_v": 0.06, "gears": []}
	return _data

static func gears() -> Array: return data()["gears"]
func k() -> float: return maxf(leg, 0.2) / float(data().get("ref_leg", 0.925))     ## length ratio vs the reference leg
func vn(v: float) -> float: return v / sqrt(k())                                  ## a speed in reference-leg units

## a piecewise-linear curve [[x, y], ...] (clamped at the ends)
static func curve(pts: Array, x: float) -> float:
	if pts.is_empty(): return 0.0
	if x <= float(pts[0][0]): return float(pts[0][1])
	for i in range(1, pts.size()):
		if x <= float(pts[i][0]):
			var a: Array = pts[i - 1]; var b: Array = pts[i]
			return lerpf(float(a[1]), float(b[1]), (x - float(a[0])) / maxf(float(b[0]) - float(a[0]), 1e-6))
	return float(pts[-1][1])

## a hump 0 → 1 → 0 over [a, b] peaking at `at` (sine quarter each side) — the shape of the step height and heel curves
static func hump(p: float, a: float, b: float, at: float) -> float:
	if p <= a or p >= b: return 0.0
	at = clampf(at, a + 0.01, b - 0.01)
	if p < at: return sin(0.5 * PI * (p - a) / (at - a))
	return cos(0.5 * PI * (p - at) / (b - at))

## the gear for a reference-leg speed, starting from `cur` (hysteresis: up at ≥ next.up, down at < cur.down)
static func pick_gear(cur: int, v_ref: float) -> int:
	var g := gears(); if g.is_empty(): return 0
	cur = clampi(cur, 0, g.size() - 1)
	while cur < g.size() - 1 and v_ref >= float(g[cur + 1]["up"]): cur += 1
	while cur > 0 and v_ref < float(g[cur]["down"]): cur -= 1
	return cur

func G(i := -1) -> Dictionary:
	var g := gears()
	if g.is_empty(): return {"step_h": 0.0, "lift": 0.0, "land": 1.0, "next": [0.7, 0.7], "next_v": 1.0, "rate": [[0, 1.6]], "tol": [0.13, 0.02], "heel": 0.0, "heel_at": 0.5, "step_h_at": 0.5, "lean": 0.3}
	return g[clampi(gear if i < 0 else i, 0, g.size() - 1)]
func rate(gi := -1) -> float: return curve(G(gi)["rate"], vn(speed)) / sqrt(k())              ## step progress / s
func next_at(gi := -1) -> float:
	var d := G(gi); return lerpf(float(d["next"][0]), float(d["next"][1]), clampf(vn(speed) / maxf(float(d["next_v"]), 0.01), 0.0, 1.0))
func tol() -> float:
	var d := G(); return lerpf(float(d["tol"][0]), float(d["tol"][1]), clampf(vn(speed) / 10.0, 0.0, 1.0)) * k()
func step_height(gi := -1) -> float:
	var h := float(G(gi)["step_h"]); if gi == 0 or (gi < 0 and gear == 0): h = maxf(h, SHUFFLE_LIFT)
	return h * k()
const SHUFFLE_LIFT := 0.03           ## our number (BONELAB slides): a turn-in-place step lifts 3 cm on the reference leg
const SETTLE_AFTER := 0.35           ## s still after walking before the settle steps
const SETTLE_MIN := 0.035            ## m (reference leg): a foot this far from home after walking settles under the body
const SNAP := 1.6                    ## m (reference leg): further than this from home = a teleport / respawn ⇒ the feet snap
const REACH := 1.25                  ## a step target at most this × leg from its home

func reset() -> void:
	off = [Vector3.ZERO, Vector3.ZERO]; lift = [0.0, 0.0]; heel = [0.0, 0.0]; stepping = [false, false]; prog = [0.0, 0.0]
	_settle = [false, false]; vel = Vector3.ZERO; speed = 0.0; gear = 0; sway = Vector3.ZERO

## drift: per foot, how far its HOME moved in the world this frame from the body's own motion (walk, turn, head sway) —
## NOT from crouch-solve foot moves. dt: seconds. Updates off/lift/heel/sway.
func update(drift: Array, dt: float) -> void:
	if dt <= 0.0: return
	var d0: Vector3 = drift[0]; var d1: Vector3 = drift[1]; d0.y = 0.0; d1.y = 0.0
	var v_now := (d0 + d1) * 0.5 / dt
	vel = vel.lerp(v_now, 1.0 - exp(-dt / 0.12)); vel.y = 0.0
	speed = vel.length()
	gear = pick_gear(gear, vn(speed))
	var moving := speed >= float(data().get("still_v", 0.06)) * sqrt(k())
	if moving: _still_t = 0.0; _settle = [true, true]
	else: _still_t += dt
	var dr := [d0, d1]
	for i in 2:
		off[i] -= dr[i]                                    # a planted foot stays where it is in the world
		if stepping[i]: _from[i] -= dr[i]
		if (off[i] as Vector3).length() > SNAP * k(): off[i] = Vector3.ZERO; stepping[i] = false   # teleport ⇒ snap
	# advance the stepping feet
	for i in 2:
		if not stepping[i]: continue
		var gi: int = _step_gear[i]; var d := G(gi)
		prog[i] = minf(prog[i] + dt * rate(gi), 1.0)
		var lo := float(d["lift"]); var la := float(d["land"])
		var s := smoothstep(lo, la, prog[i]) if la > lo else 1.0
		var tgt := _target(i, gi)
		off[i] = (_from[i] as Vector3).lerp(tgt, s)
		lift[i] = step_height(gi) * hump(prog[i], lo, la, float(d["step_h_at"]))
		heel[i] = float(d["heel"]) * hump(prog[i], 0.0, la, float(d["heel_at"]))
		if prog[i] >= 1.0:
			stepping[i] = false; off[i] = tgt; lift[i] = 0.0; heel[i] = 0.0
	# start a step? WALKING (gear ≥ 1) is RHYTHM: the other foot goes when the stepping one passes `next` (BONELAB), or at
	# once if neither is in the air. SHUFFLE / STANDING is ERROR: a foot goes only once it is past the landing tolerance
	# (a lean or a slow drift keeps the feet planted), plus one settle step each after walking stops.
	var busy := -1
	for i in 2:
		if stepping[i]: busy = i
	if busy < 0 or prog[busy] >= next_at(_step_gear[busy]):
		var cand := -1; var best := -INF
		var vh := vel.normalized() if speed > 0.01 else Vector3.ZERO
		for i in 2:
			if stepping[i]: continue
			var o: Vector3 = off[i]
			var e: float = o.length()
			var want := false
			if moving and gear >= 1: want = busy >= 0 or e > 0.25 * tol() or i != last_step
			elif moving: want = e > tol()
			else: want = e > float(G(0)["tol"][0]) * k() or (_settle[i] and _still_t > SETTLE_AFTER and e > SETTLE_MIN * k())
			if not want: continue
			var score := -o.dot(vh) + 0.1 * e + (0.5 if i != last_step else 0.0)   # the foot most BEHIND, alternating
			if score > best: best = score; cand = i
		if cand >= 0: _start(cand, moving)
	# hips sway toward the support foot while one foot is in the air (BONELAB stepfromtoWeight 0.3 / 0.5 shuffle), capped 3 cm
	sway = Vector3.ZERO
	for i in 2:
		if stepping[i]:
			var sup: Vector3 = off[1 - i]
			sway = sup * float(G(_step_gear[i])["lean"]) * hump(prog[i], 0.0, 1.0, 0.5)
	if sway.length() > 0.03 * k(): sway = sway.normalized() * 0.03 * k()

func _start(i: int, moving: bool) -> void:
	stepping[i] = true; prog[i] = 0.0; _from[i] = off[i]; _step_gear[i] = gear if moving else 0
	if not moving: _settle[i] = false
	last_step = i; steps += 1

## where the stepping foot should land, relative to its home AT LANDING: half a step ahead along the motion (so the
## planted feet straddle the home), the rest of the air time already accounted for by the home's own motion
func _target(i: int, gi: int) -> Vector3:
	var d := G(gi)
	if gi == 0 or speed < 0.05: return vel * 0.15     # a shuffle / settle: back under the body (a touch ahead if drifting)
	var r := maxf(rate(gi), 0.1)
	var period := next_at(gi) / r                     # s between step starts (two per foot cycle)
	var air := (float(d["land"]) - float(d["lift"])) / r
	# planted for 2·period − air while the home moves on: land half of that ahead, lift off half of it behind
	var t: Vector3 = vel * maxf(2.0 * period - air, 0.0) * 0.5
	if t.length() > REACH * leg * 0.5: t = t.normalized() * REACH * leg * 0.5
	return t

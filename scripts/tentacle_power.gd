extends RefCounted
## WATER TENTACLE WHIPS — the numbers + pure maths (7A NEW, t7a-tentacles-1115, list: 7A). Like water_power.gd: no nodes, no
## network, no input reading — unit/water_tentacle_unit drives it with numbers. The world side (server books, net, looks,
## collisions, the tip grab, the slap) is water_tentacles.gd; the rig wiring is power_web_vr.gd `_water_tentacles`.
## Zeke's spec (VR 11-15 22:25–22:28, scratch/helpers/vrtest_6c_1115.md): the earth WALL gesture done while HOLDING GRIP;
## let go of the grip ⇒ a water tentacle on each raised hand (one or both) · whiplash · a slap does DAMAGE · TRIGGER = the tip
## grabs what it touches (release = fling it) · the tip grabs the world ⇒ SWING · hold grip ~1 s ⇒ buzz ⇒ it flows back
## into the pool · FREE (Zeke 23:4x: no pool water). Reference: Project Demigod's TentaclePowerSet (research/demigod_ref/values/
## TentaclePowerSet__*.json — numbers only, our own code). [spec] = Zeke · [demigod] = its number · [bonelab] = damage.gd's
## BONELAB-derived formula · [tune] = a starting value for the headset.

const Damage := preload("res://scripts/damage.gd")

# ---------------------------------------------------------------- the water
const TENT_U := 0.0                    ## [spec Zeke 11-15 23:4x] FREE — no pool water (was 2 u in the first draft). The dismiss still
                                       ## LOOKS like it flows back into the pool [spec 22:28]; nothing is booked.
const LITRES_PER_U := 1.0              ## = water_power.LITRES_PER_U (looks + mass)

# ---------------------------------------------------------------- the gesture (per hand) — the earth pose data, per HAND
const POSE_BASE := "base"              ## data/poses/earth.json: the stance every earth move starts from
const POSE_RAISED := "wall"            ## … and the Wall's raised hand (base → lift the hand up, palm up) [spec: "the wall gesture"]
const RAISE_WINDOW_S := 1.25           ## the earth Wall set's own window_s (base → raised within this)
const RAISE_R_K := 1.3                 ## [tune] a one-hand check is looser than the two-hand set: the raised target's r × this
const DISMISS_S := 1.0                 ## [spec 22:28 "hold ~1 s, controller buzzes"] a fresh grip held this long ⇒ back to the pool
const DISMISS_BUZZ := [0.5, 0.25]      ## [demigod VibrateAmplitude 0.5, VibrateDuration 0.25] the "it's going back" buzz
const RETRACT_S := 0.35                ## [tune] the chain shrinks into the palm over this, then flows to the pool
const GROW_S := 0.25                   ## [tune] a new tentacle grows out of the palm over this
const CAST_SYNC_S := 0.3               ## (looks only) two hands let go within this = one "both" cast in the log

## the hand machine: IDLE → ARMED (grip held, no trigger, hand in the BASE pose) → RAISED (grip still held, hand reached the
## RAISED pose within RAISE_WINDOW_S) → let go of the grip ⇒ "cast". OUT (the caller sets it when the tentacle exists): a
## FRESH grip press held DISMISS_S ⇒ "dismiss" (once). `blocked` = objects first (the hand holds / is about to grab
## something, its trigger belongs to a menu …): no arming, and an armed hand drops back.
static func hand_new() -> Dictionary:
	return {"st": "IDLE", "t0": -1.0, "grip_was": false, "gt0": -1.0, "dismissed": false}

static func hand_step(s: Dictionary, now: float, grip: bool, trig: bool, at_base: bool, at_raised: bool, blocked: bool) -> String:
	var ev := ""
	var edge: bool = grip and not bool(s.grip_was)
	match str(s.st):
		"IDLE":
			if grip and not trig and at_base and not blocked: s.st = "ARMED"; s.t0 = now; ev = "arm"
		"ARMED":
			if not grip or trig or blocked or now - float(s.t0) > RAISE_WINDOW_S + 1e-6: s.st = "IDLE"; ev = "cancel"
			elif at_raised: s.st = "RAISED"; s.t0 = now; ev = "raise"
		"RAISED":
			if trig or blocked: s.st = "IDLE"; ev = "cancel"
			elif not grip: s.st = "IDLE"; ev = "cast"               # (the caller asks the server; it sets OUT on the yes)
		"OUT":
			if edge: s.gt0 = now; s.dismissed = false
			if not grip: s.gt0 = -1.0
			elif float(s.gt0) >= 0.0 and not bool(s.dismissed) and now - float(s.gt0) >= DISMISS_S - 1e-6:
				s.dismissed = true; ev = "dismiss"
	s.grip_was = grip
	return ev

## the tentacle exists (the server said yes) / is gone. A tentacle that appears under a HELD grip needs a fresh press to dismiss.
## Called EVERY tick with the server's word: only a CHANGE does anything (it must never re-arm grip_was each tick — that would
## eat the fresh press the dismiss needs).
static func set_out(s: Dictionary, on: bool) -> void:
	if on and str(s.st) != "OUT": s.st = "OUT"; s.gt0 = -1.0; s.dismissed = false; s.grip_was = true
	elif not on and str(s.st) == "OUT": s.st = "IDLE"; s.t0 = -1.0; s.gt0 = -1.0

## how far through the dismiss hold (0..1) — the looks pulse the tentacle while you hold
static func dismiss_progress(s: Dictionary, now: float) -> float:
	if str(s.st) != "OUT" or float(s.gt0) < 0.0: return 0.0
	return clampf((now - float(s.gt0)) / DISMISS_S, 0.0, 1.0)

# ---------------------------------------------------------------- the chain (verlet)
const NODES := 12                      ## [tune] chain nodes (11 segments)
const LENGTH_M := 2.2                  ## [tune; demigod 6 bones × segmentLength 0.30 = 1.8 m of IK tentacle — ours is longer: a whip]
## (tuned 11-15 night on a python port of chain_step — /tmp only, numbers in the report: at rest the tip droops ~24 cm and is
## still within ~2 s; a 90° arm swing with the hand peaking 5.9 m/s cracks the tip at ~17 m/s AFTER the hand has stopped (the
## overshoot); a hand carried at 1 m/s keeps the tip under the 6 m/s slap line. The first try (damp 0.02, bend share 1.0)
## never settled — it bobbed at 1–3 m/s forever, i.e. it would have slapped whatever it hung next to.)
const DAMP := 0.04                     ## [tune] verlet velocity loss per 90 Hz tick (water in air: little — the whip keeps its wave)
const GRAV_K := 0.5                    ## [tune] gravity × this (the power holds the water up; it still droops at rest)
const BEND_ROOT := 0.8                 ## [tune] bend stiffness at the root … (per 90 Hz tick: the share of the way to straight)
const BEND_TIP := 0.06                 ## … falling to this at the tip: a stiff base + a loose tip = a whip (the wave runs down it)
const BEND_VEL_SHARE := 0.3            ## [tune] only this share of a bend correction becomes VELOCITY (all of it = an undamped spring)
const BEND_EXP := 0.7                  ## the falloff's shape along the chain
const ITERS := 6                       ## distance passes per tick (demigod fabrikIterations 4 — verlet needs a couple more)
const TICK_HZ := 90.0                  ## the per-tick constants are for this rate (stepped by dt ⇒ the same at 72/120 Hz)
const R_ROOT := 0.035                  ## [tune] drawn radius at the hand … (2 u = 2 L over 2.2 m is a 1.7 cm true radius: drawn ×2)
const R_TIP := 0.015                   ## … at the tip
const TIP_BULB := 0.03                 ## [tune] the tip's rounded end
const COLLIDE_FROM := 2                ## nodes from this index out collide with the world (8C water8c-1121: was 4 — "the base is inside my reach" is false in a crouched slam; node 1 is the hand's aim, never moved)
const NODE_R := 0.03                   ## a node rests this far off a surface it hits

static func seg_len(length := LENGTH_M, n := NODES) -> float: return length / float(n - 1)

static func bend_k(i: int, n := NODES) -> float:
	var x := clampf(float(i) / float(maxi(n - 1, 1)), 0.0, 1.0)
	return lerpf(BEND_ROOT, BEND_TIP, pow(x, BEND_EXP))

## the per-tick constant k (at TICK_HZ) for a step of dt: 1 − (1 − k)^(dt·TICK_HZ) — the same feel at any frame rate
static func k_dt(k: float, dt: float) -> float: return 1.0 - pow(1.0 - clampf(k, 0.0, 1.0), maxf(dt, 0.0) * TICK_HZ)

## a new chain lying straight out of the hand: p = positions, q = last tick's (verlet velocity = p − q), grow = 0..1 of its length
static func chain_new(root: Vector3, dir: Vector3, grow := 0.0, n := NODES) -> Dictionary:
	var d := dir.normalized() if dir.length() > 1e-6 else Vector3.FORWARD
	var p := PackedVector3Array(); p.resize(n)
	for i in n: p[i] = root + d * seg_len() * float(i) * grow
	return {"p": p, "q": p.duplicate(), "grow": grow, "contact": [], "tip_v": Vector3.ZERO, "vh": []}

## the chain's current (grown) segment length
static func cur_seg(ch: Dictionary) -> float: return seg_len() * clampf(float(ch.grow), 0.0, 1.0)

## ONE TICK. root = the palm, dir = the hand's aim (node 1 sits along it: the hand steers the base), g = gravity (world),
## pin = null | Vector3 — the TIP held there (a swing anchor), soft = {} | {i: target} — nodes sprung toward targets
## (an observer's copy following the owner's stream), soft_k = the share per tick. Returns the tip velocity (m/s).
static func chain_step(ch: Dictionary, root: Vector3, dir: Vector3, dt: float, g: Vector3, pin = null, soft := {}, soft_k := 0.35) -> Vector3:
	var p: PackedVector3Array = ch.p; var q: PackedVector3Array = ch.q
	var n := p.size()
	if dt <= 0.0 or n < 3: return Vector3.ZERO
	var d := dir.normalized() if dir.length() > 1e-6 else Vector3.FORWARD
	var seg := cur_seg(ch)
	# a teleport / a big hand jump: the whole chain moves with the root (no 50 m whip)
	if (p[0] as Vector3).distance_to(root) > 3.0:
		var sh: Vector3 = root - p[0]
		for i in n: p[i] += sh; q[i] += sh
	var tip_was: Vector3 = p[n - 1]
	var keep := pow(1.0 - DAMP, dt * TICK_HZ)
	# gravity per tick ∝ dt (not dt²): the bend correction it balances is per-tick ∝ dt too, so the REST droop is the same at
	# 72 / 90 / 120 Hz (with dt² it was ∝ dt: 9 cm apart 72 vs 120 Hz; now 3 cm, identical at 90 — python port, 11-15)
	var acc := g * GRAV_K * dt / TICK_HZ
	for i in range(2, n):
		var v: Vector3 = (p[i] - q[i]) * keep
		q[i] = p[i]
		p[i] += v + acc
	q[0] = p[0]; q[1] = p[1]
	p[0] = root; p[1] = root + d * seg
	# bend: each node toward the straight continuation of the segment before it (stiff root, loose tip)
	for i in range(2, n):
		var prev: Vector3 = p[i - 1] - p[i - 2]
		if prev.length() < 1e-6: prev = d
		var want: Vector3 = p[i - 1] + prev.normalized() * seg
		var dd: Vector3 = (want - p[i]) * k_dt(bend_k(i, n), dt)
		p[i] += dd; q[i] += dd * (1.0 - BEND_VEL_SHARE)
	for i in soft:
		var k := int(i)
		if k >= 2 and k < n: p[k] = p[k].lerp(soft[i], k_dt(soft_k, dt))
	var pinned: bool = pin != null and (pin as Vector3).is_finite()
	if pinned: p[n - 1] = pin
	# inextensible: distance passes (the root pair is fixed; a pinned tip is fixed)
	for _it in ITERS:
		for i in range(1, n):
			var a: Vector3 = p[i - 1]; var b: Vector3 = p[i]
			var delta := b - a
			var l := delta.length()
			if l < 1e-7: continue
			var corr := delta * ((l - seg) / l)
			var fa := i - 1 >= 2; var fb := not (pinned and i == n - 1)
			if fa and fb: p[i - 1] = a + corr * 0.5; p[i] = b - corr * 0.5
			elif fb: p[i] = b - corr
			elif fa: p[i - 1] = a + corr
	ch.p = p; ch.q = q
	var tv: Vector3 = (p[n - 1] - tip_was) / dt
	# a 3-tick average of the tip velocity (a fling uses it — one tick is noisy)
	var vh: Array = ch.vh; vh.append(tv); if vh.size() > 3: vh.pop_front()
	var avg := Vector3.ZERO
	for x in vh: avg += x
	ch.tip_v = avg / float(vh.size())
	return tv

## grow / shrink the chain toward a target share of its length (a spawn grows, a dismiss shrinks) → the new share
static func grow_step(ch: Dictionary, target: float, dt: float, secs: float) -> float:
	var g := float(ch.grow)
	g = move_toward(g, clampf(target, 0.0, 1.0), dt / maxf(secs, 1e-3))
	ch.grow = g
	return g

static func tip(ch: Dictionary) -> Vector3: return (ch.p as PackedVector3Array)[(ch.p as PackedVector3Array).size() - 1]
static func mid(ch: Dictionary) -> Vector3:
	var p: PackedVector3Array = ch.p
	return p[p.size() / 2]

## the drawn radius along the chain (x = 0 at the hand … 1 at the tip)
static func radius_at(x: float) -> float: return lerpf(R_ROOT, R_TIP, clampf(x, 0.0, 1.0))

# ---------------------------------------------------------------- the slap (damage)
const SLAP_MIN_MPS := Damage.DEFAULT_MIN_V * Damage.PROP_THR_X   ## [bonelab A.1] 6 m/s — the SAME threshold as every prop club
const TIP_KG := 1.0                    ## [tune] the effective mass behind the tip (the wave's water; a 2 L tentacle ⇒ ~half of it)
const SLAP_CD_S := 0.25                ## [demigod clawStrikeImpactCooldown 0.25] per target
const TIP_R := 0.12                    ## [demigod clawRadius 0.10 + slack] the tip touches what is within this
const SLAP_PROP_J_MAX := 20.0          ## [demigod clawDamageForceToObjects 20] the most impulse one slap gives a prop (N·s)
const WHIP_MAX_SERVER := 6.0           ## server: the most one whip slap may claim (a 30 m/s crack = 0.2·1·24 = 4.8)
const ARM_REACH_M := 1.0               ## server: head → palm
const REACH_SLACK_M := 0.8             ## server: latency + the chain's overshoot
static func reach_m() -> float: return ARM_REACH_M + LENGTH_M + REACH_SLACK_M   ## a tip / a whip hit vs the caster's head (4 m)

## damage of a slap at closing speed v (m/s) — damage.gd's blunt prop formula with the tip's mass; 0 under SLAP_MIN_MPS
static func slap_damage(v_close: float) -> float:
	if v_close < SLAP_MIN_MPS: return 0.0
	return minf(Damage.prop_damage(TIP_KG, v_close, Damage.DEFAULT_MIN_V), WHIP_MAX_SERVER)

## the impulse a slap gives a loose prop (along the tip's travel), capped
static func slap_impulse(tip_v: Vector3) -> Vector3: return (tip_v * TIP_KG).limit_length(SLAP_PROP_J_MAX)

# ---------------------------------------------------------------- the tip grab (props)
const DRIVE_W := 35.0                  ## [demigod grabDriveMaxAngularFrequency 35] rad/s — the held prop's drive toward the tip …
const DRIVE_ZETA := 1.0                ## [demigod grabDriveDampingRatio 1.0] … critically damped (no orbit, no overshoot)
const LIFT_KG := 30.0                  ## [tune] heavier than this ⇒ the drive scales down by LIFT_KG / m (a car is not a mug)
const DRIVE_MAX_MPS := 20.0            ## [tune] the drive never asks for more than this (no rocket mugs)
const LEASH_M := 1.0                   ## [demigod clawStrikeLeash 1.0] a held prop this far from the tip (blocked, too heavy) is let go
const FLING_MAX_MPS := 24.0            ## = fire_power.THROW_MAX_SPEED (the server's throw cap)
const GRAB_MAX_KG := 400.0             ## [tune] the tip can't latch onto anything heavier (it anchors to it instead? no: it slips)

## the velocity a held prop at p (velocity pv, mass kg) is driven to this tick: a critically-damped spring toward the tip
## (moving at tip_v) — v = tip_v + (tip − p)·ω·k, the extra over pv scaled by LIFT_KG/m for heavy things, capped.
static func drive_vel(p: Vector3, pv: Vector3, tip_at: Vector3, tip_v: Vector3, kg: float) -> Vector3:
	var w := DRIVE_W / (2.0 * DRIVE_ZETA)  ## position gain of a critically damped follower (velocity matched to the tip's)
	var want: Vector3 = tip_v + (tip_at - p) * w
	var k := clampf(LIFT_KG / maxf(kg, 0.01), 0.0, 1.0)
	return (pv + (want - pv) * k).limit_length(DRIVE_MAX_MPS)

## the fling: the tip's (averaged) velocity, capped at the throw cap
static func fling_vel(tip_v: Vector3) -> Vector3: return tip_v.limit_length(FLING_MAX_MPS) if tip_v.is_finite() else Vector3.ZERO

static func leash_broken(prop_at: Vector3, tip_at: Vector3) -> bool: return prop_at.distance_to(tip_at) > LEASH_M

# ---------------------------------------------------------------- the net (compact shape)
const SHAPE_SEND_S := 1.0 / 15.0       ## [tune] owner → server → everyone: the mid + tip points, 15 Hz
const SHAPE_TTL_S := 1.0               ## an observer's copy with no stream this long falls limp (it still exists till the server says)
const SOFT_K := 0.35                   ## an observer's mid/tip nodes spring toward the streamed points this share per tick
const MODES := ["free", "prop", "anchor", "retract"]

## server: a streamed shape must be plausible — finite, the tip within reach of the sender's head, the mid within its tip's
static func shape_ok(head: Vector3, mid_at: Vector3, tip_at: Vector3, mode: int) -> bool:
	if not (mid_at.is_finite() and tip_at.is_finite() and head.is_finite()): return false
	if mode < 0 or mode >= MODES.size(): return false
	return head.distance_to(tip_at) <= reach_m() and head.distance_to(mid_at) <= reach_m()

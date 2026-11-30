extends RefCounted
## WATER POWER — the numbers + pure maths (6C water W1, list: none). Like fire_power.gd: no nodes, no network, no input
## reading — a unit suite drives it with numbers (unit/water_ledger_unit). The world side is water_casts.gd (server-owned
## volumes), the ledger is water_ledger.gd, the rig wiring is power_web_vr.gd `_water_casts`.
## THE plan: research/water_ice_plan_2026-11-14.md §W1, with Zeke's answers research/zeke_specs/water_ice_decisions_2026-11-14.txt
## overriding it (Q5: a FULL pool = 10 normal shots; a co-op fireball needs 6 · Q9: unclaimed puddles DRY UP — no time
## chosen, so PUDDLE_DRY_S is a [tune] value). [spec] = Zeke/Vale's spec or Zeke's answer · [tune] = a starting value.
##
## All volume is in SHOT UNITS (u): 1 u = one normal punched shot [spec]. LITRES_PER_U is used only for looks + mass.
##
## MAKE / DRAW (per hand, plan §3.1 + C7):
##   palm UP   + trigger held GEN_HOLD_S with no grip  ⇒ "gen":  +GEN_U to the pool (let go + hold again for the next) [spec]
##   palm DOWN + trigger held GEN_HOLD_S with no grip  ⇒ "draw": DRAW_U from the source the hand aims at (≤ DRAW_RANGE_M)
##   The hold is timed from when BOTH the trigger is down AND the palm is in that pose (a palm that turns restarts it).
##   A grip during the hold (trigger→grip = JET, W3) or an ICE double-tap-hold (W5) spends the hold: nothing is granted
##   until the trigger is let go. A double tap's first tap (< 0.25 s) can never reach GEN_HOLD_S.

const Arb := preload("res://scripts/input_arbiter.gd")   ## (W7) Q2 routing rules live there (blizzard_may_start)
const POOL_MAX_U := 10.0               ## [spec Q5] a FULL pool = 10 normal shots
const COOP_FIREBALL_U := 6.0           ## [spec Q5] a co-op fireball needs 6 shots' worth of water (W5/W6 extinguish)
const GEN_HOLD_S := 0.6                ## [tune] trigger held this long (palm up/down, no grip) = one increment
const GEN_U := 1.0                     ## [tune] one palm-up increment
const DRAW_U := 1.0                    ## [tune] one palm-down draw
const GEN_SLACK := 0.8                 ## server: two grants of one hand may come GEN_HOLD_S × this apart (network jitter)
const DRAW_RANGE_M := 6.0              ## [tune] a source this far from the hand (server: from the head + DRAW_SLACK_M)
const DRAW_SLACK_M := 1.5              ## server: reach slack (latency, arm length — the head is what the server knows)
const DRAW_CONE_DEG := 35.0            ## [tune] client aim: a source within this of where the hand points / the palm faces
const OPEN_SURF_M := 0.6               ## server: an "open water" draw point must be within this of a water surface
const PUDDLE_NEAR_M := 1.0             ## server: a puddle draw point must be within this of that puddle
const POOL_NEAR_M := 0.30              ## [tune] the pool's NEAR edge stays this far in front of the chest [spec: in punch reach]
const POOL_DROP_M := 0.15              ## [tune] the pool's centre sits this far below the chest
const CHEST_BELOW_HEAD_M := 0.45       ## [inf] chest height under the head (the body frame, same for every player)
const BODY_YAW_TAU_S := 0.35           ## [tune] the pool follows the body's YAW smoothed — never snapped to a head glance
const LITRES_PER_U := 1.0              ## [tune] 1 u = 1 L ⇒ 1 kg (looks + mass only)
const POOL_LOOK_K := 1.6               ## [tune] the pool is drawn this × its true-volume radius (10 L is only 13 cm)
const PUDDLE_DRY_S := 90.0             ## [tune, Q9: "eventually dry up", no time chosen] untouched this long ⇒ it starts drying
const PUDDLE_DRY_FADE_S := 20.0        ## [tune] … and is gone this long after that
const PUDDLE_FAST_DRY_S := 6.0         ## (7A) [tune] a skate-melt / skated-over puddle starts drying after this …
const PUDDLE_FAST_FADE_S := 4.0        ## (7A) [tune] … and is gone this long after
const SKATE_OVER_MPS := 3.0            ## (7A) a player this fast within SKATE_OVER_M of a puddle (feet height) "skates over" it
const SKATE_OVER_M := 1.0
const PUDDLE_MERGE_M := 0.6            ## new water landing within this of a puddle feeds it instead of making another
const PUDDLE_MAX := 48                 ## server cap (the oldest dries out at once — unlimited water ≠ unlimited objects)
const EPS := 1e-6

## the pool's drawn radius for u units (a sphere of u × LITRES_PER_U litres, × POOL_LOOK_K)
static func pool_radius(u: float) -> float:
	if u <= EPS: return 0.0
	var m3 := u * LITRES_PER_U * 0.001
	return pow(3.0 * m3 / (4.0 * PI), 1.0 / 3.0) * POOL_LOOK_K

## the pool's centre: in front of the chest along the body's flat forward, its NEAR edge POOL_NEAR_M out, POOL_DROP_M below
## the chest — so it grows AWAY from the body, never into it [spec]. head = head position, fwd = the body's forward.
static func pool_centre(head: Vector3, fwd: Vector3, u: float) -> Vector3:
	var f := Vector3(fwd.x, 0.0, fwd.z)
	f = f.normalized() if f.length() > 1e-4 else Vector3.FORWARD
	var chest := head + Vector3(0.0, -CHEST_BELOW_HEAD_M, 0.0)
	return chest + f * (POOL_NEAR_M + pool_radius(u)) + Vector3(0.0, -POOL_DROP_M, 0.0)

## the body's forward, smoothed in YAW toward the head's flat forward (a glance doesn't swing the pool; a turn does)
static func body_yaw_step(prev: Vector3, head_fwd: Vector3, dt: float) -> Vector3:
	var h := Vector3(head_fwd.x, 0.0, head_fwd.z)
	if h.length() < 1e-4: return prev
	h = h.normalized()
	if prev.length() < 1e-4: return h
	var a := 1.0 - exp(-dt / BODY_YAW_TAU_S)
	var p := Vector3(prev.x, 0.0, prev.z).normalized()
	var ang := p.signed_angle_to(h, Vector3.UP)
	return p.rotated(Vector3.UP, ang * a)

## a fresh per-hand make/draw state
static func hand_new() -> Dictionary:
	return {"pose": "", "t0": -1.0, "spent": false}

## one tick of a hand's make/draw gesture. trig/grip = the arbiter's held flags, palm = "" | "UP" | "DOWN", ice = the hand
## is in an ICE double-tap-hold. Returns "gen" | "draw" | "" (at most one per trigger hold).
static func hand_step(st: Dictionary, now: float, trig: bool, grip: bool, palm: String, ice := false) -> String:
	if not trig:
		st.pose = ""; st.t0 = -1.0; st.spent = false
		return ""
	if grip or ice: st.spent = true                   # a jet / fist / ice hold took this press (C7)
	if st.spent: return ""
	if palm != st.pose:                               # the pose changed: the hold restarts in the new pose
		st.pose = palm; st.t0 = now
	if palm == "" or now - float(st.t0) < GEN_HOLD_S - 1e-6: return ""
	st.spent = true                                   # one grant per hold — let go and hold again for the next [spec]
	return "gen" if palm == "UP" else "draw"

# ================================================================ W2 (6C water W2, list: none): punch shots, dump, scoop,
# water PARCELS (arc under gravity), splash → reclaimable puddle, knockback = real momentum.
# Plan §W2; Zeke 11-14: Q6 shots ARC under gravity and FAST PUNCHES launch them FAST (no slow cap — the top clamp is only
# an anti-cheat bound); Q5 a full pool = 10 normal shots; Q9 leftover water keeps going + splashes (W6 does the
# extinguishing — a parcel CARRIES its u now so W6 can read it).
const PUNCH_MIN_MPS := 1.2             ## [tune, 7A looser: was 1.5] a fist entering the pool this fast (along its forward) = a shot
const PUNCH_SLACK_M := 0.16            ## [tune, 7A looser: was 0.10] the pool's punch target is its drawn radius + this (a 1 u pool is ~10 cm)
const PUNCH_ARMED_M := 0.30            ## (7A) a fist within the punch radius + this = "armed": my pool glows (the visible window)
const SHOT_U := 1.0                    ## [spec] one normal shot = 1 u (less in the pool ⇒ the rest)
const SHOT_GAIN := 4.0                 ## [tune] launch speed = punch speed × this [spec: speed from the punch, never the volume]
const SHOT_MIN_MPS := 6.0              ## [tune] a punch that counts launches at least this
const SHOT_MAX_MPS := 45.0             ## [Q6] NOT a feel cap — only the anti-cheat bound (a 11 m/s punch × 4)
const SHOT_RATE := 6.0                 ## [tune] shots / s per hand (server pacing; rapid fire = repeat punches [spec])
const SHOT_GRAVITY := 1.0              ## [Q6] parcels ARC under full gravity
const G := 9.8
const DUMP_SYNC_S := 0.30              ## [tune, 7A: "the timing window" was too tight at 0.15] both fists in within this = the WHOLE PUNCH (the whole pool) [spec]
const SCOOP_U := 0.5                   ## [tune] grip inside the pool = this much into the palm
const SCOOP_THROW_MIN_MPS := 1.2       ## a scoop let go slower than this is NOT a throw (fire's THROW_MIN_MPS)
const SCOOP_GAIN := 1.0                ## a scooped handful flies at the hand's speed (it's a throw, not a power punch)
const PARCEL_MAX_S := 8.0              ## a parcel that never hits anything in this long is gone (booked as dried)
const PARCEL_ARM_M := 0.25             ## a parcel can't hit for its first this-many metres (the thrower's own hands)
const PARCEL_LOOK_K := 1.25            ## drawn radius × its true volume radius
const PLAYER_KG_KNOCK := 75.0          ## [inf] a player's mass for water knockback
const KNOCK_UP_MIN := 0.2              ## [tune] at least this share of a player's knock is UP (so it lifts off the floor)
const KNOCK_CAP_MPS := 8.0             ## [tune] the most Δv one parcel gives a player
const SERVER_HAND_SLACK_M := 0.7       ## server: the fist must be within this of the hand pose it last saw (latency)
const SERVER_POOL_SLACK_M := 0.6       ## server: … and within the pool (from its head pose) + this

## how much one punch takes from a pool of `pool` u: SHOT_U, or what's left (a partial last shot); 0 = empty
static func shot_volume(pool: float) -> float:
	return clampf(pool, 0.0, SHOT_U) if pool > EPS else 0.0

## launch speed from the PUNCH speed only (never the volume): 0 = not a punch
static func shot_speed(punch_mps: float) -> float:
	if not is_finite(punch_mps) or punch_mps < PUNCH_MIN_MPS: return 0.0
	return clampf(punch_mps * SHOT_GAIN, SHOT_MIN_MPS, SHOT_MAX_MPS)

## a fist's punch speed: its velocity along its forward (knuckles) axis — a hand drifting sideways through the pool isn't one
static func punch_mps(hand_v: Vector3, fist_fwd: Vector3) -> float:
	if fist_fwd.length() < 1e-4 or not hand_v.is_finite(): return 0.0
	return maxf(hand_v.dot(fist_fwd.normalized()), 0.0)

## the pool's punch target radius for u units
static func punch_radius(u: float) -> float:
	return pool_radius(maxf(u, SHOT_U)) + PUNCH_SLACK_M

## a fist that was OUTSIDE the pool last tick and is INSIDE now, moving forward ≥ PUNCH_MIN_MPS: the punch speed, else 0
static func punch_enter(was_in: bool, now_in: bool, hand_v: Vector3, fist_fwd: Vector3) -> float:
	if was_in or not now_in: return 0.0
	var s := punch_mps(hand_v, fist_fwd)
	return s if s >= PUNCH_MIN_MPS else 0.0

## the dump's aim: the normalised sum of the two punch directions (a degenerate pair → the first)
static func dump_dir(d0: Vector3, d1: Vector3) -> Vector3:
	var s := d0.normalized() + d1.normalized()
	return s.normalized() if s.length() > 1e-3 else d0.normalized()

## where a parcel launched from p0 at v0 is t s later (½gt² — the arc the server flies)
static func arc_pos(p0: Vector3, v0: Vector3, t: float) -> Vector3:
	return p0 + v0 * t + Vector3.DOWN * 0.5 * G * SHOT_GRAVITY * t * t

## one parcel tick (semi-implicit would drift from ½gt²: this is the exact step for constant gravity) → [pos, vel]
static func arc_step(p: Vector3, v: Vector3, dt: float) -> Array:
	var a := Vector3.DOWN * G * SHOT_GRAVITY
	return [p + v * dt + a * 0.5 * dt * dt, v + a * dt]

## a parcel's true-volume radius (m) and drawn radius
static func parcel_radius(u: float) -> float:
	var m3 := maxf(u, 0.01) * LITRES_PER_U * 0.001
	return pow(3.0 * m3 / (4.0 * PI), 1.0 / 3.0)

## momentum (kg·m/s) of u units at velocity v
static func momentum(u: float, v: Vector3) -> Vector3:
	return v * u * LITRES_PER_U

## a player's Δv from a parcel of u at v: p / PLAYER_KG_KNOCK, at least KNOCK_UP_MIN of it UP, capped
static func player_knock(u: float, v: Vector3) -> Vector3:
	var dv := momentum(u, v) / PLAYER_KG_KNOCK
	var m := dv.length()
	if m < 1e-4: return Vector3.ZERO
	if dv.y < m * KNOCK_UP_MIN:
		var flat := Vector3(dv.x, 0.0, dv.z)
		var fl := flat.length()
		var up := m * KNOCK_UP_MIN
		var side := sqrt(maxf(m * m - up * up, 0.0))
		dv = (flat / fl * side if fl > 1e-5 else Vector3.ZERO) + Vector3.UP * up
	return dv.limit_length(KNOCK_CAP_MPS)

# ================================================================ W3 (6C water W3, list: none): WATER JETS + jet flight
# under CEILINGS THAT FOLLOW THE GROUND. Plan §W3; Zeke 11-14: Q3 jets run at FIXED power while skating (SKATE_JET_THROTTLE,
# W8 uses it) · Q7 slows apply to jet flight (status_fx: thrust + top speed × (1 − slow)) · Q8 frozen = no jet.
## JET = trigger THEN grip (arbiter order TRIG_THEN_GRIP), per hand — one hand can jet while the other works the pool [spec].
## Thrust, throttle, top speed = fire's jet flight (fire_power.jet_thrust_hands / fly_cap_hands / throttles_step): ONE flight
## model, two elements. What water adds is the CEILING: the height is measured above the LOCAL ground (5 down-rays under me,
## the highest hit, smoothed over GROUND_SMOOTH_S so a ledge doesn't snap it) — fly over a 5 m roof and the ceiling rises with
## the roof [spec]. Above ceiling − JET_TAPER_M the jets' surplus over gravity fades to 0 at the ceiling and the climb rate is
## braked (CEIL_VUP_K), so a hover settles AT the ceiling; above it the jets can't quite hold me (I sink back gently).
## Horizontal thrust is never touched. Jets are GENERATED water [spec]: they never drain the pool (jet_cost = 0, a stub).
const JET_CEIL_M := {1: 8.0, 2: 12.0}  ## [spec] one jetting hand 8 m, two 12 m above the local ground
const JET_TAPER_M := 1.5               ## [tune] the upward push fades over this band under the ceiling
const CEIL_VUP_K := 2.0                ## [tune] in the band: climb ≤ this × the metres left (settles at the ceiling, no overshoot)
const CEIL_SINK_MIN := 0.5            ## [tune] … and the sink brake never slows a descent under this (m/s)
const CEIL_SINK_M := 1.0               ## [tune] above the ceiling the jets' hold fades to 0 over this (sink back, never a drop)
const GROUND_SMOOTH_S := 0.4           ## [tune] the ground height under me, smoothed (a ledge / roof edge eases the ceiling)
const GROUND_PROBE_M := 0.5            ## the 4 extra down-rays sit this far out from my body (+ one straight down)
const GROUND_RAY_M := 80.0             ## how far down the rays look (nothing under me ⇒ the last known ground stays)
## (7A, Zeke 21:01: "one-hand water jet DROPS him") the spec gives ONE jetting hand an 8 m ceiling, so one hand must be able to
## fly: fire's 14 m/s² × the 0.75 start throttle = 10.5 — barely over g and UNDER it once the palm tilts > 21° (a steering hand).
## One water jet gets × ONE_JET_K (13.1 m/s² at 0.75: still holds g with the palm 41° off down); the ceiling's taper keeps the
## extra from overshooting. Two hands are untouched. one_jet_holds(throttle, tilt) is the guard's maths.
const ONE_JET_K := 1.25
static func one_jet_holds(throttle: float, tilt_deg: float, per_hand := 14.0, g := 9.8) -> bool:
	return per_hand * ONE_JET_K * throttle * cos(deg_to_rad(tilt_deg)) >= g
const SKATE_JET_THROTTLE := 0.75       ## [Q3] jets run at this FIXED power while skating (W8)
const JET_REACH := {1: 3.0, 2: 4.5}    ## [tune] the stream's reach by hands combined (walls cut it — fire's jet_reach_clear)
const JET_WIDTH := {1: 0.15, 2: 0.3}   ## [tune] the stream's radius at its far end
const JET_PUSH_N := {1: 60.0, 2: 140.0}   ## [tune] steady force on a loose prop in the stream (more push than fire's 40/100, no heat)
const JET_PLAYER_N := {1: 300.0, 2: 600.0}   ## [tune] (9HF-16) steady push on a PLAYER in the stream (water users too): 75 kg ⇒ 4 / 8 m/s² at the palm → 0 at the reach
const JET_WIND := {1: 10.0, 2: 15.0}   ## [tune] the stream as a wind source (wind_sources.gd: cloth, light props)
const JET_Q_U := 1.5                   ## [tune] u/s a jetting hand delivers to whatever its stream reaches (W6 extinguish reads it)
const JET_SEND_S := 0.1                ## client → server jet stream rate (10 Hz, fire's FLAME_SEND_S)
const JET_TTL_S := 0.5                 ## server: a jet not refreshed this long is off (a lost client)

## the ceiling (m above the local ground) for this many jetting hands (0 ⇒ no jets ⇒ no ceiling: INF)
static func jet_ceiling(hands: int) -> float:
	if hands <= 0: return INF
	return float(JET_CEIL_M[2 if hands >= 2 else 1])

## the ground under me from the down-rays: the HIGHEST hit (null / NAN entries = that ray found nothing); NAN = none hit
static func ground_of(hits: Array) -> float:
	var g := NAN
	for h in hits:
		if h == null or not (h is float or h is int) or is_nan(float(h)): continue
		g = float(h) if is_nan(g) else maxf(g, float(h))
	return g

## one smoothing step of the ground height (exp, GROUND_SMOOTH_S): a first reading is taken as is; NAN raw keeps prev
static func ground_step(prev: float, raw: float, dt: float) -> float:
	if is_nan(raw): return prev
	if is_nan(prev): return raw
	return prev + (raw - prev) * (1.0 - exp(-maxf(dt, 0.0) / GROUND_SMOOTH_S))

## the share (0..1) of the jets' SURPLUS lift still allowed at height h above the ground: 1 under the band, 0 at the ceiling
static func ceiling_k(h: float, hands: int) -> float:
	var c := jet_ceiling(hands)
	if is_inf(c): return 1.0
	return clampf((c - h) / JET_TAPER_M, 0.0, 1.0)

## the jets' thrust a (m/s², world, gravity NOT included) shaped by the ceiling at height h: the horizontal part untouched;
## the upward part = what holds me against gravity (g) + the surplus × ceiling_k; above the ceiling the hold fades over
## CEIL_SINK_M. Downward thrust is never touched.
static func ceiling_accel(a: Vector3, h: float, hands: int, g: float) -> Vector3:
	if a.y <= 0.0 or hands <= 0: return a
	var c := jet_ceiling(hands)
	var hold := minf(a.y, g)
	var up := hold + maxf(a.y - g, 0.0) * ceiling_k(h, hands)
	if h > c: up = hold * clampf(1.0 - (h - c) / CEIL_SINK_M, 0.0, 1.0)
	return Vector3(a.x, up, a.z)

## the climb-rate brake: in the band under the ceiling my upward speed ≤ CEIL_VUP_K × the metres left (0 at / over it).
## And the SINK brake (lifting = my jets push me UP): over the ceiling (a roof edge I just flew off, a ledge that dropped
## away) I sink at ≤ CEIL_VUP_K × the metres over (≥ CEIL_SINK_MIN) — the jets let me down gently, never a free fall that
## overshoots under the ceiling. Not lifting (jets aimed sideways / up) = no brake: a jump off a cliff still falls.
static func ceiling_vel(v: Vector3, h: float, hands: int, lifting := true) -> Vector3:
	var c := jet_ceiling(hands)
	if is_inf(c): return v
	if v.y < 0.0 and lifting and h > c: return Vector3(v.x, maxf(v.y, -maxf(CEIL_VUP_K * (h - c), CEIL_SINK_MIN)), v.z)
	if v.y <= 0.0 or h < c - JET_TAPER_M: return v
	return Vector3(v.x, minf(v.y, maxf(CEIL_VUP_K * (c - h), 0.0)), v.z)

## jets are generated water: the pool is never drained (stamina hook stub, plan §W3)
static func jet_cost(_u_per_s: float) -> float:
	return 0.0

static func jet_reach(hands: int) -> float:
	return float(JET_REACH[2 if hands >= 2 else 1])

# ================================================================ W5 — ICE PROJECTILES (icicle, ice ball, co-op mega ice ball)
## Plan §W5 + Zeke's 11-14 answers (research/zeke_specs/water_ice_decisions_2026-11-14.txt), which OVERRIDE the plan:
##   icicle  slow 25 % for 3 s [spec Q1: 3 s — the plan's "25 %" stands]       ice ball  slow 50 % [spec] for ICEBALL_SLOW_S [tune]
##   co-op mega  FROZEN 2 s, then a thaw slow 50 % → 0 over 4 s [spec Q1]     strongest slow only (status_fx: max, never a sum)
##   Q11 ICICLES WEAKEN MEGA FIREBALLS like water does: an ice projectile hitting a fireball adds ICE_WATER_U[tier] shot-units of
##   water into that fireball's 2 s extinguish window [spec window/thresholds: 1 / 3 / 6 u]. The ice→water equivalence was NOT
##   chosen by Zeke ⇒ [tune] ICE_WATER_U = {1: 1.0, 2: 3.0, 4: 6.0}: an icicle = one water shot (1 icicle puts out a normal
##   fireball, 3 within 2 s a 2-hand mega, 6 a co-op one), and each ice tier = the fire threshold of the SAME tier (so a matched
##   pair cancels — the plan's W6 "matched cancel" falls out of the same window).
## ICE hand = the arbiter's double-tap-and-hold (W0); the charge is power_cast's (1.5 / 3 / 5.5 s, the fire haptic) [spec].
const ICE_CHARGE_S := {1: 1.5, 2: 3.0, 4: 5.5}   ## [spec] icicle / ice ball (own two hands together) / co-op 4 hands
const ICICLE_SLOW := 0.25              ## [spec]
const ICICLE_SLOW_S := 3.0             ## [spec Q1]
const ICEBALL_SLOW := 0.5              ## [spec]
const ICEBALL_SLOW_S := 3.0            ## [tune] (Zeke chose 50 %, no duration — the plan's 3 s)
const MEGA_FREEZE_S := 2.0             ## [spec Q1]
const MEGA_THAW := 0.5                 ## [spec] the thaw starts at 50 % …
const MEGA_THAW_S := 4.0               ## [spec Q1] … and fades to 0 over 4 s (linear)
const ICE_WATER_U := {1: 1.0, 2: 3.0, 4: 6.0}    ## [tune, Q11] shot-units of water an ice projectile is worth against FIRE
const FIRE_OUT_U := {1: 1.0, 2: 3.0, 4: COOP_FIREBALL_U}   ## [spec] water needed within EXT_WINDOW_S to put a fireball out
const EXT_WINDOW_S := 2.0              ## [spec] the rolling window; each contribution drops out on its own
const ICICLE_GAIN := 3.0               ## [tune, 7A: Zeke 20:52 "doesn't fly as fast as it should" — was 2.2] icicle speed = throw speed × this …
const ICICLE_MIN_MPS := 16.0           ## [tune, 7A: was 8 — a gentle flick now flies near the ice ball's 18 m/s] … at least …
const ICICLE_MAX_MPS := 36.0           ## [tune, 7A: was 28] … at most (also the server's bound)
const ICEBALL_MPS := 18.0              ## [tune] a fast blunt sphere at a fixed speed
const MEGA_ICE_MPS := 10.0             ## [tune, no plan number] the co-op mega flies slower than the 2-hand ball (fire's megas do too)
const ICE_DISMISS_S := 0.5             ## (icefix-1114) a RESTING icicle melts after the hand hangs low this long (fire DISMISS_HOLD_S)
const ICE_THROW_MIN := 1.2             ## a release slower than this is no throw (fire's THROW_MIN_MPS) — the ice stays in the palm
const ICE_GRAVITY := 0.0               ## [inf: "launched straight forward"] ice flies straight (fire's D-ARC = 0 too)
const ICE_RANGE_M := {1: 30.0, 2: 30.0, 4: 40.0}   ## [tune] an ice projectile that hits nothing melts away after this travel
const ICICLE_R := 0.03                 ## [tune] the icicle: a CAPSULE 0.03 × 0.35 m (primitives only — plan §2.4)
const ICICLE_LEN := 0.35
const ICE_BALL_R := {1: 0.03, 2: 0.18, 4: 0.45}    ## [tune] the swept sphere per tier (tier 1 = the icicle's radius)
const ICE_KG := {1: 0.3, 2: 6.0, 4: 30.0}          ## [tune] mass (prop impulse = m × v)
const ICE_KNOCK_NS := {1: 0.0, 2: 12.0, 4: 40.0}   ## [tune] a PLAYER hit: this impulse / PLAYER_KG_KNOCK, capped …
const ICE_KNOCK_CAP := {1: 0.0, 2: 3.0, 4: 5.0}    ## [tune] … at this Δv (m/s). Tier 1 never knocks (it lodges)
const ICICLE_LODGE_S := 3.0            ## [tune] a lodged icicle shows this long (props via a frozen piece; players on the body)
const COOP_REL_S := 0.25               ## [tune] both casters must throw within this …
const COOP_ANG_DEG := 35.0             ## [tune] … in directions within this of their mean — else the mega is HELD
const ICE_ARM_M := 0.35                ## an ice projectile can't hit anything for its first this-many metres (the thrower)
const ICE_MAX := 24                    ## alive at once, everyone's (the oldest melts — unlimited power ≠ unlimited objects)

static func ice_key(tier: int) -> int: return 4 if tier >= 4 else (2 if tier >= 2 else 1)

## the launch velocity of an ice projectile for a release with hand velocity hand_v (relative to the body). ZERO = no throw.
## Icicle: along the throw, speed from the throw (× ICICLE_GAIN, clamped). Ice ball / mega: fixed speed along the throw.
static func ice_velocity(hand_v: Vector3, tier: int) -> Vector3:
	if not hand_v.is_finite() or hand_v.length() < ICE_THROW_MIN: return Vector3.ZERO
	var k := ice_key(tier)
	if k == 1: return hand_v.normalized() * clampf(hand_v.length() * ICICLE_GAIN, ICICLE_MIN_MPS, ICICLE_MAX_MPS)
	return hand_v.normalized() * (ICEBALL_MPS if k == 2 else MEGA_ICE_MPS)

## the most a launch of this tier may be (the server bound, before slack)
static func ice_cap(tier: int) -> float:
	var k := ice_key(tier)
	return ICICLE_MAX_MPS if k == 1 else (ICEBALL_MPS if k == 2 else MEGA_ICE_MPS)

## the server's plausibility check, relative to the thrower's own (server-seen) velocity — fire5a's launch_ok shape
static func ice_launch_ok(vel: Vector3, player_v: Vector3, tier: int, slack: float) -> bool:
	if not vel.is_finite(): return false
	var pv := player_v.limit_length(40.0) if player_v.is_finite() else Vector3.ZERO
	return (vel - pv).length() <= ice_cap(tier) * slack + 1.5

## what a hit of this tier DOES to a player (status_fx): {freeze, then_pct, then_dur} or {pct, dur} — and the source key
## (the SAME source refreshes, never stacks — two icicles = one 25 % slow with a fresh 3 s).
static func ice_status(tier: int) -> Dictionary:
	match ice_key(tier):
		1: return {"src": "icicle", "pct": ICICLE_SLOW, "dur": ICICLE_SLOW_S, "freeze": 0.0}
		2: return {"src": "iceball", "pct": ICEBALL_SLOW, "dur": ICEBALL_SLOW_S, "freeze": 0.0}
	return {"src": "megaice", "pct": MEGA_THAW, "dur": MEGA_THAW_S, "freeze": MEGA_FREEZE_S}

## a player's knock from an ice hit (no explosion radius [spec]: only the one it hits). Tier 1 = 0 (an icicle lodges).
static func ice_knock(tier: int, vel: Vector3) -> Vector3:
	var k := ice_key(tier)
	if float(ICE_KNOCK_NS[k]) <= 0.0 or vel.length() < 0.01: return Vector3.ZERO
	var dv := vel.normalized() * float(ICE_KNOCK_NS[k]) / PLAYER_KG_KNOCK
	dv.y = maxf(dv.y, dv.length() * KNOCK_UP_MIN)
	return dv.limit_length(float(ICE_KNOCK_CAP[k]))

## a prop's impulse from an ice hit (real momentum, m × v)
static func ice_impulse(tier: int, vel: Vector3) -> Vector3:
	return vel * float(ICE_KG[ice_key(tier)]) if vel.is_finite() else Vector3.ZERO

## ---- the EXTINGUISH WINDOW (one per fire target; W6's water parcels/jets use the same one). win = Array of [t, u, src]
## add u at time now from src (a parcel/projectile id: the SAME src counts ONCE per target — plan §2.2). → true if added.
static func ext_add(win: Array, now: float, u: float, src: String) -> bool:
	if not is_finite(u) or u <= EPS or not is_finite(now): return false
	for e in win: if str(e[2]) == src: return false
	win.append([now, u, src])
	return true

## the water inside the window at time now (entries older than EXT_WINDOW_S drop out ONE BY ONE [spec]; pruned in place)
static func ext_sum(win: Array, now: float, window_s := EXT_WINDOW_S) -> float:
	var s := 0.0
	for i in range(win.size() - 1, -1, -1):
		if now - float(win[i][0]) > window_s: win.remove_at(i)
		else: s += float(win[i][1])
	return s

## is a fireball of this fire tier OUT at time now? (≥ its threshold within the window; a 0.99 u shortfall is not)
static func ext_out(win: Array, now: float, fire_tier: int) -> bool:
	return ext_sum(win, now) >= float(FIRE_OUT_U[ice_key(fire_tier)]) - EPS

## how much of a fireball's strength is LEFT (1 = untouched, 0 = out) — the WEAKENING the player sees (the ball shrinks)
static func ext_left(win: Array, now: float, fire_tier: int) -> float:
	return clampf(1.0 - ext_sum(win, now) / float(FIRE_OUT_U[ice_key(fire_tier)]), 0.0, 1.0)

## ---- (6C water W6) PUTTING FIRES OUT — Zeke 11-14: Q9 leftover water goes on · Q10 held fireballs + burning fists ·
## Q12 burning props need water by their SIZE + burning area (a regular cardboard box = 1 shot, NOT every prop)
const FIST_OUT_U := 1.0                ## [tune, Q10] a burning fist aura goes out with one normal shot
const PROP_U_PER_M2 := 0.8             ## [tune, Q12] u per m² of burning surface, for cardboard (≤ 0.45 m cardboard box = 1 shot)
const PROP_REF_DOUSE_L := 0.1          ## cardboard's fire.json douse_l: a family's factor = its douse_l ÷ this (wood 1.5, plastic 2)
const PROP_MIN_U := 0.25               ## [tune] the least any burning prop needs
const PROP_MAX_U := 40.0               ## [tune] the most (a huge prop is still put out by a co-op team)
const PROP_WINDOW_S := 4.0             ## [tune] a prop's window is longer than a fireball's: one 1.5 u/s jet can deliver 6 u in it
const STEAM_S := 2.5                   ## [tune, plan] a steam cloud's lifetime (visual only)

## the u a held fireball of this tier needs (Q10: what a thrown one of its tier needs)
static func held_out_u(tier: int) -> float: return float(FIRE_OUT_U[ice_key(tier)])

## the surface of a box (m²) — a burning prop's burning AREA at full growth
static func box_surface(size: Vector3) -> float:
	var s := size.abs()
	return 2.0 * (s.x * s.y + s.y * s.z + s.x * s.z)

## [Q12] the water (u) a burning prop needs within PROP_WINDOW_S: its family (douse_l ÷ cardboard's) × its burning surface
## (m²) × how grown the fire is (fire.gd _grow: 0.5 → 1 over 5 s, less as the fuel runs out) × PROP_U_PER_M2
static func prop_need_u(douse_l: float, surf_m2: float, grow: float) -> float:
	var u := (douse_l / PROP_REF_DOUSE_L) * maxf(surf_m2, 0.0) * clampf(grow, 0.0, 1.0) * PROP_U_PER_M2
	return clampf(u, PROP_MIN_U, PROP_MAX_U)

## [Q9] how much of `avail` u a fire target TAKES (the rest goes on): what it still needs to go out, at most what came
static func ext_take(win: Array, now: float, need_u: float, avail: float, window_s := EXT_WINDOW_S) -> float:
	if not is_finite(avail) or avail <= EPS: return 0.0
	return clampf(need_u - ext_sum(win, now, window_s), 0.0, avail)

## ---- the ICE HAND (rig, pure — unit/ice_unit drives it with numbers). Plan §W5 + §3.1:
##   double-tap-and-hold the trigger (arbiter dtap_hold) ⇒ FORMING from the 2nd PRESS (≈ DT_HOLD_S before dtap_hold shows) ·
##   ICE_CHARGE_S[1] (1.5 s, fire's) ⇒ READY (the fire ready haptic) · trigger let go: READY = release (a throw ⇒ an icicle,
##   no throw ⇒ it melts in the palm: [inf] ice has no palm-rest rule yet) · FORMING = fizzle (nothing half-formed flies) ·
##   tracking lost (rig palm_valid) ⇒ cancel [plan].
## MY TWO ICE HANDS within MERGE_DIST_M (0.254 m, fire's) = ONE ice ball, 3 s from the moment they met [spec]; pulled apart
## past ICE_PAIR_SUPPORT_M ⇒ the pair breaks (each hand keeps its own icicle charge). Both triggers let go within
## ICE_PAIR_GRACE_S of each other = the release; the throw = the average of the two hands' release velocities.
const ICE_DT_HOLD_S := 0.12            ## = input_arbiter DT_HOLD_S: dtap_hold turns on this long after the 2nd press
const ICE_MERGE_M := 0.254             ## = fire_power MERGE_DIST_M (5A, Zeke 11-13: ~10 in)
const ICE_PAIR_SUPPORT_M := 0.6        ## [tune] the two palms may drift this far apart while the ball charges (it grows)
const ICE_PAIR_GRACE_S := 0.3          ## fire's own-hands mega grace

static func ice_new() -> Dictionary: return {"state": "", "t0": 0.0}

## one hand, one tick → "" | "start" | "ready" | "release" | "fizzle" | "cancel"
## (icefix-1114, Zeke 11-14: ice works THE SAME AS FIRE) a READY icicle let go WITHOUT a throw RESTS in the open palm
## (ice_rest — fire's palm-rest, Zeke 11-12) instead of melting: the trigger again = "regrip" (READY, throw it on the next
## let-go) · the hand hanging at my side (lowered, fire's is_lowered) for FirePower.DISMISS_HOLD_S = "melt" · tracking lost
## = "cancel". → also "regrip" | "melt".
## (6C ice W7) grip = this hand's grip is held (and not grabbing). A READY icicle + the grip = the BLIZZARD stream
## ("ice-ready grip continuation" [spec]; Zeke Q2: output starts ONLY once READY — a grip while FORMING does nothing):
## → "bliz_on" (state BLIZZARD) · grip let go = the stream stops, the icicle is READY again → "bliz_off" · trigger let go
## while streaming = the ice is spent → "bliz_end" (no icicle flies: the stream WAS the ice) · tracking lost = "cancel".
static func ice_hand_step(st: Dictionary, now: float, dtap_hold: bool, trig_on: bool, tracked: bool, lowered := false, grip := false) -> String:
	var s := str(st.state)
	if s == "BLIZZARD":
		if not tracked: st.state = ""; return "cancel"
		if not trig_on: st.state = ""; return "bliz_end"
		if not grip: st.state = "READY"; return "bliz_off"
		return ""
	if s == "READY" and trig_on and tracked and Arb.blizzard_may_start(s, grip): st.state = "BLIZZARD"; return "bliz_on"
	if s == "":
		if dtap_hold and trig_on and tracked: st.state = "FORMING"; st.t0 = now - ICE_DT_HOLD_S; return "start"
		return ""
	if not tracked: st.state = ""; return "cancel"
	if s == "REST":
		if trig_on: st.state = "READY"; st.low_t = -1.0; return "regrip"
		if not lowered: st.low_t = -1.0; return ""
		if float(st.get("low_t", -1.0)) < 0.0: st.low_t = now; return ""
		if now - float(st.low_t) >= ICE_DISMISS_S - EPS: st.state = ""; return "melt"
		return ""
	if not trig_on:
		st.state = ""
		return "release" if s == "READY" else "fizzle"
	if s == "FORMING" and now - float(st.t0) >= float(ICE_CHARGE_S[1]) - EPS: st.state = "READY"; return "ready"
	return ""

static func ice_on(st: Dictionary) -> bool: return str(st.state) != ""

## a READY icicle let go with no throwing motion: it stays in the open palm (fire's REST)
static func ice_rest(st: Dictionary) -> void: st.state = "REST"; st.low_t = -1.0

## (icefix-1114) one of MY hands inside a SHARED ice cast, one tick (the server owns the throw). A hand that lets go is
## reported ONCE (release) and — fire's palm-rest rule — is STILL OFFERED every tick, held=false: the coordinator
## (coop_cast PALM_TTL_S 0.5 s) drops a palm nobody re-offers, so a hand that went quiet after a MISALIGNED throw turned
## the HELD ball into a fizzle half a second later (mp/icecoopmp C4). Holding the trigger again = regrip (held=true).
## → {release, regrip, held, rel_sent}: send coop_release if release; offer_palm(…, held) EVERY tick.
static func ice_coop_hand(trig_on: bool, rel_sent: bool) -> Dictionary:
	return {"release": not trig_on and not rel_sent, "regrip": trig_on and rel_sent, "held": trig_on, "rel_sent": not trig_on}

## my own two hands: {} or {t0, ready, rel: [null|{t, v}, null|{t, v}]}. → [pair, event] event "" | "merge" | "ready" |
## "break" | "launch" (with "vel") | "fizzle" | "melt" (released READY, no throw)
## (icefix-1114, Zeke 11-14: ice works THE SAME AS FIRE) a READY ball both hands let go of WITHOUT a throw RESTS between
## the palms (fire's own-hands mega, Zeke 11-12) → "rest" (pair.rest): a trigger again = "regrip" (that hand holds it; the
## next all-let-go with a throw launches it) · the palms pulled apart past ICE_PAIR_SUPPORT_M, or a hand hanging low
## (lowered) for ICE_DISMISS_S = "melt".
static func ice_pair_step(pair: Dictionary, hands: Array, now: float, p0: Vector3, p1: Vector3, trig: Array, vels: Array, lowered := [false, false]) -> Array:
	if pair.is_empty():
		if ice_on(hands[0]) and ice_on(hands[1]) and bool(trig[0]) and bool(trig[1]) and p0.distance_to(p1) <= ICE_MERGE_M \
				and str(hands[0].state) != "BLIZZARD" and str(hands[1].state) != "BLIZZARD":   # (W7) two streams together = a JOINED stream, never a new ball
			return [{"t0": now, "ready": false, "rel": [null, null], "rest": false, "low_t": -1.0}, "merge"]
		return [pair, ""]
	if bool(pair.get("rest", false)):
		if bool(trig[0]) or bool(trig[1]):
			pair.rest = false; pair.low_t = -1.0
			for i in 2: if bool(trig[i]): pair.rel[i] = null
			return [pair, "regrip"]
		if p0.distance_to(p1) > ICE_PAIR_SUPPORT_M: return [{}, "melt"]
		if not (bool(lowered[0]) or bool(lowered[1])): pair.low_t = -1.0; return [pair, ""]
		if float(pair.low_t) < 0.0: pair.low_t = now; return [pair, ""]
		if now - float(pair.low_t) >= ICE_DISMISS_S - EPS: return [{}, "melt"]
		return [pair, ""]
	for i in 2:
		if pair.rel[i] == null and not bool(trig[i]): pair.rel[i] = {"t": now, "v": vels[i]}
		elif pair.rel[i] != null and bool(trig[i]) and (pair.rel[1 - i] == null): pair.rel[i] = null   # a re-grip before the other let go
	if pair.rel[0] != null and pair.rel[1] != null:
		if not bool(pair.ready): return [{}, "fizzle"]
		var a: Dictionary = pair.rel[0]; var b: Dictionary = pair.rel[1]
		var v := Vector3.ZERO
		if absf(float(a.t) - float(b.t)) <= ICE_PAIR_GRACE_S: v = ice_velocity(((a.v as Vector3) + (b.v as Vector3)) * 0.5, 2)
		else: v = ice_velocity((a.v if float(a.t) > float(b.t) else b.v) as Vector3, 2)
		if v == Vector3.ZERO: pair.rest = true; pair.low_t = -1.0; return [pair, "rest"]   # no throw: it STAYS (fire's mega)
		return [{}, "launch", v]
	if pair.rel[0] == null and pair.rel[1] == null and p0.distance_to(p1) > ICE_PAIR_SUPPORT_M: return [{}, "break"]
	if not bool(pair.ready) and now - float(pair.t0) >= float(ICE_CHARGE_S[2]) - EPS:
		pair.ready = true; return [pair, "ready"]
	return [pair, ""]


# ================================================================ W7 — BLIZZARD STREAMS + ICE PILLARS + MELT/REBUILD
## Plan §W7 + Zeke's 11-14 answers (research/zeke_specs/water_ice_decisions_2026-11-14.txt):
##   Q1 co-op blizzard: the 2 s post-contact FREEZE is kept, THEN a thaw over 4 s · co-op pillar 6 m in 7 s
##   Q2 blizzard output starts ONLY once the icicle is READY; B+Y (the skating toggle) cancels a blizzard / its charge
##   Q13 a GROWING PILLAR LIFTS the player (Zeke confirmed) — it never stops on contact
##   Q14 blizzard + pillar ice are FREE (like jets): no pool water is spent. The melt puddle is NEW water (ledger "ice").
## THE STREAM KINDS: "one" = one hand · "joined" = my two BLIZZARD hands within ICE_MERGE_M (one stream from their middle)
## · "coop" = two players' JOINED streams whose mouths are within BLIZ_COOP_JOIN_M and aimed within COOP_ANG_DEG (4 hands).
## THE ACCUMULATOR (status_fx.bliz_tick — the ONE place a slow grows): rate = the SUM of the touching streams' rates, cap =
## the HIGHEST cap among them [spec "doubled build-up special rule"]; it still competes strongest-only with other slows.
const BLIZ_TABLE := {"one": [0.05, 0.25], "joined": [0.10, 0.50], "coop": [0.15, 1.0]}   ## [spec] [pp per s, cap] (1.0 = frozen)
const BLIZ_WEAR_S := 3.0               ## [spec] ordinary: once contact stops, the build-up wears off over 3 s (linear from where it was)
const BLIZ_COOP_HOLD_S := 2.0          ## [spec Q1, "preserve"] co-op: FROZEN for 2 s after the last contact …
const BLIZ_COOP_THAW := 0.5            ## [tune, = the mega's thaw start] … then a thaw slow from 50 % …
const BLIZ_COOP_THAW_S := 4.0          ## [spec Q1] … fading to 0 over 4 s
const BLIZ_REACH_M := 5.0              ## [tune] the stream's reach (walls cut it)
const BLIZ_WIDTH_M := {"one": 0.5, "joined": 0.8, "coop": 1.2}   ## [tune] the cone's radius at its far end
const BLIZ_PUSH_N := {"one": 40.0, "joined": 80.0, "coop": 160.0}  ## [tune] steady push on a loose prop — NEVER up (F.y ≤ 0 [spec])
const BLIZ_COOP_JOIN_M := 0.8          ## [tune] two joined streams' mouths this close + aimed together = ONE co-op stream
const BLIZ_SEND_S := 0.1               ## client → server stream rate (10 Hz, the jets')
const BLIZ_TTL_S := 0.5                ## server: a stream not refreshed this long is off (a lost client)
const BLIZ_Q_U := 1.0                  ## [tune] u/s of NEW ice a stream feeds into a pillar (what melts back as a puddle — Q14 free)
## PILLARS: [len_max m, time to full s, base radius m] [spec length/time; Q1 co-op 6 m / 7 s; radii tune]
## (7A, Zeke 21:05 11-15: "ICE PILLARS should be created FASTER") the rise times HALVED (one 4→2 s, joined 5→2.5 s, co-op 7→3.5 s);
## the lengths keep the spec. ⚠ the co-op 7 s was Zeke's Q1 answer (11-14) — his 11-15 headset word overrides it; flagged in the report.
const PILLAR := {"one": [3.0, 2.0, 0.35], "joined": [4.0, 2.5, 0.55], "coop": [6.0, 3.5, 0.9]}
const PILLAR_TOP_MIN_R := 0.3          ## [GUARD, the world-wide knife-edge rule] a pillar's flat TOP is never narrower than this
const PILLAR_SEGS := 4                 ## stacked cylinders, base → top (primitives only — plan §2.4)
const PILLAR_MIN_ELEV_DEG := 35.0      ## (6C, kept for reference: the old ramp floor — 7A grows pillars UPRIGHT, PILLAR_TILT_MAX_DEG)
const PILLAR_TILT_MAX_DEG := 8.0       ## (7A, Zeke 21:05/21:06: "rise VERTICAL (small hand-tilt influence at most)", "bamboo shoot coming at me")
const PILLAR_GROUND_NY := 0.5          ## a surface whose normal.y is under this (a wall) grows nothing [inf: "ground"]
const PILLAR_SNAP_M := 0.7             ## a stream landing this close to my pillar's base (or ON it) feeds THAT pillar (rebuild)
const PILLAR_SOLID_S := 10.0           ## [spec] solid this long after the last feed …
const PILLAR_MELT_S := 20.0            ## [spec] … then it sinks/shrinks back over this → a puddle of its water content
const PILLAR_MAX_PER := 6              ## [tune] per player (the oldest melts early)
const PILLAR_MAX_WORLD := 30           ## [tune] everyone's
const PILLAR_SEND_S := 0.1             ## server → everyone while a pillar's length changes (clients extrapolate between)

static func bliz_rate(kind: String) -> float: return float(BLIZ_TABLE.get(kind, BLIZ_TABLE.one)[0])
static func bliz_cap(kind: String) -> float: return float(BLIZ_TABLE.get(kind, BLIZ_TABLE.one)[1])

## the streams touching ONE target → [rate pp/s, cap]: rates SUM, the cap is the HIGHEST [spec]
static func bliz_combine(kinds: Array) -> Array:
	var r := 0.0; var c := 0.0
	for k in kinds: r += bliz_rate(str(k)); c = maxf(c, bliz_cap(str(k)))
	return [r, c]

## Q14: what a blizzard / pillar costs from the pool — nothing (like jets)
static func bliz_cost(_s: float) -> float: return 0.0

## my hands' streams this tick: [{at, dir, kind, hands}] — two BLIZZARD hands within ICE_MERGE_M = ONE joined stream
static func bliz_streams(states: Array, p0: Vector3, p1: Vector3, d0: Vector3, d1: Vector3) -> Array:
	var on := [str(states[0]) == "BLIZZARD", str(states[1]) == "BLIZZARD"]
	if on[0] and on[1] and p0.distance_to(p1) <= ICE_MERGE_M:
		var d := (d0 + d1); d = d.normalized() if d.length() > 0.01 else d0
		return [{"at": (p0 + p1) * 0.5, "dir": d, "kind": "joined", "hands": [0, 1]}]
	var out := []
	if on[0]: out.append({"at": p0, "dir": d0, "kind": "one", "hands": [0]})
	if on[1]: out.append({"at": p1, "dir": d1, "kind": "one", "hands": [1]})
	return out

## may two joined streams (two players) act as ONE co-op stream?
static func bliz_coop_ok(a_at: Vector3, a_dir: Vector3, b_at: Vector3, b_dir: Vector3) -> bool:
	if a_at.distance_to(b_at) > BLIZ_COOP_JOIN_M: return false
	return a_dir.normalized().dot(b_dir.normalized()) >= cos(deg_to_rad(COOP_ANG_DEG))

## the cone test: is p inside a stream from `at` along `dir` (reach + far radius by kind)? → the distance along it, −1 = no
static func bliz_in_cone(at: Vector3, dir: Vector3, kind: String, p: Vector3) -> float:
	var d := dir.normalized(); var rel := p - at
	var along := rel.dot(d)
	if along < 0.0 or along > BLIZ_REACH_M: return -1.0
	var r := 0.15 + (float(BLIZ_WIDTH_M.get(kind, 0.5)) - 0.15) * along / BLIZ_REACH_M
	return along if (rel - d * along).length() <= r else -1.0

## the push on a loose prop in the stream: along the stream, NEVER upward [spec: pushes, never lifts or hovers]
static func bliz_push(dir: Vector3, kind: String) -> Vector3:
	var f := dir.normalized() * float(BLIZ_PUSH_N.get(kind, 40.0))
	return Vector3(f.x, minf(f.y, 0.0), f.z)

static func pillar_len_max(kind: String) -> float: return float(PILLAR.get(kind, PILLAR.one)[0])
static func pillar_full_s(kind: String) -> float: return float(PILLAR.get(kind, PILLAR.one)[1])
static func pillar_base_r(kind: String) -> float: return float(PILLAR.get(kind, PILLAR.one)[2])
static func pillar_top_r(kind: String) -> float: return maxf(PILLAR_TOP_MIN_R, pillar_base_r(kind) * 0.6)
## growth speed (m/s) while fed: linear, len_max over the time to full [spec]
static func pillar_rate(kind: String) -> float: return pillar_len_max(kind) / pillar_full_s(kind)
## the length after `fed_s` seconds of feeding from 0 (capped at the max — "preserve the cast's maximum size")
static func pillar_len(kind: String, fed_s: float) -> float: return clampf(fed_s * pillar_rate(kind), 0.0, pillar_len_max(kind))
## segment i's radius (0 = the base): a linear taper base → top
static func pillar_seg_r(kind: String, i: int) -> float:
	var k := (float(i) + 0.5) / float(PILLAR_SEGS)
	return lerpf(pillar_base_r(kind), pillar_top_r(kind), k)

## the pillar axis out of a surface for a stream arriving along `dir`: back toward the caster, at least PILLAR_MIN_ELEV_DEG
## steep (straight down ⇒ vertical; a slanted aim ⇒ a leaning pillar / ramp). Vector3.ZERO = not ground (a wall / ceiling).
static func pillar_axis(dir: Vector3, normal: Vector3) -> Vector3:
	if normal.y < PILLAR_GROUND_NY: return Vector3.ZERO
	var a := -dir.normalized()
	var flat := Vector3(a.x, 0.0, a.z)
	if flat.length() < 1e-4: return Vector3.UP
	var aim_from_vertical := rad_to_deg(acos(clampf(a.y, -1.0, 1.0)))    # 0 = aimed straight down, 90 = grazing
	var tilt := deg_to_rad(clampf(aim_from_vertical / 90.0, 0.0, 1.0) * PILLAR_TILT_MAX_DEG)
	return (Vector3.UP * cos(tilt) + flat.normalized() * sin(tilt)).normalized()   # UPRIGHT, leaning ≤ 8° back toward the caster

## melt: solid PILLAR_SOLID_S after the last feed, then the length sinks LINEARLY to 0 over PILLAR_MELT_S from where it was.
## → the length at `since_feed` s after the last feed, given the length then.
static func pillar_melt_len(len_at_feed: float, since_feed: float, solid := PILLAR_SOLID_S, melt := PILLAR_MELT_S) -> float:
	if since_feed <= solid: return len_at_feed
	return len_at_feed * clampf(1.0 - (since_feed - solid) / melt, 0.0, 1.0)

## the water a pillar holds (what its melt puddle gets): BLIZ_Q_U per second it actually GREW (a full pillar takes no more)
static func pillar_water(kind: String, length: float) -> float: return length / pillar_rate(kind) * BLIZ_Q_U


# ================================================================ 7A §4 (w7a-water-1115, list: 7A) — Zeke's 6C VR test, 11-15
## THE POOL RIDES THE HEAD, PITCH INCLUDED (Zeke 20:56: "follows head yaw … but looking up/down it does not stay at the bottom
## of my view"): its centre sits POOL_VIEW_DOWN_DEG below the gaze, POOL_VIEW_NEAR_M (+ its radius) out — low in the view like a
## HUD item, under the punch line (the fist punches at shoulder height; the pool is below the gaze, so a straight punch passes
## OVER it unless you punch INTO it). Server + client use the SAME function (the server has the head transform too).
const POOL_VIEW_NEAR_M := 0.32         ## [tune] the pool's near edge this far out along the lowered gaze ray (arm's reach ~0.6 m)
const POOL_VIEW_DOWN_DEG := 38.0       ## [tune] … and that ray points this far BELOW where you look (bottom of the view)
const POOL_VIEW_SIDE_M := 0.0          ## [tune] centred (Zeke liked it in front; the off-axis option is here if the headset says so)
static func pool_centre_view(head: Vector3, look: Vector3, u: float) -> Vector3:
	var f := look.normalized() if look.length() > 1e-4 else Vector3.FORWARD
	var flat := Vector3(f.x, 0.0, f.z)
	var right := flat.cross(Vector3.UP).normalized() if flat.length() > 1e-3 else Vector3.RIGHT
	var d := f.rotated(right, -deg_to_rad(POOL_VIEW_DOWN_DEG))     # tip the gaze DOWN about the head's right axis
	return head + d * (POOL_VIEW_NEAR_M + pool_radius(u)) + right * POOL_VIEW_SIDE_M

## the LOOK lags + sloshes (Zeke 22:28: "morphs + lags like real water moving through the air … a FAST head turn makes it JIGGLE"):
## a spring-damped follower of the true centre (the gameplay centre stays pool_centre_view — only the drawn blob lags). ζ < 1 ⇒
## a small overshoot = the slosh. State {p, v}; returns the stretch along the lag (squash & stretch, volume kept).
const SLOSH_HZ := 3.2                  ## [tune] the blob's spring frequency
const SLOSH_ZETA := 0.45               ## [tune] under-damped: one visible overshoot after a fast turn, settled in ~0.6 s
const SLOSH_MAX_M := 0.25              ## the drawn blob never trails its true centre by more than this (a teleport snaps it)
const SLOSH_STRETCH_K := 1.6           ## stretch = 1 + this × |lag velocity| (m/s) · capped
const SLOSH_STRETCH_MAX := 1.8
static func slosh_new(p: Vector3) -> Dictionary: return {"p": p, "v": Vector3.ZERO}
static func slosh_step(st: Dictionary, target: Vector3, dt: float) -> Dictionary:
	if not (st.p as Vector3).is_finite() or (st.p as Vector3).distance_to(target) > SLOSH_MAX_M * 4.0:
		st.p = target; st.v = Vector3.ZERO; return st
	var w := TAU * SLOSH_HZ
	var a: Vector3 = (target - (st.p as Vector3)) * w * w - (st.v as Vector3) * 2.0 * SLOSH_ZETA * w
	var n := maxi(1, ceili(dt / 0.011))                            # sub-steps: stable at any frame rate
	for i in n:
		st.v = (st.v as Vector3) + a * (dt / n)
		st.p = (st.p as Vector3) + (st.v as Vector3) * (dt / n)
		a = (target - (st.p as Vector3)) * w * w - (st.v as Vector3) * 2.0 * SLOSH_ZETA * w
	var off: Vector3 = (st.p as Vector3) - target
	if off.length() > SLOSH_MAX_M: st.p = target + off.limit_length(SLOSH_MAX_M)
	return st
static func slosh_stretch(v: Vector3) -> float: return clampf(1.0 + SLOSH_STRETCH_K * v.length(), 1.0, SLOSH_STRETCH_MAX)

## DRAW FROM AFAR (Zeke 20:57: "gather water palm-down from AT LEAST 3 m away" — he had to stand in it): a source counts when
## it is within DRAW_RANGE_M of the hand AND either (a) along the aim / palm-out cone (the old rule), or (b) in the FLAT cone of
## the hand's horizontal aim — palm-down over a puddle 3-6 m ahead points the palm at the floor, which the old 35° cone missed.
const DRAW_FLAT_CONE_DEG := 40.0       ## [tune] the flat (yaw-only) cone around where the hand points
const DRAW_MIN_REACH_M := 3.0          ## [spec Zeke 20:57] the GUARD: a source this far away must be drawable
static func draw_aim_ok(to: Vector3, dirs: Array, cone_deg := DRAW_CONE_DEG, flat_deg := DRAW_FLAT_CONE_DEG) -> bool:
	if to.length() < 1e-3: return true
	var c := cos(deg_to_rad(cone_deg)); var cf := cos(deg_to_rad(flat_deg))
	var tn := to.normalized()
	var tf := Vector3(to.x, 0.0, to.z)
	for v in dirs:
		var dv := v as Vector3
		if dv.length() < 1e-4: continue
		if tn.dot(dv.normalized()) >= c: return true
		var df := Vector3(dv.x, 0.0, dv.z)
		if tf.length() > 0.3 and df.length() > 0.2 and tf.normalized().dot(df.normalized()) >= cf: return true
	return false

## TWO-HAND SUCK (Zeke 20:59: "BOTH palms down + both triggers at a water source = a big continuous SUCK … fills the pool ALL THE
## WAY TO FULL in one hold"): both hands in the draw pose for GEN_HOLD_S ⇒ SUCK — SUCK_U every SUCK_STEP_S until the pool is
## full, the source is dry, or either trigger lets go. Server pace: hand slot 2 at SUCK_STEP_S × GEN_SLACK.
const SUCK_U := 1.5                    ## [tune] u per suck step …
const SUCK_STEP_S := 0.3               ## [tune] … every this (a full 10 u pool in ~2 s of one hold). ≥ 0.25: net.gd RATES "cast" = 4/s
const SUCK_HAND := 2                   ## the ledger/pace slot of a two-hand suck (0/1 = the hands, like the dump's 2)
static func suck_step(st: Dictionary, now: float, both_draw: bool) -> bool:
	if not both_draw: st.erase("suck_t"); return false
	if not st.has("suck_t"): st.suck_t = now; return true          # the first step goes at once (the hold already took GEN_HOLD_S)
	if now - float(st.suck_t) >= SUCK_STEP_S - 1e-6: st.suck_t = now; return true
	return false

## THE HELD WATER BALL SITS ABOVE THE PALM (Zeke 20:53: "encompasses my whole hand") — fire's 5A rule (fire_power SPAWN_ABOVE_M):
## the centre is off the palm along the palm-out normal by its drawn radius + PALM_ABOVE_M.
const PALM_ABOVE_M := 0.03
static func palm_ball_at(palm: Vector3, palm_out: Vector3, u: float) -> Vector3:
	var n := palm_out.normalized() if palm_out.length() > 1e-4 else Vector3.UP
	return palm + n * (parcel_radius(u) * PARCEL_LOOK_K + PALM_ABOVE_M)

## THE WHOLE PUNCH (Zeke 20:58, renamed from "dump"): the entire pool thrown forward as ONE big ball — it flies like a shot
## (punch speed × SHOT_GAIN, arcing), never poured down. Its drawn radius = the pool's (it is the pool, flying).
static func whole_radius(u: float) -> float: return pool_radius(u)

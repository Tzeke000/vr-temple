extends RefCounted
## FIREBENDING (DEPLOY 8A part 1, fb8a-1118 — DK-D8-31 / 32 / 39 / 41 / 68). Spec: profiles/vr_temple/specs/firebending_2026-11-17.md
## (Zeke in VR 11-17; "start with firebending… go ahead" 11-18). PURE numbers + rules — no nodes. The world side lives in
## fire_casts.gd (server-authoritative like every fire cast); the rig side in power_web_vr.gd.
##
## §0 GESTURES = EARTH'S RECOGNISER, verbatim (pose_recognizer.gd + data/poses/earth.json — same tolerance, same order, same
##    mirroring ⇒ ambidextrous): one recogniser, a per-element effect + name. Only these earth sets mean anything to fire:
##      earth "ball" (Base → bow-draw)  ⇒ fire CATCH   (§2: an incoming fireball within CATCH_R is captured)
##      earth "straight"               ⇒ fire RETURN  (§2: the captured ball is sent back where you look)
##      earth "parry"                  ⇒ fire PARRY   (§3: an incoming fireball in range sputters out to smoke)
## §0 SAME-ELEMENT RULE (DK-D8-39): only your OWN element can be caught / parried / returned — can_counter().
## §8 ELEMENT DAMAGE RULE (DK-D8-32): no ELEMENTAL damage (burn) to that element's own benders, even an enemy's; kinetic
##    IMPACT + EXPLOSION always hurt — hit_parts(). DK-D8-68: touching a BURNING prop burns a non-firebender.
## Every number the spec leaves OPEN is a named const marked [tune].
const F := preload("res://scripts/fire_power.gd")
const BC := preload("res://scripts/bend_catch.gd")

# ---------------------------------------------------------------- §0 / §8 rules
const ELEMENT := "fire"
## the earth set → the fire move it means while FIRE is the active power ("" = nothing)
## (powers8d-1121, Zeke 20:22–27: "control left / control right — you're SUPPOSED to grab with them, but I can't") fire now has
## CONTROL too: earth's Hold-Left / Hold-Right take an incoming fireball into the top hand, exactly as water's holds do (one
## shared system, bend_catch.gd). Wire names fhold_l / fhold_r — water owns hold_l / hold_r (one name, one element).
const MOVE_OF_SET := {"ball": "catch", "straight": "return", "parry": "parry", "hold_left": "fhold_l", "hold_right": "fhold_r"}
const SET_OF_MOVE := {"catch": "ball", "return": "straight", "parry": "parry", "fhold_l": "hold_left", "fhold_r": "hold_right"}

## DK-D8-39: a bender can catch / parry / return a projectile only of their OWN element
static func can_counter(bender_power: String, element: String) -> bool:
	return bender_power != "" and bender_power == element

## DK-D8-32: what a hit of `element` does to a victim whose power is victim_power: impact + explosion always, burn only when
## the victim is NOT a bender of that element
static func hit_parts(victim_power: String, element: String) -> Dictionary:
	return {"impact": true, "explosion": true, "burn": victim_power != element}

## DK-D8-32 / 68: does fire (a burning prop, the burn DoT) hurt this player?
static func burn_hurts(victim_power: String) -> bool: return victim_power != ELEMENT

# ---------------------------------------------------------------- damage numbers (ZEKE 11-19, Discord — fb8a_dmg_1119)
## Zeke: "one IMPACT-EXPLOSION number per hit": a DIRECT hit does exactly HIT_HP (impact + explosion together, HP of 20).
const HIT_HP := {1: 3.0, 2: 6.0, 4: 10.0}          ## [Zeke] normal 3 · mega 6 · super mega 10
## a NEAR MISS (the burst reaches you, the ball didn't touch you): NEAR_K × HIT_HP, FLAT anywhere inside that type's own blast
## radius F.BLAST_R (measured from the body capsule's surface), 0 outside. ZEKE 11-20 00:3x: "no fade for now, the same anywhere
## inside the blast". A near miss is never worth a hit (NEAR_K < 1; NEAR_K itself is still the helper's 0.5 — Zeke didn't set it).
const NEAR_K := 0.5                                ## [tune]
## BURNING (non-firebenders only, DK-D8-32): ONE rate — never stacks — for a DURATION that every further hit ADDS to (no cap).
const BURN_HP_S := 0.3                             ## [Zeke ~0.25–0.33, tune] HP per second
const BURN_TICK_S := 1.0                           ## one burn step (damage + the burning SOUND tick) every second
const BURN_S := {1: 4.0, 2: 8.0, 4: 16.0}          ## [Zeke] seconds of burning ADDED per hit: normal 4 · mega 8 · super mega 16
const TOUCH_BURN_S := 4.0                          ## DK-D8-68 touching a burning prop: burning for at least this long (it is
                                                   ## re-checked 10×/s, so it REFRESHES to this — never adds; only hits add)
## the ONLY way burning stops: GET WET — any of the body probes (WET_TOP_M … WET_LOW_M under the head, every WET_STEP_M) under a
## water surface (pool / river / fountain / tub: group water_body via Water.surface_at), or any water cast reaching you
## (water_casts: a parcel hit, a splash on/near you, a jet). The temple pool is only 13 cm deep, so the probes reach 1.8 m down
## (feet of a tall player) — ankle-deep counts.
const WET_TOP_M := 0.6
const WET_LOW_M := 1.8
const WET_STEP_M := 0.2
const WET_CHECK_S := 0.1                           ## the server looks for open water this often per burning player
const SPLASH_WET_R := 0.6                          ## [tune] a parcel ending this close to your body capsule wets you (self-pour)
const BODY_R := 0.3                                ## a player's body capsule radius (head down to head − BODY_TALL)
const BODY_TALL := 1.5
const TOUCH_R := 0.06                              ## DK-D8-68: a burning prop within this of the body capsule / a hand = touching
const RETURN_DMG_K := 1.25                         ## [tune] §2 a RETURNED (bonus) ball: "a little more damage"

## a direct hit's damage (the one number)
static func hit_hp(k: int) -> float: return float(HIT_HP[F.tier_key(k)])

## the near-miss explosion at distance d from the body SURFACE of a tier-k burst: flat inside, 0 past the blast radius
static func explode_hp(k: int, d: float) -> float:
	var kk := F.tier_key(k)
	var r: float = float(F.BLAST_R[kk])
	return 0.0 if d >= r else float(HIT_HP[kk]) * NEAR_K          # flat inside the blast (Zeke 11-20: no fade)

## seconds of burning one hit ADDS: a direct hit the full tier duration; a near miss scaled like its damage (frac 0..1)
static func burn_add_s(k: int, frac := 1.0) -> float:
	return float(BURN_S[F.tier_key(k)]) * clampf(frac, 0.0, 1.0)

## burning bookkeeping (pure, so the unit can test it): a hit ADDS dur on top of what is left; the rate is untouched
static func burn_until(until_now: float, now: float, add_s: float) -> float:
	return maxf(until_now, now) + maxf(add_s, 0.0)

## the body points checked against open water (head → 1.8 m down)
static func wet_probes(head: Vector3) -> Array:
	var out := []
	var d := WET_TOP_M
	while d <= WET_LOW_M + 1e-4:
		out.append(head - Vector3(0, d, 0)); d += WET_STEP_M
	return out

## closest distance from p to the body capsule axis of a player whose head is at head
static func body_dist(p: Vector3, head: Vector3) -> float:
	var a := head; var b := head - Vector3(0, BODY_TALL, 0)
	var y := clampf(p.y, b.y, a.y)
	return p.distance_to(Vector3(head.x, y, head.z))

# ---------------------------------------------------------------- §1 DRAW FROM FIRE SOURCES
const DRAW_R := 3.0                                ## [spec] palm aimed at a fire within 3 m
const DRAW_CONE_NEAR_DEG := 40.0                   ## [tune] the aim cone point-blank ("a wider cone up close") …
const DRAW_CONE_FAR_DEG := 15.0                    ## [tune] … narrowing linearly to this at DRAW_R ("off by a little bit")
const DRAW_CHARGE_NEAR_S := 0.05                   ## [tune] point-blank ≈ instant …
const DRAW_CHARGE_FAR_S := 0.4                     ## [tune] … ramping (linear) to this at 3 m — normal spawn keeps 1.5 s
const DRAW_SERVER_SLACK := 0.75                    ## server: the throw point may be this much past DRAW_R from the source (the
                                                   ## ball is at the palm + its radius, and it moved since it formed)

static func draw_cone_deg(d: float) -> float:
	return lerpf(DRAW_CONE_NEAR_DEG, DRAW_CONE_FAR_DEG, clampf(d / DRAW_R, 0.0, 1.0))

static func draw_charge_s(d: float) -> float:
	return lerpf(DRAW_CHARGE_NEAR_S, DRAW_CHARGE_FAR_S, clampf(d / DRAW_R, 0.0, 1.0))

## the fire source my palm draws from: {at, d, charge_s} — {} = none (within DRAW_R AND inside the distance's cone)
static func draw_source(palm: Vector3, palm_dir: Vector3, points: Array) -> Dictionary:
	if not palm.is_finite() or palm_dir.length() < 0.5: return {}
	var dir := palm_dir.normalized()
	var best := {}
	for p in points:
		var at: Vector3 = p
		var v := at - palm; var d := v.length()
		if d > DRAW_R: continue
		if d > 0.05 and rad_to_deg(dir.angle_to(v / d)) > draw_cone_deg(d): continue
		if best.is_empty() or d < float(best.d): best = {"at": at, "d": d, "charge_s": draw_charge_s(d)}
	return best

## the charge-rate multiplier a drawing palm gets over the normal spawn (1 = no source)
static func draw_rate(palm: Vector3, palm_dir: Vector3, points: Array, normal_charge_s: float) -> float:
	var s := draw_source(palm, palm_dir, points)
	return 1.0 if s.is_empty() else maxf(normal_charge_s / maxf(float(s.charge_s), 0.001), 1.0)

## server: is there a fire close enough to `at` that a fast (drawn) charge was possible?
static func near_source(at: Vector3, points: Array) -> bool:
	for p in points: if (p as Vector3).distance_to(at) <= DRAW_R + DRAW_SERVER_SLACK: return true
	return false

# ---------------------------------------------------------------- §2 CATCH + RETURN
const CATCH_R := 1.75                              ## [tune in VR] spec ~1.5–2 m: the ball vs my head when the bow-draw completes
## (firegest-1121) THE ARMED CATCH. MEASURED (harness unit/fire_catch_unit H1, a real incoming ball, 8B): "in range AT completion"
## left only the slot between CATCH_R and the body hit (≈ 0.36 m) — 0.12–0.17 s at 8–12 m/s, and a draw completed a hair early was
## refused AND spent (the pose must be left before it can fire again). A human completes the draw while watching it come, so:
## completing the bow-draw while an incoming catchable ball will reach CATCH_R of my head within CATCH_ARM_S ARMS the catch, and
## the server catches it the tick it crosses CATCH_R (before it can hit). Still a skill: too early (ETA > CATCH_ARM_S) = refused;
## a ball that won't pass within CATCH_R = never. Window now ≈ CATCH_ARM_S + the old slot (0.47–0.52 s). [tune in VR] DECISION.
const CATCH_ARM_S := 0.35
const CATCH_TIERS := [1]                           ## DECISION: only normal (and returned) balls can be caught — not megas
const HOVER_SIDE_M := 0.3                          ## the caught ball hovers on the DRAWING hand's side …
const HOVER_FWD_M := 0.4                           ## … in front of that fist …
const HOVER_DOWN_M := 0.35                         ## … about chest height
const HOLD_MAX_S := 6.0                            ## [tune] DECISION: a caught ball not returned within this sputters out
const RETURN_BONUS_S := BC.BOOST_WINDOW_S          ## (Zeke 11-21 22:5x: 3 s) Base → catch → return inside this = the BONUS ball
const RETURN_SPEED := 16.0                         ## [tune] m/s, where you LOOK (between the throw's 8 and 24 m/s)
const RETURN_R_K := 1.3                            ## [tune] "a little bigger" (normal r 0.06 ⇒ 0.078; a mega is 0.25)
const RETURN_COLOR := Color(0.62, 0.03, 0.02)      ## "deeper red"

## seconds until a ball at pos moving at vel is within CATCH_R of head: 0 = already in, INF = never (moving away / passes wide).
## Straight-line (fireballs fly straight: fire_power GRAVITY_SCALE 0).
static func catch_eta(pos: Vector3, vel: Vector3, head: Vector3) -> float:
	var rel := pos - head
	if rel.length() <= CATCH_R: return 0.0
	var vv := vel.length_squared()
	if vv < 1e-6 or not vel.is_finite(): return INF
	var bq := rel.dot(vel)
	if bq >= 0.0: return INF                                         # moving away
	var disc := bq * bq - vv * (rel.length_squared() - CATCH_R * CATCH_R)
	if disc < 0.0: return INF                                        # passes wide
	return (-bq - sqrt(disc)) / vv

## which hand drew the bow: the one further BACK (smaller forward reach in the head's yaw frame) — 0 left, 1 right
static func drawing_hand(head: Transform3D, left: Vector3, right: Vector3) -> int:
	var f := -head.basis.z; f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	return 0 if (left - head.origin).dot(f) < (right - head.origin).dot(f) else 1

## where a caught ball hovers: the drawing hand's side, in front, chest height (yaw frame of the head)
static func hover_point(head: Transform3D, side: int) -> Vector3:
	var f := -head.basis.z; f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	var r := f.cross(Vector3.UP).normalized()          # my right
	return head.origin + f * HOVER_FWD_M + r * (HOVER_SIDE_M if side == 1 else -HOVER_SIDE_M) + Vector3.DOWN * HOVER_DOWN_M

static func bonus(base_t: float, done_t: float) -> bool: return BC.boosted(base_t, done_t)

# ---------------------------------------------------------------- §3 PARRY
const PARRY_R := {1: 2.0, 2: 1.5, 4: 1.5}          ## [spec] normal 2 m · MEGA 1.5 m · SUPER MEGA 1.5 m (Zeke 11-19: was 1 m — a
                                                   ## chest-high super mega met your body 1.03 m from your head, so nobody could
                                                   ## parry it). Chest-high windows now: normal 1.42 m ≈ 119 ms at 12 m/s · mega
                                                   ## 0.79 m ≈ 158 ms · super mega 0.47 m ≈ 104 ms (fire_bend_unit P1b guards ≥ 0.2 m)
const PARRY_R_RETURNED := 2.0                      ## [tune] OPEN in the spec: the returned (deep-red) ball = the normal's range

static func parry_r(tier: int, returned: bool) -> float:
	return PARRY_R_RETURNED if returned else float(PARRY_R[F.tier_key(tier)])

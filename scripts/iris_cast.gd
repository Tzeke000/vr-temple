extends RefCounted
## MY ELEMENT CASTS + SPARRING (fb8a_iriscast_1119, DEPLOY 8A — Zeke, Discord 11-19: "for deployment eight, I would like you
## to have the ability to shoot fireballs, water balls and the Earth boulders (the circular ones) that way I can practice
## parrying and other stuff when there's nobody else"). 8A = FIRE; water balls + round boulders = 8B (see ELEMENTS below).
## Runs INSIDE my body (rig_iris.gd), every physics tick.
##
## THE HUMAN PATH, NOT AN IRIS PATH: a fireball of mine is FireCasts.throw_ball(hand, at, vel, tier) — the very call a VR
## player's rig makes when a READY ball leaves their palm (power_web_vr.gd) ⇒ the same _throw_up RPC, the same server checks
## (FireCasts.throw_refusal → Powers.cast_refusal: I must HAVE fire, the palm within reach of my streamed head, a legal tier,
## the per-hand charge-rate floor; launch_ok: the speed cap relative to my own velocity), the same server-made ball. So
## parry / catch / return / damage / burn / douse all work exactly as against a person. (spar2 1119) While I charge, the forming
## ball is shown to everyone through the SAME charge state a player's rig sends (FireCasts.set_charge — the one new RPC pair).
## What the bot does that a VR rig's hands do: it CHARGES for the tier's real charge time (data/powers/fire.json: normal
## 1.5 s per hand, mega 3 s with both hands together) with the hand(s) raised toward the target — the telegraph Zeke parries
## off — then releases at a human throw speed (normal 8–24 m/s, the rig's own clamp; mega/super mega their fixed slow speeds).
##
## Control (rig_iris _handle): {"cmd":"cast","element":"fire","size":"normal|mega|super_mega","target":"Zeke"|"at":[x,y,z]|
## "dir":[x,y,z],"speed"?,"lead"?} · {"cmd":"spar","op":"start","target","element","size","every_s","lead"?,"stop_hp_frac"?}
## · {"cmd":"spar","op":"stop"} · {"cmd":"spar"} = status.
const FP := preload("res://scripts/fire_power.gd")
const FB := preload("res://scripts/fire_bend.gd")
const Registry := preload("res://scripts/power_registry.gd")
const EarthPower := preload("res://scripts/earth_power.gd")   ## (rocklook-1122) aim_head / pick_look — THE ROCK RULE

## element → what my body needs to cast it. 8B adds "water" (water_casts: a parcel / water ball) + "earth" (earth_casts: the
## ROUND boulder) here with their own launch functions; everything else (charge, aim, lead, sparring) is element-blind.
const ELEMENTS := {"fire": true, "water": true, "earth": true, "ice": true}
## (irisspar9-1123, DK-9-T, Zeke 11-23 10:5x "you should be able to use every power") the POWER each element of mine needs —
## ICE is the water power's (ice_casts: Powers.cast_refusal(…, "water", …)), exactly as a person's icicles are.
const POWER_OF := {"fire": "fire", "water": "water", "ice": "water", "earth": "earth"}
const SPAR_ALL := ["fire", "water", "ice", "earth"]   ## element "all": a spar ROUND of each in turn (picked the human way)
const ALL_ROUND_THROWS := 6            ## [tune] throws per element in an "all" spar before I switch power
const PICK_WAIT_S := 3.0               ## a power pick that hasn't come back from the server in this long = refused (skip it)
## ICE (the water power's icicle / ice ball — ice_casts.throw_ice, the call power_web_vr makes on a real throw)
const ICE_SPEED := [16.0, 30.0]        ## [tune] m/s an icicle of mine leaves at: inside the human 16–36 (WaterPower ICICLE_MIN/MAX)
## WATER SPAR FLOW (Zeke 22:39:58 + 22:40:08): one hand REFILLS the pool the whole time (palm-up make, server-paced) while the
## other PUNCHES — a full 10-unit pool first, then BURSTS ("bam bam bam") of WATER_BURST shots, each ≥ the per-hand shot pace
const WATER_BURST := 3                 ## [tune] shots per burst
const WATER_BURST_GAP_S := 0.25        ## [tune] between the shots of a burst (the server's pace is 1/SHOT_RATE × 0.8 = 0.13 s per hand)
const WATER_REFILL_HAND := 0           ## my LEFT hand makes water; my RIGHT punches
const WATER_PUNCH_HAND := 1
const WATER_BURST_EVERY_S := 2.0       ## [tune] auto rhythm: a burst every this (refill 1 u / 0.6 s ≈ 1.67 u/s ≥ 3 u / 2 s)
## EARTH COMBOS (Zeke 22:42:54 "spawn a PILLAR and punch it at him; spawn a pillar + FLICK it; throw a WALL at him") — each a
## chain of the SAME earth casts a person strikes (structure = base → its pose; flick; straight), every one re-checked by the
## server's recogniser. step = [move, the pose I show BEFORE it goes (s)].
const EARTH_COMBOS := {
	"ball": [["ball", 0.0], ["straight", 0.5]],
	"pillar": [["pillar", 0.0], ["straight", 0.6]],
	"pillar_flick": [["pillar", 0.0], ["flick", 0.6], ["straight", 0.7]],
	"wall": [["wall", 0.0], ["straight", 0.75]],
}
const EARTH_COMBO_KIND := {"ball": "ball", "pillar": "pillar", "pillar_flick": "pillar", "wall": "wall"}
const EARTH_SPAR_MOVES := ["ball", "pillar", "pillar_flick", "wall"]
const EARTH_AUTO_EVERY_S := 2.5        ## [tune] auto rhythm for earth (a combo takes ~0.8–2 s of casts + cooldowns)
## STEP BACK IN (Zeke 22:43:54 / 22:44:16: earth recoil sliding the caster is REAL earth physics — a player slides too; my body
## must walk back between throws): a spar with follow OFF holds its START spot — knocked/recoiled more than HOLD_SPOT_M off it,
## I walk back (never during an earth combo: the rock I'm acting on must stay in front of me).
const HOLD_SPOT_M := 1.0
## (8B int8b-1120, earth item 9) MY ROUND EARTH BOULDER — the human EARTH path: EarthCasts.cast("ball", [base, bow-draw]) then
## EarthCasts.cast("straight", [straight]) — the SAME _cast_up a VR earthbender's rig sends (earth_casts.local_tick → cast), so
## the server re-checks it the same way (EARTH's recogniser on my snapshots with my calibration, cooldowns, hands in reach, head
## over its floor, grounded_only, the server's own head for me) and spawns + sends the SAME boulder a person's Straight sends.
## My snapshots are the pose table's own targets (pose_recognizer.target_world) at my real feet, facing the target: my yaw IS
## the Straight's direction (earth_power.yaw_fwd). One size: a boulder has no mega (refused). Players parry / hold / straight it back
## exactly like a person's.
const EARTH_TELL_S := 0.8               ## [tune] my base stance shows this long before the bow-draw (the telegraph)
const EARTH_SETTLE_S := 0.5             ## [tune] the boulder rises (a structure) before my Straight sends it
const EARTH_CALIB := Vector2(1.62, 1.42)   ## my calibration (head height, arm span) — the same numbers the server re-checks with
const EARTH_BASE_DT := -0.4             ## the base snapshot's time before the bow-draw (inside the set's 1 s window)
## (8B fb8b-water-1120) MY WATER BALL — the human water path: water_casts.gen (palm-up make, server-paced) fills my pool while I
## "charge", then a PUNCH SHOT (water_casts.shoot — the same _shot_up a VR rig sends, the same shot_refusal: my fist in my own
## pool, the punch-speed bound) or, size=mega, the WHOLE PUNCH / hole punch of my whole pool (water_casts.dump). Parcels ARC
## (Q6), so the aim lifts by ½gt² over the flight. No super mega for water (refused).
const WP := preload("res://scripts/water_power.gd")
const WATER_NEED_U := {1: 1.0, 2: 10.0}   ## [tune] a water ball = one shot (1 u); a mega = a hole punch of a FULL pool
const WATER_TELL_S := {1: 0.8, 2: 2.5}    ## [tune] the least time my hand shows the cast before it goes (the telegraph)
const WATER_SPEED := [WP.SHOT_MIN_MPS, 24.0]   ## m/s a water ball of mine may leave at (a human punch × SHOT_GAIN)
const SIZES := {"normal": 1, "mega": 2, "super_mega": 4, "super": 4, "1": 1, "2": 2, "4": 4}
const SPEED_DEFAULT := 12.0            ## [tune] m/s a normal ball of mine leaves at (the rig clamps a human's to 8–24)
const CHEST_DOWN_M := 0.45             ## the chest = the head − this (fire_casts._burst_players uses the same)
const RELEASE_FWD_M := 0.3             ## the ball forms this far off my palm toward the target (steam test path did the same)
## Zeke 11-19 asked for normal / mega / super mega. A HUMAN super mega takes FOUR hands (two players, fire_coop.gd); I have four
## arms. The server's _throw_up accepts a solo tier-4 throw (charge floor 5.5 s × 0.8) — so this is a DESIGN call, not a
## validation gap I'm adding: ON = I may throw one alone (5.5 s charge). ASK ZEKE.
const IRIS_SOLO_SUPER := true          ## [tune / ask Zeke]
## SPARRING
const SPAR_MIN_EVERY_S := 0.75         ## the hard rate floor: never faster than a HUMAN's two-hand rhythm — one hand throws while the
                                       ## other is half-way through its 1.5 s charge (Zeke 11-23 22:40:39 "alternate hands … continuous").
                                       ## Was 1.0 (fb8a brief); the server's own per-hand floor (charge × 0.8) still binds each hand.
const SPAR_HP_FLOOR := 0.25            ## [tune — ask Zeke] sparring STOPS when the target's HP ≤ this share of max (practice,
                                       ## not a kill). A spar may ask for a HIGHER floor (tests), never a lower one.

## SMARTER AIM (fb8a_spar2_1119, Zeke 11-19: "vary the angle and speed, be able to track players you can see and FOLLOW them
## in game and judge where they're going to go and fire like that"):
##  · SIGHT: I only aim at someone my body can SEE — a world ray from my eye to their head or chest (walls block; players'
##    capsules don't — Layers.world_ray). A charge held at someone I lost sight of WAITS (hand up) and drops after SIGHT_HOLD_S.
##  · TRACK + PREDICT: their head positions over the last TRACK_WIN_S → a least-squares velocity, smoothed (TRACK_EMA); the
##    shot LEADS by the time of flight — the exact intercept of a straight ball and a constant-velocity target (a quadratic;
##    fireballs fly straight, F.GRAVITY_SCALE 0 — if that ever changes the aim lifts by the drop over the flight).
##  · VARY: each throw picks (seeded per spar ⇒ a test repeats) a speed inside the human 8–24 (VARY_SPEED), a release style
##    (overhand / side-arm / underhand / straight from the shoulder — the ball comes in at a different angle), an aim point
##    (high chest / chest / belly) and a small spread (SPREAD_DEG). Megas keep their fixed speeds; their angle still varies.
##  · FOLLOW (spar): my body keeps SPAR_DIST_M from them with a clear line, through my normal glide at WALKING / JOGGING
##    speeds (FOLLOW_WALK_MPS / FOLLOW_JOG_MPS — no thrusters, no teleports); it stops when they leave (the spar stops).
## Every throw is still FireCasts.throw_ball — the SAME server path a person's throw takes.
const TRACK_WIN_S := 0.5               ## [tune] the velocity fit window
const TRACK_EMA := 0.35                ## [tune] smoothing of each new velocity fit
const TRACK_MIN_S := 0.12              ## a fit needs at least this much history (else: the server's player_vel)
const SPREAD_DEG := 1.5                ## [tune] the largest random spread of a varied throw (uniform in a cone)
const VARY_SPEED := [9.0, 18.0]        ## [tune] m/s a varied normal ball leaves at (inside the human 8–24)
const STYLES := ["straight", "over", "side", "under"]
const STYLE_OFF := {"straight": Vector3.ZERO, "over": Vector3(0, 0.32, 0), "side": Vector3(0.28, -0.08, 0), "under": Vector3(0, -0.38, 0)}
const AIM_DROPS := [0.3, 0.45, 0.45, 0.7]   ## [tune] metres below their head: high chest · chest (twice as likely) · belly
const SIGHT_HOLD_S := 3.0              ## a charge held at someone out of sight drops after this
const SPAR_DIST_M := 6.0               ## [tune] the sparring distance my body keeps
const SPAR_DIST_OK_M := 1.0            ## inside ± this of it (and in sight) I stay put
const FOLLOW_WALK_MPS := 1.4           ## a human walk …
const FOLLOW_JOG_MPS := 3.0            ## … and a jog when I'm ≥ 3 m off my spot (no thrusters, no teleport)
const FOLLOW_EVERY_S := 0.25

var tracks := {}                       ## id -> {pts: [[t, Vector3]], v: Vector3, n}
var rng := RandomNumberGenerator.new()
var space_override = null              ## tests: a PhysicsDirectSpaceState3D when the rig has no world
var rig                                ## rig_iris.gd (my body)
var charging := [{}, {}]               ## per hand: {} or {t0, ready_t, tier, aim: Dictionary, mega: bool}
var spar := {}                         ## {} or {target, element, tier, every_s, lead, floor, next_t, k, start_t, thrown, why}
var last_spar := {}                    ## the last spar's end (status after a stop)
var log: Array = []                    ## tests: {ev, …} charge / thrown / refused / spar_stop
var stats := {"thrown": 0, "charged": 0, "spar_throws": 0, "errors": 0}

func _init(r) -> void: rig = r

func _clog(e: Dictionary) -> void:
	e["t"] = snappedf(_now(), 0.001)
	log.append(e)
	if log.size() > 64: log.pop_front()

func _now() -> float: return Time.get_ticks_msec() / 1000.0

# ---------------------------------------------------------------- who + where
## a person in the world by display name (case-blind) → peer id, or -1
func person_id(name: String) -> int:
	var want := name.strip_edges().to_lower()
	if want == "": return -1
	for id in Net._remotes:
		var ra = Net._remotes[id]
		if ra != null and Net.same_name(ra.display_name, want): return int(id)   # (gate 11-20, N2) one name rule
	return -1

## where I aim at a person: a point `drop` below their newest head pose (the chest by default) — + lead: where it'll be when
## the ball arrives (their TRACKED velocity; the server's player_vel until I have TRACK_MIN_S of history)
func aim_point(id: int, from: Vector3, speed: float, lead: bool, drop := CHEST_DOWN_M) -> Vector3:
	var head: Vector3 = Net._remote_head(id)
	if not head.is_finite(): return Vector3.INF
	var chest := head - Vector3(0, drop, 0)
	if not lead: return chest
	return intercept(chest, target_vel(id), from, speed, 9.8 * float(FP.GRAVITY_SCALE)).aim

## their velocity as I track it (smoothed least squares over TRACK_WIN_S); the server's estimate before I have enough
func target_vel(id: int, now := -1.0) -> Vector3:
	var tr: Dictionary = tracks.get(id, {})
	if int(tr.get("n", 0)) > 0 and (_now() if now < 0.0 else now) - float((tr.pts as Array).back()[0]) <= TRACK_WIN_S: return tr.v
	return Net.powers.fire.player_vel(id) if Net.powers and Net.powers.fire else Vector3.ZERO

## sample a person's head into their track (called every tick for whoever I aim at / spar with)
func track(id: int, now: float) -> void:
	track_at(id, now, Net._remote_head(id))

func track_at(id: int, now: float, head: Vector3) -> void:
	if not head.is_finite(): tracks.erase(id); return
	var tr: Dictionary = tracks.get_or_add(id, {"pts": [], "v": Vector3.ZERO, "n": 0})
	var pts: Array = tr.pts
	if not pts.is_empty() and now - float(pts.back()[0]) > TRACK_WIN_S:   # a stale track (not watched lately) starts over
		pts.clear(); tr.n = 0; tr.v = Vector3.ZERO
	# a STANDING-still sample counts too (11-19 mp run: sampling only on change kept a stopped target's old 1.3 m/s forever)
	if not pts.is_empty() and now - float(pts.back()[0]) < 0.02: return
	pts.append([now, head])
	while pts.size() > 2 and now - float(pts[0][0]) > TRACK_WIN_S: pts.pop_front()
	if now - float(pts[0][0]) < TRACK_MIN_S: return
	var raw := fit_velocity(pts)
	tr.v = raw if int(tr.n) == 0 else (tr.v as Vector3).lerp(raw, TRACK_EMA)
	tr.n = int(tr.n) + 1

## the least-squares velocity of [[t, pos], …] (each axis a line in t)
static func fit_velocity(pts: Array) -> Vector3:
	var n := pts.size()
	if n < 2: return Vector3.ZERO
	var mt := 0.0; var mp := Vector3.ZERO
	for e in pts: mt += float(e[0]); mp += e[1]
	mt /= n; mp /= n
	var stt := 0.0; var stp := Vector3.ZERO
	for e in pts:
		var dt := float(e[0]) - mt
		stt += dt * dt; stp += ((e[1] as Vector3) - mp) * dt
	return stp / stt if stt > 1e-9 else Vector3.ZERO

## where to aim a straight ball at `speed` from `from` so it meets a target at `at` moving at constant `v`: the exact
## intercept (|at + v·t − from| = speed·t, the smallest t > 0); no solution (they outrun the ball) ⇒ straight at them.
## g = the ball's downward acceleration (0 now): the aim lifts by ½·g·t² so it drops onto them. → {aim, t}
static func intercept(at: Vector3, v: Vector3, from: Vector3, speed: float, g := 0.0) -> Dictionary:
	if not v.is_finite(): v = Vector3.ZERO
	var d := at - from
	var a := v.dot(v) - speed * speed
	var b := 2.0 * d.dot(v)
	var c := d.dot(d)
	var t := -1.0
	if absf(a) < 1e-6: t = -c / b if absf(b) > 1e-9 else -1.0
	else:
		var disc := b * b - 4.0 * a * c
		if disc >= 0.0:
			var sq := sqrt(disc)
			var t1 := (-b - sq) / (2.0 * a); var t2 := (-b + sq) / (2.0 * a)
			t = minf(t1, t2) if minf(t1, t2) > 0.0 else maxf(t1, t2)
	if t <= 0.0 or not is_finite(t):                     # they outrun the ball: aim where they are (a lead can't catch them)
		return {"aim": at, "t": from.distance_to(at) / maxf(speed, 0.5)}
	return {"aim": at + v * t + Vector3.UP * 0.5 * g * t * t, "t": t}

func _space():
	if space_override != null: return space_override
	return rig.get_world_3d().direct_space_state if rig.has_method("get_world_3d") and rig.get_world_3d() else null

## can my body SEE them: a clear world line from my eye to their head or chest (walls block, players don't)
func sees(id: int) -> bool:
	var head: Vector3 = Net._remote_head(id)
	if not head.is_finite(): return false
	return sees_point(head) or sees_point(head - Vector3(0, CHEST_DOWN_M, 0))

func sees_point(p: Vector3) -> bool:
	var sp = _space()
	if sp == null: return true
	var ex: Array[RID] = []
	var own = rig.get("_self_rids")
	if own is Array: for r in own: ex.append(r)
	return Layers.world_ray(sp, rig._pos, p, Layers.WORLD, ex).is_empty()

## where to aim so a straight ball at `speed` from `from` meets a target at `at` moving at `v` (fixed-point on the flight time)
static func lead_point(at: Vector3, v: Vector3, from: Vector3, speed: float) -> Vector3:
	if not v.is_finite(): return at
	var p := at
	for _i in 4:
		var tof := from.distance_to(p) / maxf(speed, 0.5)
		p = at + v * tof
	return p

## the spar period actually used: ≥ SPAR_MIN_EVERY_S, and never faster than a human's hands could charge (tier 1 alternates
## two hands ⇒ half the charge; a mega / super mega uses both hands ⇒ the whole charge)
static func spar_every(tier: int, want: float, element := "fire") -> float:
	var cs := charge_s_of(element, tier) if element != "earth" else 0.0
	if element == "water" and tier == 1: cs = 0.0           # water bursts: the pool + the per-hand shot pace are the limits
	return maxf(want if is_finite(want) else 0.0, maxf(SPAR_MIN_EVERY_S, cs / 2.0 if tier == 1 else cs))

## (irisspar9) the rhythm a spar uses when no every_s is asked: the HUMAN rhythm of that element (fire / ice normal = the
## two-hand alternation, bursts for water, a combo every EARTH_AUTO_EVERY_S) — never faster than spar_every's floor
static func auto_every(element: String, tier: int) -> float:
	if element == "water": return spar_every(tier, WATER_BURST_EVERY_S if tier == 1 else 0.0, element)
	if element == "earth": return spar_every(tier, EARTH_AUTO_EVERY_S, element)
	return spar_every(tier, 0.0, element)

func tier_of(size) -> int:
	return int(SIZES.get(str(size).to_lower(), 0))

## the speed a ball of this tier leaves my hand at (a human's numbers: the rig's clamp / the megas' fixed speeds)
static func speed_of(tier: int, want: float) -> float:
	if tier >= 2: return float(FP.BALL_SPEED[4 if tier >= 4 else 2])
	return clampf(want if want > 0.0 else SPEED_DEFAULT, FP.THROW_MIN_SPEED, FP.THROW_MAX_SPEED)

## the tier's charge time (the power's data — the same numbers a VR player's charge runs on)
static func charge_s(tier: int) -> float: return float(Registry.charge_s("fire", tier))
static func charge_s_of(element: String, tier: int) -> float:
	if element == "earth": return EARTH_TELL_S
	if element == "ice": return float(WP.ICE_CHARGE_S.get(2 if tier >= 2 else 1))
	return float(WATER_TELL_S.get(2 if tier >= 2 else 1)) if element == "water" else charge_s(tier)
## (irisspar9) an icicle's launch speed: inside what a human throw makes (ice_velocity: hand × 3, clamped 16–36); the ice ball
## and the co-op mega fly their fixed speeds (WaterPower.ice_cap)
static func ice_speed(want: float, tier := 1) -> float:
	if tier >= 2: return WP.ICEBALL_MPS
	return clampf(want if want > 0.0 else 22.0, WP.ICICLE_MIN_MPS, float(ICE_SPEED[1]))
static func _speed_for(element: String, tier: int, want: float) -> float:
	if element == "water": return water_speed(want)
	if element == "ice": return ice_speed(want, tier)
	return speed_of(tier, want)
static func water_speed(want: float) -> float:
	return clampf(want if want > 0.0 else SPEED_DEFAULT, float(WATER_SPEED[0]), float(WATER_SPEED[1]))

## why I can't cast this right now ("" = I can). The SERVER re-checks all of it (and more) — this is for clear errors.
func refusal(element: String, tier: int) -> String:
	if not ELEMENTS.has(element): return "I can't cast %s (fire, water, earth)" % element
	if tier == 0: return "size must be normal | mega | super_mega"
	if element == "ice" and tier >= 4: return "an ice ball is normal (an icicle, one hand) or mega (an ice ball, both hands) — the 4-hand mega is a co-op cast"
	if element == "water" and tier >= 4: return "a water ball is normal (one punch shot) or mega (a hole punch of my whole pool) — no super mega"
	if tier >= 4 and not IRIS_SOLO_SUPER: return "a super mega takes four hands (a co-op cast) — I can't throw one alone"
	if element == "earth" and tier >= 2: return "a boulder is one size (normal) — no mega boulder"
	if element == "water" and (Net.powers == null or Net.powers.get("water") == null): return "no water module"
	if element == "earth" and (Net.powers == null or Net.powers.get("earth") == null): return "no earth module"
	if element == "ice" and (Net.powers == null or Net.powers.get("ice") == null): return "no ice module"
	if element == "fire" and (Net.powers == null or Net.powers.fire == null): return "no fire module"
	if Net.powers.mine() != str(POWER_OF[element]): return "my power is '%s', not %s — pick it first: {\"cmd\":\"power\",\"pick\":\"%s\"}" % [Net.powers.mine(), POWER_OF[element], POWER_OF[element]]
	if Net.powers.cast_lock(Net.powers.my_key()) != "": return Net.powers.cast_lock(Net.powers.my_key())
	return ""

# ---------------------------------------------------------------- one cast
## start charging a cast (it releases by itself when charged). target = {"id"} | {"at"} | {"dir"}. → {ok, …}
func cast(element: String, tier: int, target: Dictionary, speed := 0.0, lead := false, vary := false, move := "") -> Dictionary:
	var why := refusal(element, tier)
	if why != "": stats.errors += 1; return {"ok": false, "error": why}
	if element == "earth":                                 # (irisspar9) which earth combo: ball (default) | pillar | pillar_flick | wall
		if move == "": move = "ball"
		if not EARTH_COMBOS.has(move): stats.errors += 1; return {"ok": false, "error": "earth moves: %s" % " | ".join(EARTH_COMBOS.keys())}
	if target.has("id") and Net._remotes.has(int(target.id)) and not sees(int(target.id)):
		stats.no_sight = int(stats.get("no_sight", 0)) + 1
		return {"ok": false, "error": "I can't see %s from here (a wall is in the way)" % _name_of(int(target.id))}
	var hand := _free_hand(hands_tier(element, tier))
	if hand < 0:
		var left := INF
		for h in 2: if not charging[h].is_empty(): left = minf(left, float(charging[h].ready_t) - _now())
		return {"ok": false, "error": "both hands are busy charging (next ready in %.1f s)" % maxf(left, 0.0)}
	var now := _now()
	var cs := charge_s_of(element, tier)
	var c := {"t0": now, "ready_t": now + cs, "tier": tier, "element": element, "target": target, "speed": _speed_for(element, tier, speed), "lead": lead, "mega": tier >= 2,
		"drop": CHEST_DOWN_M, "style": "straight", "spread": Vector2.ZERO, "move": move}
	if element == "earth": c.mega = true                 # (irisspar9) an earth combo is a whole-body set: both hands, one at a time
	if vary: _vary(c, speed)
	charging[hand] = c
	if tier >= 2 or element == "earth": charging[1 - hand] = c   # a mega is BOTH hands together (one ball between the palms)
	stats.charged += 1
	_clog({"ev": "charge", "hand": hand, "tier": tier, "charge_s": cs})
	return {"ok": true, "charging": true, "hand": hand, "tier": tier, "charge_s": cs, "speed": snappedf(float(c.speed), 0.01), "style": c.style, "drop": c.drop}

## a varied throw (seeded: rng): speed inside the human range (a normal ball; around `want` when one was asked for), a release
## style, an aim point, a small spread — so it isn't the same throw every time
func _vary(c: Dictionary, want: float) -> void:
	if str(c.get("element", "fire")) == "ice":
		if int(c.tier) == 1: c.speed = ice_speed(rng.randf_range(float(ICE_SPEED[0]), float(ICE_SPEED[1])) if want <= 0.0 else rng.randf_range(want * 0.8, want * 1.2))
	elif int(c.tier) == 1:
		var lo: float = VARY_SPEED[0]; var hi: float = VARY_SPEED[1]
		if want > 0.0: lo = want * 0.75; hi = want * 1.3
		c.speed = speed_of(1, rng.randf_range(lo, hi))
	c.style = STYLES[rng.randi() % STYLES.size()]
	c.drop = AIM_DROPS[rng.randi() % AIM_DROPS.size()]
	var ang := rng.randf() * TAU; var mag := sqrt(rng.randf()) * SPREAD_DEG
	c.spread = Vector2(cos(ang), sin(ang)) * mag

func _name_of(id: int) -> String:
	var ra = Net._remotes.get(id)
	return str(ra.display_name) if ra != null else str(id)

## (irisspar9) how many hands a cast takes, as a tier for _free_hand: an earth combo is both arms (the stances use both)
static func hands_tier(element: String, tier: int) -> int: return 2 if element == "earth" else tier

## the hand to charge with: tier 1 = a free hand (the one that threw least recently); megas need both free
func _free_hand(tier: int) -> int:
	if tier >= 2: return 0 if charging[0].is_empty() and charging[1].is_empty() else -1
	var best := -1; var oldest := INF
	for h in 2:
		if not charging[h].is_empty(): continue
		var last: float = float(_last_throw[h])
		if last < oldest: oldest = last; best = h
	return best
var _last_throw := [-1e9, -1e9]

## the point my ball(s) form at: tier 1 = in front of that hand; mega = between my two palms in front of my eye
func _palm_at(hand: int, tier: int, toward: Vector3) -> Vector3:
	var eye: Vector3 = rig._pos
	var dir := (toward - eye).normalized() if (toward - eye).length() > 0.05 else Vector3.FORWARD
	if tier >= 2:
		# far enough out that my own body capsule (FB.BODY_R) is clear of the ball once it arms (fire_casts ARM_M)
		var r: float = float(FP.BALL_R[FP.tier_key(tier)])
		return eye + dir * maxf(0.5, FB.BODY_R + r + 0.1) + _style_off(charging[0], dir) * 0.6
	var hp: Vector3 = rig._hand_pos("L" if hand == 0 else "R")
	return hp + dir * RELEASE_FWD_M

## where a charge is aimed right now (Vector3.INF = the target is gone)
func _aim_of(c: Dictionary, from: Vector3) -> Vector3:
	var t: Dictionary = c.target
	if t.has("id"):
		if not Net._remotes.has(int(t.id)): return Vector3.INF
		return aim_point(int(t.id), from, float(c.speed), bool(c.lead), float(c.get("drop", CHEST_DOWN_M)))
	if t.has("at"): return t.at
	return from + (t.dir as Vector3).normalized() * 10.0

## every physics tick: raise the charging hand(s) toward the target; release what's charged; run the spar loop
func tick(_delta: float) -> void:
	var now := _now()
	if not spar.is_empty(): _spar_tick(now)
	_auto_parry_tick(now)
	_stream_tick(now)
	_wmove_tick(now)
	for h in 2:
		var c: Dictionary = charging[h]
		if c.is_empty(): continue
		if c.mega and h == 1: continue                   # one mega, driven from hand 0
		if c.target.has("id"): track(int(c.target.id), now)
		var eye: Vector3 = rig._pos
		var aim := _aim_of(c, eye)
		if not aim.is_finite():
			_clog({"ev": "charge_cancel", "hand": h, "why": "target gone"}); _drop(h, c); continue
		_raise(h, c, aim)
		if str(c.get("element", "fire")) == "water":                     # (8B) fill my pool the human way while the hand shows it
			_water_fill(h, c, now)
			if now < float(c.ready_t) or Net.powers.water.my_pool() < _water_need(c) - WP.EPS: continue
		elif str(c.get("element", "fire")) == "earth":                   # (8B) base stance → bow-draw → Straight, on their clocks
			if now < float(c.ready_t): continue
		elif str(c.get("element", "fire")) == "ice":                     # (irisspar9) my icicle / ice ball forms on its real charge
			if now < float(c.ready_t): continue
		else:
			Net.powers.fire.set_charge(h, _palm_at(h, int(c.tier), aim), int(c.tier), true)   # (spar2) everyone SEES it forming
			if now < float(c.ready_t): continue
		if c.target.has("id") and not sees(int(c.target.id)):        # (spar2) out of sight: WAIT with it, never throw blind
			if not c.has("blind_t"): c.blind_t = now; stats.held_blind = int(stats.get("held_blind", 0)) + 1; _clog({"ev": "held_no_sight", "hand": h})
			if now - float(c.blind_t) > SIGHT_HOLD_S: _clog({"ev": "charge_cancel", "hand": h, "why": "lost sight"}); _drop(h, c)
			continue
		_release(h, c, aim)

func _raise(h: int, c: Dictionary, aim: Vector3) -> void:
	var eye: Vector3 = rig._pos
	var dir := (aim - eye).normalized() if (aim - eye).length() > 0.05 else Vector3.FORWARD
	var side := dir.cross(Vector3.UP).normalized()
	if str(c.get("element", "fire")) == "earth":          # (8B) my hands show the pose I'm in (base, then the bow-draw)
		_earth_hands(str(c.get("phase", "")) if str(c.get("phase", "")) != "" else "base", aim)
		return
	if str(c.get("element", "fire")) == "water":          # (8B) my fist(s) cocked at my own pool — the server checks the fist is IN it
		var pc := _water_at(aim)
		if c.mega:
			rig._hands["L"] = pc - side * 0.06; rig._hands["R"] = pc + side * 0.06
		else: rig._hands["L" if h == 0 else "R"] = pc
		rig._look_at = aim; rig._look_set = true
		return
	if c.mega:                                            # hands together, palms around the forming ball in front of my eye
		var r: float = float(FP.BALL_R[FP.tier_key(int(c.tier))])
		var mid := eye + dir * maxf(0.5, FB.BODY_R + r + 0.1) * 0.8
		rig._hands["L"] = mid - side * (r + 0.05); rig._hands["R"] = mid + side * (r + 0.05)
	else:
		rig._hands["L" if h == 0 else "R"] = eye + dir * 0.45 + side * (0.22 if h == 1 else -0.22) + Vector3(0, 0.05, 0) + _style_off(c, dir, h)
	rig._look_at = aim; rig._look_set = true

## where a release style puts the hand, off the straight-from-the-shoulder spot (side-arm swings OUT on that hand's side)
func _style_off(c: Dictionary, dir: Vector3, h := 0) -> Vector3:
	if c.is_empty(): return Vector3.ZERO
	var o: Vector3 = STYLE_OFF.get(str(c.get("style", "straight")), Vector3.ZERO)
	if o.x == 0.0: return Vector3(0, o.y, 0)
	var side := dir.cross(Vector3.UP).normalized()
	return side * o.x * (1.0 if h == 1 else -1.0) + Vector3(0, o.y, 0)

func _drop(h: int, c: Dictionary) -> void:
	charging[h] = {}
	if c.mega: charging[1 - h] = {}
	if Net.powers and Net.powers.fire and str(c.get("element", "fire")) == "fire":   # (spar2) the forming ball goes (a throw: the server ends it too)
		Net.powers.fire.set_charge(h, Vector3.ZERO, 0, false)
		if c.mega: Net.powers.fire.set_charge(1 - h, Vector3.ZERO, 0, false)
	rig._hands["L" if h == 0 else "R"] = null
	if c.mega: rig._hands["L" if h == 1 else "R"] = null

func _release(h: int, c: Dictionary, aim: Vector3) -> void:
	if str(c.get("element", "fire")) == "water": _water_release(h, c, aim); return
	if str(c.get("element", "fire")) == "earth": _earth_release(h, c, aim); return
	if str(c.get("element", "fire")) == "ice": _ice_release(h, c, aim); return
	var at := _palm_at(h, int(c.tier), aim)
	if c.target.has("id"): aim = aim_point(int(c.target.id), at, float(c.speed), bool(c.lead), float(c.get("drop", CHEST_DOWN_M)))   # re-aim from the palm itself
	var dir := (aim - at).normalized() if (aim - at).length() > 0.05 else Vector3.FORWARD
	var spr: Vector2 = c.get("spread", Vector2.ZERO)
	if spr != Vector2.ZERO:                               # (spar2) a varied throw's small spread
		var sx := dir.cross(Vector3.UP).normalized()
		if sx.length() > 0.5: dir = dir.rotated(Vector3.UP, deg_to_rad(spr.x)).rotated(sx, deg_to_rad(spr.y)).normalized()
	var vel := dir * float(c.speed)
	var why: String = refusal(str(c.element), int(c.tier))
	_drop(h, c)
	if why != "":
		stats.errors += 1; _clog({"ev": "release_refused", "hand": h, "why": why}); return
	# THE HUMAN CALL (power_web_vr.gd: fires.throw_ball(i, ball_at(i), v, tier, _body_vel())) — my body velocity is my glide's
	Net.powers.fire.throw_ball(h, at, vel, int(c.tier), rig.get("_vel") if rig.get("_vel") is Vector3 else Vector3.ZERO)
	_last_throw[h] = _now()
	stats.thrown += 1
	_clog({"ev": "thrown", "hand": h, "tier": int(c.tier), "at": rig._arr(at), "vel": rig._arr(vel), "speed": snappedf(vel.length(), 0.01), "aim": rig._arr(aim), "to": int(c.target.get("id", -1)),
		"style": str(c.get("style", "straight")), "drop": float(c.get("drop", CHEST_DOWN_M)), "lead": bool(c.lead), "tv": rig._arr(target_vel(int(c.target.id))) if c.target.has("id") else []})
	if not spar.is_empty(): spar.thrown = int(spar.thrown) + 1; stats.spar_throws += 1

# ---------------------------------------------------------------- (irisspar9) my ICE — the water power's icicle / ice ball
## THE HUMAN CALL (power_web_vr.gd: ic.throw_ice(i, _palm(i), v, 1, _body_vel()) for an icicle, hand 0 + the two palms' middle
## for an ice ball) ⇒ the same _ice_up, the same ice_refusal (Powers.cast_refusal for WATER: reach, tier, the per-hand
## charge floor; ice_launch_ok: the speed cap relative to my own velocity; not frozen). Ice flies straight (ICE_GRAVITY 0).
func _ice_release(h: int, c: Dictionary, aim: Vector3) -> void:
	var ic = Net.powers.ice
	var tier := int(c.tier)
	var hand := 0 if tier >= 2 else h
	var at := _palm_at(h, tier, aim)
	if c.target.has("id"): aim = aim_point(int(c.target.id), at, float(c.speed), bool(c.lead), float(c.get("drop", CHEST_DOWN_M)))
	var dir := (aim - at).normalized() if (aim - at).length() > 0.05 else Vector3.FORWARD
	var spr: Vector2 = c.get("spread", Vector2.ZERO)
	if spr != Vector2.ZERO:
		var sx := dir.cross(Vector3.UP).normalized()
		if sx.length() > 0.5: dir = dir.rotated(Vector3.UP, deg_to_rad(spr.x)).rotated(sx, deg_to_rad(spr.y)).normalized()
	var vel := dir * float(c.speed)
	var why: String = refusal("ice", tier)
	_drop(h, c)
	if why != "": stats.errors += 1; _clog({"ev": "release_refused", "hand": h, "why": why}); return
	ic.throw_ice(hand, at, vel, tier, rig.get("_vel") if rig.get("_vel") is Vector3 else Vector3.ZERO)
	_last_throw[h] = _now()
	if tier >= 2: _last_throw[1 - h] = _now()
	stats.thrown += 1
	_clog({"ev": "thrown", "element": "ice", "hand": hand, "tier": tier, "at": rig._arr(at), "vel": rig._arr(vel), "speed": snappedf(vel.length(), 0.01), "aim": rig._arr(aim), "to": int(c.target.get("id", -1))})
	if not spar.is_empty(): spar.thrown = int(spar.thrown) + 1; stats.spar_throws += 1

# ---------------------------------------------------------------- (8B) my WATER BALL
func _water_need(c: Dictionary) -> float: return float(WATER_NEED_U[2 if int(c.tier) >= 2 else 1])

## my pool's centre for a look toward `aim` (water_power.pool_centre_view — the server's own rule, from the head it streams)
func _water_at(aim: Vector3) -> Vector3:
	var eye: Vector3 = rig._pos
	var look := (aim - eye) if (aim - eye).length() > 0.05 else Vector3.FORWARD
	return WP.pool_centre_view(eye, look, Net.powers.water.my_pool())

## while charging: palm-up MAKE (water_casts.gen) until the pool holds what this cast needs — the server paces it per hand
func _water_fill(h: int, c: Dictionary, now: float) -> void:
	var wc = Net.powers.water
	if wc.my_pool() >= _water_need(c) - WP.EPS: return
	var hand := int(c.get("gen_hand", h))
	if now - float(c.get("gen_t", -1e9)) < WP.GEN_HOLD_S: return
	wc.gen(hand); c.gen_t = now; c.gen_hand = 1 - hand              # alternate hands (each is paced on its own)

func _water_release(h: int, c: Dictionary, aim: Vector3) -> void:
	var wc = Net.powers.water
	var eye: Vector3 = rig._pos
	var at := _water_at(aim)
	var speed := float(c.speed)
	var tv: Vector3 = target_vel(int(c.target.id)) if c.target.has("id") and bool(c.lead) else Vector3.ZERO
	if c.target.has("id"): aim = Net._remote_head(int(c.target.id)) - Vector3(0, float(c.get("drop", CHEST_DOWN_M)), 0)
	var ic := intercept(aim, tv, at, speed, WP.G * WP.SHOT_GRAVITY)   # parcels ARC: the aim lifts by ½gt² (and leads if asked)
	var dir: Vector3 = ((ic.aim as Vector3) - at).normalized() if ((ic.aim as Vector3) - at).length() > 0.05 else (aim - eye).normalized()
	var why: String = refusal("water", int(c.tier))
	_drop(h, c)
	if why != "": stats.errors += 1; _clog({"ev": "release_refused", "hand": h, "why": why}); return
	var punch := speed / WP.SHOT_GAIN                     # the punch speed a human's fist would need for this launch speed
	rig._hands["L" if h == 0 else "R"] = at                # the fist IS in my pool as it goes (the server checks the streamed hand)
	if int(c.tier) >= 2: wc.dump(at, dir, punch)
	else: wc.shoot(h, at, dir, punch)
	_last_throw[h] = _now()
	stats.thrown += 1
	_clog({"ev": "thrown", "element": "water", "hand": h, "tier": int(c.tier), "at": rig._arr(at), "dir": rig._arr(dir), "speed": snappedf(speed, 0.01), "aim": rig._arr(aim), "to": int(c.target.get("id", -1)), "u": snappedf(float(wc.my_pool()), 0.01)})
	if not spar.is_empty(): spar.thrown = int(spar.thrown) + 1; stats.spar_throws += 1

func cancel_all() -> void:
	for h in 2: if not charging[h].is_empty(): _drop(h, charging[h])
	stream_stop(); _wmove = {}

# ---------------------------------------------------------------- sparring
## start a spar: a throw every every_s at the target, until stop / the target leaves / their HP ≤ the floor.
## (irisspar9) element "all" = a round of each power in turn (SPAR_ALL); every_s ≤ 0 = the element's HUMAN rhythm (auto_every);
## a spar in an element whose power I don't have PICKS it first — the same Powers.pick a person's menu sends (the server may
## refuse: then the spar says so). opts: seed, vary, follow, dist, speed, moves (earth combos), burst (water shots per burst),
## elements (for "all").
func spar_start(target: String, element: String, tier: int, every_s: float, lead: bool, floor_frac := 0.0, opts := {}) -> Dictionary:
	var els: Array = []
	if element == "all":
		for e in opts.get("elements", SPAR_ALL): if ELEMENTS.has(str(e)) and not str(e) in els: els.append(str(e))
		if els.is_empty(): return {"ok": false, "error": "no elements to spar with (fire, water, ice, earth)"}
		tier = 1                                             # a mixed spar throws each element's normal cast
		element = str(els[0])
	if not ELEMENTS.has(element): return {"ok": false, "error": "I can't spar with %s (fire, water, ice, earth, all)" % element}
	var why := refusal(element, tier)
	var need_pick: bool = why != "" and Net.powers != null and Net.powers.mine() != str(POWER_OF[element]) and "pick it first" in why
	if why != "" and not need_pick: return {"ok": false, "error": why}
	var id := person_id(target)
	if id < 0: return {"ok": false, "error": "'%s' isn't in the world (people: %s)" % [target, ", ".join(_names())]}
	var auto: bool = not (is_finite(every_s) and every_s > 0.0)
	var ev := auto_every(element, tier) if auto else spar_every(tier, every_s, element)
	var moves: Array = []
	for m in opts.get("moves", EARTH_SPAR_MOVES): if EARTH_COMBOS.has(str(m)): moves.append(str(m))
	if moves.is_empty(): return {"ok": false, "error": "earth moves: %s" % " | ".join(EARTH_COMBOS.keys())}
	cancel_all()
	var now := _now()
	var seed_v: int = int(opts.get("seed", -1))
	if seed_v < 0: seed_v = absi(hash("%s:%d" % [target, Time.get_ticks_usec()]))
	rng.seed = seed_v
	var dist := clampf(float(opts.get("dist", SPAR_DIST_M)), 2.0, 15.0)
	spar = {"target": target, "id": id, "element": element, "tier": tier, "every_s": ev, "lead": lead,
		"floor": clampf(maxf(floor_frac, SPAR_HP_FLOOR), SPAR_HP_FLOOR, 1.0), "next_t": now + charge_s_of(element, tier), "k": 0, "start_t": now, "thrown": 0,
		"seed": seed_v, "vary": bool(opts.get("vary", true)), "follow": bool(opts.get("follow", true)), "dist": dist, "speed": float(opts.get("speed", 0.0)),
		"no_sight": 0, "follow_t": 0.0, "moves": 0,
		"auto": auto, "want_every": every_s, "elements": els, "ei": 0, "round_base": 0, "earth_moves": moves,
		"burst": clampi(int(opts.get("burst", WATER_BURST)), 1, 5), "anchor": rig._pos, "wphase": "fill", "burst_left": 0, "shot_t": 0.0,
		"gen_t": [-1e9, -1e9], "fill_t": now, "place_wait": -1.0, "per_element": {}}
	if need_pick: _spar_pick(now)
	if spar.follow and rig.get("follow") != null and rig.follow.active: rig.follow.stop("spar")
	if rig.get("_lead") is Dictionary: rig._lead = {}
	_clog({"ev": "spar_start", "target": target, "tier": tier, "every_s": ev, "element": element, "all": not els.is_empty()})
	var note := ""
	if not auto and not is_equal_approx(ev, every_s): note = "every_s raised to %.2f s (the floor for this size)" % ev
	return {"ok": true, "spar": status(), "note": note, "picking": need_pick}

## ask for the spar element's POWER the human way (Powers.pick → the server's allowed() check); _spar_tick waits for it
func _spar_pick(now: float) -> void:
	var p := str(POWER_OF[str(spar.element)])
	Net.powers.pick(p)
	spar.pick_t = now; spar.pick = p
	_clog({"ev": "spar_pick", "power": p})

## (all) the next element's round: drop what's in my hands, pick its power if I don't have it, its own human rhythm
func _spar_next_element(now: float, why: String) -> void:
	cancel_all()
	var els: Array = spar.elements
	var start := int(spar.ei)
	for _i in els.size():
		spar.ei = (int(spar.ei) + 1) % els.size()
		var el := str(els[int(spar.ei)])
		var r := refusal(el, 1)
		if r == "" or "pick it first" in r:
			spar.element = el; spar.tier = 1
			spar.every_s = auto_every(el, 1) if bool(spar.auto) else spar_every(1, float(spar.want_every), el)
			spar.round_base = int(spar.thrown); spar.wphase = "fill"; spar.burst_left = 0; spar.fill_t = now
			spar.next_t = now + charge_s_of(el, 1)
			_clog({"ev": "spar_element", "element": el, "why": why})
			if r != "": _spar_pick(now)
			return
		if int(spar.ei) == start: break
	spar_stop("no element I can cast (%s)" % why)

## am I out of my sparring place (knocked / recoiled off it)? follow ON: off the distance band; OFF: off my start spot
func _out_of_place(id: int) -> bool:
	if bool(spar.follow):
		var gap := _gap_to(id)
		return gap >= 0.0 and absf(gap - float(spar.dist)) > SPAR_DIST_OK_M + 1.0
	var a: Vector3 = spar.anchor
	# hysteresis: once I'm walking back I'm out of place until I've ARRIVED (≤ HOLD_SPOT_M / 2) — no cast from the edge
	return bool(spar.get("walking", false)) or Vector2(rig._pos.x - a.x, rig._pos.z - a.z).length() > HOLD_SPOT_M

func _busy() -> bool: return not (charging[0].is_empty() and charging[1].is_empty()) or int(spar.get("burst_left", 0)) > 0

func _earth_busy() -> bool:
	for h in 2: if not charging[h].is_empty() and str(charging[h].get("element", "")) == "earth": return true
	return false

## follow OFF: walk back to my start spot when a knock / an earth recoil slid me off it (Zeke 22:44:16 — a player slides too;
## I step back in like one would). Never during an earth combo (the rock I'm acting on stays in front of me).
func _hold_tick(id: int, now: float) -> void:
	if now - float(spar.follow_t) < FOLLOW_EVERY_S: return
	spar.follow_t = now
	var head: Vector3 = Net._remote_head(id)
	if head.is_finite(): rig._look_at = head - Vector3(0, CHEST_DOWN_M, 0); rig._look_set = true
	if _earth_busy(): return
	var a: Vector3 = spar.anchor
	var off := Vector2(rig._pos.x - a.x, rig._pos.z - a.z).length()
	if off <= HOLD_SPOT_M * 0.5:
		if bool(spar.get("walking", false)): spar.walking = false; rig._target = rig._pos; rig._speed = 0.0   # arrived
		return
	if off <= HOLD_SPOT_M and not bool(spar.get("walking", false)): return
	spar.walking = true
	var sy: float = rig.standing_y(a) if rig.has_method("standing_y") else INF
	rig._target = Vector3(a.x, sy if is_finite(sy) else a.y, a.z)
	rig._speed = FOLLOW_JOG_MPS if off >= 3.0 else FOLLOW_WALK_MPS
	spar.moves = int(spar.moves) + 1

func spar_stop(why := "asked") -> Dictionary:
	if spar.is_empty(): return {"ok": true, "was": "not sparring", "last": last_spar}
	last_spar = {"target": spar.target, "thrown": spar.thrown, "why": why, "secs": snappedf(_now() - float(spar.start_t), 0.01), "no_sight": spar.no_sight, "moves": spar.moves, "seed": spar.seed}
	if rig.get("_target") is Vector3: rig._target = rig._pos; rig._speed = 0.0   # I stop where I am (follow, or walking back to my spot)
	spar = {}
	cancel_all()
	_clog({"ev": "spar_stop", "why": why})
	print("[iris_cast] spar stopped: %s" % why)
	return {"ok": true, "stopped": last_spar}

func status() -> Dictionary:
	var ch := []
	for h in 2: if not charging[h].is_empty(): ch.append({"hand": h, "tier": charging[h].tier, "ready_in": snappedf(maxf(float(charging[h].ready_t) - _now(), 0.0), 0.01)})
	var s := {}
	if not spar.is_empty():
		s = {"target": spar.target, "element": spar.element, "tier": spar.tier, "every_s": spar.every_s, "lead": spar.lead,
			"stop_hp_frac": spar.floor, "thrown": spar.thrown, "target_hp": _hp_of(int(spar.id)), "seed": spar.seed, "vary": spar.vary,
			"follow": spar.follow, "dist": spar.dist, "no_sight": spar.no_sight, "moves": spar.moves, "sees": sees(int(spar.id)),
			"target_v": rig._arr(target_vel(int(spar.id))), "gap_m": snappedf(_gap_to(int(spar.id)), 0.01),
			"auto": spar.get("auto", false), "elements": spar.get("elements", []), "earth_moves": spar.get("earth_moves", []),
			"water_phase": spar.get("wphase", ""), "burst": spar.get("burst", 0), "picking": spar.has("pick_t"),
			"pool_u": snappedf(float(Net.powers.water.my_pool()), 0.01) if Net.powers and Net.powers.get("water") else -1.0,
			"off_spot_m": snappedf(Vector2(rig._pos.x - (spar.anchor as Vector3).x, rig._pos.z - (spar.anchor as Vector3).z).length(), 0.01) if spar.has("anchor") else -1.0}
	return {"sparring": not spar.is_empty(), "spar": s, "last": last_spar, "charging": ch, "stats": stats, "power": Net.powers.mine() if Net.powers else ""}

func _names() -> Array:
	var out := []
	for id in Net._remotes: out.append(str(Net._remotes[id].display_name))
	return out

## a player's HP as the server last told every peer (damage.gd view); max if never hit
func _hp_of(id: int) -> float:
	var d = Net.get("damage")
	if d == null: return -1.0
	var key := "p%d" % id
	return float(d.view.get(key, d.max_hp(key)))

func _spar_tick(now: float) -> void:
	var id := int(spar.id)
	if not Net._remotes.has(id): spar_stop("%s left" % spar.target); return
	var d = Net.get("damage")
	if d != null and _hp_of(id) <= float(spar.floor) * d.max_hp("p%d" % id) + 1e-6:
		spar_stop("%s at %.1f HP (≤ %d%%)" % [spar.target, _hp_of(id), roundi(float(spar.floor) * 100.0)]); return
	var el := str(spar.element)
	var tier := int(spar.tier)
	if spar.has("pick_t"):                               # (irisspar9) waiting for the server to give me the power I picked
		if Net.powers.mine() == str(spar.pick):
			spar.erase("pick_t"); spar.next_t = now + charge_s_of(el, tier); spar.fill_t = now
			_clog({"ev": "spar_picked", "power": str(spar.pick)})
		elif now - float(spar.pick_t) > PICK_WAIT_S:
			if not (spar.elements as Array).is_empty(): spar.erase("pick_t"); _spar_next_element(now, "couldn't pick %s" % spar.pick)
			else: spar_stop("couldn't get the %s power (the server said no — a host must give it to me)" % spar.pick)
			return
		else: return
	if refusal(el, tier) != "": spar_stop(refusal(el, tier)); return
	track(id, now)
	if bool(spar.follow): _follow_tick(id, now)
	else: _hold_tick(id, now)
	# (irisspar9) "all": this element's round is over ⇒ the next one (between casts, never mid-burst / mid-combo)
	# (overlapping hands are ALWAYS busy: once the round's throws are done, start nothing new and let the hands empty first)
	if not (spar.elements as Array).is_empty() and int(spar.thrown) - int(spar.round_base) >= ALL_ROUND_THROWS:
		if not _busy(): _spar_next_element(now, "round done"); return
		spar.next_t = maxf(float(spar.next_t), now + 1e6)        # no NEW cast / burst; in-flight charges + a burst finish
	if not sees(id):                                     # (spar2) out of sight: no new charge (my feet go find a line)
		if now >= float(spar.next_t) - charge_s_of(el, tier): spar.next_t = now + charge_s_of(el, tier) + 0.05
		if int(spar.get("blind_s", -1)) != int(now): spar.blind_s = int(now); spar.no_sight = int(spar.no_sight) + 1
		return
	if el == "water" and tier == 1: _water_spar_tick(id, now); return
	# (irisspar9) STEP BACK IN: knocked / recoiled off my place ⇒ no NEW cast until my feet have brought me back (≤ 6 s, then go on)
	var cs := charge_s_of(el, tier)
	if now >= float(spar.next_t) - cs and _free_hand(hands_tier(el, tier)) >= 0 and _out_of_place(id):
		if float(spar.place_wait) < 0.0: spar.place_wait = now; stats.stepped_back = int(stats.get("stepped_back", 0)) + 1; _clog({"ev": "step_back_in", "gap": snappedf(_gap_to(id), 0.01)})
		if now - float(spar.place_wait) < 6.0:
			spar.next_t = maxf(float(spar.next_t), now + cs); return
	spar.place_wait = -1.0
	# charge so the release lands on next_t (a human telegraph: the hand comes up a charge-time before the throw)
	if now >= float(spar.next_t) - cs:
		if _free_hand(hands_tier(el, tier)) >= 0:
			var mv := ""
			if el == "earth":
				var ms: Array = spar.earth_moves
				mv = str(ms[rng.randi() % ms.size()]) if bool(spar.vary) else str(ms[int(spar.k) % ms.size()])
				if rig.get("_target") is Vector3: rig._target = rig._pos   # I stand still for the set (the rock stays in front of me)
			var r := cast(el, tier, {"id": id}, float(spar.speed), bool(spar.lead), bool(spar.vary), mv)
			if r.ok:
				var h := int(r.hand)
				charging[h].ready_t = maxf(float(charging[h].ready_t), float(spar.next_t))
				spar.next_t = float(spar.next_t) + float(spar.every_s); spar.k = int(spar.k) + 1
				if float(spar.next_t) < now - float(spar.every_s): spar.next_t = now   # never a catch-up flurry after a wait

# ---------------------------------------------------------------- (irisspar9) WATER SPAR FLOW: refill with one hand, punch with the other
## Zeke 11-22 22:39:58 "why didn't you keep filling your water pool with ONE hand and punch with the OTHER?" + 22:40:08 "a full
## 10-unit pool ⇒ shoot a lot faster, BURSTS of 3". First BOTH hands fill the pool to full (palm-up make, server-paced); then
## my LEFT hand keeps making while my RIGHT punches bursts of spar.burst shots (WATER_BURST_GAP_S apart) every every_s. Every
## make is water_casts.gen, every shot water_casts.shoot — the calls a person's rig sends, re-checked by the server (the pace
## per hand, the fist in my pool, the punch-speed bound).
func _water_spar_tick(id: int, now: float) -> void:
	var wc = Net.powers.water
	var pool: float = wc.my_pool()
	var filling := str(spar.wphase) == "fill"
	var gt: Array = spar.gen_t
	if pool < WP.POOL_MAX_U - 0.5:
		for hand in ([0, 1] if filling else [WATER_REFILL_HAND]):
			if hand == WATER_PUNCH_HAND and int(spar.burst_left) > 0: continue
			if now - float(gt[hand]) >= WP.GEN_HOLD_S:
				wc.gen(hand); gt[hand] = now; stats.gens = int(stats.get("gens", 0)) + 1
	var head: Vector3 = Net._remote_head(id)
	var aim := head - Vector3(0, CHEST_DOWN_M, 0)
	var eye: Vector3 = rig._pos
	var pc := _water_at(aim)
	var side := (aim - eye).cross(Vector3.UP).normalized()
	rig._hands["L" if WATER_REFILL_HAND == 0 else "R"] = pc - side * 0.14 + Vector3(0, -0.04, 0)   # palm up beside the pool, making
	rig._hands["R" if WATER_PUNCH_HAND == 1 else "L"] = pc                                          # the fist cocked in it
	rig._look_at = aim; rig._look_set = true
	if filling:
		if pool >= WP.POOL_MAX_U - 0.5 or now - float(spar.fill_t) > 12.0:
			spar.wphase = "flow"; spar.next_t = maxf(float(spar.next_t), now)
			_clog({"ev": "water_full", "u": snappedf(pool, 0.01)})
		else: return
	if int(spar.burst_left) > 0:
		if now >= float(spar.shot_t):
			if pool <= WP.EPS: spar.burst_left = 0; return
			_water_shot(WATER_PUNCH_HAND, id)
			spar.burst_left = int(spar.burst_left) - 1; spar.shot_t = now + WATER_BURST_GAP_S
		return
	if now >= float(spar.next_t) and pool >= 1.0 - WP.EPS:
		if _out_of_place(id):                                # step back in first (≤ 6 s)
			if float(spar.place_wait) < 0.0: spar.place_wait = now; stats.stepped_back = int(stats.get("stepped_back", 0)) + 1
			if now - float(spar.place_wait) < 6.0: return
		spar.place_wait = -1.0
		spar.burst_left = mini(int(spar.burst), int(floor(pool + WP.EPS))); spar.shot_t = now
		spar.next_t = maxf(float(spar.next_t) + float(spar.every_s), now + WATER_BURST_GAP_S * float(spar.burst))
		spar.k = int(spar.k) + 1; stats.bursts = int(stats.get("bursts", 0)) + 1
		_clog({"ev": "water_burst", "n": int(spar.burst_left), "u": snappedf(pool, 0.01)})

## one punch shot of my RIGHT fist from my pool at them (arcs: the aim lifts by ½gt²; leads if the spar leads)
func _water_shot(h: int, id: int) -> void:
	var wc = Net.powers.water
	var want := float(spar.speed)
	var speed := water_speed(want if want > 0.0 else (rng.randf_range(float(VARY_SPEED[0]), float(VARY_SPEED[1])) if bool(spar.vary) else SPEED_DEFAULT))
	var drop: float = AIM_DROPS[rng.randi() % AIM_DROPS.size()] if bool(spar.vary) else CHEST_DOWN_M
	var aim: Vector3 = Net._remote_head(id) - Vector3(0, drop, 0)
	var at := _water_at(aim)
	var tv: Vector3 = target_vel(id) if bool(spar.lead) else Vector3.ZERO
	var ic := intercept(aim, tv, at, speed, WP.G * WP.SHOT_GRAVITY)
	var dir: Vector3 = ((ic.aim as Vector3) - at).normalized() if ((ic.aim as Vector3) - at).length() > 0.05 else (aim - rig._pos).normalized()
	rig._hands["L" if h == 0 else "R"] = at
	wc.shoot(h, at, dir, speed / WP.SHOT_GAIN)
	_last_throw[h] = _now()
	stats.thrown += 1; stats.spar_throws += 1; spar.thrown = int(spar.thrown) + 1
	_clog({"ev": "thrown", "element": "water", "hand": h, "tier": 1, "at": rig._arr(at), "dir": rig._arr(dir), "speed": snappedf(speed, 0.01), "aim": rig._arr(aim), "to": id, "u": snappedf(float(wc.my_pool()), 0.01), "burst": true})

# ---------------------------------------------------------------- FOLLOW while sparring (spar2)
func _gap_to(id: int) -> float:
	var head: Vector3 = Net._remote_head(id)
	if not head.is_finite(): return -1.0
	return Vector2(rig._pos.x - head.x, rig._pos.z - head.z).length()

## my spot: `dist` from them (level), on the side I'm on — turned round them until I'd SEE them from it. → Vector3.INF = none
func spar_spot(head: Vector3, me: Vector3, dist: float) -> Vector3:
	var away := Vector3(me.x - head.x, 0, me.z - head.z)
	if away.length() < 0.1: away = Vector3(0, 0, 1)
	away = away.normalized()
	for deg in [0.0, 30.0, -30.0, 60.0, -60.0, 90.0, -90.0, 135.0, -135.0, 180.0]:
		var d := away.rotated(Vector3.UP, deg_to_rad(deg))
		var p := Vector3(head.x, me.y, head.z) + d * dist
		if rig.has_method("_inside") and rig._inside(p) != "": continue
		var sp = _space()
		if sp != null and not Layers.world_ray(sp, p, head - Vector3(0, CHEST_DOWN_M, 0), Layers.WORLD).is_empty() \
			and not Layers.world_ray(sp, p, head, Layers.WORLD).is_empty(): continue
		return p
	return Vector3.INF

## keep the sparring distance + a clear line, walking (my normal glide: rig._target at a human pace — never a teleport)
func _follow_tick(id: int, now: float) -> void:
	if now - float(spar.follow_t) < FOLLOW_EVERY_S: return
	spar.follow_t = now
	var head: Vector3 = Net._remote_head(id)
	if not head.is_finite(): return
	var me: Vector3 = rig._pos
	var gap := Vector2(me.x - head.x, me.z - head.z).length()
	var dist: float = spar.dist
	rig._look_at = head - Vector3(0, CHEST_DOWN_M, 0); rig._look_set = true    # I face them while we spar
	if _earth_busy(): return                                  # (irisspar9) mid earth combo: my feet stay (the rock is in front of me)
	if absf(gap - dist) <= SPAR_DIST_OK_M and sees(id): return
	var ahead := head + target_vel(id) * 0.5                  # where they'll be in half a second (I don't trail behind)
	var spot := spar_spot(ahead, me, dist)
	if not spot.is_finite(): return
	# (misc8d-1121) at my STANDING height over the ground there — it kept `me.y`, so a knock that popped me 2.7 m up stayed up
	# for the whole spar (Zeke 20:44: my earth casts spawned far below me). No ground found ⇒ level with their head.
	var sy: float = rig.standing_y(spot) if rig.has_method("standing_y") else INF
	spot.y = sy if is_finite(sy) else head.y
	spot = Hazards.push_out(spot, rig.EYE_R, me)              # (solid9-1123, DK-9-T) never walk my spar spot into a flame
	rig._target = spot
	rig._speed = FOLLOW_JOG_MPS if me.distance_to(spot) >= 3.0 else FOLLOW_WALK_MPS
	spar.moves = int(spar.moves) + 1

# ---------------------------------------------------------------- my fire BENDS (parry; catch/return later) — the VR path
## A VR firebender strikes earth's PARRY pose and their client sends the snapshots (FireCasts.bend → _bend_up); the server
## re-runs the SAME recogniser on them, checks they're near the head it streams for that player, the cooldown, the element
## rule — and only then parries. My body strikes the pose's own target hands (pose_recognizer.target_world) at MY streamed
## head and sends them the same way — no bypass: a wrong pose / place / element is refused exactly like a person's.
const Rec := preload("res://scripts/pose_recognizer.gd")
const WBend := preload("res://scripts/water_bend.gd")
var _rec = null
var auto_parry := {}                   ## {} or {within_k} — the PARRY REFLEX: an incoming fireball (not mine) inside its tier's
                                       ## parry range × within_k of my head ⇒ I parry it (tests; and me guarding myself)
var _parry_sent_t := -1e9

## (powers9e-1128, Zeke 11-27 "every power move a player has") WATER bends too: a water bender's rig sends the SAME _bend_up with
## water's wire names (water_bend.gd SET_OF_MOVE: back / wash / wparry / hold_l / hold_r) — the table follows my power, as
## fire_casts.bend_tick's does. A "mirrored" step (the left hold) is struck mirrored, as the recogniser reads it.
func bend(move: String) -> Dictionary:
	if Net.powers == null or Net.powers.fire == null: return {"ok": false, "error": "no fire module"}
	var table: Dictionary = WBend.SET_OF_MOVE if Net.powers.mine() == "water" else FB.SET_OF_MOVE
	if not table.has(move): return {"ok": false, "error": "%s moves: %s" % [Net.powers.mine(), " | ".join(table.keys())]}
	if _rec == null: _rec = Rec.new(); _rec.calibrate(1.62, 1.42)     # = FireCasts.bend's default calibration
	var set_id: String = table[move]
	var seq: Array = _rec.def.sets[set_id].seq
	var my_head: Transform3D = rig.get_pose()["head"]
	var yaw := Basis(Vector3.UP, my_head.basis.get_euler().y)
	var steps := []
	for i in seq.size():
		var pid := str(seq[i].pose)
		var floor_y: float = my_head.origin.y - _rec.target_head_y(pid)
		var head := Transform3D(yaw, my_head.origin)
		var w: Dictionary = _rec.target_world(pid, str(seq[i].get("match", "")) == "mirrored", head, floor_y)
		steps.append([-0.12 * float(seq.size() - 1 - i), head, w.left, w.right, floor_y])
	Net.powers.fire.bend(move, steps)
	_clog({"ev": "bend", "move": move})
	return {"ok": true, "sent": move, "steps": steps.size()}

func _auto_parry_tick(now: float) -> void:
	if auto_parry.is_empty() or now - _parry_sent_t < 0.35: return
	var fc = Net.powers.fire if Net.powers else null
	if fc == null: return
	var me: int = Net.powers.my_key()
	var eye: Vector3 = rig._pos
	if Net.powers.mine() == "water":                     # (powers9e) a water parcel (not mine, flying) inside water's parry range
		for k in Net.powers.water.parcels:
			var p: Dictionary = Net.powers.water.parcels[k]
			if int(p.get("owner", -1)) == me or p.has("held"): continue
			if (p.pos as Vector3).distance_to(eye) <= WBend.PARRY_R * float(auto_parry.get("within_k", 0.8)):
				_parry_sent_t = now; bend("wparry"); _clog({"ev": "auto_parry", "parcel": int(k)}); return
		return
	if Net.powers.mine() != "fire": return
	for bid in fc.balls:
		var b: Dictionary = fc.balls[bid]
		if int(b.get("id", -1)) == me or b.has("held"): continue
		var r: float = FB.parry_r(int(b.tier), bool(b.get("ret", false))) * float(auto_parry.get("within_k", 0.8))
		if (b.pos as Vector3).distance_to(eye) <= r:
			_parry_sent_t = now; bend("parry"); _clog({"ev": "auto_parry", "bid": int(bid)}); return

# ---------------------------------------------------------------- (powers9e-1128) my STREAMS: jets, the burning fist, the blizzard
## Zeke 11-27: "every power move a player has". A VR player's held streams are each one client call, streamed while held:
##   fire jet / fist — FireCasts.set_flame(hand, "JET"|"FIST", palm, dir) after a READY ball (power_web_vr flames)
##   water jet       — WaterCasts.set_my_jets(l, r) (trigger then grip: no charge)
##   ice blizzard    — IceStreams.stream([{at, dir, "one"}]) from a READY icicle; aimed at the GROUND it grows an ICE PILLAR
## Same RPCs, same server refusals (my power, the palm within reach of my streamed head, rate, cast lock). A fire / ice stream
## first charges the real tier-1 time (the forming ball shows, the telegraph), as a person's must.
const STREAMS := {"fire": ["jet", "fist"], "water": ["jet"], "ice": ["blizzard"]}
var streams := {}                      ## hand -> {element, mode, target, ready_t, until, tier, mega, speed, lead}
var _wjets_on := false
var _bliz_on := false                  ## my OWN flags: never stop streams another command (bliz, steam tests) set

func stream(element: String, mode: String, hands: Array, target: Dictionary, secs: float) -> Dictionary:
	if not STREAMS.has(element) or not mode in STREAMS[element]: return {"ok": false, "error": "streams: fire jet|fist · water jet · ice blizzard"}
	var why := refusal(element, 1)
	if why != "": return {"ok": false, "error": why}
	if element == "ice" and hands.size() > 1: return {"ok": false, "error": "my blizzard streams from one hand"}
	for h in hands: if not charging[h].is_empty() or streams.has(h): return {"ok": false, "error": "that hand is busy"}
	var ready := _now() + (0.0 if element == "water" else charge_s_of(element, 1))
	for h in hands:
		streams[h] = {"element": element, "mode": mode.to_upper(), "target": target, "ready_t": ready, "until": ready + clampf(secs, 0.1, 10.0),
			"tier": 1, "mega": false, "speed": SPEED_DEFAULT, "lead": false}
	_clog({"ev": "stream", "element": element, "mode": mode, "hands": hands})
	return {"ok": true, "element": element, "mode": mode, "hands": hands, "ready_in": snappedf(ready - _now(), 0.01)}

func stream_stop() -> void:
	for h in streams.keys(): streams[h].until = 0.0

func _stream_tick(now: float) -> void:
	if streams.is_empty() and not _wjets_on and not _bliz_on: return
	var wj := [null, null]; var bl := []
	for h in streams.keys():
		var c: Dictionary = streams[h]
		var aim := _aim_of(c, rig._pos)
		if now >= float(c.until) or not aim.is_finite() or refusal(str(c.element), 1) != "":
			_stream_end(h, c); continue
		_raise(h, c, aim)
		var palm: Vector3 = rig._hand_pos("L" if h == 0 else "R")
		var dir := (aim - palm).normalized()
		var ready := now >= float(c.ready_t)
		match str(c.element):
			"water": wj[h] = {"at": palm, "dir": dir, "n": 1}
			"ice": if ready: bl.append({"at": palm, "dir": dir, "kind": "one"})
			"fire":
				Net.powers.fire.set_charge(h, palm + dir * RELEASE_FWD_M, 1, not ready)
				if ready: Net.powers.fire.set_flame(h, str(c.mode), palm, dir)
	if _wjets_on or wj != [null, null]: Net.powers.water.set_my_jets(wj[0], wj[1])
	_wjets_on = wj != [null, null]
	var ist = Net.powers.get("ice_streams")
	if ist != null and (_bliz_on or not bl.is_empty()): ist.stream(bl)
	_bliz_on = not bl.is_empty()

func _stream_end(h: int, c: Dictionary) -> void:
	streams.erase(h)
	if str(c.element) == "fire":
		Net.powers.fire.set_charge(h, Vector3.ZERO, 0, false)
		Net.powers.fire.set_flame(h, "", rig._hand_pos("L" if h == 0 else "R"), Vector3.FORWARD)
	rig._hands["L" if h == 0 else "R"] = null
	_clog({"ev": "stream_end", "hand": h, "element": str(c.element)})

# ---------------------------------------------------------------- (powers9e-1128) water's other hand moves
## A player's MAKE (palm-up gen), DRAW (a source the rig's find_source sees → draw / draw_lq), SCOOP (grip with the palm IN my
## pool) and THROW (that scoop let go moving) — each the player's one client call. scoop / throw move the hand first and send
## after WHAND_SETTLE_S, so the server's copy of my streamed hand is where the call says (its SERVER_HAND_SLACK_M check).
const WATER_MOVES := ["make", "draw", "scoop", "throw"]
const WHAND_SETTLE_S := 0.25
var _wmove := {}                        ## the scoop / throw waiting for my hand to get there

func water_move(op: String, h: int, target: Dictionary, speed := SPEED_DEFAULT) -> Dictionary:
	if not op in WATER_MOVES: return {"ok": false, "error": "water moves: " + " | ".join(WATER_MOVES)}
	var why := refusal("water", 1)
	if why != "": return {"ok": false, "error": why}
	if not _wmove.is_empty() or not charging[h].is_empty() or streams.has(h): return {"ok": false, "error": "that hand is busy"}
	var aim := _aim_of({"target": target, "speed": speed, "lead": false}, rig._pos)
	if not aim.is_finite(): return {"ok": false, "error": "target gone"}
	var wc = Net.powers.water
	var side := "L" if h == 0 else "R"
	match op:
		"make": wc.gen(h)
		"draw":
			var src: Dictionary = wc.find_source(rig._hand_pos(side), [(aim - rig._pos).normalized()])
			if src.is_empty(): return {"ok": false, "error": "no water within %.0f m that way" % WP.DRAW_RANGE_M}
			if int(src.src) == -2: wc.draw_lq(h, str(src.lid))
			else: wc.draw(h, int(src.src), src.at)
		_:
			rig._hands[side] = _water_at(aim) if op == "scoop" else rig._pos + (aim - rig._pos).normalized() * 0.5
			rig._look_at = aim; rig._look_set = true
			_wmove = {"op": op, "h": h, "t": _now() + WHAND_SETTLE_S, "aim": aim, "speed": speed}
	_clog({"ev": "water_move", "op": op, "hand": h})
	return {"ok": true, "move": op}

func _wmove_tick(now: float) -> void:
	if _wmove.is_empty() or now < float(_wmove.t): return
	var m := _wmove; _wmove = {}
	var side := "L" if int(m.h) == 0 else "R"
	var palm: Vector3 = rig._hand_pos(side)
	if m.op == "scoop": Net.powers.water.scoop(int(m.h), palm); return
	Net.powers.water.scoop_release(int(m.h), palm, ((m.aim as Vector3) - palm).normalized() * float(m.speed))
	rig._hands[side] = null

# ---------------------------------------------------------------- (8B int8b-1120) my ROUND EARTH BOULDER
var _erec = null                        ## my pose table (pose_recognizer.gd), calibrated EARTH_CALIB — targets for my snapshots
func _earth_rec():
	if _erec == null:
		_erec = load("res://scripts/pose_recognizer.gd").new()
		_erec.calibrate(EARTH_CALIB.x, EARTH_CALIB.y)
	return _erec

## the floor under me (a world ray down from my eye; my own colliders excluded) — the server's grounded_only check needs it real
func _earth_feet() -> Vector3:
	var eye: Vector3 = rig._pos
	var sp = _space()
	if sp != null:
		var q := PhysicsRayQueryParameters3D.create(eye, eye + Vector3.DOWN * 6.0, 1)
		var ex = rig.get("_self_rids")
		if ex is Array: q.exclude = ex
		var hit: Dictionary = sp.intersect_ray(q)
		if not hit.is_empty(): return Vector3(eye.x, (hit.position as Vector3).y, eye.z)
	return Vector3(eye.x, eye.y - EARTH_CALIB.x, eye.z)

static func earth_yaw(from: Vector3, to: Vector3) -> float:
	var d := to - from; d.y = 0.0
	if d.length() < 0.05: d = Vector3.FORWARD
	return atan2(-d.x, -d.z)                                         # Basis(UP, yaw) looks along −z = d

## one snapshot [dt, head, left, right, floor_y] of pose pid at my feet, facing yaw — the pose table's own target.
## (rocklook-1122) look_at finite = my head LOOKS at that point (THE ROCK RULE: the rock I look at is the one I act on); the
## hands are struck in that head's yaw frame, so the server's re-check still reads the pose.
func earth_snap(pid: String, dt: float, feet: Vector3, yaw: float, look_at := Vector3.INF, mirrored := false) -> Array:
	var rec = _earth_rec()
	var hd := Transform3D(Basis(Vector3.UP, yaw), Vector3(feet.x, feet.y + rec.target_head_y(pid), feet.z))
	if look_at.is_finite(): hd = EarthPower.aim_head(hd.origin, look_at)
	var w: Dictionary = rec.target_world(pid, mirrored, hd, feet.y)
	return [dt, hd, w.left, w.right, feet.y]

func _earth_hands(pid: String, aim: Vector3) -> void:
	var s := earth_snap(pid, 0.0, _earth_feet(), earth_yaw(rig._pos, aim))
	rig._hands["L"] = (s[2] as Transform3D).origin; rig._hands["R"] = (s[3] as Transform3D).origin
	rig._look_at = aim; rig._look_set = true

## my newest boulder (a "ball" rock I own) → its position (INF = none)
func _my_boulder() -> Vector3:
	var ec = Net.powers.earth
	var best := -1
	for rid in ec.rocks:
		var r: Dictionary = ec.rocks[rid]
		if str(r.get("kind", "")) == "ball" and int(r.get("owner", -1)) == int(Net.powers.my_key()) and int(rid) > best: best = int(rid)
	return ec.rock_pos(best) if best >= 0 else Vector3.INF

## (rocklook-1122) where my head looks for a Straight on the rock at bp, sending it along yaw2: along yaw2 pitched to the rock when
## the rock is in my look cone from there (it flies along my aim), else straight at the rock (the rock rule wins over the aim).
func earth_straight_look(feet: Vector3, yaw2: float, bp: Vector3) -> Vector3:
	var eye := Vector3(feet.x, feet.y + _earth_rec().target_head_y("straight"), feet.z)
	var hd := Vector2(bp.x - eye.x, bp.z - eye.z).length()
	var along := eye + Vector3(-sin(yaw2), 0.0, -cos(yaw2)) * hd + Vector3(0.0, bp.y - eye.y, 0.0)
	var la := EarthPower.aim_head(eye, along)
	return along if EarthPower.pick_look(eye, -la.basis.z, [{"rid": 0, "pos": bp, "kind": "ball"}]) == 0 else bp

## (irisspar9) an earth COMBO (EARTH_COMBOS[c.move]): one cast per step, each the HUMAN earth path (EarthCasts.cast with the
## pose table's own snapshots at my feet — the server re-runs EARTH's recogniser on them). Between steps my hands SHOW the next
## pose (the telegraph — and the streamed hands the server's Flick/Hold read) for that step's time.
##   ball:          base → bow-draw (the boulder rises) · Straight (it flies free, ~6.5 m/s)
##   pillar:        base → pillar (it rises) · Straight (a grounded RAIL slide at them)
##   pillar_flick:  base → pillar · Flick (it comes free and floats up by my upper hand) · Straight (free, from the air)
##   wall:          base → wall · Straight (the wall slides at them on its rail)
## A step the server refuses ends the combo (logged: the spar goes on with the next one).
func _earth_release(h: int, c: Dictionary, aim: Vector3) -> void:
	var ec = Net.powers.earth
	var why: String = refusal("earth", int(c.tier))
	if why != "": _drop(h, c); stats.errors += 1; _clog({"ev": "release_refused", "hand": h, "why": why}); return
	var now := _now()
	var feet := _earth_feet()
	ec.calibrate(EARTH_CALIB.x, EARTH_CALIB.y)
	var move := str(c.get("move", "")) if str(c.get("move", "")) != "" else "ball"
	var combo: Array = EARTH_COMBOS[move]
	var k := int(c.get("step", 0))
	if k == 0:
		c.yaw = earth_yaw(rig._pos, aim); c.rid0 = _top_rid(); c.refused0 = int(ec.stats.refused)
	var mv := str(combo[k][0])
	var kind := str(EARTH_COMBO_KIND[move])
	var bp := _my_rock(kind, int(c.get("rid0", -1)))
	var yaw2: float = float(c.yaw)
	if mv in EarthPower.STRUCTURES:                                  # base → the structure's pose (the set's own two steps)
		ec.cast(mv, earth_steps(mv, feet, yaw2))
		_clog({"ev": "earth_" + mv, "hand": h, "feet": rig._arr(feet), "yaw": snappedf(yaw2, 0.001), "combo": move})
	elif mv == "flick":                                              # I LOOK at my rock (the rock rule) and strike the Flick
		if not bp.is_finite(): _earth_abort(h, c, "no %s of mine to flick" % kind); return
		ec.cast("flick", [earth_snap("flick", 0.0, feet, earth_yaw(feet, bp), bp)])
		_clog({"ev": "earth_flick", "hand": h, "rock": rig._arr(bp), "combo": move})
	else:                                                            # the Straight: on the rock I look at
		# (rocklook-1122, Zeke 11-22 17:4x "you … need a way to look at the one you spawned") my Straight acts on the rock I LOOK at,
		# like everyone's: I look at my rock — along my aim when it is in my look cone from there, else straight at it (then it
		# flies along the line from me through it). No rock ⇒ the yaw-only head (PieCastFront picks).
		var look_at := Vector3.INF
		if bp.is_finite():                                           # aim FROM the rock (it flies from where it stands) …
			var y := earth_yaw(bp, aim)
			if absf(wrapf(y - yaw2, -PI, PI)) <= deg_to_rad(30.0): yaw2 = y   # … while it is still in front of me
			look_at = earth_straight_look(feet, yaw2, bp)
		ec.cast("straight", [earth_snap("straight", 0.0, feet, yaw2, look_at)])
	if int(ec.stats.refused) > int(c.get("refused0", 0)) and (not Net.online() or Net.is_server):   # offline/server: the refusal is known now
		_earth_abort(h, c, "server refused my %s" % mv); return
	k += 1
	if k < combo.size():                                             # the next step: show its pose, then cast it
		c.step = k; c.phase = _earth_pose_of(str(combo[k][0])); c.ready_t = now + float(combo[k][1])
		_earth_hands(c.phase, aim)
		return
	_drop(h, c)
	_last_throw[h] = now
	stats.thrown += 1
	stats.earth_combos = int(stats.get("earth_combos", 0)) + 1
	_clog({"ev": "thrown", "element": "earth", "combo": move, "hand": h, "tier": 1, "aim": rig._arr(aim), "yaw": snappedf(yaw2, 0.001), "boulder": rig._arr(bp) if bp.is_finite() else [],
		"kind": kind, "to": int(c.target.get("id", -1))})
	if not spar.is_empty(): spar.thrown = int(spar.thrown) + 1; stats.spar_throws += 1

func _earth_abort(h: int, c: Dictionary, why: String) -> void:
	_drop(h, c); stats.errors += 1; stats.earth_aborts = int(stats.get("earth_aborts", 0)) + 1
	_clog({"ev": "earth_abort", "hand": h, "why": why, "combo": str(c.get("move", ""))})

## the pose my hands show before move mv goes: a structure's own pose, else the move's single pose
func _earth_pose_of(mv: String) -> String:
	var seq: Array = _earth_rec().def.sets[mv].seq
	return str(seq.back().pose)

## the snapshots a person's client sends for move mv (its set's poses, the base EARTH_BASE_DT before the last) at my feet
func earth_steps(mv: String, feet: Vector3, yaw: float) -> Array:
	var seq: Array = _earth_rec().def.sets[mv].seq
	var out := []
	for i in seq.size():
		out.append(earth_snap(str(seq[i].pose), EARTH_BASE_DT * float(seq.size() - 1 - i), feet, yaw, Vector3.INF, str(seq[i].get("match", "")) == "mirrored"))
	return out

## (powers9e-1128, Zeke 11-27 "every power move a player has") ANY earth set a person strikes (data/poses/earth.json: wall,
## pillar, cube, disc, ball, stomp, uppercut, explode, flick, kick, dash, jump, sprint, parry, holds, straight) facing yaw —
## EarthCasts.cast with that set's own snapshots at my feet, the _cast_up a VR earthbender's rig sends; the server re-runs
## EARTH's recogniser, cooldowns, reach, floor checks on them like anyone's. My streamed hands show the last pose.
func earth_move(mv: String, yaw: float) -> Dictionary:
	var ec = Net.powers.get("earth") if Net.powers else null
	if ec == null: return {"ok": false, "error": "no earth module"}
	if not _earth_rec().def.sets.has(mv): return {"ok": false, "error": "earth moves: %s" % " | ".join(_earth_rec().def.sets.keys())}
	ec.calibrate(EARTH_CALIB.x, EARTH_CALIB.y)
	var steps := earth_pose_hands(mv, yaw)
	ec.cast(mv, steps)
	_clog({"ev": "earth_move", "move": mv})
	return {"ok": true, "move": mv, "yaw": snappedf(yaw, 0.001), "steps": steps.size()}

## my streamed hands strike move mv's last pose (a hold's point comes from them) → the set's snapshots
func earth_pose_hands(mv: String, yaw: float) -> Array:
	var steps := earth_steps(mv, _earth_feet(), yaw)
	rig._hands["L"] = (steps.back()[2] as Transform3D).origin; rig._hands["R"] = (steps.back()[3] as Transform3D).origin
	return steps

func _top_rid() -> int:
	var m := -1
	for rid in Net.powers.earth.rocks: m = maxi(m, int(rid))
	return m

## my newest rock of this kind made after rid0 → its position (INF = none)
func _my_rock(kind: String, rid0 := -1) -> Vector3:
	var ec = Net.powers.earth
	var best := -1
	for rid in ec.rocks:
		var r: Dictionary = ec.rocks[rid]
		if int(rid) > rid0 and str(r.get("kind", "")) == kind and int(r.get("owner", -1)) == int(Net.powers.my_key()) and int(rid) > best: best = int(rid)
	return ec.rock_pos(best) if best >= 0 else Vector3.INF

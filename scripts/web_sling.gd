extends Node
## (no class_name: new global classes need an editor re-import — users preload this file as WebSling)
## WEB SLINGING (Zeke 10-25) — the rig-agnostic core. One per local player (desktop player_flat.gd or VR
## power_web_vr.gd own one). Two webs (hand 0 = left, 1 = right).
## research → /data/projects/vr_iris/research/superpowers_websling_2026-10-25.md + web_strength_visuals_2026-10-25.md
##
## ZEKE'S RULES (10-25, second pass — "more realistic"):
##   · a web is SHOT: the strand's tip flies out from the hand (web_tuning.web_speed_mps) to where it will stick (aim assist picks the
##     spot when the shot was fired); it STICKS ONLY IF YOU'RE STILL HOLDING when it arrives ("auto-grabs it as long as the
##     trigger is still down"); let go before that and it never catches — it falls slack and dissipates.
##   · stuck: the rope is a ONE-SIDED DISTANCE CONSTRAINT on the swing point (≈ chest): slack below its length, never
##     longer — predict p' = p + v·dt; if |p' − anchor| > L project p' onto the sphere, v = (proj − p)/dt, then restore
##     the arc speed (only the outward radial part is lost) ⇒ a real pendulum.
##   · THE ROPE IS IN YOUR HAND: moving the hand back toward you along the strand shortens it 1:1 (hand-over-hand), and a
##     fast PULL flings you along it — how hard you pull (the hand's speed back along the strand, relative to your body)
##     sets how fast you go (fling_speed(): a dead zone, then linear, capped for comfort). A web on a loose PROP is a rope
##     between two bodies: the pull (and the rope's tension) is shared by mass — a mug comes to you, a car pulls YOU to it.
##   · let go = the strand comes off and DISSIPATES (falls slack, fades).
##   · a strand has a BREAKING strength (web_tuning.line_strength_n, from real dragline silk — see the research doc): the rope's
##     tension (impulse it applies, smoothed over ~0.15 s like a real line's stretch) beyond it snaps the line.

## SPEC (Zeke + Vale, 10-25 — research/spider_web_vr_technical_spec_zeke_vale_2026-10-25.txt): thresholds come from
## web_tuning.gd; slot 2 = a strand tied to my own TORSO (hands-free); letting go of a stuck strand does NOT dissolve it any
## more — it's handed to WebStrands (web_strands.gd) and hangs from its anchor for 10 s (`released`); a strand that lands
## after you let go hangs the same way; strands FRAY under overload (permanent) and snap with a recoil.

signal attached(hand: int, anchor: Vector3)
signal detached(hand: int)
signal fired(hand: int, from: Vector3, to: Vector3, will_hit: bool)
signal snapped(hand: int)
signal flung(hand: int, speed: float)
signal released(hand: int, info: Dictionary)   ## a stuck strand let go of: {anchor, body, local, len, from, vel, strand_id}
signal landed_loose(hand: int, info: Dictionary)   ## a strand that landed after its trigger came up: hangs loose

const RANGE := 55.0               ## m — a shot reaches this far (and the aim assist looks this far)
const MIN_LEN := 1.5
const ATTACH_SHORTEN := 0.94      ## the rope eases to 94 % of the distance it stuck at ⇒ a gentle tug, not a yank…
const MAX_ATTACH_PULL := 2.0      ## m — …never more than 2 m shorter (a long web would launch you)…
const TUG_SPEED := 3.0            ## m/s — …taken in at this rate
const MAX_PULL_IN := 12.0         ## m/s — the most the rope ever pulls you inward in one step (no spikes)
## (VR-243, 11-09) the full reel speed is no longer a flat 9 m/s: reel_max() = WebTuning.reel_max_for(your body kg, Strength)
const SWING_G := 1.15             ## gravity × while a web holds you (a touch heavier = snappier arcs; research §numbers)
var walk_speed := 3.0              ## m/s — joystick walking on the ground while a web is attached (rigs set it from their avatar's walk — Gait, stride-1105)
const AIR_ACCEL := 4.5            ## m/s² steering (pump) along your input while swinging
const DRAG := 0.004               ## /s air drag on the swing (almost none — momentum is the fun; the cap stops runaway pumping)
const MAX_SPEED := 42.0           ## m/s hard cap
const RELEASE_BOOST := 0.10       ## + this × speed along your travel on release (max 3 m/s)…
const RELEASE_UP := 1.8           ## …and a little hop up (only when you're not already rising fast)
const ASSIST_RINGS := [4.0, 8.0, 13.0, 19.0]      ## cone search (degrees off the aim) when the direct ray misses
const ASSIST_PER_RING := 10
const CLEAR_M := 1.0              ## ground clearance: the bottom of the arc keeps your feet ≥ this off the ground…
const CLEAR_REEL := 12.0          ## …by easing the rope shorter (≤ 12 m/s, never a snap — Spider-Man 2 / Insomniac)
const SWING_H := 1.2              ## the swing point sits this far above the feet (rigs pass it in)
const WALL_PUSH := 1.5            ## m/s² off the wall the web is on, above 8 m/s (Insomniac: keeps you over the street)
const PULL_SPEED := 14.0          ## comfort "pull" mode: no pendulum — the web reels you to it (Far From Home's easy mode)
## THE PULL-FLING + line strength + strand speed: web_tuning.gd (pull_dead/gain/fling_max, line_strength, web_speed)
const PROP_FLING_MAX := 14.0      ## m/s — a pulled PROP never comes at you faster than this (you have to catch it)
const PLAYER_KG := 80.0           ## default body mass (rigs set player_kg from Strength.body_kg)

const TORSO := 2                  ## slot 2: a strand tied to my own torso (thumbstick-click tie-off, hands-free)
var webs := [null, null, null]    ## per slot, ATTACHED: {anchor, len, tug, reel, body, local, normal, arm, peak, tension, damage}
var shots := [null, null, null]   ## per slot, IN FLIGHT: {from, to, dir, dist, travelled, hit, hold}
var stats := {"max_stretch": 0.0, "steps_taut": 0, "shots": 0, "assisted": 0, "missed_release": 0, "snaps": 0, "max_tension": 0.0, "flings": [], "max_damage": 0.0, "ground_dissolved": 0}   ## tests read these
var rig: Node                     ## the player rig (for excludes + the world)
var exclude: Array[RID] = []
var pull_mode := false            ## Settings comfort/web_mode == "pull"
var player_kg := PLAYER_KG
var _ground_y := 0.0
var _ground_t := 0
var _lines: Array = [null, null, null]  ## the live strands (in flight or attached)
const WebTuning := preload("res://scripts/web_tuning.gd")
var T = WebTuning.get_tuning()
var _stroke_end := [-10.0, -10.0, -10.0]
var _fades: Array = []            ## dissipating strands: {mi, from, to, slack, t}
var _headless := DisplayServer.get_name() == "headless"
const WebLook := preload("res://scripts/web_look.gd")

const WEB_DEFAULTS := {"arm": NAN, "peak": 0.0, "tension": 0.0, "stroke": false, "tug": 0.0, "reel": 0.0, "normal": Vector3.ZERO, "damage": 0.0, "strand_id": -1}
func any() -> bool: return webs[0] != null or webs[1] != null or webs[2] != null
func is_on(hand: int) -> bool: return webs[hand] != null
func is_flying(hand: int) -> bool: return shots[hand] != null
func anchor(hand: int): return webs[hand]["anchor"] if webs[hand] != null else null
func rope_len(hand: int) -> float: return float(webs[hand]["len"]) if webs[hand] != null else 0.0
func anchor_body(hand: int): return webs[hand]["body"] if webs[hand] != null else null

## how fast a pull of `pull_mps` (hand speed back along the strand, relative to the headset) flings you (web_tuning.gd)
static func fling_speed(pull_mps: float) -> float:
	return WebTuning.get_tuning().fling_speed(pull_mps)

## Find where a web shot from `origin` toward `dir` would stick. → {pos, assisted, collider, normal} or {}
## safe_from (10-30): a point known to be on MY side of every surface (the chest — the body capsule stands on the floor).
## Zeke 10-29 01:46: "shooting it at the floor it goes THROUGH the ground" — a hand at the floor puts the muzzle (8 cm out
## along the aim) INSIDE or UNDER the floor slab, and a ray that starts inside a solid or below its top face never sees
## it: the strand flew its whole 55 m through the ground. Now: if the reach chest → muzzle crosses a surface, the web
## sticks right there (the hand is in it), and a muzzle inside a solid hits it at once (hit_from_inside).
func find_anchor(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3, body_pos := Vector3.INF, vel := Vector3.ZERO, safe_from := Vector3.INF) -> Dictionary:
	return _on_mover_node(_find_anchor(space, origin, dir, body_pos, vel, safe_from))

## a hit on a KINEMATIC MOVER (crane hook, train, a flying car — city_kit.kin_move) is where its collider was at the last
## physics step; its node (+ cmd_xf, which the anchor rides) is already at this step's pose. Same body-local point,
## expressed at the node's pose — else the anchor starts a step behind (11-01: 0.24 m on a 22 m/s flying car).
static func _on_mover_node(hit: Dictionary) -> Dictionary:
	if hit.is_empty(): return hit
	var col = hit.get("collider")
	if col is AnimatableBody3D and is_instance_valid(col) and (col as Node).has_meta("cmd_xf"):
		var px: Transform3D = PhysicsServer3D.body_get_state((col as CollisionObject3D).get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM)
		hit["pos"] = (col.get_meta("cmd_xf") as Transform3D) * (px.affine_inverse() * (hit.pos as Vector3))
	return hit

func _find_anchor(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3, body_pos := Vector3.INF, vel := Vector3.ZERO, safe_from := Vector3.INF) -> Dictionary:
	dir = dir.normalized()
	if safe_from.is_finite() and safe_from.distance_to(origin) > 0.01:
		var qs := PhysicsRayQueryParameters3D.create(safe_from, origin, Layers.WORLD | Layers.PROPS | Layers.SKY_CAR)
		qs.exclude = exclude; qs.hit_back_faces = false
		var hs := space.intersect_ray(qs)
		if not hs.is_empty() and not is_person(hs.collider):
			return {"pos": hs.position, "assisted": false, "collider": hs.collider, "normal": hs.normal, "through": true}
	var direct := _ray(space, origin, dir)
	if not direct.is_empty(): return {"pos": direct.position, "assisted": false, "collider": direct.collider, "normal": direct.normal}
	var ref := body_pos if body_pos.is_finite() else origin
	var side := dir.cross(Vector3.UP); if side.length() < 0.01: side = dir.cross(Vector3.RIGHT)
	side = side.normalized(); var upish := side.cross(dir).normalized()
	var best := {}; var best_s := -INF
	for deg in ASSIST_RINGS:
		var a := deg_to_rad(deg)
		for k in ASSIST_PER_RING:
			var t := TAU * k / ASSIST_PER_RING
			var d := (dir * cos(a) + (side * cos(t) + upish * sin(t)) * sin(a)).normalized()
			var h := _ray(space, origin, d)
			if h.is_empty() or _is_loose(h.collider): continue    # the ASSIST never picks a loose prop (only a direct hit does)
			var p: Vector3 = h.position
			var above: float = p.y - ref.y
			if above < 0.0: continue                          # an ASSISTED web never goes below you (research §5.2)
			var dist := ref.distance_to(p)
			var ahead: float = (p - ref).normalized().dot(vel.normalized()) if vel.length() > 2.0 else 0.0
			var s: float = -deg * 0.12 + clamp(above, 0.0, 25.0) * 0.08 + ahead * 0.6 + (0.0 if dist > 6.0 else -1.0) + (0.0 if dist < 42.0 else -0.4)
			if s > best_s: best_s = s; best = {"pos": p, "assisted": true, "collider": h.collider, "normal": h.normal}
		if not best.is_empty() and best_s > -1.0: break        # a good one on an inner ring: don't look wider
	return best

func _ray(space: PhysicsDirectSpaceState3D, origin: Vector3, d: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(origin, origin + d * RANGE, Layers.WORLD | Layers.PROPS | Layers.SKY_CAR)   # (+ the flying cars, 11-01)
	q.exclude = exclude; q.hit_back_faces = false
	q.hit_from_inside = true                                  # (10-30) a muzzle inside the floor slab hits the floor, not the void under it
	for _i in 4:                                              # skip people (their bodies are WORLD) — look past them
		var h := space.intersect_ray(q)
		if h.is_empty(): return {}
		if not is_person(h.collider):
			if (h.normal as Vector3).length() < 0.5: h["normal"] = -d.normalized()     # (inside: Jolt reports no normal)
			return h
		var ex: Array[RID] = q.exclude.duplicate(); ex.append(h.collider.get_rid()); q.exclude = ex
	return {}

static func _is_loose(c) -> bool:
	return c is RigidBody3D and "prop_id" in c

static func is_person(c) -> bool:
	var n: Node = c as Node
	for _i in 6:
		if n == null: return false
		if n.has_method("push_pose") or n.is_in_group("remote_hand") or n.get("rig_kind") != null: return true
		n = n.get_parent()
	return false

## FIRE a strand from `origin` along `dir`: it flies out and sticks on arrival IF still held (hold(hand, false) before
## then = it never catches). body_pos = the swing point (chest). → the predicted stick point ({} = it will miss).
func fire(hand: int, space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3, body_pos: Vector3, vel := Vector3.ZERO, safe_from := Vector3.INF) -> Dictionary:
	if webs[hand] != null: _detach(hand)
	var hit := find_anchor(space, origin, dir, body_pos, vel, safe_from)
	stats.shots += 1
	if not hit.is_empty() and hit.assisted: stats.assisted += 1
	var to: Vector3 = hit.pos if not hit.is_empty() else origin + dir.normalized() * RANGE
	var col: Node3D = hit.get("collider") as Node3D
	var loc: Vector3 = (body_xf(col).affine_inverse() * to) if col else to
	shots[hand] = {"from": origin, "to": to, "dir": (to - origin).normalized(), "dist": origin.distance_to(to), "travelled": 0.0,
		"hit": hit, "hold": true, "local": loc}
	fired.emit(hand, origin, to, not hit.is_empty())
	return hit

## the trigger / button for that hand: true = still holding, false = let go (a strand still in flight won't catch)
func hold(hand: int, on: bool) -> void:
	if shots[hand] != null: shots[hand]["hold"] = on

## advance strands in flight (call EVERY physics step, webbed or not). hand_pos = where each strand leaves from now,
## body_pos = the swing point now (the rope's length is measured from here when one arrives).
func step_shots(dt: float, hand_pos: Array, body_pos: Vector3) -> void:
	for h in shots.size():
		var s = shots[h]
		if s == null: continue
		var col = s.hit.get("collider") if not s.hit.is_empty() else null
		if col != null and is_instance_valid(col): s["to"] = body_xf(col) * (s["local"] as Vector3)   # rides a moving target
		s["travelled"] = float(s["travelled"]) + float(T.web_speed_mps) * dt
		if h < hand_pos.size(): s["from"] = hand_pos[h]
		var d_now: float = (s["from"] as Vector3).distance_to(s["to"])
		if float(s["travelled"]) >= d_now:
			shots[h] = null
			if s.hit.is_empty() or (col != null and not is_instance_valid(col)):
				_fade_out(h, s["from"], s["to"], 1.5)                    # flew out its whole length: nothing there
			elif not s["hold"]:                                          # let go before it landed: it sticks to the world, not to me —
				stats.missed_release += 1                                  # a loose strand hanging from where it landed (10 s)
				if can_hang(s["to"], s.hit.get("normal", Vector3.ZERO), s["from"]):
					landed_loose.emit(h, {"anchor": s["to"], "body": col, "local": s["local"], "len": d_now, "from": s["from"], "vel": Vector3.ZERO})
				else: stats.ground_dissolved += 1; _fade_out(h, s["from"], s["to"], 0.7, (s["to"] as Vector3).y + 0.005)      # (10-30) on the floor: nothing to hang from
			else:
				var hit: Dictionary = s.hit.duplicate(); hit["pos"] = s["to"]
				_attach(h, hit, body_pos)

func _tip(s: Dictionary) -> Vector3:
	var from: Vector3 = s["from"]; var to: Vector3 = s["to"]
	return from + (to - from).normalized() * min(float(s["travelled"]), from.distance_to(to))

## instant shot (tests / the pendulum checks): stick now. → the anchor dict, or {} (missed)
func shoot(hand: int, space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3, body_pos: Vector3, vel := Vector3.ZERO) -> Dictionary:
	var hit := find_anchor(space, origin, dir, body_pos, vel)
	stats.shots += 1
	if hit.is_empty(): return {}
	if hit.assisted: stats.assisted += 1
	shots[hand] = null
	_attach(hand, hit, body_pos)
	return hit

func _attach(hand: int, hit: Dictionary, body_pos: Vector3) -> void:
	var d: float = body_pos.distance_to(hit.pos)
	var L: float = max(MIN_LEN, d)
	var tug: float = d - max(MIN_LEN, max(d * ATTACH_SHORTEN, d - MAX_ATTACH_PULL))
	var col: Node3D = hit.collider as Node3D
	if _is_loose(col):
		tug = 0.0                                                         # a prop isn't a perch: no tug
	if _on_floor or _rig_on_floor():
		tug = 0.0                                                         # ★ standing (Zeke 10-29: "standing on the ground the web pendulum
		                                                                  #   wants to pull you in"): a strand shot from the ground attaches
		                                                                  #   STRAIGHT at the exact distance — zero slack, NO pull; walk toward
		                                                                  #   it and it sags (one-sided rope), reel to pull
		Props.claim_now(col)                                              # online: simulate it here so the rope can pull it
	webs[hand] = {"anchor": hit.pos, "len": L, "tug": tug, "reel": 0.0, "body": col, "local": body_xf(col).affine_inverse() * hit.pos if col else hit.pos,
		"normal": hit.get("normal", Vector3.ZERO), "arm": NAN, "peak": 0.0, "tension": 0.0, "stroke": false, "damage": 0.0, "strand_id": -1}
	attached.emit(hand, hit.pos)

## take hold of a strand that already exists (a hanging loose strand, or a strand tied to my torso): no tug, no flight.
## body_pos = my swing point now; len = the rope from the anchor to my swing point; damage carries over (never heals)
func attach_existing(hand: int, anchor_pos: Vector3, body: Node3D, local: Vector3, body_pos: Vector3, strand_id := -1, damage := 0.0, len := -1.0) -> void:
	shots[hand] = null
	webs[hand] = {"anchor": anchor_pos, "len": max(MIN_LEN * 0.5, len if len > 0.0 else body_pos.distance_to(anchor_pos)), "tug": 0.0, "reel": 0.0,
		"body": body, "local": local, "normal": Vector3.ZERO, "arm": NAN, "peak": 0.0, "tension": 0.0, "stroke": false, "damage": damage, "strand_id": strand_id}
	attached.emit(hand, anchor_pos)

## let go: keeps the momentum, adds the fling when it was the LAST web holding you. The strand is handed on (`released`)
## and hangs from its anchor (spec §4: 10 s, anyone can grab it). → new velocity
func release(hand: int, v: Vector3, hand_pos := Vector3.INF) -> Vector3:
	if shots[hand] != null: hold(hand, false)
	if webs[hand] == null: return v
	var w = webs[hand]
	webs[hand] = null
	if _lines[hand] != null: _lines[hand].visible = false
	var from: Vector3 = hand_pos if hand_pos.is_finite() else _line_from[hand]
	if can_hang(w["anchor"], w.get("normal", Vector3.ZERO), from):
		released.emit(hand, {"anchor": w["anchor"], "body": w["body"], "local": w["local"], "len": float(w["len"]),
			"from": from, "vel": v, "strand_id": int(w.get("strand_id", -1)), "damage": float(w.get("damage", 0.0)), "normal": w.get("normal", Vector3.ZERO)})
	else:
		stats.ground_dissolved += 1; _fade_out(hand, from, w["anchor"], 0.7, floor_of(w))
	detached.emit(hand)
	if any() or v.length() < 4.0: return v
	var fwd := v.normalized()
	v += fwd * min(v.length() * RELEASE_BOOST, 3.0)
	if v.y < 6.0: v.y += RELEASE_UP
	return v.limit_length(MAX_SPEED)

func release_all(v: Vector3) -> Vector3:
	for h in webs.size():
		if shots[h] != null: shots[h] = null
		if webs[h] != null: v = release(h, v)
	return v

## (10-30, Zeke 10-29 01:46: "peeling it off [the ground] it's ALL STICKY") a let-go strand HANGS from its anchor for 10 s
## and any grip within 14 cm grabs it again (spec §4/§7) — but one stuck to a FLOOR (an upward-facing surface, below the
## hand that lets go) can't hang: it lay across the ground at his feet and every reach down to peel it re-caught his hand.
## Those dissolve instead. (normal ZERO = unknown, e.g. a grabbed hanging strand: it hangs again as before.)
static func can_hang(anchor: Vector3, normal: Vector3, from: Vector3) -> bool:
	if normal.length() < 0.5 or not from.is_finite(): return true
	return not (normal.normalized().y > 0.7 and from.y > anchor.y - 0.5)     # (a hand just under it = through the floor: still the floor)

## drop a web with no fling (a gate teleport, a power change, a snap)
func _detach(hand: int) -> void:
	var w = webs[hand]
	if w == null: return
	webs[hand] = null
	if _lines[hand] != null and _lines[hand].visible: _fade_out(hand, _line_from[hand], w["anchor"], 0.7, floor_of(w))
	detached.emit(hand)

## YOUR full reel speed (m/s, in and out): scales with your body weight + Strength (Zeke 11-09, VR-243 — web_tuning.reel_max_for)
## body = Strength.body_kg(rig) (your entered weight, else the avatar's physique); strength = the Strength setting × tiredness.
## No rig (bare tests) ⇒ player_kg at Strength 1.
func reel_max() -> float:
	if rig != null and is_instance_valid(rig):
		return float(T.reel_max_for(Strength.body_kg(rig), float(Settings.get_value("profile", "strength")) * Strength.fatigue_k(rig)))
	return float(T.reel_max_for(player_kg, 1.0))

## reel: rate −1 (out) … +1 (in) × reel_max() (desktop wheel / tests)
func set_reel(hand: int, rate: float) -> void:
	if webs[hand] != null: webs[hand]["reel"] = clamp(rate, -1.0, 1.0) * reel_max()

## reel at m/s (+ in, − out) — the VR thumbstick through WebTuning.reel_rate()
func set_reel_mps(hand: int, mps: float) -> void:
	if webs[hand] != null: webs[hand]["reel"] = mps

## THE HAND ON THE ROPE (VR): hand_pos = that hand in the world, hand_vel = its velocity RELATIVE TO MY BODY (world
## axes), p = the swing point, v = my velocity. Pulling the hand back shortens the rope 1:1; a fast pull flings me (or
## the prop on the other end) along it. → the new velocity.
func pull(hand: int, hand_pos: Vector3, hand_vel: Vector3, p: Vector3, v: Vector3) -> Vector3:
	var w = webs[hand]
	if w == null: return v
	var a: Vector3 = w["anchor"]
	var u := (a - p).normalized()
	var arm := (hand_pos - p).dot(u)                                     # how far out along the strand the hand is
	if not is_nan(float(w["arm"])):
		w["len"] = clamp(float(w["len"]) + (arm - float(w["arm"])), MIN_LEN, RANGE * 1.05)    # hand-over-hand
	w["arm"] = arm
	var s := -hand_vel.dot((a - hand_pos).normalized())                  # + = pulling back along the strand
	var now := Time.get_ticks_msec() / 1000.0
	if s > float(T.pull_dead_mps) and (w["stroke"] or now - float(_stroke_end[hand]) > float(T.pull_cooldown_s)):
		w["stroke"] = true
		w["peak"] = max(float(w["peak"]), s)
		v = _fling(hand, fling_speed(float(w["peak"])), p, v)
	elif s < float(T.pull_end_mps) and w["stroke"]:
		w["stroke"] = false; _stroke_end[hand] = now
		stats.flings.append([snappedf(float(w["peak"]), 0.01), snappedf(fling_speed(float(w["peak"])), 0.01)])
		flung.emit(hand, fling_speed(float(w["peak"])))
		w["peak"] = 0.0
	return v

## desktop: one yank of strength 0..1 (Shift held and let go) = a pull of 1–4 m/s
func yank(hand: int, strength: float, p: Vector3, v: Vector3) -> Vector3:
	if webs[hand] == null: return v
	var s: float = float(T.pull_dead_mps) + 0.2 + clamp(strength, 0.0, 1.0) * 3.2
	stats.flings.append([snappedf(s, 0.01), snappedf(fling_speed(s), 0.01)])
	flung.emit(hand, fling_speed(s))
	return _fling(hand, fling_speed(s), p, v)

## make my closing speed along the strand at least `target` (a prop on the other end shares it by mass)
func _fling(hand: int, target: float, p: Vector3, v: Vector3) -> Vector3:
	var w = webs[hand]
	if target <= 0.0 or w == null: return v
	var a: Vector3 = w["anchor"]
	var u := (a - p).normalized()
	var b = _dyn_body(w)
	var vo: Vector3 = _anchor_vel(w, b)
	var closing := (v - vo).dot(u)
	if b and not b.has_meta("slew_axis"): target = min(target, PROP_FLING_MAX * (1.0 + b.mass / player_kg))
	if closing >= target: return v
	var dv := target - closing
	if b and b.has_meta("slew_axis"):
		var ms := _slew_mass(b, a, u)
		v += u * dv * (ms / (ms + player_kg))
		_slew_kick(b, a, -u * dv * (ms / (ms + player_kg)) * player_kg)     # the rope pulls the jib toward me
	elif b:
		var mo: float = b.mass
		v += u * dv * (mo / (mo + player_kg))
		b.linear_velocity -= PhysSafe.vel(u * dv * (player_kg / (mo + player_kg)), "web_sling.gd:_fling")
		b.sleeping = false
	else: v += u * dv
	return v.limit_length(MAX_SPEED)

## the anchor body if it's a loose prop I simulate (two-body rope), else null
func _dyn_body(w) -> RigidBody3D:
	var b = w["body"]
	if b == null or not is_instance_valid(b) or not (b is RigidBody3D) or (b as RigidBody3D).freeze: return null
	return b

## One physics step while any web is on. p = the swing point now (chest), v = velocity, g = gravity vector,
## steer = desired horizontal direction × [0..1] (stick / WASD). Returns the new velocity (move with it this step).
var _on_floor := false              ## the rig was on the ground at the last step (attach: no tug from the ground)
func _rig_on_floor() -> bool:
	if rig == null: return false
	var b = rig.get("body")
	if b != null and b.get("on_ground") != null: return bool(b.on_ground)          # VR: XR Tools PlayerBody
	if rig.has_method("is_on_floor"): return rig.is_on_floor()                      # desktop CharacterBody3D
	return false
func step(p: Vector3, v: Vector3, dt: float, g: Vector3, steer: Vector3, on_floor: bool) -> Vector3:
	_on_floor = on_floor
	if dt <= 0.0: return v
	_follow_anchors()
	if not any(): return v
	v += g * (SWING_G if not on_floor else 1.0) * dt
	if steer.length() > 0.01 and not on_floor: v += steer.limit_length(1.0) * AIR_ACCEL * dt
	elif steer.length() > 0.01 and on_floor:                       # ON THE GROUND the stick WALKS (Zeke 10-29: with a slack web he could only
		var want := steer.limit_length(1.0) * walk_speed            #  walk in real life, never with the joystick) — the rope below still pulls when taut
		v.x = want.x; v.z = want.z
	v *= 1.0 - DRAG * dt
	var spd := v.length()
	_ground_t -= 1
	if _ground_t <= 0 and rig and rig.is_inside_tree():               # what's under me (6× a second is plenty)
		_ground_t = 15
		var q := PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 120.0, Layers.WORLD); q.exclude = exclude
		var gh := (rig as Node3D).get_world_3d().direct_space_state.intersect_ray(q)
		_ground_y = gh.position.y if not gh.is_empty() else -INF
	for h in webs.size():
		var w = webs[h]
		if w == null: continue
		for k in WEB_DEFAULTS: if not w.has(k): w[k] = WEB_DEFAULTS[k]      # (a web made by hand — tests)
		var r: float = float(w["reel"])
		if float(w["tug"]) > 0.0:                                    # the attach tug, eased in
			var dl: float = min(float(w["tug"]), TUG_SPEED * dt)
			w["tug"] = float(w["tug"]) - dl; w["len"] = max(MIN_LEN, float(w["len"]) - dl)
		if pull_mode: w["len"] = max(MIN_LEN, float(w["len"]) - PULL_SPEED * dt)
		elif r != 0.0:
			w["len"] = clamp(float(w["len"]) - r * dt, MIN_LEN, RANGE * 1.05)
		var a: Vector3 = w["anchor"]
		# ground clearance: if the bottom of this arc would put my feet under CLEAR_M, ease the rope in
		var low_ok: float = _ground_y + SWING_H + CLEAR_M
		# (not while I'm PAYING OUT to lower myself, nor hanging slowly — Zeke 10-29 "stick down should give me extra web": the
		#  clearance rule reeled it straight back in at 12 m/s, so letting out never worked near the ground)
		# (nor on a FLYING CAR, 11-01: it carries you — coming down onto a roof it reeled the rope in at 12 m/s round a rider still
		#  swinging at 15–20 m/s and snapped the strand at touchdown; over tall roofs it pumped the swing. You settle on the roof.)
		var on_car: bool = w["body"] != null and is_instance_valid(w["body"]) and (w["body"] as Node).has_meta("flycar")
		if not on_floor and r >= 0.0 and spd > 4.0 and a.y - float(w["len"]) < low_ok and a.y > low_ok + MIN_LEN and v.y < 0.0 and _dyn_body(w) == null and not on_car:
			w["len"] = max(a.y - low_ok, float(w["len"]) - CLEAR_REEL * dt)
		# never shorten faster than the rope can pull me in this step (else it would sit stretched)
		w["len"] = max(float(w["len"]), p.distance_to(a) - MAX_PULL_IN * dt * 0.9)
		# off the wall: a web on a building face pushes you gently out over the street at speed
		var nrm: Vector3 = w.get("normal", Vector3.ZERO); nrm.y = 0.0
		if spd > 8.0 and nrm.length() > 0.7 and not on_floor and _dyn_body(w) == null: v += nrm.normalized() * WALL_PUSH * dt
	var imp := [0.0, 0.0, 0.0]
	for _it in 2:                                          # two webs: a couple of passes settle both
		for h in webs.size():
			if webs[h] != null:
				var v0 := v
				v = _constrain(h, p, v, dt)
				imp[h] += (v - v0).length() * player_kg
	for h in webs.size():                                  # the line's tension (smoothed) vs its strength — it FRAYS, then snaps
		var w = webs[h]
		if w == null: continue
		var f_now: float = imp[h] / dt
		w["tension"] = lerp(float(w["tension"]), f_now, clamp(dt / float(T.line_tau_s), 0.0, 1.0))
		stats.max_tension = max(stats.max_tension, float(w["tension"]))
		var strength: float = float(T.line_strength_n) * (1.0 - float(w["damage"]))
		var load: float = float(w["tension"]) / max(strength, 1.0)
		if load > float(T.fray_start):                     # overload frays it for good (spec §3: no self-healing)
			w["damage"] = min(1.0, float(w["damage"]) + float(T.fray_rate) * dt * (load - float(T.fray_start)) / (1.0 - float(T.fray_start)))
			stats.max_damage = max(float(stats.get("max_damage", 0.0)), float(w["damage"]))
		if float(w["tension"]) > strength:
			stats.snaps += 1
			_snap(h); snapped.emit(h)
	return v.limit_length(MAX_SPEED)

## a strand broke: the two ends RECOIL (spring back toward their anchors) and fade
func _snap(h: int) -> void:
	var w = webs[h]
	if w == null: return
	webs[h] = null
	if _lines[h] != null: _lines[h].visible = false
	if not _headless and is_inside_tree():
		var a: Vector3 = w["anchor"]; var f: Vector3 = _line_from[h]; var mid := (a + f) * 0.5
		_fades.append({"mi": WebLook.make_strand(self), "from": a, "to": mid, "t": 0.0, "life": 0.5, "recoil": a})
		_fades.append({"mi": WebLook.make_strand(self), "from": f, "to": mid, "t": 0.0, "life": 0.5, "recoil": f})
	detached.emit(h)

func _constrain(h: int, p: Vector3, v: Vector3, dt: float) -> Vector3:
	var w = webs[h]
	var a: Vector3 = w["anchor"]; var L: float = float(w["len"])
	var b := _dyn_body(w)
	var vo: Vector3 = _anchor_vel(w, b)
	var r := p - a; var d := r.length()
	if d < 0.001: return v
	var n := r / d
	var stretch := d - L
	if stretch > stats.max_stretch: stats.max_stretch = stretch
	var vr := v - vo                                         # relative to the other end
	var p2 := p + vr * dt
	var r2 := p2 - a; var d2 := r2.length()
	if d2 <= L: return v                                    # slack: the rope does nothing
	stats.steps_taut += 1
	var keep_t := (vr - n * vr.dot(n)).length()             # the swing's speed along the arc (survives the rope)
	var proj := a + r2 / d2 * L                             # where the rope lets me be
	var vn := (proj - p) / dt
	var vn_r := vn.dot(n); var vn_t := vn - n * vn_r
	if keep_t > 0.5 and vn_t.length() > 0.001: vn_t = vn_t.normalized() * keep_t     # projection bleeds speed: give it back
	vn_r = max(vn_r, -MAX_PULL_IN)                          # inward pull (stretched / reeling) never spikes
	var vr_new := vn_t + n * vn_r
	if b == null: return vr_new + vo
	# two bodies: the change splits by mass (momentum kept) — only the radial part reaches the prop
	var dvr := vr_new - vr
	if b.has_meta("slew_axis"):                             # a slewing crane: its point mass is I/lever², the kick is a TURN
		var ms := _slew_mass(b, a, n)
		var sm: float = ms / (ms + player_kg)
		var dvn := n * dvr.dot(n)
		_slew_kick(b, a, -dvn * sm * player_kg)
		return v + (dvr - dvn) + dvn * sm
	var mo: float = b.mass
	var share_me: float = mo / (mo + player_kg)
	var dv_rad := n * dvr.dot(n)
	b.linear_velocity -= PhysSafe.vel(dv_rad * (1.0 - share_me), "web_sling.gd:_constrain")
	b.sleeping = false
	return v + (dvr - dv_rad) + dv_rad * share_me

## (vehfix-1105) after the body's move_and_slide (v0 = the velocity it moved with): a FLYING CAR's hull is solid to
## bodies since vehicles-1105, and the engine slides you off it in the WORLD frame — touching the rear face of a car
## doing 20 m/s took 20 m/s off a rider who was moving WITH it, and next tick the rope (which works relative to the
## car) put it all back: an impulse of ~70 kN for a tick, and the strand snapped at ~1 kN of real load (city_big CB14a,
## normal box load). The contact is redone RELATIVE to the hull (its commanded motion this tick, at the contact
## point): only closing speed INTO the car is removed, the car's own speed stays.
static func hull_slide(cb: CharacterBody3D, v0: Vector3, v1: Vector3) -> Vector3:
	var out := v1
	for i in cb.get_slide_collision_count():
		var c := cb.get_slide_collision(i)
		var o = c.get_collider()
		if not (o is Node3D) or not (o as Node).has_meta("flycar") or not (o as Node).has_meta("prev_cmd"): continue
		var dt := cb.get_physics_process_delta_time()
		if dt <= 0.0: continue
		var cp: Vector3 = c.get_position(); var nrm: Vector3 = c.get_normal()
		var prev: Transform3D = (o as Node).get_meta("prev_cmd")
		var vb: Vector3 = (body_xf(o) * (prev.affine_inverse() * cp) - cp) / dt     # the hull's velocity at the contact
		if not vb.is_finite() or vb.length() > 120.0: continue
		if out == v1 and (v0 - vb).dot(nrm) < 0.0: out = v0                       # undo the world-frame slide …
		var rn: float = (out - vb).dot(nrm)
		if rn < 0.0: out -= nrm * rn                                               # … and slide relative to the car
	return out

## where something a web is on IS this step: a kinematic mover's commanded pose (city_kit.kin_move "cmd_xf"), else its node
static func body_xf(b: Node3D) -> Transform3D:
	return b.get_meta("cmd_xf") if b.has_meta("cmd_xf") else b.global_transform

## webs on something that moves (a door, a lift, a prop, a CRANE HOOK, the TRAIN): the anchor rides it.
## (Zeke 10-29 big city: the moving crane / train / ferris wheel are AnimatableBody3D — a StaticBody3D subclass, so the
##  old `not StaticBody3D` test froze the anchor in the air while the hook moved on. A kinematic anchor's own velocity
##  (finite difference) is kept in w.avel: the rope works RELATIVE to it, so the hook carries you instead of only
##  dragging you at the pull-in cap.)
func _follow_anchors() -> void:
	var dt := get_physics_process_delta_time()
	for h in webs.size():
		var w = webs[h]
		if w == null: continue
		var b = w["body"]
		if b != null and is_instance_valid(b) and (not (b is StaticBody3D) or b is AnimatableBody3D):
			var bx: Transform3D = b.get_meta("cmd_xf") if b.has_meta("cmd_xf") else (b as Node3D).global_transform   # (a mover's commanded pose, city_kit.kin_move)
			var na: Vector3 = bx * (w["local"] as Vector3)
			if b is AnimatableBody3D and dt > 0.0: w["avel"] = (na - (w["anchor"] as Vector3)) / dt
			w["anchor"] = na
		elif b != null and not is_instance_valid(b):
			_detach(h)                                       # what it was stuck to is gone

## the anchor's velocity: a loose prop's (two-body rope), a kinematic mover's (avel), a SLEWING body's point velocity
## (ω × r about its pivot — the reactive cranes, city_movers.gd SlewJib), else still
func _anchor_vel(w, b: RigidBody3D) -> Vector3:
	if b != null:
		if b.has_meta("slew_axis"): return b.angular_velocity.cross((w["anchor"] as Vector3) - (b.get_meta("slew_pivot") as Vector3))
		return b.linear_velocity
	return w.get("avel", Vector3.ZERO)

## a SLEWING body (a crane jib on a vertical hinge): its effective mass along n at the anchor = I_axis / lever²
func _slew_mass(b: RigidBody3D, a: Vector3, n: Vector3) -> float:
	var axis: Vector3 = b.get_meta("slew_axis"); var r: Vector3 = a - (b.get_meta("slew_pivot") as Vector3)
	var lever: float = r.cross(n).dot(axis)
	return float(b.get_meta("slew_inertia")) / max(lever * lever, 1e-4)

## give a slewing body the rope's impulse J (world, at the anchor) as a turn about its axis
func _slew_kick(b: RigidBody3D, a: Vector3, J: Vector3) -> void:
	var axis: Vector3 = b.get_meta("slew_axis"); var r: Vector3 = a - (b.get_meta("slew_pivot") as Vector3)
	var dw: float = r.cross(J).dot(axis) / float(b.get_meta("slew_inertia"))
	b.angular_velocity += PhysSafe.vel(axis * dw, "web_sling.gd:_slew_kick")
	b.sleeping = false
	if b.has_method("web_kick"): b.web_kick(dw)

## ---------- looks: braided, sagging strands from the hand (web_look.gd) ----------
var _line_from := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _t := 0.0
func draw(hand_pos: Array, delta := 0.0) -> void:
	if delta <= 0.0: delta = get_process_delta_time()
	_t += delta
	for h in webs.size():
		if h >= hand_pos.size(): continue
		_line_from[h] = hand_pos[h]
		var from: Vector3 = hand_pos[h]
		if webs[h] != null:
			if _lines[h] == null: _lines[h] = WebLook.make_strand(self)
			var a: Vector3 = webs[h]["anchor"]
			# slack = rope (from the hand) longer than the gap: chest-rope length minus the chest→hand reach
			var slack: float = max(0.0, float(webs[h]["len"]) - (_body_p.distance_to(a) if _body_p.is_finite() else from.distance_to(a)))
			var fy := floor_of(webs[h])
			WebLook.update_strand(_lines[h], from, a, slack, 1.0, 0.0, fy)
			drawn_low[h] = WebLook.lowest_y(from, a, slack, fy)
		elif shots[h] != null:
			if _lines[h] == null: _lines[h] = WebLook.make_strand(self)
			WebLook.update_strand(_lines[h], from, _tip(shots[h]), 0.0, 0.9)
		elif _lines[h] != null: _lines[h].visible = false
	for i in range(_fades.size() - 1, -1, -1):
		var f: Dictionary = _fades[i]
		f.t = float(f.t) + delta
		var k: float = float(f.t) / float(f.life)
		if k >= 1.0 or not is_instance_valid(f.mi):
			if is_instance_valid(f.mi): f.mi.queue_free()
			_fades.remove_at(i); continue
		if f.has("recoil"):                                                       # a snapped end whips back to its anchor
			WebLook.update_strand(f.mi, f.recoil, (f.to as Vector3).lerp(f.recoil, k), 0.3 * k, 1.0 - k, _t * 6.0)
			continue
		var fy: float = float(f.get("floor", -INF))
		var to: Vector3 = (f.to as Vector3) + Vector3.DOWN * 2.0 * k * k        # the loose end drops…
		if to.y < fy: to.y = fy                                                  # (…onto the floor, not through it — 10-30)
		WebLook.update_strand(f.mi, f.from, to, (f.from as Vector3).distance_to(f.to) * 0.25 * k, 0.9 * (1.0 - k), _t * 3.0, fy)   # …goes slack + fades
var _body_p := Vector3.INF                ## the swing point (rigs set it each frame — draws the slack right)
func set_body_point(p: Vector3) -> void: _body_p = p

func _fade_out(_h: int, from: Vector3, to: Vector3, life: float, floor_y := -INF) -> void:
	if _headless or not is_inside_tree(): return
	_fades.append({"mi": WebLook.make_strand(self), "from": from, "to": to, "t": 0.0, "life": life, "floor": floor_y})

## (10-30) the floor a strand's slack lies on: its anchor's height when it's stuck to an upward-facing surface, else none
var drawn_low := [INF, INF, INF]          ## (tests) the lowest point of each attached strand as drawn last frame
static func floor_of(w: Dictionary) -> float:
	var n: Vector3 = w.get("normal", Vector3.ZERO)
	return (w["anchor"] as Vector3).y + 0.005 if n.length() > 0.5 and n.normalized().y > 0.7 else -INF

func fading_count() -> int: return _fades.size()

## (others' webs, powers.gd) — kept for older callers: a strand node + placing it taut
static func make_line(parent: Node) -> MeshInstance3D:
	return WebLook.make_strand(parent)

static func place_line(mi: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	WebLook.update_strand(mi, from, to, 0.0, 1.0)

extends RefCounted
## SWIMMING (water-1105, docket W9 — Zeke 11-04: in the river "you just sink"). One model for the desktop player
## (player_flat.gd) and the VR body (movement_swim.gd), so both float, stroke, dive and drift the same way.
##
##  FLOAT   once the water is up to your neck (eyes < ENTER_EYE above it) you stop walking the bottom and float: a damped
##          spring holds your eyes FLOAT_EYE above the surface (head out, like treading water), riding the waves.
##  SWIM    the water carries you (the river's current) and you move RELATIVE to it: thrust − drag, terminal ≈ 1.8 m/s
##          from steering, ≈ 1.3 m/s from a steady real-effort stroke (a recreational freestyle is 1–1.5 m/s; a strong
##          swimmer sprints ~2), MAX_SPEED with hard strokes. (batch3body-1107, Zeke deploy 1 23:01–23:13: strokes AND the
##          stick were "very slow — I would have moved faster in real life": stroke 0.75 → 1.2 m/s, stick 1.5 → 1.8 m/s)
##          VR: real ARM STROKES — each hand under water pushes you opposite to how it moves through the water, with the
##          drag of a paddle: full when the palm faces the motion, ~20 % edge-on (feather it on the way back, like a real
##          stroke — no button). The left stick still swims (comfort), along where you look. Desktop: WASD along the camera
##          (look down + W = dive), Space up, C / Ctrl down.
##  DIVE    "down" (or a stroke pushing water UP) lowers the float target; let go and you rise back (buoyancy ~0.6 m/s).
##  OUT     touch the bottom where it's shallow enough to stand (eyes > EXIT_EYE above the water, feet on the floor)
##          and you're walking again — the river's banks are walkable slopes, so you just swim to the side and walk out.
##  WADE    water above the knees slows walking (WADE_MIN at waist depth): drag on the legs.
## Pure maths (+ one water lookup), so the unit suite checks it without the game.

const ENTER_EYE := 0.35          ## eyes this close above the surface (neck-deep) ⇒ float
const EXIT_EYE := 0.55           ## standing on the bottom with the eyes this far above ⇒ walk again (hysteresis)
const FLOAT_EYE := 0.12          ## where floating holds the eyes (head out)
const K := 14.0                  ## 1/s² — the float spring (≈ 0.6 s bob)
const C := 5.0                   ## 1/s  — its damping
const DRAG := 1.6                ## 1/s  — water drag on the swim speed (relative to the water)
const STEER_ACC := 2.9           ## m/s² — stick / keys thrust (terminal STEER_ACC / DRAG = 1.8 m/s; 11-06: 2.4 = 1.5 felt slow)
const STROKE_K := 2.4            ## 1/s  — a hand's paddle: body accel = −STROKE_K × the hand's speed through the water
                                 ##        (11-06: 1.4 ⇒ a steady stroke swam 0.75 m/s — "very slow"; 2.4 ⇒ ~1.2 m/s)
const STROKE_MIN := 0.25         ## m/s  — slower hand motion is drift, not a stroke
const EDGE_ON := 0.2             ## a feathered (edge-on) hand pushes this much of a flat palm
const MAX_SPEED := 2.5          ## m/s — hard strokes (a fast swimmer's sprint ~2–2.3)
const RISE := 0.6                ## m/s  — how fast the float target comes back up
const DIVE_SPEED := 1.1          ## m/s  — holding "down"
const WADE_MIN := 0.55

var active := false
var dive := 0.0                  ## m the float target is under the surface
var swim_v := Vector3.ZERO       ## my velocity relative to the water
var info := {}                   ## the water here: {surf, bed, flow} ({} = none)
var wade := 1.0                  ## walking speed multiplier while wading
var last_thrust := Vector3.ZERO  ## (tests/haptics) the stroke thrust of the last step
var _fresh := false
const WBend := preload("res://scripts/water_bend.gd")
var speed_k := 1.0               ## (8B DK-D8-37) × the swim thrust + top speed: water users 2×, strong players more (water_bend.swim_k)

## (8B DK-D8-37) my own speed_k: my power + my strength (strength.gd fresh_factor) — the callers set swim.speed_k with it
static func my_speed_k(player) -> float:
	var pw: String = Net.powers.mine() if Net.get("powers") != null and Net.powers.has_method("mine") else ""
	var sk := 1.0
	if player != null and is_instance_valid(player): sk = float(Strength.fresh_factor(player))
	return WBend.swim_k(pw, sk)

## the water body with swimming at world point p (the river), or null
static func water_at(p: Vector3) -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null: return {}
	for b in tree.get_nodes_in_group("water_body"):
		if b.has_method("water_info"):
			var w: Dictionary = b.water_info(p)
			if not w.is_empty(): return w
	return {}

## decide float / walk for this tick (feet = the body's bottom, eye_y = the eyes' height); true = swimming
func update(feet: Vector3, eye_y: float, on_floor: bool, w = null) -> bool:
	info = water_at(feet) if w == null else w
	if info.is_empty():
		active = false; wade = 1.0; return false
	var surf: float = info.surf
	var eye_above := eye_y - surf
	var leg := clampf((surf - feet.y) / maxf(eye_y - feet.y, 0.5), 0.0, 1.0)   # how much of me is under (0 dry … 1 at the eyes)
	wade = lerpf(1.0, WADE_MIN, smoothstep(0.25, 0.6, leg))
	if not active and eye_above < ENTER_EYE and surf - feet.y > 0.6:
		active = true; _fresh = true; dive = maxf(0.0, FLOAT_EYE - eye_above) if eye_above < 0.0 else 0.0
	elif active and on_floor and eye_above > EXIT_EYE:
		active = false; dive = 0.0
	if not active: swim_v = Vector3.ZERO
	return active

## the push of my strokes (world m/s²). hands: [{v: hand velocity through the water (world, NOT counting my body's own
## motion), n: the palm's normal, wet: under the surface}]
static func stroke_thrust(hands: Array) -> Vector3:
	var a := Vector3.ZERO
	for h in hands:
		if not h.get("wet", false): continue
		var v: Vector3 = h.v
		var s := v.length()
		if s < STROKE_MIN: continue
		var n: Vector3 = h.get("n", Vector3.ZERO)
		var flat := absf(n.normalized().dot(v / s)) if n.length() > 0.01 else 1.0
		a += -v * STROKE_K * (EDGE_ON + (1.0 - EDGE_ON) * flat)
	return a

## one physics tick while swimming → the body's new velocity (world). wish = steering (world, length ≤ 1, may point
## up/down: look down + forward = dive), up = −1 … 1 (desktop Space / C), thrust = stroke_thrust(), eye_y = eyes now,
## vel = the body's current velocity
func step(vel: Vector3, eye_y: float, wish: Vector3, up: float, thrust: Vector3, delta: float) -> Vector3:
	if info.is_empty(): return vel
	var surf: float = info.surf
	var flow: Vector3 = info.flow
	last_thrust = thrust
	if _fresh: swim_v = Vector3(vel.x - flow.x, 0, vel.z - flow.z); _fresh = false   # (keep the speed I came in with)
	# the float target: dive deeper on "down", a downward wish, or strokes pushing water up; come back up otherwise
	var down_push := maxf(-thrust.y, 0.0) * 0.45 + maxf(-wish.y, 0.0) * DIVE_SPEED + maxf(-up, 0.0) * DIVE_SPEED
	var up_push := maxf(thrust.y, 0.0) * 0.45 + maxf(wish.y, 0.0) * DIVE_SPEED + maxf(up, 0.0) * DIVE_SPEED * 1.4
	dive += (down_push - up_push) * delta
	if down_push < 0.05: dive -= RISE * delta
	var max_dive: float = maxf(0.0, surf - float(info.get("bed", surf - 3.0)) - 1.5)
	dive = clampf(dive, 0.0, max_dive)
	# horizontal: thrust − drag, relative to the water
	var acc := (Vector3(thrust.x, 0, thrust.z) + Vector3(wish.x, 0, wish.z) * STEER_ACC) * speed_k   # (8B DK-D8-37)
	swim_v += acc * delta
	swim_v -= swim_v * minf(DRAG * delta, 0.5)
	swim_v.y = 0.0
	swim_v = swim_v.limit_length(MAX_SPEED * speed_k)
	# vertical: the float spring toward the target, in the frame of the body's own vertical speed
	var target := surf + FLOAT_EYE - dive
	var vy := vel.y + (K * (target - eye_y) - C * vel.y) * delta
	vy = clampf(vy, -2.5, 2.5)
	return Vector3(swim_v.x + flow.x, vy, swim_v.z + flow.z)

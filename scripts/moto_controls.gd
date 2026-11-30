extends RefCounted
## MOTO CONTROLS ONLY WHILE THE HAND IS ON THE BAR (moto9b-1124, list DK-9-6 / Deploy 9B — Zeke 11-24: "controls work ONLY while that
## hand is ON its handlebar grip … a hand off the bar is FREE (powers, guns, waving) — the bike keeps rolling/coasting").
##
## Before (moto9): only the wrist TWIST read the right grip button; the right stick throttle, the right trigger (front brake), the
## right stick down (rear brake), the left trigger (clutch) and the left stick (shift + lean) all worked with the hand ANYWHERE — and
## a hand squeezing a GUN counted as "on the bar" (grab_held is true for any grip), so aiming a pistol with a twisted wrist opened
## the throttle and pulling its trigger braked the bike.
##
## Now each hand has ONE state, on_bar(i), and every input on that hand's controller is gated by it:
##   RIGHT on its grip: throttle (twist / stick up) · front brake (trigger) · rear brake (stick down)
##   LEFT  on its grip: clutch (trigger) · shift (stick up / down) · stick lean
##   both on:           the bar push (counter-steer)
##   neither:           body lean only (your hips steer a real bike too) — the bike COASTS (throttle 0, brakes 0, clutch out)
## ON THE BAR = the grip squeezed (the one grab rule, rig_xr.grab_held) AND that hand holds NOTHING (a gun / prop / climbable in it ⇒
## the hand is busy, not on the bar) AND the controller took its grip, in the bike's LEVEL frame (the rider's hands are carried in
## the level frame; the drawn bars lean with the bike up to 48° ⇒ a leaning grip would run away from a still hand). It LOCKS the way
## BONELAB's Grip attach does: it takes the bar within GRAB_R (Moto.GRIP_R, the mount reach) and KEEPS it, at any distance, until the
## grip is released (mount9c-1127, Zeke VR 11-27 15:44 "my hands have to stay near the handlebars" — a 30 cm hold radius on an
## invisible bar let a drifting hand fall off ⇒ both off 0.6 s = ejected).
## The twist is measured from where the wrist was when the hand TOOK the bar (re-zeroed every re-grab — a wrist that comes back
## rotated must not open the throttle).
## BONELAB (field names only, /data/re_work/bonelab/diffcs …/SLZ/Vehicle/Atv_WheelColliders.cs): the ATV's throttle is a `Grip`
## (throttleGrip) and its steering a hinged rigidbody (steeringWheel/_steeringHinge) — controls are GRIPS the hand attaches to
## [cs]; that the input exists only while a hand is attached is our reading [inf] (method bodies are stubs). Same model here.
## Guard: harness unit/moto_controls_unit.gd + xr/moto X6–X8.

const GRAB_R := 0.22                 ## m: a squeeze this close to a grip takes the bar (= Moto.GRIP_R, the mount reach)
## m: …and a held bar BREAKS past this, like BONELAB's grip joint breakForce (bike9d2-1127: the lock held "at any distance", so a rider
## pointing at the dash key — grip still squeezed — steered the parked bike to full lock + twisted 43 % throttle with the reach; xr/moto
## X1e). Above Zeke's ~30 cm drift (mount9c, U9 0.36 m); the drawn grip follows the hand 1:1 up to the lock, so steering never nears it.
const BREAK_R := 0.40
const TWIST_FULL := deg_to_rad(35.0) ## rad of wrist twist (back) = full throttle
const SHIFT_ON := 0.7                ## left stick |y| past this = one shift (re-armed below SHIFT_OFF)
const SHIFT_OFF := 0.4

## grip i (0 = left, 1 = right) in the bike's LEVEL frame (no lean, no pitch) — dims = Moto.dims
static func grip_local(dims: Dictionary, i: int) -> Vector3:
	return Vector3((-1.0 if i == 0 else 1.0) * float(dims.bar_x), float(dims.bar_y), float(dims.bar_z))

## is this hand on its grip? held = the grab rule's state; empty = the hand holds nothing; hand_local = the controller in the level frame
static func on_bar(held: bool, empty: bool, hand_local: Vector3, grip: Vector3, was_on: bool) -> bool:
	if not held or not empty: return false
	return hand_local.distance_to(grip) <= (BREAK_R if was_on else GRAB_R)

## (C1, moto9c) the REAL bar angle β (rad, + = bars turned RIGHT = right grip pulled back) from the grips' fore/aft push since the
## hands took the bars (push > 0 = the right grip forward = bars turned LEFT ⇒ β < 0) and the half grip spacing bar_x
static func bar_angle(push: float, bar_x: float) -> float:
	return atan2(-push, 2.0 * maxf(bar_x, 0.05))

const BODY_DEAD := 0.06              ## m (C5) head-to-seat offset ignored (a shoulder check / a quick look moves the head 6–10 cm)
const BODY_FULL := 0.25              ## m … full body lean at this offset
const BODY_TAU := 0.3                ## s … low-passed, so only a held lean counts
## (C5) the rider's body lean −1..1 from the head's sideways offset over the seat (m): dead zone, then a first-order low-pass
static func body_filter(prev: float, head_x: float, dt: float) -> float:
	var x := signf(head_x) * clampf((absf(head_x) - BODY_DEAD) / (BODY_FULL - BODY_DEAD), 0.0, 1.0)
	return prev + (x - prev) * (1.0 - exp(-maxf(dt, 0.0) / BODY_TAU))

## (9HF-14, Zeke VR 11-28 22:41 "there needs to be a DEAD ZONE for these motorcycles, it's a little too sensitive") every hand input
## reads 0 inside its dead zone, then ramps from 0 so full still reaches full (no jump at the edge). Sizes: a stick rests ±0.1 off
## centre on a worn Touch; a wrist on a bar wobbles a few degrees; hands drifting 1–2 cm fore/aft turned the bars 1–2°.
const STICK_DEAD := 0.15
const TRIG_DEAD := 0.08
const TWIST_DEAD := deg_to_rad(5.0)
const BARS_DEAD := deg_to_rad(3.0)   ## (above MotoSim.LATCH_BARS 2°: still hands read centred, so the regime can latch)
const MAX_BARS := deg_to_rad(32.0)   ## = MotoSim.MAX_STEER (the sim clamps β there)
static func dead(x: float, d: float, full := 1.0) -> float:
	return signf(x) * maxf(absf(x) - d, 0.0) * full / (full - d)

## raw (this tick's controller readings): twist (rad since the hand took the bar), rs / ls (Vector2 sticks), rt / lt (triggers 0..1),
## bars (the real bar angle β, rad — bar_angle), body (the filtered body lean, −1..1)
## → the MotoSim input + "shift" (−1 / 0 / +1, before the caller's shift lock)
## (C1/C5, moto9c) the bars go to the sim as an ANGLE (the sim decides steer vs countersteer by its latched regime); the body is no
## longer added to the lean ask here (it was counted twice: here × 0.8 AND in the sim) — the sim counts it once (hang-off / counter-lean)
static func gate(raw: Dictionary, on_l: bool, on_r: bool) -> Dictionary:
	var rs: Vector2 = raw.get("rs", Vector2.ZERO); var ls: Vector2 = raw.get("ls", Vector2.ZERO)
	rs = Vector2(dead(rs.x, STICK_DEAD), dead(rs.y, STICK_DEAD)); ls = Vector2(dead(ls.x, STICK_DEAD), dead(ls.y, STICK_DEAD))
	var twist := clampf(dead(float(raw.get("twist", 0.0)), TWIST_DEAD, TWIST_FULL) / TWIST_FULL, 0.0, 1.0)
	var body: float = float(raw.get("body", 0.0))
	var out := {"throttle": 0.0, "front": 0.0, "rear": 0.0, "clutch": 0.0, "shift": 0, "body": body, "bars": 0.0}
	if on_r:
		out.throttle = maxf(twist, clampf(rs.y, 0.0, 1.0))
		out.front = clampf(dead(float(raw.get("rt", 0.0)), TRIG_DEAD), 0.0, 1.0)
		out.rear = clampf(-rs.y, 0.0, 1.0)
	if on_l:
		out.clutch = clampf(dead(float(raw.get("lt", 0.0)), TRIG_DEAD), 0.0, 1.0)
		if absf(ls.y) > SHIFT_ON: out.shift = 1 if ls.y > 0.0 else -1
	if on_l and on_r: out.bars = dead(float(raw.get("bars", 0.0)), BARS_DEAD, MAX_BARS); out.hands = true   # (bike9d) both on: Moto draws the bars at β 1:1
	out.lean = clampf(ls.x if on_l else 0.0, -1.0, 1.0)
	return out

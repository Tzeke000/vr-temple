extends RefCounted
## FLIGHT (powers, 10-25). Rig-agnostic: the rig turns its input into a wanted world velocity and calls step(); this
## eases toward it.
##   · no gravity while flying; nothing pushing = HOVER (you slow to a stop and stay put)
##   · accel-limited (no jerks — comfort: short acceleration events, research §2.7), a speed cap, a boost
##   · touching the ground while coming down = landed (flying ends)
## TAKE OFF / STOP (both rigs): jump, then jump again in the air (Project Demigod's double-jump); again twice = stop.
## VR STEERING (Zeke 10-25: "same control thing … simple and doesn't get in the way of other things"): no buttons at all.
##   Make a FIST (squeeze grip, nothing in reach to grab) and PUNCH OUT where you want to go — Superman. How far you
##   reach out = how fast (fist_want()); both fists out = boost; open hands = hover. Triggers stay free (grab with them,
##   menus), grip near anything grabbable still grabs it (grab wins, like webs), the left stick drifts you gently.
const SPEED := 9.0              ## m/s cruise
const BOOST := 22.0             ## m/s with boost (desktop Shift / VR both fists fully out)
const ACCEL := 14.0             ## m/s² toward what you want
const HOVER_BRAKE := 6.0        ## m/s² to a stop when there's no input
const DOUBLE_TAP := 0.4         ## s between the two jump presses
const REACH_START := 0.30       ## m shoulder → fist: closer than this = a fist held in (no thrust)…
const REACH_FULL := 0.58        ## …this far out = full cruise (a 1.74 m person's straight arm ≈ 0.6 m)
const BOOST_REACH := 0.85       ## both fists at ≥ this fraction of full reach = boost
const DRIFT := 3.0              ## m/s VR left-stick drift while flying

var flying := false
var _last_tap := -10.0

## a jump press. Returns true when it toggled flight (the rig then skips its normal jump).
func tap(now: float, on_ground: bool) -> bool:
	if flying:
		if now - _last_tap < DOUBLE_TAP: flying = false; _last_tap = -10.0; return true     # double tap again = stop flying
		_last_tap = now; return false
	if now - _last_tap < DOUBLE_TAP and not on_ground:
		flying = true; _last_tap = -10.0; return true
	_last_tap = now
	return false

## VR: the wanted velocity from two hands. fists[i] = squeezing (and free to fly with), shoulders/hands = world points.
## → {want: Vector3, reach: [0..1, 0..1], boost: bool}
static func fist_want(fists: Array, shoulders: Array, hands: Array) -> Dictionary:
	var want := Vector3.ZERO; var reach := [0.0, 0.0]; var top := 0.0
	for i in 2:
		if not fists[i]: continue
		var d: Vector3 = (hands[i] as Vector3) - (shoulders[i] as Vector3)
		var e: float = clamp((d.length() - REACH_START) / (REACH_FULL - REACH_START), 0.0, 1.0)
		reach[i] = e
		if e > 0.0: want += d.normalized() * e; top = max(top, e)
	var boost: bool = fists[0] and fists[1] and reach[0] >= BOOST_REACH and reach[1] >= BOOST_REACH
	if want.length() > 0.001: want = want.normalized() * (BOOST if boost else SPEED * top)
	return {"want": want, "reach": reach, "boost": boost}

## v = current velocity, want = wanted velocity (world, m/s; already scaled by speed/boost). Returns the new velocity.
func step(v: Vector3, want: Vector3, dt: float) -> Vector3:
	var rate := ACCEL if want.length() > 0.05 else HOVER_BRAKE
	return v.move_toward(want.limit_length(BOOST), rate * dt)

## landed? (moving down onto a floor)
func check_land(on_ground: bool, v: Vector3) -> void:
	if flying and on_ground and v.y <= 0.05: flying = false

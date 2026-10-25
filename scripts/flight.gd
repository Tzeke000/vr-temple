extends RefCounted
## FLIGHT (powers, 10-25 — Project Demigod's "strength + flight": jump, then double-press jump in the air to fly; research
## §5.5). Rig-agnostic: the rig turns its input into a wanted world velocity and calls step(); this eases toward it.
##   · no gravity while flying; let go of everything = HOVER (you slow to a stop and stay put)
##   · accel-limited (no jerks — comfort: short acceleration events, research §2.7), a speed cap, a boost
##   · touching the ground while coming down = landed (flying ends)
const SPEED := 9.0              ## m/s cruise
const BOOST := 22.0             ## m/s with boost (desktop Shift / VR both triggers fully)
const ACCEL := 14.0             ## m/s² toward what you want
const HOVER_BRAKE := 6.0        ## m/s² to a stop when there's no input
const DOUBLE_TAP := 0.4         ## s between the two jump presses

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

## v = current velocity, want = wanted velocity (world, m/s; already scaled by speed/boost). Returns the new velocity.
func step(v: Vector3, want: Vector3, dt: float) -> Vector3:
	var rate := ACCEL if want.length() > 0.05 else HOVER_BRAKE
	return v.move_toward(want.limit_length(BOOST), rate * dt)

## landed? (moving down onto a floor)
func check_land(on_ground: bool, v: Vector3) -> void:
	if flying and on_ground and v.y <= 0.05: flying = false

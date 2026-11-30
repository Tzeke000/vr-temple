extends RefCounted
## JET FLIGHT — THE SHARED MATHS (deskfirewater8f-1122, DEPLOY 8F, list DK-8F-D). Spec: profiles/vr_temple/specs/desktop_8f_2026-11-22.md
## (IRIS repo) §4 + §8 row D2: "extract the jet-flight thrust + water-jet + skate rig maths from power_web_vr.gd into pure shared
## helpers that BOTH rigs call". Extracted VERBATIM (same operations, same order ⇒ the VR numbers are bit-identical) from
## power_web_vr.gd _jet_flight (fire, 5A) and _water_jet_flight (water W3/7A); the VR rig (power_web_vr.gd) and the desktop rig
## (desk_fire.gd / desk_water.gd through player_flat) both call these. No nodes, no input reading: numbers in, numbers out.
## Inputs every rig supplies its own way: hd = [left dir | null, right dir | null] = each JETTING hand's flame direction (VR: the
## palm normal; desktop: the jets' aim, §4 "WASD tilts the jets"), ths = the per-hand throttles (VR: the sticks; desktop: Space /
## Ctrl), sm = the status_fx speed multiplier (slowed / frozen), vel + gravity = the body's.

const FirePower := preload("res://scripts/fire_power.gd")
const WaterPower := preload("res://scripts/water_power.gd")

## FIRE jet flight, one step (airborne, ≥ 1 jetting hand). → {"v": the new velocity, "cap": this tick's top speed, "tj": the
## jetting hands' throttles}. Over the cap (a hand stopped jetting at 36 m/s): ease down at one jet's thrust, never a sudden stop.
static func fire_step(vel: Vector3, hd: Array, ths: Array, sm: float, gravity: Vector3, delta: float) -> Dictionary:
	var a: Vector3 = FirePower.jet_thrust_hands(hd, ths, false) * sm + gravity
	var tj := []
	for i in 2: if hd[i] != null: tj.append(ths[i])
	var cap: float = FirePower.fly_cap_hands(tj) * sm
	var v: Vector3 = vel + a * delta
	if v.length() > cap: v = v.limit_length(maxf(cap, vel.length() - FirePower.THRUST_PER_HAND * delta))
	return {"v": v, "cap": cap, "tj": tj}

## WATER jet flight, one step (airborne, n ≥ 1 jetting hands, h = my height over the smoothed local ground): fire's model ×
## ONE_JET_K for a single hand (a one-hand hover), plus the CEILING (8 m one hand / 12 m two; the upward surplus fades).
## → {"v", "cap", "lifting"}
static func water_step(vel: Vector3, hd: Array, ths: Array, sm: float, n: int, h: float, gravity: Vector3, delta: float) -> Dictionary:
	var a: Vector3 = FirePower.jet_thrust_hands(hd, ths, false) * sm * (WaterPower.ONE_JET_K if n == 1 else 1.0)
	var lifting := a.y > 0.5
	a = WaterPower.ceiling_accel(a, h, n, gravity.length())
	var tj := []
	for i in 2: if hd[i] != null: tj.append(ths[i])
	var cap: float = FirePower.fly_cap_hands(tj) * sm
	var v: Vector3 = WaterPower.ceiling_vel(vel + (a + gravity) * delta, h, n, lifting)
	if v.length() > cap: v = v.limit_length(maxf(cap, vel.length() - FirePower.THRUST_PER_HAND * delta))
	return {"v": v, "cap": cap, "lifting": lifting}

## the smoothed local ground under a jetting player (the VR rule): on the ground (or no smoothed value yet) = the raw height,
## else WaterPower.ground_step's easing. NAN raw = no ground hit.
static func ground_next(prev: float, raw: float, on_ground: bool, delta: float) -> float:
	return raw if (on_ground or is_nan(prev)) else WaterPower.ground_step(prev, raw, delta)

## the RAW local ground under a jetting player at body position `pos` (5 down-rays — straight down + 4 at GROUND_PROBE_M — the
## highest hit; NAN = none): extracted verbatim from power_web_vr._ground_raw (W3). exclude = the body's own RID.
static func ground_raw(space: PhysicsDirectSpaceState3D, pos: Vector3, exclude: RID) -> float:
	var o: Vector3 = pos + Vector3(0, 0.2, 0)
	var hits := []
	for off in [Vector3.ZERO, Vector3(WaterPower.GROUND_PROBE_M, 0, 0), Vector3(-WaterPower.GROUND_PROBE_M, 0, 0), Vector3(0, 0, WaterPower.GROUND_PROBE_M), Vector3(0, 0, -WaterPower.GROUND_PROBE_M)]:
		var q := PhysicsRayQueryParameters3D.create(o + off, o + off + Vector3.DOWN * WaterPower.GROUND_RAY_M, 1)
		q.exclude = [exclude]
		var h := space.intersect_ray(q)
		hits.append(float((h.position as Vector3).y) if not h.is_empty() else NAN)
	return WaterPower.ground_of(hits)

## (desktop §4) a desktop throttle step: Space = up (+1), Ctrl = down (−1) — the SAME throttles_step a stick drives (full stick)
static func keys_throttle(ths: Array, up: bool, down: bool, delta: float, linked := true) -> Array:
	var y := (1.0 if up else 0.0) - (1.0 if down else 0.0)
	return FirePower.throttles_step(ths, [y, y], delta, linked)

## (desktop §4 "WASD tilts the jets up to 30° toward that direction") the flame direction of a jet that points DOWN, tilted
## AGAINST the wished move (thrust is opposite the flame): wish = a horizontal world direction (ZERO = straight down)
const DESK_TILT_DEG := 30.0
static func desk_jet_dir(wish: Vector3) -> Vector3:
	var w := Vector3(wish.x, 0.0, wish.z)
	if w.length() < 1e-3: return Vector3.DOWN
	var t := deg_to_rad(DESK_TILT_DEG)
	return (Vector3.DOWN * cos(t) - w.normalized() * sin(t)).normalized()

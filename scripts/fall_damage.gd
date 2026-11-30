extends RefCounted
## FALL DAMAGE (d7c-small-1115 — Zeke VR 11-14 23:14 "yes, fall damage" + 23:14:44 "with an ON/OFF toggle", 11-15 answer 7:
## "all into Deploy 7"). LEARN + REWRITE, our own code from studied numbers:
##   · BONELAB (Player_Health, SLZ.Marrow): no fall rule of its own — any body impact over `thr_Impact` × `mod_Impact` hurts
##     (`damageFromImpact`); the thresholds are serialized in its assets, not in code, so there are no numbers to read there.
##   · BLADE & SORCERY (Creature_PlayerDefaultMale.json, playerFallDamageCurve): damage keyed on the VERTICAL landing speed —
##     a Hermite curve 0 at 10 m/s (tangent 8.80) → 200 at 20 m/s (tangent 26.38) on 100 HP: lethal ≈ 16 m/s (≈ 13 m drop),
##     free up to 10 m/s (≈ 5.1 m); the horizontal curve is flat 0. We take that SHAPE and scale it to our HP (MAX_HP / 100,
##     the same × 0.2 damage.gd's melee path uses for B&S numbers).
## SAVES (Zeke: "never on flight/web-swing landings unless they're truly falls"): only the speed gained in an UNPOWERED fall
## counts — while you fly / jet / hang on a web nothing builds up, and if you let go of the save mid-air, the downward speed you
## had at that moment is EXCUSED (you were diving on purpose); the free fall after it counts in full. Water landings, a
## teleport (a hop in one tick) and spleef rounds (falling is the game; the pit is foam) never hurt.

## the curve's two keys: [speed m/s, damage on 100 HP, tangent]
const K0 := [10.0, 0.0, 8.802963]
const K1 := [20.0, 200.0, 26.38218]
const REF_HP := 100.0
const TELEPORT_HOP_M := 3.0      ## a position jump this big in one tick = a teleport, not a fall

## damage for an effective landing speed v (m/s, downward) on a player with `max_hp`
static func damage_for(v: float, max_hp: float) -> float:
	if not is_finite(v) or v <= K0[0]: return 0.0
	var raw := 0.0
	if v >= K1[0]:
		raw = K1[1] + (v - K1[0]) * K1[2]                     # past the last key: on along its tangent
	else:
		var dt: float = K1[0] - K0[0]; var s: float = (v - K0[0]) / dt
		var h00 := 2.0 * s * s * s - 3.0 * s * s + 1.0; var h10 := s * s * s - 2.0 * s * s + s
		var h01 := -2.0 * s * s * s + 3.0 * s * s; var h11 := s * s * s - s * s
		raw = h00 * K0[1] + h10 * dt * K0[2] + h01 * K1[1] + h11 * dt * K1[2]
	return maxf(raw, 0.0) * max_hp / REF_HP

## the river (swim.gd's water bodies) at p: {surf, bed, flow} or {}
static func water_here(p: Vector3) -> Dictionary:
	if not p.is_finite(): return {}
	return load("res://scripts/swim.gd").water_at(p)

## the landing speed that just kills (tests / the report)
static func lethal_speed(max_hp: float) -> float:
	var lo := K0[0]; var hi := 40.0
	for i in 40:
		var m := (lo + hi) * 0.5
		if damage_for(m, max_hp) >= max_hp: hi = m
		else: lo = m
	return hi

## one player's falls, fed every physics tick. step() → the EFFECTIVE landing speed on the tick they land (else -1)
class Tracker extends RefCounted:
	var air := false
	var excused := 0.0            ## downward m/s forgiven: what they had when the last save let go (or when they left the ground)
	var peak := 0.0               ## the fastest downward speed in this fall
	var last_pos := Vector3.INF
	var landings: Array = []      ## (tests) [{v, excused, eff}]
	func reset() -> void:
		air = false; excused = 0.0; peak = 0.0
	func step(pos: Vector3, vy: float, grounded: bool, saved: bool, water: bool) -> float:
		var hop: bool = last_pos.is_finite() and pos.is_finite() and pos.distance_to(last_pos) > TELEPORT_HOP_M
		last_pos = pos
		if hop or water: reset(); return -1.0
		if saved:
			air = not grounded; excused = maxf(-vy, 0.0); peak = excused
			return -1.0
		if not grounded:
			if not air: air = true; excused = maxf(-vy, 0.0); peak = excused
			peak = maxf(peak, -vy)
			return -1.0
		if not air: return -1.0
		air = false
		var eff := maxf(peak - excused, 0.0)
		landings.append({"v": snappedf(peak, 0.01), "excused": snappedf(excused, 0.01), "eff": snappedf(eff, 0.01)})
		if landings.size() > 20: landings.pop_front()
		peak = 0.0; excused = 0.0
		return eff

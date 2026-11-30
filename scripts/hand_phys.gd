class_name HandPhys extends RefCounted
## ── 6A HANDS + BODY THE BONELAB WAY (body6a-1114) ── the pure maths; prop.gd's hand joint and rig_xr's hands call it.
## Source: research/bonelab_bas_physics_internals_2026-11-13.md §2.2–2.4 (BONELAB PhysHand, decompiled) + §4 items 2, 3, 5, 6, 11.
## Every number below is BONELAB's own ratio (their per-arm newtons are for THEIR body; ours are scaled to LUMEN's lift).
##
##   2  DIRECTIONAL STRENGTH — BONELAB's six shoulder-muscle limits (× armMult): side 112.5 / 112.5, lift up 112.5, press down
##      150, push forward 425, pull back 450 N. Ratios to the lift: side 1, up 1, down 1.333, push 3.78, pull 4.0. The force the
##      hold wants is put in the SHOULDER frame (the holder's facing, yaw only) and each component is clamped by the limit for its
##      direction ⇒ a heavy box lifts slowly but shoves easily. LUMEN's lift limit (Strength.max_force) stays the UP limit, so
##      every lift number (70 kg solo, co-op gates, xr/heavy, xr/strength) is unchanged; only pushes/pulls/presses got stronger.
##   5  SMOOTHED LOAD — per hand, BONELAB's additionalMass: the target (1-hand = full mass, 2-hand = half each) is followed by
##      a fraction clamp(dt × 10) a tick and snaps within 0.1 kg ⇒ a pick-up or set-down ramps over ~0.1–0.3 s, never steps.
##      Its damping term newtonDamp + min(2.5 × kg, 100) (newtonDamp = 100) ⇒ the hold's damping × (1 + min(2.5 kg, 100)/100).
##   6  GRIP FRICTION + HYSTERESIS — BONELAB SetFriction: high friction when grip > 0.5 OR support > 0.2, back to low only when
##      grip < 0.5 AND support < 0.1. Plus Blade & Sorcery: friction 0 while airborne (jumping).
##   11 IDLE HAND LIMP — BONELAB RelaxTorqueMult: empty hand, grip < 0.5, support < 0.2, while the OTHER hand bears > 0.3 ⇒ 0.3×.
##   3  SUPPORT HAND — Blade & Sorcery: on a two-hand hold the second hand drives POSITION only (no torque); the dominant hand is
##      the one whose grip "up" agrees best with the item's up; two hands ⇒ ×2 stiffness AND ×2 force cap.
## Off-switches (client env, for headset A/B): IRIS_DIRSTR=0 · IRIS_LOADSMOOTH=0 · IRIS_HANDFRIC=0 · IRIS_SUPPORTHAND=0.

static var dirstr := OS.get_environment("IRIS_DIRSTR") != "0"
static var loadsmooth := OS.get_environment("IRIS_LOADSMOOTH") != "0"
static var handfric := OS.get_environment("IRIS_HANDFRIC") != "0"
static var supporthand := OS.get_environment("IRIS_SUPPORTHAND") != "0"

# BONELAB's newtons (PhysHand.CalibrateJoints) — kept as the source of the ratios
const BL_SIDE := 112.5
const BL_UP := 112.5
const BL_DOWN := 150.0
const BL_PUSH := 425.0
const BL_PULL := 450.0
const SIDE_K := BL_SIDE / BL_UP          ## 1.0
const DOWN_K := BL_DOWN / BL_UP          ## 1.333
const PUSH_K := BL_PUSH / BL_UP          ## 3.778
const PULL_K := BL_PULL / BL_UP          ## 4.0

## the shoulder (muscle) frame: x = the holder's right, y = world up, z = BACK (Godot: forward is −Z). Yaw only — the torso,
## not the head's pitch: looking down at a box doesn't turn a lift into a push.
static func muscle_basis(forward: Vector3) -> Basis:
	var f := Vector3(forward.x, 0.0, forward.z)
	if f.length() < 1e-4: return Basis()
	f = f.normalized()
	return Basis(f.cross(Vector3.UP).normalized(), Vector3.UP, -f)

## the six limits (N) for a lift limit `up` (Strength.max_force)
static func limits(up: float) -> Dictionary:
	return {"side": up * SIDE_K, "up": up, "down": up * DOWN_K, "push": up * PUSH_K, "pull": up * PULL_K}

## clamp a world force `f` per component in the muscle frame `mb` with lift limit `up` → the clamped world force
static func muscle_clamp(f: Vector3, mb: Basis, up: float) -> Vector3:
	var l := mb.inverse() * f                      # x right, y up, z back
	var x := clampf(l.x, -up * SIDE_K, up * SIDE_K)
	var y := clampf(l.y, -up * DOWN_K, up)
	var z := clampf(l.z, -up * PUSH_K, up * PULL_K)      # −z = forward = PUSH, +z = back toward you = PULL
	return mb * Vector3(x, y, z)

## the largest scalar k ≤ 1 with k·f inside the muscle box (the direction kept) — what a single spring gain can deliver
static func muscle_fit(f: Vector3, mb: Basis, up: float) -> float:
	var l := mb.inverse() * f
	var k := 1.0
	var lx := up * SIDE_K
	var ly := up if l.y > 0.0 else up * DOWN_K
	var lz := up * PUSH_K if l.z < 0.0 else up * PULL_K
	if absf(l.x) > lx: k = minf(k, lx / absf(l.x))
	if absf(l.y) > ly: k = minf(k, ly / absf(l.y))
	if absf(l.z) > lz: k = minf(k, lz / absf(l.z))
	return k

## the most force along a unit direction `d` (world) — for tests / readouts
static func limit_along(d: Vector3, mb: Basis, up: float) -> float:
	var k := muscle_fit(d.normalized() * 1e9, mb, up)
	return k * 1e9

## ── item 5: BONELAB's load low-pass. → the new smoothed kg
static func smooth_load(cur: float, target: float, dt: float) -> float:
	if not loadsmooth: return target
	var n := cur + (target - cur) * clampf(dt * 10.0, 0.0, 1.0)
	if absf(target - n) < 0.1: n = target
	return n

## the hand's per-hand load target (kg): 1-hand = full, 2-hand = half each
static func hand_load(mass: float, hands: int) -> float:
	return mass / float(maxi(hands, 1))

## damping × this for a smoothed load (BONELAB: newtonDamp 100 + min(2.5 kg, 100))
static func damp_mult(kg: float) -> float:
	if not loadsmooth: return 1.0
	return 1.0 + minf(2.5 * maxf(kg, 0.0), 100.0) / 100.0

## ── item 6: the friction state with hysteresis. → true = high friction
const FRIC_GRIP := 0.5
const FRIC_SUP_ON := 0.2
const FRIC_SUP_OFF := 0.1
const FRIC_HIGH := 1.0                   ## a squeezing / weight-bearing hand: skin under load
const FRIC_LOW := 0.25                   ## an open hand slides over props it brushes — but a mug resting on a level open palm stays
                                         ## (tan⁻¹ 0.25 ≈ 14° before it slides; 0.05 tipped it off at 3°). Before 6A every hand was 1.0
static func friction_on(was_on: bool, grip: float, support: float) -> bool:
	if not was_on: return grip > FRIC_GRIP or support > FRIC_SUP_ON
	return not (grip < FRIC_GRIP and support < FRIC_SUP_OFF)

## the hand's friction coefficient: 0 while airborne (B&S: jumping), else high/low by the state
static func friction_of(on: bool, airborne: bool) -> float:
	if airborne: return 0.0
	return FRIC_HIGH if on else FRIC_LOW

## ── item 11: the idle hand's wrist torque factor
const RELAX_K := 0.3
static func relax_k(empty: bool, grip: float, support: float, other_support: float) -> float:
	return RELAX_K if empty and grip < 0.5 and support < 0.2 and other_support > 0.3 else 1.0

## ── item 3: which of two hands is dominant on an item: the one whose grip up (the hand's +Y, thumb side) agrees best with
## the item's up. ups: [hand0_up, hand1_up]. → 0 or 1 (ties: hand 0, the first grab)
static func dominant(item_up: Vector3, up0: Vector3, up1: Vector3) -> int:
	return 1 if up1.normalized().dot(item_up.normalized()) > up0.normalized().dot(item_up.normalized()) + 1e-4 else 0

## ── 4 THE JOINT-FORCE MULTIPLIER STACK (finish6a-1114; Blade & Sorcery Creature.jointForceMultipliers, decompiled
## Creature.cs AddJointForceMultiplier / RefreshJointForceMultipliers / GetPositionJointConfig). ONE dictionary per player,
## {handler: Vector2(position, rotation)} — every effect that makes your arms stronger or weaker ADDS its own entry (keyed by
## whoever owns it: water, fatigue/"spent", a spell, an injury, carrying) and REMOVES it when it ends; they MULTIPLY together.
## The hand joint (prop.gd) then uses, with M = the product:
##   spring stiffness × M · damper × max(1, M / 2) (soft hands stay well damped) · force cap × M  (rotation: the same with M_rot)
## B&S's own users: SpellPowerSlowTime (hyper-focus), SkillSecondWind (rage ×). LUMEN's are wired as they land — the HOOK is
## jf_add / jf_remove; status_fx slows (water, webs, spent) are NOT on it yet (they still act through their own code). Empty
## stack = (1, 1) = exactly the hold before this. Players are keyed by instance id (null = the local/offline holder, key 0).
static var _jf := {}                     ## player key -> {handler key -> Vector2(pos, rot)}
static var jf_on := OS.get_environment("IRIS_JOINTMULT") != "0"

static func _pk(player) -> int:
	return player.get_instance_id() if player is Object and is_instance_valid(player) else 0

static func _hk(handler) -> String:
	return str(handler.get_instance_id()) if handler is Object else str(handler)

## add (or change) `handler`'s entry → true if it changed anything
static func jf_add(player, handler, pos: float, rot: float) -> bool:
	var d: Dictionary = _jf.get(_pk(player), {})
	var k := _hk(handler); var v := Vector2(maxf(pos, 0.0), maxf(rot, 0.0))
	if d.get(k) == v: return false
	d[k] = v; _jf[_pk(player)] = d
	return true

static func jf_remove(player, handler) -> void:
	var d: Dictionary = _jf.get(_pk(player), {})
	d.erase(_hk(handler))
	if d.is_empty(): _jf.erase(_pk(player))

static func jf_clear(player) -> void:
	_jf.erase(_pk(player))

## the product (position, rotation) — (1, 1) with nothing stacked or the switch off
static func jf_mult(player) -> Vector2:
	var m := Vector2.ONE
	if not jf_on: return m
	for v in (_jf.get(_pk(player), {}) as Dictionary).values(): m *= v
	return m

## B&S damper rule: the damper grows only half as fast as the spring, and never drops below the base
static func jf_damper(m: float) -> float:
	return maxf(1.0, m / 2.0)

## for a joint written as ω (stiffness k = m·ω²) and ζ (damper c = 2ζ·m·ω): stiffness × M, damper × max(1, M/2) ⇒
## ω × √M and ζ × max(1, M/2) / √M → Vector2(ω factor, ζ factor). M = 1 ⇒ (1, 1).
static func jf_wz(m: float) -> Vector2:
	var r := sqrt(maxf(m, 1e-4))
	return Vector2(r, jf_damper(m) / r)

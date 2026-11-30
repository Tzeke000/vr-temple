class_name BarSwing extends RefCounted
## ── BAR SWINGING + MONKEY BARS (swing9-1123, list: DK-9-T, Deploy 9) — Zeke's own design (VR 11-22 22:11–22:29 + 11-23 11:0x),
## NOT BONELAB ("BONELAB doesn't have swinging from bars"). Grab a bar → it stays IN your hand; SWING with a JOYSTICK building
## real MOMENTUM back and forth about the bar; RELEASE to fly to the next bar. How far you fly = your MOMENTUM (the swing you
## built) + your body WEIGHT — not the strength stat (Zeke 11-23 11:0x correction).
##
## THE MODEL — a real gymnast on a high bar, from the biomechanics literature (research: research/bar_swing_gymnastics_2026-11-23.md):
##   · the body is a PENDULUM about the bar axis. What the player sees (the eye) rides at radius r from the bar (≈ 0.5 m at a
##     straight-arm hang); the mass below the eye (trunk, legs) makes the swing a PHYSICAL pendulum of effective length
##     L = r + LEG_EXTRA ≈ 1.2 m ⇒ period ≈ 2.2 s (a stretched adult's CoM sits 1.0–1.2 m under the bar; T = 2π√(L/g) ≈ 2.0–2.2 s).
##   · PUMPING = what a gymnast's TAP / BEAT swing does: shorten the body (pull the CoM in, ~0.10–0.15 m) through the bottom where the
##     grip load is highest, lengthen it at the top (Bauer 1983; the Estonian kiiking swing; Loughborough high-bar notes "~0.15 m
##     stretch in a giant"). Worked through for a point mass: the work per half-swing is ΔE = 3·m·g·Δr·(1 − cos θ₀)
##     (tension m·g·(3 − 2cos θ₀) at the bottom, m·g·cos θ₀ at the top) ⇒ ΔE/E = 3Δr/L each half-swing. The joystick is the
##     player's "pump"; the body does the gymnast's timing for them (holding the stick = asking for that shape change every swing).
##     From a DEAD HANG there's nothing to multiply, so a small KICK (the legs' swing-start) adds a fixed amount per half-swing.
##     The player's REAL arms pump too, physically: pulling in at the bottom conserves angular momentum (ω·r² stays) ⇒ faster.
##   · DAMPING: a hanging person's swing dies away without pumping (grip friction + air + body sway) — ~10 % energy per cycle here
##     (no measured number exists; the literature calls it "decays to a hanging pendulum"; tuned so one pump beats one cycle's loss).
##     A small swing with NO input settles to still (comfort: no motion you didn't make).
##   · WHAT LIMITS THE SWING: the GRIP. The bar pulls with m·g·(3 − 2cos θ₀) at the bottom of a swing of amplitude θ₀ — 1.0 body
##     weights hanging, 1.6 BW at 45°, 3.0 BW at horizontal (measured giant swings: 3.1–3.7 BW, Kopp & Reid 1980; uneven bars 3.1 BW).
##     An untrained grip tops out about there ⇒ the pump fades out as the swing approaches GRIP_BW, and a swing that arrives above it
##     (a run-up) bleeds the excess over about a cycle (never a surprise drop).
##   · BODY WEIGHT (Zeke 11:0x): pendulum timing is mass-independent, but muscles + grip scale with CROSS-SECTION ∝ M^⅔ (the
##     allometry strength.gd already uses), so per kilogram they scale as M^-⅓ ⇒ a HEAVIER body pumps slower and its grip holds a
##     smaller swing ⇒ less momentum ⇒ a shorter flight. A lighter one swings higher and flies further. The strength stat is NOT used.
##   · RELEASE: letting go keeps EXACTLY the body's momentum on the arc — its CENTRE OF MASS velocity, tangent·ω·(r + COM_EXTRA) +
##     the radial speed — momentum is distance. (The view speeds up at the release you chose: your head was on the inside of the arc.)
##     Release moves for scale: Tkatchev CoM 3.1–3.4 m/s up, 2.0 m/s horizontal, 0.75 s flight; uneven-bars bottom 4.4–4.9 m/s.
##   · CATCH: elite release windows are 53–63 ms — too tight for VR ⇒ for CATCH_S after letting go of a bar, a hand whose grip is
##     HELD catches any bar its palm comes within CATCH_R of (a held grip = "I'm reaching for it").
## Off-switch (client env, for headset A/B): IRIS_BARSWING=0 ⇒ the 6A/7A climb as it was (bars hang + sway, no pump/catch).

static var enabled := OS.get_environment("IRIS_BARSWING") != "0"

const G := 9.80665
const LEG_EXTRA := 0.70         ## m — the effective pendulum length beyond the eye (L = r + this ≈ 1.2 m at a straight-arm hang: the
                                ## eye hangs only ≈ 0.5 m under the bar — ClimbPhys ARM_LEN − SHOULDER_DOWN, the head between the arms)
const COM_EXTRA := 0.60         ## m — the body's centre of mass beyond the eye (CoM ≈ 1.1 m under the bar, stretched adult): a RELEASE
                                ## carries the CoM's momentum (ω × (r + this)), what a real release flies with — the eye's own arc is
                                ## ~½ of it (uneven-bars bottom CoM speeds 4.4–4.9 m/s; the eye at 0.5 m would read ~2)
const PUMP_DR := 0.15           ## m — the body-shape change one pump makes (the CoM pulled in through the bottom; gymnast ~0.15)
const KICK := 0.03              ## (g/L units) energy a kick adds per half-swing from a dead hang (≈ 10° on the first swing)
const DAMP := 0.048             ## 1/s on ω — ≈ 10 % of the swing's energy per 2.2 s cycle when nobody pumps
const SETTLE_DEG := 6.0         ## below this amplitude with no input, the core settles the swing …
const SETTLE_C := 1.2           ## … at this extra 1/s damping (≈ still in ~2 s) — comfort
const GRIP_BW_80 := 3.0         ## body weights the grip can hold at the bottom of a swing, two hands, an 80 kg reference body
const ONE_HAND := 0.7           ## one hand's share of that (brachiation: swinging one-armed is weaker, not impossible)
const REF_KG := 80.0
const BRAKE := 1.0              ## stick back brakes with the same strength the pump adds
const CATCH_S := 1.2            ## s after letting go of a bar that a held grip catches the next one
const CATCH_R := 0.12           ## m — palm to bar SURFACE for a catch
const ARM_W := 12.0             ## rad/s — how fast the swing's radius follows the arms (critically damped)
const PULL_MAX := 1.0           ## m/s — the fastest the arms change the radius (a quick pull-up)
const R_MIN := 0.15             ## m — the eye can't come closer to the bar than this (chin over the bar is a mantle, not a swing)
const DRIFT_K := 6.0            ## 1/s — the pull of the body back onto the swing's point (state vs where the camera really is)
const AMP_FLOOR := 0.15         ## rad — the pump's torque spreads ΔE over max(2θ₀, 2·this) (no blow-up near a dead hang)

## per-kg muscle/grip scale of a body (cross-section ∝ M^⅔ ⇒ per kg ∝ M^-⅓), 1 at REF_KG
static func mass_k(kg: float) -> float:
	return pow(REF_KG / clampf(kg, 20.0, 400.0), 1.0 / 3.0)

## the grip's limit in body weights for `hands` gripping hands and body mass kg
static func grip_bw(kg: float, hands: int) -> float:
	return GRIP_BW_80 * mass_k(kg) * (1.0 if hands >= 2 else ONE_HAND)

## the largest swing amplitude (rad) a grip of `gbw` body weights holds: m·g·(3 − 2cos θ) = gbw·m·g
static func amp_max(gbw: float) -> float:
	return acos(clampf((3.0 - gbw) * 0.5, -1.0, 1.0))

## the bar's pull at the bottom of a swing of amplitude a, in body weights (point mass)
static func bottom_bw(a: float) -> float:
	return 3.0 - 2.0 * cos(a)

## the swing's amplitude (rad) from its state: e = ½ω² + (g/L)(1 − cos θ) ⇒ cos θ₀ = 1 − e·L/g (≥ π past the top)
static func amplitude(theta: float, omega: float, L: float) -> float:
	var e := 0.5 * omega * omega + (G / L) * (1.0 - cos(theta))
	return acos(clampf(1.0 - e * L / G, -1.0, 1.0))

## the plane of the swing for a bar axis: f = the horizontal ⟂ the axis (the "forward" of θ > 0), up
static func plane_fwd(axis: Vector3, facing: Vector3) -> Vector3:
	var f := axis.cross(Vector3.UP)
	if f.length() < 1e-4: return Vector3.ZERO
	f = f.normalized()
	if f.dot(facing) < 0.0: f = -f
	return f

## the swing state of a point `p` moving at `v` about a bar (pivot on the axis, unit axis, f from plane_fwd)
## → {r, theta, omega, vr (radial speed), t (tangent unit, +θ), q (pivot → point in the plane, unit)}
static func state(p: Vector3, v: Vector3, pivot: Vector3, axis: Vector3, f: Vector3) -> Dictionary:
	var rel := p - pivot
	rel -= axis * rel.dot(axis)
	var r := maxf(rel.length(), 1e-3)
	var q := rel / r
	var theta := atan2(q.dot(f), -q.y)
	var t := f * cos(theta) + Vector3.UP * sin(theta)
	return {"r": r, "theta": theta, "omega": v.dot(t) / r, "vr": v.dot(q), "t": t, "q": q}

## ONE TICK of the swing's angular dynamics. pump ∈ [−1, 1] (stick: + pumps, − brakes), kg = body mass, hands = gripping hands.
## → the new ω (rad/s)
## settle = true: the core damps this swing (it holds energy the player never put in — see energy_own); a small swing with no input
## settles anyway (< SETTLE_DEG)
static func step_omega(theta: float, omega: float, r: float, pump: float, kg: float, hands: int, dt: float, settle := false) -> float:
	var L := r + LEG_EXTRA
	var gl := G / L
	var a := amplitude(theta, omega, L)
	var acc := -gl * sin(theta) - DAMP * omega
	if absf(pump) < 0.05 and (a < deg_to_rad(SETTLE_DEG) or settle): acc -= SETTLE_C * omega
	var amax := amp_max(grip_bw(kg, hands))
	var s := signf(omega) if absf(omega) > 1e-3 else (1.0 if pump > 0.0 else 0.0)
	if pump > 0.05:
		# the energy one pump adds per half-swing (e-units: per m·L²): 3·(Δr/L)·(g/L)·(1 − cos θ₀) + the kick, × per-kg muscle
		var de := (3.0 * (PUMP_DR / L) * (1.0 - cos(a)) + KICK) * gl * mass_k(kg) * clampf(pump, 0.0, 1.0)
		var fade := clampf((amax - a) / deg_to_rad(8.0), 0.0, 1.0)          # the grip says "no higher" — the pump fades out
		acc += s * fade * de / (2.0 * maxf(a, AMP_FLOOR))
	elif pump < -0.05:
		var de_b := (3.0 * (PUMP_DR / L) * (1.0 - cos(a)) + KICK) * gl * mass_k(kg) * clampf(-pump, 0.0, 1.0) * BRAKE
		acc -= s * de_b / (2.0 * maxf(a, AMP_FLOOR))
		if a < deg_to_rad(SETTLE_DEG): acc -= SETTLE_C * omega
	if a > amax + deg_to_rad(2.0):
		acc -= 0.6 * omega                                                  # above what the grip holds: bleed it (≈ a cycle)
	var w := omega + acc * dt
	# braking never reverses the swing by itself
	if pump < -0.05 and signf(w) != signf(omega) and absf(omega) > 1e-4 and absf(theta) < 0.2: w = 0.0
	return w

## the swing's energy per m·L² (e-units): ½ω² + (g/L)(1 − cos θ)
static func energy(theta: float, omega: float, L: float) -> float:
	return 0.5 * omega * omega + (G / L) * (1.0 - cos(theta))

## EARNED ENERGY (comfort: no motion I didn't make): the swing energy the PLAYER put in — the speed I grabbed the bar with, every
## pump, my own ARMS working (the controllers moving in my origin frame faster than ARM_WORK m/s: a real pull / push) — rises to the
## swing's energy while I'm doing any of that; a brake lowers it.
## A swing holding MORE than this (grabbing a bar 25 cm in front of me ⇒ gravity alone would swing me ~15°) is settled by the core.
const ARM_WORK := 0.3
const ENTRY_OWN := 0.5          ## m/s along the arc at the grab: a run-up / jump onto the bar is mine; slower = sagging into the hang
static func energy_own(own: float, e: float, pump: float, arm_speed: float) -> float:
	if pump > 0.05 or arm_speed > ARM_WORK: return maxf(own, e)
	if pump < -0.05: return minf(own, e)
	return own

## the velocity a release keeps: the CENTRE OF MASS's — tangent·ω·(r + COM_EXTRA) + radial (+ along the bar, if any)
static func release_velocity(t: Vector3, omega: float, r: float, q: Vector3, vr: float, v_axis := Vector3.ZERO) -> Vector3:
	return t * omega * (r + COM_EXTRA) + q * vr + v_axis

## the nearest point on a bar's axis (bar centre c, unit axis a, half length h) to p
static func on_axis(p: Vector3, c: Vector3, a: Vector3, h: float) -> Vector3:
	return c + a * clampf((p - c).dot(a), -h, h)

## the ballistic flight from a release (no drag): → [time to come back to the release height, horizontal distance by then]
static func flight(v: Vector3) -> Array:
	var tt := maxf(2.0 * v.y / G, 0.0)
	return [tt, Vector2(v.x, v.z).length() * tt]

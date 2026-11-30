extends Resource
class_name RecoilProfile
## RECOIL PROFILE (sonic_gun_1108, Zeke 11-08: "recoil ≈ a Desert Eagle, in the WRIST only — the player body doesn't move;
## a second hand reduces it"). Data-driven so every later gun (rifles, snipers — research/recoil_2026-11-08.md) reuses it.
##
## THE MODEL — a kick in the hand, never the body:
##   · The shot gives the gun a backward IMPULSE `impulse_ns` (momentum of projectile + gas; free-recoil physics). What the
##     player feels is that impulse taken by the wrist: the bore axis sits ABOVE the grip, so the same impulse is also a
##     TORQUE ⇒ the muzzle RISES (flip) and the gun slides back a little in the hand.
##   · The hand/wrist is a critically damped spring: angle θ(t) = θ̇₀·t·e^(−ωt). It peaks at t = 1/ω = `peak_s` with
##     θ_peak = θ̇₀/(ω·e), and recovers (back to < 15 % by ~4.4·peak_s) — no overshoot (a trained grip doesn't bounce).
##     Kick-back z(t) has the same shape. θ_peak = `rise_deg` (one hand), × `two_hand_scale` with a second hand (the support
##     hand takes its share of the impulse and stiffens the wrist: shooters' two-hand grips flip ~½ as far).
##   · The RIG is never pushed: only the held object moves (on top of whatever the hold does) and recovers on its own.
##   · Scaled by the shot's `power` (0..1): a half-charge shot kicks half as hard.
@export var name := "custom"
@export var impulse_ns := 11.6        ## N·s backward impulse (reference only — the felt motion is rise/kick below)
@export var gun_kg := 2.0             ## the reference gun's mass (free-recoil velocity = impulse / mass)
@export var rise_deg := 30.0          ## peak muzzle rise, ONE hand
@export var kick_m := 0.04            ## peak slide back in the hand, one hand
@export var peak_s := 0.08            ## time to the peak of the flip
@export var two_hand_scale := 0.5     ## a second hand on it: rise + kick × this
@export var haptic := 1.0             ## controller pulse amplitude (0..1)
@export var haptic_s := 0.09          ## … and length

func free_recoil_v() -> float: return impulse_ns / maxf(gun_kg, 0.01)
func free_recoil_j() -> float: return 0.5 * gun_kg * free_recoil_v() * free_recoil_v()

## the Desert Eagle Mk XIX .50 AE (Zeke's reference): 300 gr (19.4 g) at ~427 m/s in a 2.0 kg (4.4 lb) gun ⇒ ~24.7 ft·lbf
## (33.5 J) free recoil (Chuck Hawks' .50 AE page) ⇒ v = √(2E/m) = 5.8 m/s, impulse m·v = 11.6 N·s.
static func deagle() -> RecoilProfile:
	var p := RecoilProfile.new(); p.name = "deagle_50ae"
	p.impulse_ns = 11.6; p.gun_kg = 2.0; p.rise_deg = 30.0; p.kick_m = 0.04; p.peak_s = 0.08; p.two_hand_scale = 0.5
	return p

## (guns8c-1121) a profile from DATA (firearms.json guns.*.wrist: {rise_deg, kick_m, peak_s, two_hand_scale, _src}) — firearm.gd's
## wrist yield for the guns whose real flip is far bigger than a held rigid lump gives (the engine caps a body's spin at ~47 rad/s,
## so every pistol's velocity kick tops out at the same ~30°: the .44 Desert Eagle flipped exactly as far as the 9 mm)
static func from_dict(d: Dictionary, nm := "data") -> RecoilProfile:
	var p := RecoilProfile.new(); p.name = nm
	p.rise_deg = float(d.get("rise_deg", p.rise_deg)); p.kick_m = float(d.get("kick_m", p.kick_m))
	p.peak_s = float(d.get("peak_s", p.peak_s)); p.two_hand_scale = float(d.get("two_hand_scale", p.two_hand_scale))
	return p

## ── the live kick on one gun: closed form from the last shot (sim time t, seconds) ──
class State:
	var t0 := -1e9
	var amp := 0.0          ## peak radians of this kick (already scaled by hands + power)
	var kamp := 0.0         ## peak metres back
	var w := 12.5           ## 1/peak_s
	func kick(t: float, prof: RecoilProfile, power: float, hands: int) -> void:
		var s := clampf(power, 0.0, 1.0) * (prof.two_hand_scale if hands >= 2 else 1.0)
		t0 = t; amp = deg_to_rad(prof.rise_deg) * s; kamp = prof.kick_m * s; w = 1.0 / maxf(prof.peak_s, 0.01)
	func shape(t: float) -> float:              ## 0..1 (1 at the peak)
		var dt := t - t0
		if dt <= 0.0 or dt > 12.0 / w: return 0.0
		return (w * dt) * exp(1.0 - w * dt)
	func angle(t: float) -> float: return amp * shape(t)
	func back(t: float) -> float: return kamp * shape(t)
	func active(t: float) -> bool: return t - t0 < 12.0 / w

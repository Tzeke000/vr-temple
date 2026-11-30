class_name StrengthProfile extends Resource
## ONE AVATAR'S STRENGTH (carry-1105). Zeke 11-05: "one person could hold about 155 lbs (~70 kg) but you'd be very slow and
## couldn't hold it for long; eventually each avatar will have its own strength with the bone-lab avatar physics."
## EVERY strength number lives here — strength.gd only does the maths. The defaults are a human (Strength.DEFAULT); an avatar
## that carries its own (a `strength_profile` on the player or on its avatar body — a BONELAB-style avatar with its own stats)
## replaces them whole. BONELAB derives "Strength Upper" (how hard the hands move things) from the avatar's proportions; here
## the body's mass already scales it (× (kg / body_kg)^⅔, muscle force ∝ cross-section), and a profile can change the rest.
##
## What the numbers mean (an 80 kg body at the Strength setting 1.0):
##   · lift_*_kg = the heaviest thing those hands get OFF THE GROUND. Past it gravity wins: you can still grab it and drag it
##     (Zeke 10-29), it doesn't rise. 78 kg ⇒ Zeke at his real 70 kg body (×0.915) lifts ~71 kg — the "about 155 lbs".
##   · heavier = SLOWER: walking speed × walk_at(u), u = carried kg / your two-hand lift (near the limit: crawling).
##   · heavier = MORE HAND LAG: the hold's catch-up stiffness × lag_at(u), u = kg / the lift of the hands on it (BONELAB /
##     Blade & Sorcery: a heavy thing trails your hand, a light one is 1:1). The force limit still adds its own lag on top.
##   · ENDURANCE: holding at a fraction f of your lift drains a budget in Rohmert's endurance time (static holds, % of maximum
##     voluntary contraction: ~6 s at 100 %, ~1 min at 50 %, ~6½ min at 20 %, below ~15 % "indefinitely") × endure_scale.
##     Spent ⇒ it drops out of your hands, and you're weaker (spent_strength) until the budget is back past spent_until.
##     It refills at rest (below endure_free) in recover_s from empty.
@export var body_kg := 80.0            ## the body these numbers are for (another body: × (its kg / body_kg)^⅔)
@export var lift_one_kg := 32.0        ## ONE hand: the heaviest thing it lifts (a full suitcase)
@export var lift_two_kg := 78.0        ## BOTH hands (more than 2 × one: the two-hand bonus — the load sits between you)
@export var push_kg := 49.4            ## what your LEGS + body shove with (kg·g, both body pushes: yours into props, others' into
                                       ## the server's heavy ones) — kept at the old 38 × 1.3: Zeke's 11-05 numbers are about lifting
@export var walk_min := 0.15           ## walking speed at the lift limit, × your normal speed
@export var walk_curve := 1.5          ## walk_at(u) = 1 − (1 − walk_min) · u^walk_curve (light things barely slow you)
@export var lag_min := 0.2             ## hold stiffness at the lift limit, × the normal (15 Hz hand joint ⇒ 3 Hz)
@export var lag_curve := 1.0           ## lag_at(u) = 1 − (1 − lag_min) · u^lag_curve
@export var endure_free := 0.15        ## below this fraction of your lift a hold never tires you (and you recover)
@export var endure_scale := 1.0        ## × Rohmert's endurance time (a fitter avatar > 1)
@export var recover_s := 30.0          ## an empty budget refills in this long at complete rest (real muscle: minutes — a game compromise)
@export var spent_strength := 0.5      ## right after giving out you have this fraction of your strength …
@export var spent_until := 0.5         ## … rising back to full as the budget refills to this (≈ 15 s of rest)
@export var strength_upper := 1.0      ## (damage6a-1114) BONELAB "Strength Upper": the most one PUNCH can do (damage.gd punch_damage cap),
                                       ## × your body-mass factor — big avatars punch harder by rule (research bonelab_hands_blunt A.2)

## walking speed factor at u = carried / two-hand lift
func walk_at(u: float) -> float:
	return clampf(1.0 - (1.0 - walk_min) * pow(clampf(u, 0.0, 1.0), walk_curve), walk_min, 1.0)

## hold stiffness factor at u = kg / the lift of the hands on it
func lag_at(u: float) -> float:
	return clampf(1.0 - (1.0 - lag_min) * pow(clampf(u, 0.0, 1.0), lag_curve), lag_min, 1.0)

## seconds a hold at fraction f of your lift can last from a full budget (INF below endure_free) — Rohmert 1960:
## t(min) = −1.5 + 2.1/f − 0.6/f² + 0.1/f³ (f = 1 ⇒ 0.1 min); past 1 it's capped there (straining beyond your best)
func endure_s(f: float) -> float:
	if f <= endure_free: return INF
	var x := minf(f, 1.0)
	return maxf(60.0 * (-1.5 + 2.1 / x - 0.6 / (x * x) + 0.1 / (x * x * x)), 6.0) * endure_scale


## IRIS'S OWN STRENGTH (Zeke 11-05: "your avatar gets its own strength file, stronger than a human"). She isn't a person:
## a ~42 kg machine body (motors, battery, a mini jet). 1.5 × a person's lift (the factor is Iris's pick; Zeke didn't name
## one), twice the endurance, faster recovery, and the same 49.4 kg body push × 1.5. Tune here.
static func iris() -> StrengthProfile:
	var sp := StrengthProfile.new()
	sp.body_kg = 80.0                  # her numbers are given as-is (no body-mass scaling: her strength is motors, not muscle)
	sp.lift_one_kg = 48.0
	sp.lift_two_kg = 117.0
	sp.push_kg = 74.1
	sp.endure_scale = 2.0
	sp.recover_s = 20.0
	sp.strength_upper = 1.5            # (damage6a-1114) the same 1.5 × a person
	return sp

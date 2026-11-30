class_name Gait
## WALK + SPRINT SPEED FROM THE AVATAR'S OWN LEGS (stride-1105). Zeke 11-05: "VR walking speed without any powers should be
## based off the AVATAR STRIDE, since each avatar would have a different stride depending on how long their legs are and how
## tall they are — and the same with full SPRINTING speed." Research + sources: research/vr_stride_speed_2026-11-05.md.
##
## THE ONE FORMULA — dynamic similarity (Alexander 1984/1989): legged bodies of different sizes move "alike" at the same
## Froude number Fr = v² / (g·L), L = leg length (hip-joint height). Bipeds of every leg length switch walk → run at
## Fr ≈ 0.5, at different absolute speeds (Kram, Domingo & Ferris 1997, J Exp Biol 200:821). So each gait is ONE Froude
## number, and a body's speed is
##        v = √(Fr · g · L)   ⇔   v = V_REF · √(L / LEG_REF)
## anchored on the reference adult (1.75 m tall, hip joint 0.925 m ≈ 0.53 × height):
##   · WALK   1.40 m/s — comfortable adult walking speed (Bohannon 1997, Age & Ageing 26:15: 1.27–1.46 m/s by age/sex)
##            ⇒ Fr 0.216 (Alexander: humans choose Fr ≈ 0.2–0.3); stride ≈ 0.83 × height at ~110 steps/min
##   · SPRINT 8.0 m/s — a fit adult's full sprint (Weyand et al. 2000, J Appl Physiol 89:1991: top speeds 6.2–11.1 m/s;
##            elite peak ~12.4) ⇒ Fr 7.05
## ⇒ a 2.4 m giant (leg 1.27 m) walks 1.64 / sprints 9.4 m/s; a 1.5 m avatar (leg 0.79 m) walks 1.29 / sprints 7.4.
## (Real humans' TOP speed depends on fitness far more than on leg length — √L is the honest size scaling, not a claim that a
## tall person always outruns a short one.) Powers (web, flight …) keep their own numbers. Settings ▸ Comfort ▸ "Speed
## multiplier" (comfort/speed_mult, default 1.0 = these real speeds) multiplies both for players who want it faster.
## Speeds are local: nothing is replicated and the server has no speed checks (11-05).
const G := 9.81
const LEG_REF := 0.925                  ## the reference adult's hip-joint height (m)
const WALK_REF := 1.40                  ## m/s
const SPRINT_REF := 8.0                 ## m/s
const LEG_OF_HEIGHT := 0.53             ## hip joint ≈ 53 % of standing height (no avatar to measure)
const FR_WALK_RUN := 0.5                ## walk → run transition (Kram 1997)

static func walk(leg_m: float) -> float: return WALK_REF * sqrt(maxf(leg_m, 0.1) / LEG_REF) * mult()
static func sprint(leg_m: float) -> float: return SPRINT_REF * sqrt(maxf(leg_m, 0.1) / LEG_REF) * mult()
static func froude(v: float, leg_m: float) -> float: return v * v / (G * maxf(leg_m, 0.1))
static func leg_for_height(height_m: float) -> float: return height_m * LEG_OF_HEIGHT
static func mult() -> float:
	var m = Settings.get_value("comfort", "speed_mult") if Engine.get_main_loop() and Engine.get_main_loop().root.has_node("Settings") else 1.0
	return clampf(float(m) if m != null else 1.0, 0.5, 3.0)
## the leg of a player's body: its avatar's measured hip height (as shown, ×its size), else the reference for `height_m`
static func leg_of(body, height_m := 1.75) -> float:
	if body != null and is_instance_valid(body) and body.get("ready_ok") and body.has_method("leg_length"): return body.leg_length()
	return leg_for_height(height_m)

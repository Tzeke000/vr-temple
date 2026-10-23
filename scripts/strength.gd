class_name Strength
## STRENGTH + WEIGHT (Zeke 10-23: "you also need a strength and weight and all that kind of stuff").
## BONELAB-lite: how much you can lift comes from YOUR BODY — the fitted physique's mass (avatar_physique.gd)
## — scaled the way muscle force scales (∝ mass^⅔), times a personal Strength setting (You tab).
##   one hand  ≈ 16 kg × factor   two hands ≈ 38 kg × factor   (an 80 kg body at Strength 1.0)
##   · heavier than one hand can manage ⇒ needs both hands (VR) — desktop holds count as two hands
##   · heavier than both ⇒ you can't lift it: you can still drag / push it (force-limited, gravity wins)
##   · what you carry slows you down, heavy things lag behind your hands, throws are weaker
##   · YOUR weight presses on what you stand on (seesaws tip, a plank on a ball rolls) — the server applies it
const ONE_HAND_KG := 16.0
const TWO_HAND_KG := 38.0
const G := 9.81

static func body_kg(player) -> float:
	var ob = player.get("own_body") if player else null
	if ob and is_instance_valid(ob) and ob.get("physique") and ob.physique.total_mass > 1.0: return ob.physique.total_mass
	return 75.0 * pow(float(Settings.get_value("profile", "height_m")) / 1.75, 3.0)

static func factor(player) -> float:
	return pow(body_kg(player) / 80.0, 2.0 / 3.0) * float(Settings.get_value("profile", "strength"))

static func capacity(player, hands: int) -> float:
	return (ONE_HAND_KG if hands <= 1 else TWO_HAND_KG) * factor(player)

## the most force your arms can put on a held thing (N) — a bit over its weight at capacity, so at the
## limit you can just about hold it up, and past it, it sinks to the floor
static func max_force(player, hands: int) -> float:
	return capacity(player, hands) * G * 1.3

## how much what you carry slows you (1 = not at all)
static func carry_slow(player, held_kg: float) -> float:
	return clamp(1.0 - held_kg / (capacity(player, 2) * 1.6), 0.35, 1.0)

## the weight of someone in the world (server: remote players; any peer: the scale)
static func avatar_kg(remote) -> float:
	var b = remote.get("body") if remote else null
	if b and is_instance_valid(b) and b.get("physique") and b.physique.total_mass > 1.0: return b.physique.total_mass
	return 75.0

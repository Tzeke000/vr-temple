extends RefCounted
## CROSS-ELEMENT COUNTERS — the pure rules (DEPLOY 8B part 3, fb8b-cross-1120, list: none). Numbers + verdicts only, no nodes:
## extinguish.gd / ice_casts.gd / fire_casts.gd / ice_streams.gd / ice_skate.gd ask these, unit/cross_element_unit.gd drives them.
## THE docket: profiles/vr_temple/lumen_docket.md §DEPLOY 8 (DK-D8-42 … 46). Zeke's words outrank the older 6C numbers
## (water_power FIRE_OUT_U / ICE_WATER_U windows): those stay ONLY for burning props + what these rules don't name.
##
## DK-D8-45 WATER vs a NORMAL fireball (tier 1):
##   · in a firebender's HAND (forming / READY / resting — extinguish "held"; a burning FIST is fire in the hand too [decision]):
##     a PUNCH SHOT or a SCOOP-THROW puts it out at once (a whole punch too — it is the biggest punch); the water JET does NOT
##     ("would be overpowered").
##   · FLYING (mid-air): a punch shot, a scoop-throw, a whole punch AND a jet (one or two hands) all put it out at once.
## DK-D8-46 a MEGA fireball (tier 2, the 2-hand one — and the 4-hand SUPER MEGA [decision: the same rule]): ONLY a WHOLE
##   PUNCH ("hole punch") or a DOUBLE water jet (both hands, n = 2) puts it out; a single jet, a punch shot or a scoop-throw
##   does NOT — that water hits the fire and flashes to steam (the parcel ends there, the fireball flies on untouched).
## DK-D8-44 the FIRE > ICE LADDER (fire tier 1 normal / 2 mega / 4 super mega · ice tier 1 icicle / 2 ice ball / 4 mega ice):
##   normal beats the ICICLE (not the ice ball) · MEGA beats the ICE BALL (and the icicle) · SUPER MEGA beats the MEGA ICE BALL
##   (and everything) · ice NEVER beats the mega fireball: mega fire vs mega ice = BOTH end [decision] · otherwise ice wins
##   (the fireball goes out as steam). The winner flies on UNWEAKENED; the loser ends (fire → steam, ice → steam).
const OUT := "out"                     ## the water puts this fire out now
const NONE := "none"                   ## the water does nothing to this fire (a parcel flashes to steam on it — swallowed)

## the water kinds the rules know: parcels ("shot" punch shot, "throw" scoop-throw, "dump" whole punch) and jets ("jet1" one
## hand, "jet2" both hands). Anything else = "" ⇒ the caller keeps the old u-window behaviour (it is not a DK-D8-45/46 source).
static func water_how(kind: String, jet_n := 0) -> String:
	if jet_n > 0: return "jet2" if jet_n >= 2 else "jet1"
	return kind if kind in ["shot", "throw", "dump"] else ""

## DK-D8-45/46: does water of kind `how` put out a fire of kind `fire_kind` ("ball" flying · "held" in a hand · "fist") and
## tier (1 normal · 2 mega · 4 super mega)? → OUT | NONE | "" (not a rule source ⇒ the old window)
static func water_on_fire(how: String, fire_kind: String, fire_tier: int) -> String:
	if how == "": return ""
	var jet := how.begins_with("jet")
	if fire_tier >= 2:                                                  # DK-D8-46: mega + super mega
		return OUT if how == "dump" or how == "jet2" else NONE
	if fire_kind == "ball": return OUT                                  # DK-D8-45 mid-air: every water attack
	return NONE if jet else OUT                                         # DK-D8-45 in the hand: never the jet

## does a parcel that got NONE end as steam on the fire (true) or fly on through it (false)? [decision: it flashes to steam]
const NONE_SWALLOWS := true

## DK-D8-44: a fireball of fire_tier meets an ice projectile of ice_tier → "fire" (the ice ends, the fire flies on) |
## "ice" (the fire goes out, the ice ends as steam) | "both" (both end)
static func fire_vs_ice(fire_tier: int, ice_tier: int) -> String:
	var f := 4 if fire_tier >= 4 else (2 if fire_tier >= 2 else 1)
	var i := 4 if ice_tier >= 4 else (2 if ice_tier >= 2 else 1)
	if f >= 4: return "fire"                                            # super mega beats the mega ice ball (and all ice)
	if f == 2: return "both" if i >= 4 else "fire"                      # mega beats the ice ball; ice never beats the mega
	return "fire" if i == 1 else "ice"                                  # normal beats only the icicle

# ---------------------------------------------------------------- DK-D8-42 FIRE MELTS ICE
## a frozen/slowed player's thaw: their OWN fire (status_fx.THAW_FIRE_MULT: ×2 one hand, ×3 two) and another player's FIRE
## JET on them STACK — the multipliers ADD their extra speed: total = 1 + (own − 1) + JET_THAW_EXTRA[jet n]. The jet never
## hurts them (jets carry no player damage at all — only fireballs do).
const JET_THAW_EXTRA := {1: 2.0, 2: 3.0, 4: 4.0}   ## [tune] a teammate's 1-hand jet = ×3 alone, a 2-hand ×4, a 4-hand ×5
const THAW_MULT_CAP := 6.0             ## [tune] never faster than this, however it stacks (own ×3 + a 4-hand jet = 7 → 6)
const JET_THAW_BODY_R := 0.35          ## m: a body this far off the jet's cone edge is still in it (the torso's half-width)
const JET_MELT_STEP_M := 0.5           ## m: a jet melts ice at points this far apart along its reach …
const JET_TIP_SLACK_M := 0.1           ## … and at its TIP (where a wall/pillar clipped it) with this much more reach
const JET_THAW_TTL_S := 0.35           ## a jet's thaw on a player lasts this long after the last 10 Hz contact (then it stops)
static func thaw_total(own_mult: float, jet_n: int) -> float:
	var extra := 0.0
	if jet_n > 0: extra = float(JET_THAW_EXTRA.get(4 if jet_n >= 4 else (2 if jet_n >= 2 else 1), 2.0))
	return clampf(maxf(own_mult, 1.0) + extra, 1.0, THAW_MULT_CAP)

## ICE PILLARS (ice_streams): a fireball BURST within PILLAR_BURST_R + the pillar's radius of its axis, or a fire JET's cone
## touching it, starts the pillar's melt NOW (its normal melt, 10 s → a puddle). Fire tiers don't matter: any fire melts ice.
const PILLAR_BURST_R := 0.6            ## [tune] m: a burst this close to a pillar's surface melts it
const PILLAR_FIRE_MELT_S := 2.0        ## [tune] s: a pillar fire touched shrinks away over this (its own melt is 20 s)
## SKATE TRAILS (ice_skate): a fireball burst melts every trail section within TRAIL_BURST_R of where it burst.
const TRAIL_BURST_R := 1.2             ## [tune] m
## a fire jet melts trail sections along its cone too (each section the cone touches)
const JET_MELTS_TRAILS := true

## DK-D8-43 FIRE vs SKATER: a burst that melts a trail section among the SKATER_NEAREST_N sections nearest a skater (the trail
## owner, on it) turns their skating OFF — they fall from wherever they are.
const SKATER_NEAREST_N := 2            ## [tune] Zeke: "maybe the nearest two"
const SKATER_NEAR_M := 2.5             ## [tune] m: the melted section must also be within this of the skater's feet

## the distance from p to segment a–b (a pillar's axis, a trail section)
static func seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, b))

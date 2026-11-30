extends "res://scripts/coop_cast.gd"
## ICE CO-OP — the co-op MEGA ICE BALL (6C ice W5, list: none) on the element-neutral coordinator (coop_cast.gd: the same
## FORM / CLOCK (3 s · 5.5 s from the 4th hand) / SUPPORT / CARRY / HELD / GONE rules as fire's megas). Ice's own part:
##   * its ball sizes (water_power ICE_BALL_R) and its throw (water_power.ice_velocity: the mega at MEGA_ICE_MPS);
##   * the RELEASE AGREEMENT (plan §W5): released only when BOTH casters throw within COOP_REL_S (0.25 s [tune]) with
##     directions within COOP_ANG_DEG (35° [tune]) of their mean — otherwise the ball is HELD (a "rest": it stays in the
##     palms; a member that holds its trigger again re-grips, as fire's palm-rest rule).
## Used by ice_casts.gd (server). unit/ice_unit drives it with numbers.
const W := preload("res://scripts/water_power.gd")

func _init() -> void:
	grace_s = W.COOP_REL_S
	rel_ang_deg = W.COOP_ANG_DEG
	rel_all_players = true

func _ball_r(tier: int) -> float: return float(W.ICE_BALL_R[W.ice_key(tier)])
func _throw_v(hand_v: Vector3, tier: int) -> Vector3: return W.ice_velocity(hand_v, tier)

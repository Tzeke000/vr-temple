extends RefCounted
## WATER BENDING 8B — the numbers + pure maths for DEPLOY 8B part 2 (water). Like fire_bend.gd: no nodes, no network — a unit
## suite (harness unit/water8b_unit.gd) drives it with numbers. The world side is water_casts.gd (server-owned parcels + pools).
## Sources: profiles/vr_temple/lumen_docket.md DK-D8-33…38 + specs/firebending_2026-11-17.md §9 (Zeke 11-17 / 11-18).
## [spec] = Zeke's word · [tune] = a starting value (tune in VR) · DECISION = an open point Iris picked, listed for Zeke.
const W := preload("res://scripts/water_power.gd")
const FB := preload("res://scripts/fire_bend.gd")

# ---------------------------------------------------------------- DK-D8-34 water costs (water_power.gd already carries them)
## a punch shot = SHOT_U (1 u) = 1/10 of a full POOL_MAX_U (10 u) pool; a scoop = SCOOP_U = half a shot. Guarded, not re-declared.
static func shots_per_pool() -> int: return int(round(W.POOL_MAX_U / W.SHOT_U))
static func scoops_per_pool() -> int: return int(round(W.POOL_MAX_U / W.SCOOP_U))

# ---------------------------------------------------------------- DK-D8-35 / 36 the HOLE PUNCH (= the whole punch, "dump")
const HOLE_DMG_PER_U := 0.5            ## [tune, Zeke 11-17 working value] damage per u forced out (solo 10 u = 5, co-op 20 u = 10)
const FOUR_FIST_K := 1.25              ## [tune, Zeke offered 8 / 25 / 33 %] all four fists (two players) through a pool ⇒ × this
const FOUR_FIST_SYNC_S := 0.3          ## [tune] the two players' whole punches within this of each other (= W.DUMP_SYNC_S)
const FOUR_FIST_M := 1.6               ## [tune] … with their heads within this (side by side at one pool)
const HOLE_DMG_MAX := 20.0 * HOLE_DMG_PER_U * FOUR_FIST_K * 1.25   ## the server's clamp (a backwashed co-op four-fist + slack)

## the hole punch's damage for u units in flight (× four fists)
static func hole_dmg(u: float, four_fist: bool) -> float:
	if not is_finite(u) or u <= W.EPS: return 0.0
	return u * HOLE_DMG_PER_U * (FOUR_FIST_K if four_fist else 1.0)

## (Zeke 11-20 16:1x "the normal punch does damage as well … PER UNIT OF WATER") ANY parcel reaching a player: the u it still
## carries × HOLE_DMG_PER_U — a punch shot (1 u) 0.5, a scoop-throw (0.5 u) 0.25. The four-fist bonus is the hole punch's
## alone. Water JETS (continuous streams) are not parcels and stay damage-free (DECISION). The element rule: water is
## IMPACT (fire's kinetic side: hurts everyone, water users too) — water has no DoT, so nothing is spared for its own benders.
static func parcel_dmg(u: float, kind: String, four_fist: bool) -> float:
	return hole_dmg(u, four_fist and kind == "dump")

## two whole-punch attempts {id, t, at(head)} — are they the FOUR FISTS? Two different players, close in time and space.
## The teammate's pool may be EMPTY (Zeke: "it's about 4 fists, not a conjoined pool") — the server records the attempt anyway.
static func four_fist(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty() or int(a.id) == int(b.id): return false
	if absf(float(a.t) - float(b.t)) > FOUR_FIST_SYNC_S + 1e-6: return false
	var pa: Vector3 = a.at; var pb: Vector3 = b.at
	return pa.is_finite() and pb.is_finite() and pa.distance_to(pb) <= FOUR_FIST_M

# ---------------------------------------------------------------- DK-D8-33 the CO-OP POOL
## two water players within COOP_LINK_M (heads) who BOTH already have water are LINKED: their pools act as ONE — the server
## keeps the two books EQUAL while linked (so ¼ + full ⇒ each ⅝ — the "equalise on walking apart" falls out, and it is a way
## to give water), the merged capacity is the SUM (each book's own cap stays POOL_MAX_U ⇒ 20 u), either one's punch / scoop
## spends the shared water, and a HOLE PUNCH dumps the WHOLE linked pool (20 u = 10 dmg). Apart past COOP_UNLINK_M = split.
const COOP_LINK_M := 1.5               ## [tune] "close enough" — heads this close link …
const COOP_UNLINK_M := 2.2             ## [tune] … and this far apart unlink (hysteresis: no flicker at the edge)
const COOP_CHECK_S := 0.1              ## server: the link check + equalise cadence

## may a and b be (stay) linked? d = head distance, ua/ub their u, linked = they are linked now
static func coop_ok(d: float, ua: float, ub: float, linked: bool) -> bool:
	if not is_finite(d): return false
	if linked: return d <= COOP_UNLINK_M and (ua + ub) > W.EPS     # a linked pool stays linked while there's water in it
	return d <= COOP_LINK_M and ua > W.EPS and ub > W.EPS          # [spec] both must ALREADY have water (one empty ⇒ no conjoin)

## equalise: both books get half the total (each ≤ POOL_MAX_U because the total ≤ the summed cap)
static func coop_equal(ua: float, ub: float) -> Array:
	var h := (maxf(ua, 0.0) + maxf(ub, 0.0)) * 0.5
	return [h, h]

## the pairing for this tick from the candidates: {id: head} + {id: u} + the current links {id: partner} → new links.
## Greedy nearest-first; each player links to at most one partner (a pool is two players' — three is not in the spec).
static func coop_pairs(heads: Dictionary, us: Dictionary, links: Dictionary) -> Dictionary:
	var out := {}
	for a in links:                                                   # keep the links that still hold
		var b = links[a]
		if out.has(a) or out.has(b) or not heads.has(a) or not heads.has(b): continue
		if coop_ok((heads[a] as Vector3).distance_to(heads[b]), float(us.get(a, 0.0)), float(us.get(b, 0.0)), true):
			out[a] = b; out[b] = a
	var cand := []
	var ids := heads.keys()
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a = ids[i]; var b = ids[j]
			if out.has(a) or out.has(b): continue
			var d: float = (heads[a] as Vector3).distance_to(heads[b])
			if coop_ok(d, float(us.get(a, 0.0)), float(us.get(b, 0.0)), false): cand.append([d, a, b])
	cand.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
	for c in cand:
		if out.has(c[1]) or out.has(c[2]): continue
		out[c[1]] = c[2]; out[c[2]] = c[1]
	return out

# ---------------------------------------------------------------- DK-D8-37 SWIM + WET
const WATER_SWIM_K := 2.0              ## [spec] water users swim DOUBLE a normal person's speed
const STRONG_SWIM_MAX := 1.5           ## [tune] extra strength (strength.gd fresh_factor > 1) swims faster, up to × this
## the swim speed multiplier: × WATER_SWIM_K for a water user, × the strength factor above 1 (never slower than normal)
static func swim_k(power: String, strength_k: float) -> float:
	var s := clampf(strength_k if is_finite(strength_k) else 1.0, 1.0, STRONG_SWIM_MAX)
	return (WATER_SWIM_K if power == "water" else 1.0) * s

## (Zeke 11-20 16:1x) water users are NOT wet just for being water users — "they still have to get wet": a burning water
## user burns until real water reaches them (open water, any water hit, a self-pour — 8A's douse rules). No status shortcut.

# ---------------------------------------------------------------- DK-D8-38 + spec §9 WATER vs WATER (8A's fire IK, same recogniser)
const ELEMENT := "water"
## the earth set → the water move while WATER is the active power. BACKWASH = base → BACK (earth's ball / bow-draw) → WASH
## (earth's straight) · PARRY (earth's parry) · HOLD-LEFT / HOLD-RIGHT (earth's holds).
## (the wire name "wparry" keeps fire's "parry" a FIRE move — one name, one element, so the same-element refusal stays exact)
const MOVE_OF_SET := {"ball": "back", "straight": "wash", "parry": "wparry", "hold_left": "hold_l", "hold_right": "hold_r"}
const SET_OF_MOVE := {"back": "ball", "wash": "straight", "wparry": "parry", "hold_l": "hold_left", "hold_r": "hold_right"}
const CATCH_R := FB.CATCH_R            ## [tune, = fire's 1.75 m] the parcel vs my head when BACK completes
const PARRY_R := 2.0                   ## [tune, spec OPEN "ranges per shot size"] DECISION: one range for every parcel (fire's normal)
const HOLD_R := FB.CATCH_R             ## [tune] the parcel vs my head when a HOLD completes
const BACKWASH_K := 1.25               ## [spec] the caught water comes back as incoming × 1.25 …
const BACKWASH_S := FB.RETURN_BONUS_S  ## (= BC.BOOST_WINDOW_S, 3 s, Zeke 11-21 22:5x) … only if base → back → wash took this or less (slower ⇒ ×1)
const WASH_SPEED := 16.0               ## [tune] m/s where you LOOK (fire's RETURN_SPEED)
const HOLD_MAX_S := FB.HOLD_MAX_S      ## [tune, = fire's 6 s] a caught / held parcel not thrown within this pours out (a puddle)
const HOLD_THROW_MPS := 4.0            ## [tune] a held parcel leaves the hand when the hand moves this fast (earth's ball throw)
const HOLD_THROW_K := 2.0              ## [tune] … and flies at the hand speed × this …
const HOLD_THROW_MAX := 24.0           ## … at most (fire's THROW_MAX_SPEED band)
const SEND_SLACK_M := 1.0             ## client: send back / parry / hold only with an incoming parcel within the range + this (latency)
const HOLD_PALM_M := 0.12              ## a held parcel sits this far out of the palm

## which incoming parcel a move takes: the nearest one within r of the head that is NOT mine and NOT held. parcels = {k: {owner,
## pos, held?}} → k or −1. The same-element rule is the caller's (only a water user's move ever reaches here).
static func pick(parcels: Dictionary, me: int, head: Vector3, r: float) -> int:
	var best := -1; var bd := INF
	for k in parcels:
		var b: Dictionary = parcels[k]
		if b.has("held") or int(b.get("owner", -1)) == me or b.get("pred", false) or int(k) < 0: continue
		var d: float = (b.pos as Vector3).distance_to(head)
		if d <= r and d < bd: best = int(k); bd = d
	return best

## BACKWASH: the u a WASH sends back (×1.25 inside the time limit, else as caught)
static func wash_u(u: float, base_t: float, now: float) -> float:
	return u * (BACKWASH_K if now - base_t <= BACKWASH_S + 1e-6 else 1.0)

## HOLD: the hand ON TOP (higher palm) gets it [spec 11-18] — 0 left, 1 right
static func top_hand(left: Vector3, right: Vector3) -> int:
	return 0 if left.y >= right.y else 1

## a held parcel's throw: the hand's velocity (server-seen) past HOLD_THROW_MPS ⇒ the launch velocity, else ZERO
static func hold_throw(hand_v: Vector3) -> Vector3:
	if not hand_v.is_finite() or hand_v.length() < HOLD_THROW_MPS: return Vector3.ZERO
	return hand_v.normalized() * minf(hand_v.length() * HOLD_THROW_K, HOLD_THROW_MAX)

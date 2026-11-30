extends RefCounted
## WATER LEDGER (6C water W1, plan §2.1 "ONE volume ledger") — the SERVER's record of every unit of power water: each
## player's floating POOL and the reclaimable PUDDLES. Pure: no nodes, no network (water_casts.gd owns one on the server
## and replicates what it says; unit/water_ledger_unit drives it with random op scripts).
##
## Units: shot units (u, water_power.gd). Every change goes through these methods, so the books always balance:
##   held now (Σ pools + Σ puddles) == generated + drawn_open − dried − consumed − left
##     generated  — palm-up increments (the ONLY way new water appears)
##     drawn_open — drawn out of open water (river, fountain, tubs: infinite) or a CONTAINER (Water keeps its volume) — from outside
##     dried      — puddles nobody reclaimed (Zeke Q9: they eventually dry up)
##     consumed   — the steam sink (W5/W6: water that put fire out) — `consume_pool`
##     left       — a player who left took their pool with them (water_casts spills it as a puddle when it can)
##     ice        — (6C ice W7) a melted ICE PILLAR's water, straight into a puddle (Zeke Q14: blizzard/pillar ice is FREE,
##                  so it is NEW water, like generated — booked on its own line so the books still balance)
## A pool never goes over POOL_MAX_U (Zeke Q5: a full pool = 10 normal shots) and nothing goes below 0. A draw from a puddle
## MOVES water (puddle → pool), it never makes any.
const W := preload("res://scripts/water_power.gd")

var pools := {}                        ## player id -> u
var puddles := {}                      ## puddle id -> {at: Vector3, u: float, idle: float, drying: bool, u0: float}
var parcels := {}                      ## (W2) parcel id -> u: water in FLIGHT (a punched shot / dump / thrown scoop) or in a PALM (a scoop)
var tot := {"generated": 0.0, "drawn_open": 0.0, "dried": 0.0, "consumed": 0.0, "left": 0.0, "ice": 0.0}
var _seq := 0
var _pseq := 0
var _last := {}                        ## "id:hand" -> time of that hand's last grant (pacing)
## (7A perf, p7a-perf-1115) puddle ids the CAP dropped (oldest out when a new one is made at PUDDLE_MAX). They vanished from the
## books WITHOUT a tick reporting them, so nobody told the clients: every client kept that puddle's look (drawn, never drying)
## forever — a long skate (melt puddles) piled up hundreds. water_casts drains this on every _send_puddle and tells everyone 0.
var dropped: Array = []

func pool(id: int) -> float: return float(pools.get(id, 0.0))
func room(id: int) -> float: return maxf(W.POOL_MAX_U - pool(id), 0.0)
func full(id: int) -> bool: return room(id) <= W.EPS

func _set_pool(id: int, u: float) -> void:
	if u <= W.EPS: pools.erase(id)
	else: pools[id] = minf(u, W.POOL_MAX_U)

## pacing: may hand `hand` of player `id` have a grant at `now` (s)? Stamps it when yes. A forged 20 Hz stream gets ~1/0.48 s.
func pace_ok(id: int, hand: int, now: float) -> bool:
	var k := "%d:%d" % [id, hand]
	var gap: float = (W.SUCK_STEP_S if hand == W.SUCK_HAND else W.GEN_HOLD_S) * W.GEN_SLACK   # (7A) the two-hand suck's own pace
	if now - float(_last.get(k, -1e9)) < gap: return false
	_last[k] = now
	return true

## palm-up increment: returns what was actually added (0 when full)
func generate(id: int, u := W.GEN_U) -> float:
	var g := clampf(u, 0.0, room(id))
	if g <= W.EPS: return 0.0
	_set_pool(id, pool(id) + g); tot.generated += g
	return g

## palm-down draw from OPEN water (an infinite source outside the ledger)
func draw_open(id: int, u := W.DRAW_U) -> float:
	var g := clampf(u, 0.0, room(id))
	if g <= W.EPS: return 0.0
	_set_pool(id, pool(id) + g); tot.drawn_open += g
	return g

## palm-down draw from a reclaimable PUDDLE: moves min(u, room, what the puddle has); an emptied puddle is gone
func draw_puddle(id: int, pid: int, u := W.DRAW_U) -> float:
	if not puddles.has(pid): return 0.0
	var p: Dictionary = puddles[pid]
	var g := minf(clampf(u, 0.0, room(id)), float(p.u))
	if g <= W.EPS: return 0.0
	p.u = float(p.u) - g; p.idle = 0.0; p.drying = false
	_set_pool(id, pool(id) + g)
	if float(p.u) <= W.EPS: puddles.erase(pid)
	return g

## water leaving a pool onto the ground at `at` (W2: a missed shot / spill; a leaver's pool): feeds a puddle within
## PUDDLE_MERGE_M or makes one. Returns the puddle id (−1 if nothing moved).
func pool_to_puddle(id: int, u: float, at: Vector3) -> int:
	var g := clampf(u, 0.0, pool(id))
	if g <= W.EPS: return -1
	_set_pool(id, pool(id) - g)
	return _into_puddle(at, g)

func _into_puddle(at: Vector3, u: float) -> int:
	for pid in puddles:
		var p: Dictionary = puddles[pid]
		if (p.at as Vector3).distance_to(at) <= W.PUDDLE_MERGE_M:
			var tot_u := float(p.u) + u
			p.at = (p.at as Vector3).lerp(at, u / tot_u)          # volume-weighted centre (as puddles.gd merges)
			p.u = tot_u; p.idle = 0.0; p.drying = false
			return int(pid)
	if puddles.size() >= W.PUDDLE_MAX:                          # full: the oldest dries out at once
		var old: int = puddles.keys()[0]
		tot.dried += float(puddles[old].u); puddles.erase(old)
		dropped.append(old)
	_seq += 1
	puddles[_seq] = {"at": at, "u": u, "idle": 0.0, "drying": false, "u0": u}
	return _seq

## (6C ice W7) a melted ice pillar's water becomes a reclaimable puddle (new, free water — tot.ice) → the puddle id
func ice_to_puddle(at: Vector3, u: float, fast := false) -> int:
	if not is_finite(u) or u <= W.EPS or not at.is_finite(): return -1
	tot.ice += u
	var pid := _into_puddle(at, u)
	if fast and puddles.has(pid): puddles[pid].fast = true         # (7A) skate-trail melt water dries FAST (Zeke 21:15 "LOTS of puddles")
	return pid

## (7A, Zeke: "evaporate faster when skated over") a puddle skated over / made of skate melt dries after PUDDLE_FAST_DRY_S
func mark_fast(pid: int) -> void:
	if puddles.has(pid) and not bool(puddles[pid].get("fast", false)): puddles[pid].fast = true

## the steam sink (W5/W6: water that put a fire out) — returns what was consumed
func consume_pool(id: int, u: float) -> float:
	var g := clampf(u, 0.0, pool(id))
	if g <= W.EPS: return 0.0
	_set_pool(id, pool(id) - g); tot.consumed += g
	return g

## a player left: their pool goes with them (water_casts first spills it as a puddle when it knows where they were)
func remove_player(id: int) -> void:
	tot.left += pool(id); pools.erase(id)
	for h in 2: _last.erase("%d:%d" % [id, h])

## time passes (server, any rate): untouched puddles start drying after PUDDLE_DRY_S and are gone PUDDLE_DRY_FADE_S later.
## Returns the ids of puddles that CHANGED (dried down or gone) — water_casts tells everyone.
func tick(dt: float) -> Array:
	var changed := []
	var gone := []
	for pid in puddles:
		var p: Dictionary = puddles[pid]
		p.idle = float(p.idle) + dt
		var fast := bool(p.get("fast", false))
		if float(p.idle) < (W.PUDDLE_FAST_DRY_S if fast else W.PUDDLE_DRY_S): continue
		if not p.drying: p.drying = true; p.u0 = p.u
		var d := minf(float(p.u0) * dt / (W.PUDDLE_FAST_FADE_S if fast else W.PUDDLE_DRY_FADE_S), float(p.u))
		p.u = float(p.u) - d; tot.dried += d
		if float(p.u) <= W.EPS:
			tot.dried += float(p.u); gone.append(pid)
		changed.append(int(pid))
	for pid in gone: puddles.erase(pid)
	return changed

## the nearest puddle to `at` within `r` (−1 = none)
func puddle_near(at: Vector3, r: float) -> int:
	var best := -1; var bd := r
	for pid in puddles:
		var d := (puddles[pid].at as Vector3).distance_to(at)
		if d <= bd: bd = d; best = int(pid)
	return best

func held() -> float:
	var s := 0.0
	for id in pools: s += float(pools[id])
	for k in parcels: s += float(parcels[k])
	for pid in puddles: s += float(puddles[pid].u)
	return s

## what the books say should be held (generated + drawn − every sink)
func expected() -> float:
	return float(tot.generated) + float(tot.drawn_open) + float(tot.ice) - float(tot.dried) - float(tot.consumed) - float(tot.left)

func balanced(tol := 1e-4) -> bool:
	return absf(held() - expected()) <= tol

# ---------------------------------------------------------------- (6C water W2) PARCELS — water out of a pool, in the air or
# in a palm. It is still in the books (held) until it lands: a splash → a puddle (reclaimable), back into a pool (a scoop let
# go slowly inside it), the steam sink (W6), or lost (flew off the world → booked as dried).

## u (clamped to what the pool has) leaves player id's pool as a new parcel → its id (−1 = nothing moved)
func pool_to_parcel(id: int, u: float) -> int:
	var g := clampf(u, 0.0, pool(id))
	if g <= W.EPS: return -1
	_set_pool(id, pool(id) - g)
	_pseq += 1
	parcels[_pseq] = g
	return _pseq

func parcel(k: int) -> float: return float(parcels.get(k, 0.0))

## a parcel lands at `at`: u of it (−1 = all) becomes puddle water (feeds one within PUDDLE_MERGE_M) → the puddle id
func parcel_to_puddle(k: int, at: Vector3, u := -1.0) -> int:
	var g := parcel(k) if u < 0.0 else clampf(u, 0.0, parcel(k))
	if g <= W.EPS: _drop_if_empty(k); return -1
	parcels[k] = parcel(k) - g
	_drop_if_empty(k)
	return _into_puddle(at, g)

## a scoop let go slowly inside the pool: back into player id's pool (what doesn't fit → returned as overflow, still in the parcel)
func parcel_to_pool(k: int, id: int) -> float:
	var g := minf(parcel(k), room(id))
	if g > W.EPS:
		parcels[k] = parcel(k) - g
		_set_pool(id, pool(id) + g)
	_drop_if_empty(k)
	return g

## W6: part of a parcel put a fire out (steam) — what was consumed
func parcel_consume(k: int, u: float) -> float:
	var g := clampf(u, 0.0, parcel(k))
	if g <= W.EPS: return 0.0
	parcels[k] = parcel(k) - g; tot.consumed += g
	_drop_if_empty(k)
	return g

## a parcel that never landed (off the world / timed out): its water is gone (booked as dried)
func parcel_lost(k: int) -> float:
	var g := parcel(k)
	tot.dried += g; parcels.erase(k)
	return g

## (8B DK-D8-33) a LINKED co-op pool: both books become half the total (water moves between them — nothing made or lost)
func equalise(a: int, b: int) -> float:
	var h := (pool(a) + pool(b)) * 0.5
	_set_pool(a, h); _set_pool(b, h)
	return h

## (8B DK-D8-33) a co-op HOLE PUNCH: player id's whole pool joins parcel k (one flying ball of both pools) → u moved
func pool_into_parcel(id: int, k: int) -> float:
	var g := pool(id)
	if g <= W.EPS or not parcels.has(k): return 0.0
	_set_pool(id, 0.0); parcels[k] = parcel(k) + g
	return g

## (8B DK-D8-38) BACKWASH: the +25 % is NEW water in parcel k (booked as generated, so the books still balance)
func parcel_grow(k: int, u: float) -> float:
	if u <= W.EPS or not parcels.has(k): return 0.0
	parcels[k] = parcel(k) + u; tot.generated += u
	return u

func _drop_if_empty(k: int) -> void:
	if parcels.has(k) and float(parcels[k]) <= W.EPS:
		tot.dried += maxf(float(parcels[k]), 0.0); parcels.erase(k)

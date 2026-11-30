extends RefCounted
## CO-OP CAST — the SHARED, ELEMENT-NEUTRAL CAST COORDINATOR (6C ice W5, list: none; generalised from fire_coop.gd per
## research/water_ice_plan_2026-11-14.md §W5 "generalise fire_coop.gd → coop_cast.gd"). Every rule below is fire's, word for
## word (fire-1112 / 5A / Zeke's 11-12 answers) — fire_coop.gd now EXTENDS this and only names fire's ball sizes + throw.
## An element supplies (override in a subclass): _ball_r(tier) (m radius per tier 1/2/4) and _throw_v(avg hand v, tier) (the
## launch velocity; ZERO = "no throwing motion"). Two element knobs, OFF for fire (so fire's behaviour is unchanged):
##   rel_ang_deg   > 0 ⇒ the RELEASE AGREEMENT also needs every counted release direction within this of their mean, or the
##                 ball is HELD (a "rest" event, why "misaligned") — ice: 35° (plan COOP_ANG_DEG [tune])
##   rel_all_players  true ⇒ the counted releases (the last grace_s) must include a hand of EVERY player in the cast, or the
##                 ball is HELD (why "both must throw") — ice's co-op mega "needs both casters" (plan §W5)
##   grace_s       the release window (fire GRACE_S 0.3; ice COOP_REL_S 0.25 [tune])
## Everything else (FORM / CLOCK / SUPPORT / LAG / CARRY / RELEASE / FEWER / HELD / GONE) — see the rule list below.
##
## (the original fire_coop.gd header, still true for every element:)
## FIRE CO-OP MERGE — the SHARED CAST COORDINATOR (fire-1112, list: VR-241). Spec "Merged casting and cooperation":
## any two eligible palms make a 2-hand mega (one player's two hands OR one hand from each of two players), four make the
## 4-hand tier, three keep the 2-hand tier. The SERVER owns every cross-player cast (membership, tier, charge, cancel,
## release, launch); clients only OFFER their READY palm balls and report their trigger releases. Pure logic: no nodes,
## no network — fire_casts.gd feeds it and acts on the events it returns; unit/fire_coop_unit drives it with numbers.
##
## A player's OWN two-hand merge stays on their rig (power_web_vr.gd, tested since powersfw); this coordinator only FORMS
## a cast when palms of two DIFFERENT players meet (≤ MERGE_DIST_M). Once a cast exists, ANY offered palm (also the
## first players' other hands) joins it when it comes within the ball's support distance of its SURFACE.
##
## Rules (every default here is tunable and listed in the fire report):
##   FORM     two offered palms of different players ≤ MERGE_DIST_M apart (spec ~4 in). Deterministic pairing: closest pair
##            first, ties by key order; a hand is in at most ONE cast and a cast never steals a hand from another.
##   CLOCK    tier 2 READY = 3 s since the MERGE START (the cast's birth; a 3rd hand keeps tier 2 and its clock);
##            tier 4 READY = 5.5 s since the moment the 4th hand joined (NOT added to the 3 s); dropping below four resets
##            the 4-hand clock; 4 → 2/3 hands = tier 2, READY only if its own 3 s are met (D-DOWN: no transition grants
##            readiness its destination tier hasn't earned). The ball is never launchable while not READY.
##   SUPPORT  a member palm may sit up to SUPPORT_MAX_M (+ SUPPORT_SLACK_M) from the ball's SURFACE — the radius grows
##            with the charge, so hands open up naturally. Beyond that = the hand WITHDREW (it leaves the cast). A hand
##            moving AWAY from the ball faster than CANCEL_MPS while outside SUPPORT_MAX_M leaves at once (a quick pull).
##   LAG      the ball follows the members' palm centroid at LAG_K (1/s) — heavy. Controllers are never moved.
##   CARRY    (Zeke 11-12 answer 2) a mega's charge CARRIES OVER when a friend joins: an offer carries `charge` = seconds
##            of 2-hand charge its own-hands merge already had (0 for a lone palm ball). A new cast — and a cast a charged
##            palm joins — takes the MOST-charged ball's progress: the 2-hand clock is back-dated (born = now − charge), so
##            2 s into my own 3 s mega + a friend's hand = the shared ball is ready 1 s later. The carried seconds are capped
##            by how long the server has seen that palm offered (+ CARRY_SLACK_S), so a client can't claim a charge it never
##            held. 2 → 4: the 4-hand tier needs its own 5.5 s from the 4th hand's join (spec) — 2-hand charge never shortens
##            it; the 2-hand progress is kept, so dropping back to 2/3 hands keeps what was earned.
##   RELEASE  a member's trigger let go = its release (with its hand velocity). Released hands REST (Zeke 11-12 answer 4:
##            the ball stays in the palms; only a throw launches it) and stay members. When EVERY member has let go: not
##            READY ⇒ fizzle (never a half-formed launch); READY ⇒ the average of the releases in the last GRACE_S is the
##            throwing motion → ONE launch at the mega's slow speed, or no throwing motion ⇒ "rest" (nothing launched, the
##            ball stays). A resting member that presses its trigger again (offer held=true) is holding again (regrip).
##   FEWER    < 2 member hands ⇒ the cast fizzles; members still holding their trigger get their palm ball back (client).
##   HELD     (Zeke 11-12 decision) a mega charges ONLY while the trigger is held: only a HELD palm (offer held=true) may
##            form a cast, join one or carry its own-hands charge into one — balls RESTING in open palms never merge. While
##            ANY member rests (let go, not thrown) the clock PAUSES: born/four_t slide forward with time, so the earned charge
##            and the ball's size stay exactly where they were (a ball let go stays — the palm-rest rule) and growth resumes
##            when it is held again. A READY ball stays READY. Every member let go before READY ⇒ fizzle (spec).
##            Anti-cheat: the carry cap counts only the time the server has SEEN the palm offered held (held_s), + slack.
##   GONE     a palm not re-offered for PALM_TTL_S (lag, disconnect, power switch, jet/fist started) leaves; peer_gone()
##            removes a player's hands at once.


const MERGE_DIST_M := 0.254             ## (5A, Zeke 11-13: ~10 in, was 4 in) between two palms to BEGIN a merge
const SUPPORT_MAX_M := 0.152            ## spec: palms ~4–6 in from the ball's SURFACE while it grows
const SUPPORT_SLACK_M := 0.10           ## D-SLACK: + this before a slow drift counts as withdrawing (tracking wobble, lag)
const CANCEL_MPS := 1.5                 ## D-CANCEL: a hand leaving the ball faster than this (outside SUPPORT_MAX_M) withdraws now
const GRACE_S := 0.3                    ## D-GRACE: every member must let go within this of the first release (same as own-hands)
const LAG_K := 6.0                      ## the ball follows the hands at this rate (1/s) — heavy, lags (same as own-hands)
const PALM_TTL_S := 0.5                 ## an offer not refreshed for this long is gone (10 Hz stream ⇒ ~5 missed updates)
const CHARGE_S := {2: 3.0, 4: 5.5}      ## spec (data/powers/fire.json tiers agree): 3 s from merge start, 5.5 s from four hands
const CARRY_SLACK_S := 0.2              ## a carried charge may exceed the server-seen offer time by this (network jitter)
const SPENT_S := 2.0                    ## after a launch/fizzle a member's still-arriving offers are ignored this long (or until
										## its client says ready=false) — a spent palm never forms a ghost cast

var palms := {}                         ## "id:hand" -> {id, hand, at, t, v (radial speed est.), cid, since, charge}
var spent := {}                         ## "id:hand" -> until (a launched / fizzled member's hand — offers ignored)
var casts := {}                         ## cid -> {cid, members: ["id:hand"…], at, born, four_t (-1 = <4), tier, ready, rel: {key: {t, vel}} = RESTING members, carried}
var _cid := 0

var grace_s := GRACE_S                  ## (W5) the release window (an element may narrow it: ice 0.25)
var rel_ang_deg := 0.0                  ## (W5) 0 = off (fire); > 0 = counted releases must agree in direction within this
var rel_all_players := false            ## (W5) false (fire); true = every player in the cast must be among the counted releases

## ---- the element's part (fire_coop.gd / ice_coop in ice_casts.gd override these)
func _ball_r(tier: int) -> float: return {1: 0.06, 2: 0.25, 4: 0.625}.get(tier, 0.25)
func _throw_v(hand_v: Vector3, tier: int) -> Vector3:
	return hand_v.normalized() * (4.5 if tier >= 4 else 5.0) if hand_v.length() >= 1.2 and hand_v.is_finite() else Vector3.ZERO

## (W5) the release AGREEMENT: "" = agreed (launch), else why the ball is HELD. Only the releases of the last grace_s count.
func _agree(c: Dictionary, now: float) -> String:
	var dirs: Array = []; var who := {}
	for k in c.rel:
		if now - float(c.rel[k].t) > grace_s: continue
		var vv: Vector3 = c.rel[k].vel
		if vv.length() >= 0.01: dirs.append(vv.normalized())
		who[int(str(k).get_slice(":", 0))] = true
	if rel_all_players:
		for k in c.members:
			if not who.has(int(str(k).get_slice(":", 0))): return "both must throw"
	if rel_ang_deg > 0.0 and dirs.size() >= 2:
		var m := Vector3.ZERO
		for d in dirs: m += d
		if m.length() < 1e-4: return "misaligned"
		m = m.normalized()
		for d in dirs:
			if rad_to_deg(acos(clampf((d as Vector3).dot(m), -1.0, 1.0))) > rel_ang_deg: return "misaligned"
	return ""

static func key(id: int, hand: int) -> String: return "%d:%d" % [id, hand]

static func tier_for(n: int) -> int: return 4 if n >= 4 else (2 if n >= 2 else 1)

## the ball's radius: palm size → 2-hand size over the 2-hand charge, then → 4-hand size over the 4-hand charge
func radius(c: Dictionary, now: float) -> float:
	var p2 := clampf((now - float(c.born)) / CHARGE_S[2], 0.0, 1.0)
	var r := lerpf(_ball_r(1), _ball_r(2), p2)
	if float(c.four_t) >= 0.0:
		r = lerpf(r, _ball_r(4), clampf((now - float(c.four_t)) / CHARGE_S[4], 0.0, 1.0))
	return r

func is_ready(c: Dictionary, now: float) -> bool:
	if int(c.tier) >= 4: return float(c.four_t) >= 0.0 and now - float(c.four_t) >= CHARGE_S[4]
	return now - float(c.born) >= CHARGE_S[2]

func cast_of(id: int, hand: int) -> int:
	return int(palms.get(key(id, hand), {}).get("cid", 0))

## a client's READY palm ball (not jetting, not fisting) at `at`. ready=false = it's no longer offered (trigger let go is
## release(), not this; ready=false is "my ball went away": a jet started, the power switched, the menu opened, snuffed).
## charge = seconds of 2-hand charge this palm's own-hands merge already has (CARRY); held = its trigger is down (false =
## resting in the open palm) — a released member offering held=true again has re-gripped.
func offer(id: int, hand: int, at: Vector3, now: float, ready := true, charge := 0.0, held := true) -> Array:
	var k := key(id, hand)
	if not ready:
		spent.erase(k)
		return _leave(k, "withdrawn", now)
	if spent.has(k):
		if now < float(spent[k]): return []
		spent.erase(k)
	var p: Dictionary = palms.get(k, {"id": id, "hand": hand, "cid": 0, "v": 0.0, "since": now, "held_s": 0.0})
	if held and bool(p.get("held", false)) and p.has("t") and now > float(p.t):   # server-SEEN held time (both ends held)
		p.held_s = float(p.held_s) + minf(now - float(p.t), PALM_TTL_S)
	p.held = held
	p.charge = clampf(charge if is_finite(charge) else 0.0, 0.0, minf(CHARGE_S[2], float(p.held_s) + CARRY_SLACK_S))
	if held and int(p.cid) != 0:
		var hc: Dictionary = casts.get(int(p.cid), {})
		if not hc.is_empty() and hc.rel.has(k): hc.rel.erase(k)    # REGRIP: holding again (it can throw it next)
	if p.has("at") and now > float(p.t):
		var c: Dictionary = casts.get(int(p.cid), {})
		if not c.is_empty():                                      # radial speed (+ = away from the ball)
			var d0: float = (p.at as Vector3).distance_to(c.at); var d1: float = at.distance_to(c.at)
			p.v = (d1 - d0) / maxf(now - float(p.t), 0.02)
	p.at = at; p.t = now
	palms[k] = p
	return []

## a member let go of its trigger (vel = its world hand velocity). A non-member's release means nothing here.
func release(id: int, hand: int, vel: Vector3, now: float) -> Array:
	var k := key(id, hand)
	var p: Dictionary = palms.get(k, {})
	if p.is_empty() or int(p.cid) == 0: palms.erase(k); return []
	var c: Dictionary = casts[int(p.cid)]
	c.rel[k] = {"t": now, "vel": vel if vel.is_finite() else Vector3.ZERO}
	return _try_launch(c, now)

func peer_gone(id: int, now: float) -> Array:
	var out: Array = []
	for k in palms.keys(): if int(palms[k].id) == id: out.append_array(_leave(k, "gone", now))
	return out

## advance everything: stale offers, support distances, lag, tiers, readiness, new pairings. Returns events.
func step(now: float, dt: float) -> Array:
	var out: Array = []
	for k in spent.keys(): if now >= float(spent[k]): spent.erase(k)
	for k in palms.keys():
		if palms.has(k) and now - float(palms[k].t) > PALM_TTL_S: out.append_array(_leave(k, "stale", now))
	for cid in casts.keys():
		if not casts.has(cid): continue
		var c: Dictionary = casts[cid]
		var paused := _paused(c)                                  # HELD: a resting member freezes the charge where it is
		var el := maxf(now - float(c.get("tick", now)), 0.0)
		if paused and el > 0.0:
			c.born = float(c.born) + el
			if float(c.four_t) >= 0.0: c.four_t = float(c.four_t) + el
		c.tick = now
		var r := radius(c, now)
		for k in (c.members as Array).duplicate():
			var p: Dictionary = palms[k]                          # (resting members too: they still offer their palm)
			var gap: float = (p.at as Vector3).distance_to(c.at) - r
			if gap > SUPPORT_MAX_M + SUPPORT_SLACK_M or (gap > SUPPORT_MAX_M and float(p.v) > CANCEL_MPS):
				out.append_array(_leave(k, "pulled away", now))
				if not casts.has(cid): break
		if not casts.has(cid): continue
		var mid := _centroid(c)
		c.at = (c.at as Vector3).lerp(mid, clampf(LAG_K * dt, 0.0, 1.0))
		var rdy := is_ready(c, now)
		if rdy and not bool(c.ready): out.append({"ev": "ready", "cid": cid, "tier": int(c.tier)})
		c.ready = rdy
	for cid in casts.keys(): out.append_array(_join_free(int(cid), now))   # JOIN before FORM: free palms at an existing
	out.append_array(_pair(now))                                             # ball join it — never a 2nd cast inside it
	return out

# ---------------------------------------------------------------- internals
## HELD: does this cast's charge stand still? (any member resting: let go, or offering held=false)
func _paused(c: Dictionary) -> bool:
	if not (c.rel as Dictionary).is_empty(): return true
	for k in c.members: if not bool(palms.get(k, {}).get("held", true)): return true
	return false

func _centroid(c: Dictionary) -> Vector3:
	var s := Vector3.ZERO
	for k in c.members: s += palms[k].at
	return s / float(maxi((c.members as Array).size(), 1))

func _free_keys() -> Array:
	var ks: Array = []
	for k in palms: if int(palms[k].cid) == 0 and bool(palms[k].get("held", true)): ks.append(k)   # HELD palms only
	ks.sort()
	return ks

## a player's OWN two-hand merge as the server sees it: both their palms free + offering a carried charge (> 0) + close
## enough to hold one ball. Returns {mid, r, charge, keys} or {} (CARRY: a friend's palm at ITS SURFACE joins it).
func _own_ball(id: int) -> Dictionary:
	var k0 := key(id, 0); var k1 := key(id, 1)
	if not (palms.has(k0) and palms.has(k1)) or int(palms[k0].cid) != 0 or int(palms[k1].cid) != 0: return {}
	if not (bool(palms[k0].get("held", true)) and bool(palms[k1].get("held", true))): return {}   # HELD: a resting mega isn't taken over
	var ch := minf(float(palms[k0].get("charge", 0.0)), float(palms[k1].get("charge", 0.0)))
	if ch <= 0.0: return {}
	var a: Vector3 = palms[k0].at; var b: Vector3 = palms[k1].at
	var r := lerpf(_ball_r(1), _ball_r(2), clampf(ch / CHARGE_S[2], 0.0, 1.0))
	if a.distance_to(b) > 2.0 * (r + SUPPORT_MAX_M + SUPPORT_SLACK_M): return {}
	return {"mid": (a + b) * 0.5, "r": r, "charge": ch, "keys": [k0, k1]}

## FORM: (1) a friend's free palm at the SURFACE of a player's own charging mega (≤ SUPPORT_MAX_M) takes that ball over
## WITH its charge (CARRY) — 3 hands, tier 2; (2) the closest pair of free palms of DIFFERENT players within MERGE_DIST_M,
## repeatedly. Deterministic: players by id, palms by key.
func _pair(now: float) -> Array:
	var out: Array = []
	var ids: Array = []
	for k in palms: if not (int(palms[k].id) in ids): ids.append(int(palms[k].id))
	ids.sort()
	for id in ids:
		var ob := _own_ball(id)
		if ob.is_empty(): continue
		var best := ""; var bd := INF
		for k in _free_keys():
			if int(palms[k].id) == id: continue
			var g: float = (palms[k].at as Vector3).distance_to(ob.mid) - float(ob.r)
			if g <= SUPPORT_MAX_M and g < bd - 1e-6: bd = g; best = k
		if best == "": continue
		_cid += 1
		var mem: Array = (ob["keys"] as Array) + [best]
		var carry := maxf(float(ob.charge), float(palms[best].get("charge", 0.0)))
		var c := {"cid": _cid, "members": mem, "born": now - carry, "four_t": -1.0, "tier": 2, "ready": false,
			"rel": {}, "at": ob.mid, "carried": carry, "tick": now}
		casts[_cid] = c
		for k in mem: palms[k].cid = _cid; palms[k].v = 0.0
		out.append({"ev": "form", "cid": _cid, "members": mem.duplicate(), "at": c.at, "carried": carry, "own_ball": id})
		out.append_array(_retier(c, now))
		out.append_array(_join_free(_cid, now))
	while true:
		var ks := _free_keys()
		var best := []
		var bd := INF
		for a in ks.size():
			for b in range(a + 1, ks.size()):
				var pa: Dictionary = palms[ks[a]]; var pb: Dictionary = palms[ks[b]]
				if int(pa.id) == int(pb.id): continue
				var d: float = (pa.at as Vector3).distance_to(pb.at)
				if d <= MERGE_DIST_M and d < bd - 1e-6: bd = d; best = [ks[a], ks[b]]
		if best.is_empty(): break
		_cid += 1
		var carry := maxf(float(palms[best[0]].get("charge", 0.0)), float(palms[best[1]].get("charge", 0.0)))
		var c := {"cid": _cid, "members": best.duplicate(), "born": now - carry, "four_t": -1.0, "tier": 2, "ready": false,
			"rel": {}, "at": Vector3.ZERO, "carried": carry, "tick": now}
		casts[_cid] = c
		for k in best: palms[k].cid = _cid; palms[k].v = 0.0
		c.at = _centroid(c)
		out.append({"ev": "form", "cid": _cid, "members": best.duplicate(), "at": c.at, "carried": carry})
		out.append_array(_join_free(_cid, now))                   # the rest of the hands right there join THIS cast before
	return out                                                     # any other pair may form (4 palms at once = ONE cast of 4)

## JOIN: a free palm within the support distance of a cast's surface joins it (the first players' other hands, a 4th…)
func _join_free(cid: int, now: float) -> Array:
	var out: Array = []
	var c: Dictionary = casts.get(cid, {})
	if c.is_empty(): return out
	var r := radius(c, now)
	for k in _free_keys():
		if (c.members as Array).size() >= 4: break
		var p: Dictionary = palms[k]
		if (p.at as Vector3).distance_to(c.at) - r <= SUPPORT_MAX_M:
			c.members.append(k); p.cid = cid; p.v = 0.0
			var carry := float(p.get("charge", 0.0))                # CARRY: a more-charged joining ball lifts the 2-hand clock
			if now - carry < float(c.born): c.born = now - carry; c.carried = carry
			out.append({"ev": "join", "cid": cid, "key": k, "n": (c.members as Array).size(), "carried": carry})
			out.append_array(_retier(c, now))
	return out

func _retier(c: Dictionary, now: float) -> Array:
	var n := (c.members as Array).size()
	var t := tier_for(n)
	if n >= 4 and float(c.four_t) < 0.0: c.four_t = now
	if n < 4: c.four_t = -1.0
	if t == int(c.tier): return []
	c.tier = t
	c.ready = is_ready(c, now)
	return [{"ev": "tier", "cid": int(c.cid), "tier": t, "n": n, "ready": bool(c.ready)}]

func _leave(k: String, why: String, now: float) -> Array:
	var p: Dictionary = palms.get(k, {})
	palms.erase(k)
	if p.is_empty() or int(p.cid) == 0: return []
	var c: Dictionary = casts.get(int(p.cid), {})
	if c.is_empty(): return []
	c.members.erase(k); c.rel.erase(k)
	var out: Array = [{"ev": "leave", "cid": int(c.cid), "key": k, "why": why}]
	if (c.members as Array).size() < 2:
		casts.erase(int(c.cid))
		for m in c.members: if palms.has(m): palms[m].cid = 0
		out.append({"ev": "fizzle", "cid": int(c.cid), "why": "fewer than two hands (%s)" % why, "restore": (c.members as Array).duplicate(), "at": c.at})
		return out
	out.append_array(_retier(c, now))
	if not c.rel.is_empty(): out.append_array(_try_launch(c, now, true))
	return out

## every member has let go ⇒ launch / rest / fizzle. by_leave = a holder LEFT (pulled away), nobody released just now: it
## completes a throw only when the others' releases are recent; otherwise nothing happens (a leave is never a throw, and
## never fizzles a resting ball either).
func _try_launch(c: Dictionary, now: float, by_leave := false) -> Array:
	for k in c.members: if not c.rel.has(k): return []
	var cid := int(c.cid)
	var ready := is_ready(c, now)
	if by_leave and not ready: return []
	var v := Vector3.ZERO
	if ready:                                                     # the throwing motion = the releases of the last GRACE_S
		var avg := Vector3.ZERO; var n := 0
		for k in c.rel: if now - float(c.rel[k].t) <= grace_s: avg += c.rel[k].vel; n += 1
		if n > 0: v = _throw_v(avg / float(n), int(c.tier))
		if v != Vector3.ZERO:                                     # (W5) element release agreement — off for fire
			var held_why := _agree(c, now)
			if held_why != "":
				if by_leave: return []
				return [{"ev": "rest", "cid": cid, "tier": int(c.tier), "at": c.at, "why": held_why}]
		if v == Vector3.ZERO:                                     # no throw: the ball STAYS in the (open) palms (Zeke 11-12)
			if by_leave: return []
			return [{"ev": "rest", "cid": cid, "tier": int(c.tier), "at": c.at}]
	casts.erase(cid)
	for k in c.members: palms.erase(k); spent[k] = now + SPENT_S  # every member let go: their palms are empty now
	if not ready:
		return [{"ev": "fizzle", "cid": cid, "why": "released before ready", "restore": [], "at": c.at}]
	return [{"ev": "launch", "cid": cid, "tier": int(c.tier), "at": c.at, "vel": v, "members": (c.members as Array).duplicate()}]

## compact state for clients (drawing + "my hand is in a co-op cast")
func describe(now: float) -> Array:
	var out: Array = []
	for cid in casts:
		var c: Dictionary = casts[cid]
		out.append({"cid": int(cid), "members": (c.members as Array).duplicate(), "at": c.at, "r": radius(c, now),
			"tier": int(c.tier), "ready": is_ready(c, now), "resting": (c.rel.keys() as Array)})
	return out

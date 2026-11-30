extends Node
## STATUS EFFECTS — slows + freeze (6C water W4, list: none). /root/Net/Powers/Status. ONE module for every power that slows or
## freezes (ice W5/W7, earth/fire later). Plan research/water_ice_plan_2026-11-14.md §W4 + §2.3, Zeke's 11-14 answers:
##   Q7 a slow applies to WALKING, JET FLIGHT and EARTH SPRINT · STRONGEST SLOW ONLY (25 % + 25 % = 25 %, 25 % + 50 % = 50 %;
##   each has its own expiry — when the 50 % ends the 25 % is back) · Q8 FROZEN = no walk / jet / cast; head + hands stay
##   tracked; gravity + knockback still move me (an ice block, not an anchor); frozen props stay physical + knockable ·
##   Q1 icicle slow 3 s · co-op mega ice ball: freeze 2 s then THAW over 4 s · co-op blizzard: thaw 4 s (+ the 2 s post-contact
##   freeze). A thaw = a slow that starts when the freeze ends and FADES linearly to 0 over its time.
##
## PURE CORE (static, no nodes — unit/status_fx_unit drives it with numbers): a target's state is a Dictionary
##   {slows: {src -> {pct, t0, dur, decay}}, frozen_until, bliz: {level, last}}
## effective slow = max(every active entry's pct) — NOTHING ever adds two slows (a grep guard in the unit suite fails on a
## "slow +=" / "pct +=" anywhere in scripts/ outside the blizzard accumulator, which grows its OWN level).
##
## AUTHORITY (plan §2.5): the SERVER (offline: me) owns every status. It tells everyone the target's entries on CHANGE
## (_status_down: pct, start/left relative to now — each client re-bases them on its own clock, so a decaying thaw needs no
## 10 Hz stream). Each CLIENT applies its own (it owns its movement): rig_xr max_speed, player_flat speed, the arm-swing,
## the jets' thrust + top speed, the bot's glide — all × my_mult(); frozen ⇒ power_web_vr casts nothing. The server CHECKS:
## a slowed player whose server-seen head moves faster across the ground than the slowed budget allows is flagged
## ("slow_ignored" in Net.safe_counts + a [netsafe] line) — flag only, never a kick (knockback / rides can look like it).
## No kind / numbers are invented here: the powers decide pct + time; this module only keeps, combines and tells.

const CE := preload("res://scripts/cross_element.gd")   ## (fb8b-cross-1120) DK-D8-42 jet thaw stacking + its cap
const MAX_PCT := 0.95                  ## a slow never stops a player outright (that is what freeze is for)
const EPS := 1e-4
const BLIZ_DECAY := 0.5                ## [tune] the blizzard build-up drains this much (of 1) per s once the stream stops touching
const BLIZ_GRACE_S := 0.25             ## [tune] … after this long without contact (a stream flicker isn't a stop)
const SLOW_DAMP := 4.0                 ## [tune] a slowed PROP gets this × pct extra linear damping
const FROZEN_PROP_DAMP := 6.0          ## [tune] a frozen prop: heavy damping (lin + ang) — still physical, still knockable (Q8)
const CHECK_S := 0.5                   ## server: the slowed-speed check window
const CHECK_FULL_MPS := 9.0            ## [tune] an unslowed player's top speed over the GROUND without jets (sprint 8, the bot 9)
const CHECK_JET_MPS := 36.0            ## … with jets (fire / water two-jet flight)
const CHECK_SLACK := 1.3               ## × the slowed budget, + CHECK_PAD_MPS (head bob, lag bursts)
const CHECK_PAD_MPS := 0.6
const CHECK_KNOCK_S := 1.5             ## a knock / freeze shove in the last this-many s ⇒ no check (physics moved them)
const TEST_ENV := "LUMEN_TEST_STATUS"  ## (TESTS) a server started with this = "1" honours _test_status_up (mp/statusmp); never set live

# ---------------------------------------------------------------- the pure core
static func st_new() -> Dictionary:
	return {"slows": {}, "frozen_until": -INF, "bliz": {"level": 0.0, "last": -INF}}

## a slow of pct (0..MAX_PCT) for dur s from src, starting at t0 (default now). The SAME src replaces its old entry (a second
## icicle refreshes the icicle slow — it never stacks). decay = the pct fades linearly to 0 over dur (a thaw).
static func add_slow(st: Dictionary, src: String, pct: float, dur: float, now: float, decay := false, t0 := NAN) -> void:
	if not is_finite(pct) or not is_finite(dur) or dur <= 0.0 or pct <= 0.0: return
	var start := now if is_nan(t0) else t0
	(st.slows as Dictionary)[src] = {"pct": clampf(pct, 0.0, MAX_PCT), "t0": start, "dur": dur, "decay": decay}

## an entry's pct at `now` (0 before it starts / after it ends; a decaying one fades to 0)
static func entry_pct(e: Dictionary, now: float) -> float:
	var t0 := float(e.t0); var d := float(e.dur)
	if now < t0 - EPS or now >= t0 + d: return 0.0
	if bool(e.decay): return float(e.pct) * clampf(1.0 - (now - t0) / d, 0.0, 1.0)
	return float(e.pct)

## the effective slow (0..MAX_PCT): the STRONGEST active entry — never a sum
static func slow_pct(st: Dictionary, now: float) -> float:
	var m := 0.0
	for k in st.slows: m = maxf(m, entry_pct(st.slows[k], now))
	return m

## freeze for dur s, then (optional) a thaw: a slow of then_pct that FADES to 0 over then_dur, starting when the freeze ends.
## A second freeze while frozen extends to the later end (never shortens one).
static func freeze(st: Dictionary, dur: float, now: float, then_pct := 0.0, then_dur := 0.0, src := "thaw") -> void:
	if not is_finite(dur) or dur <= 0.0: return
	var until := maxf(float(st.frozen_until), now + dur)
	st.frozen_until = until
	if then_pct > 0.0 and then_dur > 0.0: add_slow(st, src, then_pct, then_dur, now, true, until)

static func frozen(st: Dictionary, now: float) -> bool:
	return now < float(st.frozen_until)

## what my locomotion is multiplied by: 0 frozen, else 1 − the strongest slow
static func mult(st: Dictionary, now: float) -> float:
	return 0.0 if frozen(st, now) else 1.0 - slow_pct(st, now)

## drop what has ended. true = something changed (the server re-sends)
static func prune(st: Dictionary, now: float) -> bool:
	var ch := false
	for k in (st.slows as Dictionary).keys():
		var e: Dictionary = st.slows[k]
		if now >= float(e.t0) + float(e.dur): st.slows.erase(k); ch = true
	if float(st.frozen_until) > -INF and now >= float(st.frozen_until): st.frozen_until = -INF; ch = true
	return ch

static func idle(st: Dictionary) -> bool:
	return (st.slows as Dictionary).is_empty() and float(st.frozen_until) == -INF and float(st.bliz.level) <= EPS and not bool(st.bliz.get("frozen", false))

## THE BLIZZARD ACCUMULATOR (plan §2.3's one exception): a stream touching the target grows its OWN build-up level (0..1) at
## `rate`/s; it drains BLIZ_DECAY/s after BLIZ_GRACE_S without contact. Its slow = level × cap, kept as the entry "blizzard"
## — combined with the others by max like any slow. Returns true when the level reached 1 THIS step (the caller freezes).
static func bliz_step(st: Dictionary, now: float, dt: float, contact: bool, rate: float, cap: float) -> bool:
	var b: Dictionary = st.bliz
	var was := float(b.level)
	if contact:
		b.level = clampf(was + rate * dt, 0.0, 1.0); b.last = now
	elif now - float(b.last) > BLIZ_GRACE_S:
		b.level = clampf(was - BLIZ_DECAY * dt, 0.0, 1.0)
	var lv := float(b.level)
	if lv > EPS: add_slow(st, "blizzard", lv * clampf(cap, 0.0, MAX_PCT), 3600.0, now)
	else: (st.slows as Dictionary).erase("blizzard")
	return was < 1.0 - EPS and lv >= 1.0 - EPS

## (6C ice W7) THE BLIZZARD ACCUMULATOR in PERCENT terms — what the live blizzard uses (bliz_step above is W4's level×cap
## form, kept for its suite). st.bliz.level IS the slow (0..1). Zeke's 11-14 answers + plan §W7:
##   contact: level += rate × dt (rate = Σ of the touching streams' pp/s), held under the HIGHEST touching cap (a level above
##     the cap — a stronger stream just left — wears down to it, never snaps) · a level that reaches 1 (only a CO-OP stream's cap
##     is 1) = FROZEN: frozen for BLIZ_COOP_HOLD_S (2 s) after the LAST contact, then a thaw BLIZ_COOP_THAW → 0 over 4 s
##   no contact (after BLIZ_GRACE_S): wears off LINEARLY to 0 over BLIZ_WEAR_S (3 s) from where it was [spec].
## The "blizzard" entry is max-combined with every other slow. Returns true on the tick it FREEZES.
const Wp := preload("res://scripts/water_power.gd")
static func bliz_tick(st: Dictionary, now: float, dt: float, contact: bool, rate: float, cap: float) -> bool:
	var b: Dictionary = st.bliz
	var was := float(b.level)
	var froze := false
	if contact:
		b.last = now; b.stop_lv = -1.0
		if was > cap + EPS: b.level = maxf(cap, was - maxf(was, 0.05) / Wp.BLIZ_WEAR_S * dt)
		else: b.level = minf(was + rate * dt, cap)
		if float(b.level) >= 1.0 - EPS:
			b.level = 1.0
			froze = not bool(b.get("frozen", false)); b.frozen = true
			var until := maxf(float(st.frozen_until), now + Wp.BLIZ_COOP_HOLD_S)
			st.frozen_until = until
			add_slow(st, "bliz_thaw", Wp.BLIZ_COOP_THAW, Wp.BLIZ_COOP_THAW_S, now, true, until)
	elif now - float(b.last) > BLIZ_GRACE_S:
		if bool(b.get("frozen", false)): b.level = 0.0; b.frozen = false; b.stop_lv = -1.0   # the freeze + thaw take over
		elif was > EPS:
			if float(b.get("stop_lv", -1.0)) < 0.0: b.stop_lv = was
			b.level = maxf(was - float(b.stop_lv) / Wp.BLIZ_WEAR_S * dt, 0.0)
			if float(b.level) <= EPS: b.level = 0.0; b.stop_lv = -1.0
		else: b.level = 0.0
	var lv := float(b.level)
	if lv > EPS and not bool(b.get("frozen", false)): add_slow(st, "blizzard", minf(lv, MAX_PCT), 3600.0, now)
	else: (st.slows as Dictionary).erase("blizzard")
	return froze

## (d7b-rest-1115, Zeke 11-14 21:08: "if you're a fire user and you've been frozen solid or … slowed down at all … casting two
## fireballs in your hand will help it melt faster"; D7 answer: thaw ×3) FIRE THAW: while a fire user holds fire in n hands,
## every freeze + slow on them runs out THAW_FIRE_MULT[n]× as fast — time on them ages (mult − 1) × dt EXTRA per tick:
##   frozen_until and every entry's t0 move earlier by the same amount (a thaw that starts when the freeze ends stays glued to
##   it; a decaying thaw fades mult× faster; a flat icicle slow ends mult× sooner) · the blizzard build-up WEARING OFF (no
##   contact, past the grace) wears mult× faster · a stream still TOUCHING me is not out-melted (bliz_tick re-pins the freeze /
##   the level every tick — fire in your palm doesn't beat a blizzard in your face). The "blizzard" entry itself is level-driven
##   (dur 3600) — never aged. Returns true when anything changed (the server re-sends).
const THAW_FIRE_MULT := {0: 1.0, 1: 2.0, 2: 3.0}   ## [tune] Zeke: TWO fireballs = ×3; one hand = ×2 (halfway, FLAGGED for him)
static func thaw_mult(hands: int) -> float:
	return float(THAW_FIRE_MULT.get(clampi(hands, 0, 2), 1.0))

static func thaw_step(st: Dictionary, now: float, dt: float, mult: float, contact := false) -> bool:
	if not is_finite(dt) or not is_finite(mult) or dt <= 0.0 or mult <= 1.0: return false
	var extra := dt * (minf(mult, CE.THAW_MULT_CAP) - 1.0)   # never faster than the cap, whatever a caller passes (×3 own fire; fb8b-cross: + a teammate's jet)
	var ch := false
	if float(st.frozen_until) > -INF and now < float(st.frozen_until):
		st.frozen_until = float(st.frozen_until) - extra; ch = true
	for k in st.slows:
		if k == "blizzard": continue
		var e: Dictionary = st.slows[k]
		if now < float(e.t0) + float(e.dur): e.t0 = float(e.t0) - extra; ch = true
	var b: Dictionary = st.bliz
	if not contact and not bool(b.get("frozen", false)) and float(b.get("stop_lv", -1.0)) > 0.0 and float(b.level) > EPS:
		b.level = maxf(float(b.level) - float(b.stop_lv) / Wp.BLIZ_WEAR_S * dt * (minf(mult, CE.THAW_MULT_CAP) - 1.0), 0.0); ch = true
	return ch

## the wire form: [[src, pct, start_in, dur, decay], …], frozen_left (relative to now — re-based on the receiver's clock)
static func pack(st: Dictionary, now: float) -> Array:
	var es := []
	for k in st.slows:
		var e: Dictionary = st.slows[k]
		es.append([str(k), float(e.pct), float(e.t0) - now, float(e.dur), bool(e.decay)])
	return [es, maxf(float(st.frozen_until) - now, 0.0) if float(st.frozen_until) > -INF else 0.0]

static func unpack(w: Array, now: float) -> Dictionary:
	var st := st_new()
	if w.size() < 2 or not (w[0] is Array): return st
	for e in w[0]:
		if not (e is Array) or e.size() < 5: continue
		var pct := float(e[1]); var dur := float(e[3])
		if not is_finite(pct) or not is_finite(dur) or dur <= 0.0 or dur > 3600.0: continue
		add_slow(st, str(e[0]), pct, dur, now, bool(e[4]), now + clampf(float(e[2]), -3600.0, 60.0))
	var fl := float(w[1])
	if is_finite(fl) and fl > 0.0: st.frozen_until = now + minf(fl, 60.0)
	return st

# ---------------------------------------------------------------- the node (server-owned states, client copies)
var targets := {}                      ## server (offline: me): player key -> st
var known := {}                        ## everyone: player key -> st (the server's latest word, re-based on my clock)
var props := {}                        ## server: prop instance id -> {body, st, ld, ad}
var log: Array = []                    ## tests: {ev, …}
var stats := {"sent": 0, "got": 0, "flagged": 0, "test_refused": 0, "props": 0}
var test_ignore := false               ## (TESTS, a cheating client) my own movement ignores my slow — the server must flag it
var _chk := {}                         ## server: id -> {at, t, knock_t}
var _tick := 0.0

static func now_s() -> float: return Time.get_ticks_msec() / 1000.0
func _auth() -> bool: return not Net.online() or Net.is_server
func _clog(e: Dictionary) -> void:
	log.append(e)
	if log.size() > 200: log.pop_front()

## --- the client side: what MY movement uses
func my_key() -> int: return Net.powers.my_key() if Net.powers else 0
func my_state() -> Dictionary: return known.get(my_key(), {})
func my_mult() -> float:
	if test_ignore: return 1.0
	var st: Dictionary = my_state()
	return 1.0 if st.is_empty() else mult(st, now_s())
func my_slow() -> float:
	var st: Dictionary = my_state()
	return 0.0 if st.is_empty() else slow_pct(st, now_s())
func my_frozen() -> bool:
	if test_ignore: return false
	var st: Dictionary = my_state()
	return not st.is_empty() and frozen(st, now_s())
func frozen_of(id: int) -> bool:
	var st: Dictionary = known.get(id, {})
	return not st.is_empty() and frozen(st, now_s())
func slow_of(id: int) -> float:
	var st: Dictionary = known.get(id, {})
	return 0.0 if st.is_empty() else slow_pct(st, now_s())

## --- the server side: the powers call these (ice W5/W7 …)
func add_slow_to(id: int, src: String, pct: float, dur: float, decay := false) -> void:
	if not _auth(): return
	var st: Dictionary = targets.get(id, st_new())
	add_slow(st, src, pct, dur, now_s(), decay)
	targets[id] = st; _clog({"ev": "slow", "id": id, "src": src, "pct": pct, "dur": dur}); _send(id)

## (W7) a blizzard touches target id THIS tick with the combined [rate, cap] (ice_streams.gd, server). status_fx steps every
## accumulator each physics tick (contact = touched within BLIZ_TOUCH_S) and re-sends a changing one at BLIZ_SEND_HZ.
const BLIZ_TOUCH_S := 0.12
const BLIZ_SEND_S := 0.1
var _bliz_touch := {}                  ## server: id -> {rate, cap, t}
var _bliz_sent := {}                   ## server: id -> last send time
var _bliz_sent_lv := {}                ## server: id -> the level last sent
func bliz_touch(id: int, rate: float, cap: float) -> void:
	if not _auth(): return
	_bliz_touch[id] = {"rate": rate, "cap": cap, "t": now_s()}
	if not targets.has(id): targets[id] = st_new()
func bliz_level(id: int) -> float:
	return float(targets[id].bliz.level) if targets.has(id) else 0.0

func _bliz_frame(dt: float) -> void:
	var now := now_s()
	for id in targets.keys():
		var st: Dictionary = targets[id]
		var tc: Dictionary = _bliz_touch.get(id, {})
		var contact := not tc.is_empty() and now - float(tc.t) <= BLIZ_TOUCH_S
		if not contact and float(st.bliz.level) <= EPS and not bool(st.bliz.get("frozen", false)): continue
		var before := float(st.bliz.level)
		var froze := bliz_tick(st, now, dt, contact, float(tc.get("rate", 0.0)), float(tc.get("cap", 0.0)))
		# (mp6c-1114, mp/blizmp T1) compared with the level LAST SENT, not last tick's: a level that reached its cap inside the
		# 10 Hz throttle stopped changing, so its final step was never sent — every client showed 24.1 % for a 25 % slow (and
		# walked by it) until the stream stopped
		var lv := float(st.bliz.level)
		if froze:
			_clog({"ev": "bliz_freeze", "id": id}); note_knock(id); _send(id); _bliz_sent[id] = now; _bliz_sent_lv[id] = lv
		elif absf(lv - float(_bliz_sent_lv.get(id, 0.0))) > EPS and now - float(_bliz_sent.get(id, -INF)) >= BLIZ_SEND_S:
			_send(id); _bliz_sent[id] = now; _bliz_sent_lv[id] = lv
		elif lv <= EPS and before > EPS: _send(id); _bliz_sent_lv[id] = 0.0
	for id in _bliz_touch.keys(): if now - float(_bliz_touch[id].t) > 2.0: _bliz_touch.erase(id)

## (d7b-rest-1115) FIRE THAW, the node side. Each client tells the server how many of its hands hold fire right now (a charging
## / READY / resting ball, a fist or a jet — or, while FROZEN, a hand holding its trigger: the one cast a frozen fire user still
## has is melting themselves out). Sent on change + every THAW_KEEP_S while > 0; the server forgets a hand count older than
## THAW_STALE_S (a client that went quiet can't leave a thaw running). Server checks: a known peer · their power IS fire ·
## 0..2 hands. Then every physics tick thaw_step(…, thaw_mult(n)) on their state, re-sent at most every THAW_SEND_S.
## (A modded client could claim fire it isn't holding: the most it buys is the ×3 thaw — flagged, not hard-checked.)
const THAW_KEEP_S := 0.5
const THAW_STALE_S := 1.2
const THAW_SEND_S := 0.25
var _fire_hands := {}                  ## server: id -> {n, t}
var _thaw_sent := {}                   ## server: id -> last send time
var _my_fire_n := 0                    ## client: the count I last told the server …
var _my_fire_t := -INF                 ## … and when
func set_my_fire_hands(n: int) -> void:
	n = clampi(n, 0, 2)
	var now := now_s()
	if n == _my_fire_n and (n == 0 or now - _my_fire_t < THAW_KEEP_S): return
	_my_fire_n = n; _my_fire_t = now
	if _auth(): _fire_hands_set(my_key(), n)
	else: _thaw_up.rpc_id(1, n)

@rpc("any_peer", "reliable")
func _thaw_up(n: int) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or n < 0 or n > 2: return
	_fire_hands_set(id, n)

func _fire_hands_set(id: int, n: int) -> void:
	if n > 0 and _power_of(id) != "fire":
		stats.thaw_refused = int(stats.get("thaw_refused", 0)) + 1; return
	if n <= 0: _fire_hands.erase(id); return
	_fire_hands[id] = {"n": n, "t": now_s()}

## whose power: MY OWN on the authority (offline / the host) = powers.mine() — the Settings pick, which a power restored at start
## never copies into `picked` — everyone else = the server's confirmed power_of(id)
func _power_of(id: int) -> String:
	if Net.powers == null: return ""
	if id == my_key() and _auth(): return str(Net.powers.mine())
	return str(Net.powers.power_of(id))

## (fb8b-cross-1120, DK-D8-42) a teammate's FIRE JET is on frozen/slowed player id (fire_casts._heat_jets, 10 Hz): their thaw
## runs faster for CE.JET_THAW_TTL_S, STACKING with their own fire (CE.thaw_total). Never the jet's own caster; no damage.
var _jet_thaw := {}                    ## server: id -> {n, t, by}
var jet_thaw_log: Array = []           ## tests: {id, n, by}
func jet_thaw(id: int, n: int, by: int) -> void:
	if not _auth() or id == by or n <= 0: return
	if not _jet_thaw.has(id):
		jet_thaw_log.append({"id": id, "n": n, "by": by}); if jet_thaw_log.size() > 64: jet_thaw_log.pop_front()
		_clog({"ev": "jet_thaw_on", "id": id, "n": n, "by": by})
	_jet_thaw[id] = {"n": n, "t": now_s(), "by": by}
func jet_thaw_of(id: int) -> int:
	var j: Dictionary = _jet_thaw.get(id, {})
	return 0 if j.is_empty() or now_s() - float(j.t) > CE.JET_THAW_TTL_S else int(j.n)

func fire_hands_of(id: int) -> int:
	var f: Dictionary = _fire_hands.get(id, {})
	return 0 if f.is_empty() or now_s() - float(f.t) > THAW_STALE_S else int(f.n)

func _thaw_frame(dt: float) -> void:
	var now := now_s()
	for id in _fire_hands.keys():
		if now - float(_fire_hands[id].t) > THAW_STALE_S: _fire_hands.erase(id); continue
	for id in _jet_thaw.keys():
		if now - float(_jet_thaw[id].t) > CE.JET_THAW_TTL_S: _jet_thaw.erase(id)
	var ids := _fire_hands.keys()
	for id in _jet_thaw: if not _fire_hands.has(id): ids.append(id)
	for id in ids:
		if not targets.has(id): continue
		var tc: Dictionary = _bliz_touch.get(id, {})
		var contact := not tc.is_empty() and now - float(tc.t) <= BLIZ_TOUCH_S
		var own := thaw_mult(int(_fire_hands[id].n)) if _fire_hands.has(id) else 1.0
		var jn := int(_jet_thaw[id].n) if _jet_thaw.has(id) else 0
		if thaw_step(targets[id], now, dt, CE.thaw_total(own, jn), contact):
			stats.thawed = int(stats.get("thawed", 0)) + 1
			if now - float(_thaw_sent.get(id, -INF)) >= THAW_SEND_S: _send(id); _thaw_sent[id] = now

## end one source's slow early (a power that stops touching / is cancelled) — the others keep their own expiries
func remove_slow(id: int, src: String) -> void:
	if not _auth() or not targets.has(id): return
	(targets[id].slows as Dictionary).erase(src); _clog({"ev": "unslow", "id": id, "src": src}); _send(id)

func freeze_target(id: int, dur: float, then_pct := 0.0, then_dur := 0.0) -> void:
	if not _auth(): return
	var st: Dictionary = targets.get(id, st_new())
	freeze(st, dur, now_s(), then_pct, then_dur)
	targets[id] = st; _clog({"ev": "freeze", "id": id, "dur": dur, "then": [then_pct, then_dur]}); _send(id)
	note_knock(id)

## a knock / shove moved this player: the slowed-speed check looks away for CHECK_KNOCK_S
func note_knock(id: int) -> void:
	var c: Dictionary = _chk.get(id, {}); c.knock_t = now_s(); _chk[id] = c

## a loose prop: slow = extra linear damping (SLOW_DAMP × pct), frozen = heavy damping — it stays PHYSICAL and knockable (Q8)
func slow_prop(body: RigidBody3D, src: String, pct: float, dur: float) -> void:
	if not _auth() or body == null: return
	var p := _prop(body); add_slow(p.st, src, pct, dur, now_s()); _prop_apply(p)
func freeze_prop(body: RigidBody3D, dur: float, then_pct := 0.0, then_dur := 0.0) -> void:
	if not _auth() or body == null: return
	var p := _prop(body); freeze(p.st, dur, now_s(), then_pct, then_dur); _prop_apply(p)
func _prop(body: RigidBody3D) -> Dictionary:
	var k := body.get_instance_id()
	if not props.has(k): props[k] = {"body": body, "st": st_new(), "ld": body.linear_damp, "ad": body.angular_damp}; stats.props += 1
	return props[k]
func _prop_apply(p: Dictionary) -> void:
	var b = p.body
	if not is_instance_valid(b): return
	var now := now_s()
	if frozen(p.st, now):
		b.linear_damp = float(p.ld) + FROZEN_PROP_DAMP; b.angular_damp = float(p.ad) + FROZEN_PROP_DAMP
	else:
		b.linear_damp = float(p.ld) + SLOW_DAMP * slow_pct(p.st, now); b.angular_damp = float(p.ad)

func _send(id: int) -> void:
	var w := pack(targets.get(id, st_new()), now_s())
	known[id] = unpack(w, now_s())
	stats.sent += 1
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): _status_down.rpc_id(other, id, w)

@rpc("authority", "reliable")
func _status_down(id: int, w: Array) -> void:
	if Net.is_server: return
	known[id] = unpack(w, now_s()); stats.got += 1
	_clog({"ev": "got", "id": id, "slow": snappedf(slow_pct(known[id], now_s()), 0.001), "frozen": frozen(known[id], now_s())})

## (TESTS) a client asks the server to slow / freeze ITSELF — honoured ONLY when the server process runs with LUMEN_TEST_STATUS=1
## (mp/statusmp's private stack). A live server refuses + logs it.
@rpc("any_peer", "reliable")
func _test_status_up(pct: float, dur: float, freeze_s: float) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if OS.get_environment(TEST_ENV) != "1" or not Net.names.has(id):
		stats.test_refused += 1; print("[status] test status from %d refused (not a test server)" % id); return
	if freeze_s > 0.0: freeze_target(id, freeze_s, pct, dur)
	else: add_slow_to(id, "test", pct, dur)

func test_status(pct: float, dur: float, freeze_s := 0.0) -> void:
	if _auth():
		if freeze_s > 0.0: freeze_target(my_key(), freeze_s, pct, dur)
		else: add_slow_to(my_key(), "test", pct, dur)
	else: _test_status_up.rpc_id(1, pct, dur, freeze_s)

func send_all_to(id: int) -> void:
	if not (Net.online() and Net.is_server): return
	for k in targets: _status_down.rpc_id(id, k, pack(targets[k], now_s()))

func peer_gone(id: int) -> void:
	targets.erase(id); known.erase(id); _chk.erase(id); _fire_hands.erase(id); _thaw_sent.erase(id); _jet_thaw.erase(id)

func _physics_process(delta: float) -> void:
	if _auth() and (not _bliz_touch.is_empty() or not targets.is_empty()): _bliz_frame(delta)   # (W7) every tick, not every CHECK_S
	if _auth() and not _fire_hands.is_empty(): _thaw_frame(delta)   # (d7b-rest-1115) fire thaw: after the blizzard step (a touching stream re-pins first)
	elif _auth() and not _jet_thaw.is_empty(): _thaw_frame(delta)   # (fb8b-cross DK-D8-42) a teammate's fire jet thaws on its own too
	_tick += delta
	if _tick < CHECK_S: return
	var dt := _tick; _tick = 0.0
	var now := now_s()
	for k in known.keys():
		if prune(known[k], now) and idle(known[k]) and not targets.has(k): known.erase(k)
	if not _auth(): return
	for id in targets.keys():
		var st: Dictionary = targets[id]
		if prune(st, now): _send(id)
		if Net.online() and Net.is_server: _check_speed(id, st, now, dt)
		if idle(st): targets.erase(id)
	for k in props.keys():
		var p: Dictionary = props[k]
		if not is_instance_valid(p.body): props.erase(k); continue
		prune(p.st, now); _prop_apply(p)
		if idle(p.st): props.erase(k)

## server: a slowed / frozen player's head may not cross the ground faster than the slowed budget (flag only)
func _check_speed(id: int, st: Dictionary, now: float, dt: float) -> void:
	var r = Net._remotes.get(id)
	if r == null: return
	var at: Vector3 = r._head.global_position
	var c: Dictionary = _chk.get(id, {})
	var prev = c.get("at")
	c.at = at; c.t = now; _chk[id] = c
	if prev == null or now - float(c.get("knock_t", -INF)) < CHECK_KNOCK_S: return
	var flat := Vector2(at.x - (prev as Vector3).x, at.z - (prev as Vector3).z).length() / maxf(dt, 0.05)
	var full := CHECK_JET_MPS if Net.powers.power_of(id) in ["fire", "water"] else CHECK_FULL_MPS
	var budget := full * mult(st, now) * CHECK_SLACK + CHECK_PAD_MPS
	if flat > budget:
		stats.flagged += 1; _clog({"ev": "flagged", "id": id, "mps": snappedf(flat, 0.01), "budget": snappedf(budget, 0.01)})
		Net._safe_note(id, "slow_ignored", "moving %.1f m/s over the ground while slowed %d %% (budget %.1f)" % [flat, int(slow_pct(st, now) * 100.0), budget])

# ---------------------------------------------------------------- looks (clients only): a FROZEN player wears an ice shell
## A pale translucent capsule over a frozen avatar's BODY (plan §W4: "on the avatar body only") — never over my own view
## (I'd be looking out through it; my own freeze is felt: no walk, no jet, no cast). Placeholder look; the ice pass is W5/W9.
var _shells := {}
var _shell_mat: StandardMaterial3D
var _headless := DisplayServer.get_name() == "headless"
func _process(_delta: float) -> void:
	if _headless or not Net.online(): return
	var me := my_key()
	for id in known:
		if id == me or not frozen_of(id): continue
		var r = Net._remotes.get(id)
		if r == null: continue
		var mi: MeshInstance3D = _shells.get(id)
		if mi == null or not is_instance_valid(mi):
			if _shell_mat == null:
				_shell_mat = StandardMaterial3D.new(); _shell_mat.albedo_color = Color(0.75, 0.9, 1.0, 0.35)
				_shell_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; _shell_mat.roughness = 0.1; _shell_mat.metallic_specular = 0.9
			mi = MeshInstance3D.new(); var cm := CapsuleMesh.new(); cm.radius = 0.32; cm.height = 1.7; mi.mesh = cm
			mi.material_override = _shell_mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi); _shells[id] = mi
		mi.global_position = (r._head.global_position as Vector3) + Vector3(0, -0.8, 0)
	for id in _shells.keys():
		if not frozen_of(id) or not Net._remotes.has(id):
			var m = _shells[id]
			if is_instance_valid(m): m.queue_free()
			_shells.erase(id)

func describe() -> Dictionary:
	var out := {}
	for k in known: out[str(k)] = {"slow": snappedf(slow_pct(known[k], now_s()), 0.001), "frozen": frozen(known[k], now_s())}
	return out

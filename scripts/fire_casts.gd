extends Node
## FIRE CASTS — the world side of the fire power (fire-1112, list: VR-241): fireballs (normal + mega), flame jets and burning
## fists. /root/Net/Powers/FireCasts. Spec: research/zeke_specs/fire_power_spec_2026-11-09.txt. Numbers: fire_power.gd.
##
## AUTHORITY (spec "Multiplayer authority"): the SERVER (offline: me) owns every fireball — its flight, the sweep, the ONE
## burst, ignition (Fire.magic_ignite → the existing combustion: eligibility + spread) and the blast impulses. A client only
## ASKS (_throw_up: hand, palm, launch velocity, tier) and the server re-checks it like any cast (Powers.cast_refusal: has
## fire, reach from its last head pose, legal tier, charge-rate) + a speed cap, then tells EVERYONE (_ball_down: id, owner,
## start, velocity, tier) — clients fly a look along the same line and drop it at _ball_end (where + burst|fizzle).
## Ids are server-made and a ball ends once (balls.erase before the burst), so a resend can't explode twice.
## FLAMES (jets + fists): the caster's client streams its flame state at 10 Hz (_flame_up: hand, mode, palm, direction,
## hands); the server checks it, keeps it for FLAME_TTL_S (a lost stream / disconnect ends it), heats along it — a jet adds
## fire.gd torch-strength flame points along its reach, CUT at the first wall (walls stop heat) — a fist ignites what its
## knuckles touch (once per prop per fist, never an explosion per tick) — and relays it for everyone else's looks.
## (fb8a 8A, Zeke 11-19) FIREBALLS DAMAGE PLAYERS: a direct hit 3 / 6 / 10 HP (normal / mega / super mega), a near miss less;
## non-firebenders then BURN (0.3 HP/s, a sound tick each 1 s, 4 / 8 / 16 s per hit, hits ADD duration) until they GET WET —
## see the FIREBENDING section below (fire_bend.gd numbers). Flames + fists still don't damage players. Fire IMMUNITY never
## touches knockback.
## LAUNCHED balls outlive a power switch (spec default): they keep flying until they hit or reach 9.14 m.
## CO-OP (spec "Merged casting and cooperation"): a client OFFERS its READY palm balls at 10 Hz (_palm_up) and reports a
## member hand's trigger release (_coop_rel_up); the SERVER's coordinator (fire_coop.gd) owns every cross-player cast —
## forming, joins, tier, charge, withdrawals, the coordinated release — and launches the ONE mega itself (a server-made
## ball like any other). Everyone gets the casts at 10 Hz (_coop_down) to draw + to know "my hand is in a shared cast".
## JETS of different players close + aimed together combine on the server (fire_coop.group_jets): reach by the hands
## combined (1.68 / 3.05 / 3.05 / 6.10 m); the 4-hand jet pushes loose props (a force — mass answers for itself).
const F := preload("res://scripts/fire_power.gd")
const Acoustics = preload("res://scripts/acoustics.gd")
const FX := preload("res://scripts/fire_power_fx.gd")   ## the LOOKS (fire-1112 look pass)
const Coop := preload("res://scripts/fire_coop.gd")
const WindSources := preload("res://scripts/wind_sources.gd")   ## (fire5a) flame thrust = wind
const CE := preload("res://scripts/cross_element.gd")   ## (fb8b-cross-1120) DK-D8-42/43 fire melts ice
const Wp := preload("res://scripts/water_power.gd")      ## (6C ice W5) the extinguish window (water + ice put fireballs out)
const Sfx := preload("res://scripts/fire_sfx.gd")       ## (firesfx-1113) every fire event's SOUND (Zeke's picks)
const FB := preload("res://scripts/fire_bend.gd")       ## (fb8a-1118) FIREBENDING rules + numbers (DEPLOY 8A part 1)
const WBend := preload("res://scripts/water_bend.gd")   ## (8B) WATER's moves ride the same recogniser + re-check (spec §9)
const Registry := preload("res://scripts/power_registry.gd")   ## (spar2) the charge times a forming ball grows over
const BC := preload("res://scripts/bend_catch.gd")      ## (powers8d-1121) THE shared catch / control / parry / return system
const ARM_M := 0.4                     ## D-ARM: a ball can't hit anything for its first this-many metres (its thrower's body/hands)
const FLAME_TTL_S := 0.5               ## server: a flame with no update for this long is gone
const FLAME_SEND_S := 0.1              ## 10 Hz flame stream (caster → server → others)
const SPEED_SLACK := 1.15              ## server: launch speed may be the cap × this (rounding, a fast hand)
const PGuard := preload("res://scripts/projectile_guard.gd")   ## (7A) every projectile stops on every built wall
const BALL_MASK := 1 | (1 << 2) | (1 << 16) | (1 << 24)   ## WORLD | PROPS | HELD | SKY_CAR
const MAX_BALLS := 24                  ## alive at once, everyone's together (pool cap — unlimited power ≠ unlimited objects)
const BURST_RISE_S := 0.34             ## ≥ StrobeComfort.OFF_RISE_S: a burst SWELLS in, never flashes
const BURST_FADE_S := 0.6

var balls := {}                        ## bid -> {id, hand, pos, vel, tier, travel, mi, t}
var flames := {}                       ## "id:hand" -> {id, hand, mode, at, dir, n, t, touched: {}} (server: everyone's; clients: others')
var mine := ["", ""]                   ## my own flame mode per hand ("" | JET | FIST)
var log: Array = []                    ## tests: {ev, ...} accepted / refused / burst / fizzle / lit / pushed / drawn
var stats := {"spawned": 0, "burst": 0, "fizzled": 0, "lit": 0, "pushed": 0, "skipped_owned": 0, "refused": 0, "drawn": 0, "ended": 0, "coop_formed": 0, "coop_launch": 0, "coop_fizzle": 0, "coop_rest": 0, "coop_drawn": 0, "coop_gone": 0, "jet_combined": 0, "jet_pushed": 0, "blocked": 0, "flashes": 0, "direct": 0, "fist_knock": 0, "steamed": 0, "weakened": 0}
var _seq := 0
var coop = Coop.new()                  ## server: the shared-cast coordinator
var coops := {}                        ## everyone: cid -> {members, at, r, tier, ready, t} (the server's latest word)
var coop_over := {}                    ## everyone: cid -> {ev, restore, t} — how a shared cast ended (kept 10 s)
var _palm_on := [false, false]
var _palm_held := [true, true]
var _palm_t := [0.0, 0.0]
var _coop_send_t := 0.0
var _coop_sent_any := false
var _coop_looks := {}
var _my_flame := [{}, {}]              ## my flames as last set (so combined looks can include mine)
var _jet_sig := ""                     ## last cross-player jet grouping (log on change)
var _send_t := [0.0, 0.0]
var _heat_acc := 0.0
var _headless := DisplayServer.get_name() == "headless"
var _my_jets := [null, null]           ## my own flame looks
var _looks := {}                       ## "id:hand" -> others' flame looks
var sfx: Node = null                   ## (firesfx-1113) the sound voices: FireCasts/FireSfx (never used on a dedicated server)
var my_throttle := [F.THROTTLE_INIT, F.THROTTLE_INIT]   ## the rig's per-hand throttle (my jets' sound follows it)

func _clog(e: Dictionary) -> void:
	log.append(e)
	if log.size() > 128: log.pop_front()

## refusal log lines: the FIRST of each (player, reason) every 5 s — a count-based limit hid them by timing (firepowmp W5)
var _ref_said := {}
func _ref_say(id: int, why: String) -> bool:
	var k := "%d:%s" % [id, why]; var now := Time.get_ticks_msec()
	if now - int(_ref_said.get(k, -100000)) < 5000: return false
	_ref_said[k] = now
	if _ref_said.size() > 256: _ref_said.clear()
	return true

func _auth() -> bool: return not Net.online() or Net.is_server
func _world() -> Node: return Net.world if Net.world and Net.world.is_inside_tree() else self

# ---------------------------------------------------------------- the local caster (rig)
## a READY ball let go WITH a throwing motion (fire_power.throw_velocity said so)
## body_v = my own body's velocity (fire5a: the ball inherits it; the server's check is relative to it — mine when I'm the server)
func throw_ball(hand: int, at: Vector3, vel: Vector3, tier := 1, body_v := Vector3.ZERO) -> void:
	_my_body_v = body_v if body_v.is_finite() else Vector3.ZERO
	if _auth(): _server_throw(Net.powers.my_key(), hand, at, vel, tier)
	else: _throw_up.rpc_id(1, hand, at, vel, tier)
	_clog({"ev": "sent", "hand": hand, "tier": tier, "speed": snappedf(vel.length(), 0.01)})

## my hand's flame this physics tick: mode "" | "JET" | "FIST"; at = palm, dir = where the palm faces; n = hands combined
func set_flame(hand: int, mode: String, at: Vector3, dir: Vector3, n := 1) -> void:
	var changed: bool = mode != mine[hand]
	mine[hand] = mode
	_my_flame[hand] = {} if mode == "" else {"id": Net.powers.my_key(), "hand": hand, "mode": mode, "at": at, "dir": dir, "n": n}
	_my_jets[hand] = _flame_look(_my_jets[hand], mode, at, dir, _combined_n(hand, n))
	var now := Time.get_ticks_msec() / 1000.0
	if not changed and (mode == "" or now - float(_send_t[hand]) < FLAME_SEND_S): return
	_send_t[hand] = now
	if _auth(): _server_flame(Net.powers.my_key(), hand, mode, at, dir, n)
	else: _flame_up.rpc_id(1, hand, mode, at, dir, n)

## the power went / the menu opened: my held flames end (launched balls keep going)
func end_mine() -> void:
	for h in 2: if mine[h] != "": set_flame(h, "", Vector3.ZERO, Vector3.FORWARD)
	for h in 2: if _palm_on[h]: offer_palm(h, Vector3.ZERO, false)
	for h in 2: set_charge(h, Vector3.ZERO, 0, false)      # (spar2) no forming ball after a power switch / the menu
	sfx_stop_mine()

## my READY palm ball for a CO-OP merge (online only — it takes another player): offered at 10 Hz while it's there,
## ready=false once when it goes (thrown, jet/fist started, menu, power switch, snuffed). charge = seconds of 2-hand charge
## my own-hands merge already has (the server carries it into a shared cast, Zeke 11-12); held = my trigger is down
## (false = the ball RESTS in my open palm) — a change of held is sent at once (a regrip must reach the server first).
func offer_palm(hand: int, at: Vector3, ready: bool, charge := 0.0, held := true) -> void:
	if not Net.online(): return
	var now := Time.get_ticks_msec() / 1000.0
	if ready == bool(_palm_on[hand]) and (not ready or (held == bool(_palm_held[hand]) and now - float(_palm_t[hand]) < FLAME_SEND_S)): return
	_palm_on[hand] = ready; _palm_held[hand] = held; _palm_t[hand] = now
	if Net.is_server: _server_palm(Net.powers.my_key(), hand, at, ready, charge, held)
	else: _palm_up.rpc_id(1, hand, at, ready, charge, held)

## my hand that's in a shared cast let go of its trigger (vel = its world hand velocity — the server averages the members')
func coop_release(hand: int, vel: Vector3) -> void:
	_palm_on[hand] = false; _palm_held[hand] = false
	_clog({"ev": "coop_release_sent", "hand": hand})
	if not Net.online(): return
	if Net.is_server: _server_coop_release(Net.powers.my_key(), hand, vel)
	else: _coop_rel_up.rpc_id(1, hand, vel)

## how a shared cast my RESTING hand let go of ended (the server's word, _coop_over_down): 1 = my palm ball is mine again
## (a fizzle that restored it), -1 = spent (launched / fizzled away), 0 = no word yet
func coop_outcome(cid: int, hand: int) -> int:
	if not coop_over.has(cid): return 0
	return 1 if Coop.key(Net.powers.my_key(), hand) in (coop_over[cid].restore as Array) else -1

## the shared cast my hand is in (the server's latest word), 0 = none
func my_coop(hand: int) -> int:
	if not Net.online(): return 0
	var k := Coop.key(Net.powers.my_key(), hand)
	for cid in coops: if k in coops[cid].members: return int(cid)
	return 0

# ---------------------------------------------------------------- VISIBLE CHARGE (fb8a_spar2_1119)
## Zeke 11-19: "a visible forming ball while a firebender CHARGES (players AND Iris)". The caster says only WHICH hand is
## charging WHAT tier WHERE (_charge_up, ≤ 10 Hz per hand while it lasts, once more when it stops); the SERVER checks it like
## a palm offer (fire equipped, a real hand, within reach of the head it streams), keeps its OWN clock of when that charge
## started, and tells everyone else the FRACTION by that clock (_charge_down) — so a client can't show a full ball it never
## charged. It is a LOOK only: a throw is still judged by throw_refusal (the charge-rate floor etc.), never by this state —
## a faked charge can't turn into a throw. An accepted throw from that hand ends its charge on every peer; a stream that
## stops for CHARGE_TTL_S (lost / disconnected) ends it too. Each peer draws it as the fireball look scaled by the fraction.
const CHARGE_SEND_S := 0.1             ## ≤ 10 Hz per hand
const CHARGE_TTL_S := 0.5
const CHARGE_MIN_K := 0.35             ## the forming ball starts at this share of its full radius (= the rig's own palm orb)
var charges := {}                      ## everyone: "id:hand" -> {id, hand, at, tier, frac, t} (server also: t0)
var _charge_sent := [{}, {}]
var _charge_looks := {}

## my hand is charging a ball of `tier` at `at` (on) / stopped charging (on=false). Called every tick; throttled here.
func set_charge(hand: int, at: Vector3, tier: int, on: bool) -> void:
	if hand < 0 or hand > 1 or not Net.online(): return
	var last: Dictionary = _charge_sent[hand]
	var now := _now_s()
	if on == bool(last.get("on", false)) and (not on or (tier == int(last.get("tier", 0)) and now - float(last.get("t", -1e9)) < CHARGE_SEND_S)): return
	_charge_sent[hand] = {"on": on, "t": now, "tier": tier}
	if Net.is_server: _server_charge(Net.powers.my_key(), hand, at, tier, on)
	else: _charge_up.rpc_id(1, hand, at, tier, on)

@rpc("any_peer", "reliable")
func _charge_up(hand: int, at: Vector3, tier: int, on: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "charge"): return
	_server_charge(id, hand, at, tier, on)

## the server's word on a charge: refused / stopped ⇒ it ends everywhere; else the fraction by the SERVER's clock
func _server_charge(id: int, hand: int, at: Vector3, tier: int, on: bool) -> void:
	var k := "%d:%d" % [id, hand]
	if on:
		var why := palm_refusal(id, hand, at)
		if why == "" and not (tier in [1, 2, 4]): why = "bad tier"
		if why != "":
			stats.charge_refused = int(stats.get("charge_refused", 0)) + 1; _clog({"ev": "charge_refused", "id": id, "hand": hand, "why": why})
			on = false
	if not on:
		_charge_end(id, hand)
		return
	var now := _now_s()
	var c: Dictionary = charges.get(k, {})
	var t0: float = float(c.get("t0", now))
	var frac := clampf((now - t0) / maxf(float(Registry.charge_s("fire", tier)), 0.05), 0.0, 1.0)
	charges[k] = {"id": id, "hand": hand, "at": at, "tier": tier, "frac": frac, "t": now, "t0": t0}
	if c.is_empty(): stats.charge_seen = int(stats.get("charge_seen", 0)) + 1
	for other in Net.names.keys():
		if int(other) != id and int(other) != 1: _charge_down.rpc_id(other, id, hand, at, tier, frac)

## a charge is over (thrown / stopped / refused / gone) — server: it tells everyone else
func _charge_end(id: int, hand: int) -> void:
	var k := "%d:%d" % [id, hand]
	if not charges.has(k): return
	var at: Vector3 = charges[k].at
	charges.erase(k)
	stats.charge_off_seen = int(stats.get("charge_off_seen", 0)) + 1
	if Net.online() and Net.is_server:
		for other in Net.names.keys():
			if int(other) != id and int(other) != 1: _charge_down.rpc_id(other, id, hand, at, 0, -1.0)

@rpc("authority", "reliable")
func _charge_down(id: int, hand: int, at: Vector3, tier: int, frac: float) -> void:
	var k := "%d:%d" % [id, hand]
	if frac < 0.0 or not at.is_finite():
		if charges.erase(k): stats.charge_off_seen = int(stats.get("charge_off_seen", 0)) + 1   # (counters, not log lines:
		return                                                                                  #  the ball log stays readable)
	if not charges.has(k):
		stats.charge_seen = int(stats.get("charge_seen", 0)) + 1
	charges[k] = {"id": id, "hand": hand, "at": at, "tier": tier, "frac": clampf(frac, 0.0, 1.0), "t": _now_s()}

## the forming balls as they should look NOW (the last word, its fraction run on at the real charge rate between updates)
## → [{key, id, hand, tier, frac, r, at}]. Not my own (my rig draws mine).
func charge_view() -> Array:
	var out := []
	var now := _now_s()
	var me: int = Net.powers.my_key() if Net.powers else -1
	for k in charges:
		var c: Dictionary = charges[k]
		if int(c.id) == me: continue
		var tk: int = F.tier_key(int(c.tier))
		var f := clampf(float(c.frac) + (now - float(c.t)) / maxf(float(Registry.charge_s("fire", int(c.tier))), 0.05), 0.0, 1.0)
		var r_full := float(F.BALL_R[tk])
		var r := r_full * lerpf(CHARGE_MIN_K, 1.0, f) if tk == 1 else lerpf(float(F.BALL_R[1]), r_full, f)
		out.append({"key": k, "id": int(c.id), "hand": int(c.hand), "tier": int(c.tier), "frac": snappedf(f, 0.001), "r": snappedf(r, 0.001), "at": c.at})
	return out

func _charge_tick() -> void:
	var now := _now_s()
	for k in charges.keys():
		if now - float(charges[k].t) > CHARGE_TTL_S:
			var c: Dictionary = charges[k]
			if Net.online() and Net.is_server: _charge_end(int(c.id), int(c.hand))
			else: charges.erase(k)

func _draw_charges() -> void:
	var seen := {}
	for v in charge_view():
		var k: String = v.key
		seen[k] = true
		var n = _charge_looks.get(k)
		if n == null or not is_instance_valid(n):
			n = _ball_look(v.at, float(v.r)); _charge_looks[k] = n
			if n: light_me(n, true)
		if n:
			(n as Node3D).global_position = v.at
			ball_size(n, float(v.r))
	for k in _charge_looks.keys():
		if not seen.has(k):
			if is_instance_valid(_charge_looks[k]): _retire(_charge_looks[k])
			_charge_looks.erase(k)

# ---------------------------------------------------------------- server
@rpc("any_peer", "reliable")
func _throw_up(hand: int, at: Vector3, vel: Vector3, tier: int) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_throw(id, hand, at, vel, tier)

func throw_refusal(id: int, hand: int, at: Vector3, vel: Vector3, tier: int) -> String:
	if Net.powers and Net.powers.cast_lock(id) != "": return Net.powers.cast_lock(id)   # (d7a-calibcast-1115) no casting while calibrating
	if not vel.is_finite() or not at.is_finite(): return "bad numbers"
	# (fire5a, Zeke 11-13) a ball INHERITS its thrower's velocity: the cap applies to the throw RELATIVE to the player's own
	# velocity as the SERVER saw it (head track) — plausibility, not a fixed cap. A forged 60 m/s from a standing player fails.
	var pv := player_vel(id)
	if not F.launch_ok(vel, pv, tier, SPEED_SLACK): return "too fast a throw (%.1f m/s, player %.1f m/s)" % [vel.length(), pv.length()]
	if vel.length() < 0.5: return "no throw"
	if not Net.online(): return "" if Net.powers.mine() == "fire" else "doesn't have fire"
	var why: String = Net.powers.cast_refusal(id, hand, "fire", at, vel.normalized(), tier)
	# (fb8a-1118 §1) a ball DRAWN from a fire forms in ~0.05–0.4 s: the charge-rate floor doesn't apply next to a real fire
	if why.begins_with("too fast") and tier == 1 and FB.near_source(at, Fire.flame_points()): return ""
	return why

var _my_body_v := Vector3.ZERO
## the thrower's velocity as THIS server sees it (online: their head over the last ~0.25 s of streamed poses; offline: my body)
func player_vel(id: int) -> Vector3:
	if Net.online() and id != Net.powers.my_key():
		var r = Net._remotes.get(id)
		if r == null or (r._buf as Array).size() < 2: return Vector3.ZERO
		var b: Array = r._buf
		var n: Array = b.back(); var o: Array = b[b.size() - 2]
		for i in range(b.size() - 2, -1, -1):
			o = b[i]
			if float(n[0]) - float(o[0]) >= 0.2: break
		var dt: float = float(n[0]) - float(o[0])
		if dt < 0.02: return Vector3.ZERO
		var v: Vector3 = ((n[1] as Transform3D).origin - (o[1] as Transform3D).origin) / dt
		return v if v.is_finite() else Vector3.ZERO
	if id == Net.powers.my_key(): return _my_body_v                  # my own throw: I AM the server (offline / listen host)
	var p = Net.world.player if Net.world else null
	if p == null: return Vector3.ZERO
	if p.get("body") != null and "velocity" in p.body: return p.body.velocity
	if p is CharacterBody3D: return (p as CharacterBody3D).velocity
	return Vector3.ZERO

func _server_throw(id: int, hand: int, at: Vector3, vel: Vector3, tier: int) -> void:
	var why := throw_refusal(id, hand, at, vel, tier)
	if why != "":
		stats.refused += 1; _clog({"ev": "refused", "id": id, "hand": hand, "why": why})
		print("[fire] throw from %d refused: %s" % [id, why]); return
	if Net.online(): Net.powers._cast_last["%d:%d" % [id, hand]] = Time.get_ticks_msec()
	_charge_end(id, hand)                                  # (spar2) the forming ball became this ball
	if tier >= 2: _charge_end(id, 1 - hand)                # a mega was charged between both hands
	_server_spawn(id, hand, at, vel, tier)

## a ball the server has accepted (a checked throw, or a co-op launch the coordinator made)
func _server_spawn(id: int, hand: int, at: Vector3, vel: Vector3, tier: int) -> void:
	if balls.size() >= MAX_BALLS: _end_ball(balls.keys()[0], "fizzle")   # the oldest goes (pool cap)
	_seq += 1
	var bid := _seq
	_spawn(bid, id, hand, at, vel, tier)
	_clog({"ev": "accepted", "id": id, "hand": hand, "tier": tier, "bid": bid, "at": at})
	if Net.online():
		for other in Net.names.keys(): _ball_down.rpc_id(other, bid, id, hand, at, vel, tier)

@rpc("authority", "reliable")
func _ball_down(bid: int, id: int, hand: int, at: Vector3, vel: Vector3, tier: int) -> void:
	if Net.is_server or balls.has(bid): return
	stats.drawn += 1; _clog({"ev": "drawn", "id": id, "bid": bid, "tier": tier, "lead": snappedf(BC.lead_s(), 0.001)})
	_spawn(bid, id, hand, at, vel, tier)
	_lead(balls[bid])

## (powers8d-1121, DK-8D-0 ★ Zeke 20:27–33 "the visual is behind the actual code") a ball message is one transit old when it lands:
## the server's ball is already lead_s() further on — draw it THERE (fireballs fly straight, GRAVITY_SCALE 0, so the extrapolation
## is exact), and count that stretch as travelled so the range fizzle lands where the server's does
func _lead(b: Dictionary) -> void:
	var lead := BC.lead_s()
	if lead <= 0.0 or b.is_empty(): return
	var v: Vector3 = b.vel
	var step := v * lead + Vector3.DOWN * 4.9 * F.GRAVITY_SCALE * lead * lead
	b.pos = (b.pos as Vector3) + step; b.vel = v + Vector3.DOWN * 9.8 * F.GRAVITY_SCALE * lead
	b.travel = float(b.travel) + step.length(); b.t = float(b.t) + lead
	if is_instance_valid(b.get("mi")): (b.mi as Node3D).global_position = b.pos

func _spawn(bid: int, id: int, hand: int, at: Vector3, vel: Vector3, tier: int) -> void:
	stats.spawned += 1
	balls[bid] = {"bid": bid, "id": id, "hand": hand, "pos": at, "vel": vel, "tier": tier, "travel": 0.0, "t": 0.0,
		"mi": _ball_look(at, F.BALL_R[F.tier_key(tier)])}
	FX.set_flying(balls[bid].mi)                          # a thrown ball: a dense trail (looks only; null-safe when headless)
	if sfx_on():                                          # (firesfx) the throw 'floosh' 2A — a mega's deeper + a touch louder
		var tk := F.tier_key(tier)
		sfx.play("throw", at, 2.0 if tk >= 2 else 0.0, float({1: 1.0, 2: 0.82, 4: 0.7}.get(tk, 1.0)))

func _physics_process(delta: float) -> void:
	var auth := _auth()
	var space: PhysicsDirectSpaceState3D = get_viewport().world_3d.direct_space_state if get_viewport() and get_viewport().world_3d else null
	for bid in balls.keys():
		var b: Dictionary = balls.get(bid, {})
		if b.is_empty(): continue
		var fdt: float = delta if b.has("held") else BC.wall_dt(b, delta, auth)   # (projsync DK-9) a remote ball flies on the WALL clock
		b.t = float(b.t) + fdt                            # (fix9a5) ONE clock: its age advances with its flight (was: physics delta)
		if b.has("held"):                                 # (fb8a §2) CAUGHT: it hovers by its catcher's drawing hand
			b.erase("w_last"); _held_tick(bid, b, delta, auth); continue   # (projsync) its wall clock restarts when it flies again
		if auth and not _catch_armed.is_empty() and _armed_take(bid, b): continue   # (firegest-1121) an armed catcher takes it
		b.vel = (b.vel as Vector3) + Vector3.DOWN * 9.8 * F.GRAVITY_SCALE * fdt
		var step: Vector3 = (b.vel as Vector3) * fdt
		var left: float = F.range_of(int(b.tier)) - float(b.travel)   # (5A) ×3 range; megas further
		var fizz := step.length() >= left
		if fizz: step = step.limit_length(maxf(left, 0.0))
		if auth and space != null and float(b.travel) + step.length() > ARM_M:
			var hit = PGuard.sweep(space, b.pos, step, F.BALL_R[F.tier_key(int(b.tier))], BALL_MASK)
			var ph := _player_hit(b, step, hit)               # (fb8a §8) a PLAYER in the way first (impact + explosion [+ burn])
			if not ph.is_empty():
				b.pos = ph.at; b.direct = []; b.hit_player = int(ph.id); _burst(bid, b, space); continue
			if hit != null:
				b.pos = hit; b.direct = _touching(space, hit, float(F.BALL_R[F.tier_key(int(b.tier))]) + 0.03); _burst(bid, b, space); continue
		elif auth and space != null:                      # (7A CLASS GUARD, projectile_guard.gd) in the arm zone a WALL still stops it
			# (rp7a) NOT a ternary: `X if c else [] as Array[RID]` arrives UNTYPED in 4.7.2 → SCRIPT ERROR on every remote ball
			var own: Array[RID] = []                       # (mp/firecoopmp 34 reds: the server's tick aborted, no ball ever resolved)
			if int(b.id) == Net.powers.my_key() or not Net.online(): own = PGuard.my_body_rids()
			var wh = PGuard.wall_hit(space, b.pos, step, float(F.BALL_R[F.tier_key(int(b.tier))]), own)
			if wh != null:
				b.pos = wh; b.direct = []; _burst(bid, b, space); continue
		b.pos = (b.pos as Vector3) + step; b.travel = float(b.travel) + step.length()
		if is_instance_valid(b.mi): (b.mi as Node3D).global_position = b.pos
		if sfx_on():                                      # (firesfx) a flying ball carries its crackle (nearest few only)
			var bk := F.tier_key(int(b.tier))
			sfx.loop_set("ball:%d" % bid, "ball", b.pos, 3.0 if bk >= 2 else 0.0, float({1: 1.0, 2: 0.85, 4: 0.72}.get(bk, 1.0)))
		if fizz:
			if auth: _end_ball(bid, "fizzle")
			elif float(b.t) > 6.0: _drop_look(bid)          # (a client whose end message got lost)
		elif not auth and float(b.t) > 30.0: _drop_look(bid)
	if auth: _heat_flames(delta, space); _bend_server_tick(delta)   # (fb8a) burns, burning-prop touch
	_jet_wind(space)
	_phys_t += delta
	if sfx_on(): _flame_sfx(space); _coop_sfx()
	if Net.online() and Net.is_server: _coop_tick(delta)
	elif not coops.is_empty():                                         # (a client whose last snapshot got lost)
		var now := Time.get_ticks_msec() / 1000.0
		for cid in coops.keys(): if now - float(coops[cid].t) > 1.0: coops.erase(cid); stats.coop_gone += 1
	_draw_others()

## (fire5a, Zeke 11-13 "FLAME THRUST = WIND") every jet I know of (others' streamed + my own) blows along its axis — cloth
## flaps, light props this peer simulates get the fan's drag (wind_sources.gd: ONE wind system, fans + flames)
var _wind_keys := {}
func _jet_wind(space: PhysicsDirectSpaceState3D) -> void:
	var all := _all_flames() if not flames.is_empty() or mine != ["", ""] else {}
	var live := {}
	for k in all:
		var f: Dictionary = all[k]
		if str(f.get("mode", "")) != "JET": continue
		var n := clampi(int(f.get("gn", f.get("n", 1))), 1, 4)
		var key := "flame:" + str(k)
		WindSources.put(key, f.at, f.dir, float(F.JET_WIND[n]), maxf(F.jet_reach(n), 0.3) * F.JET_WIND_LEN_K, float(F.JET_WIDTH[n]) + 0.08, 0.3)
		live[key] = true
	for key in _wind_keys: if not live.has(key): WindSources.drop(key)
	_wind_keys = live
	if not live.is_empty() or not WindSources.sources.is_empty(): WindSources.push(space)


## (5A) the loose props a ball is touching where it stopped — a DIRECT hit (they get the full blast, along the ball's flight)
func _touching(space: PhysicsDirectSpaceState3D, at: Vector3, r: float) -> Array:
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = r
	q.shape = sp; q.transform = Transform3D(Basis(), at); q.collision_mask = 1 << 2
	var out := []
	for h in space.intersect_shape(q, 8): if h.collider is RigidBody3D and not h.collider in out: out.append(h.collider)
	return out

## (5A, the "lantern" bug: a direct hit barely moved it) where a body's MASS is — its origin can sit anywhere (a lantern's at
## its handle), and a push aimed at the origin from a burst right beside it pointed sideways/up
static func mass_centre(body: RigidBody3D) -> Vector3:
	var st := PhysicsServer3D.body_get_direct_state(body.get_rid())
	return body.global_position + st.center_of_mass if st else body.global_position

## the ONE burst of a ball: ignition through the combustion system + an outward impulse on what the blast can SEE
func _burst(bid: int, b: Dictionary, space: PhysicsDirectSpaceState3D) -> void:
	balls.erase(bid)                                   # first: it can never burst twice
	var k := F.tier_key(int(b.tier))
	var at: Vector3 = b.pos
	var thick: float = float(F.BLAST_THICK_M[k])                # (fire5a) cover blocks only if THICKER than this (a leg passes)
	var lit: Array = Fire.magic_ignite(at, float(F.IGNITE_R[k]), thick) if Fire.has_method("magic_ignite") else []
	stats.lit += lit.size()
	var pushed := []
	if space != null:
		var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = float(F.BLAST_R[k])
		q.shape = sp; q.transform = Transform3D(Basis(), at); q.collision_mask = 1 << 2
		var seen := {}
		for r in space.intersect_shape(q, 64):
			var body = r.collider
			if not (body is RigidBody3D) or seen.has(body): continue
			seen[body] = true
			var c: Vector3 = mass_centre(body)
			var direct: bool = body in (b.get("direct", []) as Array)
			if not direct and not Fire.blast_sees(space, at, c, thick): stats.blocked += 1; continue   # THICK cover blocks the blast (fire5a)
			var j: float = F.blast_impulse_at(k, at.distance_to(c))
			if direct: j = maxf(j, float(F.BLAST_IMPULSE[k]) * 0.9)   # (5A) a DIRECT hit takes (almost) the whole blast
			j *= float(b.get("left", 1.0))                      # (6C ice W5, Q11) a ball WEAKENED by water/ice bursts weaker
			if j <= 0.0: continue
			if body.freeze:                                     # someone else simulates it (Props ownership): not mine to push
				stats.skipped_owned += 1; continue
			var out_d: Vector3 = (c - at).normalized() if c.distance_to(at) > 0.01 else Vector3.UP
			var fly: Vector3 = (b.get("vel", Vector3.ZERO) as Vector3).normalized()
			# a direct hit drives it AWAY along the ball's flight (outward from the contact), never sideways off its origin
			var dir: Vector3 = ((fly * 0.6 + out_d * 0.4).normalized() if direct and fly.length() > 0.5 else out_d)
			if direct: stats.direct += 1
			PhysSafe.impulse(body, dir * j, "fire_casts.gd:_burst"); pushed.append(str(body.get("prop_id")))
	stats.pushed += pushed.size()
	if k >= 2: _knock_players(at, k, space)
	if _auth(): _burst_players(b, at, k, space)   # (fb8a §8) damage by the element rule
	if _auth(): melt_ice_at(at, CE.PILLAR_BURST_R, CE.TRAIL_BURST_R, int(b.id))   # (fb8b-cross DK-D8-42/43) a burst melts ice near it
	stats.burst += 1
	_clog({"ev": "burst", "bid": bid, "tier": int(b.tier), "at": at, "lit": lit, "pushed": pushed, "travel": snappedf(float(b.travel), 0.01)})
	_finish(bid, b, at, "burst")

## a MEGA's blast LAUNCHES players it can see (spec: "a nearby mega blast can still launch the player from the ground";
## fire immunity never blocks knockback). The server works it out from each player's newest head pose and tells that
## player's client (_knock_down) — every client owns its own body (rig authority unchanged). Offline: me.
func _knock_players(at: Vector3, k: int, space: PhysicsDirectSpaceState3D) -> void:
	var who := {}
	if Net.online():
		for id in Net.names: who[id] = Net._remote_head(id)
	else:
		var p = Net.world.player if Net.world else null
		if p != null: who[0] = (p.get_pose()["head"].origin if p.has_method("get_pose") else (p as Node3D).global_position + Vector3(0, 1.6, 0))
	for id in who:
		var head: Vector3 = who[id]
		if not head.is_finite(): continue
		var chest := head - Vector3(0, 0.45, 0)
		if space != null and not Fire.blast_sees(space, at, chest, float(F.BLAST_THICK_M[k])): continue
		var v: Vector3 = F.player_knock(k, at, chest)
		if v == Vector3.ZERO: continue
		_clog({"ev": "knock", "id": id, "v": v, "immune": Net.powers.fire_immune(id)})
		if Net.online(): _knock_down.rpc_id(id, v)
		else: _knock_apply(v)

@rpc("authority", "reliable")
func _knock_down(v: Vector3) -> void:
	if v.is_finite(): _knock_apply(v.limit_length(float(F.PLAYER_KNOCK[4])))

## (the same three body kinds Spleef's knockback handles: my bot's eye, a desktop CharacterBody, the VR rig's body)
var knocked := 0                        ## tests
func _knock_apply(v: Vector3) -> void:
	var p = Net.world.player if Net.world else null
	knocked += 1
	if p == null: return
	if "_knock_v" in p: p._knock_v += v; p._stay_after_knock = true
	elif p is CharacterBody3D: p.velocity += v
	elif p.get("body") != null and "velocity" in p.body: p.body.velocity += v

## (6C ice W5, Zeke Q11 "icicles weaken mega fireballs like water") water reaching a flying fireball: u shot-units from src
## (a parcel / ice projectile id — the SAME src counts once) go into the ball's 2 s EXTINGUISH WINDOW (water_power ext_*:
## 1 / 3 / 6 u put a normal / 2-hand / co-op ball out [spec]). Out ⇒ it ends as STEAM (no burst, nothing lit). Short of that
## the ball is WEAKENED: it shrinks (everyone sees it) and its blast is scaled by the strength left. Server only.
## → "out" | "weakened" | "" (no such ball / not counted). W6's water parcels + jets call this too.
func water_on_ball(bid: int, u: float, src: String) -> String:
	if not _auth(): return ""
	var b: Dictionary = balls.get(bid, {})
	if b.is_empty(): return ""
	if not b.has("ext"): b.ext = []
	if not Wp.ext_add(b.ext, Time.get_ticks_msec() / 1000.0, u, src): return ""
	var now := Time.get_ticks_msec() / 1000.0
	if Wp.ext_out(b.ext, now, int(b.tier)):
		stats.steamed += 1
		_clog({"ev": "steam", "bid": bid, "tier": int(b.tier), "src": src})
		_end_ball(bid, "steam")
		return "out"
	b.left = Wp.ext_left(b.ext, now, int(b.tier))
	stats.weakened += 1
	_clog({"ev": "weakened", "bid": bid, "tier": int(b.tier), "left": snappedf(float(b.left), 0.001), "src": src})
	_weak_apply(bid, float(b.left))
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): _ball_weak_down.rpc_id(other, bid, float(b.left))
	return "weakened"

@rpc("authority", "reliable")
func _ball_weak_down(bid: int, left: float) -> void:
	if balls.has(bid) and is_finite(left): balls[bid].left = clampf(left, 0.0, 1.0); _weak_apply(bid, balls[bid].left)

## a weakened ball LOOKS smaller: radius × cbrt(strength left) (its volume of fire shrinks with what's left)
func _weak_apply(bid: int, left: float) -> void:
	var b: Dictionary = balls.get(bid, {})
	if b.is_empty() or not is_instance_valid(b.get("mi")): return
	ball_size(b.mi, float(F.BALL_R[F.tier_key(int(b.tier))]) * pow(clampf(left, 0.05, 1.0), 1.0 / 3.0))

## the ball's radius now (weakened balls are smaller) — ice_casts' overlap test
func ball_r_of(bid: int) -> float:
	var b: Dictionary = balls.get(bid, {})
	if b.is_empty(): return 0.0
	return float(F.BALL_R[F.tier_key(int(b.tier))]) * pow(clampf(float(b.get("left", 1.0)), 0.05, 1.0), 1.0 / 3.0)

func _end_ball(bid: int, kind: String) -> void:
	var b: Dictionary = balls.get(bid, {})
	if b.is_empty(): return
	balls.erase(bid)
	stats.fizzled += 1
	_clog({"ev": "fizzle", "bid": bid, "travel": snappedf(float(b.travel), 0.01)})
	_finish(bid, b, b.pos, kind)

func _finish(bid: int, b: Dictionary, at: Vector3, kind: String) -> void:
	if is_instance_valid(b.get("mi")): _retire(b.mi)
	if sfx: sfx.loop_end("ball:%d" % bid)
	if kind == "steam": _steam_look(at, int(b.tier))
	else: _burst_look(at, F.tier_key(int(b.tier)), kind == "burst")
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): _ball_end.rpc_id(other, bid, at, kind)

@rpc("authority", "reliable")
func _ball_end(bid: int, at: Vector3, kind: String) -> void:
	var b: Dictionary = balls.get(bid, {})
	# (spar2) "d_me" = how far from MY body capsule it ended (tests: a hit vs a miss as the target saw it; -1 = no body)
	var dme: float = FB.body_dist(at, _my_head()) if Net.world and Net.world.player and at.is_finite() else -1.0
	stats.ended += 1; _clog({"ev": "end_" + kind, "bid": bid, "d_me": snappedf(dme, 0.01)})
	balls.erase(bid)
	if not b.is_empty() and is_instance_valid(b.get("mi")): _retire(b.mi)
	if sfx: sfx.loop_end("ball:%d" % bid)
	if kind == "steam": _steam_look(at, int(b.get("tier", 1)))
	else: _burst_look(at, F.tier_key(int(b.get("tier", 1))), kind == "burst")

## (6C water W6) a fireball put out by water/ice: a STEAM cloud + hiss (extinguish.gd) instead of the fizzle look — every peer
func _steam_look(at: Vector3, tier: int) -> void:
	var ext = Net.powers.get("ext") if Net.powers else null
	if ext: ext.steam_local(at, float(F.tier_key(tier)))

func _drop_look(bid: int) -> void:
	var b: Dictionary = balls.get(bid, {})
	balls.erase(bid)
	if is_instance_valid(b.get("mi")): _retire(b.mi)
	if sfx: sfx.loop_end("ball:%d" % bid)

# ---------------------------------------------------------------- co-op casts (server)
@rpc("any_peer", "reliable")
func _palm_up(hand: int, at: Vector3, ready: bool, charge: float, held: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "palm"): return
	_server_palm(id, hand, at, ready, charge, held)

@rpc("any_peer", "reliable")
func _coop_rel_up(hand: int, vel: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_coop_release(id, hand, vel)

## an offered palm: the same checks a flame gets (fire equipped, a real hand, within reach of the player's head)
func palm_refusal(id: int, hand: int, at: Vector3) -> String:
	if Net.powers and Net.powers.cast_lock(id) != "": return Net.powers.cast_lock(id)   # (d7a-calibcast-1115) no co-op offer while calibrating
	if hand < 0 or hand > 1: return "bad hand"
	if not at.is_finite(): return "bad numbers"
	if Net.powers.power_of(id) != "fire" and not (id == Net.powers.my_key() and Net.powers.mine() == "fire"): return "doesn't have fire"
	var r = Net._remotes.get(id)
	if r == null: return "" if id == Net.powers.my_key() else "no pose yet"
	var hp: Vector3 = r._buf.back()[1].origin if not r._buf.is_empty() else r._head.global_position
	if hp.distance_to(at) > Net.powers.CAST_REACH + Net.powers.CAST_REACH_SLACK: return "out of reach"
	return ""

func _server_palm(id: int, hand: int, at: Vector3, ready: bool, charge := 0.0, held := true) -> void:
	if ready:
		var why := palm_refusal(id, hand, at)
		if why != "":
			stats.refused += 1; _clog({"ev": "palm_refused", "id": id, "why": why})
			if _ref_say(id, why): print("[fire] palm from %d refused: %s" % [id, why])
			ready = false
	_coop_events(coop.offer(id, hand, at, Time.get_ticks_msec() / 1000.0, ready, charge, held))

func _server_coop_release(id: int, hand: int, vel: Vector3) -> void:
	if not vel.is_finite() or vel.length() > 30.0: vel = Vector3.ZERO            # a forged hand speed throws nothing
	_coop_events(coop.release(id, hand, vel, Time.get_ticks_msec() / 1000.0))

func _coop_events(evs: Array) -> void:
	for e in evs:
		var d := {"ev": "coop_" + str(e.ev), "cid": int(e.get("cid", 0))}
		for f in ["members", "key", "why", "tier", "n", "restore", "ready", "carried"]: if e.has(f): d[f] = e[f]
		_clog(d)
		match str(e.ev):
			"form":
				stats.coop_formed += 1; print("[fire] co-op cast %d formed by %s carried %.2f s" % [e.cid, str(e.members), float(e.get("carried", 0.0))])
			"rest":
				stats.coop_rest += 1; print("[fire] co-op cast %d rests: let go without a throw, the ball stays" % e.cid)
			"launch":
				stats.coop_launch += 1; _coop_end(int(e.cid), "launch", [])
				var a: PackedStringArray = str(e.members[0]).split(":")
				print("[fire] co-op cast %d launched: tier %d by %s" % [e.cid, e.tier, str(e.members)])
				_server_spawn(int(a[0]), int(a[1]), e.at, e.vel, int(e.tier))
			"fizzle", "drop":
				stats.coop_fizzle += 1; print("[fire] co-op cast %d %s: %s" % [e.cid, e.ev, str(e.get("why", ""))])
				_coop_end(int(e.cid), str(e.ev), e.get("restore", []))
				_burst_look(e.at, 2, false)
	if not evs.is_empty(): _coop_send_t = 0.0

## server: a shared cast ended — every client hears HOW (members' resting hands drop their ball unless restored)
func _coop_end(cid: int, ev: String, restore: Array) -> void:
	_coop_over_apply(cid, ev, restore)
	for other in Net.names.keys(): _coop_over_down.rpc_id(other, cid, ev, restore)

@rpc("authority", "reliable")
func _coop_over_down(cid: int, ev: String, restore: Array) -> void:
	if Net.is_server: return
	_coop_over_apply(cid, ev, restore)

func _coop_over_apply(cid: int, ev: String, restore: Array) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for k in coop_over.keys(): if now - float(coop_over[k].t) > 10.0: coop_over.erase(k)
	coop_over[cid] = {"ev": ev, "restore": restore, "t": now}
	_clog({"ev": "coop_over", "cid": cid, "how": ev, "restore": restore})

## server, every physics tick: palms of players who switched away leave, the coordinator steps, everyone hears at 10 Hz
func _coop_tick(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for k in coop.palms.keys():
		var id := int(coop.palms[k].id)
		if Net.powers.power_of(id) != "fire" and not (id == Net.powers.my_key() and Net.powers.mine() == "fire"):
			_coop_events(coop.offer(id, int(coop.palms[k].hand), Vector3.ZERO, now, false))
	_coop_events(coop.step(now, delta))
	_coop_send_t -= delta
	if _coop_send_t > 0.0: return
	_coop_send_t = FLAME_SEND_S
	var st: Array = coop.describe(now)
	if st.is_empty() and not _coop_sent_any: return
	_coop_sent_any = not st.is_empty()
	_coop_apply(st)                                                   # (a listen server draws them too)
	for other in Net.names.keys(): _coop_down.rpc_id(other, st)

@rpc("authority", "reliable")
func _coop_down(st: Array) -> void:
	if Net.is_server: return
	_coop_apply(st)

func _coop_apply(st: Array) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var seen := {}
	for c in st:
		var cid := int(c.cid); seen[cid] = true
		if not coops.has(cid):
			stats.coop_drawn += 1; _clog({"ev": "coop_drawn", "cid": cid, "members": c.members, "tier": int(c.tier)})
		elif int(coops[cid].tier) != int(c.tier) or bool(coops[cid].ready) != bool(c.ready):
			_clog({"ev": "coop_state", "cid": cid, "tier": int(c.tier), "ready": bool(c.ready), "n": (c.members as Array).size()})
		coops[cid] = {"members": c.members, "at": c.at, "r": float(c.r), "tier": int(c.tier), "ready": bool(c.ready), "t": now}
	for cid in coops.keys():
		if not seen.has(cid): coops.erase(cid); stats.coop_gone += 1; _clog({"ev": "coop_gone", "cid": cid})

# ---------------------------------------------------------------- flames (jets + fists)
@rpc("any_peer", "reliable")
func _flame_up(hand: int, mode: String, at: Vector3, dir: Vector3, n: int) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "flame"): return
	_server_flame(id, hand, mode, at, dir, n)

func flame_refusal(id: int, hand: int, mode: String, at: Vector3, dir: Vector3, n: int) -> String:
	if Net.powers and Net.powers.cast_lock(id) != "": return Net.powers.cast_lock(id)   # (d7a-calibcast-1115) no casting while calibrating
	if not (mode in ["", "JET", "FIST"]): return "bad mode"
	if hand < 0 or hand > 1: return "bad hand"
	if not at.is_finite() or not dir.is_finite() or dir.length() < 0.5 or dir.length() > 1.5: return "bad numbers"
	if n < 1 or n > 2: return "bad hand count"           # (one player's own hands; cross-player jets combine ON THE SERVER — group_jets)
	if mode == "": return ""
	if not Net.online(): return "" if Net.powers.mine() == "fire" else "doesn't have fire"
	if Net.powers.power_of(id) != "fire": return "doesn't have fire"
	var r = Net._remotes.get(id)
	if r == null: return "no pose yet"
	var hp: Vector3 = r._buf.back()[1].origin if not r._buf.is_empty() else r._head.global_position
	if hp.distance_to(at) > Net.powers.CAST_REACH + Net.powers.CAST_REACH_SLACK: return "out of reach"
	return ""

func _server_flame(id: int, hand: int, mode: String, at: Vector3, dir: Vector3, n: int) -> void:
	var key := "%d:%d" % [id, hand]
	var why := flame_refusal(id, hand, mode, at, dir, n)
	if why != "":
		stats.refused += 1; _clog({"ev": "flame_refused", "id": id, "why": why})
		if mode != "" and _ref_say(id, why): print("[fire] flame from %d refused: %s" % [id, why])
		if flames.has(key): flames.erase(key); _relay_flame(id, hand, "", at, Vector3.FORWARD, 1)
		return
	if mode == "":
		if flames.has(key): _clog({"ev": "flame_off", "id": id, "hand": hand})
		flames.erase(key)
	else:
		var f: Dictionary = flames.get(key, {})
		if f.is_empty() or f.mode != mode: f = {"touched": {}}; _clog({"ev": "flame_on", "id": id, "hand": hand, "mode": mode, "n": n})
		f.merge({"id": id, "hand": hand, "mode": mode, "at": at, "dir": dir.normalized(), "n": n, "t": Time.get_ticks_msec() / 1000.0}, true)
		flames[key] = f
	_relay_flame(id, hand, mode, at, dir, n)

func _relay_flame(id: int, hand: int, mode: String, at: Vector3, dir: Vector3, n: int) -> void:
	if not (Net.online() and Net.is_server): return
	for other in Net.names.keys():
		if other != id: _flame_down.rpc_id(other, id, hand, mode, at, dir, n)

@rpc("authority", "reliable")
func _flame_down(id: int, hand: int, mode: String, at: Vector3, dir: Vector3, n: int) -> void:
	if Net.is_server: return
	var key := "%d:%d" % [id, hand]
	if mode == "": flames.erase(key)
	else:
		if not flames.has(key): stats.drawn += 1; _clog({"ev": "flame_drawn", "id": id, "hand": hand, "mode": mode})
		flames[key] = {"id": id, "hand": hand, "mode": mode, "at": at, "dir": dir, "n": n, "t": Time.get_ticks_msec() / 1000.0}

## server, 10 Hz: jets lay torch-strength flame points along their reach (cut at the first wall); fists ignite what they touch
func _heat_flames(delta: float, space: PhysicsDirectSpaceState3D) -> void:
	_heat_acc += delta
	if _heat_acc < FLAME_SEND_S: return
	_heat_acc = 0.0
	var now := Time.get_ticks_msec() / 1000.0
	for key in flames.keys():
		var f: Dictionary = flames[key]
		var gone: bool = now - float(f.t) > FLAME_TTL_S
		if Net.online() and Net.powers.power_of(int(f.id)) != "fire": gone = true    # switched away: the flame ends
		if gone:
			flames.erase(key); _clog({"ev": "flame_expired", "key": key}); _relay_flame(int(f.id), int(f.hand), "", f.at, Vector3.FORWARD, 1); continue
		if f.mode == "FIST":
			for id in Fire.magic_ignite(f.at, F.FIST_R):
				if not f.touched.has(id): f.touched[id] = true; stats.lit += 1; _clog({"ev": "fist_lit", "id": id})
			_fist_knock(f, space, now)
	_heat_jets(space)

## (5A, Zeke 11-13: a burning-fist punch hits "a little harder / more KNOCKBACK" than a bare one) a loose prop the burning
## knuckles reach gets an extra impulse along the fist's motion (from its streamed positions, 10 Hz), scaled by its speed —
## once per prop per FIST_KNOCK_COOL_S. The bare punch itself is the hand's own physics, untouched.
func _fist_knock(f: Dictionary, space: PhysicsDirectSpaceState3D, now: float) -> void:
	var at: Vector3 = f.at
	var v := Vector3.ZERO
	if f.has("prev_at") and now - float(f.prev_t) > 0.02: v = (at - (f.prev_at as Vector3)) / (now - float(f.prev_t))
	f.prev_at = at; f.prev_t = now
	if space == null or v.length() < F.FIST_KNOCK_MIN_MPS: return
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = F.FIST_R
	q.shape = sp; q.transform = Transform3D(Basis(), at); q.collision_mask = 1 << 2
	var kt: Dictionary = f.get("knocked", {})
	for h in space.intersect_shape(q, 8):
		var b = h.collider
		if not (b is RigidBody3D) or b.freeze: continue
		if now - float(kt.get(b.get_instance_id(), -10.0)) < F.FIST_KNOCK_COOL_S: continue
		kt[b.get_instance_id()] = now
		PhysSafe.impulse(b, v.normalized() * F.FIST_KNOCK_NS * clampf(v.length() / 4.0, 0.0, 1.5), "fire_casts.gd:_fist_knock")
		stats.fist_knock += 1; _clog({"ev": "fist_knock", "id": str(b.get("prop_id")), "v": snappedf(v.length(), 0.01)})
	f.knocked = kt

## (inside _heat_flames, after the per-flame pass) every JET group heats ONCE along its combined reach
func _heat_jets(space: PhysicsDirectSpaceState3D) -> void:
	var groups: Array = Coop.group_jets(flames)
	var sig := ""
	for g in groups:
		var ids := {}
		for k in g.keys: ids[int(flames[k].id)] = true
		if ids.size() > 1: sig += str(g.keys)
		var reach := jet_reach_clear(space, g.at, g.dir, F.jet_reach(int(g.n)))
		for k in g.keys: flames[k].reach = reach; flames[k].gn = int(g.n)
		var d := 0.15
		while d <= reach:
			var wd: float = float(F.JET_WIDTH.get(int(g.n), 0.12)) * (0.3 + 0.7 * d / maxf(reach, 0.01))   # the flame's radius there
			Fire.igniters.append({"at": (g.at as Vector3) + (g.dir as Vector3) * d, "until": Fire.now() + 0.2,
				"q": float(F.JET_Q.get(int(g.n), F.JET_Q[1])), "r": maxf(Fire.TORCH_R, wd)})          # (fire5a) a jet burns HOTTER
			d += F.JET_IGNITE_STEP
		if float(F.JET_PUSH_N.get(int(g.n), 0.0)) > 0.0: _jet_push(space, g, reach)
		if _auth(): _jet_ice(g, reach, ids)                     # (fb8b-cross DK-D8-42) a jet melts ice + thaws frozen players
	if sig != _jet_sig:
		_jet_sig = sig
		if sig != "":
			stats.jet_combined += 1
			var gs: Array = groups.filter(func(g): return str(g.keys) in sig).map(func(g): return {"keys": g.keys, "n": g.n})
			_clog({"ev": "jet_combined", "groups": gs}); print("[fire] jets combined across players: %s" % str(gs))

# ---------------------------------------------------------------- (fb8b-cross-1120) DK-D8-42/43 FIRE MELTS ICE
## server: fire at `at` melts ice pillars within pr of it and skate-trail sections within tr (the skater whose nearest ice that
## was stops skating — ice_skate.fire_melt). → {pillars, secs} melted
func melt_ice_at(at: Vector3, pr: float, tr: float, by := -1) -> Dictionary:
	var out := {"pillars": [], "secs": []}
	if not _auth() or Net.powers == null: return out
	var ist = Net.powers.get("ice_streams")
	if ist != null and ist.has_method("fire_melt"): out.pillars = ist.fire_melt(at, pr)
	var sk = Net.powers.get("skate")
	if sk != null and sk.has_method("fire_melt"): out.secs = sk.fire_melt(at, tr, by)
	if not (out.pillars as Array).is_empty() or not (out.secs as Array).is_empty():
		stats.ice_melted = int(stats.get("ice_melted", 0)) + (out.pillars as Array).size() + (out.secs as Array).size()
	return out

## a fire JET (10 Hz): melts the ice along its (wall-clipped) cone, and THAWS every frozen/slowed player in it who isn't one of
## its casters — a teammate's fire on you melts you out (status_fx.jet_thaw, stacking with your own fire). No damage: jets
## never hurt players (only fireballs do).
func _jet_ice(g: Dictionary, reach: float, owners: Dictionary) -> void:
	var at: Vector3 = g.at; var dir: Vector3 = (g.dir as Vector3).normalized()
	var by: int = int(owners.keys()[0]) if not owners.is_empty() else -1
	var d := minf(0.3, reach)
	while true:                                                     # points every JET_MELT_STEP_M + ALWAYS the tip: the reach is
		var wd: float = float(F.JET_WIDTH.get(int(g.n), 0.12)) * (0.3 + 0.7 * d / maxf(reach, 0.01))   # clipped AT the ice it hit
		var r := maxf(wd, 0.15) + (CE.JET_TIP_SLACK_M if d >= reach - 1e-3 else 0.0)
		melt_ice_at(at + dir * d, r, r if CE.JET_MELTS_TRAILS else 0.0, by)
		if d >= reach - 1e-3: break
		d = minf(d + CE.JET_MELT_STEP_M, reach)
	var st = Net.powers.get("status") if Net.powers else null
	if st == null or not st.has_method("jet_thaw"): return
	var heads := _player_heads()
	for pid in heads:
		if owners.has(int(pid)): continue
		var c: Vector3 = (heads[pid] as Vector3) + Vector3(0, -0.6, 0)
		var along := (c - at).dot(dir)
		if along < 0.0 or along > reach: continue
		var wd2: float = float(F.JET_WIDTH.get(int(g.n), 0.12)) * (0.3 + 0.7 * along / maxf(reach, 0.01))
		if ((c - at) - dir * along).length() > wd2 + CE.JET_THAW_BODY_R: continue
		st.jet_thaw(int(pid), int(g.n), by)

## the 4-hand jet's push: a steady force on loose props inside its cone (full at the palm, 0 at the reach), only what the
## flame can SEE (walls stop it), never someone else's simulated prop; impulse = force × the 10 Hz step (mass answers)
func _jet_push(space: PhysicsDirectSpaceState3D, g: Dictionary, reach: float) -> void:
	if space == null or reach <= 0.05: return
	var at: Vector3 = g.at; var dir: Vector3 = g.dir
	var w: float = float(F.JET_WIDTH.get(int(g.n), 0.5))
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = reach * 0.5 + w + 0.3
	q.shape = sp; q.transform = Transform3D(Basis(), at + dir * reach * 0.5); q.collision_mask = 1 << 2
	var seen := {}
	for r in space.intersect_shape(q, 64):
		var body = r.collider
		if not (body is RigidBody3D) or seen.has(body): continue
		seen[body] = true
		var c: Vector3 = (body as Node3D).global_position
		var along := (c - at).dot(dir)
		if along < 0.0 or along > reach: continue
		if ((c - at) - dir * along).length() > w * (0.3 + 0.7 * along / reach) + 0.3: continue   # the cone (+ the prop's size)
		if body.freeze: stats.skipped_owned += 1; continue
		if not Fire._sees(space, at, c): continue
		PhysSafe.impulse(body, dir * float(F.JET_PUSH_N[int(g.n)]) * (1.0 - along / reach) * FLAME_SEND_S, "fire_casts.gd:_jet_push")
		stats.jet_pushed += 1

## how far a jet reaches before the first wall (walls stop heat — spec "cover")
static func jet_reach_clear(space: PhysicsDirectSpaceState3D, at: Vector3, dir: Vector3, reach: float) -> float:
	if space == null: return reach
	var h := Layers.world_ray(space, at, at + dir.normalized() * reach)   # (mp6c-1114) players' server capsules don't stop heat
	return reach if h.is_empty() else at.distance_to(h.position)

func peer_gone(id: int) -> void:
	for key in flames.keys(): if int(flames[key].id) == id: flames.erase(key)
	for h in 2: _charge_end(id, h)                         # (spar2) their forming balls go with them
	_catch_armed.erase(id)                                 # (firegest-1121) a left player's armed catch goes too
	if Net.is_server: _coop_events(coop.peer_gone(id, Time.get_ticks_msec() / 1000.0))

# ---------------------------------------------------------------- looks (clients; nothing when headless)
## realistic, steady: fire_power_fx.gd builds them (flipbook sims + hot cores + embers + smoke), lights from a pool of 2, a
## burst SWELLS in over ≥ BURST_RISE_S (photosensitivity). _mat = the burst's soft heat glow
static var _mats := {}
static func _mat(col: Color, a: float) -> StandardMaterial3D:
	var k := "%s:%.2f" % [col.to_html(), a]
	if _mats.has(k): return _mats[k]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(col.r, col.g, col.b, a)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[k] = m
	return m

const CORE := Color(1.0, 0.85, 0.45)
const OUTER := Color(1.0, 0.38, 0.06)
const MEGA := Color(0.45, 0.6, 1.0)       ## (spec: blue for the hotter mega — tentative, colour never sets strength)

## (fix5a-1113, Zeke 12:35 "only the first fire one" lagged) FxWarm's maker — one of every fire-power look (+ the fizzle burst)
## + the burst's glow dome (its own additive material on a sphere — never in the old prewarm) + a pool light; drawn under the
## loading cover through the ONE registry (fx_warm.gd). The old _prewarm/_pw_t path below stays inert (never assigned).
func _warm_node() -> Node3D:
	var pw := FX.prewarm_node()
	var mi := MeshInstance3D.new(); mi.name = "FireGlow"
	var sm := SphereMesh.new(); sm.radius = 0.5; sm.height = 1.0; sm.radial_segments = 16; sm.rings = 8
	mi.mesh = sm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m: StandardMaterial3D = _mat(OUTER, 0.0).duplicate(); m.albedo_color.a = 0.05
	mi.material_override = m; mi.scale = Vector3.ONE * 0.01
	pw.add_child(mi)
	var l := OmniLight3D.new(); l.light_color = Color(1.0, 0.55, 0.22); l.omni_range = 2.0; l.light_energy = 0.002; l.shadow_enabled = false
	l.distance_fade_enabled = true; l.distance_fade_begin = 20.0; l.distance_fade_length = 6.0
	pw.add_child(l)
	return pw

func _ball_look(at: Vector3, r: float) -> Node3D:
	if _headless: return null
	var root := FX.ball(r, r > 0.1)                       # megas (and the shared/merged ball) burn blue-white
	root.set_meta("heat", clampf(r * 4.0, 0.4, 3.0))
	_world().add_child(root); root.global_position = at
	return root

## resize a ball look (merged / shared balls grow with their charge) — particles don't follow node scale
func ball_size(root: Node3D, r: float) -> void:
	FX.set_ball_r(root, r)
	if root and is_instance_valid(root): root.set_meta("heat", clampf(r * 4.0, 0.4, 3.0))

## a look that ends: its flames stop emitting and the last puffs live out (a trail never pops away), then it's freed
func _retire(n: Node) -> void:
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion(): return
	if not (n is Node3D) or n.get_meta("retired", false): n.queue_free(); return
	n.set_meta("retired", true); n.set_meta("heat", 0.0)
	var life := 0.0
	for c in n.get_children():
		if c is GPUParticles3D: (c as GPUParticles3D).emitting = false; life = maxf(life, (c as GPUParticles3D).lifetime)
		elif c is MeshInstance3D: (c as MeshInstance3D).visible = false
	_dying.append([n, _fx_t + life + 0.1])

func _burst_look(at: Vector3, tier: int, burst: bool) -> void:
	if sfx_on():                                         # (firesfx) hit 3D|3E at random · mega 5 (4-hand deeper) · fizzle 3C
		if burst and tier >= 2: sfx.play("mega", at, 0.0, 0.8 if tier >= 4 else 1.0)
		elif burst: sfx.play(sfx.hit_pick(), at)
		else: sfx.play("fizzle", at, 3.0 if tier >= 2 else 0.0, 0.85 if tier >= 2 else 1.0)
	if burst:                                            # (fire5a) the light FLASH of every burst — planned even headless (tests)
		_flash_at.append([at, _fx_t, float(F.FLASH_HEAT[F.tier_key(tier)])]); stats.flashes += 1
	if _headless: return
	var size: float = float(F.BLAST_R[tier]) if burst else 0.25
	# the heat glow: a soft sphere that SWELLS in over ≥ BURST_RISE_S (photosensitivity) and fades — under the sim
	var mi := MeshInstance3D.new(); mi.name = "FireGlow"
	var sm := SphereMesh.new(); sm.radius = 0.5; sm.height = 1.0; sm.radial_segments = 16; sm.rings = 8
	mi.mesh = sm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m: StandardMaterial3D = _mat(OUTER, 0.0).duplicate()      # (a burst is fire + smoke whatever the ball was: no blue dome)
	mi.material_override = m
	_world().add_child(mi); mi.global_position = at
	mi.scale = Vector3.ONE * size * 0.2               # (perf: a dome you stand INSIDE is a full-screen layer — keep it small)
	var tw := mi.create_tween()
	tw.tween_property(m, "albedo_color:a", 0.1 if burst else 0.04, BURST_RISE_S)
	tw.parallel().tween_property(mi, "scale", Vector3.ONE * size * 0.7, BURST_RISE_S + BURST_FADE_S)
	tw.tween_property(m, "albedo_color:a", 0.0, BURST_FADE_S)
	tw.tween_callback(mi.queue_free)
	var fx := FX.burst(size, tier, burst)
	fx.set_meta("heat", (2.0 + tier) if burst else 0.0)
	_world().add_child(fx); fx.global_position = at
	_dying.append([fx, _fx_t + float(fx.get_meta("life", 2.0))])

# ---------------------------------------------------------------- light on the surroundings (a pool, not one per fire)
## N_LIGHTS OmniLights go to the hottest looks near the camera (held balls, jets, bursts); smooth flicker 1.7 Hz ±15 %
## (Settings ▸ Comfort ▸ Fire flicker off = steady); a burst's light SWELLS in (≥ BURST_RISE_S) and fades — no flash.
const N_LIGHTS := 2
var _lights: Array = []
var _dying: Array = []                 ## [node, free-at] — retired looks living out their last puffs, bursts
var _flash_at: Array = []              ## [at, start t, heat] — burst lights
var _fx_t := 0.0
var _noise := FastNoiseLite.new()
var _prewarm: Node3D = null
var _pw_t := -1.0
var light_energy_log := PackedFloat32Array()   ## tests: light 0's energy ÷ its base each frame (last 600)

func _ready() -> void:
	sfx = Sfx.new(); sfx.name = "FireSfx"; add_child(sfx)   # (firesfx) headless = the same bookkeeping, no audio nodes
	if _headless: return
	sfx.preload_all()                                     # every stream loaded at boot (behind the loading cover): no first-cast hitch
	_noise.seed = 1112; _noise.frequency = FX.LIGHT_FLICKER_HZ
	for i in N_LIGHTS:
		var l := OmniLight3D.new(); l.name = "FirePowerLight%d" % i; l.top_level = true; l.visible = false
		l.light_color = Color(1.0, 0.55, 0.22); l.omni_range = 4.0; l.omni_attenuation = 1.5; l.shadow_enabled = false
		l.distance_fade_enabled = true; l.distance_fade_begin = 20.0; l.distance_fade_length = 6.0
		# (rbfire-1114) the ONE shadowed pool light renders DUAL-PARABOLOID (2 passes) not CUBE (6): renderbudget temple_fire
		# shadow draws 114–117 → see the commit (cube re-drew every caster in its ≤10 m range six times; a flickering fire light hides DP seams)
		l.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
		add_child(l); _lights.append(l)
	FxWarm.register("fire_power", _warm_node)   # (fix5a-1113) warmed under the loading cover by fx_warm.gd (was FX.prewarm here)

func _process(delta: float) -> void:
	_charge_tick()                                         # (spar2) forming balls whose stream stopped end (headless too)
	if not _headless: _draw_charges()
	if _headless:
		_fx_t += delta; light_plan_last = light_plan(Vector3.ZERO)
		if sfx: sfx.listener = _my_head()                 # (firesfx) headless bots/tests: the ears are my head
		return
	_fx_t += delta
	if _prewarm:
		var cam := get_viewport().get_camera_3d()
		if cam:                                          # drawn (tiny) 0.6 m ahead of the camera for 1 s, then gone
			_prewarm.global_position = cam.global_position - cam.global_basis.z * 0.6
			if _pw_t < 0.0: _pw_t = _fx_t
			if _fx_t - _pw_t > 1.0: _prewarm.queue_free(); _prewarm = null
	for i in range(_dying.size() - 1, -1, -1):
		var d: Array = _dying[i]
		if _fx_t >= float(d[1]) or not is_instance_valid(d[0]):
			if is_instance_valid(d[0]): (d[0] as Node).queue_free()
			_dying.remove_at(i)
	_place_lights()

## (fire5a, Zeke 11-13 13:58 "FIRE POWERS CAST LIGHT") what the pool lights go to, from the DATA (works headless — tests):
## a flying ball's light is AT the ball every frame (it lights things along its path), jets light from 40 % down their flame,
## held/merged palm balls + co-op balls from their looks, bursts FLASH (FLASH_HEAT, swelling in over ≥ BURST_RISE_S —
## photosensitivity: never a strobe). Warmth/size scale with output; the strongest light casts shadows only if it's
## ≥ LIGHT_SHADOW_HEAT (frame budget: one shadowed omni at most). → [{at, heat, blue, energy, range, shadow, kind}] best first
var light_plan_last: Array = []
var shadows_ok := true                 ## (perf A/B) false = the pool lights never cast shadows
func light_plan(eye: Vector3) -> Array:
	var cand := []                                       # [score, at, heat, blue, kind]
	var add := func(at: Vector3, heat: float, blue: bool, kind: String) -> void:
		if heat <= 0.0 or not at.is_finite(): return
		cand.append([heat / (1.0 + at.distance_squared_to(eye) * 0.05), at, heat, blue, kind])
	for bid in balls:
		var b: Dictionary = balls[bid]
		var bk := F.tier_key(int(b.tier))
		add.call(b.pos, clampf(float(F.BALL_R[bk]) * 4.0, 0.4, 3.0) + (1.0 if bk >= 2 else 0.6), bk >= 2, "ball")
	var my: int = Net.powers.my_key() if Net.powers else 0
	var seen_j := {}
	for k in flames:
		var f: Dictionary = flames[k]
		if Net.online() and int(f.id) == my: continue
		seen_j[k] = true
		add.call(_flame_light_at(f), _flame_heat(f), false, str(f.mode).to_lower())
	for h in 2:
		var f: Dictionary = _my_flame[h]
		if f.is_empty() or seen_j.has(Coop.key(my, h)): continue
		add.call(_flame_light_at(f), _flame_heat(f), false, str(f.mode).to_lower())
	for n in _extra_lit:
		if is_instance_valid(n) and (n as Node3D).is_visible_in_tree(): add.call((n as Node3D).global_position, float(n.get_meta("heat", 1.0)), bool(n.get_meta("blue", false)), "palm")
	for cid in coops: add.call(coops[cid].at, 2.0, true, "coop")
	for i in range(_flash_at.size() - 1, -1, -1):
		var f: Array = _flash_at[i]; var age: float = _fx_t - float(f[1])
		if age > BURST_RISE_S + 1.2: _flash_at.remove_at(i); continue
		var k: float = smoothstep(0.0, BURST_RISE_S, age) * (1.0 - smoothstep(BURST_RISE_S, BURST_RISE_S + 1.2, age))
		if k > 0.0: cand.append([float(f[2]) * k * 2.0 / (1.0 + (f[0] as Vector3).distance_squared_to(eye) * 0.05), f[0], float(f[2]) * k, false, "flash"])
	cand.sort_custom(func(a, b): return a[0] > b[0])
	var out := []
	for i in mini(N_LIGHTS, cand.size()):
		var c: Array = cand[i]
		var heat: float = c[2]
		out.append({"at": c[1], "heat": heat, "blue": c[3], "kind": c[4], "energy": 0.55 + 0.45 * heat,
			"range": minf(2.0 + heat * 0.8, 10.0), "shadow": shadows_ok and i == 0 and heat >= F.LIGHT_SHADOW_HEAT})
	return out

func _flame_heat(f: Dictionary) -> float:
	return float(clampi(int(f.get("gn", f.get("n", 1))), 1, 4)) * 1.2 if str(f.get("mode", "")) == "JET" else 1.6   # (5A) the fist aura is BRIGHT

func _flame_light_at(f: Dictionary) -> Vector3:
	if str(f.get("mode", "")) != "JET": return f.at
	var n := clampi(int(f.get("gn", f.get("n", 1))), 1, 4)
	var r: float = float(f.get("reach", -1.0))
	if r < 0.0: r = F.jet_reach(n)
	return (f.at as Vector3) + (f.dir as Vector3).normalized() * r * 0.4

func _place_lights() -> void:
	var eye: Vector3 = Acoustics.listener(self)                  # (fix9d2) the camera, else my head — never the world origin
	var plan := light_plan(eye)
	light_plan_last = plan
	var flick: bool = Settings.get_value("comfort", "fire_flicker") != false
	for i in mini(N_LIGHTS, _lights.size()):
		var l: OmniLight3D = _lights[i]
		if i >= plan.size(): l.visible = false; l.shadow_enabled = false; continue
		var c: Dictionary = plan[i]
		var n := (_noise.get_noise_1d(_fx_t + i * 37.0) * 0.7 + _noise.get_noise_1d(_fx_t * 2.3 + 90.0 + i * 11.0) * 0.3) if flick else 0.0
		var base: float = c.energy
		l.visible = true; l.global_position = c.at
		l.light_color = Color(0.6, 0.75, 1.0) if c.blue else Color(1.0, 0.55, 0.22)
		l.omni_range = c.range                          # (perf: every lit mesh in range pays per pixel on Mobile)
		l.light_energy = base * (1.0 + n * FX.LIGHT_FLICKER_A)
		if l.shadow_enabled != bool(c.shadow): l.shadow_enabled = bool(c.shadow)   # ONE shadowed light at most: the strongest
		if i == 0:
			light_energy_log.append(l.light_energy / base)
			if light_energy_log.size() > 600: light_energy_log = light_energy_log.slice(light_energy_log.size() - 600)

## looks the rig owns (palm balls, my merged ball) that should also get light: it registers them here
var _extra_lit: Array = []
func light_me(n: Node3D, on: bool) -> void:
	_extra_lit = _extra_lit.filter(func(x): return is_instance_valid(x))
	if on and n and not n in _extra_lit: _extra_lit.append(n)
	elif not on: _extra_lit.erase(n)

## a flame look: JET = a flame stream from the palm along dir (its reach by hands), FIST = flames round the knuckles.
## The look itself: fire_power_fx.gd (flipbook puffs + white-hot core + smoke + embers); re-posed every frame here.
func _flame_look(mi, mode: String, at: Vector3, dir: Vector3, n: int):
	if _headless: return null
	if mode == "":
		if mi and is_instance_valid(mi): _retire(mi)
		return null
	if mi == null or not is_instance_valid(mi) or str(mi.get_meta("mode", "")) != mode + str(n):
		if mi and is_instance_valid(mi): _retire(mi)
		mi = FX.jet(F.jet_reach(n), float(F.JET_WIDTH[clampi(n, 1, 4)]), n) if mode == "JET" else FX.fist()
		mi.set_meta("mode", mode + str(n)); mi.set_meta("heat", float(n) if mode == "JET" else 0.5)
		_world().add_child(mi)
	var d := dir.normalized() if dir.length() > 0.01 else Vector3.FORWARD
	var up := Vector3.UP if absf(d.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	mi.global_transform = Transform3D(Basis.looking_at(d, up), at)
	return mi

## every jet I can see (others' + mine) grouped the way the server groups them → the hands a jet's LOOK is drawn for
func _all_flames() -> Dictionary:
	var all := {}
	var my: int = Net.powers.my_key()
	for k in flames: if int(flames[k].id) != my: all[k] = flames[k]
	for h in 2: if not (_my_flame[h] as Dictionary).is_empty(): all[Coop.key(my, h)] = _my_flame[h]
	return all

func _combined_n(hand: int, n: int) -> int:
	if not Net.online() or flames.is_empty(): return n
	var k := Coop.key(Net.powers.my_key(), hand)
	for g in Coop.group_jets(_all_flames()): if k in g.keys: return maxi(int(g.n), n)
	return n

func _draw_others() -> void:
	if _headless: return
	var my: int = Net.powers.my_key()
	for key in _looks.keys():
		if not flames.has(key): _looks[key] = _flame_look(_looks[key], "", Vector3.ZERO, Vector3.FORWARD, 1); _looks.erase(key)
	var gn := {}
	if not flames.is_empty():
		for g in Coop.group_jets(_all_flames()): for k in g.keys: gn[k] = int(g.n)
	for key in flames:
		var f: Dictionary = flames[key]
		if int(f.id) == my: continue
		_looks[key] = _flame_look(_looks.get(key), f.mode, f.at, f.dir, int(gn.get(key, f.n)))
	# shared (co-op) balls: one heavy ball each, at the server's lagged centre, its radius growing with the charge
	for cid in _coop_looks.keys():
		if not coops.has(cid):
			if is_instance_valid(_coop_looks[cid]): _retire(_coop_looks[cid])
			_coop_looks.erase(cid)
	for cid in coops:
		var c: Dictionary = coops[cid]
		if not _coop_looks.has(cid) or not is_instance_valid(_coop_looks[cid]): _coop_looks[cid] = _ball_look(c.at, 1.0)
		var mi: Node3D = _coop_looks[cid]
		if mi: mi.global_position = (mi.global_position).lerp(c.at, 0.5); ball_size(mi, maxf(float(c.r), 0.04))

## {"cmd":"fire_casts"} — what tests read
func describe() -> Dictionary:
	var fl := {}
	for k in flames: fl[k] = {"mode": flames[k].mode, "n": flames[k].n, "reach": snappedf(float(flames[k].get("reach", -1.0)), 0.01)}
	var lp := []
	for l in light_plan_last: lp.append({"at": [snappedf(l.at.x, 0.01), snappedf(l.at.y, 0.01), snappedf(l.at.z, 0.01)], "heat": snappedf(float(l.heat), 0.01), "kind": l.kind, "range": snappedf(float(l.range), 0.01), "shadow": l.shadow})
	var bp := {}
	for bid in balls: bp[bid] = [snappedf(balls[bid].pos.x, 0.01), snappedf(balls[bid].pos.y, 0.01), snappedf(balls[bid].pos.z, 0.01)]
	var sd: Dictionary = sfx.describe() if sfx else {}
	if sfx: sd.events = sfx.events.slice(maxi(sfx.events.size() - 40, 0))
	return {"sfx": sd, "balls": balls.size(), "ball_pos": bp, "flames": fl, "mine": mine, "stats": stats, "lights": lp, "wind_sources": WindSources.sources.size(),
		"wind_pushes": WindSources.pushes, "log": log.slice(maxi(log.size() - 24, 0))}

# ---------------------------------------------------------------- SOUND (firesfx-1113; fire_sfx.gd = the voices + levels)
## every peer that has ears: players (audio) + headless bots/tests (mock voices, the same bookkeeping) — NEVER the
## dedicated server (headless + online server: nobody listens there, and it never loads a stream)
func sfx_on() -> bool:
	return sfx != null and not (_headless and Net.online() and Net.is_server)

func _my_head() -> Vector3:
	var p = Net.world.player if Net.world else null
	if p == null: return Vector3.ZERO
	if p.has_method("get_pose"): return p.get_pose()["head"].origin
	return (p as Node3D).global_position + Vector3(0, 1.6, 0) if p is Node3D else Vector3.ZERO

## the jet loop's mix at OUTPUT o (0..1) for n hands combined (Zeke: "louder + brighter + bluer toward max, so you can tell
## when you're maxed"): the dark (low-passed) loop fades into the bright one with the hiss (equal power), the whole roar
## rises 14 dB from closed to max (the ramp's own curve), pitch rises a touch; 2/4 hands deeper + a little louder (≤ 0 dB)
static func jet_mix(o: float, n: int) -> Dictionary:
	o = clampf(o, 0.0, 1.0)
	var t := 1 if n <= 1 else (2 if n <= 3 else 4)
	var g := -14.0 * (1.0 - o) + float({1: 0.0, 2: 1.5, 4: 2.4}[t])
	var p: float = float({1: 1.0, 2: 0.9, 4: 0.8}[t]) * (0.94 + 0.08 * o)
	return {"low_db": g + linear_to_db(maxf(cos(o * PI * 0.5), 0.001)), "high_db": g + linear_to_db(maxf(sin(o * PI * 0.5), 0.001)), "pitch": p}

var _sfx_flames := {}                  ## loop keys my flames held last tick (the ones gone this tick end NOW)
var _phys_t := 0.0                     ## physics-tick clock (punch speeds)
var _fist_st := {}                     ## flame key -> {at, t, v, touch, last} (burning-punch contact onsets)
## every jet (ONE voice pair per combined group — two hands that combine = one bigger flame sound) + every fist aura,
## mine + everyone's I can see; burning PUNCH on the knuckles' contact onset (any peer — the server's knock isn't relayed)
func _flame_sfx(space: PhysicsDirectSpaceState3D) -> void:
	var live := {}
	var all := _all_flames() if not flames.is_empty() or mine != ["", ""] else {}
	if not all.is_empty():
		var my: int = Net.powers.my_key() if Net.powers else 0
		var jets := {}
		for k in all: if str(all[k].get("mode", "")) == "JET": jets[k] = all[k]
		for g in (Coop.group_jets(jets) if not jets.is_empty() else []):
			var o := -1.0
			for k in g.keys:
				var f: Dictionary = jets[k]
				if int(f.id) == my: o = maxf(o, float(my_throttle[clampi(int(f.hand), 0, 1)]))
			if o < 0.0: o = F.THROTTLE_INIT                       # (others' throttle isn't streamed: their default)
			var n := clampi(int(g.n), 1, 4)
			var at: Vector3 = (g.at as Vector3) + (g.dir as Vector3).normalized() * 0.25
			var m := jet_mix(o, n)
			var key := "jet:" + str(g.keys[0])
			sfx.loop_set(key + ":lo", "jet_low", at, m.low_db, m.pitch); sfx.loop_set(key + ":hi", "jet_high", at, m.high_db, m.pitch)
			live[key + ":lo"] = true; live[key + ":hi"] = true
		var now := _phys_t                                         # (the physics clock: headless frames come in bursts)
		for k in all:
			var f: Dictionary = all[k]
			if str(f.get("mode", "")) != "FIST": continue
			sfx.loop_set("aura:" + str(k), "aura", f.at); live["aura:" + str(k)] = true
			_fist_punch(str(k), f.at, now, space)
	for k in _sfx_flames: if not live.has(k): sfx.loop_end(k)
	for k in _fist_st.keys(): if not live.has("aura:" + k): _fist_st.erase(k)
	_sfx_flames = live

## the burning punch 9: the knuckles TOUCH something (world or a prop) they weren't touching, moving ≥ FIST_KNOCK_MIN_MPS
## (the same "a moving fist" rule as the knock), at most once per PUNCH_COOL_S per fist — a fist dragged along a wall or
## resting on a table never repeats it
const PUNCH_COOL_S := 0.25
const PUNCH_R := 0.1
func _fist_punch(key: String, at: Vector3, now: float, space: PhysicsDirectSpaceState3D) -> void:
	var st: Dictionary = _fist_st.get(key, {})
	if st.is_empty():
		_fist_st[key] = {"at": at, "t": now, "v": 0.0, "touch": _fist_touch(space, at), "last": -10.0}; return
	if not at.is_equal_approx(st.at) and now - float(st.t) > 0.004:      # a NEW position (mine every tick, others' at 10 Hz)
		st.v = at.distance_to(st.at) / (now - float(st.t)); st.at = at; st.t = now
	var touch := _fist_touch(space, at)
	if touch and not bool(st.touch) and float(st.v) >= F.FIST_KNOCK_MIN_MPS and now - float(st.last) >= PUNCH_COOL_S:
		st.last = now; sfx.play("punch", at, 0.0, randf_range(0.95, 1.05))
	st.touch = touch

func _fist_touch(space: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	if space == null or not at.is_finite(): return false
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = PUNCH_R
	q.shape = sp; q.transform = Transform3D(Basis(), at); q.collision_mask = 1 | (1 << 2)   # WORLD | PROPS
	return not space.intersect_shape(q, 1).is_empty()

## the mega CHARGE 4 for a ball being charged: p = charge progress 0..1 (≥ 1 = charged), tier 2 | 4; p < 0 = it ended.
## 2-hand: the 3 s build scrubbed to the REAL charge (pauses when the charge pauses), then the charged crackle (+3 dB over a
## palm) until the throw. 4-hand (5.5 s): the build at 0.75 pitch over the LAST 4 s (deeper — a different tier sounds
## different), the charged crackle deeper + louder.
func charge_sfx(key: String, at: Vector3, p: float, tier: int) -> void:
	if not sfx_on(): return
	var k := "charge:" + key
	if p < 0.0: sfx.loop_end(k); return
	if tier >= 4:
		var tpos := clampf((p * float(Coop.CHARGE_S[4]) - 1.5) * 0.75, 0.0, Sfx.CHARGE_BUILD_S)
		if p >= 1.0 or tpos <= 0.0: sfx.loop_set(k, "charged", at, 2.0, 0.85)
		else: sfx.loop_set(k, "charge", at, 1.0, 0.75, tpos)
	elif p >= 1.0: sfx.loop_set(k, "charged", at)
	else: sfx.loop_set(k, "charge", at, 0.0, 1.0, clampf(p, 0.0, 1.0) * Sfx.CHARGE_BUILD_S)

## shared (co-op) casts: their charge from the server's word (radius → progress; ready = charged)
var _sfx_coops := {}
func _coop_sfx() -> void:
	for cid in _sfx_coops.keys(): if not coops.has(cid): charge_sfx("coop:%d" % cid, Vector3.ZERO, -1.0, 2); _sfx_coops.erase(cid)
	for cid in coops:
		var c: Dictionary = coops[cid]
		var t := 4 if int(c.tier) >= 4 else 2
		var r0: float = float(F.BALL_R[1 if t == 2 else 2]); var r1: float = float(F.BALL_R[t])
		var p := 1.0 if bool(c.ready) else clampf((float(c.r) - r0) / (r1 - r0), 0.0, 0.999)
		charge_sfx("coop:%d" % cid, c.at, p, t); _sfx_coops[cid] = true

## the rig's own sounds (they're about MY hands, which only I know): palm crackle 1B while a ball forms/is held (quieter
## while it's still forming), the fizzle 3C, flight thrust 7 under me (follows the throttle; th < 0 = not flying)
func palm_sfx(hand: int, at: Vector3, prog: float) -> void:
	if not sfx_on(): return
	if prog <= 0.0: sfx.loop_end("palm:%d" % hand)
	else: sfx.loop_set("palm:%d" % hand, "crackle", at, -6.0 * (1.0 - clampf(prog, 0.0, 1.0)))

func fizzle_sfx(at: Vector3) -> void:
	if sfx_on(): sfx.play("fizzle", at)

func flight_sfx(at: Vector3, th: float) -> void:
	if not sfx_on(): return
	if th < 0.0: sfx.loop_end("flight"); return
	var o := clampf(th, 0.0, 1.0)
	sfx.loop_set("flight", "flight", at, linear_to_db(lerpf(0.35, 1.0, o)), 0.9 + 0.15 * o)

## my fire ended (power switch, menu): my own loops stop now (others' end with their flames)
func sfx_stop_mine() -> void:
	if sfx == null: return
	sfx.stop_all("palm:"); sfx.stop_all("flight"); sfx.loop_end("charge:me")

# ================================================================ FIREBENDING (DEPLOY 8A part 1, fb8a-1118) — fire_bend.gd
## §8 ELEMENT DAMAGE (DK-D8-32): a fireball now HURTS players — the server finds the hit itself (a ball through a body capsule,
## head → head − 1.5 m, r 0.3) and its burst's explosion reaches everyone in F.BLAST_R it can see. Impact + explosion hurt
## EVERYONE (kinetic); BURNING (a DoT) only non-firebenders. DK-D8-68: a non-firebender TOUCHING a burning prop (body capsule or
## a hand) burns too. All of it through damage.gd apply_server (kinds "fire" / "burn") — server-authoritative.
## §2 CATCH + RETURN / §3 PARRY: the caster's client runs EARTH's recogniser (bend_tick) and sends the snapshots a move was
## struck on; the server re-checks them with the SAME recogniser (as earth_casts does), the SAME-ELEMENT rule (DK-D8-39: only a
## firebender), range, cooldown — then catches / returns / snuffs the ball itself and tells everyone.
const Rec := preload("res://scripts/pose_recognizer.gd")
const BEND_HEAD_SLACK := 2.0           ## server: the sent head vs the newest head it has of that player (latency)
const BEND_HAND_REACH := 1.3           ## server: a sent palm this far from its head = not a body
const BEND_SNAP_KEEP_S := 1.6
var test_heads := {}                   ## tests: id -> head Vector3 (extra "players" the server's hit scan sees)
var test_head_xf := {}                 ## tests: id -> head Transform3D (a catcher's facing for the hover point)
var test_hands := {}                   ## tests: id -> [left, right] world positions (prop touch)
var test_powers := {}                  ## tests: id -> power
var burns := {}                        ## server: player id -> {until, by, src, next}
var bend_log: Array = []               ## tests: {ev, …} bend sent / refused / caught / returned / parried / burn / touch
var bend_rec                           ## client: MY recogniser (earth's, verbatim)
var _bend_srec                         ## server: the re-check recogniser
var _bend_snaps: Array = []            ## client: [[t, head, l, r, floor_y], …]
var _bend_last := {}                   ## server: "id:move" -> seconds of the last accepted
var bend_calib := Vector2.ZERO         ## client: (H, S) — zero = auto (as earth: tallest head in the first 2 s)
var _bend_auto_t := 0.0
var _bend_auto_h := 0.0
var _touch_acc := 0.0
var _hold_send_t := 0.0

func _now_s() -> float: return Time.get_ticks_msec() / 1000.0
func _blog(e: Dictionary) -> void:
	e.t = snappedf(_now_s(), 0.001); bend_log.append(e)
	if bend_log.size() > 200: bend_log.pop_front()

## a player's power on THIS server (offline: mine for me)
func power_id(id: int) -> String:
	if test_powers.has(id): return str(test_powers[id])
	if not Net.online() and id == Net.powers.my_key(): return Net.powers.mine()
	return Net.powers.power_of(id)

func _player_heads() -> Dictionary:
	var out := {}
	if Net.online():
		for id in Net.names:
			var h: Vector3 = Net._remote_head(id)
			if h.is_finite(): out[id] = h
	else:
		var p = Net.world.player if Net.world else null
		if p != null and p.has_method("get_pose"): out[Net.powers.my_key()] = (p.get_pose()["head"] as Transform3D).origin
	for id in test_heads: out[id] = test_heads[id]
	return out

## a player's head transform (facing) on THIS server — origin INF = unknown
func _head_xf(id: int) -> Transform3D:
	if test_head_xf.has(id): return test_head_xf[id]
	if Net.online() and id != Net.powers.my_key():
		var r = Net._remotes.get(id)
		if r != null and not (r._buf as Array).is_empty(): return r._buf.back()[1]
		return Transform3D(Basis(), Vector3.INF)
	var p = Net.world.player if Net.world else null
	if p != null and p.has_method("get_pose"): return p.get_pose()["head"]
	return Transform3D(Basis(), Vector3.INF)

func _hands_of(id: int) -> Array:
	if test_hands.has(id): return test_hands[id]
	if Net.online() and id != Net.powers.my_key():
		var r = Net._remotes.get(id)
		if r == null or (r._buf as Array).is_empty(): return []
		var s: Array = r._buf.back()
		return [(s[2] as Transform3D).origin, (s[3] as Transform3D).origin] if s.size() > 3 else []
	var p = Net.world.player if Net.world else null
	if p != null and p.has_method("get_pose"):
		var g: Dictionary = p.get_pose()
		if g.get("left") is Transform3D and g.get("right") is Transform3D: return [(g.left as Transform3D).origin, (g.right as Transform3D).origin]
	return []

## the first player a flying ball meets along this step (before the world hit, if any): {id, at} or {}
func _player_hit(b: Dictionary, step: Vector3, world_hit) -> Dictionary:
	var heads := _player_heads()
	if heads.is_empty(): return {}
	var r: float = ball_r_of_b(b)
	var from: Vector3 = b.pos
	var to: Vector3 = world_hit if world_hit != null else from + step
	var n := maxi(1, ceili(from.distance_to(to) / 0.05))
	for i in range(1, n + 1):
		var p := from.lerp(to, float(i) / float(n))
		for id in heads:
			if int(id) == int(b.get("held_by", -999999)): continue
			if FB.body_dist(p, heads[id]) <= FB.BODY_R + r: return {"id": int(id), "at": p}
	return {}

func ball_r_of_b(b: Dictionary) -> float:
	var r: float = float(F.BALL_R[F.tier_key(int(b.tier))]) * (FB.RETURN_R_K if b.get("ret", false) else 1.0)
	return r * pow(clampf(float(b.get("left", 1.0)), 0.05, 1.0), 1.0 / 3.0)

## (§8, Zeke 11-19) the burst's damage to players: the one it hit takes the ONE hit number (FB.HIT_HP 3 / 6 / 10); everyone else
## the blast can see takes the near-miss explosion (FB.explode_hp, falloff). Non-firebenders also BURN (DK-D8-32): a direct hit
## ADDS the tier's full duration (4 / 8 / 16 s), a near miss its share. A returned (bonus) ball × RETURN_DMG_K.
var player_hits: Array = []            ## tests: {victim, by, impact, explosion, burn, dmg, ok}
func _burst_players(b: Dictionary, at: Vector3, k: int, space: PhysicsDirectSpaceState3D) -> void:
	var heads := _player_heads()
	var direct := int(b.get("hit_player", -999999))
	var mult: float = (FB.RETURN_DMG_K if b.get("ret", false) else 1.0) * float(b.get("left", 1.0))
	for id in heads:
		var d: float = FB.body_dist(at, heads[id])
		var is_direct: bool = int(id) == direct
		var im: float = FB.hit_hp(k) if is_direct else 0.0
		var ex: float = 0.0 if is_direct else FB.explode_hp(k, maxf(d - FB.BODY_R, 0.0))
		if not is_direct and ex > 0.0 and space != null:
			var chest: Vector3 = (heads[id] as Vector3) - Vector3(0, 0.45, 0)
			if not Fire.blast_sees(space, at, chest, float(F.BLAST_THICK_M[k])): ex = 0.0
		if im + ex <= 0.0: continue
		var parts := FB.hit_parts(power_id(int(id)), FB.ELEMENT)
		var dmg := (im + ex) * mult
		var ok := _apply_dmg(int(b.id), int(id), dmg, "fire", at, "ball:%d" % int(b.get("bid", 0)))
		var add_s := 0.0
		if bool(parts.burn):
			add_s = FB.burn_add_s(k, 1.0 if is_direct else ex / FB.hit_hp(k))
			burn_start(int(id), int(b.id), "ball", add_s)
		player_hits.append({"victim": int(id), "by": int(b.id), "impact": snappedf(im * mult, 0.001), "explosion": snappedf(ex * mult, 0.001),
			"burn": bool(parts.burn), "burn_add": snappedf(add_s, 0.001), "dmg": snappedf(dmg, 0.001), "ok": ok, "direct": is_direct, "ret": bool(b.get("ret", false)), "tier": k})
		if player_hits.size() > 64: player_hits.pop_front()

func _apply_dmg(by: int, victim: int, dmg: float, kind: String, at: Vector3, src: String) -> bool:
	var d = Net.get("damage")
	if d == null or not d.has_method("apply_server"): return false
	if not Net.online():                                # offline: the local peer is 0 here, 1 in damage.gd (as earth_casts)
		if by == Net.powers.my_key(): by = d._my_id()
		if victim == Net.powers.my_key(): victim = d._my_id()
	return d.apply_server(by, "p%d" % victim, dmg, kind, at, src)

## (§8 / DK-D8-68, Zeke 11-19) BURNING on a player — never on a firebender (the element rule). ONE rate (FB.BURN_HP_S) however
## many hits; a hit ADDS add_s to what is left (unlimited). touch = a burning prop: refreshes to ≥ add_s, never adds (10 Hz check).
func burn_start(id: int, by: int, src: String, add_s: float, touch := false) -> void:
	if not FB.burn_hurts(power_id(id)) or add_s <= 0.0: return
	var now := _now_s()
	var bn: Dictionary = burns.get(id, {"next": now + FB.BURN_TICK_S, "t0": now})
	bn.until = maxf(float(bn.get("until", now)), now + add_s) if touch else FB.burn_until(float(bn.get("until", now)), now, add_s)
	bn.by = by; bn.src = src
	if not burns.has(id): _blog({"ev": "burn_on", "id": id, "src": src, "s": snappedf(add_s, 0.01)})
	burns[id] = bn

## burning seconds left on a player (0 = not burning) — tests + the HUD
func burn_left(id: int) -> float:
	return maxf(float(burns[id].until) - _now_s(), 0.0) if burns.has(id) else 0.0

## (Zeke 11-19) the ONLY way burning stops: GET WET. Server. src says how ("water" open water, "parcel", "splash", "jet", …)
func extinguish_player(id: int, src: String) -> bool:
	if not burns.has(id): return false
	burns.erase(id)
	stats.burn_out = int(stats.get("burn_out", 0)) + 1
	_blog({"ev": "burn_out", "id": id, "src": src})
	var ext = Net.powers.get("ext") if Net.powers else null
	var hd: Vector3 = _player_heads().get(id, Vector3.INF)
	if ext != null and ext.has_method("steam") and hd.is_finite(): ext.steam(hd - Vector3(0, 0.6, 0), 0.6, "")
	return true

## standing in open water (pool / river / fountain / tub — every node of group water_body, through Water.surface_at)
func _player_in_water(id: int, head: Vector3) -> bool:
	if test_wet.has(id): return bool(test_wet[id])
	if not head.is_finite(): return false
	for q in FB.wet_probes(head):
		var sy: float = Water.surface_at(q)
		if not is_nan(sy) and (q as Vector3).y < sy: return true
	return false
var _wet_acc := 0.0
var test_wet := {}                     ## tests: id -> true/false instead of the water-body query

## server: burn ticks (1 Hz: damage + the burning sound on every peer) + wet ⇒ out + burning-prop touch (10 Hz) + held balls
func _bend_server_tick(delta: float) -> void:
	var now := _now_s()
	var heads := {} if burns.is_empty() else _player_heads()
	_wet_acc += delta
	var wet_look := _wet_acc >= FB.WET_CHECK_S
	if wet_look: _wet_acc = 0.0
	for id in burns.keys():
		var bn: Dictionary = burns[id]
		if not FB.burn_hurts(power_id(int(id))): burns.erase(id); continue    # became a firebender: immune
		var hd: Vector3 = heads.get(id, Vector3.INF)
		if wet_look and _player_in_water(int(id), hd): extinguish_player(int(id), "water"); continue
		if now > float(bn.until) + 1e-3: burns.erase(id); _blog({"ev": "burn_end", "id": id}); continue
		if now + 1e-4 < float(bn.next): continue
		bn.next = float(bn.next) + FB.BURN_TICK_S
		var ok := _apply_dmg(int(bn.by), int(id), FB.BURN_HP_S * FB.BURN_TICK_S, "burn", hd if hd.is_finite() else Vector3.ZERO, "%s:%d" % [str(bn.src), int(id)])
		_blog({"ev": "burn", "id": id, "src": bn.src, "ok": ok})
		_burn_tick_all(int(id), hd)
	_touch_acc += delta
	if _touch_acc >= 0.1:
		_touch_acc = 0.0
		_touch_tick()

## the burning SOUND tick (every BURN_TICK_S) at the burning player, on every peer
var burn_sounds: Array = []            ## tests: {id, at, t} heard on THIS peer
func _burn_tick_all(id: int, at: Vector3) -> void:
	if Net.online() and Net.is_server:
		for other in Net.names.keys():
			if other != Net.powers.my_key(): _burn_tick_down.rpc_id(other, id, at)
	_burn_tick_play(id, at)

@rpc("authority", "unreliable")
func _burn_tick_down(id: int, at: Vector3) -> void:
	if not Net.is_server: _burn_tick_play(id, at)

func _burn_tick_play(id: int, at: Vector3) -> void:
	var asked := sfx != null and at.is_finite()
	if asked: sfx.play("burn_tick", at - Vector3(0, 0.6, 0))         # (beyond its 15 m from my ears FireSfx skips it, as every one-shot)
	burn_sounds.append({"id": id, "at": at, "t": snappedf(_now_s(), 0.001), "sfx": asked})
	if burn_sounds.size() > 64: burn_sounds.pop_front()

## DK-D8-68: a non-firebender whose body or hand touches a BURNING prop catches fire (burn_start)
func _touch_tick() -> void:
	if Fire._burning.is_empty(): return
	var heads := _player_heads()
	for id in heads:
		if not FB.burn_hurts(power_id(int(id))): continue
		var hd: Vector3 = heads[id]
		var pts: Array = _hands_of(int(id))
		for e in Fire._burning.values():
			if not is_instance_valid(e.p): continue
			Fire._refresh(e)
			var c: Vector3 = e.c
			var axis := Vector3(hd.x, clampf(c.y, hd.y - FB.BODY_TALL, hd.y), hd.z)
			var cp := Fire._closest(e, axis)
			var touch := FB.body_dist(cp, hd) <= FB.BODY_R + FB.TOUCH_R
			for h in pts:
				if touch: break
				touch = Fire._closest(e, h).distance_to(h) <= FB.TOUCH_R
			if touch:
				if not burns.has(id): _blog({"ev": "touch", "id": id, "prop": str(e.p.get("prop_id"))})
				burn_start(int(id), int(id), "prop", FB.TOUCH_BURN_S, true)
				break

# ---------------------------------------------------------------- §0 the client: earth's recogniser while FIRE is my power
## every physics tick while fire is my power (power_web_vr.physics_movement): head + palms + the floor under me
func bend_tick(head: Transform3D, left: Transform3D, right: Transform3D, floor_y: float) -> Array:
	if bend_rec == null:
		bend_rec = Rec.new()
		bend_rec.hold_refresh = {"ball": true}                       # (firegest-1121) waiting IN Base for the ball keeps the catch armed
		if bend_calib != Vector2.ZERO: bend_rec.calibrate(bend_calib.x, bend_calib.y)
	var now := _now_s()
	if bend_calib == Vector2.ZERO and _bend_auto_t < 2.0:
		_bend_auto_t += get_physics_process_delta_time()
		_bend_auto_h = maxf(_bend_auto_h, head.origin.y - floor_y)
		if _bend_auto_h > 0.8: bend_rec.calibrate(_bend_auto_h, _bend_auto_h * 0.875)
	_bend_snaps.append([now, head, left, right, floor_y])
	while not _bend_snaps.is_empty() and now - float(_bend_snaps[0][0]) > BEND_SNAP_KEEP_S: _bend_snaps.pop_front()
	var fired: Array = bend_rec.tick(now, head, left, right, floor_y)
	var out := []
	var mos: Dictionary = WBend.MOVE_OF_SET if Net.powers.mine() == "water" else FB.MOVE_OF_SET   # (8B) water: back/wash/wparry/holds
	for f in fired:
		var mv := str(mos.get(str(f.move), ""))
		if mv == "": continue
		if mos == WBend.MOVE_OF_SET:
			if Net.powers.water and not Net.powers.water.bend_worth(mv, head.origin): continue   # (8B) no stray sends
		elif not bend_worth(mv, head.origin): continue                  # (int8b gap a) FIRE too: a stray send spends a "cast" token a throw needs
		bend(mv, _bend_steps(str(f.move), now)); out.append(mv)
	return out

## (int8b-1120 gap a, the SEND-GATE — water's G1/G2 class) the recogniser runs every frame and a THROW can look like earth's
## straight: every bend send spends a "cast" rate token (net.gd RATES cast 4/s, burst 8) that the fireball throw (_throw_up) and the
## co-op release share, so stray catch/return/parry sends could silently rate-drop a real throw. Send CATCH / PARRY only with an
## incoming (not mine, flying) fireball within reach + BEND_SEND_SLACK_M; RETURN only while I hold a caught one.
const BEND_SEND_SLACK_M := 1.0                                        ## [tune] latency slack, = water_bend.SEND_SLACK_M
func bend_worth(move: String, head: Vector3) -> bool:
	var me: int = Net.powers.my_key() if Net.powers else -1
	if move == "return":
		for bid in balls: if int(balls[bid].get("held_by", -1)) == me and balls[bid].has("held"): return true
		return false
	for bid in balls:
		var b: Dictionary = balls[bid]
		if b.has("held") or int(b.get("id", -1)) == me: continue
		var takes := move == "catch" or move == "fhold_l" or move == "fhold_r"
		var reach: float = FB.CATCH_R if takes else FB.parry_r(int(b.get("tier", 1)), bool(b.get("ret", false)))
		if takes and not F.tier_key(int(b.get("tier", 1))) in FB.CATCH_TIERS: continue
		if (b.pos as Vector3).distance_to(head) <= reach + BEND_SEND_SLACK_M: return true
		# (firegest-1121) the ARMED catch: a ball that reaches CATCH_R within the arm window (+ latency slack) is worth a send
		if takes and FB.catch_eta(b.pos, b.get("vel", Vector3.ZERO), head) <= FB.CATCH_ARM_S + BEND_SEND_SLACK_S: return true
	return false
const BEND_SEND_SLACK_S := 0.15                                       ## [tune] the armed catch's send slack (the server re-checks its own ETA)

## the snapshots a set was struck on (earth_casts._steps_for, the same rule): [[dt, head, l, r, floor_y], …] base first
func _bend_steps(set_id: String, now: float) -> Array:
	var seq: Array = bend_rec.def.sets[set_id].seq
	var last: Array = _bend_snaps.back()
	var out := [[0.0, last[1], last[2], last[3], last[4]]]
	if seq.size() < 2: return out
	var win: float = bend_rec.window_of(set_id) if bend_rec.window_of(set_id) > 0.0 else 1.0
	var base := str(seq[0].pose); var m: String = bend_rec.step_mode(set_id, seq[0])
	for i in range(_bend_snaps.size() - 2, -1, -1):
		var s: Array = _bend_snaps[i]
		if now - float(s[0]) > win: break
		var rd: Dictionary = bend_rec.read(s[1], s[2], s[3], s[4])
		if (m != "mirrored" and bend_rec.matches(rd, base, false)) or (m != "normal" and bend_rec.matches(rd, base, true)):
			out.push_front([float(s[0]) - now, s[1], s[2], s[3], s[4]]); return out
	return out

## send a struck fire move (also the tests' entry point)
func bend(move: String, steps: Array) -> void:
	var hs := Vector2(bend_rec.H, bend_rec.S) if bend_rec else (bend_calib if bend_calib != Vector2.ZERO else Vector2(1.62, 1.42))
	_blog({"ev": "sent", "move": move})
	if _auth(): bend_server(Net.powers.my_key(), move, steps, hs.x, hs.y)
	else: _bend_up.rpc_id(1, move, steps, hs.x, hs.y)

@rpc("any_peer", "reliable")
func _bend_up(move: String, steps: Array, h: float, s: float) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast") or move.length() > 12 or steps.size() > 4: return
	bend_server(id, move, steps, h, s)

func _bend_refuse(id: int, move: String, why: String) -> String:
	_blog({"ev": "refused", "id": id, "move": move, "why": why})
	print("[fire] bend %s from %d refused: %s" % [move, id, why])
	return why

## server (offline: me): the re-check, then the move. "" = done, else why it was refused
func bend_server(id: int, move: String, steps: Array, h: float, s: float) -> String:
	var water := WBend.SET_OF_MOVE.has(move)                          # (8B) a WATER move (spec §9): same recogniser, water_casts acts
	if not FB.SET_OF_MOVE.has(move) and not water: return _bend_refuse(id, move, "not a fire move")
	if Net.powers and Net.powers.cast_lock(id) != "": return _bend_refuse(id, move, Net.powers.cast_lock(id))
	if water and not FB.can_counter(power_id(id), WBend.ELEMENT): return _bend_refuse(id, move, "doesn't have water")   # DK-D8-39
	if not water and not FB.can_counter(power_id(id), FB.ELEMENT): return _bend_refuse(id, move, "doesn't have fire")   # DK-D8-39
	if not (is_finite(h) and is_finite(s)) or h < 1.0 or h > 2.3 or s < 0.8 or s > 2.6: return _bend_refuse(id, move, "bad calibration")
	var set_id: String = WBend.SET_OF_MOVE[move] if water else FB.SET_OF_MOVE[move]
	if _bend_srec == null: _bend_srec = Rec.new(); _bend_srec.dwell_on = false
	var set_def: Dictionary = _bend_srec.def.sets.get(set_id, {})
	var seq: Array = set_def.get("seq", [])
	if steps.size() != seq.size(): return _bend_refuse(id, move, "wrong step count")
	var win: float = _bend_srec.window_of(set_id)
	var prev_dt := -INF
	for st in steps:
		if not (st is Array) or (st as Array).size() != 5: return _bend_refuse(id, move, "bad numbers")
		if typeof(st[0]) != TYPE_FLOAT or typeof(st[1]) != TYPE_TRANSFORM3D or typeof(st[2]) != TYPE_TRANSFORM3D \
				or typeof(st[3]) != TYPE_TRANSFORM3D or typeof(st[4]) != TYPE_FLOAT: return _bend_refuse(id, move, "bad numbers")
		var dt: float = st[0]
		if not is_finite(dt) or dt > 0.0 or dt < -(win + 0.05) or dt <= prev_dt: return _bend_refuse(id, move, "bad timing")
		prev_dt = dt
		for k in [1, 2, 3]:
			var x: Transform3D = st[k]
			if not (x.origin.is_finite() and x.basis.x.is_finite() and x.basis.y.is_finite() and x.basis.z.is_finite()): return _bend_refuse(id, move, "bad numbers")
		if not is_finite(float(st[4])): return _bend_refuse(id, move, "bad numbers")
		var hd: Vector3 = (st[1] as Transform3D).origin
		if hd.distance_to((st[2] as Transform3D).origin) > BEND_HAND_REACH or hd.distance_to((st[3] as Transform3D).origin) > BEND_HAND_REACH:
			return _bend_refuse(id, move, "hands out of reach")
	var last: Array = steps.back()
	var head: Transform3D = last[1]
	if Net.online() and not test_heads.has(id):
		var srv_head: Vector3 = Net._remote_head(id)
		if not srv_head.is_finite(): return _bend_refuse(id, move, "no pose yet")
		if srv_head.distance_to(head.origin) > BEND_HEAD_SLACK: return _bend_refuse(id, move, "not where you are")
	var now := _now_s()
	var key := "%d:%s" % [id, move]
	if now - float(_bend_last.get(key, -1e9)) < float(set_def.get("cooldown_s", 0.0)) * 0.8: return _bend_refuse(id, move, "cooldown")
	_bend_srec.reset(); _bend_srec.calibrate(h, s)                     # THE SAME RECOGNISER: a fresh state, their calibration
	var fired: Array = []
	for st in steps: fired = _bend_srec.tick(100.0 + float(st[0]), st[1], st[2], st[3], float(st[4]))
	if fired.is_empty() or str(fired[0].move) != set_id:
		return _bend_refuse(id, move, "pose re-check failed (%s)" % ("nothing fired" if fired.is_empty() else "fired " + str(fired[0].move)))
	var why := ""
	var wc = Net.powers.get("water") if water else null
	if water: why = wc.bend_water(id, move, steps, head, now) if wc != null and wc.has_method("bend_water") else "no water module"
	else:
		match move:
			"catch": why = _catch(id, steps)
			"fhold_l", "fhold_r": why = _catch(id, steps, "hold")       # (powers8d) CONTROL: the same catch, into the top hand
			"return": why = _return(id, steps, now)
			"parry": why = _parry(id, head.origin)
	if why != "": return _bend_refuse(id, move, why)
	_bend_last[key] = now
	return ""

## §2 CATCH (and CONTROL — fhold_l / fhold_r, powers8d-1121): an incoming fireball (not mine, a catchable tier, flying) within
## CATCH_R of my head when the move completes — LAG-COMPENSATED (BC.pick checks the stretch the ball flew over my latency) — or
## ARMED: one that reaches CATCH_R within CATCH_ARM_S is caught the tick it crosses it. ONE system with water (bend_catch.gd).
func _catch(id: int, steps: Array, mode := "catch") -> String:
	for bid in balls: if int(balls[bid].get("held_by", -1)) == id: return "already holding one"
	var last: Array = steps.back()
	var head: Transform3D = last[1]
	var can := func(b: Dictionary) -> bool: return F.tier_key(int(b.tier)) in FB.CATCH_TIERS
	var pk: Array = BC.pick(balls, id, head.origin, FB.CATCH_R, "id", BC.rewind_s(id), can)
	var side := FB.drawing_hand(head, (last[2] as Transform3D).origin, (last[3] as Transform3D).origin)
	if mode == "hold": side = WBend.top_hand((last[2] as Transform3D).origin, (last[3] as Transform3D).origin)
	var base_t: float = _now_s() + float((steps[0] as Array)[0])       # when BASE was (last) held (the bonus clock starts there)
	if int(pk[0]) < 0:
		var ar: Array = BC.pick_armed(balls, id, head.origin, FB.CATCH_R, FB.CATCH_ARM_S + BC.rewind_s(id), "id", can)
		if int(ar[0]) < 0: return "no fireball in range"
		_catch_armed[id] = {"until": _now_s() + FB.CATCH_ARM_S + BC.rewind_s(id), "side": side, "base_t": base_t, "head": head, "mode": mode}
		_blog({"ev": "armed", "id": id, "eta": snappedf(float(ar[1]), 0.01), "mode": mode})
		return ""
	_take_caught(id, int(pk[0]), side, base_t, float(pk[1]), mode)
	return ""

## (firegest-1121) a ball `id` may catch: flying, not their own, a catchable tier
func _catchable(b: Dictionary, id: int) -> bool:
	return not b.has("held") and int(b.id) != id and F.tier_key(int(b.tier)) in FB.CATCH_TIERS

func _take_caught(id: int, bid: int, side: int, base_t: float, d: float, mode := "catch") -> void:
	_catch_armed.erase(id)
	var b: Dictionary = balls[bid]
	b.held = true; b.held_by = id; b.side = side; b.base_t = base_t; b.hold_t = 0.0; b.vel = Vector3.ZERO; b.mode = mode
	b.hand_prev = Vector3.INF; b.hand_t = 0.0
	b.from = int(b.id)
	_blog({"ev": "caught", "id": id, "bid": bid, "side": side, "d": snappedf(d, 0.01), "mode": mode})
	_bend_fx("hold" if mode == "hold" else "catch", b.pos, id)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): _ball_hold_down.rpc_id(other, bid, id, b.pos)

## (firegest-1121) server, every tick for each flying ball: an ARMED catcher it is now within CATCH_R of takes it (before the hit
## sweep — CATCH_R 1.75 m ≫ a 12 m/s ball's 0.13 m step, so it never tunnels past). The catcher's LIVE head when known.
var _catch_armed := {}                 ## server: id -> {until, side, base_t, head: Transform3D}
func _armed_take(bid: int, b: Dictionary) -> bool:
	var now := _now_s()
	for id in _catch_armed.keys():
		var a: Dictionary = _catch_armed[id]
		if now > float(a.until): _catch_armed.erase(id); continue
		if not _catchable(b, int(id)): continue
		var hx := _head_xf(int(id))
		var hd: Vector3 = hx.origin if hx.origin.is_finite() else (a.head as Transform3D).origin
		var d: float = (b.pos as Vector3).distance_to(hd)
		if d <= FB.CATCH_R:
			_take_caught(int(id), bid, int(a.side), float(a.base_t), d, str(a.get("mode", "catch"))); return true
	return false

## a caught ball: follows its catcher's hover point (the server streams it at 20 Hz). (powers8d-1121, Zeke 20:29) a ball in
## someone's possession NEVER despawns by time or range (BC.HOLD_LIMIT false) — only if its holder is gone. A CONTROLLED ball
## (fhold) rides the top hand and leaves it on a hard swing (water's hold rule, the same system).
func _held_tick(bid: int, b: Dictionary, delta: float, auth: bool) -> void:
	if not auth:
		if is_instance_valid(b.get("mi")): (b.mi as Node3D).global_position = b.pos
		return
	b.hold_t = float(b.get("hold_t", 0.0)) + delta
	var hx := _head_xf(int(b.held_by))
	if not hx.origin.is_finite() or (BC.HOLD_LIMIT and float(b.hold_t) > FB.HOLD_MAX_S) or power_id(int(b.held_by)) != FB.ELEMENT:
		_blog({"ev": "hold_out", "bid": bid}); _end_ball(bid, "snuff"); return
	if str(b.get("mode", "catch")) == "hold":
		var hs: Array = _hands_of(int(b.held_by))
		if hs.size() < 2: return
		var hp: Vector3 = hs[int(b.side)]
		var now := _now_s()
		var hv := Vector3.ZERO
		if (b.get("hand_prev", Vector3.INF) as Vector3).is_finite() and now - float(b.hand_t) > 1e-4:
			hv = (hp - (b.hand_prev as Vector3)) / maxf(now - float(b.hand_t), delta)
		b.hand_prev = hp; b.hand_t = now
		b.pos = hp + Vector3.UP * WBend.HOLD_PALM_M
		var tv: Vector3 = WBend.hold_throw(hv)
		if tv != Vector3.ZERO and float(b.hold_t) > 0.15:
			_release_ball(bid, b, int(b.held_by), b.pos, tv, "thrown"); return
	else:
		b.pos = FB.hover_point(hx, int(b.side))
	if is_instance_valid(b.get("mi")): (b.mi as Node3D).global_position = b.pos
	if Net.online() and Net.is_server and _now_s() - _hold_send_t >= 0.05:
		_hold_send_t = _now_s()
		for other in Net.names.keys(): _ball_at_down.rpc_id(other, bid, b.pos)

## §2 RETURN (earth's Straight): my caught / controlled ball flies ALONG THE PUNCH (powers8d-1121, Zeke 20:33 decision — not
## off the shoulder, not homing) from in front of the punching fist, and the boost (Zeke 20:26: deeper red, RETURN_R_K bigger,
## RETURN_DMG_K damage) ONLY if base → return is inside BC.BOOST_WINDOW_S (3 s, Zeke 11-21 22:5x); later = normal power.
func _return(id: int, steps: Array, now: float) -> String:
	var bid := -1
	for k in balls: if int(balls[k].get("held_by", -1)) == id: bid = k
	if bid < 0: return "nothing caught"
	var b: Dictionary = balls[bid]
	var pu := BC.punch(steps)
	var at: Vector3 = pu.from if (pu.from as Vector3).is_finite() else b.pos
	var fast := BC.boosted(float(b.base_t), now)
	_blog({"ev": "returned", "id": id, "bid": bid, "bonus": fast, "fast": fast, "took": snappedf(now - float(b.base_t), 0.01),
		"from": int(b.get("from", -1)), "hand": int(pu.hand)})
	_release_ball(bid, b, id, at, (pu.dir as Vector3) * FB.RETURN_SPEED, "return", now)
	return ""

## a held ball flies again — now it is the releaser's (its arm zone, lifetime + range restart: t, travel = 0) and BOOSTED only
## inside BC.BOOST_WINDOW_S of the catch/hold start (Zeke 11-21 22:5x: 3 s; later = a normal ball, even one that was boosted before)
func _release_ball(bid: int, b: Dictionary, id: int, at: Vector3, vel: Vector3, why: String, now := -1.0) -> void:
	if now < 0.0: now = _now_s()
	var boost := BC.boosted(float(b.get("base_t", -1e9)), now)
	b.erase("held"); b.held_by = -1; b.erase("mode")
	b.id = id; b.pos = at; b.vel = vel; b.travel = 0.0; b.t = 0.0; b.ret = boost
	_ret_look(b)
	if why != "return": _blog({"ev": "thrown", "id": id, "bid": bid, "speed": snappedf(vel.length(), 0.01), "bonus": boost})
	_bend_fx("return", at, id)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): _ball_redir_down.rpc_id(other, bid, id, at, vel, boost)

func _ret_look(b: Dictionary) -> void:
	if not is_instance_valid(b.get("mi")): return
	ball_size(b.mi, ball_r_of_b(b))                                  # (a late, un-boosted release of a once-boosted ball shrinks back)
	if not b.get("ret", false): return
	FX.tint_ball(b.mi, FB.RETURN_COLOR)

## §3 PARRY: the nearest incoming fireball inside its tier's range (normal 2 · MEGA 1.5 · SUPER MEGA 1.5 m) of my head when the
## parry completes (lag-compensated, BC.pick) STOPS and sputters out to SMOKE (not caught). Not mine, not one somebody holds.
func _parry(id: int, head: Vector3) -> String:
	var best := -1; var bd := INF
	var rw := BC.rewind_s(id)
	for bid in balls:
		var b: Dictionary = balls[bid]
		if b.has("held") or int(b.id) == id: continue
		var d: float = BC.seg_dist(head, b.pos, b.vel, rw)
		if d <= FB.parry_r(int(b.tier), bool(b.get("ret", false))) and d < bd: best = bid; bd = d
	if best < 0: return "no fireball in range"
	_blog({"ev": "parried", "id": id, "bid": best, "tier": int(balls[best].tier), "d": snappedf(bd, 0.01)})
	_bend_fx("parry", balls[best].pos, id)
	_end_ball(best, "snuff")
	return ""

## (powers8d-1121, Zeke 20:25 "I don't know if I'm actually parrying") every successful catch / control / parry / return: the
## flash + sound everywhere, the buzz in the mover's hands (BC.feedback) — the server tells every peer
func _bend_fx(ev: String, at: Vector3, id: int) -> void:
	at = BC.fx_at(at, _hands_of(id))                   # (projsync DK-9) at the mover's hand, not the server's ball spot
	_bend_fx_play(ev, at, id)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _bend_fx_down.rpc_id(other, ev, at, id)

## ⚠ PROTOCOL (powers8d-1121): new RPC — server + every client + Iris's VR body deploy together
@rpc("authority", "reliable")
func _bend_fx_down(ev: String, at: Vector3, id: int) -> void:
	if Net.is_server or not at.is_finite() or ev.length() > 12: return
	_bend_fx_play(ev, at, id)

func _bend_fx_play(ev: String, at: Vector3, id: int) -> void:
	if Net.powers != null and id == Net.powers.my_key(): at = BC.fx_at(at, _hands_of(id))   # (projsync) MY move: my own fresh hand
	BC.feedback(self, ev, FB.ELEMENT, at, id)
	if sfx_on():
		if ev == "parry": sfx.play("fizzle", at, 4.0, 0.8)
		elif ev == "return": sfx.play("throw", at, 3.0, 0.9)
		else: sfx.play(sfx.hit_pick(), at, -4.0, 1.25)

@rpc("authority", "reliable")
func _ball_hold_down(bid: int, id: int, at: Vector3) -> void:
	var b: Dictionary = balls.get(bid, {})
	if b.is_empty() or not at.is_finite(): return
	b.held = true; b.held_by = id; b.pos = at; b.vel = Vector3.ZERO
	_blog({"ev": "hold_seen", "bid": bid, "id": id})

@rpc("authority", "unreliable_ordered")
func _ball_at_down(bid: int, at: Vector3) -> void:
	var b: Dictionary = balls.get(bid, {})
	if not b.is_empty() and at.is_finite(): b.pos = at

@rpc("authority", "reliable")
func _ball_redir_down(bid: int, id: int, at: Vector3, vel: Vector3, ret: bool) -> void:
	var b: Dictionary = balls.get(bid, {})
	if b.is_empty() or not at.is_finite() or not vel.is_finite(): return
	b.erase("held"); b.held_by = -1; b.erase("mode"); b.id = id; b.pos = at; b.vel = vel; b.travel = 0.0; b.t = 0.0; b.ret = ret
	_lead(b)                                                          # (powers8d) a return is drawn where the server's is NOW too
	_ret_look(b)
	_blog({"ev": "redir_seen", "bid": bid, "ret": ret})

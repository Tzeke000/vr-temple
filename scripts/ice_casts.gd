extends Node
## ICE CASTS — the world side of the ICE projectiles (6C ice W5, list: none): the ICICLE (one ICE hand, 1.5 s), the ICE BALL
## (my two ICE hands together, 3 s) and the CO-OP MEGA ICE BALL (4 ICE hands of 2 players, 5.5 s). /root/Net/Powers/IceCasts.
## THE plan research/water_ice_plan_2026-11-14.md §W5; Zeke's 11-14 answers override it (numbers: water_power.gd ICE block).
##
## AUTHORITY (fire's pattern, fire_casts.gd): the SERVER (offline: me) owns every ice projectile — the checked launch, the
## flight, the ONE hit, the slow/freeze (status_fx), the knock, the impulse and the fireball weakening. A client only ASKS
## (_ice_up: hand, at, velocity, tier) and the server re-checks it (Powers.cast_refusal: has water, reach from the head pose,
## a legal tier, the charge rate · not FROZEN · water_power.ice_launch_ok relative to the thrower's own velocity), then tells
## EVERYONE (_ice_down) — clients fly a look along the same straight line and drop it at _ice_end (where + how).
## Ids are server-made and a projectile ends once (ices.erase first), so a resend can't hit twice.
## HITS (server; plan §W5 + Zeke Q1/Q11):
##   a PLAYER (not the thrower; head→feet segment):  icicle → slow 25 % 3 s · ice ball → slow 50 % + a knock (no blast radius
##     [spec]: only the one it hits) · co-op mega → FROZEN 2 s then thaw 50 % → 0 over 4 s + a knock. Strongest slow only
##     (status_fx). Hit event `ice_hit` behind DMG_WIRE := false (no damage numbers [spec]).
##   a loose PROP: real momentum (m × v) at the hit point; an icicle LODGES (its look stays ICICLE_LODGE_S) + slows the prop;
##     the mega freezes it (status_fx.freeze_prop: still physical + knockable, Q8).
##   a FIREBALL in flight (fire_casts.balls): the ice shatters into it and adds ICE_WATER_U[tier] shot-units of water to the
##     fireball's 2 s EXTINGUISH WINDOW (fire_casts.water_on_ball) — Q11 "icicles weaken mega fireballs like water". A
##     fireball whose window reaches its threshold (1 / 3 / 6 u) goes out as STEAM; a weakened one shrinks.
##   the world: it shatters.
## CO-OP: a client OFFERS its READY ice-ball palms at 10 Hz (_ice_palm_up) and reports a member's trigger release
## (_ice_rel_up); the server's ice_coop.gd (the element-neutral coordinator + ice's release agreement: BOTH casters throw within
## 0.25 s, aimed within 35°, else the ball is HELD) launches the ONE mega itself. Everyone gets the casts at 10 Hz (_ice_coop_down).
const BC := preload("res://scripts/bend_catch.gd")      ## (powers8d-1121) the shared latency lead (BC.lead_s)
const W := preload("res://scripts/water_power.gd")
const CE := preload("res://scripts/cross_element.gd")   ## (fb8b-cross-1120) DK-D8-44 the fire > ice ladder
const Coop := preload("res://scripts/ice_coop.gd")
const SEND_S := 0.1                    ## 10 Hz palm offers / co-op snapshots
const SPEED_SLACK := 1.15              ## server: a launch may be the cap × this
const IceFx := preload("res://scripts/water_fx.gd")   ## (7A) real icicle / faceted ice looks
const PGuard := preload("res://scripts/projectile_guard.gd")   ## (7A) every projectile stops on every built wall
const ICE_MASK := 1 | (1 << 2) | (1 << 16) | (1 << 24)   ## WORLD | PROPS | HELD | SKY_CAR (fire's BALL_MASK)
const PLAYER_HIT_R := 0.35             ## server: within this (+ its radius) of a player's head→feet segment = a hit
const DMG_WIRE := false                ## ice hits → the damage system: OFF (spec: no damage numbers yet). ice_hit() logs only.
const ICE_COLOR := Color(0.75, 0.92, 1.0, 0.8)

var ices := {}                         ## iid -> {id, hand, pos, vel, tier, travel, t, mi}
var log: Array = []                    ## tests: {ev, ...}
var hit_log: Array = []                ## tests: ice_hit events
var stats := {"spawned": 0, "refused": 0, "hit_player": 0, "hit_prop": 0, "hit_fire": 0, "shatter": 0, "melt": 0, "drawn": 0,
	"ended": 0, "steam": 0, "coop_formed": 0, "coop_launch": 0, "coop_rest": 0, "coop_fizzle": 0, "knocked": 0, "lodged": 0}
var coop = Coop.new()                  ## server: the shared-cast coordinator (ice)
var coops := {}                        ## everyone: cid -> {members, at, r, tier, ready, t}
var coop_over := {}                    ## everyone: cid -> {ev, restore, t}
var knocked := 0                       ## tests: knocks applied to MY body
var _seq := 0
var _palm_on := [false, false]
var _palm_held := [true, true]
var _palm_t := [0.0, 0.0]
var _coop_send_t := 0.0
var _coop_sent_any := false
var _my_body_v := Vector3.ZERO
var _my_head := Vector3.INF
var _headless := DisplayServer.get_name() == "headless"
var _lodged: Array = []                ## [node, free-at] lodged icicles / shatter looks
var _coop_looks := {}
var _ref_said := {}

func _clog(e: Dictionary) -> void:
	log.append(e)
	if log.size() > 128: log.pop_front()

func _auth() -> bool: return not Net.online() or Net.is_server
func _now() -> float: return Time.get_ticks_msec() / 1000.0
func _world() -> Node: return Net.world if Net.world and Net.world.is_inside_tree() else self
func _fire():
	return Net.powers.fire if Net.powers else null
func _status():
	return Net.powers.status if Net.powers else null

# ---------------------------------------------------------------- the local caster (rig)
## a READY ice projectile let go WITH a throwing motion (water_power.ice_velocity said so). body_v = my body's velocity.
func throw_ice(hand: int, at: Vector3, vel: Vector3, tier := 1, body_v := Vector3.ZERO) -> void:
	_my_body_v = body_v if body_v.is_finite() else Vector3.ZERO
	if _auth(): _server_ice(Net.powers.my_key(), hand, at, vel, tier)
	else: _ice_up.rpc_id(1, hand, at, vel, tier)
	_clog({"ev": "sent", "hand": hand, "tier": tier, "speed": snappedf(vel.length(), 0.01)})

func set_my_head(h: Vector3) -> void: _my_head = h

## my READY ice-ball palm for a CO-OP mega (online only): offered at 10 Hz while it's there, ready=false once when it goes.
## charge = seconds of 2-hand charge my own ice ball already has (CARRY); held = my trigger is down.
func offer_palm(hand: int, at: Vector3, ready: bool, charge := 0.0, held := true) -> void:
	if not Net.online(): return
	var now := _now()
	if ready == bool(_palm_on[hand]) and (not ready or (held == bool(_palm_held[hand]) and now - float(_palm_t[hand]) < SEND_S)): return
	_palm_on[hand] = ready; _palm_held[hand] = held; _palm_t[hand] = now
	if Net.is_server: _server_palm(Net.powers.my_key(), hand, at, ready, charge, held)
	else: _ice_palm_up.rpc_id(1, hand, at, ready, charge, held)

## my hand that's in a shared ice cast let go of its trigger (vel = its world hand velocity)
func coop_release(hand: int, vel: Vector3) -> void:
	_palm_on[hand] = false; _palm_held[hand] = false
	_clog({"ev": "coop_release_sent", "hand": hand})
	if not Net.online(): return
	if Net.is_server: _server_coop_release(Net.powers.my_key(), hand, vel)
	else: _ice_rel_up.rpc_id(1, hand, vel)

## the shared cast my hand is in (the server's latest word), 0 = none
func my_coop(hand: int) -> int:
	if not Net.online(): return 0
	var k := Coop.key(Net.powers.my_key(), hand)
	for cid in coops: if k in coops[cid].members: return int(cid)
	return 0

## how the shared cast my hand was in ended: 1 = restored to me, -1 = spent, 0 = no word yet
func coop_outcome(cid: int, hand: int) -> int:
	if not coop_over.has(cid): return 0
	return 1 if Coop.key(Net.powers.my_key(), hand) in (coop_over[cid].restore as Array) else -1

func end_mine() -> void:
	for h in 2: if _palm_on[h]: offer_palm(h, Vector3.ZERO, false)

# ---------------------------------------------------------------- server: launches
@rpc("any_peer", "reliable")
func _ice_up(hand: int, at: Vector3, vel: Vector3, tier: int) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_ice(id, hand, at, vel, tier)

func ice_refusal(id: int, hand: int, at: Vector3, vel: Vector3, tier: int) -> String:
	if Net.powers and Net.powers.cast_lock(id) != "": return Net.powers.cast_lock(id)   # (d7a-calibcast-1115) no casting while calibrating
	if not vel.is_finite() or not at.is_finite(): return "bad numbers"
	if tier != 1 and tier != 2: return "no tier %d by hand (the co-op mega is the server's)" % tier
	var st = _status()
	if st and st.frozen_of(id): return "frozen"
	var pv := player_vel(id)
	if not W.ice_launch_ok(vel, pv, tier, SPEED_SLACK): return "too fast a throw (%.1f m/s, player %.1f m/s)" % [vel.length(), pv.length()]
	if vel.length() < 0.5: return "no throw"
	if not Net.online(): return "" if Net.powers.mine() == "water" else "doesn't have water"
	return Net.powers.cast_refusal(id, hand, "water", at, vel.normalized(), tier)

## the thrower's velocity as THIS server sees it (fire's estimate: the streamed head over ~0.2 s; offline: my body)
func player_vel(id: int) -> Vector3:
	var fc = _fire()
	if fc and fc.has_method("player_vel") and not (id == Net.powers.my_key()): return fc.player_vel(id)
	return _my_body_v

func _server_ice(id: int, hand: int, at: Vector3, vel: Vector3, tier: int) -> void:
	var why := ice_refusal(id, hand, at, vel, tier)
	if why != "":
		stats.refused += 1; _clog({"ev": "refused", "id": id, "hand": hand, "tier": tier, "why": why})
		if _ref_say(id, why): print("[ice] throw from %d refused: %s" % [id, why])
		return
	if Net.online(): Net.powers._cast_last["%d:%d" % [id, hand]] = Time.get_ticks_msec()
	_server_spawn(id, hand, at, vel, tier)

func _ref_say(id: int, why: String) -> bool:
	var k := "%d:%s" % [id, why]; var now := Time.get_ticks_msec()
	if now - int(_ref_said.get(k, -100000)) < 5000: return false
	_ref_said[k] = now
	if _ref_said.size() > 256: _ref_said.clear()
	return true

## a projectile the server has accepted (a checked throw, or the co-op mega the coordinator launched)
func _server_spawn(id: int, hand: int, at: Vector3, vel: Vector3, tier: int) -> int:
	if ices.size() >= W.ICE_MAX: _end_ice(ices.keys()[0], ices[ices.keys()[0]].pos, "melt")   # the oldest goes (cap)
	_seq += 1
	var iid := _seq
	_spawn(iid, id, hand, at, vel, tier)
	_clog({"ev": "accepted", "id": id, "hand": hand, "tier": tier, "iid": iid, "at": at, "speed": snappedf(vel.length(), 0.01)})
	if Net.online():
		for other in Net.names.keys(): _ice_down.rpc_id(other, iid, id, hand, at, vel, tier)
	return iid

@rpc("authority", "reliable")
func _ice_down(iid: int, id: int, hand: int, at: Vector3, vel: Vector3, tier: int) -> void:
	if Net.is_server or ices.has(iid): return
	stats.drawn += 1; _clog({"ev": "drawn", "id": id, "iid": iid, "tier": tier})
	_spawn(iid, id, hand, at, vel, tier)
	_lead(ices[iid])

## (powers8d-1121, DK-8D-0 class fix — every element's ball) drawn where the SERVER's ice ball is now: + one transit (BC.lead_s)
func _lead(b: Dictionary) -> void:
	var lead := BC.lead_s()
	if lead <= 0.0 or b.is_empty(): return
	var v: Vector3 = b.vel
	var step := v * lead + Vector3.DOWN * 4.9 * W.ICE_GRAVITY * lead * lead
	b.pos = (b.pos as Vector3) + step; b.vel = v + Vector3.DOWN * 9.8 * W.ICE_GRAVITY * lead
	b.travel = float(b.travel) + step.length(); b.t = float(b.t) + lead
	if is_instance_valid(b.get("mi")): (b.mi as Node3D).global_position = b.pos

func _spawn(iid: int, id: int, hand: int, at: Vector3, vel: Vector3, tier: int) -> void:
	stats.spawned += 1
	ices[iid] = {"id": id, "hand": hand, "pos": at, "vel": vel, "tier": W.ice_key(tier), "travel": 0.0, "t": 0.0,
		"mi": _ice_look(at, vel, W.ice_key(tier))}
	sfx("throw", at)

# ---------------------------------------------------------------- flight + hits
func _physics_process(delta: float) -> void:
	var auth := _auth()
	var space: PhysicsDirectSpaceState3D = get_viewport().world_3d.direct_space_state if get_viewport() and get_viewport().world_3d else null
	for iid in ices.keys():
		var b: Dictionary = ices.get(iid, {})
		if b.is_empty(): continue
		var idt := BC.wall_dt(b, delta, auth)                         # (projsync DK-9) a remote ice ball flies on the WALL clock
		b.t = float(b.t) + idt                                        # (fix9a5) ONE clock: its age advances with its flight
		b.vel = (b.vel as Vector3) + Vector3.DOWN * 9.8 * W.ICE_GRAVITY * idt
		var step: Vector3 = (b.vel as Vector3) * idt
		var left: float = float(W.ICE_RANGE_M[int(b.tier)]) - float(b.travel)
		var melt := step.length() >= left
		if melt: step = step.limit_length(maxf(left, 0.0))
		var r: float = float(W.ICE_BALL_R[int(b.tier)])
		if auth and float(b.travel) + step.length() > W.ICE_ARM_M:
			if _hit_fire(iid, b, step, r): continue
			var who = _player_hit(b, step, r)
			if who != null: _hit_player(iid, b, who); continue
			if space != null:
				var hit = PGuard.sweep(space, b.pos, step, maxf(r, 0.02), ICE_MASK, _owner_rids(int(b.get("id", -1))))
				if hit != null: b.pos = hit; _hit_world(iid, b, space); continue
		elif auth and space != null:                                   # (7A CLASS GUARD) in the arm zone a WALL still stops it
			var wh = PGuard.wall_hit(space, b.pos, step, r, _owner_rids(int(b.get("id", -1))))
			if wh != null: b.pos = wh; _hit_world(iid, b, space); continue
		b.pos = (b.pos as Vector3) + step; b.travel = float(b.travel) + step.length()
		if is_instance_valid(b.get("mi")): (b.mi as Node3D).global_position = b.pos
		if melt:
			if auth: _end_ice(iid, b.pos, "melt")
			elif float(b.t) > 6.0: _drop_look(iid)
		elif not auth and float(b.t) > 30.0: _drop_look(iid)
	for h in test_offers: offer_palm(int(h), test_offers[h], true, 0.0, not test_rest.has(h))   # (tests: a bot's READY ice palms, mp/icecoopmp; a let-go one rests: held=false, the rig's rule)
	if Net.online() and Net.is_server: _coop_tick(delta)
	elif not coops.is_empty():
		var now := _now()
		for cid in coops.keys(): if now - float(coops[cid].t) > 1.0: coops.erase(cid)
	_fade_looks()

## the players (not the thrower) whose head→feet segment this step passes within PLAYER_HIT_R + r: {id, at} | null.
## Offline (a test or solo) the local player counts as a target only through test_targets.
var test_offers := {}                  ## tests (bots, mp/icecoopmp): hand -> world point offered as a READY ice palm every tick
var test_rest := {}                    ## tests (bots): hand -> true = that offered palm has let go (still offered, held=false)
var test_targets := {}                 ## tests (offline): fake id -> head position (a "player" to hit without a network)
func _player_hit(b: Dictionary, step: Vector3, r: float):
	var a: Vector3 = b.pos; var e: Vector3 = a + step
	var heads := {}
	for id in test_targets: heads[int(id)] = test_targets[id]
	if Net.online():
		for id in Net.names:
			heads[int(id)] = Net._remote_head(id) if id != Net.powers.my_key() else _my_head
	for id in heads:
		if int(id) == int(b.id): continue
		var head: Vector3 = heads[id]
		if not head.is_finite(): continue
		var pts := Geometry3D.get_closest_points_between_segments(a, e, head, head - Vector3(0, 1.5, 0))
		if (pts[0] as Vector3).distance_to(pts[1]) <= PLAYER_HIT_R + r: return {"id": int(id), "at": pts[0]}
	return null

## a hit on a player: its status (slow / freeze → thaw, strongest only), a knock (ice ball / mega), the hit event
func _hit_player(iid: int, b: Dictionary, who: Dictionary) -> void:
	var id := int(who.id); var tier := int(b.tier)
	var e: Dictionary = W.ice_status(tier)
	var st = _status()
	if st:
		if float(e.freeze) > 0.0: st.freeze_target(id, float(e.freeze), float(e.pct), float(e.dur))
		else: st.add_slow_to(id, str(e.src), float(e.pct), float(e.dur))
	var dv: Vector3 = W.ice_knock(tier, b.vel)
	stats.hit_player += 1
	ice_hit({"kind": "ice", "tier": tier, "by": int(b.id), "to": id, "speed": snappedf((b.vel as Vector3).length(), 0.01), "dv": dv,
		"slow": float(e.pct), "freeze": float(e.freeze)})
	if dv != Vector3.ZERO:
		if st: st.note_knock(id)
		if Net.online() and id != Net.powers.my_key() and Net.names.has(id): _knock_down.rpc_id(id, dv)
		elif id == Net.powers.my_key(): _knock_apply(dv)
	_end_ice(iid, who.at, "lodge_player" if tier == 1 else "shatter_player")

## a hit on the world / a loose prop: momentum at the hit point; an icicle lodges (+ slows the prop), the mega freezes it
func _hit_world(iid: int, b: Dictionary, space: PhysicsDirectSpaceState3D) -> void:
	var tier := int(b.tier)
	var r := float(W.ICE_BALL_R[tier]) + 0.04
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = r
	q.shape = sp; q.transform = Transform3D(Basis(), b.pos); q.collision_mask = 1 << 2
	var kind := "lodge" if tier == 1 else "shatter"
	for h in space.intersect_shape(q, 4):
		var body = h.collider
		if not (body is RigidBody3D) or (body as RigidBody3D).freeze: continue
		PhysSafe.impulse_at((body as RigidBody3D), W.ice_impulse(tier, b.vel), (b.pos as Vector3) - (body as RigidBody3D).global_position, "ice_casts.gd:_hit_world")
		var st = _status()
		if st:
			var e: Dictionary = W.ice_status(tier)
			if float(e.freeze) > 0.0: st.freeze_prop(body, float(e.freeze), float(e.pct), float(e.dur))
			else: st.slow_prop(body, str(e.src), float(e.pct), float(e.dur))
		stats.hit_prop += 1
		_clog({"ev": "hit_prop", "iid": iid, "tier": tier, "prop": str((body as Node).name)})
		break
	_end_ice(iid, b.pos, kind)

## (Q11) a fireball in flight inside this step: the ice shatters into it and adds its water-worth to the fireball's window
func _hit_fire(iid: int, b: Dictionary, step: Vector3, r: float) -> bool:
	var fc = _fire()
	if fc == null or not ("balls" in fc): return false
	if (fc.balls as Dictionary).is_empty(): return _hit_held_fire(iid, b, step, r)   # (W6) no balls flying: held fire / fists
	var a: Vector3 = b.pos; var e: Vector3 = a + step
	for bid in (fc.balls as Dictionary).keys():
		var fb: Dictionary = fc.balls[bid]
		var fr: float = fc.ball_r_of(bid) if fc.has_method("ball_r_of") else 0.25
		var c: Vector3 = Geometry3D.get_closest_point_to_segment(fb.pos, a, e)
		if c.distance_to(fb.pos) > fr + r: continue
		var tier := int(b.tier)
		# (fb8b-cross-1120, DK-D8-44) the FIRE > ICE LADDER replaces Q11's water-worth: the winner flies on unweakened
		var who: String = CE.fire_vs_ice(int(fb.tier), tier)
		var out := ""
		if who != "fire" and fc.has_method("water_on_ball"):
			out = fc.water_on_ball(int(bid), float(W.FIRE_OUT_U[W.ice_key(int(fb.tier))]) + 1.0, "ice:%d" % iid)
		stats.hit_fire += 1
		stats["ladder_" + who] = int(stats.get("ladder_" + who, 0)) + 1
		_clog({"ev": "hit_fire", "iid": iid, "tier": tier, "bid": int(bid), "fire_tier": int(fb.tier), "ladder": who, "result": out})
		_end_ice(iid, c, "steam")
		return true
	return _hit_held_fire(iid, b, step, r)

## (6C water W6, Q10 + Q11) ice into a fireball still HELD in someone's hand, or into a BURNING FIST: its water-worth goes into
## that fire's window (extinguish.gd) — enough puts it out (the owner's hand loses it); the ice ends as steam either way
func _hit_held_fire(iid: int, b: Dictionary, step: Vector3, r: float) -> bool:
	var ext = Net.powers.get("ext") if Net.powers else null
	if ext == null: return false
	var tg = ext.first_on(b.pos, step, r, int(b.id))
	if tg == null or str(tg.kind) == "ball": return false
	var tier := int(b.tier)
	# (fb8b-cross-1120, DK-D8-44) the ladder for fire in a HAND too: ice that loses just ends; ice that wins puts it out
	var who: String = CE.fire_vs_ice(int(tg.tier), tier)
	var used := 0.0
	if who != "fire": used = ext.douse(tg, maxf(float(W.ICE_WATER_U[tier]), W.held_out_u(int(tg.tier)) if str(tg.kind) == "held" else W.FIST_OUT_U), "ice:%d" % iid)
	stats.hit_fire += 1
	stats["ladder_" + who] = int(stats.get("ladder_" + who, 0)) + 1
	_clog({"ev": "hit_fire", "iid": iid, "tier": tier, "target": tg.key, "fire_tier": int(tg.tier), "ladder": who, "used": snappedf(used, 0.001)})
	_end_ice(iid, tg.hit, "steam")
	return true

## the damage hook (no damage numbers yet [spec]) — DMG_WIRE off ⇒ logged only
func ice_hit(e: Dictionary) -> void:
	hit_log.append(e); if hit_log.size() > 64: hit_log.pop_front()
	_clog({"ev": "ice_hit", "to": e.to, "tier": e.tier})
	print("[ice] hit: %d by %d, tier %d at %.1f m/s, slow %.2f freeze %.1f, dv %s" % [int(e.to), int(e.by), int(e.tier), float(e.speed), float(e.slow), float(e.freeze), str(e.dv)])
	if DMG_WIRE and Net.has_method("damage_event"): Net.damage_event(e)

@rpc("authority", "reliable")
func _knock_down(v: Vector3) -> void:
	if v.is_finite(): _knock_apply(v.limit_length(5.0))

func _knock_apply(v: Vector3) -> void:
	var p = Net.world.player if Net.world else null
	knocked += 1; stats.knocked += 1
	if p == null: return
	if "_knock_v" in p: p._knock_v += v; p._stay_after_knock = true
	elif p is CharacterBody3D: p.velocity += v
	elif p.get("body") != null and "velocity" in p.body: p.body.velocity += v

## the ONE end of a projectile (server): kind = lodge | lodge_player | shatter | shatter_player (a tier 2/4 in a player) | steam | melt
func _end_ice(iid: int, at: Vector3, kind: String) -> void:
	var b: Dictionary = ices.get(iid, {})
	if b.is_empty(): return
	ices.erase(iid)                                   # first: it can never end twice
	match kind:
		"lodge", "lodge_player": stats.lodged += 1
		"steam": stats.steam += 1
		"melt": stats.melt += 1
		_: stats.shatter += 1
	_clog({"ev": "end", "iid": iid, "kind": kind, "at": at, "tier": int(b.tier)})
	_end_look(b, at, kind)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): _ice_end.rpc_id(other, iid, at, kind)

@rpc("authority", "reliable")
func _ice_end(iid: int, at: Vector3, kind: String) -> void:
	var b: Dictionary = ices.get(iid, {})
	stats.ended += 1; _clog({"ev": "end_" + kind, "iid": iid})
	if kind.ends_with("_player"):                     # (icefix2-1114) a PLAYER hit seen from a peer: the server's end kind says so ⇒ every
		stats.hit_player += 1                         # peer's hit counter counts real hits (mp/icecoopmp S1 read 0 on the thrower's view
		hit_log.append({"kind": "ice", "tier": int(b.get("tier", 1)), "by": int(b.get("id", -1)), "to": -1, "at": at, "seen": "end"})   # of a real hit)
		if hit_log.size() > 64: hit_log.pop_front()
	ices.erase(iid)
	if not b.is_empty(): _end_look(b, at, kind)

func _drop_look(iid: int) -> void:
	var b: Dictionary = ices.get(iid, {})
	ices.erase(iid)
	if is_instance_valid(b.get("mi")): (b.mi as Node).queue_free()

# ---------------------------------------------------------------- co-op (server)
@rpc("any_peer", "unreliable_ordered")
func _ice_palm_up(hand: int, at: Vector3, ready: bool, charge: float, held: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "flame"): return
	_server_palm(id, hand, at, ready, charge, held)

@rpc("any_peer", "reliable")
func _ice_rel_up(hand: int, vel: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_coop_release(id, hand, vel)

func palm_refusal(id: int, hand: int, at: Vector3) -> String:
	if Net.powers and Net.powers.cast_lock(id) != "": return Net.powers.cast_lock(id)   # (d7a-calibcast-1115) no co-op offer while calibrating
	if hand < 0 or hand > 1 or not at.is_finite(): return "bad numbers"
	if Net.powers.power_of(id) != "water": return "doesn't have water"
	var st = _status()
	if st and st.frozen_of(id): return "frozen"
	var r = Net._remotes.get(id)
	if r != null and not (r._buf as Array).is_empty():
		var hp: Vector3 = r._buf.back()[1].origin
		if hp.distance_to(at) > 2.5: return "out of reach (%.1f m)" % hp.distance_to(at)
	return ""

func _server_palm(id: int, hand: int, at: Vector3, ready: bool, charge := 0.0, held := true) -> void:
	if ready:
		var why := palm_refusal(id, hand, at)
		if why != "":
			if _ref_say(id, "palm:" + why): print("[ice] palm from %d refused: %s" % [id, why])
			ready = false
	_coop_events(coop.offer(id, hand, at, _now(), ready, charge, held))

func _server_coop_release(id: int, hand: int, vel: Vector3) -> void:
	_coop_events(coop.release(id, hand, vel, _now()))

func _coop_events(evs: Array) -> void:
	for e in evs:
		_clog(e.duplicate())
		match str(e.ev):
			"form": stats.coop_formed += 1
			"rest": stats.coop_rest += 1
			"fizzle":
				stats.coop_fizzle += 1; _coop_end(int(e.cid), "fizzle", e.get("restore", []))
			"launch":
				stats.coop_launch += 1
				var mem: Array = e.members
				var owner := int(str(mem[0]).get_slice(":", 0)) if not mem.is_empty() else 0
				var iid := _server_spawn(owner, int(str(mem[0]).get_slice(":", 1)) if not mem.is_empty() else 0, e.at, e.vel, 4)
				_clog({"ev": "coop_mega", "iid": iid, "members": mem})
				_coop_end(int(e.cid), "launch", [])

func _coop_end(cid: int, ev: String, restore: Array) -> void:
	_coop_over_apply(cid, ev, restore)
	for other in Net.names.keys(): _ice_coop_over_down.rpc_id(other, cid, ev, restore)

@rpc("authority", "reliable")
func _ice_coop_over_down(cid: int, ev: String, restore: Array) -> void: _coop_over_apply(cid, ev, restore)

func _coop_over_apply(cid: int, ev: String, restore: Array) -> void:
	coop_over[cid] = {"ev": ev, "restore": restore, "t": _now()}
	coops.erase(cid)
	for k in coop_over.keys(): if _now() - float(coop_over[k].t) > 10.0: coop_over.erase(k)

func _coop_tick(delta: float) -> void:
	var now := _now()
	_coop_events(coop.step(now, delta))
	if now - _coop_send_t < SEND_S: return
	_coop_send_t = now
	var st: Array = coop.describe(now)
	if st.is_empty() and not _coop_sent_any: return
	_coop_sent_any = not st.is_empty()
	_coop_apply(st)
	for other in Net.names.keys(): _ice_coop_down.rpc_id(other, st)

@rpc("authority", "unreliable_ordered")
func _ice_coop_down(st: Array) -> void: _coop_apply(st)

func _coop_apply(st: Array) -> void:
	var now := _now(); var live := {}
	for c in st:
		live[int(c.cid)] = true
		coops[int(c.cid)] = {"members": c.members, "at": c.at, "r": c.r, "tier": c.tier, "ready": c.ready, "t": now}
	for cid in coops.keys(): if not live.has(cid): coops.erase(cid)
	_draw_coops()

func peer_gone(id: int) -> void:
	if Net.is_server: _coop_events(coop.peer_gone(id, _now()))

func send_all_to(_peer: int) -> void: pass   # projectiles are short-lived; a late joiner sees the next ones

# ---------------------------------------------------------------- looks (placeholders: primitives, no sound yet — W9)
var _mat: StandardMaterial3D
func _material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new(); _mat.albedo_color = ICE_COLOR
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; _mat.roughness = 0.1; _mat.metallic_specular = 0.9
	return _mat

func _ice_look(at: Vector3, vel: Vector3, tier: int):
	if _headless: return null
	var mi := MeshInstance3D.new()                    # (7A, Zeke 20:53 "a blob, long 3D oval"): a REAL icicle / faceted ice ball
	mi.mesh = IceFx.icicle_mesh() if tier == 1 else IceFx.ice_ball_mesh(float(W.ICE_BALL_R[tier]))
	mi.material_override = IceFx.ice_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world().add_child(mi)
	mi.global_position = at
	if tier == 1 and vel.length() > 0.01:              # the icicle's TIP (−Z) along its flight
		var d := vel.normalized()
		mi.global_basis = Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT)
	return mi

func _end_look(b: Dictionary, at: Vector3, kind: String) -> void:
	match kind:
		"lodge": sfx("lodge", at)
		"lodge_player": sfx("hit", at)
		"steam": sfx("shatter", at)
		"melt": pass
		_: sfx("hit_mega" if int(b.get("tier", 1)) >= 4 else ("hit_ball" if int(b.get("tier", 1)) == 2 else "shatter"), at)
	if kind != "melt" and int(b.get("tier", 1)) >= 4: sfx("freeze", at)
	var mi = b.get("mi")
	if not is_instance_valid(mi): return
	if kind == "lodge" or kind == "lodge_player":     # an icicle stays stuck where it hit (ICICLE_LODGE_S), then goes
		(mi as Node3D).global_position = at
		_lodged.append([mi, _now() + W.ICICLE_LODGE_S])
	else: (mi as Node).queue_free()

func _fade_looks() -> void:
	if _lodged.is_empty(): return
	var now := _now()
	for i in range(_lodged.size() - 1, -1, -1):
		if now >= float(_lodged[i][1]):
			if is_instance_valid(_lodged[i][0]): (_lodged[i][0] as Node).queue_free()
			_lodged.remove_at(i)

func _draw_coops() -> void:
	if _headless: return
	for cid in _coop_looks.keys():
		if not coops.has(cid):
			if is_instance_valid(_coop_looks[cid]): _coop_looks[cid].queue_free()
			_coop_looks.erase(cid)
	for cid in coops:
		var c: Dictionary = coops[cid]
		var mi: MeshInstance3D = _coop_looks.get(cid)
		if not is_instance_valid(mi):
			mi = MeshInstance3D.new(); var sm := SphereMesh.new(); sm.radius = 1.0; sm.height = 2.0; mi.mesh = sm
			mi.material_override = _material(); _world().add_child(mi); _coop_looks[cid] = mi
		mi.global_position = c.at; mi.scale = Vector3.ONE * float(c.r)

# ---------------------------------------------------------------- sounds (placeholder picks — assets/sfx/soundpass/ice_powers/ASSETS.md)
## one-shots only: ready · throw · hit (icicle / ice ball) · hit_mega · freeze · shatter (world, into a fireball) · lodge.
## A pool of ≤ SFX_VOICES players (the oldest is stolen). HEADLESS = the same bookkeeping (sfx_log) without audio; a dedicated
## server never plays or loads a sound.
const SFX_DIR := "res://assets/sfx/soundpass/ice_powers/"
## key: [file, volume_db, unit_size m, max_distance m]
const SOUNDS := {
	"ready": ["ice_ready.ogg", -14.0, 1.0, 8.0],
	"forming": ["ice_forming.ogg", -17.0, 1.0, 6.0],    ## (7A, Zeke 21:03: "no forming SOUND") a real frost crackle at the charge start (sn7a-1116)
	"throw": ["ice_throw.ogg", -11.0, 2.5, 25.0],
	"hit": ["ice_hit.ogg", -8.0, 4.0, 40.0],
	"hit_ball": ["ice_ball_hit.ogg", -4.0, 4.0, 40.0],  ## (sn7a-1116) a thrown ICE BALL (tier 2) breaking — real small-ice break (+4 dB: a peaky file sits 8 dB under its ref)
	"hit_mega": ["ice_hit_mega.ogg", -2.0, 10.0, 90.0],
	"freeze": ["ice_freeze.ogg", -6.0, 4.0, 40.0],
	"shatter": ["ice_shatter.ogg", -9.0, 3.0, 30.0],
	"lodge": ["ice_lodge.ogg", -12.0, 2.0, 20.0],
}
const SFX_VOICES := 6
var sfx_log: Array = []                ## tests: {s, at}
var _sfx_pool: Array = []
var _sfx_next := 0
var _sfx_streams := {}

func sfx(key: String, at: Vector3) -> void:
	if not SOUNDS.has(key) or not at.is_finite(): return
	if _headless and Net.online() and Net.is_server: return    # a dedicated server: no sound at all
	sfx_log.append({"s": key, "at": at}); if sfx_log.size() > 64: sfx_log.pop_front()
	if _headless: return
	var row: Array = SOUNDS[key]
	if not _sfx_streams.has(key):
		_sfx_streams[key] = load(SFX_DIR + str(row[0])) if ResourceLoader.exists(SFX_DIR + str(row[0])) else null
	var st = _sfx_streams[key]
	if st == null: return
	if _sfx_pool.size() < SFX_VOICES:
		var np := AudioStreamPlayer3D.new(); add_child(np); _sfx_pool.append(np)
	var voice: AudioStreamPlayer3D = _sfx_pool[_sfx_next % _sfx_pool.size()]; _sfx_next += 1
	voice.stop(); voice.stream = st; voice.volume_db = float(row[1]); voice.unit_size = float(row[2]); voice.max_distance = float(row[3])
	voice.global_position = at; voice.play()

func describe() -> Dictionary:
	return {"ices": ices.size(), "coops": coops.size(), "stats": stats.duplicate()}


## (7A) the thrower's own bodies (his server capsule on WORLD; offline/me: my player body) — his own ice never hits them
func _owner_rids(id: int) -> Array[RID]:
	var out: Array[RID] = []
	if id < 0: return out
	if not Net.online() or id == Net.powers.my_key(): return PGuard.my_body_rids()
	var r = Net._remotes.get(id)
	if r != null and is_instance_valid(r):
		var b = r.get("_body")
		if b != null and is_instance_valid(b) and b is CollisionObject3D: out.append((b as CollisionObject3D).get_rid())
	return out

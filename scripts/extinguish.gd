extends Node
## EXTINGUISH — putting fires out (6C water W6, list: none). /root/Net/Powers/Extinguish.
## THE plan research/water_ice_plan_2026-11-14.md §W6 + Zeke's 11-14 answers (zeke_specs/water_ice_decisions_2026-11-14.txt):
##   · every FIRE TARGET has a rolling window of water (water_power ext_*): a flying fireball 1 / 3 / 6 u (normal / 2-hand /
##     co-op — Q5: a co-op fireball takes 6 shots) within 2 s; water AND ice count in the same window (Q11).
##   · Q10: a fireball still HELD in a hand (palm ball, my own 2-hand mega) and a BURNING FIST aura go out too. Their owner's
##     client streams the held ball here at 10 Hz (_held_up); fists are fire_casts' FIST flames (already streamed). Out ⇒ the
##     server tells the owner (_snuff_down) and the rig drops that fire (the charge is spent, like a snuff).
##   · Q9: a target TAKES only what it still needs (ext_take); the rest of a parcel goes ON and splashes.
##   · Q12: a burning PROP needs water by its size + burning area (fire.gd power_water, water_power.prop_need_u).
##   · STEAM: where water meets fire, a visible puff (pooled spheres, the warmed power-puff material) + a hiss. The server
##     says where (_steam_down); a fireball that ends as "steam" draws its own on every peer (fire_casts._ball_end).
## Server-authoritative: only the server (offline: me) counts water, decides "out", and sends steam.
const W := preload("res://scripts/water_power.gd")
const F := preload("res://scripts/fire_power.gd")
const PowerFx := preload("res://scripts/power_fx.gd")
const CE := preload("res://scripts/cross_element.gd")   ## (fb8b-cross-1120) DK-D8-44/45/46 the cross-element rules
const HELD_SEND_S := 0.1               ## 10 Hz held-ball stream (owner → server)
const HELD_TTL_S := 0.5                ## server: a held ball with no word for this long is gone
const OUT_BLOCK_S := 0.4               ## server: a target just put out ignores its owner's in-flight stream for this long
const STEAM_COOL_S := 0.3              ## server: one steam cloud per target per this (a jet steams in puffs, not every tick)
const MAX_STEAM := 8                   ## steam clouds alive at once (oldest goes)
const FIST_HIT_R := 0.12               ## a fist aura's radius for water (the knuckles' glow, fire_power.FIST_R-ish)

var held := {}                         ## server: "id:hand" -> {id, hand, at, tier, t} — everyone's held fireballs
var wins := {}                         ## server: target key -> window [[t, u, src]] (held + fists; flying balls keep theirs)
var _out_until := {}                   ## server: target key -> time it may count again (just put out)
var _steam_t := {}                     ## server: target key -> last steam time
var log: Array = []                    ## tests: {ev, ...}
var steam_log: Array = []              ## tests: {at, size} every steam drawn/heard on THIS peer
var stats := {"held_out": 0, "fist_out": 0, "ball_out": 0, "prop_out": 0, "weakened": 0, "steam": 0, "steam_sent": 0, "snuffed": 0, "used_u": 0.0}
var _snuffed := ["", ""]               ## my hands' fire put out by water (the rig takes it: take_snuff)
var _held_sent := [[0, 0.0], [0, 0.0]] ## my last held stream per hand: [tier, time]
var _clouds: Array = []                ## [{n, t, size, at}] steam looks
var _headless := DisplayServer.get_name() == "headless"

func _clog(e: Dictionary) -> void:
	e.t = snappedf(_now(), 0.001)
	log.append(e); if log.size() > 300: log.pop_front()

func _auth() -> bool: return not Net.online() or Net.is_server
func _now() -> float: return Time.get_ticks_msec() / 1000.0
func _fire() -> Node: return Net.powers.fire if Net.powers else null

# ---------------------------------------------------------------- the owner's side (rig)
## my hand's held fireball this tick: tier 0 = none (1 = a palm ball, 2 = my own 2-hand mega — send it on hand 0)
func set_held(hand: int, at: Vector3, tier: int) -> void:
	if hand < 0 or hand > 1: return
	var now := _now()
	var last: Array = _held_sent[hand]
	if tier == int(last[0]) and (tier == 0 or now - float(last[1]) < HELD_SEND_S): return
	_held_sent[hand] = [tier, now]
	if _auth(): _server_held(Net.powers.my_key(), hand, at, tier)
	else: _held_up.rpc_id(1, hand, at, tier)

## did water put out my hand's fire? "ball" | "fist" | "" (taken once)
func take_snuff(hand: int) -> String:
	var s: String = _snuffed[hand]; _snuffed[hand] = ""
	return s

@rpc("any_peer", "unreliable_ordered")
func _held_up(hand: int, at: Vector3, tier: int) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "held"): return   # its own budget (fire's co-op offers use "palm")
	_server_held(id, hand, at, tier)

var _held_said := {}                   ## server: key -> the last thing said about that held ball (fix6c: a red mp/steammp H1 said nothing)
func _held_say(key: String, what: String) -> void:
	if _held_said.get(key, "") == what: return
	_held_said[key] = what
	print("[extinguish] held %s: %s" % [key, what])

func _server_held(id: int, hand: int, at: Vector3, tier: int) -> void:
	var key := "%d:%d" % [id, hand]
	if tier <= 0 or not at.is_finite() or hand < 0 or hand > 1: held.erase(key); _held_said.erase(key); return
	if _now() < float(_out_until.get("h:" + key, 0.0)): return
	var has_fire: bool = Net.powers.power_of(id) == "fire" or (id == Net.powers.my_key() and Net.powers.mine() == "fire")
	if Net.online() and not has_fire: _held_say(key, "refused: no fire"); return   # only a fire player holds fireballs
	if Net.online() and id != Net.powers.my_key():                     # within reach of the head the server last saw
		var hp = Net._remote_head(id)
		if hp is Vector3 and (hp as Vector3).is_finite() and (hp as Vector3).distance_to(at) > Net.powers.CAST_REACH + Net.powers.CAST_REACH_SLACK:
			_held_say(key, "refused: out of reach (%.1f m from head %s)" % [(hp as Vector3).distance_to(at), hp]); return
	if not held.has(key): _held_say(key, "on at %s (head %s)" % [at, Net._remote_head(id) if Net.online() and id != Net.powers.my_key() else "mine"])
	held[key] = {"id": id, "hand": hand, "at": at, "tier": clampi(tier, 1, 2), "t": _now()}

@rpc("authority", "reliable")
func _snuff_down(hand: int, kind: String) -> void:
	if hand >= 0 and hand <= 1 and kind in ["ball", "fist"]: _snuff_mine(hand, kind)

func _snuff_mine(hand: int, kind: String) -> void:
	_snuffed[hand] = kind; stats.snuffed += 1
	_clog({"ev": "snuffed_me", "hand": hand, "kind": kind})

func peer_gone(id: int) -> void:
	for key in held.keys(): if int(held[key].id) == id: held.erase(key)

# ---------------------------------------------------------------- the server: fire targets
## every fire target water could reach: flying fireballs, held fireballs, burning fists. → [{key, kind, at, r, tier, owner, bid?, hand?}]
func targets() -> Array:
	var out := []
	var now := _now()
	var fc = _fire()
	if fc != null:
		for bid in fc.balls:
			var b: Dictionary = fc.balls[bid]
			out.append({"key": "b:%d" % int(bid), "kind": "ball", "at": b.pos, "r": fc.ball_r_of(bid), "tier": int(b.tier), "owner": int(b.id), "bid": int(bid)})
		for fk in fc.flames:
			var f: Dictionary = fc.flames[fk]
			if str(f.get("mode", "")) != "FIST" or now < float(_out_until.get("f:" + str(fk), 0.0)): continue
			out.append({"key": "f:" + str(fk), "kind": "fist", "at": f.at, "r": FIST_HIT_R, "tier": 1, "owner": int(f.id), "hand": int(f.hand)})
	for key in held.keys():
		var h: Dictionary = held[key]
		if now - float(h.t) > HELD_TTL_S: held.erase(key); continue
		var r := float(F.BALL_R[F.tier_key(int(h.tier))])
		out.append({"key": "h:" + str(key), "kind": "held", "at": h.at, "r": r, "tier": int(h.tier), "owner": int(h.id), "hand": int(h.hand)})
	return out

## the first fire target a sphere of radius r moving a → a + step touches (not owner's own, not one in `skip`) | null
func first_on(a: Vector3, step: Vector3, r: float, owner := -1, skip := {}):
	var best = null; var bd := INF
	var e := a + step
	for tg in targets():
		if skip.has(tg.key) or (int(tg.owner) == owner and str(tg.kind) != "ball"): continue
		var c: Vector3 = Geometry3D.get_closest_point_to_segment(tg.at, a, e)
		if c.distance_to(tg.at) > float(tg.r) + r: continue
		var d := a.distance_to(c)
		if d < bd: bd = d; best = tg; best.hit = c
	return best

## the fire targets inside a jet's cone (axis at → at + dir·reach, width w at the far end) — walls already cut the reach
func in_cone(at: Vector3, dir: Vector3, reach: float, w: float, owner := -1) -> Array:
	var out := []
	for tg in targets():
		if int(tg.owner) == owner and str(tg.kind) != "ball": continue
		var c: Vector3 = tg.at
		var along := (c - at).dot(dir)
		if along < 0.0 or along > reach: continue
		if ((c - at) - dir * along).length() > w * (0.3 + 0.7 * along / maxf(reach, 0.01)) + 0.3 + float(tg.r): continue
		tg.hit = at + dir * along
		out.append(tg)
	return out

## u shot-units of water (or ice's worth) reach a fire target from src (the SAME src counts once per target). The target
## TAKES only what it still needs to go out (Q9 — the caller lets the rest go on). Out ⇒ steam + the owner is told.
## → u used (0 = nothing taken)
## (fb8b-cross-1120, DK-D8-45/46) how = the water's kind (cross_element.water_how: shot / throw / dump / jet1 / jet2): those
## follow Zeke's rules — OUT at once, or NONE (a parcel's water flashes to steam on the fire: all of u used, the fire untouched;
## a jet: nothing). how "" (ice, anything else) keeps the old u-window.
func douse(tg: Dictionary, u: float, src: String, how := "") -> float:
	if not _auth() or not is_finite(u) or u <= W.EPS: return 0.0
	var now := _now()
	var kind := str(tg.kind)
	var used := 0.0
	var rule: String = CE.water_on_fire(how, kind, int(tg.tier))
	if rule == CE.NONE:
		stats.ruled_none = int(stats.get("ruled_none", 0)) + 1
		_clog({"ev": "ruled_none", "key": tg.key, "how": how, "tier": int(tg.tier)})
		if how.begins_with("jet") or not CE.NONE_SWALLOWS: return 0.0
		steam(tg.at, 0.5, tg.key)                                      # the parcel flashes to steam on it; the fire flies on
		stats.used_u = float(stats.used_u) + u
		return u
	if rule == CE.OUT: return _rule_out(tg, u, src, how, now)
	if kind == "ball":
		var fc = _fire()
		var b: Dictionary = fc.balls.get(int(tg.bid), {}) if fc else {}
		if b.is_empty(): return 0.0
		if not b.has("ext"): b.ext = []
		used = W.ext_take(b.ext, now, float(W.FIRE_OUT_U[W.ice_key(int(b.tier))]), u)
		if used <= W.EPS: return 0.0
		var res: String = fc.water_on_ball(int(tg.bid), used, src)
		if res == "": return 0.0
		if res == "out": stats.ball_out += 1                            # (its steam: fire_casts ends it as "steam" on every peer)
		else: stats.weakened += 1; steam(tg.at, 0.5, tg.key)            # a weakened ball hisses a small puff
		_clog({"ev": "ball_" + res, "bid": int(tg.bid), "u": snappedf(used, 0.001), "src": src})
	else:
		var need: float = W.FIST_OUT_U if kind == "fist" else W.held_out_u(int(tg.tier))
		var win: Array = wins.get(tg.key, [])
		used = W.ext_take(win, now, need, u)
		if used <= W.EPS or not W.ext_add(win, now, used, src): return 0.0
		wins[tg.key] = win
		if W.ext_sum(win, now) >= need - W.EPS:
			wins.erase(tg.key)
			_out_until[tg.key] = now + OUT_BLOCK_S
			_put_out(tg)
		else:
			stats.weakened += 1
			_clog({"ev": kind + "_weakened", "key": tg.key, "u": snappedf(used, 0.001), "left": snappedf(1.0 - W.ext_sum(win, now) / need, 0.001)})
			steam(tg.at, 0.5, tg.key)
	stats.used_u = float(stats.used_u) + used
	return used

## DK-D8-45/46: this water puts the fire OUT now, whatever its u — a flying ball gets its full need in its window (it ends as
## steam on every peer), a held ball / fist goes out like a full window. → the u booked as used (≤ u: never more than came)
func _rule_out(tg: Dictionary, u: float, src: String, how: String, now: float) -> float:
	var kind := str(tg.kind)
	var used := u if how.begins_with("jet") else minf(u, W.held_out_u(int(tg.tier)) if kind != "fist" else W.FIST_OUT_U)
	if kind == "ball":
		var fc = _fire()
		var b: Dictionary = fc.balls.get(int(tg.bid), {}) if fc else {}
		if b.is_empty(): return 0.0
		var res: String = fc.water_on_ball(int(tg.bid), float(W.FIRE_OUT_U[W.ice_key(int(b.tier))]) + 1.0, src)
		if res != "out": return 0.0                                    # (the same src already counted: not twice)
		stats.ball_out += 1
		_clog({"ev": "ball_out", "bid": int(tg.bid), "u": snappedf(used, 0.001), "src": src, "how": how, "rule": true})
	else:
		wins.erase(tg.key)
		_out_until[tg.key] = now + OUT_BLOCK_S
		_put_out(tg)
	stats.ruled_out = int(stats.get("ruled_out", 0)) + 1
	stats.used_u = float(stats.used_u) + used
	return used

## a held ball / fist went OUT: drop it here, end the fist's flame, tell the owner, steam
func _put_out(tg: Dictionary) -> void:
	var kind := str(tg.kind)
	var id := int(tg.owner); var hand := int(tg.hand)
	if kind == "held":
		held.erase("%d:%d" % [id, hand]); stats.held_out += 1
	else:
		var fc = _fire()
		if fc: fc.flames.erase("%d:%d" % [id, hand])
		stats.fist_out += 1
	_clog({"ev": kind + "_out", "id": id, "hand": hand, "tier": int(tg.tier)})
	print("[extinguish] %s of %d (hand %d) put out by water" % [kind, id, hand])
	steam(tg.at, 1.0 if kind == "fist" else float(tg.tier), "")
	if Net.online() and id != Net.powers.my_key(): _snuff_down.rpc_id(id, hand, "ball" if kind == "held" else "fist")
	else: _snuff_mine(hand, "ball" if kind == "held" else "fist")

# ---------------------------------------------------------------- steam (looks + sound)
## the server: a steam cloud at `at` (size 1 = a normal fireball's) for everyone. key = rate-limit per target ("" = always)
func steam(at: Vector3, size: float, key := "") -> void:
	if not at.is_finite(): return
	if key != "":
		var now := _now()
		if now - float(_steam_t.get(key, -9.0)) < STEAM_COOL_S: return
		_steam_t[key] = now
		if _steam_t.size() > 256: _steam_t.clear()
	stats.steam_sent += 1
	steam_local(at, size)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _steam_down.rpc_id(other, at, size)

@rpc("authority", "unreliable")
func _steam_down(at: Vector3, size: float) -> void:
	if at.is_finite() and is_finite(size): steam_local(at, clampf(size, 0.1, 6.0))

## this peer draws + hears one steam cloud (a dedicated server only logs it)
func steam_local(at: Vector3, size: float) -> void:
	stats.steam += 1
	steam_log.append({"at": at, "size": snappedf(size, 0.01)}); if steam_log.size() > 64: steam_log.pop_front()
	_sfx(at, size)
	if _headless or not is_inside_tree(): return
	if _clouds.size() >= MAX_STEAM:
		var old: Dictionary = _clouds.pop_front()
		if is_instance_valid(old.n): (old.n as Node).queue_free()
	var root := Node3D.new(); add_child(root); root.global_position = at
	var k := clampf(sqrt(maxf(size, 0.1)), 0.4, 2.5)
	for i in 4:
		var mi := MeshInstance3D.new(); var sm := SphereMesh.new()
		sm.radius = 0.12 * k; sm.height = 0.24 * k; sm.radial_segments = 12; sm.rings = 6
		mi.mesh = sm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.material_override = PowerFx._mat(Color(0.92, 0.95, 1.0))      # the warmed power-puff material (no new pipeline)
		mi.position = Vector3(randf_range(-0.12, 0.12), randf_range(0.0, 0.1), randf_range(-0.12, 0.12)) * k
		root.add_child(mi)
	_clouds.append({"n": root, "t": 0.0, "k": k})

func _process(delta: float) -> void:
	if _clouds.is_empty(): return
	for i in range(_clouds.size() - 1, -1, -1):
		var c: Dictionary = _clouds[i]
		c.t = float(c.t) + delta
		var n = c.n
		if not is_instance_valid(n) or float(c.t) >= W.STEAM_S:
			if is_instance_valid(n): (n as Node).queue_free()
			_clouds.remove_at(i); continue
		var p: float = float(c.t) / W.STEAM_S
		(n as Node3D).position += Vector3.UP * 0.45 * delta                # steam rises
		var s := 1.0 + 2.2 * p                                              # … spreads …
		(n as Node3D).scale = Vector3(s, s, s)
		var a := 0.5 * (minf(p / 0.12, 1.0)) * (1.0 - p)                   # … swells in (never a flash) and thins away
		for mi in (n as Node).get_children():
			var m: StandardMaterial3D = (mi as MeshInstance3D).material_override
			if m: m.albedo_color.a = a

# ---------------------------------------------------------------- sound (PLACEHOLDER — assets/sfx/soundpass/steam/ASSETS.md)
## Freesound has no steam hiss in our staged packs yet (a SOUND GAP, plan §6): a CC0 splash + bubble stand in. Zeke picks.
const SFX_DIR := "res://assets/sfx/soundpass/steam/"
const SOUNDS := {"hiss": ["steam_hiss.ogg", -8.0, 3.0, 30.0], "puff": ["steam_puff.ogg", -12.0, 2.0, 18.0]}
const SFX_VOICES := 4
var sfx_log: Array = []
var _sfx_pool: Array = []
var _sfx_next := 0
var _sfx_streams := {}
func _sfx(at: Vector3, size: float) -> void:
	var key := "hiss" if size >= 0.9 else "puff"
	sfx_log.append({"s": key, "at": at}); if sfx_log.size() > 64: sfx_log.pop_front()
	if _headless or (Net.online() and Net.is_server and DisplayServer.get_name() == "headless") or not is_inside_tree(): return
	var row: Array = SOUNDS[key]
	if not _sfx_streams.has(key):
		_sfx_streams[key] = load(SFX_DIR + str(row[0])) if ResourceLoader.exists(SFX_DIR + str(row[0])) else null
	var st = _sfx_streams[key]
	if st == null: return
	if _sfx_pool.size() < SFX_VOICES:
		var np := AudioStreamPlayer3D.new(); add_child(np); _sfx_pool.append(np)
	var voice: AudioStreamPlayer3D = _sfx_pool[_sfx_next % _sfx_pool.size()]; _sfx_next += 1
	voice.stop(); voice.stream = st; voice.volume_db = float(row[1]) + 3.0 * log(maxf(size, 0.25)) / log(2.0)
	voice.unit_size = float(row[2]); voice.max_distance = float(row[3])
	voice.pitch_scale = 1.25 if key == "hiss" else 1.1               # higher = more hiss than splash (placeholder)
	voice.global_position = at; voice.play()

# ---------------------------------------------------------------- bot test hooks (mp/steammp — rig_iris ctl "steam")
var test_held := {}                    ## hand -> Callable() -> Vector3: a bot "holds" a palm fireball there (streamed like the rig's)
var test_fist := {}                    ## hand -> [Callable() -> Vector3, dir]: a bot's burning fist, refreshed every tick
var test_jet = null                    ## {at: Callable, dir: Vector3}: a bot's water jet, refreshed every tick
func _physics_process(_dt: float) -> void:
	if test_held.is_empty() and test_fist.is_empty() and test_jet == null: return
	for h in test_held.keys():
		if _snuffed[h] == "ball":
			test_held.erase(h); set_held(h, Vector3.ZERO, 0); continue  # (put out: the bot's hand is empty now, like the rig)
		set_held(h, (test_held[h] as Callable).call(), 1)
	var fc = _fire()
	for h in test_fist.keys():
		if _snuffed[h] == "fist": test_fist.erase(h); if fc: fc.set_flame(h, "", Vector3.ZERO, Vector3.FORWARD); continue
		if fc: fc.set_flame(h, "FIST", (test_fist[h][0] as Callable).call(), test_fist[h][1])
	if test_jet != null and Net.powers.water: Net.powers.water.set_my_jets({"at": (test_jet.at as Callable).call(), "dir": test_jet.dir, "n": 1}, null)

func describe() -> Dictionary:
	return {"held": held.size(), "wins": wins.size(), "stats": stats, "steam_alive": _clouds.size()}

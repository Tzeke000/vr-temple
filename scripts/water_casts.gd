extends Node
## WATER CASTS — the world side of the water power (6C water W1, list: none). /root/Net/Powers/WaterCasts.
## Plan: research/water_ice_plan_2026-11-14.md §W1 (+ Zeke's 11-14 answers). Numbers + gesture maths: water_power.gd;
## the books: water_ledger.gd.
##
## AUTHORITY (plan §2.5): the SERVER (offline: me) owns every unit of power water — each player's POOL and the reclaimable
## PUDDLES live in ONE WaterLedger here. A client only ASKS:
##   _gen_up(hand)            palm UP + trigger held GEN_HOLD_S → +1 u (server: has water, pacing per hand, the cap)
##   _draw_up(hand, src, at)  palm DOWN aimed at a source → 1 u from it. src = −1: OPEN water at `at` (the server checks
##                            Water.surface_at there + reach from its own last head pose) · src = a puddle id (the
##                            server checks the puddle exists, `at` is on it, reach)
## and the server tells EVERYONE the result: _pool_down(id, u) (every pool change — owner + observers draw the same
## volume) and _puddle_down(pid, at, u) (u = 0 ⇒ that puddle is gone on every peer). A late joiner gets all of it
## (send_all_to). Puddles nobody reclaims DRY (ledger.tick, Zeke Q9); a player who leaves spills their pool as a puddle
## where the server last saw them.
## LOOKS (clients, never the dedicated server): each pool is a translucent blob in front of its owner's chest (water_power
## pool_centre — mine from my rig's frame via set_my_frame, others' from their pose stream); each ledger puddle a flat
## disc. W1 keeps ledger puddles OUT of puddles.gd (that one is looks-only per peer, merges + fades on its own clock);
## W2's parcels land here too.
const W := preload("res://scripts/water_power.gd")
const FB := preload("res://scripts/fire_bend.gd")   ## (fb8a_dmg_1119) getting wet puts burning out (SPLASH_WET_R, body capsule)
const SPILL_SRC := -3                  ## (7A) a draw `src`: an ordinary spill puddle (Water.puddles — puddles.gd), not a ledger one
const PGuard := preload("res://scripts/projectile_guard.gd")   ## (7A) the class guard: every projectile stops on every built wall
const Ledger := preload("res://scripts/water_ledger.gd")
const CE := preload("res://scripts/cross_element.gd")   ## (fb8b-cross-1120) DK-D8-45/46: which water puts which fire out
const WindSources := preload("res://scripts/wind_sources.gd")   ## (W3) a water jet is a wind source too (ONE wind system)
const F := preload("res://scripts/fire_power.gd")       ## (W2) a scoop throw = fire's throw rules (throw_velocity_moving, launch_ok)
const FX := preload("res://scripts/water_fx.gd")        ## (7A) the water/ice looks (jets, draw stream)
const BlobShader := preload("res://scripts/water_blob.gdshader")   ## (7A) the floating pool's wobble + ripples
const TICK_S := 0.5                    ## server: puddle drying step (the ledger is rate-free)
const POOL_COLOR := Color(0.25, 0.6, 1.0, 0.55)
const POOL_ARMED_COLOR := Color(0.55, 0.9, 1.0, 0.75)   ## (7A) my pool while a fist is armed near it (the visible punch window)
var punch_ready := false               ## (7A) the rig: a formed fist is within reach of my pool
const FILM_LOOK := 0.003               ## a ledger puddle's drawn film thickness (puddles.gd's FILM)

var ledger = Ledger.new()              ## the SERVER's books (offline: mine). Clients' copy of the truth is pools/puddles below.
var pools := {}                        ## everyone: player id -> u (the server's latest word)
var puddles := {}                      ## everyone: puddle id -> {at, u}
var log: Array = []                    ## tests: {ev, ...} sent / granted / refused / pool / puddle
var stats := {"gen": 0, "draw": 0, "refused": 0, "pool_msgs": 0, "puddle_msgs": 0, "dried": 0,
	"shots": 0, "dumps": 0, "scoops": 0, "throws": 0, "returned": 0, "splashes": 0, "lost": 0, "hits": 0, "prop_hits": 0,
	"parcels_drawn": 0, "parcel_ends": 0, "knocked": 0, "predicted": 0, "adopted": 0, "pred_dropped": 0}
## (W2) parcels — water in flight. Server: the sim + the books (ledger.parcels has the u); clients: a look flown along the
## same arc till _parcel_end. k -> {owner, hand, pos, vel, u, t, travel, mi, kind}
var parcels := {}
## (W2) scooped handfuls in a PALM: "id:hand" -> {k, u} (the server's word, everyone)
var palms := {}
var hit_log: Array = []                ## (W2) tests: water_hit events (DMG_WIRE off — nothing damages yet)
var knocked := 0                       ## (W2) tests: knocks applied to MY body
## (8B, DEPLOY 8B part 2 — water_bend.gd) the co-op pool (DK-D8-33), the hole punch's damage + four fists (35/36), BACKWASH /
## water PARRY / HOLD (38 + spec §9). All server-side; clients get pools + parcels as before (+ three parcel RPCs, see below).
const WB := preload("res://scripts/water_bend.gd")
const BC := preload("res://scripts/bend_catch.gd")      ## (powers8d-1121) THE shared catch / control / parry / return system
var _w_armed := {}                     ## server: id -> {until, mode, side, base_t} — an ARMED back / hold (fire's armed catch, shared)
var test_heads := {}                   ## (8B) tests: id -> head (players the OFFLINE parcel hit scan + co-op links see)
var links := {}                        ## (8B DK-D8-33) server: id -> partner (a LINKED co-op pool, kept equal)
var _coop_acc := 0.0
var _dump_tries: Array = []            ## (8B DK-D8-36) server: recent whole-punch attempts {id, t, at, k} (an empty pool counts)
var hole_hits: Array = []              ## (8B) tests: {victim, by, u, four, dmg, ok}
var wbend_log: Array = []              ## (8B) tests: {ev, …} back / wash / parry / hold / thrown / out / link / unlink / four
var _shot_last := {}                   ## server: "id:hand" -> time of that hand's last shot (SHOT_RATE)
var _my_hands := [null, null]          ## (W2) my palms this tick (looks of a scoop in my hand)
var _my_body_v := Vector3.ZERO         ## (W2) my body's velocity (the rig): a shot inherits it (fire5a's rule)
var _pred: Array = []                  ## (W2) my PREDICTED parcels (negative keys), oldest first — the server's parcel adopts one
var _pred_seq := 0
const PRED_TTL_S := 1.0                ## a prediction the server never confirmed (refused / lost) vanishes after this
const PRED_MATCH_M := 0.5              ## the server's parcel adopts a prediction only if it is this close to the server's arc
const DMG_WIRE := false                ## (W2) the old Net.damage_event hook: OFF. Real damage (Zeke 11-20: every parcel per u) goes through _parcel_dmg → damage.gd.
const PARCEL_MASK := 1 | (1 << 2) | (1 << 16) | (1 << 24)   ## WORLD | PROPS | HELD | SKY_CAR (fire's BALL_MASK)
const MAX_PARCELS := 32                ## alive at once (pool cap: the oldest splashes where it is)
const SHOT_RATE_SLACK := 0.8           ## server: two shots of one hand may come (1/SHOT_RATE) × this apart (jitter)
const PLAYER_HIT_R := 0.35             ## server: a parcel within this (+ its radius) of a player's head→feet segment hits them
const PUNCH_SLACK := 1.15              ## server: a punch speed may be the bound × this
var _tick_t := 0.0
var _headless := DisplayServer.get_name() == "headless"
var _my_frame := {}                    ## {head, fwd} from my rig, this tick (looks)
var _looks := {}                       ## player id -> MeshInstance3D (pools)
var _pud_looks := {}                   ## puddle id -> MeshInstance3D
const CLIENT_PUDDLE_SLACK := 8         ## (7A perf) client looks allowed over W.PUDDLE_MAX before the oldest are trimmed
var _mat: StandardMaterial3D
var _ref_said := {}

## (7A) the new water/ice looks (blob shader, jet + blizzard particles, ice material) are drawn ONCE under the loading cover
## (fx_warm.gd — fire's fix5a rule: the FIRST cast must not hitch on a pipeline compile; Zeke 11-15 "lag spike on first ice use")
func _ready() -> void:
	FxWarm.register("water_power", _warm_node)

func _warm_node() -> Node3D:
	var pw := Node3D.new(); pw.name = "WaterPowerPrewarm"; pw.top_level = true
	var looks: Array = [FX.jet(0.05, 0.01, 1), FX.blizzard(0.05, 0.01)]
	var blob := MeshInstance3D.new(); blob.mesh = _blob_mesh(); blob.material_override = _blob_mat(0.5); looks.append(blob)
	for m in [FX.icicle_mesh(), FX.ice_ball_mesh(0.05), FX.pillar_seg_mesh(0.05, 0.04, 0.05)]:
		var mi := MeshInstance3D.new(); mi.mesh = m; mi.material_override = FX.ice_material(); looks.append(mi)
	var pq := QuadMesh.new(); pq.size = Vector2.ONE; pq.orientation = PlaneMesh.FACE_Y          # (lk7a) the puddle surface shader
	var pmi := MeshInstance3D.new(); pmi.mesh = pq; pmi.material_override = _pud_mat(); looks.append(pmi)
	for look in looks:
		pw.add_child(look)
		var parts: Array = [look]; parts.append_array((look as Node).get_children())
		for c in parts:
			if c is GPUParticles3D: ((c as GPUParticles3D).draw_pass_1 as QuadMesh).size = Vector2.ONE * 0.002
			elif c is MeshInstance3D: (c as MeshInstance3D).scale = Vector3.ONE * 0.002
	return pw

func _clog(e: Dictionary) -> void:
	log.append(e)
	if log.size() > 200: log.pop_front()

func _auth() -> bool: return not Net.online() or Net.is_server
func _now() -> float: return Time.get_ticks_msec() / 1000.0

## my own pool (the server's word), u
func my_pool() -> float: return float(pools.get(Net.powers.my_key(), 0.0))

# ---------------------------------------------------------------- the local caster (rig)
func gen(hand: int) -> void:
	_clog({"ev": "sent", "kind": "gen", "hand": hand})
	if _auth(): _server_gen(Net.powers.my_key(), hand)
	else: _gen_up.rpc_id(1, hand)

func draw(hand: int, src: int, at: Vector3) -> void:
	_clog({"ev": "sent", "kind": "draw", "hand": hand, "src": src})
	if _auth(): _server_draw(Net.powers.my_key(), hand, src, at)
	else: _draw_up.rpc_id(1, hand, src, at)

## draw from a CONTAINER (liquid.gd id)
func draw_lq(hand: int, lid: String) -> void:
	_clog({"ev": "sent", "kind": "draw_lq", "hand": hand, "lid": lid})
	if _auth(): _server_draw_lq(Net.powers.my_key(), hand, lid)
	else: _draw_lq_up.rpc_id(1, hand, lid)

## my body frame this tick (the rig): where my pool is drawn
func set_my_frame(head: Vector3, fwd: Vector3) -> void:
	_my_frame = {"head": head, "fwd": fwd}

## the nearest water source a hand at `from` can reach along `dirs` (Array of Vector3): {src, at} or {} — puddles (server's
## word) within the cone first, then open water sampled along each ray (Water.surface_at). Client-side aim only.
func find_source(from: Vector3, dirs: Array) -> Dictionary:
	var best := {}; var bd := INF
	for pid in puddles:
		var to: Vector3 = (puddles[pid].at as Vector3) - from
		var d := to.length()
		if d > W.DRAW_RANGE_M or d < 1e-3: continue
		if d < bd and W.draw_aim_ok(to, dirs): bd = d; best = {"src": int(pid), "at": puddles[pid].at}   # (7A) palm-down from ≥ 3 m
	for lq in get_tree().get_nodes_in_group("liquid"):
		if lq.get("sealed") or str(lq.get("id")) == "" or (not lq.get("infinite") and float(lq.get("volume")) <= 1e-7): continue
		var to: Vector3 = (lq as Node3D).global_position - from
		var d := to.length()
		if d > W.DRAW_RANGE_M or d < 1e-3: continue
		if d < bd and W.draw_aim_ok(to, dirs): bd = d; best = {"src": -2, "lid": str(lq.id), "at": (lq as Node3D).global_position}
	var sp = Water.get("puddles") if Water else null               # (7A) ordinary SPILLS (a knocked-over glass) are sources too
	if sp != null and is_instance_valid(sp):
		for p in sp.list:
			if float(p.vol) <= 2e-7 or bool(p.get("fading", false)): continue
			var to: Vector3 = (p.at as Vector3) - from
			var d := to.length()
			if d > W.DRAW_RANGE_M or d < 1e-3: continue
			if d < bd and W.draw_aim_ok(to, dirs): bd = d; best = {"src": SPILL_SRC, "at": p.at}
	if not best.is_empty(): return best
	var rays := dirs.duplicate()
	for v in dirs:                                                   # (7A) + the flat aim tipped 20° / 40° down: water AHEAD on the ground
		var fl := Vector3((v as Vector3).x, 0.0, (v as Vector3).z)
		if fl.length() > 0.2:
			var rt := fl.normalized().cross(Vector3.UP)
			for deg in [20.0, 40.0]: rays.append(fl.normalized().rotated(rt, -deg_to_rad(deg)))
	for v in rays:
		var dv := (v as Vector3)
		if dv.length() < 1e-4: continue
		dv = dv.normalized()
		var s := 0.25
		while s <= W.DRAW_RANGE_M:
			var p := from + dv * s
			var surf: float = Water.surface_at(p)
			if not is_nan(surf) and p.y <= surf + 0.05:
				if s < bd: bd = s; best = {"src": -1, "at": Vector3(p.x, surf, p.z)}
				break
			s += 0.25
	return best

# ---------------------------------------------------------------- (W2) the local caster: shots, dump, scoop
## a FIST punched INTO my pool at `at` along `dir` at punch_mps (m/s, the hand's speed along its knuckles)
func shoot(hand: int, at: Vector3, dir: Vector3, punch_mps: float) -> void:
	_clog({"ev": "sent", "kind": "shot", "hand": hand, "punch": snappedf(punch_mps, 0.01)})
	if _auth(): _server_shot(Net.powers.my_key(), hand, at, dir, punch_mps, false)
	else:
		_shot_up.rpc_id(1, hand, at, dir, punch_mps)
		_predict(hand, at + dir.normalized() * 0.05, dir.normalized() * W.shot_speed(punch_mps) + _my_body_v.limit_length(40.0), W.shot_volume(my_pool()), "shot")

## THE WHOLE PUNCH (Zeke 20:58, was "dump"): BOTH fists in within DUMP_SYNC_S — the whole pool thrown FORWARD as one big ball,
## aimed at the sum of the punches, speed from the faster punch (the wire + log keep the old "dump" name: tests + mp read it)
func dump(at: Vector3, dir: Vector3, punch_mps: float) -> void:
	_clog({"ev": "sent", "kind": "dump", "punch": snappedf(punch_mps, 0.01)})
	if _auth(): _server_shot(Net.powers.my_key(), 0, at, dir, punch_mps, true)
	else:
		_dump_up.rpc_id(1, at, dir, punch_mps)
		_predict(0, at + dir.normalized() * 0.05, dir.normalized() * W.shot_speed(punch_mps) + _my_body_v.limit_length(40.0), my_pool(), "dump")

## grip inside the pool: SCOOP_U into this palm
func scoop(hand: int, at: Vector3) -> void:
	_clog({"ev": "sent", "kind": "scoop", "hand": hand})
	if _auth(): _server_scoop(Net.powers.my_key(), hand, at)
	else: _scoop_up.rpc_id(1, hand, at)

## the scooping hand let go at `at` with launch velocity `vel` (ZERO = no throw: back into the pool if inside it, else a puddle)
func scoop_release(hand: int, at: Vector3, vel: Vector3) -> void:
	_clog({"ev": "sent", "kind": "scoop_rel", "hand": hand, "v": snappedf(vel.length(), 0.01)})
	if _auth(): _server_scoop_release(Net.powers.my_key(), hand, at, vel)
	else:
		_scoop_rel_up.rpc_id(1, hand, at, vel)
		if vel.length() >= W.SCOOP_THROW_MIN_MPS and my_palm(hand) > W.EPS: _predict(hand, at, vel, my_palm(hand), "throw")

## (W2, "the client shows it instantly") my shot flies on MY screen the moment I punch, along the same arc the server will
## fly; the server's parcel ADOPTS it when its word arrives (_parcel_down) — no round-trip lag, no jump back. A refused shot's
## prediction vanishes after PRED_TTL_S. Looks only: the server's parcel is the one that hits.
func _predict(hand: int, at: Vector3, vel: Vector3, u: float, kind: String) -> void:
	if u <= W.EPS or not at.is_finite() or not vel.is_finite(): return
	_pred_seq += 1
	var k := -_pred_seq
	_spawn_parcel(k, Net.powers.my_key(), hand, at, vel, u, kind)
	parcels[k]["pred"] = true
	_pred.append(k)
	stats.predicted += 1; _clog({"ev": "predicted", "k": k, "kind": kind})

func set_my_body_v(v: Vector3) -> void:
	_my_body_v = v if v.is_finite() else Vector3.ZERO

## the velocity the server credits player id with (me: my rig's body; others: fire's head-track estimate)
func _player_vel(id: int) -> Vector3:
	if not Net.online() or id == Net.powers.my_key(): return _my_body_v
	return Net.powers.fire.player_vel(id) if Net.powers.get("fire") else Vector3.ZERO

## my palms this tick (the rig) — a scoop in my hand is drawn there
func set_my_hands(l: Vector3, r: Vector3, ldir := Vector3.ZERO, rdir := Vector3.ZERO) -> void:
	_my_hands = [l, r]
	_my_palm_dirs = [ldir, rdir]
var _my_palm_dirs := [Vector3.ZERO, Vector3.ZERO]   ## (7A) palm-out normals: a held handful floats ABOVE the palm

## do I hold a scooped handful in this hand (the server's word)?
func my_palm(hand: int) -> float:
	return float(palms.get("%d:%d" % [Net.powers.my_key(), hand], {}).get("u", 0.0))

# ---------------------------------------------------------------- server
@rpc("any_peer", "reliable")
func _shot_up(hand: int, at: Vector3, dir: Vector3, punch_mps: float) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_shot(id, hand, at, dir, punch_mps, false)

@rpc("any_peer", "reliable")
func _dump_up(at: Vector3, dir: Vector3, punch_mps: float) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_shot(id, 0, at, dir, punch_mps, true)

@rpc("any_peer", "reliable")
func _scoop_up(hand: int, at: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_scoop(id, hand, at)

@rpc("any_peer", "reliable")
func _scoop_rel_up(hand: int, at: Vector3, vel: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_scoop_release(id, hand, at, vel)

## the head transform the server last saw for player id (null = none)
func _head_xf(id: int):
	if not Net.online() or id == Net.powers.my_key():
		if _my_frame.is_empty(): return null
		return Transform3D(Basis.looking_at(_my_frame.fwd if (_my_frame.fwd as Vector3).length() > 1e-4 else Vector3.FORWARD), _my_frame.head)
	var r = Net._remotes.get(id)
	if r == null: return null
	return r._buf.back()[1] if not r._buf.is_empty() else r._head.global_transform

## the hand position the server last saw (null = none / me: trust the rig)
func _hand_of(id: int, hand: int):
	if not Net.online() or id == Net.powers.my_key(): return null
	var r = Net._remotes.get(id)
	if r == null or r._buf.is_empty(): return null
	return (r._buf.back()[2 + hand] as Transform3D).origin

## is `at` plausibly IN player id's pool (+ slack)? "" = yes, else why not
func _pool_check(id: int, hand: int, at: Vector3) -> String:
	if not at.is_finite(): return "bad numbers"
	var hx = _head_xf(id)
	if hx == null: return "no pose yet"
	var hp = _hand_of(id, hand)
	if hp != null and (hp as Vector3).distance_to(at) > W.SERVER_HAND_SLACK_M: return "not where that hand is (%.2f m)" % (hp as Vector3).distance_to(at)
	var u := ledger.pool(id)
	var c := W.pool_centre_view((hx as Transform3D).origin, -(hx as Transform3D).basis.z, u)   # (7A) the head incl. pitch — the rig's own rule
	var d := c.distance_to(at)
	if d > W.punch_radius(u) + W.SERVER_POOL_SLACK_M: return "not in the pool (%.2f m)" % d
	return ""

func shot_refusal(id: int, hand: int, at: Vector3, dir: Vector3, punch_mps: float, is_dump: bool) -> String:
	if Net.powers and Net.powers.cast_lock(id) != "": return Net.powers.cast_lock(id)   # (d7a-calibcast-1115) no casting while calibrating
	if hand < 0 or hand > 1: return "bad hand"
	if Net.online() and not Net.names.has(id): return "unknown sender"
	var has: String = Net.powers.mine() if (not Net.online() or id == Net.powers.my_key()) else Net.powers.power_of(id)
	if has != "water": return "doesn't have water"
	if not dir.is_finite() or dir.length() < 1e-3 or not is_finite(punch_mps): return "bad numbers"
	if ledger.pool(id) <= W.EPS: return "empty pool"
	if punch_mps < W.PUNCH_MIN_MPS: return "not a punch (%.1f m/s)" % punch_mps
	if punch_mps > W.SHOT_MAX_MPS / W.SHOT_GAIN * PUNCH_SLACK: return "too fast a punch (%.1f m/s)" % punch_mps
	var why := _pool_check(id, hand, at)
	if why != "": return why
	var k := "%d:%d" % [id, (2 if is_dump else hand)]
	var now := _now()
	if now - float(_shot_last.get(k, -1e9)) < (1.0 / W.SHOT_RATE) * SHOT_RATE_SLACK: return "too fast"
	_shot_last[k] = now
	return ""

## a punched shot (or the dump): u out of the pool into a parcel launched along dir at the punch's speed (+ the shooter's
## own velocity, as the server sees it — fire5a's rule)
func _server_shot(id: int, hand: int, at: Vector3, dir: Vector3, punch_mps: float, is_dump: bool) -> void:
	var why := shot_refusal(id, hand, at, dir, punch_mps, is_dump)
	if is_dump and why == "empty pool": _dump_try(id, -1)       # (8B DK-D8-36) an EMPTY teammate's fists still count as two of four
	if why != "": _refuse(id, hand, "dump" if is_dump else "shot", why); return
	var u: float = ledger.pool(id) if is_dump else W.shot_volume(ledger.pool(id))
	var pv: Vector3 = _player_vel(id)
	var vel: Vector3 = dir.normalized() * W.shot_speed(punch_mps) + pv.limit_length(40.0)
	var k: int = ledger.pool_to_parcel(id, u)
	if k < 0: _refuse(id, hand, "shot", "empty pool"); return
	if is_dump and links.has(id):                                       # (8B DK-D8-33) a linked pool: the hole punch takes ALL of it
		var mate := int(links[id])
		u += ledger.pool_into_parcel(mate, k)
		_send_pool(mate)
	if is_dump: stats.dumps += 1
	else: stats.shots += 1
	_clog({"ev": "granted", "kind": "dump" if is_dump else "shot", "id": id, "hand": hand, "u": snappedf(u, 0.001), "k": k, "speed": snappedf(vel.length(), 0.01)})
	_send_pool(id)
	_launch(k, id, hand, at + dir.normalized() * 0.05, vel, u, "dump" if is_dump else "shot")
	if is_dump: _dump_try(id, k)

func _server_scoop(id: int, hand: int, at: Vector3) -> void:
	var why := (refusal(id, hand) if hand <= 1 else "bad hand") if ledger.pool(id) > W.EPS else ("bad hand" if hand < 0 or hand > 1 else "empty pool")
	if why == "pool full": why = ""                      # (a full pool can be scooped from — the shared check refuses makes when full)
	var key := "%d:%d" % [id, hand]
	if why == "" and palms.has(key): why = "already holding a scoop"
	if why == "": why = _pool_check(id, hand, at)
	if why == "" and not ledger.pace_ok(id, hand, _now()): why = "too fast"
	if why != "": _refuse(id, hand, "scoop", why); return
	var k: int = ledger.pool_to_parcel(id, W.SCOOP_U)
	if k < 0: _refuse(id, hand, "scoop", "empty pool"); return
	stats.scoops += 1
	_clog({"ev": "granted", "kind": "scoop", "id": id, "hand": hand, "u": snappedf(ledger.parcel(k), 0.001), "k": k})
	_send_pool(id)
	_send_palm(id, hand, k, ledger.parcel(k))

func _server_scoop_release(id: int, hand: int, at: Vector3, vel: Vector3) -> void:
	var key := "%d:%d" % [id, hand]
	var pk: Dictionary = palms.get(key, {})
	if pk.is_empty() or not ledger.parcels.has(int(pk.k)): _refuse(id, hand, "scoop_rel", "no scoop in that hand"); return
	var k := int(pk.k)
	_send_palm(id, hand, k, 0.0)
	var hx = _head_xf(id)
	if not vel.is_finite(): vel = Vector3.ZERO
	if not at.is_finite():
		if hx == null: ledger.parcel_lost(k); stats.lost += 1; return      # nowhere to pour it (no pose, bad numbers)
		at = (hx as Transform3D).origin; vel = Vector3.ZERO
	var hp = _hand_of(id, hand)
	if hp != null and (hp as Vector3).distance_to(at) > W.SERVER_HAND_SLACK_M: at = hp     # (a forged far-away release lands at the hand)
	if hx != null and (hx as Transform3D).origin.distance_to(at) > 2.0: at = (hx as Transform3D).origin
	if vel.length() >= W.SCOOP_THROW_MIN_MPS:
		var pv: Vector3 = _player_vel(id)
		if not F.launch_ok(vel, pv, 1, PUNCH_SLACK): vel = vel.limit_length(F.THROW_MAX_SPEED)   # clamp a forged throw
		stats.throws += 1
		_clog({"ev": "granted", "kind": "throw", "id": id, "hand": hand, "u": snappedf(ledger.parcel(k), 0.001), "k": k})
		_launch(k, id, hand, at, vel, ledger.parcel(k), "throw")
		return
	# no throw: back into the pool if the hand is in it, else it pours out (a puddle below the hand)
	if _pool_check(id, hand, at) == "":
		var g: float = ledger.parcel_to_pool(k, id)
		stats.returned += 1; _clog({"ev": "returned", "id": id, "hand": hand, "u": snappedf(g, 0.001)})
		_send_pool(id)
		if ledger.parcels.has(k): _splash(k, {"pos": at, "vel": Vector3.ZERO, "owner": id}, at)   # (overflow of a full pool)
	else:
		_splash(k, {"pos": at, "vel": Vector3.ZERO, "owner": id}, at)

func _send_palm(id: int, hand: int, k: int, u: float) -> void:
	_apply_palm(id, hand, k, u)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _palm_down.rpc_id(other, id, hand, k, u)

@rpc("authority", "reliable")
func _palm_down(id: int, hand: int, k: int, u: float) -> void:
	if Net.is_server: return
	_apply_palm(id, hand, k, u)

func _apply_palm(id: int, hand: int, k: int, u: float) -> void:
	var key := "%d:%d" % [id, hand]
	if u <= W.EPS:
		var e = palms.get(key)
		if e != null and is_instance_valid(e.get("mi")): (e.mi as Node).queue_free()
		palms.erase(key)
	else: palms[key] = {"k": k, "u": u, "mi": palms.get(key, {}).get("mi")}
	_clog({"ev": "palm", "id": id, "hand": hand, "u": snappedf(u, 0.001)})

## a parcel the server has made: fly it here + tell everyone
func _launch(k: int, id: int, hand: int, at: Vector3, vel: Vector3, u: float, kind: String) -> void:
	if parcels.size() >= MAX_PARCELS:
		var old: int = parcels.keys()[0]
		_end_parcel(old, parcels[old], parcels[old].pos, "splash")
	_spawn_parcel(k, id, hand, at, vel, u, kind)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _parcel_down.rpc_id(other, k, id, hand, at, vel, u, kind)

@rpc("authority", "reliable")
func _parcel_down(k: int, id: int, hand: int, at: Vector3, vel: Vector3, u: float, kind: String) -> void:
	if Net.is_server or parcels.has(k): return
	if id == Net.powers.my_key():                            # my own: adopt the live prediction on THIS arc (same kind + hand)
		var best := 0; var bd := PRED_MATCH_M
		for pk in _pred:
			var e0: Dictionary = parcels.get(pk, {})
			if e0.is_empty() or str(e0.kind) != kind or int(e0.hand) != hand: continue
			var off := (e0.pos as Vector3).distance_to(W.arc_pos(at, vel, float(e0.t)))
			if off <= bd: bd = off; best = int(pk)
		if best != 0:
			var e: Dictionary = parcels[best]
			parcels.erase(best); _pred.erase(best)
			e.erase("pred"); e.u = u; e.kind = kind
			parcels[k] = e
			stats.adopted += 1; _clog({"ev": "adopted", "k": k, "pred": best, "kind": kind, "off": snappedf(bd, 0.001)})
			return
	stats.parcels_drawn += 1; _clog({"ev": "parcel_drawn", "k": k, "id": id, "kind": kind, "u": snappedf(u, 0.001), "lead": snappedf(BC.lead_s(), 0.001)})
	_spawn_parcel(k, id, hand, at, vel, u, kind)
	_lead(parcels[k])

## (powers8d-1121, DK-8D-0) a parcel message is one transit old when it lands: draw the parcel where the SERVER's is now — the
## same arc (W.arc_step), advanced by the one-way latency (BC.lead_s). p0/v0 stay the launch (the arc is the same arc).
func _lead(b: Dictionary) -> void:
	var lead := BC.lead_s()
	if lead <= 0.0 or b.is_empty(): return
	var st: Array = W.arc_step(b.pos, b.vel, lead)
	b.travel = float(b.travel) + (st[0] as Vector3).distance_to(b.pos)
	b.pos = st[0]; b.vel = st[1]; b.t = float(b.t) + lead
	if is_instance_valid(b.get("mi")): (b.mi as Node3D).global_position = b.pos

func _spawn_parcel(k: int, id: int, hand: int, at: Vector3, vel: Vector3, u: float, kind: String) -> void:
	sfx("dump" if kind == "dump" else "shot", at)                 # (W9) every peer hears a shot/throw leave (my own: at once, predicted)
	parcels[k] = {"owner": id, "hand": hand, "pos": at, "vel": vel, "u": u, "u0": u, "t": 0.0, "travel": 0.0, "kind": kind, "p0": at, "v0": vel,
		"mi": _parcel_look(at, u, kind)}

## the parcels' flight (everyone: the same arc — water_power.arc_step); the SERVER sweeps for hits and ends them
func _fly_parcels(delta: float) -> void:
	var auth := _auth()
	var space: PhysicsDirectSpaceState3D = get_viewport().world_3d.direct_space_state if get_viewport() and get_viewport().world_3d else null
	for k in parcels.keys():
		var b: Dictionary = parcels.get(k, {})
		if b.is_empty(): continue
		if b.has("held"):                                              # (8B) caught (BACK) / held (HOLD): it rides the catcher
			b.erase("w_last")                                            # (projsync) its wall clock restarts when it flies again
			if auth: _held_parcel_tick(k, b, delta)
			elif is_instance_valid(b.get("mi")): (b.mi as Node3D).global_position = b.pos
			continue
		if auth and not _w_armed.is_empty() and _w_armed_take(k, b): continue   # (powers8d) an ARMED back / hold takes it
		var wdt := BC.wall_dt(b, delta, auth)                         # (projsync DK-9) a remote parcel flies on the WALL clock
		b.t = float(b.t) + wdt                                        # (fix9a5) ONE clock: age + arc together — a PREDICTED parcel is
		var st: Array = W.arc_step(b.pos, b.vel, wdt)                 #   adopted by pos vs arc_pos(at, vel, t); split clocks ⇒ M5 red under load
		var step: Vector3 = (st[0] as Vector3) - (b.pos as Vector3)
		if auth:
			if float(b.t) > W.PARCEL_MAX_S or (b.pos as Vector3).y < -200.0: _end_parcel(k, b, b.pos, "lost"); continue
			var r := W.parcel_radius(float(b.u))
			if float(b.travel) + step.length() > W.PARCEL_ARM_M and _fire_hit(k, b, step, r):   # (W6) fire first
				if not parcels.has(k): continue                          # all of it went to steam
				r = W.parcel_radius(float(b.u))
			if space != null and float(b.travel) + step.length() > W.PARCEL_ARM_M:
				var who = _player_hit(b, step, r)
				if who != null:
					_hit_player(k, b, who); continue
				var hit = PGuard.sweep(space, b.pos, step, r, PARCEL_MASK, _owner_rids(int(b.owner)))
				if hit != null:
					b.pos = hit; _hit_world(k, b, space); continue
			elif space != null:                                          # (7A CLASS GUARD) inside the arm zone a WALL still stops it
				var wh = PGuard.wall_hit(space, b.pos, step, r, _owner_rids(int(b.owner)))
				if wh != null:
					b.pos = wh; _hit_world(k, b, space); continue
		elif b.get("pred", false) and float(b.t) > PRED_TTL_S:       # never confirmed (refused / lost): it vanishes
			_pred.erase(k); stats.pred_dropped += 1; _clog({"ev": "pred_dropped", "k": k}); _drop_parcel_look(k); continue
		elif float(b.t) > W.PARCEL_MAX_S + 2.0: _drop_parcel_look(k); continue
		b.pos = st[0]; b.vel = st[1]; b.travel = float(b.travel) + step.length()
		if is_instance_valid(b.get("mi")): (b.mi as Node3D).global_position = b.pos

## (6C water W6) a parcel meets FIRE in this step — a flying fireball, a held one, a burning fist (extinguish.gd). The fire
## TAKES what it still needs (that water becomes STEAM: ledger.parcel_consume); Q9: what is left goes ON along the arc and
## splashes where it lands. Each target once per parcel. → true if it touched one (the parcel may now be gone)
func _fire_hit(k: int, b: Dictionary, step: Vector3, r: float) -> bool:
	var ext = Net.powers.get("ext") if Net.powers else null
	if ext == null: return false
	if not b.has("doused"): b.doused = {}
	var tg = ext.first_on(b.pos, step, r, int(b.owner), b.doused)
	if tg == null: return false
	b.doused[tg.key] = true
	var used: float = ext.douse(tg, float(b.u), "water:%d" % k, CE.water_how(str(b.get("kind", ""))))   # (fb8b-cross DK-D8-45/46)
	stats.fire_hits = int(stats.get("fire_hits", 0)) + 1
	_clog({"ev": "fire_hit", "k": k, "target": tg.key, "kind": tg.kind, "u": snappedf(float(b.u), 0.001), "used": snappedf(used, 0.001)})
	if used <= W.EPS: return true
	ledger.parcel_consume(k, used)                                     # the steam sink (plan: reacting volume → steam)
	b.u = ledger.parcel(k)
	if float(b.u) <= W.EPS:
		_end_parcel(k, b, tg.hit, "steam")
	else:
		stats.went_on = int(stats.get("went_on", 0)) + 1
		_clog({"ev": "went_on", "k": k, "u": snappedf(float(b.u), 0.001)})
		if is_instance_valid(b.get("mi")): (b.mi as Node3D).scale = Vector3.ONE * pow(maxf(float(b.u), 0.05), 1.0 / 3.0) / pow(maxf(float(b.get("u0", b.u)), 0.05), 1.0 / 3.0)
	return true

## the players (not the shooter) whose head→feet segment the parcel passes within PLAYER_HIT_R + r of this step: {id, at} | null
func _player_hit(b: Dictionary, step: Vector3, r: float):
	if not Net.online() and test_heads.is_empty(): return null
	var a: Vector3 = b.pos; var e: Vector3 = a + step
	var heads := {}
	if Net.online():
		for id in Net.names: heads[id] = Net._remote_head(id) if id != Net.powers.my_key() else (_my_frame.get("head", Vector3.INF) as Vector3)
	for id in test_heads: heads[id] = test_heads[id]                # (8B) tests: extra players (offline too)
	for id in heads:
		if int(id) == int(b.owner): continue
		var head: Vector3 = heads[id]
		if not head.is_finite(): continue
		var feet := head - Vector3(0, 1.5, 0)
		var pts := Geometry3D.get_closest_points_between_segments(a, e, head, feet)
		if (pts[0] as Vector3).distance_to(pts[1]) <= PLAYER_HIT_R + r: return {"id": int(id), "at": pts[0]}
	return null

## a parcel hits a player: real momentum → their Δv (water_power.player_knock), the hit event, its damage (per u, _parcel_dmg), then it splashes
func _hit_player(k: int, b: Dictionary, who: Dictionary) -> void:
	var id := int(who.id)
	var u := float(b.u)
	var dv: Vector3 = W.player_knock(u, b.vel)
	stats.hits += 1
	water_hit({"kind": "water", "by": int(b.owner), "to": id, "u": snappedf(u, 0.001), "speed": snappedf((b.vel as Vector3).length(), 0.01), "dv": dv})
	_parcel_dmg(k, b, id, who.at)                                     # (Zeke 11-20 16:1x) EVERY parcel: per unit of water
	if dv != Vector3.ZERO:
		if Net.online() and id != Net.powers.my_key(): _knock_down.rpc_id(id, dv)
		else: _knock_apply(dv)
	douse_player(id, "parcel:%d" % k)                                  # (fb8a_dmg_1119) water puts a BURNING player out
	b.pos = who.at
	_end_parcel(k, b, who.at, "splash")

## (fb8a_dmg_1119, Zeke 11-19 "the ONLY way to stop burning = GET WET") any water cast reaching a player puts their BURNING
## out — server only (fire_casts owns the burn). Wired: a parcel hit (water punch / scoop-throw / dump), a parcel ending within
## FB.SPLASH_WET_R of a body (incl. the thrower's own — a self-pour), a jet's stream reaching a player. Open water: fire_casts.
func douse_player(id: int, src: String) -> bool:
	if not _auth(): return false
	var fc = Net.powers.get("fire") if Net.powers else null
	if fc == null or not fc.has_method("extinguish_player"): return false
	return fc.extinguish_player(id, src)

## a parcel ended at `at`: every burning player whose body capsule is within SPLASH_WET_R of it gets wet
func _splash_wets(at: Vector3, src: String) -> void:
	var fc = Net.powers.get("fire") if Net.powers else null
	if not _auth() or fc == null or not at.is_finite() or (fc.get("burns") as Dictionary).is_empty(): return
	var heads: Dictionary = fc._player_heads()
	for id in (fc.burns as Dictionary).keys():
		var hd: Vector3 = heads.get(id, Vector3.INF)
		if hd.is_finite() and FB.body_dist(at, hd) <= FB.BODY_R + FB.SPLASH_WET_R: douse_player(int(id), src)

## the hit event log (the HP damage itself is _parcel_dmg → damage.gd) — DMG_WIRE off ⇒ only logged
func water_hit(e: Dictionary) -> void:
	hit_log.append(e); if hit_log.size() > 64: hit_log.pop_front()
	_clog({"ev": "water_hit", "to": e.to, "u": e.u})
	print("[water] hit: %d by %d, %.2f u at %.1f m/s, dv %s" % [int(e.to), int(e.by), float(e.u), float(e.speed), str(e.dv)])
	if DMG_WIRE and Net.has_method("damage_event"): Net.damage_event(e)

@rpc("authority", "reliable")
func _knock_down(v: Vector3) -> void:
	if v.is_finite(): _knock_apply(v.limit_length(W.KNOCK_CAP_MPS))

## the same three body kinds fire's knock handles (fire_casts._knock_apply)
func _knock_apply(v: Vector3) -> void:
	var p = Net.world.player if Net.world else null
	knocked += 1; stats.knocked += 1
	if p == null: return
	if "_knock_v" in p: p._knock_v += v; p._stay_after_knock = true
	elif p is CharacterBody3D: p.velocity += v
	elif p.get("body") != null and "velocity" in p.body: p.body.velocity += v

## a parcel hits the world / a prop: a loose prop takes the parcel's momentum at the hit point, then it splashes
func _hit_world(k: int, b: Dictionary, space: PhysicsDirectSpaceState3D) -> void:
	var r := W.parcel_radius(float(b.u)) + 0.04
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = r
	q.shape = sp; q.transform = Transform3D(Basis(), b.pos); q.collision_mask = 1 << 2
	for h in space.intersect_shape(q, 4):
		var body = h.collider
		if body is RigidBody3D and Fire.has_method("power_water") and Fire.is_burning(body):   # (W6, Q12) a burning prop takes its share → steam
			var used: float = Fire.power_water(body, float(b.u), "water:%d" % k)
			if used > W.EPS:
				ledger.parcel_consume(k, used)
				_clog({"ev": "prop_doused", "k": k, "prop": str(body.get("prop_id")), "used": snappedf(used, 0.001), "out": not Fire.is_burning(body)})
				var ext = Net.powers.get("ext")
				if ext: ext.steam(b.pos, clampf(used, 0.5, 4.0), "o:" + str(body.get("prop_id")))
		if body is RigidBody3D and not body.freeze:
			var j: Vector3 = W.momentum(float(b.u), b.vel)
			PhysSafe.impulse_at(body, j, (b.pos as Vector3) - body.global_position, "water_casts.gd:_hit_world")
			stats.prop_hits += 1
			_clog({"ev": "prop_hit", "k": k, "prop": str(body.get("prop_id")), "j": snappedf(j.length(), 0.01)})
			break
	_end_parcel(k, b, b.pos, "splash")

## a parcel ends ONCE (erase first): splash → its water becomes a puddle on the ground below (reclaimable), or lost
func _end_parcel(k: int, b: Dictionary, at: Vector3, kind: String) -> void:
	parcels.erase(k)
	if kind == "lost":
		stats.lost += 1; ledger.parcel_lost(k)
		_clog({"ev": "parcel_lost", "k": k})
	elif ledger.parcel(k) <= W.EPS:                                    # (W6) all of it went to steam: nothing to splash
		stats.steamed = int(stats.get("steamed", 0)) + 1
		_clog({"ev": "parcel_steamed", "k": k})
	else: _splash(k, b, at)
	_finish_parcel(k, b, at, kind)

## the splash: the parcel's water (all of it — W6 will take a fire's share first) into a puddle on the ground below `at`
func _splash(k: int, b: Dictionary, at: Vector3) -> void:
	parcels.erase(k)
	_splash_wets(at, "splash:%d" % k)                                  # (fb8a_dmg_1119) incl. the thrower: pour it over yourself
	var ground = _ground_below(at)
	var u: float = ledger.parcel(k)
	if ground == null:
		ledger.parcel_lost(k); stats.lost += 1; _clog({"ev": "parcel_lost", "k": k}); return
	var pid: int = ledger.parcel_to_puddle(k, ground)
	stats.splashes += 1
	_clog({"ev": "splash", "k": k, "pid": pid, "u": snappedf(u, 0.001), "at": ground})
	if pid > 0: _send_puddle(pid)

func _ground_below(at: Vector3):
	var vp := get_viewport()
	if vp == null or vp.world_3d == null: return at
	return ground_below_in(vp.world_3d.direct_space_state, at)

## (int6c-1114, mp6c's capsule class) the ground under a splash: Layers.world_ray, so a parcel that lands ON a player never
## leaves its puddle on top of his server capsule (WORLD layer) at head height — it falls to the floor under him
static func ground_below_in(space: PhysicsDirectSpaceState3D, at: Vector3):
	var h := Layers.world_ray(space, at + Vector3(0, 0.1, 0), at + Vector3(0, -60.0, 0))
	if h.is_empty(): return null
	return (h.position as Vector3) + Vector3(0, 0.005, 0)

func _finish_parcel(k: int, b: Dictionary, at: Vector3, kind: String) -> void:
	if is_instance_valid(b.get("mi")): (b.mi as Node).queue_free()
	_splash_look(at, float(b.get("u", 1.0)), kind)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _parcel_end.rpc_id(other, k, at, kind)

@rpc("authority", "reliable")
func _parcel_end(k: int, at: Vector3, kind: String) -> void:
	if Net.is_server: return
	var b: Dictionary = parcels.get(k, {})
	stats.parcel_ends += 1; _clog({"ev": "parcel_end", "k": k, "kind": kind})
	parcels.erase(k)
	if is_instance_valid(b.get("mi")): (b.mi as Node).queue_free()
	_splash_look(at, float(b.get("u", 1.0)), kind)

func _drop_parcel_look(k: int) -> void:
	var b: Dictionary = parcels.get(k, {})
	parcels.erase(k)
	if is_instance_valid(b.get("mi")): (b.mi as Node).queue_free()

@rpc("any_peer", "reliable")
func _gen_up(hand: int) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_gen(id, hand)

@rpc("any_peer", "reliable")
func _draw_up(hand: int, src: int, at: Vector3) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast"): return
	_server_draw(id, hand, src, at)

@rpc("any_peer", "reliable")
func _draw_lq_up(hand: int, lid: String) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "cast") or lid.length() > 64: return
	_server_draw_lq(id, hand, lid)

## a container draw: up to DRAW_U (and the room left in the pool) out of it, through Water (its volume syncs as always);
## the ledger books what came out as water from OUTSIDE (drawn_open) — containers keep their own books in Water
func _server_draw_lq(id: int, hand: int, lid: String) -> void:
	var why := refusal(id, hand)
	var lq = Water._by_id(lid) if why == "" else null
	if why == "" and (lq == null or not (lq is Node3D) or not lq.is_inside_tree()): why = "no such container"
	if why == "" and lq.get("sealed"): why = "sealed"
	if why == "":
		var hp = _head_of(id)
		if hp == null: why = "no pose yet"
		elif (hp as Vector3).distance_to(lq.global_position) > W.DRAW_RANGE_M + W.DRAW_SLACK_M: why = "out of reach (%.1f m)" % (hp as Vector3).distance_to(lq.global_position)
	var m3_per_u := W.LITRES_PER_U * 0.001
	var want := 0.0
	if why == "":
		want = minf(W.SUCK_U if hand == W.SUCK_HAND else W.DRAW_U, ledger.room(id)) * m3_per_u
		if not lq.infinite: want = minf(want, float(lq.volume))
		if want <= 1e-7: why = "empty"
	if why == "" and not ledger.pace_ok(id, hand, _now()): why = "too fast"
	if why != "": _refuse(id, hand, "draw", why); return
	var v0: float = float(lq.volume)
	Water.transfer(lq, null, want)
	var moved: float = want if lq.infinite else v0 - float(lq.volume)
	var g: float = ledger.draw_open(id, moved / m3_per_u)
	stats.draw += 1; _clog({"ev": "granted", "kind": "draw", "id": id, "hand": hand, "src": -2, "lid": lid, "u": g})
	if hand == W.SUCK_HAND: stats.sucks = int(stats.get("sucks", 0)) + 1
	_send_pool(id)
	_send_draw_fx(id, (lq as Node3D).global_position, g)          # (7A) the glass/cup drains visibly (Water syncs its level) + the stream

## why the server says no to a make/draw from player id (shared checks), "" = ok
func refusal(id: int, hand: int) -> String:
	if Net.powers and Net.powers.cast_lock(id) != "": return Net.powers.cast_lock(id)   # (d7a-calibcast-1115) no casting while calibrating
	if hand < 0 or hand > W.SUCK_HAND: return "bad hand"          # (7A) 2 = the two-hand suck (draws only — gen/scoop check below)
	if Net.online() and not Net.names.has(id): return "unknown sender"
	var has: String = Net.powers.mine() if (not Net.online() or id == Net.powers.my_key()) else Net.powers.power_of(id)
	if has != "water": return "doesn't have water"
	if ledger.full(id): return "pool full"
	return ""

func _refuse(id: int, hand: int, kind: String, why: String) -> void:
	stats.refused += 1; _clog({"ev": "refused", "id": id, "hand": hand, "kind": kind, "why": why})
	var k := "%d:%s" % [id, why]; var now := Time.get_ticks_msec()
	if now - int(_ref_said.get(k, -100000)) >= 5000:
		_ref_said[k] = now
		if _ref_said.size() > 256: _ref_said.clear()
		print("[water] %s from %d refused: %s" % [kind, id, why])

func _server_gen(id: int, hand: int) -> void:
	var why := refusal(id, hand) if hand <= 1 else "bad hand"
	if why == "" and not ledger.pace_ok(id, hand, _now()): why = "too fast"
	if why != "": _refuse(id, hand, "gen", why); return
	var g: float = ledger.generate(id, W.GEN_U)
	stats.gen += 1; _clog({"ev": "granted", "kind": "gen", "id": id, "hand": hand, "u": g})
	_send_pool(id)

## the head position the server last saw for player id (null = none yet). Offline/me: my rig's frame.
## (fix6c, mp/steammp H1/H2) the collision bodies of player id on THIS peer that sit on layer 1 (another player's capsule) — [] for
## my own (my body isn't on layer 1) or a player I don't draw
## (7A, Zeke 20:56 "the shot splats into a puddle right in front of my eyes") the shooter's OWN collision bodies — his server
## capsule (WORLD layer on a dedicated server), and offline/me my player body + hand bodies — which a shot must fly through
func _owner_rids(id: int) -> Array[RID]:
	var out: Array[RID] = []
	for r in _body_rids(id): out.append(r)
	if not Net.online() or id == Net.powers.my_key(): out.append_array(PGuard.my_body_rids())
	return out

func _body_rids(id: int) -> Array:
	if not Net.online() or id == Net.powers.my_key(): return []
	var r = Net._remotes.get(id)
	if r == null or not is_instance_valid(r): return []
	var b = r.get("_body")
	return [(b as CollisionObject3D).get_rid()] if b != null and is_instance_valid(b) else []

func _head_of(id: int):
	if not Net.online() or id == Net.powers.my_key():
		return _my_frame.get("head")
	var r = Net._remotes.get(id)
	if r == null: return null
	return r._buf.back()[1].origin if not r._buf.is_empty() else r._head.global_position

func _server_draw(id: int, hand: int, src: int, at: Vector3) -> void:
	var why := refusal(id, hand)
	if why == "" and not at.is_finite(): why = "bad numbers"
	if why == "":
		var hp = _head_of(id)
		if hp == null: why = "no pose yet"
		elif (hp as Vector3).distance_to(at) > W.DRAW_RANGE_M + W.DRAW_SLACK_M: why = "out of reach (%.1f m)" % (hp as Vector3).distance_to(at)
	var spill := {}
	if why == "" and src == SPILL_SRC:                                # (7A) a spill puddle: the server's OWN copy must be there
		var sp = Water.get("puddles") if Water else null
		spill = sp.nearest(at, W.PUDDLE_NEAR_M) if sp != null and is_instance_valid(sp) else {}
		if spill.is_empty(): why = "no spill there"
	if why == "" and src != SPILL_SRC:
		if src < 0:
			var surf: float = Water.surface_at(at)
			if is_nan(surf) or absf(surf - at.y) > W.OPEN_SURF_M: why = "no water there"
		elif not ledger.puddles.has(src): why = "no such puddle"
		elif (ledger.puddles[src].at as Vector3).distance_to(at) > W.PUDDLE_NEAR_M: why = "not on that puddle"
	if why == "" and not ledger.pace_ok(id, hand, _now()): why = "too fast"
	if why != "": _refuse(id, hand, "draw", why); return
	var amt: float = W.SUCK_U if hand == W.SUCK_HAND else W.DRAW_U
	var from: Vector3 = (ledger.puddles[src].at as Vector3) if src >= 0 and ledger.puddles.has(src) else at
	if src == SPILL_SRC:                                           # its volume comes OUT of the spill (conserved: it shrinks)
		amt = Water.puddles.take(spill, minf(amt, ledger.room(id)) * W.LITRES_PER_U * 0.001) / (W.LITRES_PER_U * 0.001)
		from = spill.at
	var g: float = ledger.draw_open(id, amt) if src < 0 else ledger.draw_puddle(id, src, amt)
	stats.draw += 1; _clog({"ev": "granted", "kind": "draw", "id": id, "hand": hand, "src": src, "u": g})
	if hand == W.SUCK_HAND: stats.sucks = int(stats.get("sucks", 0)) + 1
	_send_pool(id)
	if src >= 0: _send_puddle(src)
	_send_draw_fx(id, from, g)

## server (6C ice W7): a melted ice pillar leaves a puddle of its water (free ice ⇒ new water, ledger "ice")
## (7A, Zeke 21:18: "PUDDLES FLOAT IN THE AIR … melt water from a raised trail must fall and land") the melt lands on the
## GROUND below `at` (the same Layers.world_ray splash rule — never on a player's capsule), else it evaporates in the air
## (no ground within 60 m: booked as dried). `fast` = skate-trail water: it dries FAST (water_ledger.mark_fast).
var melt_fell := 0                     ## (tests) melt puddles that fell from where the ice was to the ground under it
func melt_puddle(at: Vector3, u: float, fast := false) -> int:
	if not _auth(): return -1
	var ground = _ground_below(at)
	if ground == null: ledger.tot.ice += u; ledger.tot.dried += u; stats.dried += 1; return -1
	if (ground as Vector3).y < at.y - 0.3:
		melt_fell += 1
		if not _headless: _drip_look(at, ground)
	var pid: int = ledger.ice_to_puddle(ground, u, fast)
	if pid > 0: _send_puddle(pid)
	return pid

## a few drops falling from the melting ice to where its puddle lands (looks only)
func _drip_look(from: Vector3, to: Vector3) -> void:
	var sm := SphereMesh.new(); sm.radius = 0.025; sm.height = 0.06; sm.radial_segments = 6; sm.rings = 3
	var fall := sqrt(2.0 * maxf(from.y - to.y, 0.01) / 9.8)
	for i in 4:
		var mi := MeshInstance3D.new(); mi.mesh = sm; mi.material_override = _material()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi); var o := Vector3(randf_range(-0.2, 0.2), 0, randf_range(-0.2, 0.2)); mi.global_position = from + o
		var tw := mi.create_tween(); tw.tween_interval(0.12 * i)
		tw.tween_property(mi, "global_position", to + o, fall).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(mi.queue_free)

## server tick: a puddle a fast-moving player passes over (a skater) dries fast
func _skated_over() -> void:
	if ledger.puddles.is_empty(): return
	var who := []
	if not Net.online(): who.append([_my_frame.get("head", Vector3.INF), _my_body_v])
	else:
		for id in Net.names:
			var h = _head_of(int(id))
			if h != null: who.append([h, _player_vel(int(id))])
	for w in who:
		if not (w[0] as Vector3).is_finite() or (w[1] as Vector3).length() < W.SKATE_OVER_MPS: continue
		var feet: Vector3 = (w[0] as Vector3) - Vector3(0, 1.6, 0)
		for pid in ledger.puddles:
			var pa: Vector3 = ledger.puddles[pid].at
			if Vector2(pa.x - feet.x, pa.z - feet.z).length() <= W.SKATE_OVER_M and absf(pa.y - feet.y) <= 1.0: ledger.mark_fast(int(pid))

## server: water leaves a pool onto the ground (W2 parcels / spills; a leaver) — and everyone hears about it
func spill_pool(id: int, u: float, at: Vector3) -> int:
	if not _auth(): return -1
	var pid: int = ledger.pool_to_puddle(id, u, at)
	_send_pool(id)
	if pid > 0: _send_puddle(pid)
	return pid

func _send_pool(id: int) -> void:
	var u: float = ledger.pool(id)
	_apply_pool(id, u)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _pool_down.rpc_id(other, id, u)

func _send_puddle(pid: int) -> void:
	while not ledger.dropped.is_empty():                       # (7A perf) puddles the cap dropped: tell everyone they are gone
		var gone := int(ledger.dropped.pop_front())
		if gone != pid and not ledger.puddles.has(gone): _send_puddle(gone)
	var p = ledger.puddles.get(pid)
	var at: Vector3 = p.at if p != null else Vector3.ZERO
	var u: float = float(p.u) if p != null else 0.0
	_apply_puddle(pid, at, u)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _puddle_down.rpc_id(other, pid, at, u)

@rpc("authority", "reliable")
func _pool_down(id: int, u: float) -> void:
	if Net.is_server: return
	_apply_pool(id, u)

@rpc("authority", "reliable")
func _puddle_down(pid: int, at: Vector3, u: float) -> void:
	if Net.is_server: return
	_apply_puddle(pid, at, u)

func _apply_pool(id: int, u: float) -> void:
	stats.pool_msgs += 1
	if u > float(pools.get(id, 0.0)) + W.EPS:                       # (W9) the pool GREW (make / draw): a bubble at its owner
		var hd: Vector3 = (_my_frame.get("head", Vector3.INF) as Vector3) if id == Net.powers.my_key() else Net._remote_head(id)
		if hd.is_finite(): sfx("make", hd + Vector3(0, -0.35, 0))
	if u <= W.EPS: pools.erase(id)
	else: pools[id] = u
	_clog({"ev": "pool", "id": id, "u": snappedf(u, 0.001)})

func _apply_puddle(pid: int, at: Vector3, u: float) -> void:
	stats.puddle_msgs += 1
	if u <= W.EPS:
		puddles.erase(pid)
		var mi = _pud_looks.get(pid)
		if mi and is_instance_valid(mi): mi.queue_free()
		_pud_looks.erase(pid)
	else:
		puddles[pid] = {"at": at, "u": u}
		# (7A perf, CLASS GUARD) a client never holds more puddle looks than the server's cap (+ slack for messages in flight):
		# whatever the server forgot to report, the oldest go — a missed message can never pile up looks for a whole session
		while puddles.size() > W.PUDDLE_MAX + CLIENT_PUDDLE_SLACK:
			var old = puddles.keys()[0]
			puddles.erase(old); stats.puddles_trimmed = int(stats.get("puddles_trimmed", 0)) + 1
			var om = _pud_looks.get(old)
			if om and is_instance_valid(om): om.queue_free()
			_pud_looks.erase(old)
	_clog({"ev": "puddle", "pid": pid, "u": snappedf(u, 0.001)})

## a late joiner: every pool + puddle right now (Net's send_all_to → Powers.send_all_to)
func send_all_to(peer: int) -> void:
	for id in ledger.pools: _pool_down.rpc_id(peer, int(id), float(ledger.pools[id]))
	for pid in ledger.puddles: _puddle_down.rpc_id(peer, int(pid), ledger.puddles[pid].at, float(ledger.puddles[pid].u))
	for key in palms: _palm_down.rpc_id(peer, int(str(key).get_slice(":", 0)), int(str(key).get_slice(":", 1)), int(palms[key].k), float(palms[key].u))

## a player left (Powers.peer_gone): the server spills their pool where it last saw them, else books it as gone
func peer_gone(id: int) -> void:
	if links.has(id):                                        # (int8b-1120) a LINKED partner leaves: the co-op link goes with them NOW
		var mate := int(links[id]); links.erase(id)          #   (not a coop tick later: a whole punch in between took their book)
		if int(links.get(mate, -1)) == id: links.erase(mate)
	jets_gone(id)                                            # (W3) their streams stop
	for h in 2:                                              # (W2) a scoop in their hand pours out where they were
		var pk: Dictionary = palms.get("%d:%d" % [id, h], {})
		if pk.is_empty(): continue
		if _auth() and ledger.parcels.has(int(pk.k)):
			var hp0 = _head_of(id)
			_send_palm(id, h, int(pk.k), 0.0)
			if hp0 != null: _splash(int(pk.k), {}, hp0)
			else: ledger.parcel_lost(int(pk.k))
		else: _apply_palm(id, h, int(pk.k), 0.0)
	if _auth() and ledger.pool(id) > W.EPS:
		var hp = _head_of(id)
		if hp != null: spill_pool(id, ledger.pool(id), (hp as Vector3) + Vector3(0, -1.6, 0))
	if _auth():
		ledger.remove_player(id)
		_send_pool(id)
	pools.erase(id)
	var mi = _looks.get(id)
	if mi and is_instance_valid(mi): mi.queue_free()
	_looks.erase(id)

func _physics_process(delta: float) -> void:
	if not parcels.is_empty(): _fly_parcels(delta)
	if not jets.is_empty() or _my_jets != [null, null] or not _jet_wind.is_empty(): _jets_tick(delta)   # (W3) water jets
	if _auth():
		_coop_acc += delta
		if _coop_acc >= WB.COOP_CHECK_S: _coop_acc = 0.0; _coop_tick()   # (8B DK-D8-33)
		_tick_t += delta
		if _tick_t >= TICK_S:
			var dt := _tick_t; _tick_t = 0.0
			_skated_over()                                            # (7A) skated-over puddles dry fast
			for pid in ledger.tick(dt):
				if not ledger.puddles.has(pid): stats.dried += 1
				_send_puddle(pid)
	if not _headless: _draw_looks(); _draw_palms()
	if not jets.is_empty() or not _jet_loops.is_empty(): _jet_sounds()   # (W9)

# ---------------------------------------------------------------- looks (clients only)
func _material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.albedo_color = POOL_COLOR
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.roughness = 0.05; _mat.metallic_specular = 0.9
		_mat.cull_mode = BaseMaterial3D.CULL_BACK
	return _mat

func _look(d: Dictionary, k, mesh: Mesh) -> MeshInstance3D:
	var mi = d.get(k)
	if mi == null or not is_instance_valid(mi):
		mi = MeshInstance3D.new(); mi.mesh = mesh; mi.material_override = _material()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi); d[k] = mi
	return mi

## (7A §4) THE FLOATING POOL LOOK — Zeke 22:28/22:38: it must look FLOWY (morphs + lags like water moving through the air when
## you turn, JIGGLES on a fast head turn) and REACT WHEN ANY HAND PASSES THROUGH IT (anyone's hand, no power needed, synced in
## MP) with ripples + slosh sounds. The drawn blob follows the true centre (pool_centre_view, head-anchored incl. pitch) on a
## spring (water_power.slosh_step): it trails + overshoots, stretched along its lag; the water_blob shader wobbles with that
## lag and rings a ripple wherever a hand crossed its surface. "Synced in MP" by construction: every peer has every pool's
## head pose and every player's hand poses, so each peer derives the same ripples locally — no new network traffic.
var _slosh := {}                       ## player id -> {p, v} (the drawn blob's spring)
var _blob_in := {}                     ## "id:handkey" -> was that hand inside that pool last frame
var ripples := 0                       ## (tests/probe) ripples rung, all pools
var _rip_i := {}                       ## id -> next ripple slot 0..3
const RIPPLE_SFX_GAP_S := 0.25
var _rip_sfx_t := {}

var _blob_m: SphereMesh
func _blob_mesh() -> SphereMesh:                                  # ONE shared mesh (_draw_looks asks every tick: no per-tick churn)
	if _blob_m == null:
		_blob_m = SphereMesh.new(); _blob_m.radius = 0.5; _blob_m.height = 1.0; _blob_m.radial_segments = 24; _blob_m.rings = 12
	return _blob_m

func _blob_mat(wob := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = BlobShader
	m.set_shader_parameter("tint", POOL_COLOR); m.set_shader_parameter("wobble", wob)
	return m

func _pool_frame(id: int):
	var me: int = Net.powers.my_key()
	if id == me:
		if _my_frame.is_empty() or Net.powers.mine() != "water": return null
		return [_my_frame.head, _my_frame.fwd]
	var r = Net._remotes.get(id) if Net.online() else null
	if r == null or Net.powers.power_of(id) != "water": return null
	var hb: Transform3D = r._buf.back()[1] if not r._buf.is_empty() else r._head.global_transform
	return [hb.origin, -hb.basis.z]

## every hand on this peer that can touch a pool: mine + every remote player's (pose stream) — "anyone's hand"
func _all_hands() -> Array:
	var out := []
	for h in 2: if _my_hands[h] != null and (_my_hands[h] as Vector3).is_finite(): out.append(["me:%d" % h, _my_hands[h]])
	if Net.online():
		for id in Net._remotes:
			var r = Net._remotes[id]
			if r == null or not is_instance_valid(r) or r._buf.is_empty(): continue
			for h in 2: out.append(["%d:%d" % [int(id), h], (r._buf.back()[2 + h] as Transform3D).origin])
	return out

func _draw_looks() -> void:
	var dt := get_physics_process_delta_time() if is_inside_tree() else 1.0 / 90.0
	var t_now := _now()
	var hands := _all_hands()
	for id in pools.keys():
		var fr = _pool_frame(int(id))
		if fr == null: _hide(_looks, id); _slosh.erase(id); continue
		var u := float(pools[id])
		var target: Vector3 = W.pool_centre_view(fr[0], fr[1], u)
		var sl: Dictionary = _slosh.get(id, W.slosh_new(target))
		W.slosh_step(sl, target, maxf(dt, 1e-3)); _slosh[id] = sl
		var mi := _look(_looks, id, _blob_mesh())
		if not (mi.material_override is ShaderMaterial): mi.material_override = _blob_mat()
		var rr := maxf(W.pool_radius(u), 0.005)
		var lagv: Vector3 = sl.v
		var st := W.slosh_stretch(lagv)
		var b := Basis()
		if lagv.length() > 0.05:                                       # stretch along the lag, thinner across (volume kept)
			var y := lagv.normalized(); var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
			b = Basis(x, y, x.cross(y)) * Basis.from_scale(Vector3(1.0 / sqrt(st), st, 1.0 / sqrt(st))) * Basis(x, y, x.cross(y)).transposed()
		mi.visible = true
		mi.global_transform = Transform3D(b.scaled(Vector3.ONE * rr * 2.0), sl.p)
		var sm := mi.material_override as ShaderMaterial
		sm.set_shader_parameter("wobble", clampf(lagv.length() * 0.6, 0.0, 1.0))
		var glow: bool = int(id) == Net.powers.my_key() and punch_ready
		sm.set_shader_parameter("tint", POOL_ARMED_COLOR if glow else POOL_COLOR)
		sm.set_shader_parameter("t_now", t_now)
		for hk in hands:                                               # ANY hand crossing the surface rings a ripple + a slosh
			var key := "%s>%s" % [str(id), str(hk[0])]
			var inside: bool = (hk[1] as Vector3).distance_to(sl.p) <= rr * 1.05
			if inside != bool(_blob_in.get(key, false)):
				_ripple(int(id), sm, ((hk[1] as Vector3) - (sl.p as Vector3)) / maxf(rr * 2.0, 1e-3), t_now, hk[1])
			_blob_in[key] = inside
	for id in _looks.keys(): if not pools.has(id): _hide(_looks, id); _slosh.erase(id)
	if _blob_in.size() > 256: _blob_in.clear()
	for pid in puddles:
		if _pud_m == null: _pud_m = QuadMesh.new(); _pud_m.size = Vector2.ONE; _pud_m.orientation = PlaneMesh.FACE_Y
		var mi := _look(_pud_looks, pid, _pud_m)
		if mi.material_override != _pud_mat(): mi.material_override = _pud_mat()
		var u := float(puddles[pid].u)
		var r := sqrt(u * W.LITRES_PER_U * 0.001 / (PI * FILM_LOOK))
		mi.global_position = (puddles[pid].at as Vector3) + Vector3(0, 0.004, 0)
		mi.scale = Vector3(r * 2.0, 1.0, r * 2.0)
		mi.visibility_range_end = PUDDLE_DRAW_M                      # (7A, Zeke 21:28: "far-away puddles must NEVER draw")
	for pid in _pud_looks.keys():                                  # (7A leak guard) a dried puddle's look is FREED, not hidden
		if not puddles.has(pid):
			var mi = _pud_looks[pid]
			if is_instance_valid(mi): (mi as Node).queue_free()
			_pud_looks.erase(pid)
const PUDDLE_DRAW_M := 60.0
var _pud_m: QuadMesh                   ## (7A) one shared puddle mesh (was a new CylinderMesh per puddle per tick); (lk7a) a flat quad
                                       ## cut to an irregular rim by water_surface.gdshader (a 4 mm cylinder showed a hard round wall)
var _pud_sm: ShaderMaterial
func _pud_mat() -> Material:
	if _pud_sm == null:
		if not ResourceLoader.exists("res://scripts/water_surface.gdshader"): return _material()
		_pud_sm = ShaderMaterial.new(); _pud_sm.shader = load("res://scripts/water_surface.gdshader")
		_pud_sm.set_shader_parameter("tint", Color(0.42, 0.7, 0.95, 0.55)); _pud_sm.set_shader_parameter("seed", 3.7)
		if ResourceLoader.exists("res://textures/water_calm/nor.png"):
			_pud_sm.set_shader_parameter("nor", load("res://textures/water_calm/nor.png")); _pud_sm.set_shader_parameter("has_nor", 1.0)
	return _pud_sm

func _ripple(id: int, sm: ShaderMaterial, local: Vector3, t_now: float, at: Vector3) -> void:
	var i := int(_rip_i.get(id, 0)); _rip_i[id] = (i + 1) % 4
	sm.set_shader_parameter("ripple%d" % i, Vector4(local.x, local.y, local.z, t_now))
	ripples += 1
	if t_now - float(_rip_sfx_t.get(id, -10.0)) >= RIPPLE_SFX_GAP_S:
		_rip_sfx_t[id] = t_now; sfx("slosh", at)

func _hide(d: Dictionary, k) -> void:
	var mi = d.get(k)
	if mi and is_instance_valid(mi): mi.visible = false

## {"cmd":"water_casts"} / tests: the state in plain numbers
func describe() -> Dictionary:
	var pal := {}
	for key in palms: pal[key] = snappedf(float(palms[key].u), 0.001)
	return {"pools": pools.duplicate(), "puddles": puddles.size(), "stats": stats.duplicate(), "parcels": parcels.size(), "palms": pal,
		"puddle_u": _pud_u(), "hits": hit_log.size(), "knocked": knocked,
		"ledger": {"held": snappedf(ledger.held(), 0.001), "expected": snappedf(ledger.expected(), 0.001), "balanced": ledger.balanced()}}

func _pud_u() -> Dictionary:
	var d := {}
	for pid in puddles: d[str(pid)] = snappedf(float(puddles[pid].u), 0.001)
	return d

# ---------------------------------------------------------------- (W2) looks (clients only)
func _parcel_look(at: Vector3, u: float, kind := "shot"):
	if _headless: return null
	var mi := MeshInstance3D.new(); mi.mesh = _blob_mesh(); mi.material_override = _blob_mat(0.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi); mi.global_position = at
	var r: float = W.whole_radius(u) if kind == "dump" else W.parcel_radius(u) * W.PARCEL_LOOK_K   # (7A) the whole punch IS the pool, flying
	mi.scale = Vector3.ONE * r * 2.0
	return mi

## a splash: a short-lived flattened burst of water (a placeholder look; the sounds come with the W8 polish pass)
func _splash_look(at: Vector3, u: float, kind: String) -> void:
	if kind != "lost": sfx("splash", at)                          # (W9)
	if _headless or kind == "lost": return
	var mi := MeshInstance3D.new(); mi.mesh = SphereMesh.new(); mi.material_override = _material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi); mi.global_position = at
	var r := W.parcel_radius(u) * 2.5
	mi.scale = Vector3(r, r * 0.3, r)
	var tw := create_tween()
	tw.tween_property(mi, "scale", Vector3(r * 2.2, 0.01, r * 2.2), 0.35)
	tw.tween_callback(mi.queue_free)

## a remote player's palm-out normal from his hand pose (OpenXR grip: +X out of the LEFT palm, −X out of the right — the rig's
## _palm_dir convention); ZERO = unknown (palm_ball_at falls back to UP)
func _remote_palm_out(id: int, h: int) -> Vector3:
	if not Net.online(): return Vector3.ZERO
	var r = Net._remotes.get(id)
	if r == null or r._buf.is_empty(): return Vector3.ZERO
	var b: Basis = (r._buf.back()[2 + h] as Transform3D).basis.orthonormalized()
	return b.x if h == 0 else -b.x

## the rig's render-frame lock also re-poses MY held handfuls (above my palms)
func _lock_my_palms(ats: Array, dirs: Array) -> void:
	var me: int = Net.powers.my_key()
	for h in 2:
		var e = palms.get("%d:%d" % [me, h])
		if e == null or not is_instance_valid(e.get("mi")): continue
		(e.mi as Node3D).global_position = W.palm_ball_at(ats[h], dirs[h], float(e.u))

func _draw_palms() -> void:
	var me: int = Net.powers.my_key()
	for key in palms:
		var e: Dictionary = palms[key]
		var id := int(str(key).get_slice(":", 0)); var h := int(str(key).get_slice(":", 1))
		var at = null
		if id == me: at = _my_hands[h]
		elif Net.online():
			var r = Net._remotes.get(id)
			if r != null and not r._buf.is_empty(): at = (r._buf.back()[2 + h] as Transform3D).origin
		var mi = e.get("mi")
		if mi == null or not is_instance_valid(mi):
			mi = MeshInstance3D.new(); mi.mesh = SphereMesh.new(); mi.material_override = _material()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi); e["mi"] = mi
		mi.visible = at != null
		if at != null:
			var n: Vector3 = _my_palm_dirs[h] if id == me else _remote_palm_out(id, h)
			mi.global_position = W.palm_ball_at(at, n, float(e.u))   # (7A, Zeke 20:53) ABOVE the palm, never round the hand
			mi.scale = Vector3.ONE * W.parcel_radius(float(e.u)) * W.PARCEL_LOOK_K * 2.0

# ================================================================ (W3, list: none) WATER JETS — the world side
## A jetting hand (trigger THEN grip) streams water from its palm. The CLIENT owns its own flight (power_web_vr
## _water_jet_flight: thrust + the ground-following ceiling); the SERVER owns what the stream does to the world:
##   _jet_up(hand, at, dir, n)   10 Hz while on (n = 1, or 2 = my two hands' combined stream); dir ZERO = off
## Server checks: has water · not FROZEN (status_fx) · the palm within CAST_REACH(+slack) of its head · sane numbers · n 1..2.
## Server, every JET_SEND_S: the stream reaches W.jet_reach(n) cut at the first wall (fire's jet_reach_clear); every loose prop
## in its cone the stream SEES gets a steady push (W.JET_PUSH_N, full at the palm → 0 at the reach; a prop someone else
## simulates is skipped), and each target the stream reaches is CREDITED W.JET_Q_U × hands × dt — once per tick per target,
## never per peer (plan §2.2: "a parcel is never counted twice"; W6's extinguishing reads jet_delivered). No heat, no ignition.
## Everyone: each jet (mine + the relayed) is a WIND source (wind_sources.gd — ONE wind system; fire_casts runs the push for
## every source, so this only puts/drops them) and a translucent stream look. Jets are generated water: the pool never drains.
var jets := {}                         ## everyone: "id:hand" -> {id, hand, at, dir, n, t, reach}
var jet_delivered := {}                ## server: target key ("p:<id>" a player · "o:<instance id>" a prop) -> u delivered
var _my_jets := [null, null]           ## my streams this tick: null | {at, dir, n}
var _jet_sent := [{}, {}]              ## what I last sent per hand + when
var _jet_acc := 0.0
var _jet_n := 0                        ## (W6) the credit tick count (a jet's water src per tick: "jet:id:hand:n")
var _jet_wind := {}
var _jet_looks := {}
const JET_SLACK := 1.15

## the rig, every tick: my streams (null = that hand isn't jetting). n = 2 on hand 0 = my two hands' combined stream.
func set_my_jets(l, r) -> void:
	_my_jets = [l, r]
	var now := _now()
	for h in 2:
		var j = _my_jets[h]
		var s: Dictionary = _jet_sent[h]
		var on := j != null
		var was := not s.is_empty() and bool(s.get("on", false))
		if not on and not was: continue
		if on and was and now - float(s.t) < W.JET_SEND_S: continue
		_jet_sent[h] = {"on": on, "t": now}
		var at: Vector3 = (j.at as Vector3) if on else Vector3.ZERO
		var dir: Vector3 = (j.dir as Vector3) if on else Vector3.ZERO
		var n: int = int(j.n) if on else 1
		if _auth(): _server_jet(Net.powers.my_key(), h, at, dir, n)
		else: _jet_up.rpc_id(1, h, at, dir, n)

## jets I'm streaming right now (the server's word, offline mine)
func my_jets() -> int:
	var k := 0
	for h in 2: if jets.has("%d:%d" % [Net.powers.my_key(), h]): k += 1
	return k

@rpc("any_peer", "reliable")
func _jet_up(hand: int, at: Vector3, dir: Vector3, n: int) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "flame"): return
	_server_jet(id, hand, at, dir, n)

func jet_refusal(id: int, hand: int, at: Vector3, dir: Vector3, n: int) -> String:
	if Net.powers and Net.powers.cast_lock(id) != "": return Net.powers.cast_lock(id)   # (d7a-calibcast-1115) no casting while calibrating
	if hand < 0 or hand > 1: return "bad hand"
	if not at.is_finite() or not dir.is_finite() or dir.length() < 0.5 or dir.length() > 1.5: return "bad numbers"
	if n < 1 or n > 2: return "bad hand count"
	if not Net.online(): return "" if Net.powers.mine() == "water" else "doesn't have water"
	if Net.powers.power_of(id) != "water": return "doesn't have water"
	var st = Net.powers.get("status")
	if st != null and st.frozen_of(id): return "frozen"
	var hp = _head_of(id)
	if hp == null: return "no pose yet"
	if (hp as Vector3).distance_to(at) > Net.powers.CAST_REACH + Net.powers.CAST_REACH_SLACK: return "out of reach"
	return ""

func _server_jet(id: int, hand: int, at: Vector3, dir: Vector3, n: int) -> void:
	var key := "%d:%d" % [id, hand]
	if dir == Vector3.ZERO:
		if jets.has(key): _clog({"ev": "jet_off", "id": id, "hand": hand}); jets.erase(key); _relay_jet(id, hand, at, dir, n)
		return
	var why := jet_refusal(id, hand, at, dir, n)
	if why != "":
		stats.refused += 1; _clog({"ev": "jet_refused", "id": id, "why": why})
		if _ref_said.get("jet:%d" % id, "") != why: _ref_said["jet:%d" % id] = why; print("[water] jet from %d refused: %s" % [id, why])
		if jets.has(key): jets.erase(key); _relay_jet(id, hand, at, Vector3.ZERO, n)
		return
	if not jets.has(key): _clog({"ev": "jet_on", "id": id, "hand": hand, "n": n}); stats.jets = int(stats.get("jets", 0)) + 1
	var j: Dictionary = jets.get(key, {})
	j.merge({"id": id, "hand": hand, "at": at, "dir": dir.normalized(), "n": n, "t": _now()}, true)
	jets[key] = j
	_relay_jet(id, hand, at, dir, n)

func _relay_jet(id: int, hand: int, at: Vector3, dir: Vector3, n: int) -> void:
	if not (Net.online() and Net.is_server): return
	for other in Net.names.keys():
		if other != id: _jet_down.rpc_id(other, id, hand, at, dir, n)

@rpc("authority", "reliable")
func _jet_down(id: int, hand: int, at: Vector3, dir: Vector3, n: int) -> void:
	if Net.is_server: return
	var key := "%d:%d" % [id, hand]
	if dir == Vector3.ZERO: jets.erase(key); return
	if not jets.has(key): stats.jets_drawn = int(stats.get("jets_drawn", 0)) + 1; _clog({"ev": "jet_drawn", "id": id, "hand": hand, "n": n})
	jets[key] = {"id": id, "hand": hand, "at": at, "dir": dir.normalized(), "n": n, "t": _now()}

## every peer, every physics tick: expire stale jets, keep the wind sources; the server pushes + credits at JET_SEND_S
func _jets_tick(delta: float) -> void:
	var now := _now()
	var me: int = Net.powers.my_key()
	if not _auth():                                                # a client keeps its OWN streams in `jets` for looks + wind
		for h in 2:
			var key := "%d:%d" % [me, h]
			var j = _my_jets[h]
			if j == null: jets.erase(key)
			else: jets[key] = {"id": me, "hand": h, "at": j.at, "dir": (j.dir as Vector3).normalized(), "n": int(j.n), "t": now}
	for key in jets.keys():
		if now - float(jets[key].t) > W.JET_TTL_S:
			if _auth(): _clog({"ev": "jet_off", "id": int(jets[key].id), "hand": int(jets[key].hand), "why": "stale"})
			jets.erase(key)
	var space: PhysicsDirectSpaceState3D = get_viewport().world_3d.direct_space_state if get_viewport() and get_viewport().world_3d else null
	var live := {}
	for key in jets:
		var j: Dictionary = jets[key]
		var n := clampi(int(j.n), 1, 2)
		j.reach = _reach_clear(space, j.at, j.dir, W.jet_reach(n))
		var wk := "water:" + str(key)
		WindSources.put(wk, j.at, j.dir, float(W.JET_WIND[n]), maxf(float(j.reach), 0.3) * F.JET_WIND_LEN_K, float(W.JET_WIDTH[n]) + 0.08, 0.3)
		live[wk] = true
	for wk in _jet_wind: if not live.has(wk): WindSources.drop(wk)
	_jet_wind = live
	if _auth() and space != null:
		_jet_acc += delta
		if _jet_acc >= W.JET_SEND_S:
			var dt := _jet_acc; _jet_acc = 0.0
			_jet_n += 1                                              # (W6) one water "src" per stream per credit tick
			for key in jets: _jet_push(space, jets[key], dt)
	if not _headless: _draw_jets()

## the stream's push + credit: loose props in its cone that it SEES (walls stop it), players in it (credit only — W6)
func _jet_push(space: PhysicsDirectSpaceState3D, j: Dictionary, dt: float) -> void:
	var reach := float(j.get("reach", 0.0))
	if reach <= 0.05: return
	var at: Vector3 = j.at; var dir: Vector3 = j.dir
	var n := clampi(int(j.n), 1, 2)
	var w := float(W.JET_WIDTH[n])
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = reach * 0.5 + w + 0.3
	q.shape = sp; q.transform = Transform3D(Basis(), at + dir * reach * 0.5); q.collision_mask = 1 << 2
	var seen := {}
	var credit := W.JET_Q_U * float(n) * dt
	for r in space.intersect_shape(q, 64):
		var body = r.collider
		if not (body is RigidBody3D) or seen.has(body): continue
		seen[body] = true
		var c: Vector3 = (body as Node3D).global_position
		var along := (c - at).dot(dir)
		if along < 0.0 or along > reach: continue
		if ((c - at) - dir * along).length() > w * (0.3 + 0.7 * along / reach) + 0.3: continue
		if not Fire._sees(space, at, c): continue
		_credit("o:%d" % body.get_instance_id(), credit)
		if Fire.has_method("power_water") and Fire.is_burning(body):        # (W6, Q12) a burning prop in the stream: its share → steam
			var used: float = Fire.power_water(body, credit, "jet:%d:%d:%d" % [int(j.id), int(j.hand), _jet_n])
			if used > W.EPS:
				stats.jet_doused = int(stats.get("jet_doused", 0)) + 1
				_clog({"ev": "jet_doused", "prop": str(body.get("prop_id")), "used": snappedf(used, 0.001), "out": not Fire.is_burning(body)})
				var ext0 = Net.powers.get("ext")
				if ext0: ext0.steam(c, clampf(used * 4.0, 0.4, 3.0), "o:" + str(body.get("prop_id")))
		if body.freeze: stats.jet_skipped = int(stats.get("jet_skipped", 0)) + 1; continue
		PhysSafe.impulse(body, dir * float(W.JET_PUSH_N[n]) * (1.0 - along / reach) * dt, "water_casts.gd:_jet_push")
		stats.jet_pushed = int(stats.get("jet_pushed", 0)) + 1
	var ext = Net.powers.get("ext") if Net.powers else null           # (W6) fireballs / held fireballs / burning fists in the stream
	if ext:
		for tg in ext.in_cone(at, dir, W.jet_reach(n), w, int(j.id)):
			# a HELD fireball / a burning FIST sits AT (often inside) its owner's own body, which is layer 1 for every other peer: the
			# reach clip (_reach_clear) stopped at that body and _sees hit it ⇒ nothing in his hand could ever be put out (mp/steammp
			# H1/H2 red 4/4: reach cut to 2.44 m at his capsule, the flame at 2.95). Held/fist: the FULL reach + a line of sight past only
			# HIS body (walls and anyone else still block). A flying ball keeps the clipped reach.
			var own := str(tg.kind) != "ball"
			if not own and at.distance_to(tg.hit) > reach + 1e-3: continue
			if not Fire._sees(space, at, tg.at, _body_rids(int(tg.owner)) if own else []): continue
			var used: float = ext.douse(tg, credit, "jet:%d:%d:%d" % [int(j.id), int(j.hand), _jet_n], CE.water_how("", n))   # (fb8b-cross DK-D8-45/46)
			if used > W.EPS:
				stats.jet_fire = int(stats.get("jet_fire", 0)) + 1
				_clog({"ev": "jet_fire", "target": tg.key, "used": snappedf(used, 0.001)})
	for pid in (Net.names.keys() if Net.online() else []):          # players the stream reaches: credited (W6) + pushed back (9HF-16)
		if int(pid) == int(j.id): continue
		var hp = _head_of(int(pid))
		if hp == null: continue
		var c: Vector3 = (hp as Vector3) + Vector3(0, -0.6, 0)
		var along := (c - at).dot(dir)
		if along < 0.0 or along > reach or ((c - at) - dir * along).length() > w + 0.35: continue
		if Fire._sees(space, at, c):
			_credit("p:%d" % int(pid), credit)
			douse_player(int(pid), "jet:%d:%d" % [int(j.id), int(j.hand)])   # (fb8a_dmg_1119) a jet puts a burning player out
			# (9HF-16, Zeke 11-28) the stream KNOCKS BACK everyone it reaches — water users too, no immunity (like fire's blast)
			var dv: Vector3 = dir * float(W.JET_PLAYER_N[n]) * (1.0 - along / reach) * dt / W.PLAYER_KG_KNOCK
			if int(pid) != Net.powers.my_key(): _knock_down.rpc_id(int(pid), dv)
			else: _knock_apply(dv)
			stats.jet_knocked = int(stats.get("jet_knocked", 0)) + 1

## how far a stream reaches before the first wall (fire_casts.jet_reach_clear's rule: walls stop it)
static func _reach_clear(space: PhysicsDirectSpaceState3D, at: Vector3, dir: Vector3, reach: float) -> float:
	if space == null: return reach
	var h := Layers.world_ray(space, at, at + dir.normalized() * reach)   # (mp6c-1114, mp/steammp H1/H2) players' server capsules don't stop water
	return reach if h.is_empty() else at.distance_to(h.position)

const JET_CREDIT_MAX := 256             ## server: targets kept in jet_delivered (W6 consumes them; a long session never grows it)
func _credit(target: String, u: float) -> void:
	if not jet_delivered.has(target) and jet_delivered.size() >= JET_CREDIT_MAX: jet_delivered.erase(jet_delivered.keys()[0])
	jet_delivered[target] = float(jet_delivered.get(target, 0.0)) + u
	stats.jet_credits = int(stats.get("jet_credits", 0)) + 1

## (7A §4, Zeke 21:00-21:01: "the jet is NOT CONNECTED to the hands … look like plain CYLINDERS") a real stream look per jet
## (water_fx.jet: glassy core + droplet spray + foam at the palm), posed at its palm along its direction. ROOT CAUSE of "not
## from the hands": the 6C look scaled its basis with Basis.scaled (WORLD axes) — a forward jet's reach went into world Y and
## its width into world X/Z, so the stream came out sideways/up, off the hand. Now: Basis.looking_at + scaled_local in
## water_fx.core_xf (guard: unit/water7a_unit J1). MY jets are re-posed every RENDER frame from my palms (lock_my_jets ← the
## rig's _process), others' at the server's relayed pose.
func _draw_jets() -> void:
	for key in jets:
		var j: Dictionary = jets[key]
		var n := clampi(int(j.n), 1, 2)
		var root = _jet_looks.get(key)
		if root == null or not is_instance_valid(root) or int((root as Node).get_meta("n", 0)) != n:
			if root != null and is_instance_valid(root): (root as Node).queue_free()
			root = FX.jet(W.jet_reach(n), float(W.JET_WIDTH[n]), n); (root as Node).set_meta("n", n)
			add_child(root); _jet_looks[key] = root
		var reach := maxf(float(j.get("reach", W.jet_reach(n))), 0.05)
		FX.jet_reach(root, reach)
		if not _locked.has(key): FX.set_stream_pose(root, j.at, j.dir)
		(root as Node3D).visible = true
	for key in _jet_looks.keys():
		if not jets.has(key):
			var mi = _jet_looks[key]
			if is_instance_valid(mi): mi.queue_free()
			_jet_looks.erase(key)
	_locked.clear()

## the 6C placeholder transform, kept only so the guard test can show what was wrong with it (unit/water7a_unit J1)
static func jet_xf_6c(at: Vector3, d: Vector3, reach: float, wd: float) -> Transform3D:
	var up := Vector3.UP if absf(d.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var b := Basis.looking_at(d, up) * Basis(Vector3.RIGHT, -PI * 0.5)
	return Transform3D(b.scaled(Vector3(wd, reach, wd)), at + d * reach * 0.5)

var _locked := {}                      ## jet keys the rig re-posed this frame (the physics-tick pose must not snap them back)
## the rig, every RENDER frame: my palms + palm-out directions → my jet looks sit ON my hands (fire's _lock_fire_looks)
func lock_my_jets(ats: Array, dirs: Array) -> void:
	var me: int = Net.powers.my_key()
	for h in 2:
		var key := "%d:%d" % [me, h]
		var root = _jet_looks.get(key)
		var j = _my_jets[h]
		if root == null or not is_instance_valid(root) or j == null: continue
		var at: Vector3; var dir: Vector3
		if int(j.n) == 2: at = ((ats[0] as Vector3) + (ats[1] as Vector3)) * 0.5; dir = ((dirs[0] as Vector3) + (dirs[1] as Vector3)).normalized()
		else: at = ats[h]; dir = dirs[h]
		if not at.is_finite() or dir.length() < 0.5: continue
		FX.set_stream_pose(root, at, dir)
		_locked[key] = true
	_lock_my_palms(ats, dirs)

func jets_gone(id: int) -> void:
	for h in 2: jets.erase("%d:%d" % [id, h])

# ---------------------------------------------------------------- sounds (6C water W9) — per-event, the ice_casts pattern
## PLACEHOLDER PICKS from the 6B game sound pass (assets/sfx/soundpass/water_powers/ASSETS.md: file → event → licence →
## source; credited in CREDITS.txt). Zeke picks the real ones. A dedicated server plays nothing; headless only logs (tests).
const SFX_DIR := "res://assets/sfx/soundpass/water_powers/"
## key: [file, volume_db, unit_size m, max_distance m]
const SOUNDS := {
	"make": ["water_make.ogg", -16.0, 1.0, 8.0],          ## +1 into a pool (make or draw)
	"shot": ["water_shot.ogg", -11.0, 2.5, 25.0],         ## a punched shot / thrown scoop leaves
	"dump": ["water_dump.ogg", -8.0, 4.0, 35.0],          ## the whole pool dumped
	"splash": ["water_splash.ogg", -10.0, 3.0, 30.0],     ## a parcel lands (ground / prop / player)
	"jet": ["water_jet_loop.ogg", -14.0, 2.0, 20.0],      ## a water jet (LOOP, follows the hand)
	"slosh": ["water_slosh.ogg", -18.0, 1.0, 6.0],        ## (7A) a hand through a pool — a real bottle slosh (sn7a-1116)
	"draw": ["water_draw_stream.ogg", -12.0, 1.5, 10.0],  ## (7A) the visible draw stream arriving — a real pour/stream (sn7a-1116; +3 dB: a peaky file sits 6 dB under its ref)
	"tent_cast": ["water_tent_cast.ogg", -12.0, 1.5, 12.0],   ## (7A tentacles) a tentacle gushes out of the palm — a hose spray burst (sn7a-1116)
	"tent_crack": ["water_whip_crack.ogg", -10.0, 2.5, 30.0], ## (7A tentacles) the whip's tip cracks past the slap speed — a REAL whip crack (sn7a-1116)
	"tent_slap": ["water_splash.ogg", -9.0, 3.0, 30.0],   ## (7A tentacles) the tip slaps someone / something
	"tent_back": ["water_flow_back.ogg", -14.0, 1.5, 10.0],   ## (7A tentacles) it flows back into the pool — a real drain gurgle (sn7a-1116)
}
const SFX_VOICES := 6
var sfx_log: Array = []                ## tests: {s, at}
var _sfx_pool: Array = []
var _sfx_next := 0
var _sfx_streams := {}
var _jet_loops := {}                   ## "id:hand" -> AudioStreamPlayer3D (or null headless)

func _stream(key: String):
	if not _sfx_streams.has(key):
		var f := SFX_DIR + str(SOUNDS[key][0])
		_sfx_streams[key] = load(f) if ResourceLoader.exists(f) else null
	return _sfx_streams[key]

func sfx(key: String, at: Vector3) -> void:
	if not SOUNDS.has(key) or not at.is_finite(): return
	if _headless and Net.online() and Net.is_server: return
	sfx_log.append({"s": key, "at": at}); if sfx_log.size() > 64: sfx_log.pop_front()
	if _headless: return
	var st = _stream(key)
	if st == null: return
	if _sfx_pool.size() < SFX_VOICES:
		var np := AudioStreamPlayer3D.new(); add_child(np); _sfx_pool.append(np)
	var voice: AudioStreamPlayer3D = _sfx_pool[_sfx_next % _sfx_pool.size()]; _sfx_next += 1
	var row: Array = SOUNDS[key]
	voice.stop(); voice.stream = st; voice.volume_db = float(row[1]); voice.unit_size = float(row[2]); voice.max_distance = float(row[3])
	voice.global_position = at; voice.play()

## one looping voice per live jet, following its hand; gone with the jet
func _jet_sounds() -> void:
	for key in jets:
		var at: Vector3 = jets[key].get("at", Vector3.INF)
		if not at.is_finite(): continue
		if not _jet_loops.has(key):
			_jet_loops[key] = null
			if _headless and Net.online() and Net.is_server: continue
			sfx_log.append({"s": "jet", "at": at}); if sfx_log.size() > 64: sfx_log.pop_front()
			var st = null if _headless else _stream("jet")
			if st != null:
				if st is AudioStreamOggVorbis: (st as AudioStreamOggVorbis).loop = true
				var p := AudioStreamPlayer3D.new(); p.stream = st; var row: Array = SOUNDS.jet
				p.volume_db = float(row[1]); p.unit_size = float(row[2]); p.max_distance = float(row[3])
				add_child(p); p.global_position = at; p.play(); _jet_loops[key] = p
		var lp = _jet_loops[key]
		if lp != null and is_instance_valid(lp): (lp as Node3D).global_position = at
	for key in _jet_loops.keys():
		if not jets.has(key):
			var lp = _jet_loops[key]
			if lp != null and is_instance_valid(lp): (lp as Node).queue_free()
			_jet_loops.erase(key)



# ---------------------------------------------------------------- (7A §4, list: 7A) THE VISIBLE DRAW
## Zeke 22:28/22:29: "a stream flows from the puddle/source through the air INTO the pool, never just appears; puddle visibly
## shrinks … draw straight out of the glass, stream visibly flows glass→pool and the SOURCE DRAINS (conserved volume)". The
## volume side already conserves (ledger.draw_puddle shrinks the puddle — its look is sized from u; Water.transfer drains a
## container — liquid.gd syncs its level). What was missing is the FLOW: every granted draw is broadcast to every peer, who
## draws water_fx.draw_stream from the source to that player's pool (a dozen droplets on an arc) + the draw sound on arrival.
var draw_fx_log: Array = []            ## tests: {id, from, u}
func _send_draw_fx(id: int, from: Vector3, u: float) -> void:
	if u <= W.EPS or not from.is_finite(): return
	_apply_draw_fx(id, from, u)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _draw_fx_down.rpc_id(other, id, from, u)

@rpc("authority", "unreliable")
func _draw_fx_down(id: int, from: Vector3, u: float) -> void:
	if Net.is_server: return
	_apply_draw_fx(id, from, u)

func _apply_draw_fx(id: int, from: Vector3, u: float) -> void:
	draw_fx_log.append({"id": id, "from": from, "u": snappedf(u, 0.001)}); if draw_fx_log.size() > 64: draw_fx_log.pop_front()
	if not _auth():                                                # spills are per-peer looks: mine shrinks by what the server took
		var sp = Water.get("puddles") if Water else null
		if sp != null and is_instance_valid(sp):
			var p: Dictionary = sp.nearest(from, 0.5)
			if not p.is_empty(): sp.take(p, u * W.LITRES_PER_U * 0.001)
	if _headless and not test_fx: return
	var fr = _pool_frame(id)
	if fr == null: return
	var to: Vector3 = W.pool_centre_view(fr[0], fr[1], maxf(float(pools.get(id, 0.0)), 1.0))
	if not _headless: FX.draw_stream(self, from, to, clampf(0.35 + from.distance_to(to) * 0.08, 0.35, 0.9), 8 + int(minf(u, 2.0) * 3.0))
	sfx("draw", to)
var test_fx := false                   ## tests: run the look path headless (counts only)

# ================================================================ 8B (DEPLOY 8B part 2, water — water_bend.gd has the numbers)
func _wlog(e: Dictionary) -> void:
	e.t = snappedf(_now(), 0.001); wbend_log.append(e)
	if wbend_log.size() > 200: wbend_log.pop_front()

func _power_of(id: int) -> String:
	var fc = Net.powers.get("fire") if Net.powers else null
	if fc != null and fc.has_method("power_id"): return str(fc.power_id(id))
	return Net.powers.mine() if (not Net.online() or id == Net.powers.my_key()) else Net.powers.power_of(id)

## a player's head on THIS server (tests first) — null = unknown
func _head_any(id: int):
	if test_heads.has(id): return test_heads[id]
	return _head_of(id)

## ---- DK-D8-35 (Zeke 11-20 16:1x: PER UNIT OF WATER) ANY parcel hits a player — a punch shot, a scoop-throw, the hole punch
## (× four fists): damage ∝ the water that ARRIVES (b.u after steam/fire took its share), server-applied through damage.gd kind
## "water" (server-only, clamped). Each parcel is its OWN cooldown source ("<kind>:<k>", k never reused — water_ledger._pseq),
## so two punch shots inside one window both count (like a bullet's shot id). The ONLY apply_server in this file (D6 guard).
var water_dmg_hits: Array = []         ## server/tests: {victim, by, kind, u, four, dmg, ok} — every damaging parcel hit
func _parcel_dmg(k: int, b: Dictionary, victim: int, at: Vector3) -> void:
	var kind := str(b.get("kind", ""))
	var four := bool(b.get("four", false)) and kind == "dump"
	var dmg: float = WB.parcel_dmg(float(b.u), kind, four)
	var ok := false
	var d = Net.get("damage")
	if dmg > 0.0 and d != null and d.has_method("apply_server"):
		var by := int(b.owner); var vic := victim
		if not Net.online():                                          # offline: the local peer is 0 here, 1 in damage.gd (fire's rule)
			if by == Net.powers.my_key(): by = d._my_id()
			if vic == Net.powers.my_key(): vic = d._my_id()
		ok = d.apply_server(by, "p%d" % vic, dmg, "water", at, "%s:%d" % ["hole" if kind == "dump" else kind, k])
	var rec := {"victim": victim, "by": int(b.owner), "kind": kind, "u": snappedf(float(b.u), 0.001), "four": four, "dmg": snappedf(dmg, 0.001), "ok": ok}
	water_dmg_hits.append(rec)
	if water_dmg_hits.size() > 64: water_dmg_hits.pop_front()
	if kind == "dump":
		hole_hits.append(rec)
		if hole_hits.size() > 64: hole_hits.pop_front()

## ---- DK-D8-36 FOUR FISTS: two different water players' whole punches within FOUR_FIST_SYNC_S, side by side. k = this one's
## parcel (−1 = an empty pool: it still counts as two fists). Every hole-punch parcel of the pair gets the bonus flag.
func _dump_try(id: int, k: int) -> void:
	var hd = _head_any(id)
	if hd == null or not (hd as Vector3).is_finite(): return
	var now := _now()
	for i in range(_dump_tries.size() - 1, -1, -1):
		if now - float(_dump_tries[i].t) > WB.FOUR_FIST_SYNC_S * 2.0: _dump_tries.remove_at(i)
	var me := {"id": id, "t": now, "at": hd, "k": k}
	for o in _dump_tries:
		if not WB.four_fist(me, o): continue
		for kk in [k, int(o.k)]:
			if parcels.has(kk) and str(parcels[kk].kind) == "dump" and not bool(parcels[kk].get("four", false)):
				parcels[kk].four = true
				_wlog({"ev": "four", "k": kk, "ids": [id, int(o.id)]})
	_dump_tries.append(me)

## ---- DK-D8-33 the CO-OP POOL: link / keep / split the water players' pools (server, every COOP_CHECK_S)
func _coop_tick() -> void:
	var ids := {}
	for id in ledger.pools: ids[int(id)] = true
	for id in links: ids[int(id)] = true
	var heads := {}; var us := {}
	for id in ids:
		if _power_of(id) != "water": continue
		var h = _head_any(id)
		if h == null or not (h as Vector3).is_finite(): continue
		heads[id] = h; us[id] = ledger.pool(id)
	var nl: Dictionary = WB.coop_pairs(heads, us, links)
	for id in links:
		if int(nl.get(id, -1)) != int(links[id]) and id < int(links[id]): _wlog({"ev": "unlink", "ids": [id, int(links[id])]})
	for id in nl:
		if int(links.get(id, -1)) != int(nl[id]) and id < int(nl[id]): _wlog({"ev": "link", "ids": [id, int(nl[id])], "u": [ledger.pool(id), ledger.pool(int(nl[id]))]})
	links = nl
	for e in wbend_log.slice(-4): if str(e.ev) in ["link", "unlink"] and not e.has("said"): e.said = true; print("[water] coop %s %s" % [e.ev, str(e.ids)])
	for a in links:
		var b := int(links[a])
		if a < b and absf(ledger.pool(a) - ledger.pool(b)) > W.EPS:
			ledger.equalise(a, b); _send_pool(a); _send_pool(b)

## my linked partner (−1 = none) — a client only learns pools, so this is the server's / offline view (tests, HUD)
func partner_of(id: int) -> int: return int(links.get(id, -1))

## (client, DK-D8-36) is a water teammate with water close enough that my two fists count toward the four? (the rig then sends
## my whole punch even from an EMPTY pool; the server decides)
func four_fist_mate_near(my_head: Vector3) -> bool:
	if not Net.online(): return false
	for id in pools:
		if int(id) == Net.powers.my_key() or float(pools[id]) <= W.EPS: continue
		var h: Vector3 = Net._remote_head(int(id))
		if h.is_finite() and h.distance_to(my_head) <= WB.FOUR_FIST_M: return true
	return false

## ---- DK-D8-38 + spec §9 WATER vs WATER — fire_casts.bend_server re-checks the pose (EARTH's recogniser, the SAME one) and
## the same-element rule, then calls this. "" = done, else why not.
func bend_water(id: int, move: String, steps: Array, head: Transform3D, now: float) -> String:
	if not _auth(): return "not the server"
	var why := _bend_water(id, move, steps, head, now)
	if why == "": print("[water] bend %s by %d ok" % [move, id])
	return why

func _bend_water(id: int, move: String, steps: Array, head: Transform3D, now: float) -> String:
	match move:
		"back": return _w_back(id, steps, head, now)
		"wash": return _w_wash(id, head, now, steps)
		"wparry": return _w_parry(id, head.origin)
		"hold_l", "hold_r": return _w_hold(id, steps, head)
	return "not a water move"

## (client) is a struck water move worth SENDING? The recogniser runs all the time while water is my power — a punch can look
## like earth's straight — and every bend spends a "cast" rate token the punch shots share (net.gd RATES): only send WASH while I
## hold a caught parcel, the others only when an incoming parcel (not mine) is near enough to matter — or (powers8d, fire's
## armed rule, shared) will be within the arm window.
func bend_worth(move: String, head: Vector3) -> bool:
	var me: int = Net.powers.my_key()
	if move == "wash": return _held_by(me) >= 0
	if WB.pick(parcels, me, head, maxf(WB.CATCH_R, WB.PARRY_R) + WB.SEND_SLACK_M) >= 0: return true
	return move != "wparry" and int(BC.pick_armed(parcels, me, head, WB.CATCH_R, FB.CATCH_ARM_S + 0.15, "owner")[0]) >= 0

func _held_by(id: int) -> int:
	for k in parcels: if int(parcels[k].get("held_by", -999999)) == id and parcels[k].has("held"): return int(k)
	return -1

## BACK (earth's ball / bow-draw, after BASE) and HOLD-LEFT / HOLD-RIGHT (earth's holds) — ONE take (powers8d-1121, bend_catch.gd,
## the same system as fire's catch / control): the incoming parcel within CATCH_R (lag-compensated) — or ARMED: one reaching
## CATCH_R within CATCH_ARM_S is taken the tick it crosses. BACK hovers on the drawing-hand side; HOLD rides the hand on top.
func _w_back(id: int, steps: Array, head: Transform3D, now: float) -> String: return _w_take(id, steps, head, now, "back")
func _w_hold(id: int, steps: Array, head: Transform3D) -> String: return _w_take(id, steps, head, _now(), "hold")

func _w_take(id: int, steps: Array, head: Transform3D, now: float, mode: String) -> String:
	if _held_by(id) >= 0: return "already holding one"
	var last: Array = steps.back()
	var side := FB.drawing_hand(head, (last[2] as Transform3D).origin, (last[3] as Transform3D).origin) if mode == "back" \
		else WB.top_hand((last[2] as Transform3D).origin, (last[3] as Transform3D).origin)
	var base_t: float = now + float((steps[0] as Array)[0])            # the bonus clock starts at BASE
	var pk: Array = BC.pick(parcels, id, head.origin, WB.CATCH_R, "owner", BC.rewind_s(id))
	if int(pk[0]) < 0:
		var ar: Array = BC.pick_armed(parcels, id, head.origin, WB.CATCH_R, FB.CATCH_ARM_S + BC.rewind_s(id), "owner")
		if int(ar[0]) < 0: return "no water in range"
		_w_armed[id] = {"until": now + FB.CATCH_ARM_S + BC.rewind_s(id), "mode": mode, "side": side, "base_t": base_t}
		_wlog({"ev": "armed", "id": id, "mode": mode, "eta": snappedf(float(ar[1]), 0.01)})
		return ""
	_w_attach(int(pk[0]), id, mode, side, base_t)
	return ""

func _w_attach(k: int, id: int, mode: String, side: int, base_t: float) -> void:
	_w_armed.erase(id)
	var b: Dictionary = parcels[k]
	b.held = true; b.held_by = id; b.mode = mode; b.hold_t = 0.0; b.vel = Vector3.ZERO; b.from = int(b.owner)
	b.side = side; b.base_t = base_t; b.hand_prev = Vector3.INF; b.hand_t = 0.0
	_wlog({"ev": mode, "id": id, "k": k, "side": side, "u": snappedf(float(b.u), 0.001)})
	_wbend_fx("catch" if mode == "back" else "hold", b.pos, id)
	_hold_all(k, id, b.pos)

## server, every tick per flying parcel: an ARMED water bender it is now within CATCH_R of takes it (their LIVE head)
func _w_armed_take(k, b: Dictionary) -> bool:
	if typeof(k) == TYPE_INT and int(k) < 0: return false
	var now := _now()
	var fc = Net.powers.get("fire") if Net.powers else null
	for id in _w_armed.keys():
		var a: Dictionary = _w_armed[id]
		if now > float(a.until): _w_armed.erase(id); continue
		if int(b.get("owner", -1)) == int(id) or _held_by(int(id)) >= 0: continue
		var hx: Transform3D = fc._head_xf(int(id)) if fc != null else Transform3D(Basis(), Vector3.INF)
		if not hx.origin.is_finite(): continue
		var d: float = (b.pos as Vector3).distance_to(hx.origin)
		if d <= WB.CATCH_R:
			_w_attach(int(k), int(id), str(a.mode), int(a.side), float(a.base_t)); return true
	return false

## WASH (earth's straight): my caught OR controlled water flies ALONG THE PUNCH (powers8d, Zeke 20:33; BC.punch) and is ALWAYS
## boosted × BC.RETURN_BOOST ONLY inside BC.BOOST_WINDOW_S of BASE (3 s, Zeke 11-21 22:5x; later = as caught)
func _w_wash(id: int, head: Transform3D, now: float, steps := []) -> String:
	var k := _held_by(id)
	if k < 0: return "nothing caught"
	var b: Dictionary = parcels[k]
	var pu: Dictionary = BC.punch(steps) if not steps.is_empty() else {"dir": (-head.basis.z).normalized(), "from": Vector3.INF, "hand": -1}
	var fast := BC.boosted(float(b.get("base_t", -1e9)), now)
	_wlog({"ev": "wash", "id": id, "k": k, "bonus": fast, "fast": fast,
		"took": snappedf(now - float(b.get("base_t", now)), 0.01), "from": int(b.get("from", -1)), "hand": int(pu.hand)})
	if (pu.from as Vector3).is_finite(): b.pos = pu.from
	_release_held(k, b, id, (pu.dir as Vector3) * WB.WASH_SPEED, "wash", now)
	return ""

## water PARRY (earth's parry): the nearest incoming parcel within PARRY_R (lag-compensated) STOPS and falls into a PUDDLE
func _w_parry(id: int, head: Vector3) -> String:
	var pk: Array = BC.pick(parcels, id, head, WB.PARRY_R, "owner", BC.rewind_s(id))
	var k := int(pk[0])
	if k < 0: return "no water in range"
	var b: Dictionary = parcels[k]
	_wlog({"ev": "parry", "id": id, "k": k, "u": snappedf(float(b.u), 0.001), "d": snappedf(float(pk[1]), 0.01)})
	_wbend_fx("parry", b.pos, id)
	_end_parcel(k, b, b.pos, "splash")                               # the splash puts it in a puddle on the ground below it
	return ""

## a held parcel, one server tick: BACK hovers at fire's hover point; HOLD rides the top hand and leaves it on a hard swing.
## (powers8d-1121, Zeke 20:29) in someone's possession it NEVER pours out by time (BC.HOLD_LIMIT false) — only if the holder
## is gone or no longer a water bender.
func _held_parcel_tick(k: int, b: Dictionary, delta: float) -> void:
	b.hold_t = float(b.get("hold_t", 0.0)) + delta
	var hid := int(b.held_by)
	var fc = Net.powers.get("fire") if Net.powers else null
	if (BC.HOLD_LIMIT and float(b.hold_t) > WB.HOLD_MAX_S) or fc == null or fc.power_id(hid) != WB.ELEMENT:
		_wlog({"ev": "out", "k": k, "id": hid}); b.erase("held"); _end_parcel(k, b, b.pos, "splash"); return
	if str(b.mode) == "back":
		var hx: Transform3D = fc._head_xf(hid)
		if not hx.origin.is_finite(): _wlog({"ev": "out", "k": k, "id": hid}); b.erase("held"); _end_parcel(k, b, b.pos, "splash"); return
		b.pos = FB.hover_point(hx, int(b.side))
	else:
		var hs: Array = fc._hands_of(hid)
		if hs.size() < 2: return
		var hp: Vector3 = hs[int(b.side)]
		var now := _now()
		var hv := Vector3.ZERO
		if (b.hand_prev as Vector3).is_finite() and hp.distance_to(b.hand_prev) > 1e-5 and now - float(b.hand_t) > 1e-4:
			hv = (hp - (b.hand_prev as Vector3)) / maxf(now - float(b.hand_t), delta)
		if not (b.hand_prev as Vector3).is_finite() or hp.distance_to(b.hand_prev) > 1e-5: b.hand_prev = hp; b.hand_t = now
		b.pos = hp + Vector3.UP * WB.HOLD_PALM_M
		var v: Vector3 = WB.hold_throw(hv)
		if v != Vector3.ZERO:
			_wlog({"ev": "thrown", "id": hid, "k": k, "speed": snappedf(v.length(), 0.01), "u": snappedf(float(b.u), 0.001)})
			_release_held(k, b, hid, v, "thrown")
			return
	if is_instance_valid(b.get("mi")): (b.mi as Node3D).global_position = b.pos
	if Net.online() and Net.is_server and now_ms_gap(b):
		for other in Net.names.keys(): if other != Net.powers.my_key(): _parcel_at_down.rpc_id(other, k, b.pos)

## (powers8d-1121) every successful back / hold / parry / wash: flash + sound everywhere, the buzz in the mover's hands
## (projsync DK-9) the mover's hands as this peer knows them: mine from the rig, others' from the pose stream
func _fx_hands(id: int) -> Array:
	if Net.powers != null and id == Net.powers.my_key(): return [_my_hands[0], _my_hands[1]]
	return [_hand_of(id, 0), _hand_of(id, 1)]

func _wbend_fx(ev: String, at: Vector3, id: int) -> void:
	at = BC.fx_at(at, _fx_hands(id))                   # (projsync DK-9) at the mover's hand, not the server's parcel spot
	_wbend_fx_play(ev, at, id)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _wbend_fx_down.rpc_id(other, ev, at, id)

## ⚠ PROTOCOL (powers8d-1121): new RPC — server + every client + Iris's VR body deploy together
@rpc("authority", "reliable")
func _wbend_fx_down(ev: String, at: Vector3, id: int) -> void:
	if Net.is_server or not at.is_finite() or ev.length() > 12: return
	_wbend_fx_play(ev, at, id)

func _wbend_fx_play(ev: String, at: Vector3, id: int) -> void:
	if Net.powers != null and id == Net.powers.my_key(): at = BC.fx_at(at, _fx_hands(id))   # (projsync) MY move: my own fresh hand
	BC.feedback(self, ev, WB.ELEMENT, at, id)
	sfx("splash" if ev == "parry" else ("dump" if ev == "wash" else "slosh"), at)

func now_ms_gap(b: Dictionary) -> bool:
	var t := _now()
	if t - float(b.get("sent_t", -1.0)) < 0.05: return false
	b.sent_t = t; return true

## a held parcel flies again: now it is the catcher's (it never hits them; its arm zone, lifetime + range restart) — and
## (powers8d-1121, Zeke 20:26) BOOSTED × BC.RETURN_BOOST, a wash or a hard-swing throw alike — but only within BC.BOOST_WINDOW_S
## (3 s) of the back/hold start (Zeke 11-21 22:5x); later it flies as caught
func _release_held(k: int, b: Dictionary, id: int, vel: Vector3, why := "wash", now := -1.0) -> void:
	if now < 0.0: now = _now()
	b.erase("held"); b.held_by = -1
	var u0 := float(b.u)
	var grow: float = u0 * (BC.RETURN_BOOST - 1.0) if BC.boosted(float(b.get("base_t", -1e9)), now) else 0.0
	if grow > W.EPS: ledger.parcel_grow(k, grow)
	b.u = ledger.parcel(k)
	_wbend_fx("wash", b.pos, id)
	b.owner = id; b.vel = vel; b.t = 0.0; b.travel = 0.0; b.p0 = b.pos; b.v0 = vel; b.four = false
	if is_instance_valid(b.get("mi")): (b.mi as Node3D).scale = Vector3.ONE * pow(maxf(float(b.u), 0.05), 1.0 / 3.0) / pow(maxf(float(b.get("u0", b.u)), 0.05), 1.0 / 3.0)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _parcel_redir_down.rpc_id(other, k, id, b.pos, vel, float(b.u))

func _hold_all(k: int, id: int, at: Vector3) -> void:
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if other != Net.powers.my_key(): _parcel_hold_down.rpc_id(other, k, id, at)

## ⚠ PROTOCOL (8B): three new parcel RPCs — server + every client + Iris's VR body deploy together
@rpc("authority", "reliable")
func _parcel_hold_down(k: int, id: int, at: Vector3) -> void:
	if Net.is_server: return
	var b: Dictionary = parcels.get(k, {})
	if b.is_empty() or not at.is_finite(): return
	b.held = true; b.held_by = id; b.pos = at; b.vel = Vector3.ZERO
	_wlog({"ev": "hold_seen", "k": k, "id": id})

@rpc("authority", "unreliable_ordered")
func _parcel_at_down(k: int, at: Vector3) -> void:
	var b: Dictionary = parcels.get(k, {})
	if not b.is_empty() and at.is_finite(): b.pos = at

@rpc("authority", "reliable")
func _parcel_redir_down(k: int, id: int, at: Vector3, vel: Vector3, u: float) -> void:
	if Net.is_server: return
	var b: Dictionary = parcels.get(k, {})
	if b.is_empty() or not at.is_finite() or not vel.is_finite(): return
	b.erase("held"); b.held_by = -1; b.owner = id; b.pos = at; b.vel = vel; b.u = u; b.t = 0.0; b.travel = 0.0; b.p0 = at; b.v0 = vel
	_lead(b)
	_wlog({"ev": "redir_seen", "k": k, "u": snappedf(u, 0.001)})

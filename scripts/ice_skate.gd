extends Node
## ICE SKATING — the TRAIL's world side (6C ice W8, list: none). /root/Net/Powers/IceSkate. The maths: skate.gd; the rig's
## skating (toggle, movement, view): power_web_vr.gd _water_skate. Plan §W8; Zeke's 11-14 answers override it (Q2/Q3/Q4).
##
## AUTHORITY (earth's CLIENT_PREDICT pattern): the skater's client lays sections from its own gaze and PREDICTS them at once
## (its feet never wait for a round trip); it sends each new section (_sec_up, reliable, batched ≤ 10 Hz). The SERVER
## (offline: me) re-checks every one — skate.section_refusal (continuity, length, turn per section, bank / twist, loops-off
## pitch + inversion, finite numbers), the skater has WATER and isn't FROZEN, within reach of the head it last saw, the rate
## bucket (a forged speed), the caps — and the WORLD rule (PropGuard's: never through a wall / prop / held thing / car, never
## through a player). A refused section ends that chain there: the owner is told (_sec_refused) and truncates (its later
## predicted sections go too — the rig's skater detaches if it was past it). Accepted ones go to everyone else (_sec_down).
##
## SECTIONS are primitives: one STATIC BOX per section, made straight on the PhysicsServer (no nodes, no compound — a Jolt
## compound rebuild is O(n²), godot-engine-pitfalls; 1,200 independent statics are cheap), ONE shared BoxShape3D (every
## section is SEC_LEN long by validation). Looks: ONE MultiMesh PER PLAYER (the modular rule: one piece, repeated).
##
## PERSISTENCE (spec: by DISTANCE, never path age): 5 Hz, a spatial hash of the sections; a section stays solid while ANY
## Water-equipped player is within TRAIL_R of IT (a follower keeps someone else's trail alive; another power doesn't).
## Nobody near for TRAIL_MELT_DELAY_S ⇒ it melts over TRAIL_MELT_S (looks shrink; still solid) ⇒ gone, its water (free ice,
## Q14) into a ledger PUDDLE (collected per chain, ≥ PUDDLE_MIN_U at a time). Turning skating off never deletes anything.
## CAPS: MAX_SEC_PLAYER per player, MAX_SEC_WORLD in the world — over it the OLDEST starts melting at once.
## GUARDS (every root cause gets a guard): G-WORLD the box above the ice (the skater's feet zone) may not overlap a wall /
## prop / held / car; G-PLAYER never through another player's body; G-REACH never far from the skater's own head; G-RATE the
## bucket; G-CAP the caps; G-ONCE a section key is accepted once (a replay is ignored). G-WORLD checks the BODY zone
## (BODY_LO..BODY_HI over the centreline), never the slab's edges: a banked slab on flat ground dips into it, harmlessly.
const K := preload("res://scripts/skate.gd")
const Layers := preload("res://scripts/layers.gd")
const SEND_S := 0.1
const SEC_LAYER := Layers.WORLD        ## players + props stand on it, ice / fire / water hit it
const GUARD_MASK := Layers.WORLD | Layers.PROPS | Layers.HELD | Layers.SKY_CAR
const BODY_LO := 0.3                   ## G-WORLD: the skater's BODY zone over the ice's centreline (along its up), from this …
const BODY_HI := 1.3                   ## … to this, …
const BODY_W := 0.4                    ## … this wide. (11-14 rig run: a box over the WHOLE slab width hit the floor on every
                                       ## banked turn on flat ground — the outer edge dips 0.27 m at 50° — and refused the turn.
                                       ## The slab sinking into the ground is harmless; the body's own space is what must be clear.)
const PLAYER_CLEAR_M := 0.45           ## G-PLAYER: a section's centre this close to another player's body line = refused
const PLAYER_H := 1.7
const REACH_M := 9.0                   ## G-REACH: a section within this of the skater's head (7A sk2: was 6 m, sized for 22 m/s. Now
                                       ## V_HARD_MAX 30 m/s: the server's copy of the head (unreliable pose stream) can trail the
                                       ## reliable section batch by ~0.1–0.2 s = 3–6 m at speed ⇒ "out of reach" under a LEGAL skater =
                                       ## the trail ended = a drop. 9 m = 1 m lay-ahead + 0.25 s of head lag at 30 m/s + slack)
const FIRST_REACH_SRV_M := 7.5         ## (sk2) a chain's FIRST section vs the head (was FIRST_REACH_M + PLAYER_H = 4.2 m): a CATCH at
                                       ## speed starts a chain under the feet NOW while the server's head is ~0.1 s old (3 m at 30 m/s)
const PUDDLE_MIN_U := 0.6             ## (7A §5 "too many puddles": was 0.25 = one puddle per 2.5 m of trail; with SEC_WATER_U 0.02
                                       ## now one per ~15 m. Falling to the ground + drying fast = branch w7a-water-1115 (melt_puddle))
const MMI_VIS_END := 160.0             ## (7A §5 "far-away puddles / ice must never draw for him") a trail's looks stop drawing past this
const GROUND_PROBE_UP := 1.0           ## G-GROUND: a ray down from this far above the section's end …
const GROUND_PROBE_DOWN := 0.6         ## … to this far below it
const MELT_LOOK_HZ := 10.0

var secs := {}                         ## everyone: key "owner:chain:idx" -> {owner, chain, idx, a, b, n, c, rid, near_t, melt_t}
var chains := {}                       ## everyone: "owner:chain" -> {owner, chain, last_idx, last: {a,b,n}, loops, water_u, at}
var log: Array = []
var stats := {"accepted": 0, "refused": 0, "melted": 0, "puddle_u": 0.0, "capped": 0, "replays": 0}
var test_water := {}                   ## tests (offline): fake id -> position (a Water-equipped player, for persistence)
var test_heads := {}                   ## tests (offline): fake id -> head (other players: G-PLAYER)
var test_power := {}                   ## tests (offline): fake id -> power ("water" / "fire"), for test_water positions
var my_chain := 0                      ## the chain my new sections go to (the rig starts one per (re)attach)
var refused_at := {}                   ## mine: chain -> the first refused idx (the rig truncates; cleared when read)
var _my_idx := 0
var _outbox: Array = []
var _sent_t := 0.0
var _my_head := Vector3.INF
var _bucket := {}                      ## server: id -> rate bucket
var _hash := {}                        ## server: cell -> [keys]
var _persist_t := 0.0
var _shape: BoxShape3D
var _mm := {}                          ## owner -> MultiMeshInstance3D
var _mm_dirty := {}
var _look_t := 0.0
var _headless := DisplayServer.get_name() == "headless"
var melt_delay_s := K.TRAIL_MELT_DELAY_S   ## (tests shorten these; the pure maths pins the real numbers)
var melt_s := K.TRAIL_MELT_S

func _ready() -> void:
	if not _headless: FxWarm.register("ice_skate", warm_node)

## FxWarm's maker: one tiny trail section in the real look (the same static material, a MultiMesh like the trail's)
static func warm_node() -> Node3D:
	var root := Node3D.new(); root.name = "IceSkateWarm"
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new(); bm.size = Vector3(K.SEC_W, K.SEC_H, K.SEC_LEN); bm.material = _material()
	mm.mesh = bm; mm.instance_count = 1; mm.set_instance_transform(0, Transform3D(Basis().scaled(Vector3.ONE * 0.01), Vector3.ZERO))
	mmi.multimesh = mm; mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi)
	return root

func _clog(e: Dictionary) -> void:
	log.append(e)
	if log.size() > 200: log.pop_front()
func _auth() -> bool: return not Net.online() or Net.is_server
func _now() -> float: return Time.get_ticks_msec() / 1000.0
func _me() -> int: return Net.powers.my_key() if Net.powers else 0
func set_my_head(h: Vector3) -> void: _my_head = h
static func key_of(owner: int, chain: int, idx: int) -> String: return "%d:%d:%d" % [owner, chain, idx]

# ---------------------------------------------------------------- the local skater (rig)
## a fresh chain for my next sections (the toggle, or a re-attach after a fall / landing on a trail)
func new_chain() -> int:
	my_chain = (my_chain + 1) % 1000000; _my_idx = 0
	return my_chain

## my new sections this tick (skate.gd out_new: [{a, b, n}]) — predicted locally NOW, validated by the server
var _out_loops := true
func lay(list: Array, loops: bool) -> void:
	var me := _me()
	_out_loops = loops
	for s in list:
		var idx := _my_idx; _my_idx += 1
		if _auth(): _server_section(me, my_chain, idx, s.a, s.b, s.n, loops)
		else:
			_add(me, my_chain, idx, s.a, s.b, s.n)                # predicted (the server's word may still refuse it)
			_outbox.append([my_chain, idx, s.a, s.b, s.n])
	if not _auth() and not _outbox.is_empty() and (_now() - _sent_t >= SEND_S or _outbox.size() >= 16):
		_sent_t = _now(); _sec_up.rpc_id(1, _outbox, loops); _outbox = []

## (rig) the first refused idx of a chain of mine, once (-1 = none)
func take_refused(chain: int) -> int:
	if not refused_at.has(chain): return -1
	var i := int(refused_at[chain]); refused_at.erase(chain)
	return i

## the trail polylines near p (others' and mine), as skate.gd nodes: [{key, nodes}] — the rig lands on any of them
func chains_near(p: Vector3, r := 3.0) -> Array:
	var by := {}
	for k in secs:
		var s: Dictionary = secs[k]
		if (s.c as Vector3).distance_to(p) > r: continue
		var ck := "%d:%d" % [int(s.owner), int(s.chain)]
		if not by.has(ck): by[ck] = []
		by[ck].append(s)
	var out := []
	for ck in by:
		var l: Array = by[ck]
		l.sort_custom(func(x, y): return int(x.idx) < int(y.idx))
		var runs := [[l[0]]]                                    # contiguous runs only (a melted hole splits a chain)
		for i in range(1, l.size()):
			if int(l[i].idx) == int(l[i - 1].idx) + 1: runs.back().append(l[i])
			else: runs.append([l[i]])
		for run in runs:
			var nodes := [{"p": run[0].a, "t": ((run[0].b as Vector3) - (run[0].a as Vector3)).normalized(), "n": run[0].n}]
			for s in run: nodes.append({"p": s.b, "t": ((s.b as Vector3) - (s.a as Vector3)).normalized(), "n": s.n})
			out.append({"key": ck, "nodes": nodes})
	return out

# ---------------------------------------------------------------- server
@rpc("any_peer", "reliable")
func _sec_up(batch: Array, loops: bool) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "water"): return
	if batch.size() > 32: batch = batch.slice(0, 32)
	for e in batch:
		if not (e is Array) or e.size() < 5: continue
		_server_section(id, int(e[0]), int(e[1]), e[2], e[3], e[4], bool(loops))

func _power_of(id: int) -> String:
	if test_power.has(id): return str(test_power[id])
	if not Net.online(): return Net.powers.mine() if id == _me() else ""
	return Net.powers.power_of(id)

func _head_of(id: int) -> Vector3:
	if id == _me(): return _my_head
	if test_heads.has(id): return test_heads[id]
	return Net._remote_head(id) if Net.online() else Vector3.INF

## every check a section must pass (the pure ones + the world's). "" = ok.
func refusal(id: int, chain: int, idx: int, a, b, n, loops: bool) -> String:
	if not (a is Vector3 and b is Vector3 and n is Vector3): return "bad numbers"
	if _power_of(id) != "water": return "doesn't have water"
	var st = Net.powers.status if Net.powers else null
	if st and st.has_method("frozen_of") and st.frozen_of(id): return "frozen"
	var k := key_of(id, chain, idx)
	if secs.has(k): return "replay"
	var ck := "%d:%d" % [id, chain]
	var ch: Dictionary = chains.get(ck, {})
	if ch.is_empty() and idx != 0: return "gap"                   # a chain starts at 0 …
	if not ch.is_empty() and idx != int(ch.last_idx) + 1: return "gap"   # … and never skips (a refused one ends it)
	var head := _head_of(id)
	var why: String = K.section_refusal({"a": a, "b": b, "n": n}, ch.get("last", {}), Vector3.INF, loops)
	if why != "": return why
	# a chain's FIRST section: under the skater — within FIRST_REACH_M of the feet, judged from the head in ANY orientation
	# (upside down in a loop the feet are ABOVE the head) — never a guessed "head − 1.7 m up"
	if ch.is_empty() and head.is_finite() and (a as Vector3).distance_to(head) > FIRST_REACH_SRV_M: return "out of reach"
	if head.is_finite() and ((a as Vector3) + (b as Vector3)).distance_to(head * 2.0) * 0.5 > REACH_M: return "out of reach"
	if not _bucket.has(id): _bucket[id] = {}
	if not K.rate_ok(_bucket[id], _now()): return "too fast"
	var g := world_refusal(id, a, b, n)
	if g != "": return g
	return ""

## G-WORLD + G-PLAYER: the skater's body zone above the ice may not overlap a wall / prop / held thing / car (our own ice, pillars
## excepted — trails may cross), and no other player's body line may be within PLAYER_CLEAR_M of the section
func world_refusal(id: int, a: Vector3, b: Vector3, n: Vector3) -> String:
	var c := (a + b) * 0.5
	for oid in _heads_all():
		if int(oid) == id: continue
		var h: Vector3 = _heads_all()[oid]
		if not h.is_finite(): continue
		var foot := h - Vector3.UP * PLAYER_H
		var q := Geometry3D.get_closest_point_to_segment(c, foot, h)
		if q.distance_to(c) < PLAYER_CLEAR_M: return "through a player"
	var space := _space()
	if space == null: return ""
	var xf: Transform3D = K.section_xf(a, b, n)
	var bs := BoxShape3D.new(); bs.size = Vector3(BODY_W, BODY_HI - BODY_LO, a.distance_to(b) - 0.02)
	var qp := PhysicsShapeQueryParameters3D.new(); qp.shape = bs
	qp.transform = Transform3D(xf.basis, xf.origin + xf.basis.y * (K.SEC_H * 0.5 + (BODY_LO + BODY_HI) * 0.5))
	qp.collision_mask = GUARD_MASK
	# (no exclude list of every section's RID — that was O(n) per section = O(n²) at the cap, 1.2 ms each: PF1. Ice hits are
	# skipped by their collider's meta below; 16 results so crossing trails can't hide a wall.)
	for h in space.intersect_shape(qp, 16):
		var o = h.collider
		if not blocks_skater(o): continue                          # (7A) the ONE filter (skate ice, players' bodies + capsules)
		return "through %s" % str((o as Node).name if o is Node else "something")
	return ground_refusal(a, b)                                   # (7A) G-GROUND

## (7A §5) THE ONE "what stops a skater" FILTER — the server's G-WORLD and the rig's chest ray BOTH ask this (11-15: the rig
## ray stopped at an ice PILLAR the server had let the trail through ⇒ every ground restart pointed back into it: a trap).
## Skate ice (any player's — trails cross) and players (G-PLAYER has its own rule) never stop you; everything else on the guard
## mask does, ice pillars included (a solid column; the trail now ends at it instead of passing through).
static func blocks_skater(o) -> bool:
	if o == null: return false
	if o is Node and (o as Node).has_meta("ice_skate"): return false
	if o is CharacterBody3D: return false
	if Layers.player_capsule(o): return false
	return true

## (bugs8d-1121 DK-D8-53 ★ FELL THROUGH THE WORLD SKATING: Zeke skated into a BUILDING CORNER at speed, clipped through it into
## the subway under the street) THE RIG'S ON-ICE GUARD IS A BODY SWEEP, not one ray: the old chest ray ran down the body's CENTRE
## LINE, so a corner (or post, pillar, sign edge) that took the body's side — anything within the capsule's radius off the
## centreline — passed between ray and skin, and the rig then SET the body inside it (kinematic, no depenetration). This sweeps
## the skater's capsule (radius r, BODY_LO … SWEEP_HI over the feet, along the ice's up n) from feet to target (+ lead): a corner
## anywhere on the body stops it, at any speed (a sweep is continuous: no tunnelling between ticks). Returns {} = clear, or
## {collider, position, normal} of the first thing that stops a skater (the ONE filter, blocks_skater; skate ice and players
## are passed over). Starting already touching something and moving AWAY/along it is not a block (a wall ride never sticks).
const SWEEP_HI := 1.6
static func body_sweep(space: PhysicsDirectSpaceState3D, feet: Vector3, target: Vector3, n: Vector3, r := 0.2, exclude: Array[RID] = [], lead := 0.3) -> Dictionary:
	if space == null or not feet.is_finite() or not target.is_finite(): return {}
	var mv := target - feet
	if mv.length() < 1e-5: return {}
	mv += mv.normalized() * lead
	var up := n.normalized() if n.length() > 0.1 else Vector3.UP
	var cap := CapsuleShape3D.new(); cap.radius = r; cap.height = maxf(SWEEP_HI - BODY_LO, 2.0 * r + 0.01)
	var b := Basis(Quaternion(Vector3.UP, up)) if absf(up.dot(Vector3.UP)) < 0.9999 else (Basis() if up.y > 0 else Basis(Vector3.RIGHT, PI))
	var q := PhysicsShapeQueryParameters3D.new(); q.shape = cap; q.collision_mask = GUARD_MASK
	q.transform = Transform3D(b, feet + up * ((BODY_LO + SWEEP_HI) * 0.5)); q.motion = mv
	var ex: Array[RID] = exclude.duplicate()
	# already TOUCHING something (a cast ignores a start overlap — Jolt): moving deeper INTO it is a block; along/away is not
	var q0 := PhysicsShapeQueryParameters3D.new(); q0.shape = cap; q0.collision_mask = GUARD_MASK; q0.transform = q.transform
	var skip: Array[RID] = ex.duplicate()
	for _j in 8:
		q0.exclude = skip
		var i0 := space.get_rest_info(q0)
		if i0.is_empty(): break
		var o0 = instance_from_id(int(i0.collider_id)) if int(i0.get("collider_id", 0)) != 0 else null
		if blocks_skater(o0) and (i0.normal as Vector3).dot(mv) < -1e-4:
			return {"collider": o0, "position": i0.get("point", feet), "normal": i0.normal, "frac": 0.0}
		skip.append(i0.rid)
	for _i in 8:
		q.exclude = ex
		var m := space.cast_motion(q)
		if m.size() < 2 or float(m[1]) >= 1.0: return {}
		var q2 := PhysicsShapeQueryParameters3D.new(); q2.shape = cap; q2.collision_mask = GUARD_MASK; q2.exclude = ex
		q2.transform = Transform3D(b, q.transform.origin + mv * float(m[1]))
		var info := space.get_rest_info(q2)
		if info.is_empty(): return {}
		var o = instance_from_id(int(info.collider_id)) if int(info.get("collider_id", 0)) != 0 else null
		var nrm: Vector3 = info.get("normal", Vector3.ZERO)
		var touching_at_start := float(m[1]) <= 0.0
		if blocks_skater(o) and not (touching_at_start and nrm.dot(mv) >= 0.0):
			return {"collider": o, "position": info.get("point", feet), "normal": nrm, "frac": float(m[1])}
		ex.append(info.rid)
	return {}

## (7A §5 ★ G-GROUND — the server's half of NEVER BELOW GROUND) the ground (WORLD, skate ice skipped) right above-or-at the
## section's end: a ray down from GROUND_PROBE_UP above b to GROUND_PROBE_DOWN below it; a top surface ABOVE the ice's top = the
## section is under the ground ⇒ refused. (The client's skate.gd ground_guard never lays one; this refuses a forged / lagged one.)
func ground_refusal(a: Vector3, b: Vector3) -> String:
	var space := _space()
	if space == null: return ""
	for p in [b, (a + b) * 0.5]:
		var gy := ground_y(space, p, GROUND_PROBE_UP, GROUND_PROBE_DOWN)
		if not is_nan(gy) and gy > (p as Vector3).y + 0.03: return "under the ground"
	return ""

## the ground height under p (WORLD, skate ice + players skipped), from `up` above p down to `down` below it (NAN = none)
static func ground_y(space: PhysicsDirectSpaceState3D, p: Vector3, up := 1.0, down := 6.0) -> float:
	if space == null: return NAN
	var ex: Array[RID] = []
	for _i in 6:
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * up, p + Vector3.DOWN * down, Layers.WORLD); q.exclude = ex
		var h := space.intersect_ray(q)
		if h.is_empty(): return NAN
		if not blocks_skater(h.collider): ex.append(h.rid); continue
		return float((h.position as Vector3).y)
	return NAN

## (G-WORLD: players' server capsules are skipped — Layers.player_capsule; mp/skatemp R1 11-14: the skater's OWN capsule refused
## every first section online)
func _heads_all() -> Dictionary:
	var out := {}
	for id in test_heads: out[int(id)] = test_heads[id]
	if Net.online():
		for id in Net.names: out[int(id)] = Net._remote_head(id) if id != _me() else _my_head
	return out

func _server_section(id: int, chain: int, idx: int, a, b, n, loops: bool) -> void:
	var why := refusal(id, chain, idx, a, b, n, loops)
	if why == "replay": stats.replays += 1; return
	if why != "":
		stats.refused += 1
		var rw: Dictionary = stats.get("why", {}); rw[why] = int(rw.get(why, 0)) + 1; stats.why = rw
		var ck := "%d:%d" % [id, chain]
		if not bool(chains.get(ck, {}).get("dead", false)):        # say it once per chain (the rest of a batch is a "gap")
			_clog({"ev": "refused", "id": id, "chain": chain, "idx": idx, "why": why})
			if Net.online() and Net.is_server: print("[skate] refused %d chain %d idx %d: %s" % [id, chain, idx, why])   # (mp/skatemp reads why)
			if not chains.has(ck): chains[ck] = {"owner": id, "chain": chain, "last_idx": -1, "last": {}, "water_u": 0.0, "at": a}
			chains[ck].dead = true
			if id == _me(): refused_at[chain] = idx; _drop_from(id, chain, idx)
			elif Net.online(): _sec_refused.rpc_id(id, chain, idx)
		return
	_add(id, chain, idx, a, b, n)
	stats.accepted += 1
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): if int(other) != id: _sec_down.rpc_id(other, id, chain, idx, a, b, n)
	_caps(id)

@rpc("authority", "reliable")
func _sec_refused(chain: int, idx: int) -> void:
	refused_at[chain] = idx
	_drop_from(_me(), chain, idx)

@rpc("authority", "reliable")
func _sec_down(owner: int, chain: int, idx: int, a: Vector3, b: Vector3, n: Vector3) -> void:
	if Net.is_server or not a.is_finite() or not b.is_finite() or not n.is_finite(): return
	if a.distance_to(b) > K.SEC_LEN + K.LEN_TOL_M + 0.01: return
	_add(owner, chain, idx, a, b, n)

@rpc("authority", "reliable")
func _sec_gone(keys: Array) -> void:
	if Net.is_server: return
	for k in keys: _remove(str(k))

@rpc("authority", "unreliable_ordered")
func _sec_melt(m: Dictionary) -> void:                           ## key -> seconds since melting began (-1 = solid again)
	if Net.is_server: return
	var now := _now()
	for k in m:
		if not secs.has(k): continue
		var since := float(m[k])
		secs[k].melt_t = (now - since) if since >= 0.0 else -1.0
		_mm_dirty[int(secs[k].owner)] = true

# ---------------------------------------------------------------- sections
func _space() -> PhysicsDirectSpaceState3D:
	return get_viewport().world_3d.direct_space_state if get_viewport() and get_viewport().world_3d else null

## the object every section body reports as its collider: ONE static Node3D at the origin (XR Tools' player_body reads
## ground_node as a Node3D — a plain Node crashed _update_ground_information; it never moves, so the ground velocity is 0)
var _ice: Node3D
func _ice_node() -> Node3D:
	if _ice == null or not is_instance_valid(_ice):
		_ice = Node3D.new(); _ice.name = "SkateIce"; _ice.set_meta("ice_skate", true); add_child(_ice)
	return _ice

func _add(owner: int, chain: int, idx: int, a: Vector3, b: Vector3, n: Vector3) -> void:
	var k := key_of(owner, chain, idx)
	if secs.has(k): return
	if _shape == null: _shape = BoxShape3D.new(); _shape.size = Vector3(K.SEC_W, K.SEC_H, K.SEC_LEN)
	var rid := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_add_shape(rid, _shape.get_rid())
	PhysicsServer3D.body_set_collision_layer(rid, SEC_LAYER)
	PhysicsServer3D.body_set_collision_mask(rid, 0)
	PhysicsServer3D.body_attach_object_instance_id(rid, _ice_node().get_instance_id())   # a Node3D (XR Tools' ground code to_global()s it)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, K.section_xf(a, b, n))
	if get_viewport() and get_viewport().world_3d: PhysicsServer3D.body_set_space(rid, get_viewport().world_3d.space)
	var now := _now()
	secs[k] = {"owner": owner, "chain": chain, "idx": idx, "a": a, "b": b, "n": n, "c": (a + b) * 0.5, "rid": rid,
		"near_t": now, "melt_t": -1.0, "born": now}
	var ck := "%d:%d" % [owner, chain]
	if not chains.has(ck): chains[ck] = {"owner": owner, "chain": chain, "last_idx": -1, "last": {}, "water_u": 0.0, "at": a}
	var ch: Dictionary = chains[ck]
	ch.n = int(ch.get("n", 0)) + 1; ch.erase("dead_t")
	if idx > int(ch.last_idx): ch.last_idx = idx; ch.last = {"a": a, "b": b, "n": n}
	var cell: Vector3i = K.cell_of(secs[k].c)
	if not _hash.has(cell): _hash[cell] = []
	_hash[cell].append(k)
	_mm_dirty[owner] = true
	if not _q_owner.has(owner): _q_owner[owner] = []
	_q_owner[owner].append(k); _q_world.append(k)
	_centres[k] = secs[k].c
	_solid_n[owner] = int(_solid_n.get(owner, 0)) + 1; _solid_world += 1

## (bugs8d-1121 DK-D8-57b) OFFLINE PERF ONLY (the bot's "skatefill"): n sections of vertical LOOPS (radius r, drifting 0.03 m
## sideways per section so the loops don't coincide) for `owner` from `at` — no server checks — then the caps, as a real skater
func perf_fill(owner: int, n: int, at: Vector3, r := 6.0) -> int:
	var chain := 9000 + owner
	var da := K.SEC_LEN / r
	var pt := func(i: int) -> Vector3:
		var a := float(i) * da
		return at + Vector3(float(i) * 0.03, r - r * cos(a), -r * sin(a))
	for i in n:
		var a: Vector3 = pt.call(i); var b: Vector3 = pt.call(i + 1)
		var ctr := at + Vector3(float(i) * 0.03 + 0.015, r, 0.0)
		_add(owner, chain, i, a, b, (ctr - (a + b) * 0.5).normalized())
	_caps(owner)
	return secs.size()

## melting starts (t) / stops (-1): the solid counters follow
func _melt_mark(s: Dictionary, t: float) -> void:
	var was_solid := float(s.melt_t) < 0.0
	s.melt_t = t
	var now_solid := t < 0.0
	if was_solid == now_solid: return
	var d := 1 if now_solid else -1
	_solid_n[int(s.owner)] = int(_solid_n.get(int(s.owner), 0)) + d; _solid_world += d
	if now_solid: _q_owner[int(s.owner)].append(_key(s)); _q_world.append(_key(s))   # back of the line: it was just sustained
func _key(s: Dictionary) -> String: return key_of(int(s.owner), int(s.chain), int(s.idx))

func _remove(k: String) -> void:
	var s: Dictionary = secs.get(k, {})
	if s.is_empty(): return
	if float(s.melt_t) < 0.0: _solid_n[int(s.owner)] = int(_solid_n.get(int(s.owner), 0)) - 1; _solid_world -= 1
	secs.erase(k); _centres.erase(k)
	var ck := "%d:%d" % [int(s.owner), int(s.chain)]
	if chains.has(ck): chains[ck].n = maxi(int(chains[ck].get("n", 1)) - 1, 0)
	if (s.rid as RID).is_valid(): PhysicsServer3D.free_rid(s.rid)
	var cell: Vector3i = K.cell_of(s.c)
	if _hash.has(cell):
		(_hash[cell] as Array).erase(k)
		if (_hash[cell] as Array).is_empty(): _hash.erase(cell)
	_mm_dirty[int(s.owner)] = true

## a refused section and everything after it in that chain (my predicted ones)
func _drop_from(owner: int, chain: int, idx: int) -> void:
	for k in secs.keys():
		var s: Dictionary = secs[k]
		if int(s.owner) == owner and int(s.chain) == chain and int(s.idx) >= idx: _remove(k)

## (7A sk2, list: 7A — FALL DAMAGE never while skating) is one of player `id`'s OWN solid sections within `r` of `head` (point to
## the section's centreline)? The skater's head rides ~1.7 m over its ice in ANY orientation (a loop, a dive), so r = 2.5 m
## means "my trail is under me". damage.gd's server _fall_tick asks it per head sample: on it ⇒ the fall track re-anchors (no
## landing can be counted from a dive the trail carried you down). OWN ice only: a tentacle swinger / a walker dropping onto
## SOMEONE ELSE's trail still takes the fall. Uses the spatial hash (cells TRAIL_R wide) — cheap at the 1,200-section cap.
const ON_TRAIL_R := 2.5
func on_own_trail(id: int, head: Vector3, r := ON_TRAIL_R) -> bool:
	if not head.is_finite(): return false
	var span := ceili((r + K.SEC_LEN) / K.TRAIL_R)
	var c := K.cell_of(head)
	for dx in range(-span, span + 1): for dy in range(-span, span + 1): for dz in range(-span, span + 1):
		for k in _hash.get(c + Vector3i(dx, dy, dz), []):
			if not secs.has(k): continue
			var s: Dictionary = secs[k]
			if int(s.owner) != id or float(s.melt_t) >= 0.0: continue
			var q := Geometry3D.get_closest_point_to_segment(head, s.a, s.b)
			if q.distance_to(head) <= r: return true
	return false

# ---------------------------------------------------------------- (fb8b-cross-1120) FIRE MELTS THE TRAIL — DK-D8-42 / 43
## server: fire at `at` (a fireball burst, a jet's point) melts every trail section within r of it NOW (no slow melt: the ice is
## gone, its water goes to the chain's puddle like any melt; every peer drops it at once). DK-D8-43: if a melted section was one
## of the CE.SKATER_NEAREST_N sections of its OWNER's trail nearest their feet (within CE.SKATER_NEAR_M) while they are on it,
## their SKATING turns OFF (_melted_off_down → the rig) — they fall from wherever they are. → the melted keys
const CE := preload("res://scripts/cross_element.gd")
var melted_off_log: Array = []         ## server/tests: {id, key, by}
var _melted_off := ""                  ## mine: why the server turned my skating off ("" = it didn't) — the rig takes it
func fire_melt(at: Vector3, r: float, by := -1) -> Array:
	if not _auth() or not at.is_finite() or r <= 0.0: return []
	var hit: Array = []
	var span := ceili((r + K.SEC_LEN) / K.TRAIL_R)
	var c := K.cell_of(at)
	for dx in range(-span, span + 1): for dy in range(-span, span + 1): for dz in range(-span, span + 1):
		for k in _hash.get(c + Vector3i(dx, dy, dz), []):
			if not secs.has(k) or k in hit: continue
			var sc: Dictionary = secs[k]
			if CE.seg_dist(at, sc.a, sc.b) <= r + K.SEC_W * 0.5: hit.append(k)
	if hit.is_empty(): return []
	# DK-D8-43 first (before they're gone): whose nearest sections are these?
	var off := {}
	var heads := _heads_all()
	if not Net.online() and not heads.has(_me()) and _my_head.is_finite(): heads[_me()] = _my_head
	for k in hit:
		var o := int(secs[k].owner)
		if off.has(o) or not heads.has(o): continue
		var hd: Vector3 = heads[o]
		if not hd.is_finite(): continue
		var feet := hd - Vector3(0, K.SEC_H + 1.6, 0)
		if k in nearest_of(o, feet, CE.SKATER_NEAREST_N, CE.SKATER_NEAR_M): off[o] = k
	for k in hit: _melt_away(k)
	stats.fire_melted = int(stats.get("fire_melted", 0)) + hit.size()
	_clog({"ev": "fire_melt", "n": hit.size(), "at": at, "by": by})
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): _sec_gone.rpc_id(other, hit)
	for o in off:
		melted_off_log.append({"id": int(o), "key": off[o], "by": by}); if melted_off_log.size() > 64: melted_off_log.pop_front()
		_clog({"ev": "melted_off", "id": int(o), "key": off[o], "by": by})
		print("[skate] fire melted the ice under %d — skating off" % int(o))
		if Net.online() and Net.is_server and int(o) != _me(): _melted_off_down.rpc_id(int(o), "fire")
		elif int(o) == _me(): _melted_off = "fire"
	return hit

## the n sections of owner's trail nearest feet (within max_m), nearest first
func nearest_of(owner: int, feet: Vector3, n: int, max_m: float) -> Array:
	var best: Array = []
	var span := ceili((max_m + K.SEC_LEN) / K.TRAIL_R)
	var c := K.cell_of(feet)
	for dx in range(-span, span + 1): for dy in range(-span, span + 1): for dz in range(-span, span + 1):
		for k in _hash.get(c + Vector3i(dx, dy, dz), []):
			if not secs.has(k) or int(secs[k].owner) != owner: continue
			var d := CE.seg_dist(feet, secs[k].a, secs[k].b)
			if d <= max_m: best.append([d, k])
	best.sort_custom(func(x, y): return float(x[0]) < float(y[0]))
	return best.slice(0, n).map(func(e): return e[1])

@rpc("authority", "reliable")
func _melted_off_down(why: String) -> void:
	_melted_off = why.left(16)
	_clog({"ev": "melted_off_me", "why": _melted_off})

## the rig: did fire melt the ice from under me? (taken once)
func take_melted_off() -> String:
	var w := _melted_off; _melted_off = ""
	return w

## is the ice under p (feet) — for tests + the rig's "section under the feet within 1 tick"
func ice_under(p: Vector3, depth := 0.3) -> String:
	for k in secs:
		var s: Dictionary = secs[k]
		var xf: Transform3D = K.section_xf(s.a, s.b, s.n)
		var l := xf.affine_inverse() * p
		if absf(l.x) <= K.SEC_W * 0.5 and absf(l.z) <= K.SEC_LEN * 0.5 + 0.01 and l.y >= K.SEC_H * 0.5 - 0.02 and l.y <= K.SEC_H * 0.5 + depth: return k
	return ""

# ---------------------------------------------------------------- tick: persistence, caps, melt, looks
func _physics_process(_delta: float) -> void:
	var now := _now()
	if not _auth() and not _outbox.is_empty() and now - _sent_t >= SEND_S:
		_sent_t = now; _sec_up.rpc_id(1, _outbox, _out_loops); _outbox = []
	if _auth():
		if now - _persist_t >= 1.0 / K.PERSIST_HZ:
			_persist_t = now
			_persist_flush()
			_near = K.near_sections(_hash, _centres, _water_players(), K.TRAIL_R + 1.0)
			_pkeys = secs.keys(); _pi = 0
		_persist_tick(now)
	if not _headless and now - _look_t >= 1.0 / MELT_LOOK_HZ:
		_look_t = now
		_looks(now)

## the Water-equipped players' positions (spec: another element nearby does NOT sustain it)
func _water_players() -> Array:
	var out := []
	for id in test_water:
		if str(test_power.get(id, "water")) == "water": out.append(test_water[id])
	if not Net.online():
		if Net.powers and Net.powers.mine() == "water" and _my_head.is_finite(): out.append(_my_head)
	else:
		for id in Net.names:
			if Net.powers.power_of(id) != "water": continue
			var h: Vector3 = _my_head if id == _me() else Net._remote_head(id)
			if h.is_finite(): out.append(h)
	return out

## PERSISTENCE, AMORTISED (PF1 11-14: one whole pass over 1,200 sections took 2.6–5 ms — a hitch every 200 ms on a host that
## is also the VR client): at each 5 Hz boundary the NEAR set comes from the spatial hash (cost ∝ the sections near Water
## players, not the world) and a snapshot of the keys; every physics tick then updates the next 1/SLICES of them, so each section
## is still judged at ~5 Hz. Melt / gone news is sent once per boundary.
const SLICES := 18
var _near := {}
var _pkeys: Array = []
var _pi := 0
var _p_melt := {}
var _p_gone: Array = []
var _centres := {}                     ## key -> centre (kept by _add / _remove: no per-pass rebuild)
func _persist(now: float) -> void:
	_persist_flush()
	_near = K.near_sections(_hash, _centres, _water_players(), K.TRAIL_R + 1.0)   # heads: +1 m ≈ the feet
	_pkeys = secs.keys(); _pi = 0
	_persist_slice(now, _pkeys.size())                          # (tests / a forced pass: the whole list now)
	_pi = 0; _pkeys = []

## each physics tick: the next slice of the snapshot
func _persist_tick(now: float) -> void:
	if _pkeys.is_empty(): return
	var n := ceili(float(_pkeys.size()) / SLICES)
	_persist_slice(now, n)

func _persist_slice(now: float, n: int) -> void:
	var end := mini(_pi + n, _pkeys.size())
	for ii in range(_pi, end):
		var k: String = _pkeys[ii]
		if not secs.has(k): continue
		var s: Dictionary = secs[k]
		if _near.has(k):
			s.near_t = now
			if float(s.melt_t) >= 0.0: _melt_mark(s, -1.0); _p_melt[k] = -1.0; _mm_dirty[int(s.owner)] = true
			continue
		var since := now - float(s.near_t)
		if since > melt_delay_s and float(s.melt_t) < 0.0:
			_melt_mark(s, now); _p_melt[k] = 0.0; _mm_dirty[int(s.owner)] = true
		if float(s.melt_t) >= 0.0 and now - float(s.melt_t) >= melt_s: _p_gone.append(k)
	_pi = end
	for k in _p_gone: _melt_away(k)
	if not _p_gone.is_empty(): _gone_sent.append_array(_p_gone)
	_p_gone = []

var _gone_sent: Array = []
func _persist_flush() -> void:
	var now := _now()
	if Net.online() and Net.is_server:
		if not _p_melt.is_empty(): for other in Net.names.keys(): _sec_melt.rpc_id(other, _p_melt)
		if not _gone_sent.is_empty(): for other in Net.names.keys(): _sec_gone.rpc_id(other, _gone_sent)
	_p_melt = {}; _gone_sent = []
	_puddles(now)

func _puddles(now: float) -> void:
	# the puddles: each chain's melted water, once there is enough of it (or its last section is gone)
	var wc = Net.powers.water if Net.powers else null
	for ck in chains.keys():
		var ch: Dictionary = chains[ck]
		var alive := int(ch.get("n", 0)) > 0                      # (a counter: scanning every section per chain was O(n²))
		if float(ch.water_u) >= PUDDLE_MIN_U or (not alive and float(ch.water_u) > 1e-4):
			if wc and wc.has_method("melt_puddle"): wc.melt_puddle(ch.at, float(ch.water_u), true)   # (7A) falls to the ground + dries fast
			stats.puddle_u = float(stats.puddle_u) + float(ch.water_u)
			_clog({"ev": "puddle", "chain": ck, "u": snappedf(float(ch.water_u), 0.001), "at": ch.at})
			ch.water_u = 0.0
		if not alive and float(ch.water_u) <= 1e-4 and now - float(ch.get("dead_t", now)) > 5.0: chains.erase(ck)
		elif not alive and not ch.has("dead_t"): ch.dead_t = now

func _melt_away(k: String) -> void:
	var s: Dictionary = secs.get(k, {})
	if s.is_empty(): return
	var ck := "%d:%d" % [int(s.owner), int(s.chain)]
	if chains.has(ck):
		chains[ck].water_u = float(chains[ck].water_u) + K.SEC_WATER_U
		chains[ck].at = s.c
	stats.melted += 1
	_remove(k)

## G-CAP: over a cap the OLDEST of that player (then of the world) starts melting now. Insertion-ordered queues of the SOLID
## sections (lazy: melting / gone keys are skipped when they reach the front) — O(1) per section; the first version sorted
## every section on every accept (PF1: 0.6 ms a section at the cap).
var _q_owner := {}                     ## owner -> [keys] in the order they were added
var _q_world: Array = []
var _solid_n := {}                     ## owner -> solid (not melting) count
var _solid_world := 0
func _solid(k: String) -> bool: return secs.has(k) and float(secs[k].melt_t) < 0.0
func _caps(id: int) -> void:
	var now := _now()
	if _q_world.size() > 4 * K.MAX_SEC_WORLD:                    # stale entries (gone / re-queued after a refreeze): compact
		_q_world = _q_world.filter(func(k): return _solid(k))
		for o in _q_owner: _q_owner[o] = (_q_owner[o] as Array).filter(func(k): return _solid(k))
	var q: Array = _q_owner.get(id, [])
	while int(_solid_n.get(id, 0)) > K.MAX_SEC_PLAYER and not q.is_empty():
		var k: String = q.pop_front()
		if _solid(k): _force_melt(k, now)
	while _solid_world > K.MAX_SEC_WORLD and not _q_world.is_empty():
		var k2: String = _q_world.pop_front()
		if _solid(k2): _force_melt(k2, now)

func _force_melt(k: String, now: float) -> void:
	var s: Dictionary = secs[k]
	_melt_mark(s, now)
	s.near_t = now - melt_delay_s - 1.0; stats.capped += 1
	_mm_dirty[int(s.owner)] = true

func send_all_to(peer: int) -> void:
	if not (Net.online() and Net.is_server): return
	var m := {}; var now := _now()
	for k in secs:
		var s: Dictionary = secs[k]
		_sec_down.rpc_id(peer, int(s.owner), int(s.chain), int(s.idx), s.a, s.b, s.n)
		if float(s.melt_t) >= 0.0: m[k] = now - float(s.melt_t)
	if not m.is_empty(): _sec_melt.rpc_id(peer, m)

func peer_gone(id: int) -> void:
	_bucket.erase(id)                                             # their trail stays: persistence is by distance

func count_of(owner: int) -> int:
	var n := 0
	for k in secs: if int(secs[k].owner) == owner: n += 1
	return n

func describe() -> Dictionary:
	var melting := 0
	for k in secs: if float(secs[k].melt_t) >= 0.0: melting += 1
	return {"sections": secs.size(), "melting": melting, "chains": chains.size(), "stats": stats.duplicate()}

func _exit_tree() -> void:
	for k in secs.keys(): _remove(k)

# ---------------------------------------------------------------- looks (placeholder: a pale translucent ice slab, MultiMesh)
## (7A §5 "lag spike on first skate use") the look is ONE static material + ONE box mesh, built once and DRAWN ONCE under the
## loading cover by FxWarm (fx_warm.gd: every effect is warm before its first use) — the first trail no longer builds its pipeline
## mid-play. GUARD: unit/skate_node_unit PW1 (registered, the warm node uses the SAME material object the trail draws with).
static var _mat: StandardMaterial3D
static func _material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.albedo_color = Color(0.78, 0.9, 1.0, 0.82); _mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.roughness = 0.08; _mat.metallic_specular = 0.9
		_mat.emission_enabled = true; _mat.emission = Color(0.35, 0.55, 0.75); _mat.emission_energy_multiplier = 0.25
	return _mat

func _looks(now: float) -> void:
	var owners := {}
	for k in secs:
		var s: Dictionary = secs[k]
		if float(s.melt_t) >= 0.0: _mm_dirty[int(s.owner)] = true   # melting: rescale every look tick
		owners[int(s.owner)] = true
	for o in _mm.keys():
		if not owners.has(o):                                     # (7A §5 the trail must cost little) nobody's ice left: FREE its looks
			var m0 = _mm[o]
			if m0 != null and is_instance_valid(m0): (m0 as Node).queue_free()
			_mm.erase(o); _mm_dirty.erase(o)
	for o in _mm_dirty.keys():
		var mmi: MultiMeshInstance3D = _mm.get(o)
		if mmi == null or not is_instance_valid(mmi):
			mmi = MultiMeshInstance3D.new(); mmi.name = "SkateTrail%d" % int(o)
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
			var bm := BoxMesh.new(); bm.size = Vector3(K.SEC_W, K.SEC_H, K.SEC_LEN); bm.material = _material()
			mm.mesh = bm; mm.instance_count = K.MAX_SEC_PLAYER + 64
			mmi.multimesh = mm; mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = MMI_VIS_END; mmi.visibility_range_end_margin = 10.0   # (7A) far trails never draw
			var w: Node = Net.world if Net.world and Net.world.is_inside_tree() else self
			w.add_child(mmi); _mm[o] = mmi
		var mm2: MultiMesh = mmi.multimesh
		var i := 0
		var lo := Vector3.INF; var hi := -Vector3.INF
		for k in secs:
			var s: Dictionary = secs[k]
			if int(s.owner) != int(o) or i >= mm2.instance_count: continue
			var xf: Transform3D = K.section_xf(s.a, s.b, s.n)
			if float(s.melt_t) >= 0.0:
				var sc := clampf(1.0 - (now - float(s.melt_t)) / melt_s, 0.05, 1.0)
				xf.basis = xf.basis.scaled_local(Vector3(sc, sc, 1.0))
			mm2.set_instance_transform(i, xf); i += 1
			lo = lo.min(s.c); hi = hi.max(s.c)
		mm2.visible_instance_count = i
		if i > 0: mm2.custom_aabb = AABB(lo - Vector3.ONE * 2.0, (hi - lo) + Vector3.ONE * 4.0)   # MultiMesh culling: the real extent
		_mm_dirty.erase(o)

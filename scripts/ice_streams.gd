extends Node
## ICE STREAMS — the BLIZZARD and the ICE PILLARS it builds (6C ice W7, list: none). /root/Net/Powers/IceStreams.
## THE plan research/water_ice_plan_2026-11-14.md §W7; Zeke's 11-14 answers override it (numbers + pure maths: water_power.gd
## W7 block). Q1 co-op blizzard: frozen 2 s after the last contact, then thaw over 4 s · co-op pillar 6 m in 7 s · Q2 output
## only from a READY icicle; B+Y cancels it (the rig) · Q13 a GROWING PILLAR LIFTS whoever stands on it · Q14 FREE ice.
##
## AUTHORITY (fire's / water jets' pattern): a client only REPORTS its live streams at 10 Hz (_bliz_up: [{at, dir, kind}] —
## "one" per hand or ONE "joined" for my two hands together); the SERVER (offline: me) re-checks them (water equipped, not
## FROZEN, the mouth within reach of the hand pose it last saw, a legal kind, ≤ 2 streams) and owns everything they do:
##   * CO-OP: two players' JOINED streams whose mouths are ≤ BLIZ_COOP_JOIN_M apart and aimed within COOP_ANG_DEG = ONE co-op
##     stream (4 hands — the same agreement numbers as the W5 co-op mega, coop_cast/ice_coop; streams need no charge or
##     release agreement, so the coordinator itself is not used).
##   * SLOW: each target in a stream's cone (unoccluded: a wall between = no contact) gets status_fx.bliz_touch(Σ rates, max
##     cap) — status_fx's accumulator grows / wears off / freezes (co-op) / thaws. Never the caster's own body.
##   * PUSH: loose props in the cone are pushed along the stream, NEVER upward (bliz_push clamps F.y ≤ 0 [spec]).
##   * PILLARS: the stream's ray landing on GROUND (normal.y ≥ 0.5) within BLIZ_REACH_M grows a pillar out of that point,
##     back toward the caster (an angled aim = a leaning pillar / ramp, never flatter than 35°). It is ONE AnimatableBody3D of
##     PILLAR_SEGS stacked, tapered CYLINDERS (primitives only), built at its FULL length but BURIED at spawn and RISING out of
##     the ground along its axis: growth is a kinematic MOVE, so whoever stands on top rides it up like a lift (the rig's
##     player_body follows a non-rigid ground's motion — no depenetration pops, no tunnelling, no launch when it stops), and
##     no collider is ever rebuilt (Jolt compound rebuilds are O(n²) — godot-engine-pitfalls). The melt is the same move in
##     reverse: solid 10 s after the last feed, then it sinks back over 20 s and becomes a PUDDLE of its water content
##     (ledger "ice" — new, free water). A stream landing on (or next to) a pillar feeds THAT one: rebuild + the timer resets.
##   GUARDS (Zeke 11-12 "every root cause gets a guard", the world-wide spawn rule):
##     G-SPAWN  the buried pillar may not overlap any prop / player / loose body at spawn (else no pillar, logged)
##     G-EDGE   the flat top is never narrower than PILLAR_TOP_MIN_R (0.3 m) — nobody is left on a knife edge
##     G-CEIL   a pillar stops rising when its tip is within PILLAR_HEADROOM_M of a ceiling / overhang (it never crushes
##              a rider into one) — growth resumes if the obstacle goes
##     G-CAP    ≤ 6 pillars per player, ≤ 30 in the world (the oldest starts melting at once)
## Everyone sees streams (_bliz_down, 10 Hz) and pillars (_pillar_down on change; clients EXTRAPOLATE the length at the
## sent rate, so a 10 Hz update never steps the collider under a rider).
const W := preload("res://scripts/water_power.gd")
const FX := preload("res://scripts/water_fx.gd")         ## (7A) ice pillar prisms + the blizzard spray
const SEND_S := 0.1
const PILLAR_LAYER := 1                ## the world layer: players + props stand on it, ice + fire hit it
const WORLD_MASK := 1                  ## stream rays: the world (incl. pillars)
const PROP_MASK := 1 << 2
const BODY_MASK := (1 << 2) | (1 << 16) | (1 << 24)   ## props, held, sky car: what a buried pillar may NOT overlap at spawn
const PLAYER_MASK_EXTRA := 0           ## players are checked by head position (they are CharacterBodies on their own layers)
const REACH_SLACK_M := 2.5             ## server: a stream's mouth within this of the hand / head it last saw
const PILLAR_HEADROOM_M := 2.0         ## G-CEIL: clear space kept above a rising tip (a standing rider)
const FEED_TTL_S := 0.15               ## a pillar counts as FED if a stream touched it within this

var streams := {}                      ## server: id -> {list: [{at, dir, kind}], t}
var seen := {}                         ## everyone: id -> {list, t} (looks)
var pillars := {}                      ## everyone: pid -> {owner, kind, base, axis, len, rate, t, body, ...server fields}
var log: Array = []
var stats := {"refused": 0, "touched": 0, "pushed": 0, "spawned": 0, "spawn_refused": 0, "fed": 0, "melted": 0,
	"capped": 0, "ceiling": 0, "coop": 0, "puddle_u": 0.0}
var test_targets := {}                 ## tests (offline): fake id -> head position (as ice_casts.test_targets)
var test_streams := {}                 ## tests (offline): fake id -> [{at, dir, kind}] reported every tick (a bot's streams)
var solid_s := W.PILLAR_SOLID_S        ## (tests shorten these; the pure maths pins the real numbers)
var melt_s := W.PILLAR_MELT_S
var _mine: Array = []
var _sent_t := 0.0
var _sent_any := false
var _pseq := 0
var _my_head := Vector3.INF
var _send_t := 0.0
var _headless := DisplayServer.get_name() == "headless"

func _clog(e: Dictionary) -> void:
	log.append(e)
	if log.size() > 200: log.pop_front()
func _auth() -> bool: return not Net.online() or Net.is_server
func _now() -> float: return Time.get_ticks_msec() / 1000.0
func _world() -> Node: return Net.world if Net.world and Net.world.is_inside_tree() else self
func _status():
	return Net.powers.status if Net.powers else null
func set_my_head(h: Vector3) -> void: _my_head = h

# ---------------------------------------------------------------- the local caster (rig)
## my live streams this tick ([] = none). Sent at 10 Hz while any, once more when they stop.
func stream(list: Array) -> void:
	_mine = list
	var now := _now()
	if list.is_empty() and not _sent_any: return
	if not list.is_empty() and now - _sent_t < SEND_S: return
	_sent_t = now; _sent_any = not list.is_empty()
	var w := _wire(list)
	if _auth(): _server_streams(Net.powers.my_key(), w)
	else: _bliz_up.rpc_id(1, w)

func _wire(list: Array) -> Array:
	var w := []
	for s in list: w.append([s.at, s.dir, str(s.kind)])
	return w

@rpc("any_peer", "unreliable_ordered")
func _bliz_up(w: Array) -> void:
	if not Net.is_server: return
	var id := multiplayer.get_remote_sender_id()
	if not Net.names.has(id) or not Net._rate_ok(id, "flame"): return
	_server_streams(id, w)

func stream_refusal(id: int, w: Array) -> String:
	if Net.powers and Net.powers.cast_lock(id) != "": return Net.powers.cast_lock(id)   # (d7a-calibcast-1115) no casting while calibrating
	if w.size() > 2: return "too many streams"
	if not Net.online():
		if Net.powers.mine() != "water" and not test_streams.has(id): return "doesn't have water"
	elif Net.powers.power_of(id) != "water": return "doesn't have water"
	var st = _status()
	if st and st.frozen_of(id): return "frozen"
	for s in w:
		if not (s is Array) or s.size() < 3 or not (s[0] is Vector3) or not (s[1] is Vector3): return "bad numbers"
		if not (s[0] as Vector3).is_finite() or not (s[1] as Vector3).is_finite() or (s[1] as Vector3).length() < 0.1: return "bad numbers"
		if not (str(s[2]) in ["one", "joined"]): return "bad kind"   # co-op is the SERVER's grouping, never a client's claim
		if Net.online():
			var r = Net._remotes.get(id)
			if r != null and not (r._buf as Array).is_empty():
				var hp: Vector3 = r._buf.back()[1].origin
				if hp.distance_to(s[0]) > REACH_SLACK_M: return "out of reach"
	return ""

func _server_streams(id: int, w: Array) -> void:
	var why := stream_refusal(id, w)
	if why != "":
		stats.refused += 1; _clog({"ev": "refused", "id": id, "why": why}); streams.erase(id)
		if Net.online() and Net.is_server and _ref_ok("stream%d%s" % [id, why]): print("[ice] stream refused %d: %s" % [id, why])   # (mp/blizmp reads why; ≤ 1 per 3 s each)
		return
	var list := []
	for s in w: list.append({"at": s[0], "dir": (s[1] as Vector3).normalized(), "kind": str(s[2])})
	if list.is_empty(): streams.erase(id)
	else: streams[id] = {"list": list, "t": _now()}

# ---------------------------------------------------------------- server tick
func _physics_process(delta: float) -> void:
	var now := _now()
	for id in test_streams: _server_streams(int(id), _wire(test_streams[id]))
	if _auth():
		for id in streams.keys(): if now - float(streams[id].t) > W.BLIZ_TTL_S: streams.erase(id)
		var groups := _groups()
		_contacts(groups)
		_feed(groups, now)
		_pillar_tick(delta, now)
		_broadcast(now)
	else:
		for id in seen.keys(): if now - float(seen[id].t) > 1.0: seen.erase(id)
		_client_pillars(now)
	_draw_streams()

## the streams as acting units: [{ids, at, dir, kind, key}] — two players' joined streams aimed together = ONE co-op unit
func _groups() -> Array:
	var units := []
	for id in streams:
		var list: Array = streams[id].list
		for i in list.size(): units.append({"ids": [int(id)], "at": list[i].at, "dir": list[i].dir, "kind": list[i].kind, "key": "%d:%d" % [int(id), i]})
	var used := {}
	var out := []
	for a in units.size():
		if used.has(a): continue
		var ua: Dictionary = units[a]
		if str(ua.kind) == "joined":
			for b in range(a + 1, units.size()):
				var ub: Dictionary = units[b]
				if used.has(b) or str(ub.kind) != "joined" or int(ub.ids[0]) == int(ua.ids[0]): continue
				if W.bliz_coop_ok(ua.at, ua.dir, ub.at, ub.dir):
					used[b] = true
					var keys := [str(ua.key), str(ub.key)]; keys.sort()
					ua = {"ids": [int(ua.ids[0]), int(ub.ids[0])], "at": ((ua.at as Vector3) + (ub.at as Vector3)) * 0.5,
						"dir": ((ua.dir as Vector3) + (ub.dir as Vector3)).normalized(), "kind": "coop", "key": "coop:" + "+".join(keys)}
					stats.coop += 1
					break
		out.append(ua)
	return out

func _space() -> PhysicsDirectSpaceState3D:
	return get_viewport().world_3d.direct_space_state if get_viewport() and get_viewport().world_3d else null

func _heads() -> Dictionary:
	var heads := {}
	for id in test_targets: heads[int(id)] = test_targets[id]
	if Net.online():
		for id in Net.names: heads[int(id)] = Net._remote_head(id) if id != Net.powers.my_key() else _my_head
	return heads

## a clear line from the stream's mouth to p (walls cut a stream — the 5A first-wall rule)
func _clear(space: PhysicsDirectSpaceState3D, a: Vector3, p: Vector3) -> bool:
	if space == null: return true
	return _ray(space, a, p).is_empty()

## a WORLD ray that looks THROUGH players' server capsules (mp6c-1114, mp/blizmp T1/C1): on the dedicated server every player
## is a remote_avatar capsule (AnimatableBody3D) on the WORLD layer, head → head − 1.7 m — the target's OWN capsule hid its
## head/chest/legs from every stream (no slow, no freeze, ever, online), a stream down onto someone could grow a pillar on their
## capsule, and a tall rider's capsule over a pillar's tip read as a ceiling (G-CEIL). Players aren't walls / ground / ceilings.
func _ray(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, exclude: Array[RID] = []) -> Dictionary:
	return Layers.world_ray(space, a, b, WORLD_MASK, exclude)

func _contacts(groups: Array) -> void:
	var st = _status()
	var space := _space()
	var heads := _heads()
	var touch := {}                    ## id -> [kinds]
	for g in groups:
		for id in heads:
			if int(id) in (g.ids as Array): continue                 # never my own body
			var head: Vector3 = heads[id]
			if not head.is_finite(): continue
			for p in [head, head - Vector3(0, 0.6, 0), head - Vector3(0, 1.2, 0)]:
				if W.bliz_in_cone(g.at, g.dir, g.kind, p) >= 0.0 and _clear(space, g.at, p):
					if not touch.has(id): touch[id] = []
					touch[id].append(str(g.kind)); break
		if space != null: _push_props(space, g)
	for id in touch:
		var rc: Array = W.bliz_combine(touch[id])
		stats.touched += 1
		if st: st.bliz_touch(int(id), float(rc[0]), float(rc[1]))
		_douse(int(id))

## (fb8a_spar2_1119, Zeke 11-19) the water BLIZZARD jet puts a BURNING player out — the same server hook every water cast uses
## (water_casts.douse_player → fire_casts.extinguish_player). The ICE BALL and the ICICLE (ice_casts.gd) deliberately do NOT.
func _douse(id: int) -> void:
	var wc = Net.powers.get("water") if Net.powers else null
	if wc != null and wc.has_method("douse_player"): wc.douse_player(id, "blizzard")

func _push_props(space: PhysicsDirectSpaceState3D, g: Dictionary) -> void:
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new()
	sp.radius = W.BLIZ_REACH_M * 0.5 + 0.5
	q.shape = sp; q.transform = Transform3D(Basis(), (g.at as Vector3) + (g.dir as Vector3) * W.BLIZ_REACH_M * 0.5)
	q.collision_mask = PROP_MASK
	for h in space.intersect_shape(q, 16):
		var b = h.collider
		if not (b is RigidBody3D) or (b as RigidBody3D).freeze: continue
		if W.bliz_in_cone(g.at, g.dir, g.kind, (b as RigidBody3D).global_position) < 0.0: continue
		(b as RigidBody3D).sleeping = false                      # a resting prop must wake (a force alone doesn't, in Jolt)
		PhysSafe.force((b as RigidBody3D), W.bliz_push(g.dir, g.kind), "ice_streams.gd:_push_props")
		stats.pushed += 1

# ---------------------------------------------------------------- pillars (server)
func _feed(groups: Array, now: float) -> void:
	var space := _space()
	if space == null: return
	for g in groups:
		var h := _ray(space, g.at, (g.at as Vector3) + (g.dir as Vector3) * W.BLIZ_REACH_M)
		if h.is_empty(): continue
		var pid := -1
		var col = h.collider
		if col is Node and (col as Node).has_meta("ice_pillar"): pid = int((col as Node).get_meta("ice_pillar"))
		if pid < 0:
			for k in pillars:
				var p: Dictionary = pillars[k]
				if str(p.key) == str(g.key) and (p.base as Vector3).distance_to(h.position) <= W.PILLAR_SNAP_M: pid = int(k); break
		if pid >= 0 and pillars.has(pid):
			var p: Dictionary = pillars[pid]
			p.fed_t = now; stats.fed += 1
			continue
		var axis := W.pillar_axis(g.dir, h.normal)
		if axis == Vector3.ZERO: continue
		_spawn_pillar(int(g.ids[0]), str(g.key), str(g.kind), h.position, axis, now)

## the pillar's body transform for a length: Y = the axis, origin = the TIP (base + axis × len); the shapes hang below it
static func pillar_xf(base: Vector3, axis: Vector3, length: float) -> Transform3D:
	var y := axis.normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	return Transform3D(Basis(x, y, x.cross(y)), base + y * length)

func _spawn_pillar(owner: int, key: String, kind: String, base: Vector3, axis: Vector3, now: float) -> int:
	# G-CAP: the oldest of this player's (then the world's) starts melting at once
	var mine := []
	for k in pillars: if int(pillars[k].owner) == owner and not bool(pillars[k].get("melting", false)): mine.append(k)
	if mine.size() >= W.PILLAR_MAX_PER: _melt_now(mine[0], now); stats.capped += 1
	if pillars.size() >= W.PILLAR_MAX_WORLD: _melt_now(pillars.keys()[0], now); stats.capped += 1
	var why := spawn_refusal(kind, base, axis)
	if why != "":
		stats.spawn_refused += 1
		if _ref_ok(key + why): _clog({"ev": "spawn_refused", "key": key, "why": why, "at": base}); print("[ice] pillar refused at %s: %s" % [str(base), why])
		return -1
	_pseq += 1
	var pid := _pseq
	pillars[pid] = {"owner": owner, "key": key, "kind": kind, "base": base, "axis": axis, "len": 0.0, "rate": 0.0,
		"fed_t": now, "len_at_feed": 0.0, "water": 0.0, "t": now, "born": now, "body": null, "sent_rate": INF, "sent_t": -INF,
		"ceil_said": false, "melting": false}
	pillars[pid].body = _make_body(pid, kind, base, axis, 0.0)
	stats.spawned += 1
	_clog({"ev": "pillar", "pid": pid, "key": key, "kind": kind, "at": base, "axis": axis})
	sfx("pillar", base)
	return pid

var _ref_t := {}
func _ref_ok(k: String) -> bool:
	var now := Time.get_ticks_msec()
	if now - int(_ref_t.get(k, -100000)) < 3000: return false
	_ref_t[k] = now; return true

## G-SPAWN: the buried pillar (at length 0) may not overlap a prop / held thing / loose body, and no player may stand INSIDE
## its footprint below the ground. "" = ok. (A player standing ON the spot is fine — the pillar lifts them [Q13].)
func spawn_refusal(kind: String, base: Vector3, axis: Vector3) -> String:
	var space := _space()
	if space == null: return ""
	var xf := pillar_xf(base, axis, -0.01)                       # 1 cm deeper: flush contact on the floor is not an overlap
	var L := W.pillar_len_max(kind)
	for i in W.PILLAR_SEGS:
		var cs := CylinderShape3D.new(); cs.radius = maxf(W.pillar_seg_r(kind, i) - 0.006, 0.01); cs.height = L / W.PILLAR_SEGS
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = cs
		q.transform = xf * Transform3D(Basis(), Vector3(0, -L + (i + 0.5) * L / W.PILLAR_SEGS, 0))
		q.collision_mask = BODY_MASK
		for h in space.intersect_shape(q, 4):
			var c = h.collider
			if c is StaticBody3D or (c is Node and (c as Node).has_meta("ice_pillar")): continue
			if c is RigidBody3D and (c as RigidBody3D).freeze and not (c as Node).has_meta("prop"): continue
			return "overlaps %s" % str((c as Node).name if c is Node else c)
	return ""

func _make_body(pid: int, kind: String, base: Vector3, axis: Vector3, length: float) -> AnimatableBody3D:
	var b := AnimatableBody3D.new()
	b.name = "IcePillar%d" % pid
	b.collision_layer = PILLAR_LAYER; b.collision_mask = 0
	b.sync_to_physics = true
	b.set_meta("ice_pillar", pid)
	var L := W.pillar_len_max(kind)
	for i in W.PILLAR_SEGS:
		var cs := CollisionShape3D.new(); var cy := CylinderShape3D.new()
		cy.radius = W.pillar_seg_r(kind, i); cy.height = L / W.PILLAR_SEGS
		cs.shape = cy; cs.position = Vector3(0, -L + (i + 0.5) * L / W.PILLAR_SEGS, 0)
		b.add_child(cs)
		if not _headless:
			var mi := MeshInstance3D.new()                          # (7A, Zeke 21:05 "bamboo shoot"): a 6-sided ICE prism, tapered
			var r_top: float = W.pillar_seg_r(kind, i + 1) if i + 1 < W.PILLAR_SEGS else W.pillar_top_r(kind)
			mi.mesh = FX.pillar_seg_mesh(cy.radius, maxf(r_top, W.PILLAR_TOP_MIN_R), cy.height, pid * 13 + i)
			mi.material_override = FX.ice_material(); mi.position = cs.position
			mi.rotation.y = 0.37 * i                                   # facets twist a little per segment (not one smooth tube)
			b.add_child(mi)
	_world().add_child(b)
	b.global_transform = pillar_xf(base, axis, length)
	return b

# ---------------------------------------------------------------- (fb8b-cross-1120) DK-D8-42 FIRE MELTS PILLARS
## server: fire at `at` (a fireball burst, points along a fire jet) within r of a pillar's surface starts its melt NOW and fast:
## it shrinks away over CE.PILLAR_FIRE_MELT_S (its water still becomes the puddle). A blizzard still feeding it re-freezes it
## (the feed wins while it touches, like the thaw rule). → pillar ids it melted
const CE := preload("res://scripts/cross_element.gd")
func fire_melt(at: Vector3, r: float) -> Array:
	if not _auth() or not at.is_finite(): return []
	var now := _now()
	var out: Array = []
	for pid in pillars.keys():
		var p: Dictionary = pillars[pid]
		var tip: Vector3 = (p.base as Vector3) + (p.axis as Vector3) * float(p.len)
		if CE.seg_dist(at, p.base, tip) > r + W.pillar_base_r(str(p.kind)): continue
		if float(p.get("fire_melt_s", -1.0)) < 0.0:
			_melt_now(pid, now)
			p.fire_melt_s = CE.PILLAR_FIRE_MELT_S
			stats.fire_melted = int(stats.get("fire_melted", 0)) + 1
			_clog({"ev": "fire_melt", "pid": pid, "at": at})
		out.append(pid)
	return out

func _melt_now(pid, now: float) -> void:
	if not pillars.has(pid): return
	var p: Dictionary = pillars[pid]
	p.fed_t = now - solid_s; p.len_at_feed = float(p.len)

func _pillar_tick(dt: float, now: float) -> void:
	var space := _space()
	for pid in pillars.keys():
		var p: Dictionary = pillars[pid]
		var fed := now - float(p.fed_t) <= FEED_TTL_S
		var was := float(p.len)
		var length := was
		p.melting = false
		if fed:
			p.erase("fire_melt_s")                                     # (fb8b-cross) a feeding blizzard re-freezes it
			if was < W.pillar_len_max(str(p.kind)) - 1e-4:
				if _headroom(space, p, was):
					length = minf(was + W.pillar_rate(str(p.kind)) * dt, W.pillar_len_max(str(p.kind)))
				elif not bool(p.get("ceil_said", false)):
					p.ceil_said = true; stats.ceiling += 1; _clog({"ev": "ceiling", "pid": pid, "len": snappedf(was, 0.01)})
			p.len_at_feed = length
			p.water = maxf(float(p.water), W.pillar_water(str(p.kind), length))
		else:
			var since := now - float(p.fed_t)
			var ms := float(p.get("fire_melt_s", melt_s)) if float(p.get("fire_melt_s", -1.0)) > 0.0 else melt_s   # (fb8b-cross) fire melts fast
			length = W.pillar_melt_len(float(p.len_at_feed), since, solid_s, ms)
			p.melting = since > solid_s
			if since >= solid_s + ms or length <= 1e-4:
				_end_pillar(int(pid), now); continue
		p.len = length
		p.rate = (length - was) / maxf(dt, 1e-4)
		if bool(p.get("ceil_said", false)) and length > was + 1e-5: p.ceil_said = false
		if is_instance_valid(p.body): (p.body as AnimatableBody3D).global_transform = pillar_xf(p.base, p.axis, length)

## G-CEIL: is there PILLAR_HEADROOM_M of clear space above the tip (along the axis)? A rider is never crushed into a ceiling.
func _headroom(space: PhysicsDirectSpaceState3D, p: Dictionary, length: float) -> bool:
	if space == null: return true
	var tip: Vector3 = (p.base as Vector3) + (p.axis as Vector3) * length
	var ex: Array[RID] = []
	if is_instance_valid(p.body): ex.append((p.body as CollisionObject3D).get_rid())
	return _ray(space, tip + (p.axis as Vector3) * 0.02, tip + (p.axis as Vector3) * (PILLAR_HEADROOM_M + 0.05), ex).is_empty()

func _end_pillar(pid: int, _now_s: float) -> void:
	var p: Dictionary = pillars.get(pid, {})
	if p.is_empty(): return
	pillars.erase(pid)                                           # first: it can never end twice
	if is_instance_valid(p.body): (p.body as Node).queue_free()
	stats.melted += 1
	var u := float(p.water)
	var wc = Net.powers.water if Net.powers else null
	if u > 1e-4 and wc and wc.has_method("melt_puddle"): wc.melt_puddle(p.base, u)
	stats.puddle_u = float(stats.puddle_u) + u
	_clog({"ev": "melted", "pid": pid, "u": snappedf(u, 0.001), "at": p.base})
	sfx("melt", p.base)
	if Net.online() and Net.is_server:
		for other in Net.names.keys(): _pillar_gone.rpc_id(other, pid)

# ---------------------------------------------------------------- network (server → everyone)
func _broadcast(now: float) -> void:
	if not (Net.online() and Net.is_server): return
	for pid in pillars:
		var p: Dictionary = pillars[pid]
		var r := snappedf(float(p.rate), 0.01)
		if absf(r - float(p.sent_rate)) > 0.02 or (absf(r) > 0.0 and now - float(p.sent_t) > 0.5):
			p.sent_rate = r; p.sent_t = now
			for other in Net.names.keys(): _pillar_down.rpc_id(other, pid, str(p.kind), p.base, p.axis, float(p.len), r)
	if now - _send_t < SEND_S: return
	_send_t = now
	var w := {}
	for id in streams: w[int(id)] = _wire(streams[id].list)
	if w.is_empty() and seen.is_empty(): return
	seen = {}
	for id in w: seen[id] = {"list": w[id], "t": now}
	for other in Net.names.keys(): _bliz_down.rpc_id(other, w)

@rpc("authority", "unreliable_ordered")
func _bliz_down(w: Dictionary) -> void:
	var now := _now()
	seen = {}
	for id in w: seen[int(id)] = {"list": w[id], "t": now}

@rpc("authority", "reliable")
func _pillar_down(pid: int, kind: String, base: Vector3, axis: Vector3, length: float, rate: float) -> void:
	if Net.is_server or not base.is_finite() or not axis.is_finite() or not (kind in W.PILLAR): return
	var p: Dictionary = pillars.get(pid, {})
	if p.is_empty():
		p = {"owner": 0, "key": "", "kind": kind, "base": base, "axis": axis.normalized(), "body": null}
		p.body = _make_body(pid, kind, base, axis.normalized(), length)
		pillars[pid] = p
	p.len = clampf(length, 0.0, W.pillar_len_max(kind)); p.rate = rate; p.t = _now()

@rpc("authority", "reliable")
func _pillar_gone(pid: int) -> void:
	var p: Dictionary = pillars.get(pid, {})
	pillars.erase(pid)
	if not p.is_empty() and is_instance_valid(p.body): (p.body as Node).queue_free()

## clients: the length extrapolated at the server's rate (smooth under a rider between 10 Hz words)
func _client_pillars(now: float) -> void:
	for pid in pillars:
		var p: Dictionary = pillars[pid]
		var l := clampf(float(p.len) + float(p.rate) * minf(now - float(p.t), 1.0), 0.0, W.pillar_len_max(str(p.kind)))
		if is_instance_valid(p.body): (p.body as AnimatableBody3D).global_transform = pillar_xf(p.base, p.axis, l)

func send_all_to(peer: int) -> void:
	if not (Net.online() and Net.is_server): return
	for pid in pillars:
		var p: Dictionary = pillars[pid]
		_pillar_down.rpc_id(peer, pid, str(p.kind), p.base, p.axis, float(p.len), float(p.rate))

func peer_gone(id: int) -> void:
	streams.erase(id); seen.erase(id)

func describe() -> Dictionary:
	var ps := []
	for pid in pillars: ps.append({"pid": pid, "kind": pillars[pid].kind, "len": snappedf(float(pillars[pid].len), 0.01)})
	return {"streams": streams.size(), "pillars": ps, "stats": stats.duplicate()}

# ---------------------------------------------------------------- looks (placeholders: primitives) + sounds
var _mat: StandardMaterial3D
var _smat: StandardMaterial3D
func _material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new(); _mat.albedo_color = Color(0.78, 0.92, 1.0, 0.85)
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; _mat.roughness = 0.15; _mat.metallic_specular = 0.9
	return _mat

var _cones := {}                       ## "id:i" -> MeshInstance3D
var _loops := {}                       ## "id:i" -> AudioStreamPlayer3D
func _draw_streams() -> void:
	if _headless: return
	var live := {}
	var all := {}
	var src: Dictionary = seen if not _auth() else {}
	if _auth():
		for id in streams: src[id] = {"list": _wire(streams[id].list)}
	for id in src: all[id] = src[id].list
	if Net.online() and not Net.is_server: all[Net.powers.my_key()] = _wire(_mine)   # mine at once, not after a round trip
	for id in all:
		var list: Array = all[id]
		for i in list.size():
			var k := "%d:%d" % [int(id), i]; live[k] = true
			var at: Vector3 = list[i][0]; var dir: Vector3 = (list[i][1] as Vector3).normalized(); var kind := str(list[i][2])
			var mi = _cones.get(k)                              # (7A, Zeke 21:05 "just a big cylinder"): a snow + ice-crystal spray
			if mi == null or not is_instance_valid(mi) or str((mi as Node).get_meta("kind", "")) != kind:
				if mi != null and is_instance_valid(mi): (mi as Node).queue_free()
				mi = FX.blizzard(W.BLIZ_REACH_M, float(W.BLIZ_WIDTH_M.get(kind, 0.5))); (mi as Node).set_meta("kind", kind)
				_world().add_child(mi); _cones[k] = mi
				if not _loops.has(k): _loops[k] = _loop_player(at)
			FX.set_stream_pose(mi, at, dir)                    # from the PALM along the palm-out direction (my own: this frame's pose)
			if is_instance_valid(_loops.get(k)): (_loops[k] as Node3D).global_position = at + dir * 1.0
	for k in _cones.keys():
		if live.has(k): continue
		if is_instance_valid(_cones[k]): _cones[k].queue_free()
		if is_instance_valid(_loops.get(k)): _loops[k].queue_free()
		_cones.erase(k); _loops.erase(k)

## sounds (PLACEHOLDER picks, assets/sfx/soundpass/ice_powers/ASSETS.md): the blizzard LOOP (a torrent loop stand-in — the
## wind/snow loop is a Freesound GAP), a pillar starting (a freeze cast), a melt finishing (a splash). Gaps: ice creak/grow
## loop, drip/trickle melt loop.
const SFX_DIR := "res://assets/sfx/soundpass/ice_powers/"
const SOUNDS := {"blizzard": ["ice_blizzard_loop.ogg", -12.0, 3.0, 30.0], "pillar": ["ice_pillar.ogg", -8.0, 4.0, 40.0],
	"melt": ["ice_melt_splash.ogg", -10.0, 3.0, 25.0]}
var sfx_log: Array = []
var _streams_cache := {}
func _sound(key: String):
	if not _streams_cache.has(key):
		var f := SFX_DIR + str(SOUNDS[key][0])
		_streams_cache[key] = load(f) if ResourceLoader.exists(f) else null
	return _streams_cache[key]

func sfx(key: String, at: Vector3) -> void:
	if not SOUNDS.has(key) or not at.is_finite(): return
	if _headless and Net.online() and Net.is_server: return
	sfx_log.append({"s": key, "at": at}); if sfx_log.size() > 64: sfx_log.pop_front()
	if _headless: return
	var s = _sound(key)
	if s == null: return
	var p := AudioStreamPlayer3D.new(); p.stream = s; p.volume_db = float(SOUNDS[key][1]); p.unit_size = float(SOUNDS[key][2])
	p.max_distance = float(SOUNDS[key][3]); _world().add_child(p); p.global_position = at; p.play()
	p.finished.connect(p.queue_free)

func _loop_player(at: Vector3):
	sfx_log.append({"s": "blizzard", "at": at}); if sfx_log.size() > 64: sfx_log.pop_front()
	var s = _sound("blizzard")
	if s == null: return null
	if s is AudioStreamOggVorbis: (s as AudioStreamOggVorbis).loop = true
	var p := AudioStreamPlayer3D.new(); p.stream = s; p.volume_db = float(SOUNDS.blizzard[1]); p.unit_size = float(SOUNDS.blizzard[2])
	p.max_distance = float(SOUNDS.blizzard[3]); _world().add_child(p); p.global_position = at; p.play()
	return p

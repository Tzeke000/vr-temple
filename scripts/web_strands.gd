extends Node
## WEB STRANDS that outlive the hand that made them (Zeke + Vale spec 10-25 §4, §6) — /root/Net/Powers/WebStrands.
##
## LOOSE strands: let go of a swing strand (or let go before it lands) and it HANGS from its world anchor for
## loose_life_s (10 s). Its free end is a little point-mass on a one-sided rope (gravity, damping, rests on the ground)
## so it swings on from where you let go. ANYONE can grab it (grip near it): it becomes that hand's web again (same
## anchor, its damage carried over) and the countdown PAUSES; every release restarts a fresh 10 s. Then it dissolves.
##
## CONSTRUCTED strands (thumbstick-click tie-off of a held strand to a surface or a loose prop): a TENSION-ONLY,
## near-inextensible rope between two anchors (static or rigid body), solved as a velocity-level distance constraint
## with a tiny compliance (spec §3: "a distance constraint with tiny compliance may be more stable than a very stiff
## spring") — equal and opposite impulses at both ends, by effective mass. Its tension = the constraint impulse / dt (so
## the rope knows its load): overload FRAYS it for good, past its (frayed) strength it SNAPS with a recoil. Grab one
## anywhere = a climbing hold on it (climb hand over hand); thumbstick-click while gripping = dissolve just that strand.
## CLEANUP: a structure stays while anyone is within vicinity_m; when everyone's gone an abandonment timer (abandon_s)
## starts per CONNECTED group (strands sharing a body) — the group goes together (no half-vanished bridges); never while
## loaded by a player.
## MULTIPLAYER: loose strands are relayed (each peer swings the free end locally; holds/releases relayed so every timer
## pauses/restarts together); constructed strands are created + simulated by the SERVER (it simulates the props) and
## broadcast; clients draw them from the streamed props. Offline: everything local.

const WebLook := preload("res://scripts/web_look.gd")
const WebTuning := preload("res://scripts/web_tuning.gd")
var T = WebTuning.get_tuning()
const VICINITY_M := 60.0
const ABANDON_S := 180.0          ## (spec: configurable 2–5 min)
## (DK-60, Zeke VR 11-08: "lag after shooting MANY webs") — loose strands per PLAYER (by the creator in the strand id, the
## same on every peer): the next one dissolves their OLDEST un-held strand (as if its 10 s ran out). Held ones never go.
const MAX_LOOSE_PER_PLAYER := 16
const LOOSE_DAMP := 1.5           ## /s on the free end: a 4 mm silk strand weighs ~0.4 g/m — air drag settles it to hanging in ~3 s

var loose := {}                   ## id -> {anchor, body, local, len, end, vel, t_left, holders: {key: true}, damage, mi, owner}
var built := {}                   ## id -> {a, a_local, b, b_local, rest, damage, tension, mi, abandon, loaded}
var stats := {"loose_made": 0, "loose_dissolved": 0, "built": 0, "snaps": 0, "dissolved": 0, "max_tension": 0.0}
var _n := 0
var _headless := DisplayServer.get_name() == "headless"

func _auth() -> bool: return not Net.online() or Net.is_server
func _me() -> int: return Net.powers.my_key()
func _new_id() -> String:
	_n += 1
	return "%d_%d" % [multiplayer.get_unique_id() if Net.online() else 0, _n]

# ================================================================ LOOSE
## the local player let go of a strand (info from web_sling.released / landed_loose) → its id
func add_loose(info: Dictionary) -> String:
	var id := _new_id()
	_make_loose(id, info.anchor, info.get("body"), info.local, float(info.len), info.get("from", info.anchor), info.get("vel", Vector3.ZERO), float(info.get("damage", 0.0)), _me())
	if Net.online():
		var ref: String = Net.powers.glue._ref(info.body) if info.get("body") != null and is_instance_valid(info.body) else ""
		if Net.is_server: _loose_down.rpc(id, info.anchor, ref, info.local, float(info.len), info.get("from", info.anchor), float(info.get("damage", 0.0)))
		else: _loose_up.rpc_id(1, id, info.anchor, ref, info.local, float(info.len), info.get("from", info.anchor), float(info.get("damage", 0.0)))
	return id

func _make_loose(id: String, anchor: Vector3, body, local: Vector3, len: float, from: Vector3, vel: Vector3, damage: float, owner: int) -> void:
	if not from.is_finite(): from = anchor
	var end: Vector3 = from
	if end.distance_to(anchor) > len: end = anchor + (end - anchor).normalized() * len
	_cap_loose(_creator(id), MAX_LOOSE_PER_PLAYER - 1)
	loose[id] = {"anchor": anchor, "body": body, "local": local, "len": len, "end": end, "vel": vel.limit_length(30.0), "t_left": float(T.loose_life_s),
		"holders": {}, "damage": damage, "mi": null, "owner": owner, "ground": -INF, "gt": 0, "seq": _seq}
	_seq += 1
	stats.loose_made += 1

var _seq := 0
static func _creator(id: String) -> String: return id.get_slice("_", 0)

## (DK-60) keep `who`'s un-held loose strands to `keep`: the oldest dissolve (the same soft fade as running out of time)
func _cap_loose(who: String, keep: int) -> void:
	var mine := []
	for k in loose:
		if _creator(k) == who and loose[k].holders.is_empty(): mine.append(k)
	if mine.size() <= keep: return
	mine.sort_custom(func(x, y): return int(loose[x].seq) < int(loose[y].seq))
	for i in mine.size() - keep: _dissolve_loose(mine[i])
	stats.loose_capped = int(stats.get("loose_capped", 0)) + mine.size() - keep

func _dissolve_loose(id: String) -> void:
	var L = loose.get(id)
	if L == null: return
	if L.mi and is_instance_valid(L.mi): _recoil(L.mi, [L.anchor, L.end], true)
	loose.erase(id); stats.loose_dissolved += 1

@rpc("any_peer", "reliable")
func _loose_up(id: String, anchor: Vector3, ref: String, local: Vector3, len: float, from: Vector3, damage: float) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "web") or not anchor.is_finite() or not from.is_finite() or len > 80.0 or loose.size() > 200: return
	if not id.begins_with("%d_" % who): return
	_make_loose(id, anchor, Net.powers.glue._deref(ref) if ref != "" else null, local, len, from, Vector3.ZERO, damage, who)
	for other in Net.names.keys(): if other != who: _loose_down.rpc_id(other, id, anchor, ref, local, len, from, damage)

@rpc("authority", "reliable")
func _loose_down(id: String, anchor: Vector3, ref: String, local: Vector3, len: float, from: Vector3, damage: float) -> void:
	_make_loose(id, anchor, Net.powers.glue._deref(ref) if ref != "" else null, local, len, from, Vector3.ZERO, damage, 0)

## grip near a loose strand: take it (→ {anchor, body, local, len, damage} for web_sling.attach_existing, or {})
func grab_loose(id: String, palm: Vector3) -> Dictionary:
	var L = loose.get(id)
	if L == null: return {}
	L.holders[_me()] = true
	_hold(id, true)
	return {"anchor": L.anchor, "body": L.body, "local": L.local, "len": L.len, "damage": L.damage, "grip": palm}

## let go of a loose strand I had grabbed (web_sling.released with strand_id): it hangs again, a FRESH 10 s
func release_loose(id: String, info: Dictionary) -> void:
	var L = loose.get(id)
	if L == null: add_loose(info); return
	L.holders.erase(_me())
	L.len = float(info.get("len", L.len)); L.damage = float(info.get("damage", L.damage))
	L.end = info.get("from", L.end); L.vel = (info.get("vel", Vector3.ZERO) as Vector3).limit_length(30.0)
	L.t_left = float(T.loose_life_s)
	_hold(id, false)

func _hold(id: String, on: bool) -> void:
	if not Net.online(): return
	if Net.is_server: _hold_down.rpc(id, 1, on)
	else: _hold_up.rpc_id(1, id, on)

@rpc("any_peer", "reliable")
func _hold_up(id: String, on: bool) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "web"): return
	_apply_hold(id, who, on)
	for other in Net.names.keys(): if other != who: _hold_down.rpc_id(other, id, who, on)

@rpc("authority", "reliable")
func _hold_down(id: String, who: int, on: bool) -> void:
	_apply_hold(id, who, on)

func _apply_hold(id: String, who: int, on: bool) -> void:
	var L = loose.get(id)
	if L == null: return
	if on: L.holders[who] = true
	else: L.holders.erase(who); L.t_left = float(T.loose_life_s)

func peer_gone(id: int) -> void:
	for k in loose: loose[k].holders.erase(id)

## the nearest strand (loose or constructed) within r of a point → {kind, id, point, dist} or {}
func nearest(p: Vector3, r: float) -> Dictionary:
	var best := {}; var bd := r
	for id in loose:
		var L = loose[id]
		if not L.holders.is_empty(): continue
		var q := Geometry3D.get_closest_point_to_segment(p, L.anchor, L.end)
		var d := q.distance_to(p)
		if d < bd: bd = d; best = {"kind": "loose", "id": id, "point": q, "dist": d}
	for id in built:
		var B = built[id]
		var ends := _ends(B)
		if ends.is_empty(): continue
		var q := Geometry3D.get_closest_point_to_segment(p, ends[0], ends[1])
		var d := q.distance_to(p)
		if d < bd: bd = d; best = {"kind": "built", "id": id, "point": q, "dist": d, "t": ends[0].distance_to(q) / max(ends[0].distance_to(ends[1]), 0.001)}
	return best

# ================================================================ CONSTRUCTED
## tie a strand between A (its anchor) and B (a surface point / a prop) — the local player's thumbstick click.
## Online: asks the server (it simulates the props). → true if asked/made
func tie(a: Node3D, a_world: Vector3, b: Node3D, b_world: Vector3, damage := 0.0) -> bool:
	var g = Net.powers.glue
	var ar: String = g._ref(a) if a else ""; var br: String = g._ref(b) if b else ""
	if Net.online() and not Net.is_server:
		_tie_up.rpc_id(1, ar, a_world, br, b_world, damage); return true
	return _make_built(_new_id(), a, a_world, b, b_world, a_world.distance_to(b_world), damage) != ""

@rpc("any_peer", "reliable")
func _tie_up(ar: String, a_world: Vector3, br: String, b_world: Vector3, damage: float) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "web") or Net.powers.power_of(who) != "web" or not a_world.is_finite() or not b_world.is_finite(): return
	if a_world.distance_to(b_world) > 80.0 or built.size() >= int(T.max_constructed): return
	var g = Net.powers.glue
	_make_built(_new_id(), g._deref(ar) if ar != "" else null, a_world, g._deref(br) if br != "" else null, b_world, a_world.distance_to(b_world), damage)

func _make_built(id: String, a: Node3D, a_world: Vector3, b: Node3D, b_world: Vector3, rest: float, damage: float) -> String:
	var B := {"a": a, "a_local": a.global_transform.affine_inverse() * a_world if a else a_world, "b": b,
		"b_local": b.global_transform.affine_inverse() * b_world if b else b_world, "rest": max(rest, 0.05), "damage": damage, "tension": 0.0,
		"mi": null, "abandon": 0.0, "loaded": 0.0}
	built[id] = B
	stats.built += 1
	for body in [a, b]:
		if body != null and is_instance_valid(body) and body is RigidBody3D and "prop_id" in body:
			body.sleeping = false
			if Net.online() and Net.is_server and body.owner_peer != 1: Props.take_back(body)
	if Net.online() and Net.is_server:
		var g = Net.powers.glue
		_built_down.rpc(id, g._ref(a) if a else "", B.a_local, g._ref(b) if b else "", B.b_local, B.rest, damage)
	return id

@rpc("authority", "reliable")
func _built_down(id: String, ar: String, a_local: Vector3, br: String, b_local: Vector3, rest: float, damage: float) -> void:
	var g = Net.powers.glue
	var a = g._deref(ar) if ar != "" else null; var b = g._deref(br) if br != "" else null
	built[id] = {"a": a, "a_local": a_local, "b": b, "b_local": b_local, "rest": rest, "damage": damage, "tension": 0.0, "mi": null, "abandon": 0.0, "loaded": 0.0}

## gripping a constructed strand + thumbstick click: dissolve just that one
func dissolve(id: String) -> void:
	if Net.online() and not Net.is_server: _dissolve_up.rpc_id(1, id); return
	_remove_built(id, "dissolved")

@rpc("any_peer", "reliable")
func _dissolve_up(id: String) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "web"): return
	_remove_built(id, "dissolved")

func _remove_built(id: String, why: String) -> void:
	var B = built.get(id)
	if B == null: return
	built.erase(id)
	if why == "snap": stats.snaps += 1
	else: stats.dissolved += 1
	var ends := _ends(B)
	if B.mi and is_instance_valid(B.mi):
		if why == "snap" and not ends.is_empty(): _recoil(B.mi, ends)
		else: B.mi.queue_free()
	for body in [B.a, B.b]:
		if body != null and is_instance_valid(body) and body is RigidBody3D: body.sleeping = false
	if Net.online() and Net.is_server: _built_gone.rpc(id, why)

@rpc("authority", "reliable")
func _built_gone(id: String, why: String) -> void:
	var B = built.get(id)
	if B == null: return
	built.erase(id)
	if why == "snap": stats.snaps += 1
	var ends := _ends(B)
	if B.mi and is_instance_valid(B.mi):
		if why == "snap" and not ends.is_empty(): _recoil(B.mi, ends)
		else: B.mi.queue_free()

func _ends(B) -> Array:
	if (B.a != null and not is_instance_valid(B.a)) or (B.b != null and not is_instance_valid(B.b)): return []
	var pa: Vector3 = B.a.global_transform * (B.a_local as Vector3) if B.a else B.a_local
	var pb: Vector3 = B.b.global_transform * (B.b_local as Vector3) if B.b else B.b_local
	return [pa, pb]

func send_all_to(peer: int) -> void:
	var g = Net.powers.glue
	for id in built:
		var B = built[id]
		_built_down.rpc_id(peer, id, g._ref(B.a) if B.a else "", B.a_local, g._ref(B.b) if B.b else "", B.b_local, B.rest, B.damage)
	for id in loose:
		var L = loose[id]
		_loose_down.rpc_id(peer, id, L.anchor, g._ref(L.body) if L.body != null and is_instance_valid(L.body) else "", L.local, L.len, L.end, L.damage)

# ================================================================ physics
func _physics_process(delta: float) -> void:
	_step_loose(delta)
	if built.is_empty(): return
	var auth := _auth()
	for id in built.keys():
		var B = built.get(id)
		if B == null: continue
		var ends := _ends(B)
		if ends.is_empty():
			if auth: _remove_built(id, "gone")
			continue
		if auth: _solve(id, B, ends, delta)
	if auth: _cleanup(delta)

## the tension-only distance constraint (one velocity-level pass per tick + Baumgarte), equal/opposite impulses
func _solve(id: String, B: Dictionary, ends: Array, dt: float) -> void:
	var pa: Vector3 = ends[0]; var pb: Vector3 = ends[1]
	var d := pa.distance_to(pb)
	var rest: float = B.rest * (1.0 + 0.0) + float(T.compliance_m_per_kn) * float(B.tension) / 1000.0
	if d <= rest or d < 0.001:
		B.tension = lerp(float(B.tension), 0.0, 0.5); return
	var n := (pb - pa) / d                                  # A → B
	var da: RigidBody3D = _dyn(B.a); var db: RigidBody3D = _dyn(B.b)
	if da == null and db == null: B.tension = 0.0; return
	var w := 0.0; var vsep := 0.0
	var ra := Vector3.ZERO; var rb := Vector3.ZERO
	if da:
		var sa := PhysicsServer3D.body_get_direct_state(da.get_rid())
		ra = pa - (da.global_position + sa.center_of_mass)
		var ca := ra.cross(n)
		w += 1.0 / da.mass + ca.dot(sa.inverse_inertia_tensor * ca)
		vsep -= (sa.linear_velocity + sa.angular_velocity.cross(ra)).dot(n)
	if db:
		var sb := PhysicsServer3D.body_get_direct_state(db.get_rid())
		rb = pb - (db.global_position + sb.center_of_mass)
		var cb := rb.cross(n)
		w += 1.0 / db.mass + cb.dot(sb.inverse_inertia_tensor * cb)
		vsep += (sb.linear_velocity + sb.angular_velocity.cross(rb)).dot(n)
	var target := -0.2 * (d - rest) / dt                    # close the stretch over ~5 steps
	var lam: float = max(0.0, (vsep - target) / max(w, 1e-6))   # tension only: it can pull, never push
	if da: PhysSafe.impulse_at(da, n * lam, pa - da.global_position, "web_strands.gd:_solve")
	if db: PhysSafe.impulse_at(db, -n * lam, pb - db.global_position, "web_strands.gd:_solve")
	var t_now := lam / dt
	B.tension = lerp(float(B.tension), t_now, clamp(dt / float(T.line_tau_s), 0.0, 1.0))
	stats.max_tension = max(stats.max_tension, float(B.tension))
	var strength: float = float(T.line_strength_n) * (1.0 - float(B.damage))
	var load: float = float(B.tension) / max(strength, 1.0)
	if load > float(T.fray_start):
		B.damage = min(1.0, float(B.damage) + float(T.fray_rate) * dt * (load - float(T.fray_start)) / (1.0 - float(T.fray_start)))
	if float(B.tension) > strength: _remove_built(id, "snap")

static func _dyn(n) -> RigidBody3D:
	if n is RigidBody3D and is_instance_valid(n) and not (n as RigidBody3D).freeze: return n
	return null

## structures with nobody near: an abandonment timer per connected group; the group goes together
func _cleanup(dt: float) -> void:
	var people := []
	if Net.world and Net.world.player: people.append((Net.world.player as Node3D).global_position)
	for rid in Net._remotes: people.append(Net._remotes[rid]._head.global_position)
	var groups := _groups()
	for grp in groups:
		var near := false
		for id in grp:
			var ends := _ends(built[id])
			for p in people:
				if not ends.is_empty() and (p.distance_to(ends[0]) < VICINITY_M or p.distance_to(ends[1]) < VICINITY_M): near = true
			if float(built[id].loaded) > 0.0: near = true      # never under a player's load
		for id in grp:
			built[id].abandon = 0.0 if near else float(built[id].abandon) + dt
		if not near and float(built[grp[0]].abandon) > ABANDON_S:
			for id in grp: _remove_built(id, "abandoned")

func _groups() -> Array:
	var ids := built.keys(); var seen := {}; var out := []
	for id in ids:
		if seen.has(id): continue
		var grp := [id]; seen[id] = true; var i := 0
		while i < grp.size():
			var B = built[grp[i]]
			for jd in ids:
				if seen.has(jd): continue
				var C = built[jd]
				if (B.a != null and (C.a == B.a or C.b == B.a)) or (B.b != null and (C.a == B.b or C.b == B.b)): grp.append(jd); seen[jd] = true
			i += 1
		out.append(grp)
	return out

func _step_loose(dt: float) -> void:
	if loose.is_empty(): return
	var space: PhysicsDirectSpaceState3D = get_viewport().world_3d.direct_space_state if is_inside_tree() else null
	for id in loose.keys():
		var L = loose[id]
		if L.body != null and is_instance_valid(L.body) and not (L.body is StaticBody3D): L.anchor = (L.body as Node3D).global_transform * (L.local as Vector3)
		elif L.body != null and not is_instance_valid(L.body): L.t_left = 0.0
		if L.holders.is_empty():
			L.t_left = float(L.t_left) - dt
			if float(L.t_left) <= 0.0:
				_dissolve_loose(id); continue
		# the free end: a point on a one-sided rope (pendulum), damped, resting on the ground
		L.gt = int(L.gt) - 1
		if L.gt <= 0 and space:
			L.gt = 20
			var q := PhysicsRayQueryParameters3D.create(L.end + Vector3.UP * 0.5, L.end + Vector3.DOWN * 60.0, Layers.WORLD)
			var h := space.intersect_ray(q)
			L.ground = h.position.y + 0.02 if not h.is_empty() else -INF
		var v: Vector3 = (L.vel as Vector3) + Vector3(0, -Strength.G, 0) * dt
		v *= 1.0 - LOOSE_DAMP * dt
		var p: Vector3 = (L.end as Vector3) + v * dt
		var r := p - (L.anchor as Vector3)
		if r.length() > float(L.len): p = (L.anchor as Vector3) + r.normalized() * float(L.len)
		if p.y < float(L.ground): p.y = float(L.ground); v.y = max(v.y, 0.0); v *= 0.8
		L.vel = (p - (L.end as Vector3)) / dt
		L.end = p

# ================================================================ looks
func _process(_delta: float) -> void:
	if _headless: return
	for id in loose:
		var L = loose[id]
		if not L.holders.is_empty():
			if L.mi: L.mi.visible = false
			continue
		if L.mi == null: L.mi = WebLook.make_strand(self)
		var span: float = (L.anchor as Vector3).distance_to(L.end)
		var a: float = clamp(float(L.t_left) / 1.5, 0.0, 1.0)            # fades over its last 1.5 s
		if _same_draw(L, L.anchor, L.end, a, L.len): continue           # (DK-60) a strand hanging still: its mesh is already right
		WebLook.update_strand(L.mi, L.anchor, L.end, max(0.0, float(L.len) - span), 0.95 * a)
	for id in built:
		var B = built[id]
		var ends := _ends(B)
		if ends.is_empty(): continue
		if B.mi == null: B.mi = WebLook.make_strand(self)
		if _same_draw(B, ends[0], ends[1], 1.0, B.rest): continue
		var span: float = (ends[0] as Vector3).distance_to(ends[1])
		WebLook.update_strand(B.mi, ends[0], ends[1], max(0.0, float(B.rest) - span), 1.0)

## (DK-60) was this strand drawn last frame with the same ends / alpha / length (to 1 mm)? Re-uploading an ImmediateMesh per
## strand per frame was the cost of a sky full of hanging webs; it only changes while the end swings or it fades out.
func _same_draw(S: Dictionary, a: Vector3, b: Vector3, alpha: float, len: float) -> bool:
	var key := [a.snapped(Vector3.ONE * 0.001), b.snapped(Vector3.ONE * 0.001), snappedf(alpha, 0.01), snappedf(float(len), 0.001), (S.mi as Node3D).visible]
	if S.get("drawn") == key: return true
	S["drawn"] = key
	return false

func _recoil(mi: MeshInstance3D, ends: Array, soft := false) -> void:
	var tw := create_tween()
	var a: Vector3 = ends[0]; var b: Vector3 = ends[1]
	tw.tween_method(func(k: float):
		if is_instance_valid(mi): WebLook.update_strand(mi, a, a.lerp(b, 1.0 - (0.5 if not soft else 0.0) * k), 0.4 * k, 1.0 - k, k * 8.0), 0.0, 1.0, 0.5 if not soft else 0.8)
	tw.tween_callback(func(): if is_instance_valid(mi): mi.queue_free())

## for tests/probes
func describe() -> Dictionary:
	var lo := {}; var bu := {}
	for id in loose: lo[id] = {"t_left": snappedf(float(loose[id].t_left), 0.01), "held": loose[id].holders.size(), "len": snappedf(float(loose[id].len), 0.01), "end": [snappedf(loose[id].end.x, 0.01), snappedf(loose[id].end.y, 0.01), snappedf(loose[id].end.z, 0.01)]}
	for id in built: bu[id] = {"rest": snappedf(float(built[id].rest), 0.01), "tension": snappedf(float(built[id].tension), 1.0), "damage": snappedf(float(built[id].damage), 0.001)}
	return {"loose": lo, "built": bu}

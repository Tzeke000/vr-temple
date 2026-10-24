extends Node
## Props — autoload. Multiplayer for every loose physics object.
## Ownership model (VRChat/BONELAB-style): ONE peer simulates each prop and streams it; everyone
## else follows it kinematically. The server owns everything at rest. Grabbing a prop makes the
## grabber its owner (they simulate + stream while holding and while it flies/settles); once it
## has been still for SETTLE_S it's handed back to the server. Other players' hands still push
## server-owned props (their remote hand bodies are real colliders on the server).

const SEND_HZ := 20.0
const SETTLE_S := 1.0
var _props := {}          ## id -> prop node
var _accum := 0.0
var _still := {}          ## id -> seconds still while I own it (not held)

func my_id() -> int:
	var mp := multiplayer.multiplayer_peer
	if mp == null or mp.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return 1     # not online (yet)
	return multiplayer.get_unique_id()

func _online() -> bool:
	return Net.online()

func register(p: Node) -> void:
	_props[p.prop_id] = p
	_apply_owner(p, 1)
	if p.is_inside_tree():                     # where it lives (Breaks respawns it here, whole and refilled)
		p.set_meta("home", p.global_transform)
		for lq in p.get_children():
			if lq.is_in_group("liquid") or lq.get("volume") != null and lq.has_method("capacity"):
				lq.set_meta("home_v", lq.volume); lq.set_meta("home_c", lq.color)

func unregister(id: String) -> void:
	_props.erase(id); _still.erase(id)

func _apply_owner(p: Node, peer: int) -> void:
	p.owner_peer = peer
	if p.is_picked_up() or p.get("desktop_held"): return
	p.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	p.freeze = (_online() and peer != my_id()) or p.get("fixed") == true

## Joined / left a server: the server owns everything again.
func reset_owners() -> void:
	for id in _props: _apply_owner(_props[id], 1)

# ---------- local grab / drop ----------
func local_grabbed(p: Node) -> void:
	_still.erase(p.prop_id)
	if str(p.prop_id).begins_with("b"): Build.select(p)
	if not _online() or Net.is_server or p.owner_peer == my_id(): 
		p.owner_peer = my_id() if _online() else 1
		return
	p.owner_peer = my_id()                    # optimistic; server may refuse
	request_own.rpc_id(1, p.prop_id)

func local_dropped(p: Node) -> void:
	_still[p.prop_id] = 0.0
	if p.has_meta("chess") and Net.world:                     # a chess piece let go over the board snaps to its square
		var cs = Net.world.get_node_or_null("ChessSet")
		if cs: cs.on_drop(p)

# ---------- RPCs ----------
@rpc("any_peer", "reliable", "call_remote", 2)
func request_own(id: String) -> void:
	if not Net.is_server or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who): return
	var p = _props[id]
	if not Net._rate_ok(who, "grab"): owner_changed.rpc_id(who, id, p.owner_peer); return     # answer even a dropped request
	if p.owner_peer == 1 or p.owner_peer == who or not Net.names.has(p.owner_peer):
		_apply_owner(p, who)
		owner_changed.rpc(id, who)
	else:
		owner_changed.rpc_id(who, id, p.owner_peer)     # refused: someone else is holding it

@rpc("authority", "reliable", "call_remote", 2)
func owner_changed(id: String, peer: int) -> void:
	if not _props.has(id): return
	var p = _props[id]
	if peer != my_id() and (p.is_picked_up() or p.get("desktop_held")):
		_force_drop(p)                       # lost the race for it
	_apply_owner(p, peer)

@rpc("any_peer", "reliable", "call_remote", 2)
func give_back(id: String, xf: Transform3D) -> void:
	if not Net.is_server or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	var p = _props[id]
	if p.owner_peer != who or not Net._xf_ok(xf): return
	p.global_transform = xf
	p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
	_apply_owner(p, 1)
	owner_changed.rpc(id, 1)

@rpc("any_peer", "unreliable_ordered", "call_remote", 2)
func states_up(batch: Array) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or batch.size() > 64 or not Net._rate_ok(who, "props"): return
	var ok := []
	for s in batch:
		if not (s is Array and s.size() == 5 and s[0] is String and s[1] is Transform3D and (s[4] is float)): continue
		if not _props.has(s[0]) or _props[s[0]].owner_peer != who or not Net._xf_ok(s[1]) or not is_finite(s[4]): continue
		_props[s[0]].net_set(s[1], s[2], s[3], s[4])
		ok.append(s)
	if ok.is_empty(): return
	for other in Net.names.keys():
		if other != who: states_down.rpc_id(other, ok)

@rpc("authority", "unreliable_ordered", "call_remote", 2)
func states_down(batch: Array) -> void:
	for s in batch:
		if _props.has(s[0]) and _props[s[0]].owner_peer != my_id():
			_props[s[0]].net_set(s[1], s[2], s[3], s[4] if s.size() > 4 else -1.0)

## Full picture for a late joiner: every prop's transform + owner.
@rpc("authority", "reliable", "call_remote", 2)
func snapshot(rows: Array) -> void:
	for r in rows:
		if not _props.has(r[0]): continue
		var p = _props[r[0]]
		p.global_transform = r[1]
		_apply_owner(p, r[2])

func send_snapshot_to(peer: int) -> void:
	var rows := []
	for id in _props: rows.append([id, _props[id].global_transform, _props[id].owner_peer])
	snapshot.rpc_id(peer, rows)

## Authority reset of a prop (buttons): make sure the server owns it again, wherever it was.
func take_back(p: Node) -> void:
	if p.is_picked_up(): p.drop()
	if p.get("desktop_held") and Net.world and Net.world.player and Net.world.player.has_method("release_prop"):
		Net.world.player.release_prop(p)
	if p.owner_peer != 1:
		_apply_owner(p, 1)
		if Net.is_server: owner_changed.rpc(p.prop_id, 1)
	p.freeze = false

## A player left: their props come home to the server.
func reclaim_from(peer: int) -> void:
	for id in _props:
		if _props[id].owner_peer == peer:
			_apply_owner(_props[id], 1)
			owner_changed.rpc(id, 1)

func _force_drop(p: Node) -> void:
	if p.get("desktop_held") and Net.world and Net.world.player and Net.world.player.has_method("release_prop"):
		Net.world.player.release_prop(p)
	elif p.is_picked_up():
		p.drop()

# ---------- collision ownership ----------
## COLLISION OWNERSHIP (Normcore-style auto-claim; research vr_game_best_practices §4.3). Props I don't own are
## FROZEN copies on my machine, so a stick I'm holding (physical holding, prop.gd) or a ball I threw would hit a
## server-owned crate and stop dead as if it were a wall. Instead: a prop I'm simulating that's held or moving
## and touches a server-owned prop CLAIMS it — optimistically (it goes live here at once and gets knocked over);
## the server confirms, or refuses and sends me its true position. Claims cascade (a claimed can knocks the
## next) and hand themselves back after SETTLE_S like any throw. Never takes a prop from another player.
const CLAIM_SPEED := 0.25
const CLAIM_PER_S := 8
var _claim_t := 0.0
var _claim_n := 0

func _claim_contacts(delta: float, me: int) -> void:
	_claim_t += delta
	if _claim_t > 1.0: _claim_t = 0.0; _claim_n = 0
	for id in _props:
		var p = _props[id]
		if p.owner_peer != me or p.freeze: continue
		var active: bool = p.is_picked_up() or p.get("desktop_held") == true \
			or p.linear_velocity.length() > CLAIM_SPEED or p.angular_velocity.length() > 2.0
		if not active: continue
		if not p.contact_monitor:
			p.contact_monitor = true; p.max_contacts_reported = 8; continue
		for b in p.get_colliding_bodies():
			if _claim_n >= CLAIM_PER_S: return
			if not ("prop_id" in b) or b.owner_peer != 1 or b.get("fixed") == true or not _props.has(b.prop_id) or _props[b.prop_id] != b: continue
			_claim_n += 1
			_apply_owner(b, me)                  # live HERE now (optimistic)
			b.sleeping = false
			_still[b.prop_id] = 0.0
			claim.rpc_id(1, b.prop_id)

@rpc("any_peer", "reliable", "call_remote", 2)
func claim(id: String) -> void:
	if not Net.is_server or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who): return
	var p = _props[id]
	if p.owner_peer == who: return
	if p.owner_peer != 1 or p.get("fixed") == true or not Net._rate_ok(who, "claim"):
		owner_changed.rpc_id(who, id, p.owner_peer)                                   # refused: back to following
		states_down.rpc_id(who, [[id, p.global_transform, Vector3.ZERO, Vector3.ZERO, -1.0]])   # …from where it really is
		return
	_apply_owner(p, who)
	owner_changed.rpc(id, who)

# ---------- streaming ----------
func _physics_process(delta: float) -> void:
	if not _online(): return
	var me := my_id()
	if not Net.is_server: _claim_contacts(delta, me)
	# hand settled props back to the server
	if not Net.is_server:
		for id in _still.keys():
			var p = _props.get(id)
			if p == null or p.owner_peer != me: _still.erase(id); continue
			if p.is_picked_up() or p.get("desktop_held"): _still[id] = 0.0; continue
			_still[id] = _still[id] + delta if p.linear_velocity.length() < 0.05 and p.angular_velocity.length() < 0.1 else 0.0
			if _still[id] > SETTLE_S:
				_still.erase(id)
				give_back.rpc_id(1, id, p.global_transform)
	_accum += delta
	if _accum < 1.0 / SEND_HZ: return
	_accum = 0.0
	var batch := []
	for id in _props:
		var p = _props[id]
		if p.owner_peer != me: continue
		if p.sleeping and not p.is_picked_up() and not p.get("desktop_held"): continue
		batch.append([id, p.global_transform, p.linear_velocity, p.angular_velocity, Time.get_ticks_msec() / 1000.0])
		if batch.size() >= 64: break
	if batch.is_empty(): return
	if Net.is_server: states_down.rpc(batch)
	else: states_up.rpc_id(1, batch)

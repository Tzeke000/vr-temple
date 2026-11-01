extends Node
const _PERF = preload("res://scripts/perf_stats.gd")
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
var _pending_req := {}    ## prop id -> true: I asked the server for it and haven't heard yes/no
var _gb := {}             ## prop id -> ticks_msec of my last give-back whose echo hasn't come back yet (bug pass 5)
var me := 1               ## my peer id, cached once per tick (props read it every tick — bug sweep 3 #6)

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
	_props.erase(id); _still.erase(id); _gb.erase(id)

func _apply_owner(p: Node, peer: int) -> void:
	var changed: bool = p.owner_peer != peer
	p.owner_peer = peer
	if changed and p.has_method("net_reset"): p.net_reset()      # old playback states belong to the old owner (#9)
	if p.get_meta("broken", false): return                # shards right now: stays frozen + uncollidable until Breaks respawns it
	if p.is_picked_up() or p.get("desktop_held"): return
	p.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var was_frozen: bool = p.freeze
	p.freeze = (_online() and peer != my_id()) or p.get("fixed") == true or p.get("docked") == true   # (docked: seated in a socket)
	if was_frozen and not p.freeze and p.get("_net_lv") != null:
		p.linear_velocity = p._net_lv; p.angular_velocity = p._net_av    # a claimed ball keeps rolling, not stop dead (#5)

## Joined / left a server: the server owns everything again.
func reset_owners() -> void:
	_pending_req.clear(); _gb.clear()
	for id in _props: _apply_owner(_props[id], 1)

# ---------- local grab / drop ----------
func local_grabbed(p: Node) -> void:
	_still.erase(p.prop_id)
	if str(p.prop_id).begins_with("b"): Build.select(p)
	if not _online() or Net.is_server or p.owner_peer == my_id(): 
		p.owner_peer = my_id() if _online() else 1
		return
	p.owner_peer = my_id()                    # optimistic; server may refuse
	_pending_req[p.prop_id] = true
	request_own.rpc_id(1, p.prop_id)

func local_dropped(p: Node) -> void:
	_still[p.prop_id] = 0.0
	if p.has_meta("chess") and Net.world:                     # a chess piece let go over the board snaps to its square
		var cs = Net.world.get_node_or_null("ChessSet")
		if cs: cs.on_drop(p)

## (audit L1) server: a grab / contact claim must come from near the prop — within OWN_REACH_M of the requester's head
## or hands as the server last saw them (plus 0.3 s of the prop's own speed: a catch), or, for a contact claim, of a
## prop they already own (a throw that hits something far away). Like iris_hand_up's distance check.
const OWN_REACH_M := 6.0          ## desktop reach is 2.6 m, a VR palm 0.12 m — the rest is latency (a 22 m/s flier ≈ 4 m)
func near_enough(who: int, p: Node, via_owned := false) -> bool:
	var ra = Net._remotes.get(who)
	if ra == null or not is_instance_valid(ra): return false      # no body on the server yet (never sent a pose)
	var at: Vector3 = p.global_position
	var reach: float = OWN_REACH_M + (p.linear_velocity.length() * 0.3 if p is RigidBody3D else 0.0)
	for q in [ra._head.global_position, ra._hands[0].global_position, ra._hands[1].global_position]:
		if q.distance_to(at) <= reach: return true
	if via_owned:
		for o in _props.values():
			if is_instance_valid(o) and o != p and o.owner_peer == who and o.global_position.distance_to(at) <= reach: return true
	print("[props] refused %s to %d: %.1f m from them" % [p.prop_id, who, ra._head.global_position.distance_to(at)])
	return false

# ---------- RPCs ----------
@rpc("any_peer", "reliable", "call_remote", 2)
func request_own(id: String) -> void:
	if not Net.is_server or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who): return
	var p = _props[id]
	if not Net._rate_ok(who, "grab"):
		grab_refused.rpc_id(who, id)
		owner_changed.rpc_id(who, id, p.owner_peer)                                  # answer even a dropped request
		states_down.rpc_id(who, [[id, p.global_transform, Vector3.ZERO, Vector3.ZERO, -1.0]]); return
	if Net.powers and Net.powers.glue and Net.powers.glue.is_glued(p):     # WEB GLUE (web_glue.gd): stuck down — the server keeps it
		grab_refused.rpc_id(who, id)
		Net._notify(who, "That's webbed in place — it comes free when the web dissolves (~2 min)")
		states_down.rpc_id(who, [[id, p.global_transform, Vector3.ZERO, Vector3.ZERO, -1.0]]); return
	if not near_enough(who, p):                       # (audit L1) a grab from across the temple is a cheat, not a grab
		grab_refused.rpc_id(who, id)
		owner_changed.rpc_id(who, id, p.owner_peer)
		states_down.rpc_id(who, [[id, p.global_transform, Vector3.ZERO, Vector3.ZERO, -1.0]]); return
	if p.owner_peer == 1 or p.owner_peer == who or not Net.names.has(p.owner_peer):
		_apply_owner(p, who)
		owner_changed.rpc(id, who)
	else:
		grab_refused.rpc_id(who, id)
		owner_changed.rpc_id(who, id, p.owner_peer)     # refused: someone else is holding it
		states_down.rpc_id(who, [[id, p.global_transform, Vector3.ZERO, Vector3.ZERO, -1.0]])   # …and where it really is (#7)

## the server said NO to my grab (busy / someone else has it): it's not the give-back echo (#7)
@rpc("authority", "reliable", "call_remote", 2)
func grab_refused(id: String) -> void:
	_pending_req.erase(id)
	if _props.has(id): _force_drop(_props[id])

@rpc("authority", "reliable", "call_remote", 2)
func owner_changed(id: String, peer: int) -> void:
	if _rx_delay != 0.0 and not _rx_now:                      # (tests) a slow downlink — see _rx_delay
		if _rx_delay < 0.0: _rx_delay = maxf(float(OS.get_environment("IRIS_TEST_OWNER_RX_DELAY")), 0.0)
		if _rx_delay > 0.0: _rx_q.append([Time.get_ticks_msec() / 1000.0 + _rx_delay, id, peer]); return
	elif not _rx_q.is_empty() and not _rx_now: _rx_q.append([0.0, id, peer]); return     # delay switched off: keep the order
	if not _props.has(id): return
	var p = _props[id]
	if peer == my_id(): _pending_req.erase(id)
	elif peer == 1 and _pending_req.has(id) and (p.is_picked_up() or p.get("desktop_held")):
		return                               # the server finishing my give-back, before it reads my regrab request (#8)
	# (bug pass 5, mp/claim C2) the same race for CLAIMS: I hand a settled cup back, then knock it again (a dropped cup lands
	# on it, a hand comes at it) and claim it before the server's echo of that give-back reaches me. The stale echo set it
	# back to "the server's" here, the still-timer was dropped, and the server's yes to my claim then made it MINE with no
	# timer — never handed back (measured: owned by me 8 s+ with a 400 ms downlink, every run). The echo is older news than my
	# claim, which the server reads next and answers (yes, or no + where it really is) — so ignore it.
	if peer == 1 and _gb.has(id):
		var gb: int = _gb[id]; _gb.erase(id)
		if p.owner_peer == my_id() and int(p.get_meta("claimed_at", 0)) >= gb: return
	if peer != my_id() and (p.is_picked_up() or p.get("desktop_held")):
		_pending_req.erase(id)
		_force_drop(p)                       # lost the race for it
	_apply_owner(p, peer)
	# …and whatever the path: a prop that becomes mine while I'm not holding it is on the settle timer (it goes home when still)
	if peer == my_id() and not Net.is_server and not _still.has(id) and not (p.is_picked_up() or p.get("desktop_held")): _still[id] = 0.0

## (tests, bug pass 5) a slow DOWNLINK for owner_changed: every one reaching THIS peer is handled that many seconds late, in
## order — the give-back / re-claim race, reproducible on localhost (mp/claim C4). Set by the bot ctl cmd "owner_rx_delay"
## or IRIS_TEST_OWNER_RX_DELAY; 0 = off (the default, read once).
var _rx_delay := -1.0
var _rx_now := false
var _rx_q := []
func _rx_drain() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	while not _rx_q.is_empty() and now >= float(_rx_q[0][0]):
		var e: Array = _rx_q.pop_front()
		_rx_now = true; owner_changed(e[1], e[2]); _rx_now = false

@rpc("any_peer", "reliable", "call_remote", 2)
func give_back(id: String, xf: Transform3D) -> void:
	if not Net.is_server or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	var p = _props[id]
	if p.owner_peer != who or not Net._xf_ok(xf): return
	p.global_transform = xf
	p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
	p._net_lv = Vector3.ZERO; p._net_av = Vector3.ZERO           # (else _apply_owner hands it its last network velocity back — a
	_apply_owner(p, 1)                                          #  rescued glass arrived home at falling speed and shattered; #3)
	owner_changed.rpc(id, 1)
	snap(p)                                                     # everyone lands exactly on the resting pose (#9 twitch)

@rpc("any_peer", "unreliable_ordered", "call_remote", 2)
func states_up(batch: Array) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or batch.size() > 64 or not Net._rate_ok(who, "props"): return
	var ok := []
	for s in batch:
		if not (s is Array and s.size() == 5 and s[0] is String and s[1] is Transform3D and s[2] is Vector3 and s[3] is Vector3 and (s[4] is float)): continue
		if not _props.has(s[0]) or _props[s[0]].owner_peer != who or not Net._xf_ok(s[1]) or not is_finite(s[4]): continue
		if not (s[2].is_finite() and s[3].is_finite()) or s[2].length() > MAX_V or s[3].length() > MAX_W: continue   # a bad/cheating client can't break the shared sim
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
	if not p.get_meta("broken", false) and p.get("fixed") != true and p.get("docked") != true: p.freeze = false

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
	for p in Impacts._active.values():                         # only awake props can be touching anything new (#6)
		if not is_instance_valid(p) or p.owner_peer != me or p.freeze: continue
		var active: bool = p.is_picked_up() or p.get("desktop_held") == true \
			or p.linear_velocity.length() > CLAIM_SPEED or p.angular_velocity.length() > 2.0
		if not active: continue
		if not p.contact_monitor: continue                        # (Impacts owns contact reporting: on for held/fast props)
		for b in p.get_colliding_bodies():
			if _claim_n >= CLAIM_PER_S: return
			claim_now(b)

## HAND CLAIMS (10-27, Zeke+Vale spec §7 P1 "the second punching bag and the dummy LAG on punches"): a bare-hand punch
## never claimed anything (only props I simulate did) — the bag on my machine was a frozen copy, my fist met it as a wall
## and the server's answer came back a round trip + the 150 ms playback later. Now a hand of mine moving TOWARD a
## server-owned prop within HAND_CLAIM_R (or resting right on it) claims it BEFORE contact, so the punch lands on a live
## body here, with no lag; it hands itself back after SETTLE_S like any claim. (Normcore/Fiedler "authority follows
## interaction": the nearest interacting player simulates.)
const HAND_CLAIM_R := 0.25
const HAND_CLAIM_V := 0.3      ## m/s toward it (a hand hovering by a shelf doesn't keep claiming)
var _hand_prev := []
var _hand_q: PhysicsShapeQueryParameters3D
var hand_claims := 0           ## (tests)
func _claim_hands(delta: float) -> void:
	var pl = Net.world.player if Net.world else null
	if pl == null or not pl.has_method("get_pose") or delta <= 0.0: return
	var ps: Dictionary = pl.get_pose()
	var hands := []
	for k in ["left", "right"]: if ps.get(k) is Transform3D: hands.append((ps[k] as Transform3D).origin)
	if _hand_prev.size() != hands.size(): _hand_prev = hands.duplicate(); return
	if _hand_q == null:
		_hand_q = PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = HAND_CLAIM_R
		_hand_q.shape = sp; _hand_q.collision_mask = Layers.PROPS
	var space: PhysicsDirectSpaceState3D = pl.get_world_3d().direct_space_state
	for hi in hands.size():
		var h: Vector3 = hands[hi]; var v: Vector3 = (h - (_hand_prev[hi] as Vector3)) / delta
		_hand_prev[hi] = h
		if v.length() > 20.0: continue                                  # a teleport, not a hand
		_hand_q.transform = Transform3D(Basis(), h)
		for hit in space.intersect_shape(_hand_q, 8):
			var b = hit.collider
			if b == null or not ("prop_id" in b) or b.owner_peer != 1: continue
			var to: Vector3 = b.global_position - h
			# only a hand APPROACHING it claims (a hand resting beside it, or moving away after a release, re-took a handed-back
			# cup every second — mp/claim C2, 10-27)
			if v.dot(to.normalized()) > HAND_CLAIM_V:
				var before: int = b.owner_peer
				claim_now(b)
				if b.owner_peer != before: hand_claims += 1

## claim one server-owned prop I'm touching (my held/thrown prop hit it, or I walked into it)
func claim_now(b) -> void:
	if not _online() or Net.is_server or _claim_n >= CLAIM_PER_S: return
	if not ("prop_id" in b) or b.owner_peer != 1 or b.get("fixed") == true or b.get("docked") == true or not _props.has(b.prop_id) or _props[b.prop_id] != b: return
	if b.get_meta("broken", false): return
	_claim_n += 1
	_apply_owner(b, my_id())                 # live HERE now (optimistic)
	b.set_meta("claimed_at", Time.get_ticks_msec())          # (Breaks: it was a frozen copy when the hit landed — it never felt it)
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
	if p.owner_peer != 1 or p.get("fixed") == true or not Net._rate_ok(who, "claim") or (Net.powers and Net.powers.glue and Net.powers.glue.is_glued(p)) \
			or not near_enough(who, p, true):
		owner_changed.rpc_id(who, id, p.owner_peer)                                   # refused: back to following
		states_down.rpc_id(who, [[id, p.global_transform, Vector3.ZERO, Vector3.ZERO, -1.0]])   # …from where it really is
		return
	_apply_owner(p, who)
	owner_changed.rpc(id, who)

# ---------- streaming ----------
func _physics_process(delta: float) -> void:
	var _t0 := Time.get_ticks_usec()
	_physics_process_body(delta)
	_PERF.add("props", Time.get_ticks_usec() - _t0)

func _physics_process_body(delta: float) -> void:
	me = my_id()
	_out_of_bounds(delta)
	if not _online(): return
	var me := my_id()
	if not _rx_q.is_empty(): _rx_drain()
	if not Net.is_server: _claim_contacts(delta, me); _claim_hands(delta)
	# hand settled props back to the server
	if not Net.is_server:
		for id in _still.keys():
			var p = _props.get(id)
			if p == null or p.owner_peer != me: _still.erase(id); continue
			if p.is_picked_up() or p.get("desktop_held") or p.get("worn") == true: _still[id] = 0.0; continue   # (worn: headphones ride my head)
			_still[id] = _still[id] + delta if p.linear_velocity.length() < 0.05 and p.angular_velocity.length() < 0.1 else 0.0
			if _still[id] > SETTLE_S:
				_still.erase(id); _gb[id] = Time.get_ticks_msec()
				give_back.rpc_id(1, id, p.global_transform)
				_apply_owner(p, 1)                                  # mine no longer: a regrab now asks the server properly (#lower)
	_accum += delta
	if _accum < 1.0 / SEND_HZ: return
	_accum = 0.0
	# PRIORITY ACCUMULATOR (Fiedler "State Synchronization"; gap #1 10-24): it used to send the FIRST 64 awake props
	# every packet, so in a big collapse the rest froze for everyone else. Now every awake prop I simulate gains
	# priority each send (held 100, fast 10, slow 1), the top PER_PACKET go out and reset to 0 — everyone gets a turn.
	# A prop that just fell ASLEEP gets one last state (its exact resting pose) so followers don't stop short.
	var cand := []
	for id in _props:
		var p = _props[id]
		if p.owner_peer != me or p.get_meta("broken", false): continue
		var held: bool = p.is_picked_up() or p.get("desktop_held") == true
		if p.sleeping and not held:
			if _awake.has(id): _awake.erase(id); _prio[id] = 1e6          # its final resting state, first in line
			else: continue
		else:
			_awake[id] = true
			var sp: float = p.linear_velocity.length() + p.angular_velocity.length() * 0.2
			_prio[id] = float(_prio.get(id, 0.0)) + (100.0 if held else (10.0 if sp > 1.0 else 1.0))
		cand.append(id)
	if cand.is_empty(): return
	cand.sort_custom(func(a, b): return _prio[a] > _prio[b])
	var batch := []
	var now := Time.get_ticks_msec() / 1000.0
	for id in cand.slice(0, PER_PACKET):
		var p = _props[id]
		_prio[id] = 0.0
		batch.append([id, p.global_transform, p.linear_velocity, p.angular_velocity, now])
	if Net.is_server: states_down.rpc(batch)
	else: states_up.rpc_id(1, batch)

const PER_PACKET := 40
const MAX_V := 40.0
const MAX_W := 60.0
var _prio := {}
var _awake := {}

# ---------- out of bounds ----------
## Thrown off the edge / through the floor / into the void: it comes home (gap #4). Whoever simulates it decides.
const KILL_Y := -30.0
const KILL_R := 250.0
var _oob_t := 0.0
var oob_on := true                    ## (subway2 tests: harness/tempered.py throws props at a train window 2 km out — off)
func _out_of_bounds(delta: float) -> void:
	if not oob_on: return
	_oob_t += delta
	if _oob_t < 0.5: return
	_oob_t = 0.0
	var me := my_id()
	for id in _props:
		var p = _props[id]
		if p.freeze or not p.has_meta("home") or p.is_picked_up() or p.get("desktop_held") == true: continue
		if _online() and p.owner_peer != me: continue
		var o: Vector3 = p.global_position
		if o.y > KILL_Y and Vector2(o.x, o.z).length() < KILL_R: continue
		var home: Transform3D = p.get_meta("home")
		Impacts.forget(id)
		if _online() and not Net.is_server:
			p.global_transform = home; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
			_still.erase(id); _gb[id] = Time.get_ticks_msec(); give_back.rpc_id(1, id, home)
		else:
			p.global_transform = home; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
			snap(p)
		print("[props] %s fell out of the world — back home" % id)


# ---------- teleports (bug sweep 3 #8/#9) ----------
## A prop was TELEPORTED (reset button, respawn, out-of-world rescue, rack return): followers must SNAP there, not glide
## (a glide reads as a hit — phantom clatter — and old playback states make it blink back). Call AFTER moving it.
func snap(p) -> void:
	Impacts.forget(p.prop_id)
	if not _online(): return
	if Net.is_server: _snap_down.rpc(p.prop_id, p.global_transform)
	elif p.owner_peer == my_id(): _snap_up.rpc_id(1, p.prop_id, p.global_transform)

@rpc("any_peer", "reliable", "call_remote", 2)
func _snap_up(id: String, xf: Transform3D) -> void:
	if not Net.is_server or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	var p = _props[id]
	if not Net.names.has(who) or p.owner_peer != who or not Net._xf_ok(xf) or not Net._rate_ok(who, "grab"): return
	p.net_reset(xf); Impacts.forget(id)
	for other in Net.names.keys(): if other != who: _snap_down.rpc_id(other, id, xf)

@rpc("authority", "reliable", "call_remote", 2)
func _snap_down(id: String, xf: Transform3D) -> void:
	if not _props.has(id): return
	var p = _props[id]
	if p.owner_peer == my_id() and not p.freeze: return         # I simulate it: mine is the truth
	p.net_reset(xf); Impacts.forget(id)

# ---------- blade sounds (bug pass 3) ----------
## A blade sound (blade_sfx.gd) happened on the peer that simulates the blade: everyone near hears it (the pierce logic runs
## only where the blade is simulated, so without this only its holder heard a stab). Server relays; a client plays it.
const _BladeSfx = preload("res://scripts/blade_sfx.gd")
func blade_sfx_send(cat: String, at: Vector3, db: float, pitch: float) -> void:
	if not _online(): return
	if Net.is_server: for other in Net.names.keys(): _blade_sfx_down.rpc_id(other, cat, at, db, pitch)
	else: _blade_sfx_up.rpc_id(1, cat, at, db, pitch)

@rpc("any_peer", "unreliable", "call_remote", 2)
func _blade_sfx_up(cat: String, at: Vector3, db: float, pitch: float) -> void:
	if not Net.is_server: return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not (cat in _BladeSfx.CATS) or not Net._xf_ok(Transform3D(Basis(), at)) or not Net._rate_ok(who, "blade"): return
	_BladeSfx.play_local(cat, at, clampf(db, -40.0, 6.0), clampf(pitch, 0.5, 2.0))
	for other in Net.names.keys(): if other != who: _blade_sfx_down.rpc_id(other, cat, at, db, pitch)

@rpc("authority", "unreliable", "call_remote", 2)
func _blade_sfx_down(cat: String, at: Vector3, db: float, pitch: float) -> void:
	if not (cat in _BladeSfx.CATS): return
	_BladeSfx.play_local(cat, at, clampf(db, -40.0, 6.0), clampf(pitch, 0.5, 2.0))

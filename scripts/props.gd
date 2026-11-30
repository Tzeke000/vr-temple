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

const _RenderDiet := preload("res://scripts/render_diet.gd")
const _ShadowQ := preload("res://scripts/shadow_quality.gd")
const _PropGuard := preload("res://scripts/prop_guard.gd")
## (propguard-1112) the prop-settle audit (--nettest=propsettle, prop_settle_audit.gd) needs EVERY dynamic body's pose + overlaps at the
## moment it was created, before any physics step could kick it out of whatever it was spawned inside
func _ready() -> void:
	if "--nettest=propsettle" in OS.get_cmdline_user_args(): get_tree().node_added.connect(_pg_added)
func _pg_added(n: Node) -> void:
	if n is RigidBody3D: _pg_capture.call_deferred(n)
func _pg_capture(n: Node) -> void:
	if is_instance_valid(n) and n.is_inside_tree() and not _PropGuard.spawned.has(n.get_instance_id()):
		_PropGuard.spawned[n.get_instance_id()] = {"node": n, "xf": (n as Node3D).global_transform,
			"hit": _PropGuard.overlaps(n, (n as Node3D).global_transform), "ms": Time.get_ticks_msec()}

## (rest7a-1117) the IRIS_TOUCH_TRACE test hook: prints every body that ENTERS contact with one prop (body_entered's meaning),
## from Impacts.touching() polled each physics frame — contact_monitor stays OFF (boot_clean_unit C6: godot#95512 export spam)
func _touch_trace(p: RigidBody3D) -> void:
	Impacts.set_reporting(p, true); p.max_contacts_reported = maxi(p.max_contacts_reported, 8)
	var seen := {}
	var tick := func() -> void:
		if not is_instance_valid(p) or not p.is_inside_tree(): return
		var now := {}
		for o in Impacts.touching(p):
			now[o.get_instance_id()] = true
			if not seen.has(o.get_instance_id()):
				print("[touch] %s t=%.3f by %s (%s, layer %d) at %s me %s v %.3f" % [p.get("prop_id"), Time.get_ticks_msec() / 1000.0,
					o.get_path() if o.is_inside_tree() else o.name, o.get_class(),
					(o as CollisionObject3D).collision_layer if o is CollisionObject3D else -1,
					(o as Node3D).global_position if o is Node3D else Vector3.INF, p.global_position, p.linear_velocity.length()])
		seen.clear(); seen.merge(now)    # mutate: a lambda's captured local does not keep a reassignment
	get_tree().physics_frame.connect(tick)

func register(p: Node) -> void:
	_props[p.prop_id] = p
	var _tt := OS.get_environment("IRIS_TOUCH_TRACE")                    # (mp7a-1117) "b*" = every prop whose id starts with b
	if _tt != "" and (_tt == str(p.prop_id) or (_tt.ends_with("*") and str(p.prop_id).begins_with(_tt.trim_suffix("*")))) and p is RigidBody3D:   # (tf7c-1116, tests) WHO touches this prop
		_touch_trace(p as RigidBody3D)    # (rest7a-1117) via Impacts reporting — NEVER contact_monitor on a prop (bootspam C6)
	if coop and _share_none.has(str(p.prop_id)) and "share" in p: p.share = "none"     # (tests) IRIS_TEST_SHARE_NONE
	_apply_owner(p, 1)
	if body_proof(p): p.collision_mask &= ~BODY_PROOF_MASK      # (vehicles-1105) kinematic legs/torsos/remote hands don't plow it — body_proof
	if DisplayServer.get_name() != "headless":
		_RenderDiet.prop(p)                     # (perf-1105) a small prop casts no sun shadow
		if p.is_inside_tree(): _ShadowQ.track(p)   # (shadows-1110) a mid-sized one only near the camera
	if p.is_inside_tree() and not _late.has(p.prop_id):   # (propguard-1112, Zeke 11-12) never spawn INTO geometry: a prop whose
		_PropGuard.guard_spawn.call_deferred(p)   # shapes overlap a solid goes to the nearest clear spot (server/offline; printed) — at
		                                          # the frame's end, once its station has built the hinges/ropes that hold its own parts
	if p.is_inside_tree():                     # where it lives (Breaks respawns it here, whole and refilled)
		p.set_meta("home", p.global_transform)
		for lq in p.get_children():
			if lq.is_in_group("liquid") or lq.get("volume") != null and lq.has_method("capacity"):
				lq.set_meta("home_v", lq.volume); lq.set_meta("home_c", lq.color)
	if _late.has(p.prop_id) and p.is_inside_tree():          # (armory-1111) the late joiner's row came before I was built:
		var r: Array = _late[p.prop_id]; _late.erase(p.prop_id)  # its pose + owner now (its home stays where it was built)
		p.global_transform = r[1]
		_apply_owner(p, r[2])

func unregister(id: String) -> void:
	_props.erase(id); _still.erase(id); _gb.erase(id)
	# (coop6-1104) a prop deleted while held: its grips go too — else they'd count against HELD_MAX (R6) for good
	holders.erase(id); _hold_seq.erase(id); _coop_good.erase(id); _masked.erase(id); _sock_solo.erase(id); _glue_held.erase(id)
	_strings.erase(id); _hseq_rx.erase(id); _ffz.erase(id); _rel.erase(id); npc_held.erase(id)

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
		p.linear_velocity = PhysSafe.vel(p._net_lv, "props.gd:_apply_owner"); p.angular_velocity = PhysSafe.vel(p._net_av, "props.gd:_apply_owner")    # a claimed ball keeps rolling, not stop dead (#5)

## Joined / left a server: the server owns everything again.
func reset_owners() -> void:
	_pending_req.clear(); _gb.clear()
	if coop: holders.clear(); _hold_seq.clear(); _hseq_rx.clear(); _ffz.clear(); _note_last.clear()
	for id in _props: _apply_owner(_props[id], 1)

# ---------- local grab / drop ----------
## (coopgrab-1103) `hand` = which of my hands (0 L, 1 R; Iris's bot also 2 U, 3 D) — only read with IRIS_COOP_GRAB=1
func local_grabbed(p: Node, hand := 1, ranged := false) -> void:
	_still.erase(p.prop_id)
	if str(p.prop_id).begins_with("b"): Build.select(p)
	if coop and _online() and not Net.is_server: _coop_grab(p, hand, ranged); return
	if not _online() or Net.is_server or p.owner_peer == my_id(): 
		p.owner_peer = my_id() if _online() else 1
		return
	p.owner_peer = my_id()                    # optimistic; server may refuse
	_pending_req[p.prop_id] = true
	request_own.rpc_id(1, p.prop_id)

func local_dropped(p: Node) -> void:
	_still[p.prop_id] = 0.0
	if coop and _online() and not Net.is_server: local_released(p, -1)     # every hand of mine is off it
	if p.has_meta("chess") and Net.world:                     # a chess piece let go over the board snaps to its square
		var cs = Net.world.get_node_or_null("ChessSet")
		if cs: cs.on_drop(p)

## (audit L1) server: a grab / contact claim must come from near the prop, or, for a contact claim, from near a prop they already
## own (a throw that hits something far away: OWN_REACH_M of it). Like iris_hand_up's distance check.
## (netsafe-1106, docket M5) measured from the requester's HEAD — the server's newest and its played-back copy — to the prop's
## bounding sphere, at what that body can reach: Net.hand_reach (their arm at their avatar's size; hands are clipped to it in
## every pose now, so "my hand is over there" can't stretch it) + VR's ranged grab (XR Tools, rig_xr: 3 m × scale from the
## hand) + GRAB_PAD, + LAT_S of the prop's and the head's own speed (the server's copies trail the client: a catch, a grab on
## the swing). Was 6 m from the head OR EITHER HAND as claimed — a hand claimed 30 m out grabbed from 36 m.
const OWN_REACH_M := 6.0
const GRAB_RANGED_M := 3.0        ## = rig_xr pick.ranged_distance (× tracking scale)
const GRAB_PAD := 0.5
const GRAB_LAT_S := 0.3
func grab_reach(who: int) -> float:
	var r := Net.hand_reach(who) + GRAB_PAD
	if str(Net.kinds.get(who, "")) == "vr": r += GRAB_RANGED_M * maxf(Net.track_scale(who), 1.0)
	return r

func near_enough(who: int, p: Node, via_owned := false) -> bool:
	var ra = Net._remotes.get(who)
	if ra == null or not is_instance_valid(ra): return false      # no body on the server yet (never sent a pose)
	var at: Vector3 = p.global_position
	var heads := [ra._head.global_position]
	var hv := 0.0
	if ra._buf.size() >= 1 and int(ra._buf.back()[5]) < 0: heads.append((ra._buf.back()[1] as Transform3D).origin)   # (on a flycar: car frame)
	if ra._buf.size() >= 2:
		var a: Array = ra._buf[ra._buf.size() - 2]; var b: Array = ra._buf.back()
		var dt: float = float(b[0]) - float(a[0])
		if dt > 0.005 and int(a[5]) < 0 and int(b[5]) < 0: hv = minf((b[1] as Transform3D).origin.distance_to((a[1] as Transform3D).origin) / dt, Net.HEAD_V_MAX)
	if int(ra.get("ride_k") if ra.get("ride_k") != null else -1) >= 0: hv = maxf(hv, 25.0)    # riding a flycar: its speed (22 m/s cruise)
	var pv: float = p.linear_velocity.length() if p is RigidBody3D else 0.0
	var reach: float = grab_reach(who) + bound_r(p) + (pv + hv) * GRAB_LAT_S
	for q in heads:
		if q.distance_to(at) <= reach: return true
	if via_owned:
		var r2: float = OWN_REACH_M + pv * GRAB_LAT_S
		for o in _props.values():
			if is_instance_valid(o) and o != p and o.owner_peer == who and o.global_position.distance_to(at) <= r2: return true
	print("[props] refused %s to %d: %.1f m from them (reach %.1f m)" % [p.prop_id, who, ra._head.global_position.distance_to(at), reach])
	Net._safe_note(who, "grab_far", "%s refused: %.1f m from the head, reach %.1f m" % [p.prop_id, ra._head.global_position.distance_to(at), reach])
	return false

## the radius of a sphere round the prop's origin that holds all its colliders (cached on the prop)
func bound_r(p: Node) -> float:
	if p.has_meta("bound_r"): return float(p.get_meta("bound_r"))
	var r := 0.0
	for cs in p.find_children("*", "CollisionShape3D", true, false):
		if cs.shape == null or cs.get_parent() is HandSkin: continue        # (proxy8e) a parked hand skin's pose is not mine (its leaves lie inside my boxes)
		var a: AABB = cs.shape.get_debug_mesh().get_aabb()
		var x: Transform3D = (p as Node3D).global_transform.affine_inverse() * (cs as Node3D).global_transform
		for k in 8: r = maxf(r, (x * a.get_endpoint(k)).length())
	if r <= 0.0: r = 0.5
	p.set_meta("bound_r", r)
	return r

# ---------- RPCs ----------
@rpc("any_peer", "reliable", "call_remote", 2)
func request_own(id: String) -> void:
	if not Net.is_server or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who): return
	var p = _props[id]
	if coop: _server_grab(who, p, 1, null); return                 # (coopgrab) the holder set decides — mp/own's raw path too
	if npc_held.has(id): _npc_tug(who, p); _refuse_held(who, p); return   # (npc9d2) in an NPC's hand; (npc9d4) it may be ripped out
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
	if peer != my_id() and (p.is_picked_up() or p.get("desktop_held")) and not (coop and (_pending_req.has(id) or i_hold(id))):
		_pending_req.erase(id)
		_force_drop(p)                       # lost the race for it  (coop: a shared hold — holders_down decides, not this)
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
		_rx_now = true
		if e.size() > 3: holders_down.callv(e.slice(3))           # (coopgrab) holders_down rides the same slow downlink, in order
		else: owner_changed(e[1], e[2])
		_rx_now = false

@rpc("any_peer", "reliable", "call_remote", 2)
func give_back(id: String, xf: Transform3D) -> void:
	if not Net.is_server or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	var p = _props[id]
	if p.owner_peer != who or not Net._xf_ok(xf): return
	if coop and holders.has(id): return                         # (coopgrab) someone still has a hand on it
	_rel.erase(id)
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
		if _rel.has(s[0]) and not _rel_clamp(_props[s[0]], s, who): continue          # (netsafe-1106 M6) the throw's cap, server-side
		_props[s[0]].net_set(s[1], s[2], s[3], s[4])
		ok.append(s)
	if ok.is_empty(): return
	for other in Net.names.keys():
		if other != who: states_down.rpc_id(other, ok)

@rpc("authority", "unreliable_ordered", "call_remote", 2)
func states_down(batch: Array) -> void:
	for s in batch:
		# (gfhang-1123) a non-finite row never reaches my sim (the server's robot arm went NaN in hang #5 and streamed it)
		if not (s is Array and s.size() >= 4 and s[1] is Transform3D and Net._xf_ok(s[1]) and s[2] is Vector3 and s[3] is Vector3 \
				and (s[2] as Vector3).is_finite() and (s[3] as Vector3).is_finite()): continue
		if _props.has(s[0]) and _props[s[0]].owner_peer != my_id():
			_props[s[0]].net_set(s[1], s[2], s[3], s[4] if s.size() > 4 else -1.0)

## Full picture for a late joiner: every prop's transform + owner.
## (armory-1111) a row for a prop this peer hasn't built yet (the armory's weapons arrive over the frames after the world
## build) is kept in _late and applied when that prop registers — else a weapon someone moved would sit on its hook here.
var _late := {}
@rpc("authority", "reliable", "call_remote", 2)
func snapshot(rows: Array) -> void:
	for r in rows:
		if not _props.has(r[0]):
			if r is Array and r.size() >= 3 and r[0] is String and r[1] is Transform3D and r[2] is int and _late.size() < 512: _late[r[0]] = r
			continue
		var p = _props[r[0]]
		p.global_transform = r[1]
		_apply_owner(p, r[2])

func send_snapshot_to(peer: int) -> void:
	var rows := []
	for id in _props: rows.append([id, _props[id].global_transform, _props[id].owner_peer])
	snapshot.rpc_id(peer, rows)
	if coop:                                                    # (coopgrab) …and who has a hand on what
		for id in holders: _send_holders(_props[id], peer)

## Authority reset of a prop (buttons): make sure the server owns it again, wherever it was.
func take_back(p: Node) -> void:
	if coop and Net.is_server and holders.has(p.prop_id): _clear_grips(p, "taken back")
	if p.is_picked_up(): p.drop()
	if p.get("desktop_held") and Net.world and Net.world.player and Net.world.player.has_method("release_prop"):
		Net.world.player.release_prop(p)
	if p.owner_peer != 1:
		_apply_owner(p, 1)
		if Net.is_server: owner_changed.rpc(p.prop_id, 1)
	if not p.get_meta("broken", false) and p.get("fixed") != true and p.get("docked") != true: p.freeze = false

## A player left: their props come home to the server.
func reclaim_from(peer: int) -> void:
	if coop:                                                    # (coopgrab) their hands come off first (a shared hold hands over)
		_strings_drop_peer(peer)
		for id in holders.keys(): if _props.has(id): _remove_grips(_props[id], peer, -1)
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
		if not Impacts.reporting(p): continue                      # (Impacts owns contact reporting: on for held/fast props)
		for b in Impacts.touching(p):
			if _claim_n >= CLAIM_PER_S: return
			if coop and "prop_id" in b and holders.has(b.prop_id): continue    # (coopgrab) a held thing is held, not claimed
			if coop and "prop_id" in b and _too_heavy_for_me(b): continue        # (coopfix) nor what I couldn't lift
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
			if coop and holders.has(b.prop_id): continue                      # (coopgrab) the server holds it for its holders
			if coop and _too_heavy_for_me(b): continue                         # (coopfix-1104) a car my hand comes near stays the server's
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
			or not near_enough(who, p, true) or (coop and holders.has(id)) or npc_held.has(id) \
			or (coop and solo_too_heavy(p.mass, _grip_strength(who, 2, STRENGTH_MAX) * 2.0 / (Strength.G * 1.3))):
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
	if not npc_held.is_empty(): _npc_follow()
	_out_of_bounds(delta)
	if not _online(): return
	_body_proof_step(delta)
	var me := my_id()
	if not _rx_q.is_empty(): _rx_drain()
	if coop and Net.is_server:
		_hand_proof_sweep(delta)
		_glue_sweep(delta)
		if holders.is_empty(): _streamed.clear()
		else: _coop_tick(delta)
		if not _streamed.is_empty(): _coop_send_fast()
	if coop and not Net.is_server and not _ffz.is_empty(): _coop_hand_hist(delta)
	if coop and not Net.is_server and not holders.is_empty(): _coop_endure(delta)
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
		if _streamed.has(id): continue                                   # (coop step 5) sent per recipient: _send_around_holds
		var held: bool = p.is_picked_up() or p.get("desktop_held") == true or (coop and holders.has(id)) or npc_held.has(id)
		if p.sleeping and not held:
			if _awake.has(id): _awake.erase(id); _prio[id] = 1e6          # its final resting state, first in line
			else: continue
		else:
			_awake[id] = true
			var sp: float = p.linear_velocity.length() + p.angular_velocity.length() * 0.2
			_prio[id] = float(_prio.get(id, 0.0)) + (100.0 if held else (10.0 if sp > 1.0 else 1.0))
		cand.append(id)
	if not test_mute.is_empty(): cand = cand.filter(func(i): return not test_mute.has(i))   # (netsafe-1106 tests: a forged stream)
	if cand.is_empty() and _streamed.is_empty(): return
	cand.sort_custom(func(a, b): return _prio[a] > _prio[b])
	var batch := []
	var now := Time.get_ticks_msec() / 1000.0
	for id in cand.slice(0, PER_PACKET):
		var p = _props[id]
		_prio[id] = 0.0
		batch.append([id, p.global_transform, p.linear_velocity, p.angular_velocity, now])
	if Net.is_server:
		if _streamed.is_empty(): states_down.rpc(batch)
		else: _send_around_holds(batch, now)
	elif not batch.is_empty(): states_up.rpc_id(1, batch)

const PER_PACKET := 40
const MAX_V := 40.0
const MAX_W := 60.0
var _prio := {}
var _awake := {}

# ---------- out of bounds ----------
## Thrown off the edge / through the floor / into the void: it comes home (gap #4). Whoever simulates it decides.
const KILL_Y := -30.0
var _oob_t := 0.0
var oob_on := true                    ## (subway2 tests: harness/tempered.py throws props at a train window 2 km out — off)
static func in_bounds(o: Vector3) -> bool:
	return o.y > KILL_Y and (Net.world == null or not Net.world.has_method("in_play") or Net.world.in_play(o))
func _out_of_bounds(delta: float) -> void:
	if not oob_on: return
	_oob_t += delta
	if _oob_t < 0.5: return
	_oob_t = 0.0
	var me := my_id()
	var dead := []
	for id in _props:
		var p = _props[id]
		if not is_instance_valid(p): dead.append(id); continue          # (tf7c-1116) freed without unregistering: 71 SCRIPT ERRORs a run
		if p.freeze or not p.has_meta("home") or p.is_picked_up() or p.get("desktop_held") == true: continue
		if _online() and p.owner_peer != me: continue
		# (fix9d3-1128) temple / Lumen / Temple Avenue = world.gd play_areas(). No world (unit scenes, their stub worlds) = no layout to leave: only a fall
		if in_bounds(p.global_position): continue
		var home: Transform3D = p.get_meta("home")
		if not in_bounds(home.origin):           # (fix9d_motion) a home off the map too (a build piece SAVED after it fell: y −35.6) went
			p.freeze = true                      # "back home" every 0.5 s forever (211 lines + a snap RPC each, earth4/5mp) ⇒ park it once
			print("[props] %s: its home %s is off the map too — parked" % [id, home.origin]); continue
		Impacts.forget(id)
		if _online() and not Net.is_server:
			p.global_transform = home; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
			_still.erase(id); _gb[id] = Time.get_ticks_msec(); give_back.rpc_id(1, id, home)
		else:
			p.global_transform = home; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
			snap(p)
		print("[props] %s fell out of the world — back home" % id)
	for id in dead: _props.erase(id)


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

# ---------- CO-OP GRAB (coopgrab-1103; research/coop_grab_design_2026-11-03.md §3) ----------
## IRIS_COOP_GRAB=1: several hands — anyone's — may hold ONE prop (four people lift the boulder; a tug; a hand-off). The
## SERVER keeps the holder set: id -> {grab_key: grip}, grab_key = peer·4 + hand. `owner_peer` keeps meaning "who
## integrates it": nobody holding = the old rules; one PLAYER holding (one hand or both) = that player, exactly today's
## path; two or more players = the server (STEP 2, COOP_SERVER below). A second grab no longer refuses — it adds a grip.
## Every change goes out as holders_down(id, seq, rows, integrator, state): one counter per prop (hold_seq) so an older
## message never undoes a newer one (the C2/C4 race class). Off = not one line of this runs.
## (coopon-1106, Zeke 11-06: co-op grab ON) THE SERVER DECIDES. server.cfg [game] coop_grab (default true) is read when the
## server starts (Net.start_server → set_coop); every client is told in the join handshake (Net._on_auth: an auth packet
## ["rules", {coop_grab}] BEFORE the server completes auth, so it lands before the welcome and the props snapshot) and
## follows it — no client env needed. Offline / before a join: off (the old single-holder rules). IRIS_COOP_GRAB stays a
## LOCAL override for tests: "1" forces on, "0" forces off, unset = follow the server. Changing server.cfg needs a server
## restart (clients learn it only at join). Old clients can't follow the server's word ⇒ Net.AUTH_VERSION 2 turns them away
## with "update the game" instead of letting them run single-holder rules against a co-op server (a desync).
signal coop_changed(on: bool)
var _coop_env := OS.get_environment("IRIS_COOP_GRAB")
var coop := _coop_env == "1"
var coop_source := "env" if _coop_env != "" else "default"   ## (tests / status) who set `coop`: env | server | server.cfg | default

## set the co-op switch (the server's word, or server.cfg on the server). The env override wins. A change clears every
## co-op table — a hold set built under one rule never carries into the other.
func set_coop(on: bool, source: String) -> void:
	if _coop_env != "": on = _coop_env == "1"; source = "env"
	coop_source = source
	if on == coop: return
	holders.clear(); _hold_seq.clear(); _hseq_rx.clear(); _ffz.clear(); _note_last.clear(); _coop_good.clear(); _sock_solo.clear()
	coop = on
	print("[props] co-op grab %s (%s)" % ["ON" if on else "OFF", source])
	coop_changed.emit(on)
var _share_none: PackedStringArray = OS.get_environment("IRIS_TEST_SHARE_NONE").split(",", false)   ## (tests, mp/holdset H5) prop ids that refuse sharing
const COOP_HANDS := 4                 ## grab_key = peer·4 + hand (L 0, R 1; Iris's cable arms U 2, D 3)
var holders := {}                     ## id -> server: {key: grip}  ·  client: [[peer, hand, grip_local], …] (the latest holders_down)
var _hold_seq := {}                   ## server: id -> the last seq sent
var _hseq_rx := {}                    ## client: id -> the newest seq applied
var hold_stale := 0                   ## (tests, mp/holdset H4) holders_down ignored as older than one already applied
var _ffz := {}                        ## client: id -> true: I froze my held copy as a FOLLOWER (thaw it if it becomes mine)
var _coop_good := {}                  ## server: id -> [xf, lv, av] the last finite state of a server-integrated hold (step 2)
## STEP 2 (coopgrab-1103): two or more PLAYERS on one prop ⇒ the SERVER integrates it, each hand a force-limited input
## (scripts/coop_drive.gd; hinged props keep the first holder until step 6)
const COOP_SERVER := true
const _CoopDrive = preload("res://scripts/coop_drive.gd")
var coop_nan := 0                     ## (tests, mp/coop CO4) server-integrated holds that went non-finite (restored + dropped)
var _hd_prev := {}                    ## (tests) id -> the holders_down args applied BEFORE the latest (H4 replays it)
var _hd_last := {}

## (grabfix-1108, Zeke in the headset 11-08: "the LAST thing I grabbed comes out of my hand"; "release one hand ⇒ it lets go
## with both") the hand is the XRController3D ABOVE the pickup — not only its direct parent. Since 10-26 FunctionPickup rides
## the CollisionHand (controller → CollisionHand → FunctionPickup), so `get_parent()` was never the controller and EVERY VR
## hand came back 1: the server keyed both hands as one ⇒ R6 "one thing per hand" evicted the other hand's prop, and a
## two-hand hold had ONE grip, which the first hand's release_up removed (holders_down then force-dropped both hands).
## Hidden while co-op grab was off by default; coopon-1106 (co-op ON on every server) exposed it.
static func hand_of(by) -> int:
	var c = by.get_parent() if by is Node else null
	while c != null and not (c is XRController3D): c = c.get_parent()
	return 0 if c is XRController3D and str(c.tracker) == "left_hand" else 1

## (npc9d2-1126) SERVER: an NPC's hand holds `p` (npc.gd weapon state). The server owns it (peer 1, frozen kinematic) and moves it with the
## hand every tick; clients follow the server's stream like any server-owned prop (always sent: `held`). No player may grab or claim it.
var npc_held := {}                    ## id -> {hand: Node3D, gl: grip in the prop's frame, key: the NPC's damage key}
func server_hold(p: Node, hand: Node3D, gl: Transform3D, key: String) -> void:
	_apply_owner(p, 1)
	if _online(): owner_changed.rpc(p.prop_id, 1)
	p.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; p.freeze = true
	npc_held[p.prop_id] = {"hand": hand, "gl": gl, "key": key}
func server_drop(p: Node) -> void:
	if npc_held.erase(p.prop_id): p.freeze = p.get("fixed") == true
func _npc_follow() -> void:
	for id in npc_held.keys():
		var p = _props.get(id); var h = npc_held[id]
		if p == null or not is_instance_valid(h.hand): npc_held.erase(id); continue
		p.global_transform = (h.hand as Node3D).global_transform * (h.gl as Transform3D).affine_inverse()

## the XR pickup signals → here (prop.gd): coop counts HANDS (`grabbed` fires per hand), the old path counted the first grab
func on_picked_up(p: Node) -> void:
	if not coop: local_grabbed(p)
func on_hand_grabbed(p: Node, by) -> void:
	if coop: local_grabbed(p, hand_of(by), by is Node and by.get("picked_up_ranged") == true)

## client: how many PLAYERS have a hand on it (≥ 1)
func peers_on(id: String) -> int:
	var seen := {}
	for r in holders.get(id, []): seen[int(r[0])] = true
	return maxi(seen.size(), 1)

## client: another player has a hand on it (their weight-sharing decides what lifts — the server's sum, not my strength)
func others_on(id: String) -> bool:
	var me_ := my_id()
	for r in holders.get(id, []): if int(r[0]) != me_: return true
	return false

func i_hold(id: String) -> bool:
	var me_ := my_id()
	for r in holders.get(id, []): if int(r[0]) == me_: return true
	return false

## my copy is held by me but integrated elsewhere (the first holder / the server): it follows the stream, my hand is input
func coop_follower(p: Node) -> bool:
	return coop and _online() and not Net.is_server and holders.has(p.prop_id) and p.owner_peer != my_id()

func _my_hand_xf(hand: int) -> Transform3D:
	var pl = Net.world.player if Net.world else null
	if pl == null or not pl.has_method("get_pose"): return Transform3D()
	var ps: Dictionary = pl.get_pose()
	var k := "left" if hand == 0 else "right"
	if hand >= 2 and pl.has_method("_hand_pos"): return Transform3D(Basis(), pl._hand_pos("U" if hand == 2 else "D"))
	return ps[k] if ps.get(k) is Transform3D else Transform3D()

func _coop_grab(p: Node, hand: int, ranged := false) -> void:
	var id: String = p.prop_id; var me_ := my_id()
	# someone else has hands on it (or it's theirs, in flight): JOIN — my copy keeps following, nothing jumps to my hand
	var joining: bool = p.owner_peer != me_ and (p.owner_peer != 1 or holders.has(id))
	# (coopfix-1104) too heavy for me ALONE (both hands): the server integrates it from my first grip (_server_heavy) — my copy
	# never simulates it, not even for the RTT before holders_down says so
	var pl = Net.world.player if Net.world else null
	if not joining and p.owner_peer != me_ and COOP_SERVER and p.get("jointed") != true and pl \
			and solo_too_heavy(p.mass, Strength.capacity(pl, 2)): joining = true
	if joining:
		p.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; p.freeze = true; _ffz[id] = true    # (thawed if it turns out mine)
	elif p.owner_peer != me_:
		p.owner_peer = me_                                       # optimistic, like today; the server may refuse
	if p.owner_peer != me_ or joining or not i_hold(id): _pending_req[id] = true
	var gl: Transform3D = p.global_transform.affine_inverse() * _my_hand_xf(hand)
	# (step 4) MY strength goes with it — the server can't read my Settings; it clamps what I say (_strength_k)
	grab_up.rpc_id(1, id, hand, gl, Strength.max_force(pl, 1) if pl else 0.0, ranged)

## one hand of mine came off (hand -1 = all of them)
func local_released(p: Node, hand: int) -> void:
	if not (coop and _online()) or Net.is_server: return
	var lv: Vector3 = p.linear_velocity if not p.freeze else Vector3.ZERO
	var av: Vector3 = p.angular_velocity if not p.freeze else Vector3.ZERO
	release_up.rpc_id(1, p.prop_id, hand, lv, av)

@rpc("any_peer", "reliable", "call_remote", 2)
func grab_up(id: String, hand: int, gl: Transform3D, sn: float, ranged: bool) -> void:
	if not Net.is_server or not coop or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who): return
	_server_grab(who, _props[id], hand, gl, sn, ranged)

@rpc("any_peer", "reliable", "call_remote", 2)
func release_up(id: String, hand: int, lv: Vector3, av: Vector3) -> void:
	if not Net.is_server or not coop or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not lv.is_finite() or not av.is_finite(): return
	_remove_grips(_props[id], who, hand)

## server: a hand asks to hold `p`. The same checks and the same answers as request_own (rate, web glue, reach); the ONE
## change is at today's "someone else is holding it": with share != "none" the hand joins instead.
func _server_grab(who: int, p: Node, hand: int, gl, sn := 0.0, ranged := false) -> void:
	var id: String = p.prop_id
	if npc_held.has(id): _npc_tug(who, p, hand); _refuse_held(who, p); return   # (npc9d2) in an NPC's hand; (npc9d4) it may be ripped out
	if not Net._rate_ok(who, "grab"):
		grab_refused.rpc_id(who, id)
		owner_changed.rpc_id(who, id, p.owner_peer)
		states_down.rpc_id(who, [[id, p.global_transform, Vector3.ZERO, Vector3.ZERO, -1.0]]); return
	# (step 6 R4) glued and nobody holding it: stuck down, refused as ever. Glued WHILE held (glue_take): it's a held thing the
	# server integrates — more hands may join it (a refusal here used to drop the holder's whole grip, mp/share6b G2)
	if Net.powers and Net.powers.glue and Net.powers.glue.is_glued(p) and holders.get(id, {}).is_empty():
		grab_refused.rpc_id(who, id)
		Net._notify(who, "That's webbed in place — it comes free when the web dissolves (~2 min)")
		states_down.rpc_id(who, [[id, p.global_transform, Vector3.ZERO, Vector3.ZERO, -1.0]]); return
	if not near_enough(who, p):
		grab_refused.rpc_id(who, id)
		owner_changed.rpc_id(who, id, p.owner_peer)
		states_down.rpc_id(who, [[id, p.global_transform, Vector3.ZERO, Vector3.ZERO, -1.0]]); return
	hand = clampi(hand, 0, COOP_HANDS - 1)
	# (step 6 R6) ONE THING PER HAND: a hand that grabs this can't still be holding something else — a grip the server still has
	# for it elsewhere is stale (a lost release_up) and goes; and at most HELD_MAX things per player, whoever else holds them
	if gl != null:                                                # (a real hand's grab_up — not a raw request_own, which names no hand)
		for id2 in holders.keys():
			if id2 != id and holders[id2].has(who * COOP_HANDS + hand) and _props.has(id2): _remove_grips(_props[id2], who, hand)
	if _held_by(who, id) >= HELD_MAX:
		print("[props] coop grab refused: %s to %d — already holding %d things" % [id, who, HELD_MAX])
		_refuse_held(who, p); Net._notify(who, "Your hands are full — you can hold two things at once"); return
	var hs: Dictionary = holders.get(id, {})
	var others := false
	for k in hs: if int(hs[k].peer) != who: others = true
	if hs.is_empty(): _sock_solo.erase(id)
	# (step 6 R6) taken OUT OF A SOCKET (still docked when the first hand closes on it): that hold stays one player's
	if hs.is_empty() and p.get("docked") == true: _sock_solo[id] = true
	if not others:
		# nobody else has a hand on it. In flight from someone (their throw) = a CATCH (step 3, design §3.3): it becomes mine,
		# integrated by me from the thrower's newest state (holders_down carries it) — catching a ball thrown at you.
		# (coopfix-1104) …unless it's too heavy for them alone: then it's mine (the server's) from this first grip (_server_heavy)
		if p.owner_peer != who and not _server_heavy(p, [who], {who: _strength_k(who, sn, false)}):
			_apply_owner(p, who)
			owner_changed.rpc(id, who)
	elif str(p.get("share")) == "none":
		_refuse_held(who, p); return                              # today's answer, word for word
	elif _sock_solo.has(id) or p.get("docked") == true:
		print("[props] coop join refused: %s to %d — taken out of a socket (single holder)" % [id, who])
		_refuse_held(who, p); return
	else:
		var why := _join_refusal(who, p, hand, ranged)          # (step 3) the anti-grief rules for joining someone's hold
		if why != "":
			print("[props] coop join refused: %s to %d — %s" % [id, who, why])
			_refuse_held(who, p); Net._notify(who, why); return
	var key := who * COOP_HANDS + hand
	if not (gl is Transform3D) or not Net._xf_ok(gl) or not (gl as Transform3D).origin.length() <= _reach_of(p) + 0.3:
		gl = p.global_transform.affine_inverse() * _server_hand_xf(who, hand)     # (a bad grip offset: where the server sees it)
	elif others:
		# (step 4) JOINING a hold: the grip is where the server sees that hand on the prop's NEWEST state — the client measured it on
		# its own copy, which follows the stream 150 ms late: on a boulder rolling a few cm under the other hands every grip started
		# out several cm (up to 9) off, yanked at once, and the slips cascaded (mp/coop4). A pose that isn't fresh: the client's.
		var hx = _hand_now(who, hand, Time.get_ticks_msec() / 1000.0)
		if hx != null and float(hx[3]) < COOP_POSE_GAP_S:
			var sv: Transform3D = (_state_of(p)[0] as Transform3D).affine_inverse() * (_server_hand_xf(who, hand))
			if sv.origin.length() <= _reach_of(p) + 0.3: gl = sv
	if _DBG and gl is Transform3D:
		var sv: Transform3D = p.global_transform.affine_inverse() * _server_hand_xf(who, hand)
		print("[coopdbg] grab %s by %d hand %d: client grip %s, server's view %s (Δ %.3f m), prop at %s owner %d" % [id, who, hand,
			(gl as Transform3D).origin.snapped(Vector3.ONE * 0.001), sv.origin.snapped(Vector3.ONE * 0.001), sv.origin.distance_to((gl as Transform3D).origin),
			p.global_position.snapped(Vector3.ONE * 0.001), p.owner_peer])
	if not hs.has(key):
		hs[key] = {"peer": who, "hand": hand, "gl": gl, "sn": 0.0, "since": Time.get_ticks_msec() / 1000.0, "strain": 0.0, "slip_t": 0.0,
			"far_t": 0.0, "k": _strength_k(who, sn)}
		holders[id] = hs
		_grip_body(p, who, true)
	_hold_changed(p)

## server (step 3, design §3.3 anti-grief; step 6 R6, Zeke 11-04): why `who` may NOT put hand `hand` on `p`, which another
## player holds ("" = may).   · a ranged / force grab only takes what NOBODY holds   · the hand itself must be within JOIN_HAND_M
## of the prop's surface (the 6 m near_enough is fine for a grab, not for a tug from across the room). The per-player cap
## (HELD_MAX things, shared or not) and the socket rule are in _server_grab.
const JOIN_HAND_M := 0.3
const HELD_MAX := 2
var _sock_solo := {}                  ## server: id -> true: this hold began by taking it out of a socket (no one joins it)
func _join_refusal(who: int, p: Node, hand: int, ranged: bool) -> String:
	if ranged: return "Someone's holding that — you'd have to take hold of it with your hand"
	if hand <= 1 and not _hand_near(p, _server_hand_xf(who, hand).origin, JOIN_HAND_M):
		return "Get your hand on it first — someone's holding that"
	return ""

## server: how many things OTHER than `except` `who` has a hand on
func _held_by(who: int, except: String) -> int:
	var n := 0
	for id2 in holders:
		if id2 == except: continue
		for k in holders[id2]:
			if int(holders[id2][k].peer) == who: n += 1; break
	return n

## server: is point `at` within `m` of `p`'s collider (its real shape, not its centre)
func _hand_near(p: Node, at: Vector3, m: float) -> bool:
	if not at.is_finite() or at == Vector3.ZERO: return false
	var q := PhysicsShapeQueryParameters3D.new(); var sh := SphereShape3D.new(); sh.radius = m
	q.shape = sh; q.transform = Transform3D(Basis(), at); q.collision_mask = p.collision_layer
	for h in p.get_world_3d().direct_space_state.intersect_shape(q, 32):
		if h.collider == p: return true
	return false

## server (step 4, design §3.4): the client's strength is ITS setting — it says how strong one hand of its is (N); I clamp
## that to [STRENGTH_MIN, STRENGTH_MAX] × what its avatar's weight gives at Strength 1, so a cheat gets at most 2× a strong human.
## → the multiplier on my own figure (_grip_strength). 0 / missing (request_own, a raw grab) = 1.
const STRENGTH_MIN := 0.5
const STRENGTH_MAX := 2.0
func _strength_k(who: int, sn: float, log := true) -> float:
	if not is_finite(sn) or sn <= 0.0: return 1.0
	var k := clampf(sn / _grip_strength(who, 1, 1.0), STRENGTH_MIN, STRENGTH_MAX)
	if log: print("[props] coop strength from %d: says %.0f N a hand (×%.2f of mine) → ×%.2f" % [who, sn, sn / _grip_strength(who, 1, 1.0), k])
	return k

## (npc9d4) a grab at a weapon in an NPC's hand starts its rip contest (npc.gd tug_start: a hard yank or two hands win it)
func _npc_tug(who: int, p: Node, hand := -1) -> void:
	var npc = (npc_held[p.prop_id].hand as Node).get_parent()
	if npc and npc.has_method("tug_start"): npc.tug_start(who, hand)

func _refuse_held(who: int, p: Node) -> void:
	var id: String = p.prop_id
	grab_refused.rpc_id(who, id)
	owner_changed.rpc_id(who, id, p.owner_peer)     # refused: someone else is holding it
	states_down.rpc_id(who, [[id, p.global_transform, Vector3.ZERO, Vector3.ZERO, -1.0]])

func _reach_of(p: Node) -> float:
	var s = p.get("size")
	return (s as Vector3).length() if s is Vector3 else 1.0

## server: a player with a hand on a prop — BOTH their hand bodies stop colliding with it (no squeezing it out of their own grip,
## and their free hand coming in to take hold doesn't shove it: those colliders are kinematic, infinite mass — a bot's second hand
## pressing in kicked the 156 kg boulder to 4.25 m/s, mp/coop4). Back on only once both hands are CLEAR of it (as rig_iris's
## _unclamp_later: dropping the exception while a hand is inside makes Jolt shove the prop out of it).
## (step 3 fix: hand_bodies, the REMOTE_HAND colliders — step 1 read ra._hands, the MESH hands, so no exception was ever made)
func _grip_body(p: Node, peer: int, on: bool) -> void:
	var ra = Net._remotes.get(peer)
	if ra == null or not is_instance_valid(ra) or ra.get("hand_bodies") == null: return
	if not on: _unclamp_later(p, peer); return
	for hb in _holder_solids(ra): p.add_collision_exception_with(hb)

## (coop5-1104) what of a holder doesn't collide with what they hold: both hand bodies AND their own body (the capsule, Iris's eye).
## On the server the capsule is kinematic — infinite mass — and a VR player holds a box against their chest: the shared 25 kg box
## sat 6 mm from a holder's capsule and, pulled toward it by the grips, stuck there under 386 N of lift (mp/coop5: lifted 2 runs
## of 7 with the bots 0.35 m from it, 3 of 3 at 0.6 m). A SOLO hold never meets its holder's body either (the player's own body
## isn't in prop.gd's HOLD_MASK), so a shared one now behaves the same; other people's bodies still block it.
func _holder_solids(ra) -> Array:
	var out := []
	for hb in ra.hand_bodies: if hb is PhysicsBody3D and is_instance_valid(hb): out.append(hb)
	for k in ["_body", "_iris_eye_col"]:
		var b = ra.get(k)
		if b is PhysicsBody3D and is_instance_valid(b): out.append(b)
	return out

## ── THE THROW CAP, SERVER-SIDE (netsafe-1106, docket M6) ─────────────────────────────────────────────────────────────────────
## prop.gd let_go caps a throw at min(MAX_THROW 16 m/s, √(2·F·0.7 m / mass)) — on the CLIENT: a modified client streamed its prop at
## up to MAX_V (40 m/s) and the server forwarded it. Now, when the last hand comes off a prop a client owns (co-op holders: a
## release, a slip, a tug lost), the server opens a RELEASE WINDOW on it, and every state that owner streams is held to:
##   speed     ≤ cap + g·τ + REL_V_PAD, and ACROSS (horizontal) ≤ cap + REL_V_PAD   (τ = since the release; the cap at STRENGTH_MAX × that avatar's
##                                                               two-hand force — the most any honest client of theirs could throw)
##   place     inside the BALLISTIC CONE from where the server saw it let go: within (cap + REL_V_PAD)·σ + REL_X_PAD of x0 − ½gσ²ŷ
##             for some σ ≤ τ + REL_LAG_S (the server's copy trails the owner's), and each state within the speed bound × its
##             time step (+ REL_STEP_PAD) of the one before
## (a bounce, a hit wall only ever slow it). A state over either is CLIPPED (speed to the bound, position pulled back onto it) before
## the server integrates it and forwards it — every peer sees the plausible throw. These strict bounds hold for REL_WIN_S (for
## the whole REL_STICKY_S once a state was clipped, so a cheat can't wait them out); after that, until the prop goes home / is
## grabbed / REL_STICKY_S, the GAIN rule: no faster than the fastest it has been + g·dt + REL_GAIN_PAD (a kick from a mover).
## With co-op OFF (server.cfg coop_grab=false) the server never hears a release — not covered there (MAX_V 40 only).
const REL_WIN_S := 0.5
const REL_STICKY_S := 10.0
const REL_V_PAD := 1.0
const REL_LAG_S := 0.25
const REL_X_PAD := 1.0
const REL_GAIN_PAD := 8.0
const REL_STEP_PAD := 0.15
var test_mute := {}                   ## (TESTS, bots) prop ids my own stream skips while rig_iris forges theirs
var _rel := {}                        ## server: id -> {peer, t0, x0, cap, sticky, vtop, t}
func throw_cap(who: int, p: Node) -> float:
	var f: float = _grip_strength(who, 2, STRENGTH_MAX) * 2.0                     # both hands, the strongest the server allows
	var m: float = maxf(float(p.mass) if p is RigidBody3D else 1.0, 0.02)
	return minf(16.0, sqrt(2.0 * f * 0.7 / m))                                     # = prop.gd MAX_THROW / THROW_STROKE_M

func _arm_release(p: Node) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var c := throw_cap(p.owner_peer, p)
	_rel[p.prop_id] = {"peer": p.owner_peer, "t0": now, "x0": p.global_position, "cap": c, "sticky": false, "vtop": c, "t": now}

## server: hold one streamed state [id, xf, lv, av, t] of a released prop to the window's bounds (clips it in place) → keep it?
func _rel_clamp(p: Node, s: Array, who: int) -> bool:
	var w: Dictionary = _rel[s[0]]
	var now := Time.get_ticks_msec() / 1000.0
	var tau: float = now - float(w.t0)
	if int(w.peer) != who or p.owner_peer != who or tau > REL_STICKY_S:
		_rel.erase(s[0]); return true
	var g := Strength.G
	var v: Vector3 = s[2]
	var vmax: float
	if tau <= REL_WIN_S or w.sticky: vmax = float(w.cap) + g * tau + REL_V_PAD
	else: vmax = float(w.vtop) + g * maxf(now - float(w.t), 0.0) + REL_GAIN_PAD
	var why := ""
	if v.length() > vmax:
		why = "speed %.1f > %.1f m/s" % [v.length(), vmax]; v = v.limit_length(vmax); s[2] = v
	var hz := Vector2(v.x, v.z)
	if (tau <= REL_WIN_S or w.sticky) and hz.length() > float(w.cap) + REL_V_PAD:      # gravity never adds ACROSS: g·τ is for falling
		hz = hz.limit_length(float(w.cap) + REL_V_PAD)
		why += (" · " if why != "" else "") + "across %.1f m/s" % Vector2(v.x, v.z).length()
		v = Vector3(hz.x, v.y, hz.y); s[2] = v
	if tau <= REL_WIN_S or w.sticky:
		# BALLISTIC CONE: thrown at ≤ cap from x0, it is within cap·σ of x0 − ½gσ²ŷ at every σ ≤ τ (a hit only stops it sooner ⇒
		# some σ < τ). Over ⇒ pulled back onto the sphere at σ = τ.
		var tl := tau + REL_LAG_S
		var xf: Transform3D = s[1]
		var off: Vector3 = xf.origin - (w.x0 as Vector3)
		var ok := false
		for i in 9:
			var sg: float = tl * float(i) / 8.0
			if (off + Vector3(0, 0.5 * g * sg * sg, 0)).length() <= (float(w.cap) + REL_V_PAD) * sg + REL_X_PAD: ok = true; break
		if not ok:
			var c: Vector3 = (w.x0 as Vector3) - Vector3(0, 0.5 * g * tl * tl, 0)
			var rr: float = (float(w.cap) + REL_V_PAD) * tl + REL_X_PAD
			why += (" · " if why != "" else "") + "%.1f m from the release, outside the throw's reach" % off.length()
			xf.origin = c + (xf.origin - c).limit_length(rr); s[1] = xf
	# STEP: from the last state I accepted, no farther than the speed bound × the time between them (the sender's stamps, never
	# more than the arrival gap + 0.15 s) — else the cone alone let each state jump ahead to its edge (drawn at 39 m/s)
	var xs: Transform3D = s[1]
	if w.has("xp"):
		var dta: float = now - float(w.ta)
		var dt: float = clampf(float(s[4]) - float(w.tp), 0.0, dta + 0.15) if is_finite(float(s[4])) and float(s[4]) >= 0.0 else dta
		var d: Vector3 = xs.origin - (w.xp as Vector3)
		var hmax: float = (float(w.cap) + REL_V_PAD if (tau <= REL_WIN_S or w.sticky) else vmax) * dt + REL_STEP_PAD   # across
		var vmx: float = vmax * dt + REL_STEP_PAD                                                                   # up / down
		var dh := Vector2(d.x, d.z)
		if dh.length() > hmax or absf(d.y) > vmx:
			why += (" · " if why != "" else "") + "a %.2f m step in %.3f s" % [d.length(), dt]
			dh = dh.limit_length(hmax)
			xs.origin = (w.xp as Vector3) + Vector3(dh.x, clampf(d.y, -vmx, vmx), dh.y); s[1] = xs
	w.xp = xs.origin; w.tp = float(s[4]); w.ta = now
	w.vtop = maxf(float(w.vtop), (s[2] as Vector3).length()); w.t = now
	if why != "":
		w.sticky = true
		Net._safe_note(who, "fling", "%s clipped: %s (cap %.1f m/s, %.2f s after the release)" % [s[0], why, float(w.cap), tau])
	return true

## server: a prop I integrate for two or more players doesn't collide with ANY remote hand (REMOTE_HAND) — those are kinematic,
## infinite mass: someone's hand coming in to take hold shoved the shared 156 kg boulder 0.7 m and every grip slipped (mp/coop4).
## It moves by the grips' force-limited pushes and world contacts only. Restored once no hand is in it (or after 3 s).
var _masked := {}                     ## id -> true: REMOTE_HAND taken out of its collision mask
func _hand_mask(p: Node, off: bool) -> void:
	var id: String = p.prop_id
	if off == _masked.has(id): return
	if off: _masked[id] = true; p.collision_mask &= ~Layers.REMOTE_HAND; return
	_masked.erase(id)
	for i in 15:
		if _masked.has(id) or not is_instance_valid(p): return
		var inside := false
		for ra in Net._remotes.values():
			if is_instance_valid(ra) and ra.get("hand_bodies") != null:
				for hb in ra.hand_bodies: if is_instance_valid(hb) and _hand_near(p, hb.global_position, 0.07): inside = true
		if not inside: break
		await get_tree().create_timer(0.2).timeout
	if is_instance_valid(p) and not _masked.has(id) and not _hand_proof(p) and not body_proof(p): p.collision_mask |= Layers.REMOTE_HAND

func _unclamp_later(p: Node, peer: int) -> void:
	for i in 16:
		await get_tree().create_timer(0.2).timeout
		if not is_instance_valid(p) or _peers_holding(p.prop_id).has(peer): return      # holding it again: stays clamped
		var ra = Net._remotes.get(peer)
		if ra == null or not is_instance_valid(ra): return
		var clear := true
		for hb in ra.hand_bodies: if is_instance_valid(hb) and _hand_near(p, hb.global_position, 0.07): clear = false
		if clear or i == 15:
			for hb in _holder_solids(ra): p.remove_collision_exception_with(hb)
			return

## server: hand `hand` of `peer` (−1 = all of theirs) is off `p`
func _remove_grips(p: Node, peer: int, hand: int) -> void:
	var hs: Dictionary = holders.get(p.prop_id, {})
	var gone := false
	for k in hs.keys():
		if int(hs[k].peer) == peer and (hand < 0 or int(hs[k].hand) == hand):
			hs.erase(k); gone = true
	if not gone: return
	if not _peers_holding(p.prop_id).has(peer) or hs.is_empty(): _grip_body(p, peer, false)
	if hs.is_empty(): holders.erase(p.prop_id)
	_hold_changed(p)

## server: every hand comes off (admin take-back, a broken state); each holder hears grip_lost
func _clear_grips(p: Node, why: String) -> void:
	var hs: Dictionary = holders.get(p.prop_id, {})
	for pr in _peers_holding(p.prop_id): _grip_body(p, pr, false)
	for k in hs:
		if Net.names.has(int(hs[k].peer)): grip_lost.rpc_id(int(hs[k].peer), p.prop_id, int(hs[k].hand), why)
	holders.erase(p.prop_id)
	_hold_changed(p)

## (coopfix-1104) WHY the 1300 kg car jumped at 5–9 m/s on every client (mp/crowd CR6, mp/cooppop): the first player to grip it
## became its integrator, and on THAT client the car was a live body among other players' hands and bodies — kinematic remote
## colliders, infinite mass — so the hands resting on it shoved it ~10–50 cm (mp/cooppop P2: 51 cm with three other bots' hands
## on it, 12 cm with only its own; the holder's own hold barely moves it) and pressed it into the ground; when a second player
## gripped, the server ADOPTED that pose and Jolt threw it out of the ground. Two rules:
##  · a prop its holder can't lift ALONE (both hands, Σ capacity × LIFT_GATE < mass — the server's lift gate) is the SERVER's
##    from the first grip: never simulated on a client, no remote hand shoves it (_hand_mask), the hold is force-limited input
##    like a shared one. A prop the holder CAN lift stays exactly today's client hold (feel, latency).
##  · an adopted client pose that penetrates the static world is pushed back out first (_unsink), its velocity into it dropped.
static func solo_too_heavy(kg: float, cap2_kg: float) -> bool:
	return cap2_kg > 0.0 and cap2_kg * LIFT_GATE < kg

## client: `b` is more than I could lift alone — I never CLAIM it (a hand coming near it, my held prop touching it): before any
## grip, a bot's hands moving onto the car hand-claimed it, and its client then simulated the car among everyone's kinematic hands
## (mp/cooppop P1: +16 cm, 4°, before it even gripped). It stays the server's; a hand of mine meets its frozen copy as a wall.
func _too_heavy_for_me(b) -> bool:
	var pl = Net.world.player if Net.world else null
	return pl != null and b is RigidBody3D and solo_too_heavy(b.mass, Strength.capacity(pl, 2))

## server: a prop no ONE player could lift even at the strength clamp's most (HAND_PROOF_KG) ignores remote hands (REMOTE_HAND —
## kinematic, infinite mass) whoever holds it: a bot's hands resting on the server's car lifted it 16 cm and a bot hovering over its
## roof pressed it 19 cm into the ground (mp/cooppop P0/P1), and the grip then masking them let it spring back at 2 m/s. A person
## can't shove a 1300 kg car with a hand; it still meets players' bodies (WORLD), the world, props, and the grips' forces.
## (carry-1105) it WAS that formula (38 × 2 × 1.3 × 1.25 ≈ 124 kg). With one person lifting ~78 kg now the formula says ~195 kg —
## past the 156 kg boulder, which would let remote hands shove the boulder again (the mp/cooppop / coop4 pops). Kept at 124 kg:
## a hand can't shove ~1.5 people's worth of stone; above it only lifts, drags and bodies move it.
const HAND_PROOF_KG := 124.0
var _hp_t := 0.0
func _hand_proof(p) -> bool:
	return coop and Net.is_server and p is RigidBody3D and p.mass > HAND_PROOF_KG and p.get("jointed") != true
func _hand_proof_sweep(delta: float) -> void:
	_hp_t -= delta
	if _hp_t > 0.0: return
	_hp_t = 1.0
	for id in _props:
		var p = _props[id]
		if is_instance_valid(p) and _hand_proof(p) and p.collision_mask & Layers.REMOTE_HAND: p.collision_mask &= ~Layers.REMOTE_HAND

## (vehicles-1105, Zeke 11-04 in the headset: "walking into the car shoves it LIKE PAPER — my hands can't move it")
## BODY-PROOF: the bodies that touch props come in two kinds. My locomotion capsule (PLAYER_BODY) props don't scan: it pushes
## through Strength.push_props (mass-aware, capped at what your legs can push). But two are KINEMATIC = infinite mass to a
## rigid body: my own torso/leg segments (SELF_BODY, VR) and every OTHER player's standing capsule (remote_avatar._body, WORLD
## — the server's proxy for you, and every client's copy of you). That capsule stands under your HEAD (remote_avatar.gd:
## cap_to = the head's x/z), so a VR player leaning over the car to look in through the window put it 30–40 cm INTO the
## car on the server, which then moved the 1300 kg car out of the way at whatever speed the head moved. Hands were already
## force-capped (HAND_PROOF_KG, REMOTE_HAND masked), so hands couldn't move it — the body could.
## A prop heavier than BODY_PROOF_KG (no one person could lift it — the city car, the kart, the boulder) now ignores both, and
## whoever integrates it pushes it with each remote capsule the way push_props pushes with mine: the impulse that brings the
## contact up to the capsule's speed, capped at that person's legs (Strength: an avatar's two-hand force), plus their WEIGHT
## if they stand on it. A person leaning on a car moves it by what a person can push (it stays put: ~460 N — StrengthProfile.push_kg — against ~7.6 kN
## of friction); a light prop still flies off a shoulder as before (unchanged: under the threshold).
const BODY_PROOF_KG := HAND_PROOF_KG
## what a heavy prop stops scanning: my own kinematic torso/legs (SELF_BODY) and everyone else's kinematic hands + fitted body
## segments (REMOTE_HAND). Hand-proof (above) did the latter only for co-op holds on the server (IRIS_COOP_GRAB) — with co-op
## off (the default) a desktop player leaning over the city car put both his remote hands 0.2 m into it on the server, which
## integrated it (nobody had claimed it): it slid 0.54 m and turned 2° (mp/vehshove S1). Your OWN hands still touch it
## (MY_HANDS, force-capped), so does your locomotion capsule (push_props, capped) and their capsules (below, capped).
const BODY_PROOF_MASK := Layers.SELF_BODY | Layers.REMOTE_HAND
const BODY_PUSH_K := 6000.0           ## N/m — a capsule pressed d m into a heavy prop leans on it with k·d (capped below)
func body_proof(p) -> bool:
	return p is RigidBody3D and p.mass > BODY_PROOF_KG and p.get("jointed") != true
var _bp_t := 0.0
var _bp_ex := {}                      ## "prop id|capsule instance id" -> true: the exception is in place
var _bp_prev := {}                    ## capsule instance id -> [position, physics frame]
var body_pushes := 0                  ## (tests) capped body pushes applied
var body_push_n := 0.0                ## (tests) the largest single body push this session (N)
func _body_proof_step(delta: float) -> void:
	var caps := []
	for ra in Net._remotes.values():
		if not is_instance_valid(ra) or ra.get("iris") != null: continue
		var b = ra.get("_body")
		if b is AnimatableBody3D and is_instance_valid(b) and b.is_inside_tree(): caps.append([ra, b])
	if caps.is_empty(): return
	_bp_t -= delta
	if _bp_t <= 0.0:
		_bp_t = 1.0
		for id in _props:
			var p = _props[id]
			if not is_instance_valid(p) or not body_proof(p): continue
			if p.collision_mask & BODY_PROOF_MASK: p.collision_mask &= ~BODY_PROOF_MASK
			for cb in caps:
				var k := "%s|%d" % [id, (cb[1] as Object).get_instance_id()]
				if not _bp_ex.has(k): (p as RigidBody3D).add_collision_exception_with(cb[1]); _bp_ex[k] = true
		if _bp_ex.size() > 4096: _bp_ex.clear()
	var space := get_viewport().get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null: return
	var fr := Engine.get_physics_frames()
	for cb in caps:
		var body: AnimatableBody3D = cb[1]
		if body.collision_layer == 0: continue                          # a ghost (spawn protection / a hop)
		var cid := body.get_instance_id(); var at := body.global_position
		var prev: Array = _bp_prev.get(cid, [at, fr - 1])
		var v: Vector3 = (at - (prev[0] as Vector3)) / maxf(float(fr - int(prev[1])) * delta, delta)
		_bp_prev[cid] = [at, fr]
		var shape: Shape3D = null
		for c in body.get_children(): if c is CollisionShape3D: shape = (c as CollisionShape3D).shape
		if shape == null: continue
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = shape; q.transform = body.global_transform
		q.collision_mask = Layers.PROPS; q.margin = 0.01
		for hit in space.intersect_shape(q, 8):
			var p = hit.collider
			if not (p is RigidBody3D) or not body_proof(p) or p.freeze or not ("prop_id" in p): continue
			q.exclude = [] ; var rest := space.get_rest_info(_only(q, p))
			if rest.is_empty(): continue
			var n: Vector3 = rest.normal                                   # the prop's surface, pointing out at the capsule
			var pt: Vector3 = rest.point
			var kg := Strength.avatar_kg(cb[0])
			if n.dot(Vector3.UP) > 0.7:                                    # standing on it: their weight, nothing else
				PhysSafe.force_at(p, Vector3(0, -kg * Strength.G, 0), pt - p.global_position, "props.gd:_body_proof_step"); body_pushes += 1; continue
			var sp := Strength.profile(cb[0])                              # (carry-1105) that avatar's profile: its legs' push (push_kg)
			var fmax := sp.push_kg * pow(kg / sp.body_kg, 2.0 / 3.0) * Strength.G
			var depth := _depth_into(space, q, p)
			var st := PhysicsServer3D.body_get_direct_state(p.get_rid())
			var r: Vector3 = pt - (p.global_position + st.center_of_mass)
			var v_c: Vector3 = p.linear_velocity + p.angular_velocity.cross(r)
			var dv := maxf(0.0, (v - v_c).dot(-n))
			var j: Vector3 = r.cross(n); var inv_eff: float = (st.inverse_inertia_tensor * j).dot(j) + 1.0 / maxf(p.mass, 0.01)
			var f := minf(dv / inv_eff / delta + BODY_PUSH_K * depth, fmax)
			if f <= 0.0: continue
			var w := -n * f; var dn := w.dot(Vector3.UP)
			if dn < 0.0: w -= dn * Vector3.UP
			PhysSafe.force_at(p, w, pt - p.global_position, "props.gd:_body_proof_step")
			body_pushes += 1; body_push_n = maxf(body_push_n, w.length())

## (coop7a-1117, IRIS_COOP_TRACE diagnostics) every body overlapping p's shapes (+1 cm), all layers, with its layer + speed — a read-only query
var _ov_prev := {}
func _coop_overlaps(p: RigidBody3D) -> String:
	var out := ""
	var space := p.get_world_3d().direct_space_state
	for c in p.get_children():
		if not (c is CollisionShape3D) or (c as CollisionShape3D).shape == null: continue
		var q := PhysicsShapeQueryParameters3D.new(); q.shape = (c as CollisionShape3D).shape; q.transform = (c as Node3D).global_transform
		q.collision_mask = Layers.NOT_HAND_SKIN; q.margin = 0.01; q.exclude = [p.get_rid()]   # (proxy8e) not my own hand skin
		for hit in space.intersect_shape(q, 8):
			var o = hit.collider
			if not (o is CollisionObject3D): continue
			var oid := (o as Object).get_instance_id(); var at: Vector3 = (o as Node3D).global_position
			var pv = _ov_prev.get(oid); _ov_prev[oid] = at
			var vy: float = (at.y - (pv as Vector3).y) * Engine.physics_ticks_per_second if pv is Vector3 else 0.0
			var nm: String = str((o as Node).get_parent().name) + "/" + str((o as Node).name)
			out += " %s L%d y%.3f vy%.2f m%d" % [nm, (o as CollisionObject3D).collision_layer, at.y, vy, int(p.collision_mask & (o as CollisionObject3D).collision_layer != 0)]
	return out

func _only(q: PhysicsShapeQueryParameters3D, p: Node) -> PhysicsShapeQueryParameters3D:
	var o := PhysicsShapeQueryParameters3D.new(); o.shape = q.shape; o.transform = q.transform; o.margin = q.margin
	o.collision_mask = Layers.PROPS
	var ex: Array[RID] = []
	for id in _props:
		var x = _props[id]
		if is_instance_valid(x) and x != p and x is CollisionObject3D and (x as Node3D).global_position.distance_to(q.transform.origin) < 12.0: ex.append((x as CollisionObject3D).get_rid())
	o.exclude = ex
	return o

## how far the capsule is pressed into p along the contact normal (0 if only touching)
func _depth_into(space: PhysicsDirectSpaceState3D, q: PhysicsShapeQueryParameters3D, p: Node) -> float:
	var pts := space.collide_shape(_only(q, p), 8)
	var d := 0.0
	for i in range(0, pts.size() - 1, 2): d = maxf(d, (pts[i] as Vector3).distance_to(pts[i + 1]))
	return d

## STEP 6 R4 (Zeke 11-04) — WEB GLUE on a HELD prop: it GLUES NORMALLY and everyone KEEPS holding. The glue is a joint on the
## SERVER, so the server integrates a glued held prop (even with one holder) with every grip as its force-limited input; a tug
## against the glue is just physics — the grips' forces against the blobs' own break strength (web_glue _pair_check). (Before:
## the glue took it back and every hand got grip_lost.) Back to the holder's client once no blob holds it (1 Hz sweep).
var _glue_held := {}                  ## server: id -> true: glued while held — the server integrates it
var _gl_t := 0.0
func glue_take(p: Node) -> void:
	if coop and Net.is_server and not holders.get(p.prop_id, {}).is_empty():
		if not _glue_held.has(p.prop_id): print("[props] coop %s: glued while held — the server integrates it, every hand stays on" % p.prop_id)
		_glue_held[p.prop_id] = true
		if p.owner_peer != 1: _hold_changed(p)
		return
	take_back(p)
func _glue_sweep(delta: float) -> void:
	_gl_t -= delta
	if _gl_t > 0.0 or _glue_held.is_empty(): return
	_gl_t = 1.0
	var gl = Net.powers.glue if Net.powers else null
	for id in _glue_held.keys():
		var p = _props.get(id)
		var stuck := false
		if gl and p != null and is_instance_valid(p):
			for bid in gl.blobs:
				var bl = gl.blobs[bid]
				if not bl.residue and (bl.a == p or bl.b == p): stuck = true; break
		if stuck and holders.has(id): continue
		_glue_held.erase(id)
		if p != null and is_instance_valid(p) and holders.has(id): _hold_changed(p)      # unglued: one holder takes it back

## server: `peers` hold (or are about to hold) `p` — is it the server's to integrate even with ONE of them? `ks` = peer → strength k
## (else the k on their grips)
func _server_heavy(p: Node, peers: Array, ks := {}) -> bool:
	if not COOP_SERVER or p.get("jointed") == true or peers.size() != 1: return false
	var who: int = peers[0]; var k := float(ks.get(who, 1.0))
	if not ks.has(who):
		var hs: Dictionary = holders.get(p.prop_id, {})
		for g in hs: if int(hs[g].peer) == who: k = float(hs[g].get("k", 1.0))
	return solo_too_heavy(p.mass, _grip_strength(who, 2, k) * 2.0 / (Strength.G * 1.3))

## server: `s` = [xf, lv, av] a client sent for `p`, moved out of the static world (WORLD minus the players' capsules) it
## penetrates by > UNSINK_SLOP, and with its velocity INTO the world removed — at most UNSINK_MAX (deeper: my own pose instead)
const UNSINK_SLOP := 0.005
const UNSINK_MAX := 0.5
var unsunk := 0                       ## (tests) adopted poses pushed back out of the world
func _unsink(p: Node, s: Array) -> Array:
	var xf: Transform3D = s[0]; var lv: Vector3 = s[1]
	var push := _world_push(p, xf)
	if push.length() <= UNSINK_SLOP: return s
	unsunk += 1
	if push.length() > UNSINK_MAX:
		print("[props] coop %s: the holder's pose is %.2f m inside the world — keeping mine" % [p.prop_id, push.length()])
		return [p.global_transform, Vector3.ZERO, Vector3.ZERO]
	var n := push.normalized()
	if lv.dot(n) < 0.0: lv -= n * lv.dot(n)
	print("[props] coop %s: the holder's pose was %.3f m inside the world — pushed out before adopting it" % [p.prop_id, push.length()])
	xf.origin += push
	return [xf, lv, s[2]]

## server: how far `p`, placed at `xf`, must move to leave the static world (a few depenetration passes over its own shapes)
func _world_push(p: Node, xf: Transform3D) -> Vector3:
	var rid: RID = p.get_rid()
	var space: PhysicsDirectSpaceState3D = (p as Node3D).get_world_3d().direct_space_state
	var ex: Array[RID] = [rid]
	for ra in Net._remotes.values():                              # players' capsules sit on WORLD too: they're not the world
		if not is_instance_valid(ra): continue
		for b in _holder_solids(ra): ex.append((b as CollisionObject3D).get_rid())
	var total := Vector3.ZERO
	for it in 4:
		var deep := Vector3.ZERO
		for i in PhysicsServer3D.body_get_shape_count(rid):
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape_rid = PhysicsServer3D.body_get_shape(rid, i)
			q.transform = Transform3D(xf.basis, xf.origin + total) * PhysicsServer3D.body_get_shape_transform(rid, i)
			q.collision_mask = Layers.WORLD; q.exclude = ex; q.margin = 0.0
			var pts: Array[Vector3] = space.collide_shape(q, 16)
			for j in range(0, pts.size() - 1, 2):
				var d: Vector3 = (pts[j + 1] as Vector3) - (pts[j] as Vector3)   # (Jolt: on mine → on theirs, deepest-in-each = my way out)
				if d.length() > deep.length(): deep = d
		if deep.length() <= UNSINK_SLOP * 0.5: break
		total += deep
	return total

func _peers_holding(id: String) -> Array:
	var out := []
	var hs: Dictionary = holders.get(id, {})
	for k in hs: if not out.has(int(hs[k].peer)): out.append(int(hs[k].peer))
	out.sort()
	return out

## server: who integrates `p` now — and tell everyone (with the state the new integrator should start from)
func _hold_changed(p: Node) -> void:
	var id: String = p.prop_id
	var peers := _peers_holding(id)
	var integ: int = p.owner_peer
	if peers.size() == 1: integ = 1 if (_server_heavy(p, peers) or _glue_held.has(id)) else peers[0]
	elif peers.size() >= 2 and COOP_SERVER and p.get("jointed") != true: integ = 1
	elif peers.size() >= 2 and not peers.has(integ): integ = peers[0]        # (step 1: the first holder keeps it — if still on)
	if integ != p.owner_peer: _handover(p, integ)
	elif integ == 1 and not peers.is_empty() and not _coop_good.has(id):
		# (coopfix-1104) a solo-heavy first grip on what I already own at rest: no handover, but it's a hold I integrate now
		p.sleeping = false; p.can_sleep = false
		_coop_good[id] = [p.global_transform, p.linear_velocity, p.angular_velocity]
	if peers.is_empty() and p.owner_peer == 1: p.can_sleep = true; _coop_good.erase(id)
	if peers.is_empty() and p.owner_peer != 1 and Net.is_server: _arm_release(p)     # (netsafe-1106 M6) let go: it's a throw now
	elif not peers.is_empty(): _rel.erase(id)
	_hand_mask(p, not peers.is_empty() and p.owner_peer == 1)
	_hold_seq[id] = int(_hold_seq.get(id, 0)) + 1
	for other in Net.names.keys(): _send_holders(p, other)

func _send_holders(p: Node, to: int) -> void:
	var id: String = p.prop_id
	var rows := []
	var hs: Dictionary = holders.get(id, {})
	var caps := _caps(id)
	for k in hs: rows.append([int(hs[k].peer), int(hs[k].hand), hs[k].gl, snappedf(float(caps[k]), 0.1)])   # (step 4: + kg it can lift)
	var s := _state_of(p)
	holders_down.rpc_id(to, id, int(_hold_seq.get(id, 0)), rows, p.owner_peer, s[0], s[1], s[2])

## server: the newest state it knows of `p` — its own if it integrates, else the integrator's newest stream sample
func _state_of(p: Node) -> Array:
	if p.owner_peer == 1 or p._pb.is_empty(): return [p.global_transform, p.linear_velocity if not p.freeze else p._net_lv, p.angular_velocity if not p.freeze else p._net_av]
	return [p._pb.back()[1], p._net_lv, p._net_av]

## server: hand the integration of `p` to `to` (1 = me). From a client: ADOPT its newest streamed state (not the 150 ms-old
## playback) and keep its velocity; to a client: it starts from mine (holders_down carries it)
func _handover(p: Node, to: int) -> void:
	if to == 1:
		var s := _state_of(p)
		if p.owner_peer != 1: s = _unsink(p, s)                      # (coopfix-1104) never adopt a pose inside the world
		p.net_reset(s[0])
		p._net_lv = s[1]; p._net_av = s[2]
		_apply_owner(p, 1)                                           # unfreezes with _net_lv/_net_av (the claim path's rule)
		p.linear_velocity = PhysSafe.vel(s[1], "props.gd:_handover"); p.angular_velocity = PhysSafe.vel(s[2], "props.gd:_handover")
		p.sleeping = false; p.can_sleep = false
		_coop_good[p.prop_id] = [p.global_transform, s[1], s[2]]
		# (step 3) every grip from where that hand IS on this state now (fresh poses): the one holder's own hold lagged / sagged /
		# held it its own way (a bot carries by the centre), and a grip from the moment it took hold made the box jump onto it
		var now := Time.get_ticks_msec() / 1000.0
		var hs: Dictionary = holders.get(p.prop_id, {})
		for k in hs:
			var hx = _hand_now(int(hs[k].peer), int(hs[k].hand), now)
			if hx == null or float(hx[3]) >= COOP_POSE_GAP_S: continue
			var sv: Transform3D = (s[0] as Transform3D).affine_inverse() * _server_hand_xf(int(hs[k].peer), int(hs[k].hand))
			if sv.origin.length() <= _reach_of(p) + 0.3: hs[k].gl = sv
	else:
		var s := _state_of(p)
		_apply_owner(p, to)
		p.global_transform = s[0]; p.net_reset(s[0]); p._net_lv = s[1]; p._net_av = s[2]
		p.can_sleep = true
		owner_changed.rpc(p.prop_id, to)                             # (non-holders: the same news the old path sends)

## client: the server's holder set for `id`
@rpc("authority", "reliable", "call_remote", 2)
func holders_down(id: String, seq: int, rows: Array, integ: int, xf: Transform3D, lv: Vector3, av: Vector3) -> void:
	if _rx_delay != 0.0 and not _rx_now:                      # (tests) the same slow downlink as owner_changed, in order
		if _rx_delay < 0.0: _rx_delay = maxf(float(OS.get_environment("IRIS_TEST_OWNER_RX_DELAY")), 0.0)
		if _rx_delay > 0.0: _rx_q.append([Time.get_ticks_msec() / 1000.0 + _rx_delay, id, integ, id, seq, rows, integ, xf, lv, av]); return
	elif not _rx_q.is_empty() and not _rx_now: _rx_q.append([0.0, id, integ, id, seq, rows, integ, xf, lv, av]); return
	if not _props.has(id) or not coop: return
	if seq <= int(_hseq_rx.get(id, -1)):
		hold_stale += 1; return                               # older news than what I already applied
	_hseq_rx[id] = seq
	_hd_prev[id] = _hd_last.get(id, null); _hd_last[id] = [id, seq, rows, integ, xf, lv, av]
	var p = _props[id]; var me_ := my_id()
	if rows.is_empty(): holders.erase(id)
	else: holders[id] = rows
	var mine := false
	for r in rows: if int(r[0]) == me_: mine = true
	var holding: bool = p.is_picked_up() or p.get("desktop_held") == true
	if mine: _pending_req.erase(id); _lift_note(p, rows)
	elif holding and not _pending_req.has(id):
		_force_drop(p)                                        # the server doesn't have my hand on it any more
		holding = false
	if not holding: _ffz.erase(id)
	if integ == me_:
		if p.owner_peer != me_:                               # MINE now (a hand-off): start from the server's state + velocity
			p._net_lv = lv; p._net_av = av
			_apply_owner(p, me_)                              # (not held: thaws it with that velocity; held: leaves it to me)
			p.net_reset(xf)
			if _ffz.has(id) or not p.freeze:
				p.freeze = false; p.linear_velocity = PhysSafe.vel(lv, "props.gd:holders_down"); p.angular_velocity = PhysSafe.vel(av, "props.gd:holders_down")
			if not holding: _still[id] = 0.0
		elif _ffz.has(id):
			p.freeze = false; p.linear_velocity = PhysSafe.vel(lv, "props.gd:holders_down"); p.angular_velocity = PhysSafe.vel(av, "props.gd:holders_down")
		_ffz.erase(id)
	else:
		if p.owner_peer != integ:
			_apply_owner(p, integ)
			_still.erase(id)
		if holding and not p.get_meta("broken", false):
			p.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; p.freeze = true    # held here, integrated there: my copy follows
			_ffz[id] = true

## client (step 4, design §3.4): with other players on it, "too heavy" is the SERVER's sum — "3 of 8 hands' worth — keep
## pulling" (hands on it of the hands it needs, at the hands' average capacity), then "enough hands" once Σ capacity × LIFT_GATE
## ≥ its mass (the same gate the server lifts by; rows carry each hand's kg)
var _note_last := {}                  ## id -> the last lift notice shown for it
var lift_notes := 0                   ## (tests) lift notices shown
func _lift_note(p: Node, rows: Array) -> void:
	var id: String = p.prop_id
	var seen := {}; var cap := 0.0
	for r in rows:
		seen[int(r[0])] = true
		if r.size() > 3: cap += float(r[3])
	var txt := ""
	if seen.size() >= 2 and cap > 0.0:
		if cap * LIFT_GATE < p.mass: txt = "%d of %d hands' worth — keep pulling" % [rows.size(), ceili(p.mass / (cap * LIFT_GATE / rows.size()))]
		elif str(_note_last.get(id, "")).ends_with("keep pulling"): txt = "enough hands on it — lift together"
	if txt == "" or txt == str(_note_last.get(id, "")):
		if seen.size() < 2: _note_last.erase(id)
		return
	_note_last[id] = txt; lift_notes += 1
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method("coop_notice"): pl.coop_notice(p, txt)
	elif pl and pl.has_method("show_notice"): pl.show_notice("%.0f kg — %s" % [p.mass, txt])

## client (carry-1105) ENDURANCE in a shared hold: my copy follows the server's stream (prop.gd's hold tick doesn't run on it),
## so my share is worked out here from the holders rows (each hand's kg): LIFTED (Σ capacity × LIFT_GATE ≥ its mass) ⇒ my hands
## carry its mass × my capacity / Σ; short of the gate the floor holds it up ⇒ nothing. Spent ⇒ my hands come off it.
var coop_tired := 0                   ## (tests) shared holds I let go of because my arms gave out
func _coop_endure(delta: float) -> void:
	var pl = Net.world.player if Net.world else null
	if pl == null: return
	var me_ := my_id()
	for id in holders.keys():
		var p = _props.get(id)
		if p == null or not is_instance_valid(p) or not coop_follower(p) or not i_hold(id): continue
		var sh: Vector2 = _share(id, me_)
		var kg: float = p.mass * sh.x if sh.y * LIFT_GATE >= p.mass else 0.0
		if Strength.exert(pl, kg, delta) > 0.0: continue
		coop_tired += 1
		release_up.rpc_id(1, id, -1, Vector3.ZERO, Vector3.ZERO)
		if p.get("desktop_held") and pl.has_method("release_prop"): pl.release_prop(p)
		elif p.is_picked_up(): p.drop()
		if pl.has_method("show_notice"): pl.show_notice("your arms gave out — let go of the %.0f kg. Rest a moment." % p.mass)

## client: my part of a shared hold from its holders rows — Vector2(my capacity / Σ, Σ capacity kg); (1, 0) if no rows
func _share(id: String, me_: int) -> Vector2:
	var cap := 0.0; var mine := 0.0
	for r in holders.get(id, []):
		if r is Array and r.size() > 3:
			cap += float(r[3])
			if int(r[0]) == me_: mine += float(r[3])
	return Vector2(mine / cap, cap) if cap > 0.0 else Vector2(1.0, 0.0)

## client (carry-1105): the kg of `p` that slows MY walking — all of it alone; in a shared hold, my share (my capacity / Σ)
func carry_share_kg(p) -> float:
	if p == null or not is_instance_valid(p): return 0.0
	if Net.is_server or not (coop and _online() and others_on(p.prop_id)): return p.mass
	return p.mass * _share(p.prop_id, my_id()).x

## (tests, mp/holdset H4) hand THIS peer the holders_down it applied before the latest one again: it must be ignored
func coop_replay_stale(id: String) -> bool:
	var a = _hd_prev.get(id)
	if a == null: return false
	_rx_now = true; holders_down.callv(a); _rx_now = false
	return true

## client: the server took my hand off it (glue, a broken state, step 3: out-pulled)
@rpc("authority", "reliable", "call_remote", 2)
func grip_lost(id: String, hand: int, why: String) -> void:
	if not _props.has(id): return
	var p = _props[id]
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method("coop_grip_lost"): pl.coop_grip_lost(p, hand, why)
	elif p.is_picked_up() and _drop_hand(p, hand): pass                    # (step 3) VR: only THAT hand opens
	elif p.is_picked_up() or p.get("desktop_held"): _force_drop(p)
	if pl and pl.has_method("show_notice"): pl.show_notice("it was pulled out of your hand" if why == "" else why)

## client (VR): open hand `hand` on `p` only (XR Tools: that pickup's drop_object lets go of its own grab) — false = not found
func _drop_hand(p: Node, hand: int) -> bool:
	var gd = p.get("_grab_driver")
	if gd == null: return false
	for gr in [gd.primary, gd.secondary]:
		if gr and is_instance_valid(gr.by) and hand_of(gr.by) == hand and gr.by.has_method("drop_object"):
			gr.by.drop_object(); return true
	return false

## server: a peer's newest hand pose (rx clock): [Transform3D, age s] — not remote_avatar's 150 ms playback (§3.5)
func _server_hand_xf(peer: int, hand: int) -> Transform3D:
	var ra = Net._remotes.get(peer)
	if ra == null or not is_instance_valid(ra) or ra._buf.is_empty(): return Transform3D()
	return ra._buf.back()[2 if hand == 0 else 3]

## server, every tick: each prop two or more players hold — every hand's force at its grip (coop_drive.gd), then the guards
## (design §3.2): MAX_V / MAX_W on my own integration too; anything non-finite ⇒ the last good state back + every hand off
func _coop_tick(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	_streamed.clear()
	for id in holders.keys():
		var p = _props.get(id)
		if p == null or not is_instance_valid(p) or p.owner_peer != 1 or p.freeze: continue
		var hs: Dictionary = holders[id]
		var per := {}
		for k in hs: per[int(hs[k].peer)] = int(per.get(int(hs[k].peer), 0)) + 1
		if per.is_empty(): continue                                  # (coopfix-1104: one player on a solo-heavy prop counts too)
		_streamed[id] = per                                          # (step 5) peer → hands: these get the packed 45 Hz stream
		var xf: Transform3D = p.global_transform
		if not (xf.origin.is_finite() and xf.basis.x.is_finite() and xf.basis.y.is_finite() and xf.basis.z.is_finite() \
				and p.linear_velocity.is_finite() and p.angular_velocity.is_finite()):
			coop_nan += 1
			var gd = _coop_good.get(id)
			if gd != null: p.global_transform = gd[0]; p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
			print("[props] coop %s went non-finite — last good state back, every hand off" % id)
			_clear_grips(p, "it slipped out of everyone's hands"); continue
		if p.linear_velocity.length() > MAX_V: p.linear_velocity = PhysSafe.vel(p.linear_velocity.limit_length(MAX_V), "props.gd:_coop_tick")
		if p.angular_velocity.length() > MAX_W: p.angular_velocity = PhysSafe.vel(p.angular_velocity.limit_length(MAX_W), "props.gd:_coop_tick")
		_coop_good[id] = [xf, p.linear_velocity, p.angular_velocity]
		var st := PhysicsServer3D.body_get_direct_state(p.get_rid())
		if st == null: continue
		var grips := []; var keys := []
		var guard := _first_holder(hs) if per.size() >= 2 and is_weapon(p) else 0     # (step 6 R2) a weapon's first holder: 2×
		for k in hs:
			var g: Dictionary = hs[k]
			var hx = _hand_now(int(g.peer), int(g.hand), now)
			g.sn = _grip_strength(int(g.peer), int(per[int(g.peer)]), float(g.get("k", 1.0))) * (DISARM_K if int(g.peer) == guard else 1.0)
			if hx == null: grips.append({"gl": g.gl, "H": xf * (g.gl as Transform3D), "vh": Vector3.ZERO, "wh": Vector3.ZERO, "sn": g.sn, "limp": true})
			else: grips.append({"gl": g.gl, "H": hx[0], "vh": hx[1], "wh": hx[2], "sn": g.sn, "limp": hx[3] > COOP_POSE_GAP_S})
			keys.append(k)
		# (step 4) THE LIFT GATE (design §3.4): it leaves the floor only if the hands on it can lift its mass between them
		# (Σ capacity × LIFT_GATE ≥ m). Short of that the hands get NO weight feed-forward and no pull UP toward where they are
		# (coop_drive "lift" 0): "hold up my share", applied at grips on a boulder's sides, only turned it — it ROLLED until the
		# grips were on top, 0.4 m, and every hand slipped (mp/coop4) — and a hand chasing a target above floated a dropped one
		# back up 18 cm. They still drag it sideways, press it down, and BRAKE it, at full strength (muscles resist lowering a
		# load harder than they lift it): when the 4th of four lets go, the other three lower it at ~1 m/s² (156 kg vs their
		# 141 kg of max_force), not drop it at 3 — a 1.8 m/s impact came back up 6 cm off the floor (Jolt's stone ≈ 0.75 bounce)
		var cap_sum := 0.0
		for gi in grips: if not gi.limp: cap_sum += float(gi.sn) / (Strength.G * 1.3)
		if cap_sum * LIFT_GATE < p.mass:
			for gi in grips: gi.lift = 0.0
		var com: Vector3 = xf.origin + st.center_of_mass
		var r: Array = _CoopDrive.drive(p.mass, xf, com, p.linear_velocity, p.angular_velocity, st.inverse_inertia_tensor, st.total_gravity, grips, delta)
		for i in keys.size():
			PhysSafe.force_at(p, r[0][i], (r[1][i] as Vector3) - xf.origin, "props.gd:_coop_tick")
			PhysSafe.torque(p, r[2][i], "props.gd:_coop_tick")
			hs[keys[i]].strain = r[3][i]
		if _TRACE:                                                   # + the server's own hand→grip gap (the physical lag of the hold)
			var gmax := 0.0
			for i in keys.size(): gmax = maxf(gmax, (grips[i].H as Transform3D).origin.distance_to(r[1][i]))
			var gx := ""                                             # (mp7a-1117) per grip: hand xyz · grip xyz · limp — the spike's post-mortem
			for i in keys.size():
				var ho: Vector3 = (grips[i].H as Transform3D).origin; var go: Vector3 = r[1][i]
				var he: Vector3 = (grips[i].H as Transform3D).basis.orthonormalized().get_euler() * 57.2958
				gx += " | %d %.3f %.3f %.3f %.3f %.3f %.3f %d %.0f %.0f %.0f %.1f" % [int(hs[keys[i]].peer) % 1000, ho.x, ho.y, ho.z, go.x, go.y, go.z, int(grips[i].limp), he.x, he.y, he.z, (grips[i].wh as Vector3).length()]
			var fsum := Vector3.ZERO                                 # (coop7a-1117) the hold's own net force + WHO overlaps the box this tick
			for i in keys.size(): fsum += r[0][i]
			gx += " || F %.0f %.0f %.0f v %.2f %.2f %.2f |%s" % [fsum.x, fsum.y, fsum.z, p.linear_velocity.x, p.linear_velocity.y, p.linear_velocity.z, _coop_overlaps(p)]
			print("[cooptr] %.4f %s %.4f %.4f %.4f %.4f%s" % [Time.get_unix_time_from_system(), id, xf.origin.x, xf.origin.y, xf.origin.z, gmax, gx])
		_coop_breaks(p, hs, keys, grips, r[0], r[1], -(p.mass / float(grips.size())) * st.total_gravity, delta)
		if _DBG and (p.angular_velocity.length() > 6.0 or Engine.get_physics_frames() % 23 == 0):   # (IRIS_COOP_DEBUG=1)
			if not Impacts.reporting(p): Impacts.set_reporting(p, true); p.max_contacts_reported = 6   # (bootspam-1104: never contact_monitor)
			var cs := []
			for i2 in st.get_contact_count(): cs.append(str(st.get_contact_collider_object(i2).get_path()) if st.get_contact_collider_object(i2) is Node else "?")
			print("[coopdbg] %s m %.1f sleep %s/%s fz %s mode %d ci %s lock %s L%d M%d tree %s gs %.1f cap_sum %.1f sn %s w %s v %s F %s tau %s H %s gp %s contacts %s" % [id, p.mass, p.sleeping, PhysicsServer3D.body_get_state(p.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING), p.freeze, PhysicsServer3D.body_get_mode(p.get_rid()), p.custom_integrator, [p.axis_lock_linear_y, p.lock_rotation], p.collision_layer, p.collision_mask, p.is_inside_tree(), p.gravity_scale, cap_sum, grips.map(func(x): return snappedf(float(x.sn), 1.0)), p.angular_velocity.snapped(Vector3.ONE * 0.1), p.linear_velocity.snapped(Vector3.ONE * 0.01),
				r[0].map(func(x): return (x as Vector3).snapped(Vector3.ONE)), r[2].map(func(x): return (x as Vector3).snapped(Vector3.ONE * 0.1)),
				grips.map(func(x): return (x.H as Transform3D).origin.snapped(Vector3.ONE * 0.001)), r[1].map(func(x): return (x as Vector3).snapped(Vector3.ONE * 0.001)), cs])

## (step 4) Σ capacity × this ≥ mass ⇒ it lifts. The design asked for 1.0 ("capacity, not max_force"), written for a 139 kg
## boulder: the real pp_boulder is 156 kg (stone = granite, 2700 kg/m³) and four Strength-1 players have 4 × 36–38 = 146–152 kg
## of capacity — 1.0 would make it a FIVE-person lift. 1.3 = the solo hold's own headroom: 4 lift it (Σ ≈ 189 kg), 3 don't (≈ 142)
const LIFT_GATE := 1.3
var _DBG := OS.get_environment("IRIS_COOP_DEBUG") == "1"
var _TRACE := OS.get_environment("IRIS_COOP_TRACE") == "1"   ## (coop5 tests) the server's own pose of a shared hold, every tick

## (coop5-1104, tests: the crowd gate "server tick p99 < 1 frame") IRIS_TICKSTATS=1 on the server: every 5 s, the physics cost of
## each rendered frame that ran physics (Performance TIME_PHYSICS_PROCESS: the slowest physics step of that frame, engine step +
## every script) as p50 / p99 / max ms, + how many frames ran 2+ steps (fell behind) — "[ticks] …" in the log
var _TICKSTATS := OS.get_environment("IRIS_TICKSTATS") == "1"
var _tk := []
var _tk_t := 0.0
var _tk_pf := 0
var _tk_multi := 0
func _process(delta: float) -> void:
	if not _TICKSTATS or not Net.is_server: return
	var pf := Engine.get_physics_frames()
	if pf != _tk_pf:
		if pf - _tk_pf >= 2 and _tk_pf > 0: _tk_multi += 1
		_tk_pf = pf
		_tk.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	_tk_t += delta
	if _tk_t < 5.0 or _tk.is_empty(): return
	_tk.sort()
	var n := _tk.size()
	print("[ticks] n %d p50 %.2f p99 %.2f max %.2f ms behind %d players %d" % [n, _tk[n / 2], _tk[mini(int(n * 0.99), n - 1)], _tk[n - 1], _tk_multi, Net.names.size()])
	_tk.clear(); _tk_t = 0.0; _tk_multi = 0

## ─── STEP 5 (coop5-1104, design §3.5): WHAT A SHARED HOLD LOOKS LIKE ON THE CLIENTS ───
## Measured before (mp/coop5, LAN): a holder drew the box 150 ms behind the stream + its own pose's trip ⇒ ~0.2 s late; carried
## at 0.4 m/s that put the box 15–18 cm off the hand holding it, and the OTHER holder's hand (drawn from their pose stream, a
## different delay) 15–18 cm off the box. Four parts:
##  · the server streams a shared hold it integrates at COOP_SEND_HZ to its HOLDERS only, PACKED (56 B, not the 124 B row: a
##    row at 45 Hz is ~7.9 KB/s on the wire, over the 5 KB/s budget), + that holder's strain byte (haptics); non-holders keep
##    the ordinary 20 Hz row (sent per recipient while such a hold exists, so a holder doesn't get it twice)
##  · a holder plays it back COOP_HOLD_DELAY behind its newest state (prop.gd), not NET_DELAY, and rides the sent velocity up to
##    COOP_HOLD_EXTRAP past it when a packet is late
##  · PREDICTION ε: my own hands' motion over the loop's latency × my share of the hands on it, ≤ COOP_EPS_MAX, eased at
##    COOP_EPS_HZ — drawn only, never sent; the server's state always wins (ε decays as the stream catches up). Each holder
##    predicts only its OWN hands ⇒ no two predictions fight
##  · a remote holder's hand is DRAWN on its grip on the box as I draw it (remote_avatar.gd), when it's within COOP_HAND_SNAP_M
##    of it — out-pulled further than that, I see where the hand really is
const COOP_SEND_HZ := 45.0
var COOP_HOLD_DELAY := _envf("IRIS_COOP_HOLD_DELAY", 0.05)   ## s: 2¼ send intervals — one lost packet in a row is covered without a stall
var COOP_HOLD_EXTRAP := _envf("IRIS_COOP_HOLD_EXTRAP", 0.05)
var COOP_EPS_MAX := _envf("IRIS_COOP_EPS_MAX", 0.05)        ## (the IRIS_COOP_* overrides are for the step-5 A/B tests only)
const COOP_EPS_HZ := 10.0
const COOP_HAND_SNAP_M := 0.25
const _PACK_N := 41                   ## bytes after the id: pos 3×f32, quat 4×f16, lv 3×f16, av 3×f16, t f64, strain u8
static func _envf(k: String, d: float) -> float:
	var v := OS.get_environment(k)
	return float(v) if v != "" else d
var _streamed := {}                   ## server: id -> {peer: hands} — shared holds I integrate this tick
var _coop_fast_n := 0
var coop_fast_tx := 0                 ## (tests) packed states sent / received
var coop_fast_rx := 0
var _hh := []                         ## client: [[t, L pos, R pos], …] my hands over the last second (while I co-hold something)
var _rtt_s := 0.05
var _rtt_t := 0.0

## server: the packed holder stream, every 2nd tick at 90 Hz
func _coop_send_fast() -> void:
	_coop_fast_n += 1
	if _coop_fast_n < maxi(1, roundi(Engine.physics_ticks_per_second / COOP_SEND_HZ)): return
	_coop_fast_n = 0
	var now := Time.get_ticks_msec() / 1000.0
	for id in _streamed:
		var p = _props.get(id)
		if p == null or not is_instance_valid(p): continue
		var st := {}
		var hs: Dictionary = holders.get(id, {})
		for k in hs: st[int(hs[k].peer)] = maxf(float(st.get(int(hs[k].peer), 0.0)), float(hs[k].get("strain", 0.0)))
		for peer in (_streamed[id] as Dictionary):
			if not Net.names.has(peer): continue
			coop_state.rpc_id(peer, _pack(id, p, now, float(st.get(peer, 0.0))))
			coop_fast_tx += 1

## server: the ordinary 20 Hz batch while a shared hold is streamed — everyone gets the batch, non-holders also that hold's row
func _send_around_holds(batch: Array, now: float) -> void:
	var extra := []
	for id in _streamed:
		var p = _props.get(id)
		if p != null and is_instance_valid(p): extra.append([id, p.global_transform, p.linear_velocity, p.angular_velocity, now])
	for peer in Net.names.keys():
		var b := batch
		for r in extra:
			if not (_streamed[r[0]] as Dictionary).has(peer): b = b + [r]
		if not b.is_empty(): states_down.rpc_id(peer, b)

func _pack(id: String, p: Node, t: float, strain: float) -> PackedByteArray:
	var idb := id.to_utf8_buffer()
	var b := PackedByteArray(); b.resize(1 + idb.size() + _PACK_N)
	b[0] = idb.size()
	for i in idb.size(): b[1 + i] = idb[i]
	var o := 1 + idb.size()
	var xf: Transform3D = p.global_transform
	var q := Quaternion(xf.basis.orthonormalized())
	var lv: Vector3 = p.linear_velocity; var av: Vector3 = p.angular_velocity
	for i in 3: b.encode_float(o + 4 * i, xf.origin[i])
	var qa := [q.x, q.y, q.z, q.w]
	for i in 4: b.encode_half(o + 12 + 2 * i, qa[i])
	for i in 3: b.encode_half(o + 20 + 2 * i, lv[i])
	for i in 3: b.encode_half(o + 26 + 2 * i, av[i])
	b.encode_double(o + 32, t)
	b[o + 40] = clampi(roundi(strain * 255.0), 0, 255)
	return b

## client: one packed state of a shared hold I'm a holder of (server only; a malformed packet is dropped)
@rpc("authority", "unreliable_ordered", "call_remote", 2)
func coop_state(b: PackedByteArray) -> void:
	if not coop or b.size() < 2 or b.size() != 1 + b[0] + _PACK_N: return
	var n: int = b[0]
	var id := b.slice(1, 1 + n).get_string_from_utf8()
	var p = _props.get(id)
	if p == null or not is_instance_valid(p) or p.owner_peer == my_id(): return
	var o := 1 + n
	var pos := Vector3(b.decode_float(o), b.decode_float(o + 4), b.decode_float(o + 8))
	var q := Quaternion(b.decode_half(o + 12), b.decode_half(o + 14), b.decode_half(o + 16), b.decode_half(o + 18))
	var lv := Vector3(b.decode_half(o + 20), b.decode_half(o + 22), b.decode_half(o + 24))
	var av := Vector3(b.decode_half(o + 26), b.decode_half(o + 28), b.decode_half(o + 30))
	var t := b.decode_double(o + 32)
	if not (pos.is_finite() and lv.is_finite() and av.is_finite() and is_finite(t)) or q.length_squared() < 0.5: return
	var sc: Vector3 = (p.global_transform.basis as Basis).get_scale()         # (a prop's scale never changes: mine, not sent)
	coop_fast_rx += 1
	p.net_set(Transform3D(Basis(q.normalized()) * Basis.from_scale(sc), pos), lv, av, t)
	p.strain = b[o + 40] / 255.0

## client: my hands' positions, every tick while I co-hold something (ε reads them back one latency ago) + the link's RTT
func _coop_hand_hist(delta: float) -> void:
	var now := Time.get_ticks_usec() / 1e6
	_hh.append([now, _my_hand_xf(0).origin, _my_hand_xf(1).origin])
	while _hh.size() > 2 and now - float(_hh[0][0]) > 1.0: _hh.pop_front()
	_rtt_t -= delta
	if _rtt_t <= 0.0:
		_rtt_t = 1.0
		var mp := multiplayer.multiplayer_peer as ENetMultiplayerPeer
		var pc: ENetPacketPeer = mp.get_peer(1) if mp else null
		if pc: _rtt_s = clampf(pc.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) / 1000.0, 0.0, 1.0)

func _hh_at(t: float) -> Array:
	if _hh.is_empty(): return [Vector3.ZERO, Vector3.ZERO]
	if t <= float(_hh[0][0]): return [_hh[0][1], _hh[0][2]]
	for i in range(_hh.size() - 1, 0, -1):
		var a: Array = _hh[i - 1]
		if float(a[0]) <= t:
			var b: Array = _hh[i]
			var f: float = clampf((t - float(a[0])) / maxf(float(b[0]) - float(a[0]), 1e-4), 0.0, 1.0)
			return [(a[1] as Vector3).lerp(b[1], f), (a[2] as Vector3).lerp(b[2], f)]
	return [_hh.back()[1], _hh.back()[2]]

## client (prop.gd, a shared hold I'm a holder of): ε — where MY hands are taking it that the stream can't show yet: my hands'
## motion over one loop (pose up + server step + state down + my playback delay) × my share of the hands on it
func coop_eps(p: Node, delta: float) -> Vector3:
	var rows: Array = holders.get(p.prop_id, [])
	var me_ := my_id(); var mine := []; var cap := 0.0
	for r in rows:
		if int(r[0]) == me_ and int(r[1]) <= 1: mine.append(int(r[1]))
		if r.size() > 3: cap += float(r[3])
	var want := Vector3.ZERO
	if not mine.is_empty() and _hh.size() >= 2 and cap * LIFT_GATE >= p.mass:     # (short of the lift gate it barely moves)
		var loop: float = _rtt_s + COOP_HOLD_DELAY + 0.5 / 30.0 + 0.5 / COOP_SEND_HZ + 1.0 / Engine.physics_ticks_per_second
		var now: Array = _hh.back(); var then := _hh_at(float(now[0]) - loop)
		var d := Vector3.ZERO
		for h in mine: d += (now[1 + h] as Vector3) - (then[h] as Vector3)
		want = (d / float(rows.size())).limit_length(COOP_EPS_MAX)
	var e: Vector3 = (p._coop_eps as Vector3).lerp(want, 1.0 - exp(-COOP_EPS_HZ * delta))
	p._coop_eps = e
	return e

## client: how far my hand is from where my grip on `p` is drawn (rig_xr shows the hand on the object + a ghost past 4 cm)
func coop_hold_gap(p: Node) -> float:
	var me_ := my_id(); var g := 0.0
	for r in holders.get(p.prop_id, []):
		if int(r[0]) == me_ and int(r[1]) <= 1:
			g = maxf(g, (p.global_transform * (r[2] as Transform3D)).origin.distance_to(_my_hand_xf(int(r[1])).origin))
	return g

## client (remote_avatar.gd): `peer`'s hand `hand` holds something → [prop, grip_local] (else [])
func remote_grip(peer: int, hand: int) -> Array:
	for id in holders:
		for r in holders[id]:
			if int(r[0]) == peer and int(r[1]) == hand:
				var p = _props.get(id)
				if p != null and is_instance_valid(p): return [p, r[2]]
	return []

## server (step 3, design §3.3): TUG + BREAK-OFF. Nothing ever teleports to a hand; a hand comes off only by being out-pulled
## (SLIP: too far from its grip too long; TUG: over its own limit too long — step 6 R3 below). At most one hand comes off per
## prop per tick; the loser hears grip_lost ("it was pulled out of your hand").
const TUG_GAP_M := 0.25
const TUG_AGAINST := 0.25
const BREAK_HOLD_S := 0.6
const COOP_SLIP_M := 0.6              ## = prop.gd SLIP_M / SLIP_S
const COOP_SLIP_S := 0.5
var coop_breaks := 0                  ## (tests, mp/tug + mp/steal) hands pulled off by the server
## STEP 6 R3 (Zeke 11-04) — THE TUG: the weaker grip lets go = the FIRST hand whose grip force is over ITS OWN limit for
## BREAK_HOLD_S of sustained pull. "Over its limit" = the hand's force is at its cap (coop_drive clamps it there: per-player
## capacity × Strength, split over that player's hands on it) AND it is losing ground — someone else pulls the other way
## (≥ TUG_AGAINST of my strength), I pull too, and my hand is already TUG_GAP_M off its grip. Strength decides who loses ground
## first (the prop drifts to the stronger side); leverage and angle are in the per-grip force already (applied at the grip).
## A tie (both over at once): whichever went over FIRST. No force comparison between players any more — the old "out-matched"
## test + a separate break-hold timer are one rule now. (R2's 2× weapon grip is in the strength itself: _coop_tick.)
## The other way off stays: a grip SLIP_M from the hand for SLIP_S slips out (the hand let it get away).
func _coop_breaks(p: Node, hs: Dictionary, keys: Array, grips: Array, fs: Array, gps: Array, ff: Vector3, delta: float) -> void:
	var push := {}
	var now := Time.get_ticks_msec() / 1000.0
	for i in keys.size():
		var g: Dictionary = hs[keys[i]]
		if grips[i].limp: continue
		var pr := int(g.peer)
		# what this player's hands do to it BEYOND holding its share up (coop_drive: the lift first, then the catch-up): hands on
		# opposite sides of a boulder lift it together — their whole forces point apart sideways, their catch-ups don't (mp/coop4)
		push[pr] = (push.get(pr, Vector3.ZERO) as Vector3) + (fs[i] as Vector3) - (ff * float(grips[i].get("lift", 1.0))).limit_length(float(grips[i].sn))
	var worst := -1; var worst_key := INF; var worst_why := ""
	for i in keys.size():
		var g: Dictionary = hs[keys[i]]
		if grips[i].limp: g.slip_t = 0.0; g.far_t = 0.0; g.erase("over_since"); continue
		var pr := int(g.peer)
		var off: Vector3 = (grips[i].H as Transform3D).origin - (gps[i] as Vector3)
		var d := off.length()
		g.far_t = float(g.far_t) + delta if d > COOP_SLIP_M else 0.0
		if float(g.far_t) > COOP_SLIP_S and -1e9 < worst_key:
			worst = i; worst_key = -1e9; worst_why = "it slipped out of your grip"
		# the TUG reads what my hand can actually PULL: under the lift gate (too heavy) a hand above its grip pulls nothing up
		# (coop_drive drops that part) — a raised hand on a boulder that won't lift isn't a hand being out-pulled (mp/coop4 CO8);
		# and saturated means my LINEAR force at its cap, not my wrist
		var pull: Vector3 = off
		if float(grips[i].get("lift", 1.0)) <= 0.0 and pull.y > 0.0: pull.y = 0.0
		var dp := pull.length()
		var sat: bool = (fs[i] as Vector3).length() >= 0.98 * float(grips[i].sn)
		var u0: Vector3 = pull / dp if dp > 1e-4 else Vector3.ZERO
		var mine_pull: float = ((fs[i] as Vector3) - (ff * float(grips[i].get("lift", 1.0))).limit_length(float(grips[i].sn))).dot(u0)
		# …and I'M pulling too: my own catch-up toward my hand ≥ TUG_AGAINST of my strength. In a heavy lift every hand is
		# saturated carrying its share and the catch-up is what's left (~40 N of 229): the small outward pulls of people on opposite
		# sides of a boulder are not a tug — that took a hand off mid-lift and the boulder fell (mp/coop4 CO6)
		var against := false
		if dp > 0.1 and mine_pull >= TUG_AGAINST * float(grips[i].sn):
			for q in push:
				if q != pr and -(push[q] as Vector3).dot(u0) >= TUG_AGAINST * float(grips[i].sn): against = true
		var over: bool = against and sat and dp > TUG_GAP_M
		if over:
			if not g.has("over_since"): g["over_since"] = now
			g.slip_t = float(g.slip_t) + delta
		else:
			g.slip_t = maxf(float(g.slip_t) - 2.0 * delta, 0.0)                # (a frame of jitter doesn't restart the count)
			if float(g.slip_t) <= 0.0: g.erase("over_since")
		if float(g.slip_t) >= BREAK_HOLD_S:
			var key: float = float(g.get("over_since", now)) - dp * 1e-4             # earliest over its limit; then the farther out
			if key < worst_key: worst = i; worst_key = key; worst_why = "it was pulled out of your hand"
	if worst < 0: return
	var gw: Dictionary = hs[keys[worst]]
	coop_breaks += 1
	print("[props] coop %s: %d's hand %d came off — %s (over its limit %.2f s, %.2f m from its grip)" % [p.prop_id, int(gw.peer), int(gw.hand), worst_why,
		float(gw.slip_t), ((grips[worst].H as Transform3D).origin - (gps[worst] as Vector3)).length()])
	if Net.names.has(int(gw.peer)): grip_lost.rpc_id(int(gw.peer), p.prop_id, int(gw.hand), worst_why)
	_remove_grips(p, int(gw.peer), int(gw.hand))

## STEP 6 R2 (Zeke 11-04) — DISARM needs 2× force, and only against the FIRST holder (for now): while someone else also holds
## a weapon, its first holder's grips are twice as strong (the hold they had first is the one that's hard to break; a second
## hand on it is an ordinary grip). With R3 that means: to pull it away you out-pull 2× their strength.
## A weapon = a prop with a sharp part (pierce.gd: dagger, sword, hatchet — not arrows) or meta "weapon" (the mace) or `share`
## "coop_only" (design §3.3). (tests: IRIS_TEST_WEAPON_MAT=<material> makes props of that material weapons — mp/share6)
var _test_weapon_mat := OS.get_environment("IRIS_TEST_WEAPON_MAT")
func is_weapon(p) -> bool:
	if p == null or not is_instance_valid(p): return false
	if p.has_meta("weapon") or str(p.get("share")) == "coop_only": return true
	if p.has_meta("arrow_item") or p.is_in_group("arrow_item"): return false
	if _test_weapon_mat != "" and str(p.get("material_name")) == _test_weapon_mat: return true
	for c in p.get_children(): if c.is_in_group("pierce"): return true
	return false
const DISARM_K := 2.0
## server: the peer whose grip on `id` is the oldest (the first holder) — 0 if none
func _first_holder(hs: Dictionary) -> int:
	var first := 0; var t := INF
	for k in hs: if float(hs[k].since) < t: t = float(hs[k].since); first = int(hs[k].peer)
	return first

const COOP_LEAD_S := 0.1              ## dead-reckon a hand no further than this past its newest pose (= prop.gd HJ_LEAD_MAX)
const COOP_VEL_WIN := 0.08            ## a hand's velocity is measured over at least this long (s)
const COOP_POSE_GAP_S := 0.3          ## no pose for this long ⇒ that hand goes LIMP (pushes nothing) instead of chasing a stale one
## server: hand `hand` of `peer` NOW — its newest pose (not remote_avatar's delayed playback), dead-reckoned ≤ COOP_LEAD_S:
## [Transform3D, velocity, angular velocity, age s] or null (no pose / not a tracked hand)
func _hand_now(peer: int, hand: int, now: float):
	var ra = Net._remotes.get(peer)
	if ra == null or not is_instance_valid(ra) or hand > 1 or ra._buf.is_empty(): return null
	var k := 2 if hand == 0 else 3
	var b: Array = ra._buf.back()
	var hb: Transform3D = b[k]
	var vh := Vector3.ZERO; var wh := Vector3.ZERO
	if ra._buf.size() >= 2:
		# (step 3) the velocity over ≥ COOP_VEL_WIN, not the last two poses: a two-pose difference at 30 Hz is noisy (a bot
		# hand's 3 m/s bursts), and the PD's damping turned that noise into a pitch buzz (mp/tug: ω flipping ±17 rad/s per 30 ms)
		var ia: int = ra._buf.size() - 2
		while ia > 0 and float(b[0]) - float(ra._buf[ia][0]) < COOP_VEL_WIN: ia -= 1
		var a: Array = ra._buf[ia]
		var dt: float = float(b[0]) - float(a[0])
		if dt > 0.004 and dt < 0.5:
			var ha: Transform3D = a[k]
			vh = ((hb.origin - ha.origin) / dt).limit_length(20.0)
			wh = (_CoopDrive.rotvec(hb.basis.orthonormalized() * ha.basis.orthonormalized().inverse()) / dt).limit_length(40.0)
	var age: float = now - float(ra.last_push_local)
	return [Transform3D(hb.basis, hb.origin + vh * clampf(age, 0.0, COOP_LEAD_S)), vh, wh, age]

## server: one hand's strength (N) — Strength 1 on the avatar's weight × k, the client's own Strength as it sent it, clamped
## (_strength_k). Both of one player's hands on it share max_force(2) (the two-hand bonus), split. (carry-1105) the numbers are
## that avatar's StrengthProfile (Strength.profile: its own, else a human's): one hand lifts lift_one_kg, both lift_two_kg
func _grip_strength(peer: int, hands: int, k := 1.0) -> float:
	var ra = Net._remotes.get(peer)
	var sp := Strength.profile(ra)
	var f: float = pow(Strength.avatar_kg(ra) / sp.body_kg, 2.0 / 3.0)
	return (sp.lift_one_kg if hands <= 1 else sp.lift_two_kg / float(hands)) * f * Strength.G * k

## server: how many kg each hand on `id` can lift ({key: kg}) — Σ of it is the LIFT GATE (step 4)
func _caps(id: String) -> Dictionary:
	var hs: Dictionary = holders.get(id, {})
	var per := {}
	for k in hs: per[int(hs[k].peer)] = int(per.get(int(hs[k].peer), 0)) + 1
	var out := {}
	for k in hs: out[k] = _grip_strength(int(hs[k].peer), int(per[int(hs[k].peer)]), float(hs[k].get("k", 1.0))) / (Strength.G * 1.3)
	return out

## ── STEP 6 R1 (Zeke 11-04) — A SHARED BOW is real physics: one player HOLDS the bow, ANOTHER draws its string and it shoots
## normally; pull the bow away from the drawing hand mid-draw and the string slips off the fingers — the arrow goes with whatever
## draw it had (a small yank = a weak, wobbly shot; no special "no shot" rule). The bow's holder simulates it (bow.gd, as for its
## own draw): the drawer's hand reaches it as a stand-in that follows their newest pose. Wire (reliable, channel 2):
##   drawer → server  string_up(bow, hand, nock)       a hand on the string (nock = it brings its own arrow and clicks it on)
##   server → holder  string_down(bow, drawer, hand, nock)      server checks: co-op on, someone ELSE holds + simulates the bow,
##                                                              the hand is at the nock (STRING_TAKE_M of it, the server's view)
##   drawer → server → holder  string_rel_up / string_rel_down  the drawer lets go ⇒ the holder's bow looses the arrow
##   holder → server → drawer  string_gone_up / string_lost     the string got away by itself (slipped, the bow dropped, refused)
const STRING_TAKE_M := 0.35           ## the drawer's hand (as the server sees it, ~RTT/2 old) within this of the bow's nock
var _strings := {}                    ## server: bow id -> [drawer peer, hand, holder peer]
var strings_seen := 0                 ## (tests) string grips relayed / lost here
var strings_lost := 0

## client (the drawer): my hand `hand` takes the string of `bw`, which someone else holds
func string_take(bw: Node, hand: int, nock: bool) -> bool:
	if not (coop and _online()) or Net.is_server or bw.owner_peer == my_id() or not holders.has(bw.prop_id): return false
	string_up.rpc_id(1, bw.prop_id, hand, nock)
	return true

## client (the drawer): I let go of the string
func string_release(bw: Node) -> void:
	if coop and _online() and not Net.is_server: string_rel_up.rpc_id(1, bw.prop_id)

## client (the holder): my bow's string got away from the other player's hand (slip / dropped / couldn't take it)
func string_gone(bw: Node, why: String) -> void:
	if coop and _online() and not Net.is_server: string_gone_up.rpc_id(1, bw.prop_id, why)

@rpc("any_peer", "reliable", "call_remote", 2)
func string_up(id: String, hand: int, nock: bool) -> void:
	if not Net.is_server or not coop or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	if not Net.names.has(who) or not Net._rate_ok(who, "grab"): return
	var p = _props[id]
	var why := ""
	if not p.is_in_group("bow"): why = "that has no string"
	elif p.owner_peer == 1 or p.owner_peer == who or not holders.has(id): why = "someone has to be holding the bow"
	elif _strings.has(id): why = "someone's already on that string"
	else:
		var nk: Vector3 = (_state_of(p)[0] as Transform3D) * Vector3(0, 0, p.STRING_Z)
		var hp: Vector3 = _server_hand_xf(who, clampi(hand, 0, 1)).origin
		if not hp.is_finite() or hp.distance_to(nk) > STRING_TAKE_M: why = "get your hand on the string"
	if why != "":
		print("[props] coop string refused: %s to %d — %s" % [id, who, why])
		string_lost.rpc_id(who, id, why); return
	_strings[id] = [who, clampi(hand, 0, 1), p.owner_peer]; strings_seen += 1
	print("[props] coop string: %d draws %s (held by %d)" % [who, id, p.owner_peer])
	string_down.rpc_id(p.owner_peer, id, who, clampi(hand, 0, 1), nock)

@rpc("any_peer", "reliable", "call_remote", 2)
func string_rel_up(id: String) -> void:
	if not Net.is_server or not coop or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	var s = _strings.get(id)
	if s == null or int(s[0]) != who: return
	_strings.erase(id)
	if Net.names.has(int(s[2])): string_rel_down.rpc_id(int(s[2]), id, who)

@rpc("any_peer", "reliable", "call_remote", 2)
func string_gone_up(id: String, why: String) -> void:
	if not Net.is_server or not coop or not _props.has(id): return
	var who := multiplayer.get_remote_sender_id()
	var s = _strings.get(id)
	if s == null or (who != int(s[2]) and who != int(s[0])): return
	_strings.erase(id); strings_lost += 1
	if Net.names.has(int(s[0])): string_lost.rpc_id(int(s[0]), id, why.left(80))

## server: a player left — their string lets go (the holder's bow looses it), or their bow takes no more strings
func _strings_drop_peer(peer: int) -> void:
	for id in _strings.keys():
		var s: Array = _strings[id]
		var p = _props.get(id)
		if int(s[0]) == peer:
			_strings.erase(id)
			if Net.names.has(int(s[2])): string_rel_down.rpc_id(int(s[2]), id, peer)
		elif p == null or int(s[2]) == peer:
			_strings.erase(id)
			if Net.names.has(int(s[0])): string_lost.rpc_id(int(s[0]), id, "the bow's gone")

@rpc("authority", "reliable", "call_remote", 2)
func string_down(id: String, who: int, hand: int, nock: bool) -> void:
	var p = _props.get(id)
	if p == null or not p.has_method("remote_draw_start") or not p.remote_draw_start(who, hand, nock):
		strings_lost += 1
		string_gone_up.rpc_id(1, id, "the bow isn't ready" if p != null and p.get("loaded") != true else "the bow's busy")
		return
	strings_seen += 1

@rpc("authority", "reliable", "call_remote", 2)
func string_rel_down(id: String, who: int) -> void:
	var p = _props.get(id)
	if p != null and p.has_method("remote_draw_end"): p.remote_draw_end(who)

@rpc("authority", "reliable", "call_remote", 2)
func string_lost(id: String, why: String) -> void:
	var p = _props.get(id)
	if p == null: return
	strings_lost += 1
	if p.get("string_remote_mine") == true: p.string_remote_mine = false
	var pl = Net.world.player if Net.world else null
	if pl and pl.has_method("coop_string_lost"): pl.coop_string_lost(p, why)
	elif pl and pl.has_method("show_notice"): pl.show_notice("the string slipped — " + why if why != "" else "the string slipped")

## client (the bow's holder): the newest pose of `peer`'s hand `hand` I have — [position, age s] or null
func remote_hand_now(peer: int, hand: int):
	var ra = Net._remotes.get(peer)
	if ra == null or not is_instance_valid(ra) or ra._buf.is_empty(): return null
	var xf: Transform3D = ra._buf.back()[2 if hand == 0 else 3]
	return [xf.origin, Time.get_ticks_msec() / 1000.0 - float(ra.last_push_local)]

extends RefCounted
## (wreset-1117, Zeke 11-17 21:29 in VR) ADMIN WORLD RESET on the LIVE server — props back on their spawns, guns back on their
## hooks with their magazines seated + full, loose ammo back on its lips, broken / burnt things whole, fires out, torches lit.
## A host (admin invite: Iris's bot, Zeke) asks with Net.do_action("world_reset") — the SAME request_action RPC as make_day, so
## the protocol hash is unchanged; the SERVER refuses anyone else (net.gd _server_do). Offline: your own world resets.
##
## Not the test bot's reset (test_reset.gd snapshots EVERYTHING and frees what a suite added); this one is for a world people are
## standing in: every hand comes off first (each holder's copy drops — owner_changed / grip_lost, the admin take-back path), then
## only what moved goes home (an untouched rack item is left asleep), and every change reaches every peer through the paths the
## game already syncs (Props.snap → _snap_down, Breaks._respawn_down, Fire's state rows, Firearms._gun_down / _mag_rounds_down).
##
## The BOOT state of what a prop's home pose can't say (which socket held which prop, each gun's chamber/tube/cylinder) is
## captured once the world has settled after boot (capture(), Net calls it); a reset before that refills mags + moves props only.

const POS_TOL := 0.02        ## m   a prop this far from home goes back …
const ROT_TOL := 0.035       ## rad … or turned ~2°
const COOL_S := 3.0          ## one reset per 3 s (a double-press)
const DROP_WAIT_S := 0.8     ## between the two take-back passes: the holders' release answers arrive (see reset() step 1)
const MECH_KEYS := ["mag_in", "mag_rounds", "chamber", "slide", "locked", "hammer_cocked", "fire_mode", "cyl", "cyl_i", "cyl_open"]

var captured := false
var docks: Array = []        ## [socket, prop id] — what sat in each socket at boot (weapon hooks, magwells, relic sockets)
var mechs := {}              ## gun prop id -> {MECH_KEYS…} at boot
var resets := 0              ## (tests / status)
var last := {}               ## (tests / status) what the last reset did
var _last_t := -1e9
var _was_home := {}          ## prop ids the last reset put home (the 2 s guard checks them)

static func _plainc(v):
	return v.duplicate(true) if (v is Array or v is Dictionary) else v

static func _sockets(root: Node) -> Array:
	var out := []
	if root == null: return out
	for n in [root] + root.find_children("*", "Node3D", true, false):
		if n.has_method("_hold_seated") and "seated" in n and "_cands" in n: out.append(n)
	return out

## the boot state (server / offline): call once the world is built and settled — before anyone has touched it
func capture(world: Node) -> Dictionary:
	docks.clear(); mechs.clear()
	for sk in _sockets(world):
		var p = sk.seated
		if p != null and is_instance_valid(p) and p.get("prop_id") != null: docks.append([sk, str(p.prop_id)])
	if Net.get("firearms") != null and Net.firearms:
		for id in Net.firearms.guns:
			var g = Net.firearms.guns[id]
			if g == null or not is_instance_valid(g) or g.mech == null: continue
			var m := {}
			for k in MECH_KEYS: m[k] = _plainc(g.mech.get(k))
			mechs[id] = m
	captured = true
	print("[wreset] boot state captured: %d socketed props, %d guns" % [docks.size(), mechs.size()])
	return {"ok": true, "docks": docks.size(), "guns": mechs.size()}

func _away(p) -> bool:
	if not p.has_meta("home"): return false
	var h: Transform3D = p.get_meta("home")
	if p.global_position.distance_to(h.origin) > POS_TOL: return true
	if p.global_transform.basis.get_rotation_quaternion().angle_to(h.basis.get_rotation_quaternion()) > ROT_TOL: return true
	return p.linear_velocity.length() > 0.05 or p.angular_velocity.length() > 0.1

## THE RESET (the authority: dedicated server, or offline me). `who` = the asker's name (for the log).
func reset(world: Node, who := "") -> Dictionary:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_t < COOL_S: return {"ok": false, "error": "cooldown"}
	_last_t = now
	var did := {"dropped": 0, "home": 0, "respawned": 0, "redocked": 0, "mags": 0, "guns": 0, "drawn": 0}
	# 1) every hand comes off (the admin take-back: the server owns everything again; each holder's copy drops). TWICE, DROP_WAIT_S
	#    apart: a dropped prop's holder answers with its release (a throw it then simulates, a give-back with ITS pose) — measured
	#    mp/wreset 11-17: one pass and the pistol was back at the holder's feet 2.8 m from its hook. The second pass takes back
	#    whatever that answer handed out; after it the server owns everything, so a late give-back is refused (owner check).
	for n in world.get_tree().get_nodes_in_group("npc"): n.drop_weapon(); n._respawn()   # (npc9d2) its weapon goes home too; (npc9d4) and it goes home calm, full HP — no leash now, so a grudge would hunt the next suite's bot
	for pass_ in 2:
		if pass_ == 1 and Net.online() and Net.is_server: await world.get_tree().create_timer(DROP_WAIT_S).timeout
		if not is_instance_valid(world): return {"ok": false, "error": "world gone"}
		for id in Props._props.keys():
			var p = Props._props[id]
			if not is_instance_valid(p): continue
			var held: bool = p.owner_peer != 1 or p.is_picked_up() or p.get("desktop_held") == true or (Props.coop and Props.holders.has(id))
			if held: Props.take_back(p); did.dropped += 1
	# 2) fires out, torches lit, ash whole again (fire.gd's reset; its state rows go to every peer) — burnt things come home
	if Fire: Fire.test_op({"op": "reset", "max_burning": Fire.max_burning})
	# 3) broken things whole again, at home (breaks.gd's own respawn + its _respawn_down to everyone)
	for id in Breaks.broken.keys():
		Breaks._respawn(id); did.respawned += 1
		if Net.online() and Net.is_server: Breaks._respawn_down.rpc(id)
	# 3b) (magrule-1124) the lost + EMPTY armory mags / bench cells the server deleted (ammo.gd retire) are back in the world — frozen where
	#     they were; steps 4–5 put them home / back in their guns + docks like every other socketed prop
	if Net.get("ammo") != null and Net.ammo: did.respawned += Net.ammo.unretire_all()
	# 4) every prop that moved goes home, still (an untouched one is left alone — rewriting a sleeping prop wakes it)
	_was_home.clear()
	var socks := _sockets(world)
	var docked_ids := {}
	for d in docks: docked_ids[d[1]] = true
	for id in Props._props.keys():
		var p = Props._props[id]
		if not is_instance_valid(p) or p.get("fixed") == true or not p.has_meta("home"): continue
		if not _away(p) and not (docked_ids.has(id) and not p.docked): continue
		if p.has_method("go_home") and p.get("home") is Transform3D:    # loose ammo tokens: their own way home (frozen on the lip)
			p.go_home(); did.home += 1; _was_home[id] = true; continue
		var h: Transform3D = p.get_meta("home")
		if p.docked:                                                   # out of its old socket first (it re-docks below if it lived in one)
			for sk in socks: if sk.seated == p: sk._undock(p, false)
		# a hook's prop is frozen BEFORE its pose is written: a pose written to a live (dynamic) body and frozen in the same frame
		# was lost — the next physics sync put it back where it lay, and its hook then carried it THERE (mp/wreset 11-17: the
		# pistol "docked" on the floor 3 m from its hook)
		if docked_ids.has(id): p.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; p.freeze = true    # (hangs until its hook takes it)
		p.net_reset(h); p.global_transform = h
		p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
		Impacts.forget(str(id)); Props.snap(p); did.home += 1; _was_home[id] = true
	# 5) what sat in a socket at boot sits in it again (weapons on their hooks, magazines in their guns, cells on the altar)
	for pass_ in 2:                                                    # hooks first (the guns), then the magwells riding on them
		for d in docks:
			var sk = d[0]; var p = Props._props.get(d[1])
			if not is_instance_valid(sk) or p == null or not is_instance_valid(p): continue
			if (pass_ == 0) == sk.has_method("_fold"): continue           # pass 0 = plain sockets, pass 1 = magwells (they _fold)
			if sk.seated == p and p.docked: continue
			if sk.seated != null and is_instance_valid(sk.seated): sk._undock(sk.seated, false)
			for o in socks: if o != sk and o.seated == p: o._undock(p, false)
			if pass_ == 1:                                             # a magazine: into its gun's grip, the boot seat's way (armory _seat_mag)
				var g = sk.get_parent()
				while g != null and not (g.get("mech") != null and g.has_method("mag_dock_local")): g = g.get_parent()
				if g:
					p.global_transform = g.global_transform * g.mag_dock_local()
					PhysicsServer3D.body_add_collision_exception(g.get_rid(), p.get_rid()); PhysicsServer3D.body_add_collision_exception(p.get_rid(), g.get_rid())
					sk._ex[p.get_rid()] = true
			else:
				p.global_transform = p.get_meta("home")
			p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO
			(sk._rearm as Dictionary).erase(str(p.prop_id))
			if not (sk._cands as Array).has(p): sk._cands.append(p)
			sk._dock(p, true)
			sk._attach(p)                                              # carried from THIS pose (its hook re-writes it every tick)
			Props.snap(p); did.redocked += 1
	# 6) drinks full again (a cup / bottle emptied but not broken — Breaks refills only the broken ones)
	for lq in world.get_tree().get_nodes_in_group("liquid") if world else []:
		if is_instance_valid(lq) and lq.has_meta("home_v") and absf(float(lq.volume) - float(lq.get_meta("home_v"))) > 1e-5:
			lq.volume = lq.get_meta("home_v"); lq.color = lq.get_meta("home_c")
			if Net.online() and Net.is_server and lq.get("id") != null: Water._changed[lq.id] = true
	# 7) ammo: every magazine full, every gun back to its boot load (chamber / tube / cylinder / slide)
	for id in Props._props.keys():
		var m = Props._props[id]
		if is_instance_valid(m) and m.has_method("set_rounds") and m.get("capacity") != null and int(m.rounds) != int(m.capacity):
			m.set_rounds(int(m.capacity)); did.mags += 1
			if Net.firearms: Net.firearms.mag_rounds_changed(m)
	if Net.get("firearms") != null and Net.firearms:
		for id in Net.firearms.guns:
			var g = Net.firearms.guns[id]
			if g == null or not is_instance_valid(g) or g.mech == null: continue
			if mechs.has(id):
				for k in mechs[id]: g.mech.set(k, _plainc(mechs[id][k]))
			if g.get("mag") != null and is_instance_valid(g.mag) and g.mech.get("mag_in"): g.mech.mag_rounds = int(g.mag.rounds)
			did.guns += 1
			if Net.online() and Net.is_server:
				Net.firearms._gun_down.rpc(id, g.mech.mag_rounds, g.mech.chamber, g.mech.locked, g.mech.mag_in, g.mech.cyl_word())
	# 7b) (int7bc merge 11-18: 7B's reset met 7C's hip ammo) the HIP: every drawn magazine gone, every player's pools back to the
	# start — the boot state ("put the whole world back"). The infinite-ammo cheat stays (a player setting, like Invulnerable).
	if Net.get("ammo") != null and Net.ammo: did.drawn = Net.ammo.world_reset()
	resets += 1; last = did
	_pin(world, _was_home.keys())
	_verify.call_deferred(world)
	print("[wreset] WORLD RESET by %s: %s%s" % [who if who != "" else "local", did, "" if captured else " (boot state not captured yet: no re-dock / gun loads)"])
	return {"ok": true, "did": did, "captured": captured}

## the restored props stay on their home pose through the next physics frames: a pose written to a body the engine is about to
## sync back from its own state is lost (mp/wreset 11-17, the same trap test_reset.gd _pin guards for the test bot)
func _pin(world: Node, ids: Array) -> void:
	for i in 4:
		await world.get_tree().physics_frame
		for id in ids:
			var p = Props._props.get(id)
			if p == null or not is_instance_valid(p) or p.docked or p.is_picked_up() or p.owner_peer != 1 or not p.has_meta("home"): continue
			if p.has_method("go_home") and p.get("home") is Transform3D: continue
			p.global_transform = p.get_meta("home"); p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO

## THE GUARD: 2 s after a reset, every prop the reset put home must still be there — anything a late network answer moved again
## is LOGGED by name ("[wreset] NOT home after 2 s: …"), counted in last.away_after (tests + Iris's status read it)
func _verify(world: Node) -> void:
	await world.get_tree().create_timer(2.0).timeout
	var away := []
	for id in Props._props.keys():
		var p = Props._props[id]
		if not is_instance_valid(p) or p.get("fixed") == true or not p.has_meta("home") or p.get_meta("broken", false): continue
		if p.global_position.distance_to((p.get_meta("home") as Transform3D).origin) > 0.25 and _was_home.has(id):
			away.append("%s %.2f m owner %d" % [id, p.global_position.distance_to((p.get_meta("home") as Transform3D).origin), p.owner_peer])
	last["away_after"] = away
	print("[wreset] after 2 s: %s" % ("every reset prop still home" if away.is_empty() else "NOT home: " + ", ".join(away.slice(0, 12))))

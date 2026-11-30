extends Node
## ONLINE TEST — a DESKTOP player with EVERY armory gun (deskguns8f-1123, DEPLOY 8F D4, list DK-8F-D4) — harness mp/deskgunmp.py.
## --nettest=deskgunmp: online "Gunny" (player_flat + desk_bend + desk_guns.gd) walks to each armory gun with W, looks at it and takes
## it with E (the real grab), turns to the open side, fires ONE shot (LMB; a charge gun holds it), taps R = the reload the SERVER pays
## (the off-hand at the hip, the drawn mag / cell / shell / speed loader carried to the 8E well / port) — then fires again (the
## automatic chamber), and sets it down with E. Prints "[dgtest] PASS|FAIL <name>" + "GUN DONE"; the harness counts the server's
## refusal lines (firearms / ammo / netsafe) — every desktop shot + draw must be accepted (the muzzle reach, the hip check).
var net
var T := {}
var p
var d

func _say(s: String) -> void: print("[dgtest] " + s)
func _w(s: float) -> void: await get_tree().create_timer(s).timeout
func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new(); e.keycode = k; e.physical_keycode = k; e.pressed = down
	Input.parse_input_event(e)
func _mouse(btn: int, down: bool) -> void:
	var e := InputEventMouseButton.new(); e.button_index = btn; e.pressed = down
	var c := Vector2(get_viewport().size) * 0.5; e.position = c; e.global_position = c
	get_viewport().push_input(e)
func _tap(k: Key, hold := 0.06) -> void:
	_key(k, true); await _w(hold); _key(k, false); await _w(0.05)

## look at a world point (yaw + pitch of my camera)
func _look(at: Vector3) -> void:
	var eye: Vector3 = p._cam.global_position
	var to := at - eye
	p._yaw = atan2(-to.x, -to.z); p.rotation.y = p._yaw
	p._pitch = clampf(atan2(to.y, Vector2(to.x, to.z).length()), -1.3, 1.3); p._apply_look()

## walk (W held, facing it) until my feet are within `r` m of the point (horizontal), or I stop making progress
func _walk_to(at: Vector3, r := 1.0, secs := 25.0) -> bool:
	var t0 := Time.get_ticks_msec(); var best := INF; var stuck := 0.0
	_key(KEY_W, true)
	while Time.get_ticks_msec() - t0 < int(secs * 1000.0):
		var me: Vector3 = p.global_position
		var dh := Vector2(at.x - me.x, at.z - me.z).length()
		if dh <= r: break
		_look(Vector3(at.x, p._cam.global_position.y, at.z))
		if dh < best - 0.05: best = dh; stuck = 0.0
		else: stuck += 0.1
		if stuck > 2.0: break
		await _w(0.1)
	_key(KEY_W, false); await _w(0.3)
	_say("WALK to %s: at %s (%.2f m left)" % [at.snapped(Vector3.ONE * 0.01), p.global_position.snapped(Vector3.ONE * 0.01), Vector2(at.x - p.global_position.x, at.z - p.global_position.z).length()])
	return Vector2(at.x - p.global_position.x, at.z - p.global_position.z).length() <= r + 0.4

func run(n) -> void:
	net = n
	Engine.max_fps = 60
	for i in 80:
		if net.online(): break
		await _w(0.2)
	await _w(net.HEAD_ACCEPT_S + 2.0)
	p = net.world.player if net.world else null
	T["G0 I am a DESKTOP rig (player_flat) with the desk guns handler"] = p != null and p.get("_desk") != null and ResourceLoader.exists("res://scripts/desk_guns.gd")
	if not T.values()[0]: _done(); return
	_say("START at %s sit %s menu %s" % [p.global_position.snapped(Vector3.ONE * 0.01), p.get("_sit") != null, p._menu_layer.visible])
	if p._menu_layer.visible: p.set_menu(false)                                   # a first join may open the menu: close it (as a player would)
	if p.get("_sit") != null: p.toggle_sit()                                      # … and stand up
	p._capture(true)
	await _w(0.5)
	d = p._desk
	var fa = net.firearms
	var ids: Array = []
	for id in fa.guns: if str(id).begins_with("armory_"): ids.append(str(id))
	ids.sort()
	_say("ARMORY %d %s" % [ids.size(), JSON.stringify(ids)])                   # (desk9-1123) the full list, before DG_ONLY: the suite checks its passes cover it
	var only := OS.get_environment("DG_ONLY")
	if only != "": ids = ids.filter(func(x): return str(x).trim_prefix("armory_") in only.split(","))
	_say("GUNS %d %s" % [ids.size(), ids])
	T["G1 the armory has every gun type (≥ 17 guns)"] = ids.size() >= 17 or only != ""
	var rows: Array = []
	for id in ids: rows.append(await _one(id))
	_say("TABLE | gun | took | shot 1 | reload | shot 2 |")
	for r in rows: _say("TABLE | %s |" % " | ".join(r.map(func(x): return str(x))))
	_done()

func _done() -> void:
	for k in T: print("[dgtest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	print("[dgtest] GUN DONE")

func _one(id: String) -> Array:
	var g = net.firearms.guns.get(id)
	if g == null or not is_instance_valid(g): T["%s exists" % id] = false; return [id, "✗", "-", "-", "-"]
	var gid := str(g.gun_id)
	# walk to it — via the armory's middle (its racks are a U open toward the spawn: a straight line at a side rack jams on the rack),
	# to a spot inside the U in front of the gun — look at it, E = take it (the real desktop grab: a ray ≤ 2.6 m from my eye)
	var arm = net.world.get_node_or_null("Armory")
	var mid: Vector3 = (arm as Node3D).global_position if arm != null else g.global_position
	var side_x := signf(g.global_position.x - mid.x) if absf(g.global_position.x - mid.x) > 0.05 else 1.0
	if p.global_position.z > mid.z + 6.0:                                         # from the spawn: round the dais on its east side
		await _walk_to(Vector3(4.0, 0, 6.0), 0.8); await _walk_to(Vector3(4.0, 0, mid.z + 5.0), 0.8)
	await _walk_to(mid + Vector3(0, 0, 2.6), 0.6)                                # the U's open side (toward the spawn)
	await _walk_to(mid + Vector3(1.8 * side_x, 0, 0), 0.5)                       # beside the centre piece, the gun's side
	var inward := Vector3(mid.x - g.global_position.x, 0.0, mid.z - g.global_position.z)
	var spot: Vector3 = g.global_position + (inward.normalized() * minf(1.0, inward.length()) if inward.length() > 0.05 else Vector3.ZERO)
	await _walk_to(spot, 0.35, 10.0)
	_say("AT %s: me %s gun %s (%.2f m)" % [gid, p.global_position.snapped(Vector3.ONE * 0.01), g.global_position.snapped(Vector3.ONE * 0.01), p._cam.global_position.distance_to(g.global_position)])
	_look(g.global_transform * (g.get("com_local") if g.get("com_local") is Vector3 else Vector3.ZERO))
	await _w(0.2)
	await _tap(KEY_E)
	var took := false
	for i in 20:
		if p._held == g: took = true; break
		await _w(0.1)
	for i in 30:                                                                   # the server may refuse the grab (reach): it must STAY in hand
		if p._held != g: took = false; break
		await _w(0.05)
	T["T %s: in my hand (E = the desktop grab, still held 1.5 s later)" % gid] = took
	if not took:                                                                   # (desk9-1123) what DID E get? (a gun set down earlier in the ray, a refusal…)
		var cf: Vector3 = p._cam.global_position
		var rq := PhysicsRayQueryParameters3D.create(cf, cf - p._cam.global_transform.basis.z * 2.6, Layers.PROPS)
		var hit: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(rq)
		_say("TAKE MISS %s: held %s (%s) left %s · the E ray now hits %s at %s · gun at %s owner %s · notice '%s'" % [gid, p._held, str(p._held.get("prop_id")) if p._held else "-", p._held_l,
			str(hit.collider.get("prop_id")) if not hit.is_empty() and hit.collider.get("prop_id") != null else str(hit.get("collider")), hit.get("position"), g.global_position, g.owner_peer, str(p.get("_notice").text) if p.get("_notice") != null and p.get("_notice").get("text") != null else "?"]
			+ " · interact9 E picked %s" % [p.get("last_interact")])
		if p._held and p._held != g: await _tap(KEY_E)                             # put the wrong thing down, so the sweep goes on clean
		return [gid, "✗", "-", "-", "-"]
	for i in 30:                                                                   # the server makes me its owner
		if g.owner_peer == net.self_id(): break
		await _w(0.1)
	await _w(0.8)
	# face away from the racks (the open floor), a little up — the shot flies into empty space
	p._yaw += PI; p.rotation.y = p._yaw; p._pitch = 0.18; p._apply_look()
	await _w(0.6)
	var h = d.gun_handler()
	if h == null: T["H %s: the gun handler is live while I hold it (held %s)" % [gid, p._held == g]] = false; await _tap(KEY_E); return [gid, "✓", "-", "✗", "-"]
	var s0: int = int(g.mech.shots)
	await _fire(g)
	var shot1: bool = int(g.mech.shots) > s0
	# R tap = the reload (an empty or partial gun: the server pays a draw, the 8E code seats it)
	var r0: int = h.reloads if h else -1
	h.log.clear()
	var pool0: int = _pool_sum()
	await _tap(KEY_R)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 35000:
		if h.reloads > r0 and h.reloading == "" and h.racking <= 0.0: break
		if h.reloading == "" and h.reloads == r0 and Time.get_ticks_msec() - t0 > 1500 and h.last_fail != "": break
		await _w(0.1)
	await _w(0.8)
	_say("AFTER R %s: held %s left %s gun_side '%s' reloading '%s' r_t %.2f item %s log %s" % [gid, p._held, p._held_l, d.gun_side(), h.reloading, h.r_t, h.r_item, h.log.slice(-12)])
	var reloaded: bool = h.reloads > r0 and h.last_fail == ""
	# the SERVER paid = it spawned the drawn item (an id it made; refused draws make none). The pool sum can RISE on a cell gun: the old
	# cell's charges go back when it's ejected (kick8c refund)
	var paid: bool = h.log.filter(func(e): return str(e[1]).begins_with("drew ammo_")).size() > 0 and h.reloads > r0
	T["R %s: R tap ⇒ reloaded online (the server paid the draw: pool %d → %d; fail '%s'; log %s)" % [gid, pool0, _pool_sum(), h.last_fail, h.log.slice(-5)]] = reloaded and paid
	T["R0 %s: after the reload my other hand is EMPTY (fix9d4: a charging battery stayed in it ⇒ every later reload 'no free hand')" % gid] = not (p._held_l and is_instance_valid(p._held_l))
	var s1: int = int(g.mech.shots)
	await _fire(g)
	var shot2: bool = int(g.mech.shots) > s1
	T["F %s: after the reload it fires with no rack key (auto-chambered) — shot 2 %s (shot 1 before the reload, as racked: %s)" % [gid, shot2, shot1]] = shot2
	await _tap(KEY_E)                                                               # set it down
	await _w(0.8)
	return [gid, "✓", "✓" if shot1 else "✗", "✓" if reloaded and paid else "✗", "✓" if shot2 else "✗"]

## one shot: LMB (a charge gun holds it through its charge)
func _fire(g) -> void:
	var hold: float = maxf(float(g.mech.charge_s()) + 0.35, 0.08)
	var s0: int = int(g.mech.shots)
	_mouse(MOUSE_BUTTON_LEFT, true)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(hold * 1000.0) + 400:
		await _w(0.05)
		if int(g.mech.shots) > s0: break
	_mouse(MOUSE_BUTTON_LEFT, false)
	await _w(1.6)                                                                   # the cycle / a pump / bolt / lever stroke

func _pool_sum() -> int:
	var s := 0
	for k in net.ammo.mine: s += int(net.ammo.mine[k])
	return s

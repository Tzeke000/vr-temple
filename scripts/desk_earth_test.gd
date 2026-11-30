extends Node
## TESTS for DESKTOP EARTH online (deskearth8f-1122, DEPLOY 8F, list DK-8F-D) — harness mp/deskearthmp.py. Spec
## desktop_8f_2026-11-22.md §8 "MP suites": a DESKTOP client casts every earth move with its REAL keys through its real
## player_flat (desk_bend → desk_earth → the played pose → earth_casts.cast → the SERVER's re-check), the Watcher (earthmp_watch)
## draws the rocks. Every desk cast must be ACCEPTED by the server (the harness counts the server's refusal lines: zero).
##   --nettest=deskearthmp   online "Desky": earth; (mmb8f-1122) HOLDING MMB = the power key: 1-5, R, E, F, Ctrl, X, Z, Q, hold LMB,
##                           hold RMB (let go = throw), hold G — then MMB UP: Ctrl+Space, Shift tap (no key needed) — turning between
##                           casts so the rocks never stack; prints "[dtest] SENT n".
##                           Then FIRE COUNTERS: picks fire (the counter handler, desk_counter.gd — D2's desk_fire.gd delegates to it),
##                           holds MMB+Q while "Pitcher" throws at it = CATCH, MMB+E = RETURN; the next pitch: MMB+X as it arrives = PARRY.
##   --nettest=deskpitch      online "Pitcher": fire; throws a legal fireball at Desky's head each time /tmp/dk_pitch_N appears.
var net
var T := {}
var p

func run(n, which: String) -> void:
	net = n
	Engine.max_fps = 60
	if which == "deskearthmp": await _desky(); await _desky_counters()
	elif which == "deskpitch": await _pitcher()
	for k in T: print("[dtest] %s %s" % ["PASS" if T[k] else "FAIL", k])
	print("[dtest] DESK DONE")

func _w(s: float) -> void: await get_tree().create_timer(s).timeout
func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new(); e.keycode = k; e.physical_keycode = k; e.pressed = down
	Input.parse_input_event(e)
func _mouse(btn: int, down: bool) -> void:
	var e := InputEventMouseButton.new(); e.button_index = btn; e.pressed = down
	var c := Vector2(get_viewport().size) * 0.5; e.position = c; e.global_position = c
	get_viewport().push_input(e)
func _tap(k: Key, hold := 0.05) -> void:
	_key(k, true); await _w(hold); _key(k, false)
func _click(btn: int, hold := 0.05) -> void:
	_mouse(btn, true); await _w(hold); _mouse(btn, false)
func _turn(deg: float) -> void:
	p._yaw += deg_to_rad(deg); p.rotation.y = p._yaw

func _desky() -> void:
	for i in 80:
		if net.online(): break
		await _w(0.2)
	await _w(1.0)
	var pw = net.powers
	pw.pick("earth")
	for i in 40:
		if pw.mine() == "earth": break
		await _w(0.1)
	T["D1 the server granted my pick (earth)"] = pw.mine() == "earth"
	await _w(net.HEAD_ACCEPT_S + 1.0)
	for i in 100:
		if net.names.values().has("Watcher"): break
		await _w(0.2)
	await _w(2.0)
	p = net.world.player
	T["D0 I am a DESKTOP rig (player_flat) with the desk power mode"] = p != null and str(p.get("rig_kind")) == "desktop" and p.get("_desk") != null
	if p == null or p.get("_desk") == null: return
	p._capture(true)
	await _w(0.5)
	var d = p._desk
	T["D2 earth equipped ⇒ armed (handler desk_earth.gd), power moves OFF until the power key is held"] = d.armed and not d.stance and d.handler("earth") != null
	_mouse(MOUSE_BUTTON_MIDDLE, true); await _w(0.1)                # (mmb8f) HOLD the power key for every power move below
	T["D2b MMB held ⇒ the power moves are live"] = d.stance
	var h = d.handler("earth")
	var ec = pw.earth
	print("[dtest] info head %s" % (p.get_pose().head as Transform3D).origin)
	# the 5 structures, turning 72° between them (no stacking)
	for k in [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]:
		await _ground(); await _tap(k); await _w(1.2); _turn(72.0)
	await _w(0.5)
	# (deskearthfix-1122) every round starts on CLEAR ground: round 2 used to turn back onto round 1's rocks — a Wall rose under a
	# round-1 Cube and threw it into me (server: 'HIT rock 20 → player … (SELF)'), I was airborne, the next Ball was skipped
	# ('ground only') and the Hold that followed took a stale rock. Wait for my rocks to sink (~11 s) instead.
	await _sunk()
	# modifiers on fresh rocks in front (mmb8f keys, MMB held): Pillar → R Uppercut → E Straight; Cube → F Kick; Ball → X Parry →
	# Ctrl Stomp; Wall → Z
	_turn(36.0); await _ground(); await _tap(KEY_3); await _w(0.9); await _tap(KEY_R); await _w(0.9); await _tap(KEY_E); await _w(1.0)
	_turn(72.0); await _tap(KEY_4); await _w(0.9); await _tap(KEY_F); await _w(0.9)
	_turn(72.0); await _tap(KEY_2); await _w(0.5); await _tap(KEY_X); await _w(0.7); await _tap(KEY_CTRL); await _w(0.9)
	_turn(72.0); await _tap(KEY_5); await _w(0.9); await _tap(KEY_Z); await _w(0.9)
	await _sunk()
	# (mmb8f) Q = a rock of the LAST shape (the Wall above made it "wall"; 2 makes it "ball" again): Q after 2 = a second Ball
	var balls0: int = h.log.filter(func(e): return str(e.ev) == "sent" and str(e.move) == "ball").size()
	_turn(120.0); await _ground(); await _tap(KEY_2); await _w(1.0); _turn(120.0); await _ground(); await _tap(KEY_Q); await _w(1.0)
	var balls1: int = h.log.filter(func(e): return str(e.ev) == "sent" and str(e.move) == "ball").size()
	T["D6 MMB+Q = a rock of the last shape (Ball after MMB+2)"] = balls1 - balls0 == 2
	await _sunk()
	# Hold L (hold LMB) / Hold R (hold RMB) / Flick (hold G), each on a fresh Ball, kept while held, then let go — 120° apart.
	# (mmb8f) no grab path any more: with MMB held the clicks are the Hold power, let go = THROW (spec §EARTH)
	for k in ["L", "R", "G"]:
		_turn(120.0); await _ground(); await _tap(KEY_2); await _w(0.5)
		if k == "G": _key(KEY_G, true); await _w(0.9); _key(KEY_G, false)
		else:
			var b := MOUSE_BUTTON_LEFT if k == "L" else MOUSE_BUTTON_RIGHT
			_mouse(b, true); await _w(0.9); _mouse(b, false)
		await _w(0.8)
	T["D7 hold LMB / RMB let go = the rock is THROWN (2 throw swings)"] = h.log.filter(func(e): return str(e.ev) == "throw").size() >= 2
	T["D5 the power moves stayed live through the 17 presses (no hand grab took them)"] = d.stance
	_mouse(MOUSE_BUTTON_MIDDLE, false); await _w(0.1)              # (mmb8f) power key UP: Jump / Dash need no key (spec)
	T["D8 MMB let go ⇒ the power moves are off (still armed)"] = not d.stance and d.armed
	# movement: Ctrl+Space Jump, Shift tap Dash
	_turn(60.0); await _ground(); await _w(0.5)
	_key(KEY_CTRL, true); await _w(0.05); await _tap(KEY_SPACE, 0.03); await _w(0.1); _key(KEY_CTRL, false)
	await _w(2.0); await _ground()
	_key(KEY_SHIFT, true); await _w(0.06); _key(KEY_SHIFT, false)
	await _w(2.0)
	var sent: Array = h.log.filter(func(e): return str(e.ev) == "sent").map(func(e): return str(e.move))
	print("[dtest] SENT %d %s" % [sent.size(), sent])
	for e in h.log: if str(e.ev) != "sent": print("[dtest] NOTSENT %s" % [e])   # skips / expiries / pendings: why a move went missing
	var want := ["disc", "ball", "pillar", "cube", "wall", "straight", "uppercut", "kick", "stomp", "parry", "explode", "hold_left", "hold_right", "flick", "jump", "dash"]
	T["D3 every one of the 16 earth moves was SENT from desktop keys"] = want.all(func(m): return m in sent)
	var refused: Array = ec.moves.filter(func(m): return str(m.how) == "refused")
	T["D4 no movement cast came back refused to me"] = refused.is_empty()
	print("[dtest] LASTREFUSAL %s" % [ec.last_refusal])

## (deskearthfix-1122) setup confirmations — print '⚠ setup' when they didn't happen, never act on a state we didn't reach
func _ground(secs := 3.0) -> void:
	for i in int(secs / 0.1):
		if p.is_on_floor(): return
		await _w(0.1)
	print("[dtest] ⚠ setup: not on the floor after %.1f s" % secs)
func _sunk(secs := 16.0) -> void:
	var ec = net.powers.earth
	for i in int(secs / 0.2):
		if not ec.rocks.values().any(func(r): return int(r.get("owner", -1)) != -1): return
		await _w(0.2)
	print("[dtest] ⚠ setup: my rocks still up after %.1f s" % secs)

# ---------------------------------------------------------------- fire counters online (desk_counter.gd through the real keys)
func _remote_id(nm: String) -> int:
	for id in net.names:
		if str(net.names[id]) == nm: return int(id)
	return -1

func _desky_counters() -> void:
	if p == null or p.get("_desk") == null: return
	var pw = net.powers
	var fc = pw.fire
	for f in ["/tmp/dk_pitch_1", "/tmp/dk_pitch_2"]: DirAccess.remove_absolute(f)
	pw.pick("fire")
	for i in 40:
		if pw.mine() == "fire": break
		await _w(0.1)
	var d = p._desk
	if not ResourceLoader.exists(d.HANDLERS.fire):              # (until D2's desk_fire.gd lands: the counter IS the fire handler)
		var c = load("res://scripts/desk_counter.gd").new()
		d.register("fire", c); c.setup(d, p, "fire")
	d.power = ""
	await _w(1.0)
	T["F0 fire granted + armed"] = pw.mine() == "fire" and d.armed
	var me := int(pw.my_key())
	_mouse(MOUSE_BUTTON_MIDDLE, true); _key(KEY_Q, true)        # (mmb8f) MMB+Q held = ready to catch
	FileAccess.open("/tmp/dk_pitch_1", FileAccess.WRITE).store_string("1")
	var caught := false
	var seen: Array = []                                        # (deskearthfix-1122) what I saw of the pitch, printed on a miss
	for i in 100:
		await _w(0.05)
		for bid in fc.balls: if int(fc.balls[bid].get("held_by", -1)) == me: caught = true
		for bid in fc.balls: seen.append("t%.2f ball %s owner %s pos %s v %s d=%.2f%s" % [i * 0.05, bid, fc.balls[bid].get("id", -1), fc.balls[bid].get("pos"), fc.balls[bid].get("vel"), (fc.balls[bid].get("pos", Vector3.INF) as Vector3).distance_to((p.get_pose().head as Transform3D).origin), " HELD" if fc.balls[bid].has("held") else ""])
		if caught: break
	_key(KEY_Q, false)
	T["F1 MMB+Q held as Pitcher's fireball came in = CAUGHT (online, the server's arm window)"] = caught
	print("[dtest] CAUGHT %s · my head %s" % [caught, (p.get_pose().head as Transform3D).origin])
	if not caught:
		for l in seen.slice(-12): print("[dtest] MISS %s" % l)
		if seen.is_empty(): print("[dtest] MISS: no fireball seen in 5 s")
	await _w(0.6)
	await _tap(KEY_E); await _w(0.8)
	var mine_fly := false
	for bid in fc.balls: if int(fc.balls[bid].get("id", -1)) == me and not fc.balls[bid].has("held"): mine_fly = true
	T["F2 MMB+E with the caught ball = RETURNED (it flies again, now mine)"] = caught and mine_fly
	await _w(2.0)
	FileAccess.open("/tmp/dk_pitch_2", FileAccess.WRITE).store_string("1")
	var hd := (p.get_pose().head as Transform3D).origin
	var pressed := false
	for i in 120:
		await get_tree().physics_frame
		for bid in fc.balls:
			var b: Dictionary = fc.balls[bid]
			if int(b.get("id", -1)) != me and not b.has("held") and (b.get("pos", Vector3.INF) as Vector3).distance_to(hd) <= 2.6:
				pressed = true
		if pressed: break
	if pressed: await _tap(KEY_X, 0.04)
	await _w(1.0)
	_mouse(MOUSE_BUTTON_MIDDLE, false)
	print("[dtest] PARRY pressed %s" % pressed)
	T["F3 MMB+X as the 2nd fireball arrived was sent (the server's verdict: the harness reads '[fire] bend parry … refused' = none)"] = pressed
	await _w(1.0)

## (deskearthfix-1122) the pitch distance. A desktop catch plays its pose (DeskPose LEAD_S + POSE_S ≈ 0.26 s) before the bend is
## sent, and the server arms it only for a ball reaching CATCH_R (1.75 m) within CATCH_ARM_S (0.35 s): a 12 m/s ball thrown from
## 2.2 m (the old pitch — the clients spawn side by side) is inside CATCH_R at once and hits in ~0.18 s, BEFORE any catch can be
## sent ('[fire] bend catch … refused: no fireball in range'). A VR hand could not catch that either. From ≥ 6 m the ball needs
## ~0.35 s to reach CATCH_R: a real incoming throw.
const PITCH_M := 6.5
## (deskearthfix-1122) a pitching spot PITCH_M from Desky with a CLEAR line: the 3 clients spawn side by side, so "straight away
## from Desky" put the Watcher on the line of fire (the ball ended on it, 1 of 3 runs) or a wall in the way (stuck at 4.1 m, 1 of 3).
## 12 compass spots around Desky: the line Desky→spot must be free of world geometry (a ray), ≥ 1.5 m from every other player,
## then walk there on the real keys (W) and face Desky. '⚠ setup' when it didn't happen.
func _pitch_spot(me_p, them: Vector3) -> Vector3:
	var space = me_p.get_world_3d().direct_space_state
	var others: Array = []
	for oid in net.names:
		if str(net.names[oid]) in ["Desky", "Pitcher"]: continue
		var h: Vector3 = net._remote_head(int(oid))
		if h.is_finite(): others.append(h)
	var mine: Vector3 = (me_p.get_pose().head as Transform3D).origin
	var best := Vector3.INF; var best_cost := INF
	for k in 12:
		var a := TAU * k / 12.0
		var d := Vector3(sin(a), 0.0, cos(a))
		var spot := them + d * PITCH_M
		var q := PhysicsRayQueryParameters3D.create(them + d * 0.6, spot + d * 0.6)
		q.exclude = [me_p.get_rid()]
		if not space.intersect_ray(q).is_empty(): continue
		var low := PhysicsRayQueryParameters3D.create(them + d * 0.6 + Vector3(0, -1.0, 0), spot + Vector3(0, -1.0, 0))
		low.exclude = [me_p.get_rid()]
		if not space.intersect_ray(low).is_empty(): continue      # the walk there (knee height) is clear too
		var clear := true
		for o in others:
			if Geometry3D.get_closest_point_to_segment(o, them, spot).distance_to(o) < 1.5: clear = false
		if not clear: continue
		var cost := Vector3(spot.x - mine.x, 0, spot.z - mine.z).length()
		if cost < best_cost: best_cost = cost; best = spot
	return best

func _face(me_p, at: Vector3) -> void:
	var mine: Vector3 = (me_p.get_pose().head as Transform3D).origin
	var to := Vector3(at.x - mine.x, 0.0, at.z - mine.z)
	if to.length() < 0.01: return
	to = to.normalized()
	me_p._yaw = atan2(-to.x, -to.z); me_p.rotation.y = me_p._yaw

func _back_off(me_p, id: int, want: float) -> void:
	if me_p == null or id < 0: return
	var them: Vector3 = net._remote_head(id)
	if not them.is_finite(): print("[dtest] ⚠ setup: no Desky head to pitch at"); return
	var spot := _pitch_spot(me_p, them)
	if not spot.is_finite(): print("[dtest] ⚠ setup: no clear pitching spot %.1f m around Desky" % want); return
	for i in 80:
		var mine: Vector3 = (me_p.get_pose().head as Transform3D).origin
		if Vector3(spot.x - mine.x, 0, spot.z - mine.z).length() < 0.3: break
		_face(me_p, spot); _key(KEY_W, true); await _w(0.05)
	_key(KEY_W, false); await _w(0.4)
	var them2: Vector3 = net._remote_head(id)
	_face(me_p, them2)
	var mine2: Vector3 = (me_p.get_pose().head as Transform3D).origin
	var dd := Vector3(them2.x - mine2.x, 0.0, them2.z - mine2.z).length()
	print("[dtest] pitch spot %s · %.1f m from Desky" % [mine2, dd])
	if dd < want - 0.5: print("[dtest] ⚠ setup: pitcher only %.1f m from Desky (wanted %.1f)" % [dd, want])
	await _w(0.2)

func _pitcher() -> void:
	for i in 80:
		if net.online(): break
		await _w(0.2)
	await _w(1.0)
	var pw = net.powers
	pw.pick("fire")
	for i in 40:
		if pw.mine() == "fire": break
		await _w(0.1)
	await _w(net.HEAD_ACCEPT_S + 1.0)
	var t := 0.0
	for n in [1, 2]:
		while not FileAccess.file_exists("/tmp/dk_pitch_%d" % n) and t < 260.0:
			await _w(0.2); t += 0.2
		var id := _remote_id("Desky")
		var me_p = net.world.player
		await _back_off(me_p, id, PITCH_M)
		var target: Vector3 = net._remote_head(id) if id >= 0 else Vector3.INF
		var my_head: Vector3 = (me_p.get_pose().head as Transform3D).origin
		if not target.is_finite(): print("[dtest] PITCH %d: no Desky head" % n); continue
		var dir := (target - my_head).normalized()
		var palm := my_head + dir * 0.5 + Vector3(0, -0.2, 0)
		var v := (target - palm).normalized() * 12.0
		print("[dtest] PITCH %d from %s at %s (%.1f m)" % [n, palm, target, palm.distance_to(target)])
		pw.fire.throw_ball(1, palm, v, 1)
		await _w(3.5)
	print("[dtest] PITCH DONE")

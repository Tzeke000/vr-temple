extends Node
## TESTS for the MOTORCYCLES (moto9-1123, DK-9-6) — an offline headless DESKTOP client, the whole world built
## (--nettest=moto; harness moto.py). The real desktop player and its real keys (Input events), the real city.
##  D1 the bikes are parked in the city (one per type), each ON the road, with ≥ 20 m of clear road ahead
##  D2 E looking at a bike = on it (Motos.riding), the avatar seated on its saddle (int9a: E = THE interact key, interact9)
##  D2x [CLASS GUARD int9a] X looking at a parked bike does NOT get on (X = sit only; E rides — interact.gd REGISTRY)
##  D3 W for 5 s: it accelerates like the type (sport: ≥ 25 m/s), auto-shifts, the dash reads it; my eye stays on the bike EVERY tick
##  D4 A / D lean-turn the way pressed; the VIEW never rolls with the lean (comfort)
##  D5 S brakes it to a stop
##  D6 E again = off (Interact.ride_exit): standing beside it, my collisions back, the bike stays put
##  D10 (bikes9cimp) a FLYING bike: Space climbs with NO forward speed, R holds the CURRENT altitude ±0.3 m, C releases + descends;
##      hovering into a building wall at full throttle it stops at the face and is never launched up (motonet2 B21's rule)
##  D7 NO TUNNELLING: the sport bike aimed at a real building at top speed stops at its wall (crash), never inside / through it
##  D8 at rest 5 s with A held: upright, not moving (no tip-over)
var net
var T := {}
var info := []
var pl

func run(n, _which: String) -> void:
	net = n
	pl = net.world.player
	for i in 600:
		if Motos.bikes.size() >= MotoSim.SPECS.size(): break      # (skbikes9b) every type is parked (6 with the Sketchfab bikes)
		await get_tree().physics_frame
	await _secs(2.0)
	await _body()
	for line in info: print("[moto] info ", line)
	for k in T: print("[moto] %s %s" % ["PASS" if T[k] else "FAIL", k])
	print("[moto] DONE")

func _secs(s: float) -> void:
	var t_end := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < t_end: await get_tree().physics_frame

## (motobody) assists OFF on keys too (Zeke 11-26): ride it like a player — ease off W as the front lifts, (fix9cbike) a dab of rear
## brake if it still climbs past 20°. (int9c, Zeke 19:4x "a desktop user will just have to be nice to the throttle") a CAREFUL rider
## eases off BEFORE the front is up: W while the pitch 0.25 s ahead (pitch + rate × 0.25) stays under 14° — W is a ramp (motos KEY_UP_S),
## so tapping it is a part throttle. Sandbox scratch_pregate9c/feather_sandbox.gd (1000RR, 5 game-s): the old W < 10° = 21.5 m/s,
## this = 29.0 (mid a 27.1–29.4 plateau, feather_grid.gd), no fall; physics unchanged
var _fp := 0.0
func _feather(b: Moto) -> void:
	var rate := (b.sim.pitch - _fp) * Engine.physics_ticks_per_second; _fp = b.sim.pitch
	_key(KEY_W, b.sim.pitch + maxf(rate, 0.0) * 0.25 < deg_to_rad(14.0)); _key(KEY_SPACE, b.sim.pitch > deg_to_rad(20.0))

## (int9c) brake to a stop and LET GO: S held on a stopped bike is "paddle back" (motos C9, 0.4 s) — D4's old 2.5 s hold reversed
## the bike ~1 s into whatever was behind it after the turn (a red D4 A / D6 cascade: the rider off before the A turn)
func _stop(b: Moto) -> void:
	_key(KEY_S, true)
	var t := Time.get_ticks_msec()
	while b.sim.v > 0.05 and Time.get_ticks_msec() - t < 6000: await get_tree().physics_frame
	_key(KEY_S, false); await _secs(0.3)

func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new(); e.keycode = k; e.physical_keycode = k; e.pressed = down
	Input.parse_input_event(e)

func _tap(k: Key) -> void:
	_key(k, true); await get_tree().physics_frame; await get_tree().physics_frame; _key(k, false)
	await get_tree().physics_frame

func _put(at: Vector3, face: Vector3) -> void:
	pl.global_position = at; pl.velocity = Vector3.ZERO   # tp-guard: test
	var f: Vector3 = face - at; pl._yaw = atan2(-f.x, -f.z); pl._pitch = -0.35; pl._apply_look()
	await get_tree().physics_frame

## a box swept along the road ahead of a bike: the first thing in the way (m), INF if clear for `d`
func _clear_ahead(b: Moto, d: float) -> float:
	var sp: PhysicsDirectSpaceState3D = b.get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new(); var bx := BoxShape3D.new(); bx.size = Vector3(0.6, 0.8, 0.6); q.shape = bx
	q.collision_mask = Layers.WORLD | Layers.SKY_CAR; q.exclude = [b.get_rid()]
	q.transform = Transform3D(b.level_xf().basis, b.level_xf() * Vector3(0, 0.7, -float(b.dims.len) * 0.5 - 0.4))
	q.motion = b.sim.fwd() * d
	var r := sp.cast_motion(q)
	return INF if r[0] >= 1.0 else r[0] * d

func _scan() -> void:
	var b0: Moto = Motos.bikes.get("moto_moped")
	var city: Node3D = net.world.get_node("City")
	var base: Vector3 = b0.sim.pos
	var res := []
	for dx in range(-40, 41, 4):
		for dz in range(-40, 41, 4):
			var p := base + Vector3(dx, 0, dz)
			var sp: PhysicsDirectSpaceState3D = b0.get_world_3d().direct_space_state
			var h := sp.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, 3, 0), p + Vector3(0, -2, 0), Layers.WORLD))
			if h.is_empty() or absf(float(h.position.y) - base.y) > 0.25: continue
			p.y = h.position.y
			for i in 8:
				b0.sim.pos = p; b0.sim.yaw = i * TAU / 8.0; b0.global_transform = b0.level_xf()
				await get_tree().physics_frame
				var c1 := _clear_ahead(b0, 90.0)
				b0.sim.yaw += PI; b0.global_transform = b0.level_xf()
				await get_tree().physics_frame
				var c2 := _clear_ahead(b0, 25.0)
				var cl: float = 90.0 if c1 == INF else c1
				if c2 == INF and cl >= 50.0: res.append([cl, city.to_local(p).snapped(Vector3.ONE * 0.1), i * 45])
	res.sort_custom(func(a, c): return a[0] > c[0])
	for r in res.slice(0, 12): info.append("SCAN clear %.0f m at city-local %s yaw %d°" % [r[0], r[1], r[2]])

func _body() -> void:
	if OS.get_environment("MOTO_SCAN") != "": await _scan(); return
	# D1
	var kinds := {}
	for id in Motos.bikes:
		var b: Moto = Motos.bikes[id]
		kinds[b.kind] = true
		var sp: PhysicsDirectSpaceState3D = b.get_world_3d().direct_space_state
		var gap := INF   # [CLASS GUARD] (fix9cpark) the LOWEST rest over the surface under the middle + both wheel ends: a bike parked INTO a
		for f in [0.0, 0.4, -0.4]:   # kerb/sidewalk (the 9C row sat −0.10 m in it) climbs or noses down when ridden; must be 0..0.3 m
			var at: Vector3 = b.sim.pos + b.sim.fwd() * float(b.dims.len) * f
			var hit := sp.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.5, 0), at + Vector3(0, -1.0, 0), Layers.WORLD))
			gap = minf(gap, (b.sim.pos.y - float(hit.position.y)) if not hit.is_empty() else INF)
		var ahead := _clear_ahead(b, 20.0)
		info.append("%s (%s) at %s yaw %.0f°: %.2f m over the road, clear ahead %s" % [id, b.kind, b.sim.pos.snapped(Vector3.ONE * 0.01), rad_to_deg(b.sim.yaw), gap, "≥ 20 m" if ahead == INF else "%.1f m" % ahead])
		T["D1 %s rests on the road (0 ≤ %.2f m ≤ 0.3, both wheels) with ≥ 20 m clear ahead (%s)" % [id, gap, "clear" if ahead == INF else "%.1f m" % ahead]] = gap >= 0.0 and gap <= 0.3 and ahead == INF
	var b0: Moto = Motos.bikes.get("moto_sport")
	if b0:
		var y_keep: float = b0.sim.yaw; var row := []
		for i in 12:
			b0.sim.yaw = i * TAU / 12.0; b0.global_transform = b0.level_xf()
			await get_tree().physics_frame
			var c := _clear_ahead(b0, 60.0)
			row.append("%d°:%s" % [i * 30, "60+" if c == INF else "%.0f" % c])
		b0.sim.yaw = y_keep; b0.global_transform = b0.level_xf()
		info.append("clear road from the sport bike by yaw (world): " + " ".join(row))
	T["D1 one bike of each type parked (%s; %d types in MotoSim.SPECS)" % [",".join(kinds.keys()), MotoSim.SPECS.size()]] = kinds.size() == MotoSim.SPECS.size() and MotoSim.SPECS.keys().all(func(q): return kinds.has(q))
	var b: Moto = Motos.bikes.get("moto_sport")
	if b == null: T["D0 the sport bike exists"] = false; return
	# D8 (before anyone rides): at rest
	var x0: Vector3 = b.sim.pos
	var yaw0: float = b.sim.yaw                                       # (fix9cbike) the parked heading: the street's 60+ m clear run
	# D2
	var beside: Vector3 = b.level_xf() * Vector3(-1.1, 0.05, 0.1)
	await _put(beside, b.seat_xf().origin)
	await _secs(0.5)
	await _tap(KEY_X)                                                  # (int9a) X is SIT now, never a mount
	await _secs(0.5)
	T["D2x [CLASS GUARD] X looking at a parked bike does NOT get on it (riding %s) — E is the one interact key" % [Motos.riding != null]] = Motos.riding == null
	if pl._sit != null: await _tap(KEY_X); await _secs(0.5)          # (it may have sat on a bench nearby: stand up again)
	await _put(beside, b.seat_xf().origin)
	await _secs(0.3)
	await _tap(KEY_E)
	await _secs(0.5)
	var on: bool = Motos.riding == b
	var seated: bool = pl._sit != null and pl.own_body != null and pl.own_body.seat != null
	T["D2 E looking at the bike = on it (riding %s, seated %s, E-again armed %s)" % [on, seated, Interact.riding()]] = on and seated and Interact.riding()
	if not on: return
	# D8 at rest with A held 5 s (the rider is on, stopped)
	_key(KEY_A, true); await _secs(3.0); _key(KEY_A, false)
	T["D8 stopped, A held 3 s: upright (lean %.1f°), not moving (%.2f m)" % [rad_to_deg(b.sim.lean), b.sim.pos.distance_to(x0)]] = absf(b.sim.lean) < 0.02 and b.sim.pos.distance_to(x0) < 0.3
	# D3 throttle 5 s
	var worst := 0.0; var gmax := 0; var vmax := 0.0; var rollmax := 0.0
	var t0 := Time.get_ticks_msec(); var tg := 0.0                    # (int9c) 5 s of BIKE time (physics ticks), not wall time
	_key(KEY_W, true)
	var start: Vector3 = b.sim.pos
	while tg < 5.0:
		await get_tree().physics_frame; tg += get_physics_process_delta_time()
		worst = maxf(worst, pl._cam.global_position.distance_to(b.head_point()))
		gmax = maxi(gmax, b.sim.gear); vmax = maxf(vmax, b.sim.v)
		rollmax = maxf(rollmax, absf(pl._cam.global_transform.basis.x.y))
		_feather(b)
		var stop_d: float = b.sim.v * b.sim.v / (2.0 * 8.0) + b.sim.v * 0.4 + 6.0
		if _clear_ahead(b, stop_d) != INF: break                          # (the road runs out: stop the pull while it can still stop)
	_key(KEY_W, false); _key(KEY_SPACE, false)
	var pulled: float = b.sim.pos.distance_to(start)
	info.append("throttle: %.1f s, %.1f m, top %.1f m/s (%.0f mph), gear %d, dash '%s', eye off the bike ≤ %.2f m" % [(Time.get_ticks_msec() - t0) / 1000.0, pulled, vmax, vmax * 2.237, gmax, b._dash.text.replace("\n", " / "), worst])
	T["D3 W pulls the sport bike (top %.1f m/s ≥ 25 in the run the street allows; gear %d — a litre bike's 1st runs to ~85 mph, the shifts are unit M11)" % [vmax, gmax]] = vmax >= 25.0
	T["D3 my eye rides on the bike every tick (≤ %.2f m ≤ 0.05 from its head point)" % worst] = worst <= 0.05
	T["D3 the dash shows MPH + gear + RPM ('%s')" % b._dash.text.replace("\n", " / ")] = "MPH" in b._dash.text and "RPM" in b._dash.text
	# D5 brake
	_key(KEY_S, true)
	var tb := Time.get_ticks_msec(); var v_b: float = b.sim.v
	while b.sim.v > 0.05 and Time.get_ticks_msec() - tb < 8000:
		await get_tree().physics_frame
		_key(KEY_S, b.sim.stoppie < deg_to_rad(5.0))                     # (motobody) … and off the lever as the rear goes light
	_key(KEY_S, false)
	var tb_s: float = (Time.get_ticks_msec() - tb) / 1000.0
	T["D5 S brakes it from %.1f m/s to a stop in %.1f s (≤ 6, and ≥ the physics: %.1f s at 1.2 g), still on it (fallen %s %s)" % [v_b, tb_s, v_b / 11.8, b.sim.fallen, b.sim.fall_why]] = b.sim.v <= 0.05 and tb_s <= 6.0 and tb_s >= v_b / 11.8 * 0.9 and not b.sim.fallen and Motos.riding == b
	# D4 lean-turn both ways at ~10 m/s (a short pull, then A / D)
	for dk in [[KEY_D, -1.0, "D (right)"], [KEY_A, 1.0, "A (left)"]]:
		# (fix9cbike, inbox 16:07: test moto red on main) each turn from the PARKED spot down its clear street: after D3 + D5 the bike sat
		# ~70 m along a 60 m clear run, so the two pulls + turns ran it off the road into the subway line (motolaunch: impact, LineSolid)
		# and D6 then found the rider already thrown
		b.place(Transform3D(Basis(Vector3.UP, yaw0), x0)); await get_tree().physics_frame
		var y0: float = b.sim.yaw
		_key(KEY_W, true)
		var tt := Time.get_ticks_msec(); var pp := 0.0
		while b.sim.v < 9.0 and Time.get_ticks_msec() - tt < 4000:
			await get_tree().physics_frame
			_feather(b); pp = maxf(pp, b.sim.pitch)
		_key(KEY_W, false); _key(KEY_SPACE, false); _key(dk[0], true)
		var tl := Time.get_ticks_msec(); var lean_pk := 0.0
		while Time.get_ticks_msec() - tl < 1500:
			await get_tree().physics_frame
			lean_pk = maxf(lean_pk, absf(b.sim.lean)); rollmax = maxf(rollmax, absf(pl._cam.global_transform.basis.x.y))
			_key(dk[0], absf(b.sim.lean) < deg_to_rad(30.0))         # (int9c) nice to the lean key too: a full 1.5 s hold at 9 m/s leant 44° (≈ 1 g) and LOWSIDED
		_key(dk[0], false)
		# (fix9cbike) stand it up before the brakes, like a rider: S (0.8 front) at the turn's 44° lean threw it ("looped out" as it
		# tumbled) — the same physics as xr/moto X4
		var tu := Time.get_ticks_msec()
		while absf(b.sim.lean) > deg_to_rad(10.0) and Time.get_ticks_msec() - tu < 2500: await get_tree().physics_frame
		var dy: float = angle_difference(y0, b.sim.yaw)
		# (int9c) …and I'm still ON it: a riderless bike falling over also "leans" and swings its yaw (a false pass after a loop-out)
		T["D4 %s turns that way (yaw %+.0f°, lean peak %.0f°; still riding %s; pull pitch peak %.0f°, gear %d)" % [dk[2], rad_to_deg(dy), rad_to_deg(lean_pk), Motos.riding == b, rad_to_deg(pp), b.sim.gear]] = signf(dy) == dk[1] and absf(dy) > deg_to_rad(10.0) and lean_pk > deg_to_rad(10.0) and Motos.riding == b
		await _stop(b)
	T["D4 the VIEW never rolls with the bike (camera right-vector tilt ≤ %.3f ≤ 0.01)" % rollmax] = rollmax <= 0.01
	# D6 off
	# (fix9cpark) from the PARKED spot, at rest: D4's 9 m/s turns (r ≈ 11 m) run it up the 11 m street's kerb, and it rolled back off
	# it at 0.6–1.7 m/s, which _stop (forward v only) never caught — a real bike let go rolling backwards rolls on too (traced 1126)
	b.place(Transform3D(Basis(Vector3.UP, yaw0), x0)); await _secs(0.5)
	var at_off: Vector3 = b.sim.pos
	var pose_off := "lean %.1f° pitch %.1f° v %.2f" % [rad_to_deg(b.sim.lean), rad_to_deg(b.sim.draw_pitch()) if b.sim is MotoBody else 0.0, b.sim.v]   # (int9c) the riderless body sleeps only if upright + still (MotoBody.let_go)
	await _tap(KEY_E)                                                  # (int9a) E again = get off (X still does too)
	await _secs(1.0)
	var off: bool = Motos.riding == null and pl._sit == null and not Interact.riding()
	var d_side: float = Vector2(pl.global_position.x - at_off.x, pl.global_position.z - at_off.z).length()
	T["D6 E again = off (riding %s), standing beside it (%.2f m from it), collisions back (layer %d), the bike stays (moved %.2f m; at the E: %s)" % [not off, d_side, pl.collision_layer, b.sim.pos.distance_to(at_off), pose_off]] = off and d_side < 2.0 and pl.collision_layer != 0 and b.sim.pos.distance_to(at_off) < 0.05
	# D7 tunnelling: aim the sport bike at the nearest building wall (a ray around it), 55 m/s, drive it there (no rider)
	# (moto9c) from its PARKED spot: where D4's turns leave it depends on the steering model (C1/C2 made the 20 mph turn direct), not
	# on tunnelling — the wall search must not depend on that
	b.place(Transform3D(Basis(), x0)); await get_tree().physics_frame
	var sp: PhysicsDirectSpaceState3D = b.get_world_3d().direct_space_state
	var best := INF; var aim := Vector3.ZERO; var hitp := Vector3.ZERO
	for i in 36:
		var dir := Vector3(sin(i * TAU / 36.0), 0, cos(i * TAU / 36.0))
		var q := PhysicsRayQueryParameters3D.create(b.sim.pos + Vector3(0, 0.6, 0), b.sim.pos + Vector3(0, 0.6, 0) + dir * 80.0, Layers.WORLD)
		var h := sp.intersect_ray(q)
		if h.is_empty() or absf(h.normal.y) > 0.3: continue
		if -dir.dot(h.normal) < 0.8: continue                          # (moto9c) a face we hit HEAD-ON (a glancing one is a scrape, not D7)
		var dd: float = (h.position - b.sim.pos).length()
		if dd > 25.0 and dd < best: best = dd; aim = dir; hitp = h.position
	if best == INF: T["D7 a building wall 25–80 m from the bike to aim at"] = false; return
	b.sim.yaw = atan2(-aim.x, -aim.z); b.sim.v = 55.0; b.sim.gear = 6; b.sim.fallen = false
	var tunnel := false; var crash := false; var ticks := 0
	while ticks < 300 and not b.sim.fallen:
		b.drive(1.0 / 90.0, {"throttle": 1.0})
		await get_tree().physics_frame                                  # (motonet) the engine bike is a Jolt body: it moves only when physics steps
		ticks += 1
		var past: float = (b.sim.pos - hitp).dot(aim)
		if past > 0.05: tunnel = true
	crash = b.sim.fallen
	var stop_gap: float = (hitp - b.sim.pos).dot(aim)
	info.append("tunnel: wall %.1f m away, hit after %d ticks, the bike's centre stopped %.2f m short of the wall face (%s)" % [best, ticks, stop_gap, b.sim.fall_why])
	T["D7 at 55 m/s into a building: never past its wall face (tunnelled %s; stopped %.2f m short) and it CRASHES (%s)" % [tunnel, stop_gap, b.sim.fall_why]] = not tunnel and crash and stop_gap > 0.0
	b.place(Transform3D(Basis(Vector3.UP, 0.0), x0))
	# D9 a CRASH with me on it throws me off (forward + up), the bike lies on its side
	var b2: Moto = Motos.bikes.get("moto_street")
	await _put(b2.level_xf() * Vector3(-1.1, 0.05, 0.1), b2.seat_xf().origin)
	await _secs(0.3)
	var it9: Dictionary = pl.interact_target()
	info.append("D9 E target before the tap: %s %s (dist %s) · street seat %s · me %s" % [it9.get("kind", "-"), it9.get("label", ""), it9.get("dist", "-"), b2.seat_xf().origin.snapped(Vector3.ONE * 0.01), pl.global_position.snapped(Vector3.ONE * 0.01)])
	for bb in Motos.bikes.values(): info.append("  bike %s at %s rider %d" % [bb.bike_id, bb.sim.pos.snapped(Vector3.ONE * 0.01), bb.rider])
	await _tap(KEY_E); await _secs(0.4)
	if Motos.riding != b2: T["D9 on the street bike for the crash"] = false; return
	b2.sim.v = 15.0; b2.sim.fall("test: hit a wall at 15 m/s")
	for _i in 30:                                                      # (motonet) wait for the OUTCOME: the engine bike really falls (≤ 3 s)
		await _secs(0.1)
		if absf(b2.sim.lean) > deg_to_rad(60.0): break
	var fl: Vector3 = Motos.last_fling
	T["D9 a crash at 15 m/s throws me off (riding %s, flung %s m/s ⇒ forward %.1f, up %.1f) and the bike lies on its side (%.0f°)" % [Motos.riding != null, fl.snapped(Vector3.ONE * 0.1), Vector2(fl.x, fl.z).length(), fl.y, rad_to_deg(b2.sim.lean)]] = Motos.riding == null and not Interact.riding() and Vector2(fl.x, fl.z).length() >= 5.0 and fl.y > 2.0 and absf(rad_to_deg(b2.sim.lean)) > 60.0
	await _secs(2.0)
	# D10 (bikes9cimp) a FLYING bike through the real game loop (desktop keys, the swept move, the ground ray)
	var fb: Moto = Motos.bikes.get("moto_alet")
	var park0: Transform3D = fb.level_xf()
	await _put(fb.level_xf() * Vector3(-1.1, 0.05, 0.1), fb.seat_xf().origin); await _secs(0.3)
	await _tap(KEY_E); await _secs(0.4)
	if Motos.riding != fb: T["D10 on the Alet hoverbike (E)"] = false; return
	var fy0: float = fb.sim.pos.y
	_key(KEY_SPACE, true); await _secs(2.0); _key(KEY_SPACE, false); await _secs(1.0)
	var climbed: float = fb.sim.pos.y - fy0; var fv: float = fb.sim.v
	await _tap(KEY_R); var held: float = fb.sim.pos.y
	var fworst := 0.0
	for _i in 50:
		await _secs(0.1); fworst = maxf(fworst, absf(fb.sim.pos.y - held))
	T["D10 Alet: Space climbs %.1f m with no forward speed (%.2f m/s); R holds %.1f m: worst %.3f m over 5 s (≤ 0.3), holding %s" % [climbed, fv, held, fworst, fb.sim.holding]] = climbed > 2.0 and absf(fv) < 0.5 and fb.sim.holding and fworst <= 0.3
	_key(KEY_C, true); await _secs(1.0); _key(KEY_C, false)
	T["D10 Alet: C (down) releases the hold and descends (holding %s, %.1f → %.1f m)" % [fb.sim.holding, held, fb.sim.pos.y]] = not fb.sim.holding and fb.sim.pos.y < held - 0.5
	await _tap(KEY_E); await _secs(0.5)
	# into the wall D7 found, hovering 2 m up, 4 m out, full throttle 3 s: stops at the face, no launch
	fb.place(Transform3D(Basis(Vector3.UP, atan2(-aim.x, -aim.z)), Vector3(hitp.x, x0.y, hitp.z) - aim * 4.0)); fb.sim.pos.y += 2.0
	var fy1: float = fb.sim.pos.y; var vy_max := 0.0; var fpast := false
	for _i in 270:
		fb.drive(1.0 / 90.0, {"throttle": 1.0}); await get_tree().physics_frame
		vy_max = maxf(vy_max, fb.sim.vy); fpast = fpast or (fb.sim.pos - hitp).dot(aim) > 0.05
	T["D10 Alet hovering into a wall at full throttle: not past its face (%s), never launched (max up %.2f m/s ≤ 2, height %+.2f m ≤ +0.3)" % [fpast, vy_max, fb.sim.pos.y - fy1]] = not fpast and vy_max <= 2.0 and fb.sim.pos.y - fy1 <= 0.3   # (sliding DOWN a slanted face is no launch)
	fb.place(park0)

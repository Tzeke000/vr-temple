extends Node
## THE RIVER scene test (water-1105, docket W9) — through Net's self test: an offline desktop client in the real world,
## --nettest=river (harness river.py runs it under Xvfb on the real renderer). Prints "[river] PASS|FAIL <name>" +
## "[river] info …". Optional --river-shots=DIR: stills (bank view, a thing under the surface seen from above, under water).
## The REAL desktop player (player_flat.gd + swim.gd) and REAL props (water bar's wood block + steel ball) in Lumen's river.
var net
var T := {}
var info := []
var rv
var pl

func _f(n: int) -> void:
	for i in n: await get_tree().physics_frame

func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new(); e.keycode = k; e.physical_keycode = k; e.pressed = down
	Input.parse_input_event(e)

func _eye() -> float: return pl._cam.global_position.y

func _look(dir: Vector3, pitch := 0.0) -> void:
	pl._yaw = atan2(-dir.x, -dir.z); pl._pitch = pitch; pl._apply_look()

func _put(local: Vector3, v := Vector3.ZERO) -> void:
	pl.global_position = rv.to_global(local); pl.velocity = v
	pl.swim.active = false; pl.swim.dive = 0.0

func run(n, _which: String) -> void:
	net = n
	var w: Node3D = net.world
	await get_tree().create_timer(1.0).timeout
	var city = w.get_node_or_null("City")
	var big = city.get("big") if city else null
	for i in 900:
		if big and big.built: break
		await get_tree().process_frame; big = city.get("big") if city else null
	if city and city.has_method("_lod_apply"): city._lod_apply(true); city.set("_lod_t", 1e12)
	rv = big.get("river") if big else null
	pl = w.player
	if net.arg("river-cost") != "" and rv:                    # (diagnosis) GPU ms: view × shader variant, nothing else
		await _cost_matrix(); for line in info: print("[river] info ", line)
		return
	T["R0 the river is a water body (river.gd) in Lumen"] = rv != null and rv.is_in_group("water_body") and rv.has_method("water_info")
	if not T.values()[0]:
		# what the old river was: an opaque box (kit "water" material) over a bed you sink to
		for k in T: print("[river] %s %s" % ["PASS" if T[k] else "FAIL", k])
		print("[river] FAIL R1 the surface is see-through (no river.gd: the old flat opaque sheet)")
		print("[river] FAIL P1 a player in the deep water floats (no river.gd)")
		return
	# ---- R1 the surface: transparent tiles with the river shader, near (waves) + far (flat) LODs
	var tiles := []
	for m in rv.find_children("RiverSurface*", "MeshInstance3D", false, false): tiles.append(m)
	var sm: Material = tiles[0].material_override if not tiles.is_empty() else null
	var code: String = (sm as ShaderMaterial).shader.code if sm is ShaderMaterial else ""
	T["R1 the surface is see-through moving water: %d tiles, blended shader with Gerstner waves + flow-map normals + foam + ripple rings, no screen-texture read"
		% tiles.size()] = tiles.size() >= 10 and "blend_mix" in code and "ALPHA" in code and "wphase" in code and "flow_t" in code \
		and "rings" in code and "foam" in code and not "screen_texture" in code and not "depth_texture" in code
	# (fix6alive-1115) only kit-"water" instances INSIDE the river's own footprint count: 5B's Town Hall reflecting pool
	# (city_tallcore.gd) legitimately reuses that material and made R1b a false positive on 5B + 6A
	var sheets := _old_sheets(big, rv)
	T["R1b the old opaque water sheet is gone (kit water inside the river's footprint: %d; elsewhere, e.g. the Town Hall pool: %d)"
		% [sheets[0], sheets[1]]] = sheets[0] == 0
	# guard: the detector still SEES an old sheet — plant one kit-water box at the river's centre, it must count; then remove it
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = BoxMesh.new(); mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D())
	var fake := MultiMeshInstance3D.new(); fake.multimesh = mm
	var fm := StandardMaterial3D.new(); fm.albedo_color = Color(0.05, 0.09, 0.12); fake.material_override = fm
	big.add_child(fake); fake.global_position = rv.to_global(Vector3(0.0, rv.water_y, 0.0))
	var planted := _old_sheets(big, rv)
	fake.queue_free()
	T["R1c the R1b detector catches an old sheet planted in the channel (%d) and not the Town Hall pool" % planted[0]] = planted[0] == sheets[0] + 1
	# ---- R2 the bed: the colliders are where river.gd thinks (its depth/foam/swim maths) — a channel you can swim in
	var space := w.get_world_3d().direct_space_state
	var worst := 0.0; var maxd := 0.0
	for lz in [-39.0, -37.0, -35.0, -30.0, -25.0, -20.0, -10.0, 0.0, 12.0, 22.0, 26.0, 31.0, 36.0, 38.5]:
		var top: Vector3 = rv.to_global(Vector3(-50.0, rv.water_y + 2.0, lz))
		var q := PhysicsRayQueryParameters3D.create(top, top + Vector3.DOWN * 12.0, Layers.WORLD)
		var h := space.intersect_ray(q)
		if h.is_empty(): worst = 99.0; continue
		worst = maxf(worst, absf((h.position as Vector3).y - rv.bed_y_at(top)))
		maxd = maxf(maxd, rv.surface_y() - (h.position as Vector3).y)
	T["R2 the bed colliders match the river's profile (worst %.3f m) and the channel is %.1f m deep (≥ 2.5: swim)" % [worst, maxd]] = worst < 0.12 and maxd >= 2.5
	# ---- P1 jump into the channel: float, eyes just above the surface
	var surf: float = rv.surface_y()
	var bs0: int = rv.body_splashes
	_put(Vector3(-120.0, rv.water_y + 0.4, 0.0), Vector3(0, -3.0, 0))
	_look(rv.global_basis.x)
	var low := 99.0
	for i in 540:
		await get_tree().physics_frame
		low = minf(low, _eye() - surf)
	var ws: float = rv.surface_y_at(pl._cam.global_position)
	var e1 := _eye() - ws
	T["P1 jumped into the deep water I FLOAT: eyes %.2f m above the surface after 6 s (lowest %.2f under it), swimming=%s, feet %.1f m over the bed"
		% [e1, -low, pl.swim.active, pl.global_position.y - rv.bed_y_at(pl.global_position)]] = pl.swim.active and e1 > -0.05 and e1 < 0.35 and low > -1.6 \
		and pl.global_position.y - rv.bed_y_at(pl.global_position) > 0.5
	var bs1: int = rv.body_splashes
	# ---- P2 the current carries me downstream
	var x0: float = rv.to_local(pl.global_position).x
	await _f(450)
	var dx: float = rv.to_local(pl.global_position).x - x0
	T["P2 the current carries a floating swimmer downstream: %.1f m in 5 s (current %.2f m/s)" % [dx, rv.U_MAX]] = dx > 0.5 * rv.U_MAX * 5.0
	# ---- K1 my swimming leaves ripple rings on the surface (a wake)
	var nowc := fmod(rv.clock(), 1000.0); var fresh := 0
	for r in rv._rings: if (r as Vector4).w > 0.0 and fmod(nowc - (r as Vector4).z + 1000.0, 1000.0) < 3.0: fresh += 1
	T["K1 a swimmer leaves ripple rings (a wake): %d live rings" % fresh] = fresh >= 3
	# ---- P3 dive (C) under the surface → the camera's underwater fog; let go → back up
	_key(KEY_C, true)
	var deepest := 99.0; var fogged := false
	for i in 160:
		await get_tree().physics_frame; await get_tree().process_frame
		deepest = minf(deepest, _eye() - surf)
		var env: Environment = pl._cam.environment
		if rv.underwater and env != null and env.fog_enabled and env.fog_density > 0.1: fogged = true
	_key(KEY_C, false)
	T["P3 holding C dives: eyes %.2f m under the surface" % -deepest] = deepest < -0.6
	if net.arg("river-shots") != "": await _shot("under_water", null)
	T["U1 under the surface the camera sees through teal water fog (its own Environment)"] = fogged
	await _f(540)
	await get_tree().process_frame
	var e3: float = _eye() - rv.surface_y_at(pl._cam.global_position)
	T["P4 let go: I float back up (eyes %.2f m above the surface 6 s later) and the fog is off the camera (%s)" % [e3, pl._cam.environment]] = \
		e3 > -0.1 and e3 < 0.4 and pl._cam.environment == null and not rv.underwater
	# ---- P5 swim to the side (W toward the bank) and WALK OUT up the sloped bank
	var bank_dir: Vector3 = -rv.global_basis.z                    # toward local −Z (the city side of the river)
	_look(bank_dir)
	_key(KEY_W, true)
	var out_t := -1.0; var t0 := Time.get_ticks_msec()
	for i in 90 * 60:
		await get_tree().physics_frame
		var fl: Vector3 = rv.to_local(pl.global_position)
		if i % 450 == 0: info.append("P5 t=%.0fs local %s swim %s floor %s eyes %.2f over the water, vel %s" % [i / 90.0, fl.snappedf(0.01), pl.swim.active, pl.is_on_floor(), _eye() - surf, pl.velocity.snappedf(0.01)])
		if not pl.swim.active and pl.is_on_floor() and pl.global_position.y > surf + 0.4 and absf(fl.z) > rv.half_z - 2.5: out_t = (Time.get_ticks_msec() - t0) / 1000.0; break
	_key(KEY_W, false)
	var fend: Vector3 = rv.to_local(pl.global_position)
	T["P5 swimming at the bank I touch bottom, stand up and walk out onto dry ground (out after %.1f s, feet %.2f m above the water)"
		% [out_t, pl.global_position.y - surf]] = out_t > 0.0 and pl.global_position.y > surf + 0.4
	# ---- (splash2-1107) S0 then turn round and WADE back in, slowly, down the bank
	_look(-bank_dir)
	_key(KEY_W, true); await _f(540); _key(KEY_W, false)
	var wz: Vector3 = rv.to_local(pl.global_position)
	T["S0 jumping in (P1) splashed (%d body splash); swimming, diving, surfacing, walking OUT and WADING back in (to %.1f m deep) splashed nothing more (%d)"
		% [bs1 - bs0, rv.depth_local(wz.z), rv.body_splashes - bs1]] = bs1 - bs0 == 1 and rv.body_splashes == bs1 and rv.depth_local(wz.z) > 0.4
	# ---- P6 wading on the shelf is slower than walking
	T["P6 wading thigh-deep slows walking (×%.2f at 0.9 m)" % _wade_at(0.9)] = _wade_at(0.9) < 0.95 and _wade_at(0.0) == 1.0
	# ---- S1–S5 (splash2-1107, Zeke 11-07 "SPLASHES for ITEMS"): a THROWN prop splashes, a gentle set-down doesn't, a body
	# cannonball is a BIG splash; all from the pooled splash_fx.gd (no new nodes), and no hitch on the first one
	await _splashes()
	# ---- B1/B2 props in the river: a wood block floats and drifts, a steel ball sinks (whoever simulates them: offline = me)
	var wood = Props._props.get("float_wood_block"); var steel = Props._props.get("float_steel_ball")
	if wood and steel:
		pl.global_position = rv.to_global(Vector3(0.0, rv.water_y + 1.0, -rv.half_z - 3.0))     # me on the bank, watching
		for pr in [[wood, Vector3(-60.0, rv.water_y + 0.6, -8.0)], [steel, Vector3(-58.0, rv.water_y + 0.6, -8.0)]]:
			var p = pr[0]
			if p.freeze and not p.fixed: p.freeze = false; p.docked = false
			p.global_position = rv.to_global(pr[1]); p.linear_velocity = Vector3.ZERO; p.angular_velocity = Vector3.ZERO; p.sleeping = false
			Impacts.forget(p.prop_id); Impacts.wake(p)
		var wx0: float = rv.to_local(wood.global_position).x
		await _f(720)
		var wl: Vector3 = rv.to_local(wood.global_position)
		var wsurf: float = rv.water_y + rv.wave_h(wl.x, wl.z, rv.clock())
		var sl: Vector3 = rv.to_local(steel.global_position)
		T["B1 a wooden block dropped in the river FLOATS (%.2f m from the surface) and drifts downstream %.1f m in 8 s" % [wl.y - wsurf, wl.x - wx0]] = \
			absf(wl.y - wsurf) < 0.12 and wl.x - wx0 > 1.0
		T["B2 a steel ball sinks to the bed (%.2f m above it)" % (sl.y - rv.bed_y(sl.z))] = sl.y - rv.bed_y(sl.z) < 0.3
	else:
		T["B1 the water bar's wood block + steel ball exist"] = false
	# ---- shots + the surface's render cost (A/B: river shown vs hidden, same view)
	if net.arg("river-shots") != "":
		await _shot("bank", [rv.to_global(Vector3(-30.0, rv.water_y + 2.2, -rv.half_z - 2.0)), rv.to_global(Vector3(-10.0, rv.water_y, -10.0))])
		var dm = Props._props.get("float_wood_block")
		if dm:                                                    # a thing ~0.4 m under the surface, seen from above: visible?
			dm.freeze = true; dm.global_position = rv.to_global(Vector3(-20.0, rv.water_y - 0.4, 0.0))
			await _shot("under_surface", [rv.to_global(Vector3(-20.0, rv.water_y + 1.6, 1.8)), dm.global_position])
			dm.freeze = false
		await _shot("bridge", [rv.to_global(Vector3(40.0, rv.water_y + 22.0, -30.0)), rv.to_global(Vector3(75.0, rv.water_y, 0.0))])
	await _see_under()
	await _cost()
	for line in info: print("[river] info ", line)
	for k in T: print("[river] %s %s" % ["PASS" if T[k] else "FAIL", k])

func _splashes() -> void:
	var FX = load("res://scripts/splash_fx.gd")
	var wood = Props._props.get("float_wood_block")
	if wood == null: T["S1 the water bar's wood block exists (to throw)"] = false; return
	var shots: bool = net.arg("river-shots") != ""
	pl.global_position = rv.to_global(Vector3(-5.0, rv.water_y + 1.0, -rv.half_z - 3.0)); pl.velocity = Vector3.ZERO   # me on the bank
	pl.swim.active = false
	await _f(30)
	var h = FX.holder()
	var kids0: int = h.get_child_count() if h else -1
	var at: Vector3 = rv.to_global(Vector3(-5.0, rv.water_y, -rv.half_z + 16.0))
	if _cam_t == null: _cam_t = Camera3D.new(); _cam_t.far = 600.0; add_child(_cam_t)
	_cam_t.global_position = at + rv.global_basis * Vector3(-1.5, 1.6, -4.5); _cam_t.look_at(at + Vector3(0, 0.4, 0), Vector3.UP); _cam_t.current = true
	await _f(20)
	# S1 throw the wood block in: 1.2 m up, 3 m/s along + 3 m/s down (~6 m/s at the surface)
	if wood.freeze and not wood.fixed: wood.freeze = false; wood.docked = false
	var n0: int = rv.obj_splashes; var worst := 0.0
	wood.global_position = at + Vector3(-0.9, 1.2, 0); wood.linear_velocity = rv.global_basis * Vector3(3.0, 0, 0) + Vector3(0, -3.0, 0)
	wood.angular_velocity = Vector3(1, 2, 0); wood.sleeping = false; Impacts.forget(wood.prop_id); Impacts.wake(wood)
	var hit_f := -1; var nfr := 0
	for i in 120:
		await get_tree().process_frame
		if rv.obj_splashes > n0:
			hit_f = i
			var t_prev := Time.get_ticks_usec(); var t_hit := t_prev; nfr = 0
			var grabbed := not shots
			while t_prev - t_hit < 300000:                    # every frame of the 0.3 s after it (the still's own frame isn't timed)
				await get_tree().process_frame
				var tn := Time.get_ticks_usec(); worst = maxf(worst, (tn - t_prev) / 1000.0); t_prev = tn; nfr += 1
				if not grabbed and tn - t_hit > 120000:      # the still at ~0.12 s: the spray at its height
					grabbed = true; await _grab("splash_throw", 0.0); t_prev = Time.get_ticks_usec()
			break
	var lx: Dictionary = rv.last_xsplash
	var live: int = h.live() if h else 0
	T["S1 a wooden block THROWN into the river splashes (%d; %.1f m/s in, k %.2f, big %s) — %d pooled systems drawn"
		% [rv.obj_splashes - n0, float(lx.get("speed", 0.0)), float(lx.get("k", 0.0)), lx.get("big"), live]] = rv.obj_splashes - n0 == 1 and str(lx.get("key")) == str(wood.get_instance_id()) and live >= 1
	T["S2 no hitch on the splash: worst frame %.1f ms over the %d frames (0.3 s) after it (the pool is prewarmed)" % [worst, nfr]] = hit_f >= 0 and worst < 120.0
	# S3 SET it down gently: lifted 3 cm over the surface, let go
	await _f(60)
	var wl: Vector3 = rv.to_local(wood.global_position)
	var n1: int = rv.obj_splashes
	wood.global_position = rv.to_global(Vector3(wl.x, rv.surf_local(wl, rv.clock()) + 0.03 + 0.5 * pow(rv._outer_volume(wood), 1.0 / 3.0), wl.z))
	wood.linear_velocity = Vector3.ZERO; wood.angular_velocity = Vector3.ZERO; wood.sleeping = false; Impacts.wake(wood)
	await _f(150)
	T["S3 the same block SET DOWN gently on the water: no splash (%d)" % (rv.obj_splashes - n1)] = rv.obj_splashes == n1
	# S4 a CANNONBALL: me off a 2.5 m height into the channel
	var jat: Vector3 = rv.to_global(Vector3(-5.0, rv.water_y, -rv.half_z + 20.0))
	_cam_t.global_position = jat + rv.global_basis * Vector3(-2.0, 1.7, -6.0); _cam_t.look_at(jat + Vector3(0, 0.6, 0), Vector3.UP)
	await _f(10)
	var b0: int = rv.body_splashes; var big0: int = FX.thrown_big
	_put(rv.to_local(jat) + Vector3(0, 2.5, 0), Vector3(0, -1.0, 0))
	for i in 150:
		await get_tree().process_frame
		if rv.body_splashes > b0:
			if shots: await _grab("splash_cannon", 0.3)
			break
	lx = rv.last_xsplash
	T["S4 a CANNONBALL (me, 2.5 m up): a BIG body splash (%d; %.1f m/s down, k %.2f), big systems thrown %d"
		% [rv.body_splashes - b0, float(lx.get("speed", 0.0)), float(lx.get("k", 0.0)), FX.thrown_big - big0]] = rv.body_splashes - b0 == 1 and bool(lx.get("body", false)) and FX.thrown_big > big0
	# S6 a REMOTE player jumps in: their pose arrives the way the network delivers it (remote_avatar.push_pose, 30 Hz, sender
	# stamps, played back DELAY late) — my client splashes for them from the head it already has; nothing new on the wire
	var rat: Vector3 = rv.to_global(Vector3(-2.0, rv.water_y, -rv.half_z + 22.0))
	var ra = net._ensure_remote(4242, "SplashGuest")
	var rb0: int = rv.body_splashes; var rkey := ""
	var ts0 := Time.get_ticks_msec() / 1000.0; var ri := 0
	while ri < 45:                                              # 1.5 s: 2.6 m up, falling under gravity into the channel
		var tt: float = ri / 30.0
		var hy := rat.y + 1.6 + 2.6 - 0.5 * 9.8 * tt * tt
		hy = maxf(hy, rat.y - 0.1)                              # (swimming: the head stays at the surface)
		var hx := Transform3D(Basis(), Vector3(rat.x, hy, rat.z))
		ra.push_pose(ts0 + tt, hx, Transform3D(Basis(), hx.origin + Vector3(-0.25, -0.6, 0)), Transform3D(Basis(), hx.origin + Vector3(0.25, -0.6, 0)))
		ri += 1
		await get_tree().create_timer(1.0 / 30.0).timeout
		if rv.body_splashes > rb0 and rkey == "": rkey = str(rv.last_xsplash.get("key", ""))
	await _f(30)
	if rkey == "" and rv.body_splashes > rb0: rkey = str(rv.last_xsplash.get("key", ""))
	T["S6 a REMOTE player falling in (their synced pose, played back as the network delivers it): a big body splash on MY client (%d, key %s, %.1f m/s)"
		% [rv.body_splashes - rb0, rkey, float(rv.last_xsplash.get("speed", 0.0))]] = rv.body_splashes - rb0 == 1 and rkey == "body_4242"
	net._remove_remote(4242)
	# S7 a prop SOMEONE ELSE simulates (my copy frozen, following net states at 20 Hz — prop.net_set, the real playback): thrown
	# into the river it splashes on my client too
	var steel = Props._props.get("float_steel_ball")
	if steel:
		var o0: int = rv.obj_splashes; var okey := ""
		var own0 = steel.owner_peer
		steel.owner_peer = 4243                                 # (another peer simulates it: my copy plays its states back)
		steel.docked = false; steel.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC; steel.freeze = true
		var sat: Vector3 = rv.to_global(Vector3(2.0, rv.water_y, -rv.half_z + 16.0))
		var p0 := sat + Vector3(-1.5, 1.5, 0); var v0 := Vector3(2.5, 0.5, 0)
		var st0 := Time.get_ticks_msec() / 1000.0
		for si in 30:                                           # 1.5 s of states, 20 Hz
			var tt: float = si / 20.0
			var pos := p0 + v0 * tt + Vector3(0, -4.9 * tt * tt, 0); var vel := v0 + Vector3(0, -9.8 * tt, 0)
			if pos.y < sat.y - 1.0: pos.y = sat.y - 1.0; vel = Vector3.ZERO      # (sunk: the simulator's water stopped it)
			steel.net_set(Transform3D(Basis(), pos), vel, Vector3.ZERO, st0 + tt)
			await get_tree().create_timer(0.05).timeout
			if rv.obj_splashes > o0 and okey == "": okey = str(rv.last_xsplash.get("key", ""))
			if si % 10 == 0: info.append("S7 t=%.2f state %s → my copy %s (active %s)" % [tt, pos.snappedf(0.01), steel.global_position.snappedf(0.01), Impacts._active.has(steel.prop_id)])
		T["S7 a prop someone ELSE simulates (my copy follows its net states) thrown in splashes on MY client (%d, %.1f m/s, k %.2f)"
			% [rv.obj_splashes - o0, float(rv.last_xsplash.get("speed", 0.0)), float(rv.last_xsplash.get("k", 0.0))]] = rv.obj_splashes - o0 == 1 and okey == str(steel.get_instance_id())
		steel.owner_peer = own0; steel.set("_has_net_target", false); steel.freeze = false
	# S5 the pool didn't grow
	var kids1: int = h.get_child_count() if h else -2
	T["S5 the splashes made NO new nodes (pool children %d → %d)" % [kids0, kids1]] = kids0 == kids1 and kids0 > 0
	_cam_t.current = false; pl._cam.current = true

## a still `secs` from now with whatever camera is current (a splash in flight)
func _grab(name: String, secs: float) -> void:
	if secs > 0.0: await get_tree().create_timer(secs).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir: String = net.arg("river-shots")
	DirAccess.make_dir_recursive_absolute(dir)
	img.save_png(dir.path_join(name + ".png")); info.append("shot %s" % name)

func _wade_at(d: float) -> float:
	var s = load("res://scripts/swim.gd").new()
	s.update(Vector3(0, 0, 0), 1.7, true, {"surf": d, "bed": 0.0, "flow": Vector3.ZERO})
	return s.wade

var _cam_t: Camera3D
func _shot(name: String, at) -> void:
	var cam: Camera3D = pl._cam
	if at != null:
		if _cam_t == null: _cam_t = Camera3D.new(); _cam_t.far = 600.0; add_child(_cam_t)
		_cam_t.global_position = at[0]; _cam_t.look_at(at[1], Vector3.UP); _cam_t.current = true; cam = _cam_t
	var hid := []
	for cl in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if (cl as CanvasLayer).visible: (cl as CanvasLayer).visible = false; hid.append(cl)
	for i in 20: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	for cl in hid: (cl as CanvasLayer).visible = true
	var dir: String = net.arg("river-shots")
	DirAccess.make_dir_recursive_absolute(dir)
	img.save_png(dir.path_join(name + ".png"))
	info.append("shot %s" % name)
	if _cam_t: _cam_t.current = false
	pl._cam.current = true

## GPU ms of the bank view with the river surface drawn vs hidden (1280×720 desktop, V100 — a relative number)
func _cost() -> void:
	if _cam_t == null: _cam_t = Camera3D.new(); _cam_t.far = 600.0; add_child(_cam_t)
	_cam_t.global_position = rv.to_global(Vector3(-30.0, rv.water_y + 2.0, -rv.half_z - 1.0)); _cam_t.look_at(rv.to_global(Vector3(10.0, rv.water_y, 0.0)), Vector3.UP)
	_cam_t.current = true
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var res := {}
	for shown in [true, false, true, false, true, false]:
		for m in rv.find_children("RiverSurface*", "MeshInstance3D", false, false): (m as Node3D).visible = shown
		for i in 30: await get_tree().process_frame
		var g := 0.0; var dr := 0.0
		for i in 60:
			await get_tree().process_frame
			g += RenderingServer.viewport_get_measured_render_time_gpu(vp); dr += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		var k := "on" if shown else "off"
		res[k] = [minf(float(res.get(k, [1e9])[0]), g / 60.0), dr / 60.0]
	for m in rv.find_children("RiverSurface*", "MeshInstance3D", false, false): (m as Node3D).visible = true
	_cam_t.current = false; pl._cam.current = true
	var add: float = res.on[0] - res.off[0]
	info.append("surface cost at the bank (%dx%d, V100): GPU %.2f ms on / %.2f off (+%.2f), draws %.0f / %.0f" % [get_viewport().size.x, get_viewport().size.y, res.on[0], res.off[0], add, res.on[1], res.off[1]])
	T["C1 the river surface adds ≤ 1.0 ms GPU and ≤ 8 draws looking across it from the bank (+%.2f ms, +%.0f draws)" % [add, res.on[1] - res.off[1]]] = \
		add <= 1.0 and res.on[1] - res.off[1] <= 8.0

## V1 a thing under the surface SHOWS THROUGH (Zeke: the water "hides your body"): a red 0.5 m cube 0.4 m under the
## surface, seen from 1.6 m above at a swimmer's-friend angle; the centre pixels with the surface drawn vs hidden
func _see_under() -> void:
	var cube := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.5, 0.5, 0.5); cube.mesh = bm
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.9, 0.1, 0.1); cube.material_override = m
	add_child(cube); cube.global_position = rv.to_global(Vector3(-20.0, rv.water_y - 0.4 - 0.25, 0.0))
	if _cam_t == null: _cam_t = Camera3D.new(); _cam_t.far = 600.0; add_child(_cam_t)
	_cam_t.global_position = rv.to_global(Vector3(-20.0, rv.water_y + 1.6, 1.2)); _cam_t.look_at(cube.global_position, Vector3.UP)
	_cam_t.current = true
	var res := {}
	for shown in [true, false]:
		for t in rv.find_children("RiverSurface*", "MeshInstance3D", false, false): (t as Node3D).visible = shown
		for i in 20: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var c := Color(0, 0, 0); var n := 0
		var cx := img.get_width() / 2; var cy := img.get_height() / 2
		for dx in range(-6, 7, 3):
			for dy in range(-6, 7, 3): c += img.get_pixel(cx + dx, cy + dy); n += 1
		res[shown] = c / n
		if shown and net.arg("river-shots") != "": img.save_png(net.arg("river-shots").path_join("red_under.png"))
	for t in rv.find_children("RiverSurface*", "MeshInstance3D", false, false): (t as Node3D).visible = true
	cube.queue_free(); _cam_t.current = false; pl._cam.current = true
	var on: Color = res[true]; var off: Color = res[false]
	var red_on := on.r - maxf(on.g, on.b); var red_off := off.r - maxf(off.g, off.b)
	T["V1 a red cube 0.4 m under the surface SHOWS THROUGH from above: centre redness %.2f with the water vs %.2f without (%s / %s)" % [red_on, red_off, on, off]] = \
		red_on > 0.35 * red_off and red_on > 0.08

func _gpu(vp: RID, frames := 60) -> float:
	for i in 30: await get_tree().process_frame
	var g := 0.0
	for i in frames:
		await get_tree().process_frame
		g += RenderingServer.viewport_get_measured_render_time_gpu(vp)
	return g / frames

func _cost_matrix() -> void:
	if _cam_t == null: _cam_t = Camera3D.new(); _cam_t.far = 600.0; add_child(_cam_t)
	_cam_t.current = true
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var tiles: Array = rv.find_children("RiverSurface*", "MeshInstance3D", false, false)
	var mats := {}
	for t in tiles: mats[t] = (t as GeometryInstance3D).material_override
	var triv := ShaderMaterial.new(); triv.shader = Shader.new()
	triv.shader.code = "shader_type spatial;\nrender_mode blend_mix, depth_draw_never, cull_disabled, unshaded;\nvoid fragment() { ALBEDO = vec3(0.1, 0.2, 0.2); ALPHA = 0.4; }\n"
	var lit := ShaderMaterial.new(); lit.shader = Shader.new()
	lit.shader.code = "shader_type spatial;\nrender_mode blend_mix, depth_draw_never, cull_disabled;\nvoid fragment() { ALBEDO = vec3(0.1, 0.2, 0.2); ALPHA = 0.4; ROUGHNESS = 0.05; }\n"
	var views := {"bank": [Vector3(-30.0, rv.water_y + 2.0, -rv.half_z - 1.0), Vector3(10.0, rv.water_y, 0.0)],
		"down": [Vector3(-30.0, rv.water_y + 3.0, 0.0), Vector3(-30.0, rv.water_y, 0.3)]}
	for vn in views:
		_cam_t.global_position = rv.to_global(views[vn][0]); _cam_t.look_at(rv.to_global(views[vn][1]), Vector3.UP)
		var row := []
		for variant in ["off", "full", "lite", "lit_trivial", "unshaded_trivial", "off"]:
			for t in tiles:
				(t as Node3D).visible = variant != "off"
				match variant:
					"full": (t as GeometryInstance3D).material_override = mats[t]
					"lite": (t as GeometryInstance3D).material_override = rv._mat_far
					"lit_trivial": (t as GeometryInstance3D).material_override = lit
					"unshaded_trivial": (t as GeometryInstance3D).material_override = triv
			row.append("%s %.2f" % [variant, await _gpu(vp)])
		info.append("cost %s (%dx%d): %s" % [vn, get_viewport().size.x, get_viewport().size.y, ", ".join(row)])
	for t in tiles: (t as GeometryInstance3D).material_override = mats[t]; (t as Node3D).visible = true

## (fix6alive-1115) kit-"water" MultiMesh instances (the old opaque river sheet's material): [inside the river's footprint, elsewhere]
func _old_sheets(big: Node, rv: Node3D) -> Array:
	var inside := 0; var outside := 0
	var hx: float = float(rv.get("half_x")) + 5.0; var hz: float = float(rv.get("half_z")) + 5.0
	for mi in big.find_children("*", "MultiMeshInstance3D", true, false):
		var mt = (mi as GeometryInstance3D).material_override
		if not (mt is StandardMaterial3D and (mt as StandardMaterial3D).albedo_color.is_equal_approx(Color(0.05, 0.09, 0.12))): continue
		var mmi := mi as MultiMeshInstance3D
		if mmi.multimesh == null: continue
		for i in mmi.multimesh.instance_count:
			var lp: Vector3 = rv.to_local(mmi.global_transform * mmi.multimesh.get_instance_transform(i).origin)
			if absf(lp.x) <= hx and absf(lp.z) <= hz: inside += 1
			else: outside += 1
	return [inside, outside]

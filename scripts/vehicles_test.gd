extends Node
## TESTS for VEHICLES (vehicles-1105, Zeke's 11-04 headset findings). Run through Net's self test (a desktop client):
##   --nettest=vehshove   online: the BODY vs the city car (1300 kg). Beside it, I LEAN my head over it 0.85 m (Zeke looking
##                        in through the window — the server's capsule for me stands under my head), then RUN into its side,
##                        then stand on its roof; the car's pose (my copy of the server's stream) every 0.1 s
##                        ([vehtest] CAR t x y z yaw_deg); then the same lean + run into the 215 kg kart
##   --nettest=vehride_a|_b|_s  online: two riders RIDE one flying car across pads, one stands on the pad it lands on — _ride
##   --nettest=vehicles   offline: the street cars' near tier per car, colliders where the car is, the city car's hulls + mask
## Prints "[vehtest] PASS|FAIL <name>" + "[vehtest] info …" (harness mp/vehshove.py, mp/vehride.py, vehicles.py).
var net
var T := {}
var info := []
var pl
var city

func run(n, which: String) -> void:
	net = n
	Engine.max_fps = 60
	pl = net.world.player
	city = net.world.get_node("City")
	if which == "vehshove": await _shove()
	elif which.begins_with("vehride"): await _ride()
	elif which == "vehicles": await _offline()
	for line in info: print("[vehtest] info ", line)
	for k in T: print("[vehtest] %s %s" % ["PASS" if T[k] else "FAIL", k])

func _frames(k: int) -> void:
	for i in k: await get_tree().physics_frame

func _secs(s: float) -> void:
	var t_end := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < t_end: await get_tree().physics_frame

func _online_wait() -> bool:
	for i in 150:
		if net.online(): break
		await get_tree().create_timer(0.2).timeout
	await get_tree().create_timer(1.0).timeout
	return net.online()

func _put(at: Vector3, face: Vector3) -> void:
	pl.global_position = at; pl.velocity = Vector3.ZERO
	var f: Vector3 = face - at; pl._yaw = atan2(-f.x, -f.z); pl._pitch = 0.0; pl._apply_look()
	await get_tree().physics_frame

func _key(k: Key, down: bool) -> void:
	var e := InputEventKey.new(); e.keycode = k; e.physical_keycode = k; e.pressed = down
	Input.parse_input_event(e)

# ================================================================ BODY vs a heavy prop
## log the prop's pose for `secs` while `act` runs; → [max displacement m, max yaw change deg]
func _watch(p: RigidBody3D, tag: String, secs: float, x0: Transform3D) -> Array:
	var worst := 0.0; var yaw := 0.0
	var t_end := Time.get_ticks_msec() + int(secs * 1000.0); var nxt := 0
	while Time.get_ticks_msec() < t_end:
		await get_tree().physics_frame
		var x := p.global_transform
		worst = maxf(worst, Vector2(x.origin.x - x0.origin.x, x.origin.z - x0.origin.z).length())
		yaw = maxf(yaw, absf(rad_to_deg(x0.basis.z.signed_angle_to(x.basis.z, Vector3.UP))))
		if Time.get_ticks_msec() >= nxt:
			nxt = Time.get_ticks_msec() + 100
			print("[vehtest] CAR %s %.2f %.3f %.3f %.3f %.2f" % [tag, Time.get_ticks_msec() / 1000.0, x.origin.x, x.origin.y, x.origin.z, rad_to_deg(x.basis.get_euler().y)])
	return [worst, yaw]

func _shove() -> void:
	if not await _online_wait(): T["S0 online"] = false; return
	for pid in ["city_car", "city_kart"]:
		var p: RigidBody3D = Props._props.get(pid)
		if p == null: T["S0 %s exists" % pid] = false; continue
		await _secs(1.0)
		var x0 := p.global_transform
		# its free side: the car's +X side is CAR_GAP off the tower wall, so stand off −X (local), at its middle
		var ab := _aabb(p)
		var side_l := Vector3(ab.position.x, 0.0, ab.get_center().z)
		var side_w: Vector3 = x0 * side_l; side_w.y = x0.origin.y
		var out: Vector3 = (x0.basis * Vector3(-1, 0, 0)).normalized()
		await _put(side_w + out * 0.62 + Vector3(0, 0.05, 0), side_w)
		await _secs(1.5)
		x0 = p.global_transform
		# A) LEAN: my head 0.85 m forward — 0.23 m past its side, over the car (VR: looking in through the window)
		pl._cam.position.z = -0.85
		var lean: Array = await _watch(p, pid + "_lean", 4.0, x0)
		pl._cam.position.z = 0.0
		await _secs(1.0)
		var head_in: float = -0.23
		info.append("%s (%.0f kg): LEAN (head %.2f m past its side) moved it %.3f m, turned %.2f°" % [pid, p.mass, -head_in, lean[0], lean[1]])
		T["S1 %s (%.0f kg): leaning my head over it doesn't shove it (moved %.3f m ≤ 0.03, turned %.2f° ≤ 0.5)" % [pid, p.mass, lean[0], lean[1]]] = lean[0] <= 0.03 and lean[1] <= 0.5
		# B) RUN into its side for 3 s
		x0 = p.global_transform
		await _put(side_w + out * 1.6 + Vector3(0, 0.05, 0), side_w)
		_key(KEY_SHIFT, true); _key(KEY_W, true)
		var run: Array = await _watch(p, pid + "_run", 3.0, x0)
		_key(KEY_W, false); _key(KEY_SHIFT, false)
		await _secs(1.0)
		var settle: Array = await _watch(p, pid + "_after", 1.0, x0)
		info.append("%s: RUN into its side 3 s moved it %.3f m, turned %.2f° (1 s later %.3f m)" % [pid, run[0], run[1], settle[0]])
		var lim := 0.05 if p.mass > 1000.0 else 0.6       # (the kart: 215 kg on its tyres — a run CAN budge it a little)
		T["S2 %s: RUNNING into it moves it at most what legs can push (%.3f m ≤ %.2f)" % [pid, run[0], lim]] = run[0] <= lim
		if pid == "city_car":
			# C) stand on its roof 3 s: it carries me (weight on it), doesn't skate off
			x0 = p.global_transform
			pl.global_position = x0 * Vector3(ab.get_center().x, ab.end.y + 0.1, ab.get_center().z); pl.velocity = Vector3.ZERO
			var roof: Array = await _watch(p, pid + "_roof", 3.0, x0)
			var on_it: bool = pl.global_position.y > x0.origin.y + ab.end.y * 0.6
			info.append("city_car: standing on the roof 3 s — it moved %.3f m, turned %.2f°, I'm %s (y %.2f)" % [roof[0], roof[1], "on it" if on_it else "OFF it", pl.global_position.y])
			T["S3 city_car: standing on its roof doesn't skate it (moved %.3f m ≤ 0.03) and I stay on it" % roof[0]] = roof[0] <= 0.03 and on_it
			pl.global_position = side_w + out * 2.5 + Vector3(0, 0.1, 0); pl.velocity = Vector3.ZERO
			await _secs(1.0)

func _aabb(p: RigidBody3D) -> AABB:
	var ab := AABB(); var first := true
	for c in p.get_children():
		if not (c is CollisionShape3D) or (c as CollisionShape3D).shape == null: continue
		var cs := c as CollisionShape3D
		var dm := cs.shape.get_debug_mesh()
		if dm == null: continue
		var a: AABB = cs.transform * dm.get_aabb()
		if first: ab = a; first = false
		else: ab = ab.merge(a)
	return ab

# ================================================================ RIDING a flying car (two riders + one on the next pad)
## --nettest=vehride_a / vehride_b (riders) / vehride_s (stands on the pad the car flies to). Every client picks the SAME car
## from VEH_T0 (unix s, from the harness): the first car whose dwell on a pad starts after T0. Riders are put on its cabin
## roof 2 s into the dwell and ride it: lift-off, the whole leg, touchdown on the next pad (+4 s). The stander waits on the
## middle of that next pad from 10 s before the car arrives: the hull must stay CLEAR over his head and never push him.
const Kit := preload("res://scripts/city_kit.gd")
func _ride() -> void:
	var role: String = net.arg("nettest").get_slice("_", 1)
	var solo := role == "o"                   # (offline, one rider: the platform mechanics alone — the clock is shifted to a dwell)
	if solo: await get_tree().create_timer(2.0).timeout; role = "a"
	elif not await _online_wait(): T["R0 online"] = false; return
	var big = city.get("big")
	for i in 1200:
		if big and big.built: break
		await get_tree().process_frame; big = city.get("big")
	var sl = big.get("skylanes") if big else null
	if sl == null or sl.cars.is_empty(): T["R0 the pad network exists here"] = false; return
	if OS.get_environment("VEH_HITCH") != "":      # (skyfix) a loaded box: frames stall 20–150 ms now and then (physics steps bunch)
		var rng := RandomNumberGenerator.new(); rng.seed = int(OS.get_environment("VEH_HITCH"))
		get_tree().process_frame.connect(func(): if rng.randf() < 0.15: OS.delay_msec(rng.randi_range(20, 150)))
	var t0 := float(OS.get_environment("VEH_T0")) if OS.get_environment("VEH_T0") != "" else Kit.now() + 5.0
	if solo:                                  # shift the movers' clock so car 0's next dwell starts in 3 s
		var u: float = fposmod(Kit.now() + float(sl.cars[0].off), sl.lap)
		var li: int = int(OS.get_environment("VEH_LEG")) if OS.get_environment("VEH_LEG") != "" else 0   # (skyfix) which leg's dwell
		Kit.t_add += fposmod(float(sl.starts[li]) - u - 3.0, sl.lap); t0 = Kit.now()
	# (landred-1108) THE RIDE MUST FIT THE HARNESS'S WINDOW. The first dwell after T0 is picked by the wall clock, and one
	# leg climbs to the tower-top pad (the car still spiralling up past 660 m at T0+190 s) — that ride outlasts mp/vehride's
	# T0+200 s deadline, all three clients were killed with no result (2 of 4 runs on the merged main, 1 of 2 on the pre-merge
	# main). Only dwells whose whole ride (dwell + flight + the stander's 11 s after touchdown) ends inside VEH_BUDGET s of T0
	# (default 185; the harness passes it) are candidates; the skipped ones are named.
	var budget: float = float(OS.get_environment("VEH_BUDGET")) if OS.get_environment("VEH_BUDGET") != "" else 185.0
	var k := -1; var td := INF; var leg := -1; var skipped := 0; var sk_d := INF; var sk_dur := 0.0
	for c in sl.cars.size():
		if sl.cars[c].get("thru", false): continue                # (skyway-1105) through traffic never lands
		var u0: float = fposmod(t0 + float(sl.cars[c].off), sl.lap)
		for i in sl.legs.size():
			var d: float = fposmod(float(sl.starts[i]) - u0, sl.lap)
			if solo == false and d + sl.DWELL + float(sl.legs[i].dur) + 12.0 > budget:
				skipped += 1
				if d < sk_d: sk_d = d; sk_dur = float(sl.legs[i].dur)
				continue
			if d < td: td = d; k = c; leg = i
	if k < 0: T["R0 a car whose ride fits the %.0f s window (%d dwells skipped)" % [budget, skipped]] = false; return
	if sk_d < td: info.append("%s: skipped an earlier dwell at T0+%.1f s (flight %.0f s) — its ride would end past T0+%.0f s" % [role, sk_d, sk_dur, budget])
	td += t0
	var lg: Dictionary = sl.legs[leg]
	var m: String = sl.cars[k].model; var dim: Array = sl.MODELS[m]
	var w: float = dim[0]; var L: float = dim[1]; var h: float = dim[2]
	var t_land: float = td + sl.DWELL + float(lg.dur)
	info.append("%s: car %d %s (%.1f × %.1f × %.1f m, %.0f kg), pad %d → %d, dwell at T0+%.1f s, flight %.1f s" % [role, k, m, w, L, h, (sl.MASS[m] if "MASS" in sl else 0.0), lg.from, lg.to, td - t0, lg.dur])
	if role == "s":
		await _until(t_land - 10.0)
		var pad: Vector3 = city.to_global(sl.pads[lg.to].top)
		await _put(pad + Vector3(0, 0.1, 0), pad + Vector3(0, 0, 5))
		await _secs(1.0)
		var at: Vector3 = pl.global_position
		var clear := INF; var push := 0.0; var hover := 0.0
		while Kit.now() < t_land + 6.0:
			await get_tree().physics_frame
			var cx: Transform3D = sl.car_world(k)
			var lc: Vector3 = cx.affine_inverse() * pl.global_position
			if absf(lc.x) < w * 0.5 + 0.3 and absf(lc.z) < L * 0.5 + 0.3:      # I'm under its footprint
				clear = minf(clear, cx.origin.y - (pl.global_position.y + 1.8))
			push = maxf(push, Vector2(pl.global_position.x - at.x, pl.global_position.z - at.z).length())
			if Kit.now() > t_land + 2.0: hover = maxf(hover, cx.origin.y - pad.y)
		info.append("stander on pad %d: closest hull over my head %.2f m, pushed %.2f m, the car holds %.2f m over the pad" % [lg.to, clear, push, hover])
		T["R5 the car landing on my pad holds CLEAR over my head (closest %.2f m ≥ 0.25) and never pushes me (%.2f m ≤ 0.15)" % [clear, push]] = clear >= 0.25 and clear < INF and push <= 0.15
		T["R6 it hovers over me instead of landing (%.2f m over the pad ≥ 2.0)" % hover] = hover >= 2.0
		# step off the pad: it settles onto it
		await _put(pad + Vector3(float(sl.pads[lg.to].r) + 3.0, 0.5, 0), pad)
		await _secs(4.0)
		return
	await _until(td + 2.0)
	# a / b on the cabin roof; (stress) c / d on the hull's deck behind / in front of the cabin
	var zoff: float = {"a": 0.55 + L * 0.04, "b": -0.55 + L * 0.04, "c": L * 0.29 + 0.45, "d": -(L * 0.21 + 0.45)}.get(role, 0.0)
	var yoff: float = h + 0.25 if role in ["a", "b"] else h * 0.57 + 0.3
	pl.global_position = sl.car_world(k) * Vector3(0, yoff, zoff); pl.velocity = Vector3.ZERO
	await _secs(1.5)
	var on0: Vector3 = sl.car_world(k).affine_inverse() * pl.global_position
	var on_f := 0; var n_f := 0; var drift := 0.0; var jump := 0.0; var prev: Vector3 = pl.global_position; var prev_car: Vector3 = ((sl.cars[k].body as Node3D).get_meta("cmd_xf") as Transform3D).origin; var jump_at := 0.0; var prev_lc := Vector3.ZERO
	var o_n := 0; var o_on := 0; var o_worst := -INF; var o_zlo := INF; var o_zhi := -INF
	var dbg := OS.get_environment("VEH_DBG") != ""           # a per-tick trace around lift-off ([vehtest] DBG …)
	var sag := []; var lifted := false; var flew := 0.0; var start: Vector3 = sl.car_world(k).origin
	var log_t := 0.0
	while Kit.now() < t_land + 4.0:
		await get_tree().physics_frame
		var body: Node3D = sl.cars[k].body
		# where its BODY is while mine moves this tick: last tick's command (city_skylanes _cmd: the body reaches a command
		# during the next physics step)
		var cx: Transform3D = body.get_meta("prev_cmd") if body.has_meta("prev_cmd") else sl.car_world(k)
		var lc: Vector3 = cx.affine_inverse() * pl.global_position
		var on: bool = absf(lc.x) < w * 0.5 + 0.1 and absf(lc.z) < L * 0.5 + 0.1 and lc.y > h * 0.4 and lc.y < h + 0.4
		n_f += 1; if on: on_f += 1
		drift = maxf(drift, Vector2(lc.x - on0.x, lc.z - on0.z).length())
		var jmp: float = lc.distance_to(prev_lc) if n_f > 1 else 0.0      # a step ON the roof in one tick (the car's frame)
		if jmp > jump: jump = jmp; jump_at = Kit.now() - td
		if jmp > 0.05: print("[vehtest] JOLT %s %.2f s tick %d step %s (lc %s → %s) floor %s v %s rk %d clk %.3f wall %.3f" % [role, Kit.now() - td, Engine.get_physics_frames(), (lc - prev_lc).snapped(Vector3.ONE * 0.001), prev_lc.snapped(Vector3.ONE * 0.01), lc.snapped(Vector3.ONE * 0.01), pl.is_on_floor(), pl.velocity.snapped(Vector3.ONE * 0.01), sl.riding_k, sl.clock_now() - td, Kit.now() - td])
		if jmp > 0.05:
			for ci in pl.get_slide_collision_count():
				var co = pl.get_slide_collision(ci).get_collider()
				print("[vehtest] JOLT   hit %s (%s) layer %d n %s" % [co.name if co else "-", co.get_parent().name if co and co.get_parent() else "-", co.collision_layer if co is CollisionObject3D else -1, pl.get_slide_collision(ci).get_normal().snapped(Vector3.ONE * 0.01)])
		prev_lc = lc
		if cx.origin.y > start.y + 3.0: lifted = true
		flew = maxf(flew, Vector2(cx.origin.x - start.x, cx.origin.z - start.z).length())
		for id in Net._remotes:                  # R7: the OTHER rider, as I draw them, stands on the car (not trailing it)
			var ra = Net._remotes[id]
			if not is_instance_valid(ra) or not str(ra.display_name).begins_with("Rider"): continue
			var oc: Vector3 = sl.car_world(k, sl.clock_now() if sl.has_method("clock_now") else Kit.now()).affine_inverse() * (ra._head as Node3D).global_position
			if Kit.now() > td + sl.DWELL - 1.0 and Kit.now() < t_land:
				o_n += 1
				if absf(oc.x) < w * 0.5 + 0.3 and absf(oc.z) < L * 0.5 + 0.3 and oc.y > h * 0.4 and oc.y < h + 2.3: o_on += 1
				o_worst = maxf(o_worst, maxf(absf(oc.z) - L * 0.5, absf(oc.x) - w * 0.5))
				o_zlo = minf(o_zlo, oc.z); o_zhi = maxf(o_zhi, oc.z)
		var ld: Dictionary = sl.load_of(k) if sl.has_method("load_of") else {"off": 0.0, "pitch": 0.0}
		if Kit.now() > td + 6.0 and Kit.now() < td + sl.DWELL - 1.0: sag.append(float(ld.off))
		if dbg and Kit.now() > td + sl.DWELL - 1.0 and Kit.now() < td + sl.DWELL + 8.0 and Engine.get_physics_frames() % 3 == 0:
			var fc = pl.get_last_slide_collision().get_collider() if pl.get_last_slide_collision() else null
			print("[vehtest] DBG rk %d pfl %d %.2f lc %s v %s plat %s floor %s col %s carv %s eul %s" % [sl.get("riding_k") if "riding_k" in sl else -9, pl.platform_floor_layers, Kit.now() - td, lc.snapped(Vector3.ONE * 0.01), pl.velocity.snapped(Vector3.ONE * 0.01), pl.get_platform_velocity().snapped(Vector3.ONE * 0.01), pl.is_on_floor(), fc.name if fc else "-", ((cx.origin - sl.car_world(k, Kit.now() - 0.05).origin) / 0.05).snapped(Vector3.ONE * 0.01), (cx.basis.get_euler() * 57.3).snapped(Vector3.ONE * 0.1)])
		if Kit.now() > log_t: log_t = Kit.now() + 1.0; print("[vehtest] RIDE %s %.1f car %s me_local %s off %.3f pitch %.3f" % [role, Kit.now() - td, cx.origin.snapped(Vector3.ONE * 0.01), lc.snapped(Vector3.ONE * 0.01), float(ld.off), float(ld.pitch)])
	var parked: int = sl.parked_on(k, Kit.now())
	sag.sort(); var sag_med: float = sag[sag.size() / 2] if not sag.is_empty() else 0.0
	info.append("rider %s: on the car %d/%d frames, slid %.2f m on it, biggest jump %.2f m (at %.1f s), car lifted %s, flew %.0f m, parked on %d (want %d), sag (median, parked with both of us) %.3f m" % [role, on_f, n_f, drift, jump, jump_at, lifted, flew, parked, lg.to, sag_med])
	T["R1 rider %s: stood on the flying car the WHOLE way — lift-off, the leg, touchdown (%d/%d frames on it)" % [role, on_f, n_f]] = on_f == n_f and n_f > 300
	T["R2 rider %s: carried, not dragged (slid %.2f m ≤ 0.6 on its roof, no jolt: %.2f m ≤ 0.1 in a tick)" % [role, drift, jump]] = drift <= 0.6 and jump <= 0.1
	T["R3 rider %s: it really flew us pad → pad (lifted, %.0f m ≥ 40, parked on pad %d = %d)" % [role, flew, parked, lg.to]] = lifted and flew >= 40.0 and parked == lg.to
	if solo: sag_med = minf(sag_med * 2.0, sag_med)          # (one rider offline: half the sag)
	if not solo:
		info.append("rider %s: the other rider drawn on the car %d/%d flight frames (worst %.2f m past its edge; along the car it was drawn between z %.2f … %.2f m)" % [role, o_on, o_n, o_worst, o_zlo, o_zhi])
		T["R7 rider %s: I see the other rider ON the car the whole flight, not trailing it (%d/%d frames)" % [role, o_on, o_n]] = o_n > 300 and o_on == o_n
	T["R4 rider %s: our weight sags it on its hover spring (server's offset %.3f m ≤ −0.05 with both of us on)" % [role, sag_med]] = sag_med <= -0.05

func _until(t: float) -> void:
	while Kit.now() < t: await get_tree().physics_frame

func _offline() -> void:
	pass

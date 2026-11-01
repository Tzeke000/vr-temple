extends SceneTree
## THE ROW LINE (cities4 11-01, project scripts/subway.gd) — headless checks, no ports/lock:
##   godot --headless --path <project> -s <harness>/subway_checks.gd        (~60 s: S4 rides a real leg)
## S1 the line: every station at its real OSM spot (≤ 0.5 m) along its real track bearing (≤ 1°), continuous (1 m steps),
##    no curve tighter than 150 m (the joins are arc–straight–arc: 180 m today)
## S2 the schedule: a whole period at 0.1 s — speed ≤ VMAX, |accel| ≤ ACCEL (+2 %), every station served (both ways
##    for the middle ones), the train centred on the platform (≤ 0.05 m) for the whole dwell, doors open ONLY while
##    stopped at a platform, the period closes on itself (pos(0) = pos(P))
## S3 collision-free: at 400 clock times every car's outline (shrunk 3 cm) overlaps nothing static (tunnel, platform,
##    walls, buffer stops) — and the trains' own cars never overlap each other
## S4 a RIDER: a capsule player stands in car 1 while it dwells; the train leaves and runs ≥ 150 m: the rider is still
##    inside the car, on its floor, and moved with it (carried, not left behind / through a wall)
## S5 pads + platforms: a ray down at every arrival spot + pad lands on the platform top (≤ 3 cm), every station has a
##    street-lift pad, a platform → street and a platform → hub pad; kiosks stand on the sidewalk level
## S6 determinism: two builds → the same line length, period, shape count, station arcs
## ── subway2 11-01 (Zeke: second track + train, stairs AND lifts, tempered-glass windows) ──
## S1c the tracks the trains ride (both + the islands' flares + the terminals' crossovers): no curve under 110 m
## S2b TWO TRAINS halve the wait: per station + direction, the mean wait with 2 trains ≤ 0.55 × with 1
## S3b the two trains never meet: over a period (0.25 s steps) every car pair's plan outlines stay ≥ 0.3 m apart (SAT)
## S3c doors open only on the PLATFORM side: at every open-door moment a point 0.3 m out of the open side is over a platform
## S7 STAIRS WALKABLE: a capsule walker (r 0.3, 1.7 m, 45° floor limit) walks each station's street stair → passage →
##    platform stair, DOWN from the sidewalk to the platform and back UP — arrives, never falls, never stuck
## S8 THE SIDEWALK OPENING (Midtown built with the line): a ray down at the opening's centre hits the stair (below the
##    street), 0.6 m outside it hits the sidewalk (0.15); a ray across each railing (0.8 m up) is blocked
## S9 TEMPERED GLASS (Breaks.pane_hit): punches, props, a mug hold; an ordinary pane breaks from a punch; an ordinary glass
##    prop thrown at the window still breaks on it; an extreme hit breaks it → the pane's collider goes, a respawn restores it
const Subway := preload("res://scripts/subway.gd")
const City2 := preload("res://scripts/city2.gd")
const K := preload("res://scripts/city_kit.gd")
const SLOTS := {"midtown_nyc": Vector3(0, 0, -2000), "dubai_downtown": Vector3(-1000, 0, -2000),
	"shinjuku_tokyo": Vector3(1000, 0, -2000), "loop_chicago": Vector3(-2000, 0, -2000)}
var fails := 0

func check(id: String, ok: bool, note := "") -> void:
	print("%s %s %s" % ["PASS" if ok else "FAIL", id, note])
	if not ok: fails += 1

func _initialize() -> void:
	var root3 := Node3D.new(); root.add_child(root3)
	var L := Subway.new(); root3.add_child(L)
	var ok: bool = L.build(SLOTS)
	check("S0 built", ok, JSON.stringify(L.describe()))
	if not ok: quit(1); return
	await physics_frame; await physics_frame
	# ---- S1
	var worst_p := 0.0; var worst_a := 0.0
	for st in L.data.stations:
		var i: int = L.station_index(st.city)
		var real: Vector3 = SLOTS[st.city] + Vector3(st.x, 0, st.z)
		var a: Array = L.at(L.stations[i].s)
		worst_p = maxf(worst_p, Vector2(a[0].x - real.x, a[0].z - real.z).length())
		var tb := Vector2(a[1].x, a[1].z).angle(); var ra := float(st.axis)
		var da := absf(angle_difference(tb, ra)); da = minf(da, PI - da)       # (a track's bearing either way)
		worst_a = maxf(worst_a, rad_to_deg(da))
	var gap := 0.0; var zmax := -INF
	for k in range(1, L.pts.size()): gap = maxf(gap, L.pts[k].distance_to(L.pts[k - 1])); zmax = maxf(zmax, L.pts[k].z)
	check("S1b the line stays in the cities' row (z < −1500: Lumen's growth zone is never dug under)", zmax < -1500.0 - Subway.WALL_V, "max z %.0f" % zmax)
	check("S1 stations at the real spots + bearings, continuous, curves ≥ 150 m", worst_p <= 0.5 and worst_a <= 1.0 and gap <= 1.05 and L.min_radius() >= 150.0,
		"pos %.2f m, bearing %.2f°, step %.2f m, min radius %.0f m" % [worst_p, worst_a, gap, L.min_radius()])
	# ---- S2
	var P: float = L.period
	var vmax := 0.0; var amax := 0.0; var prev_v := 0.0; var bad_door := 0; var served := {}; var worst_c := 0.0
	var t := 0.0
	while t < P:
		var S: Dictionary = L.state(t)
		vmax = maxf(vmax, absf(S.v))
		if t > 0.0: amax = maxf(amax, absf(S.v - prev_v) / 0.1)
		prev_v = S.v
		if S.doors and (absf(S.v) > 1e-4 or S.station < 0): bad_door += 1
		if S.station >= 0:
			served[S.station] = served.get(S.station, 0) + 1
			worst_c = maxf(worst_c, absf(float(S.s) - float(L.stations[S.station].s)))
		t += 0.1
	var closes: bool = absf(float(L.state(0.0).s) - float(L.state(P).s)) < 0.01
	var all_served := served.size() == L.stations.size()
	check("S2 schedule: v ≤ %.0f, a ≤ %.1f, every station, centred, doors only when stopped, period closes" % [Subway.VMAX, Subway.ACCEL],
		vmax <= Subway.VMAX + 0.01 and amax <= Subway.ACCEL * 1.02 + 0.05 and all_served and worst_c <= 0.05 and bad_door == 0 and closes,
		"vmax %.2f amax %.2f served %s centre %.3f bad-door %d closes %s period %.0f s" % [vmax, amax, served, worst_c, bad_door, closes, P])
	# ---- S1c + S2b
	var tmr: float = L.track_min_radius()
	check("S1c the tracks the trains ride (flares + crossovers): no curve under 110 m", tmr >= 110.0, "min %.0f m" % tmr)
	var worst_ratio := 0.0; var waits := []
	for i in L.stations.size():
		for dir in [1, -1]:
			if (dir == 1 and i == L.stations.size() - 1) or (dir == -1 and i == 0): continue
			var w1: float = L.mean_wait(i, dir, 1); var w2: float = L.mean_wait(i, dir, 2)
			worst_ratio = maxf(worst_ratio, w2 / w1)
			waits.append("%s%s %.0f→%.0f s" % [L.stations[i].city.substr(0, 4), "▶" if dir == 1 else "◀", w1, w2])
	check("S2b two trains halve the average wait (every station + direction ≤ 0.55 ×)", worst_ratio <= 0.55, "worst %.2f · %s" % [worst_ratio, ", ".join(waits)])
	# ---- S3
	var space := root3.get_world_3d().direct_space_state
	var hits := 0; var where := ""
	var excl := []
	for c in L.cars + L.glass: excl.append((c as CollisionObject3D).get_rid())
	var sh := BoxShape3D.new(); sh.size = Vector3(Subway.CAR_W - 0.06, Subway.FLOOR_H + Subway.CAR_H + 0.3 - 0.3, Subway.CAR_L - 0.06)
	for n in 600:
		var tt := P * n / 600.0
		for tr in Subway.TRAINS:
			var xfs: Array = L.train_xfs(tt, tr)
			for k in Subway.CARS:
				var q := PhysicsShapeQueryParameters3D.new(); q.shape = sh
				q.transform = (xfs[k] as Transform3D) * Transform3D(Basis(), Vector3(0, 0.3 + sh.size.y * 0.5, 0)); q.exclude = excl; q.collision_mask = Layers.WORLD
				var r := space.intersect_shape(q, 4)
				if not r.is_empty():
					hits += 1
					if where == "": where = "t %.0f train %d car %d → %s" % [tt, tr, k, r[0].collider.name]
	check("S3 collision-free: no car of either train touches the tunnel / platforms / walls over a period", hits == 0, "%d hits %s" % [hits, where])
	# ---- S3b: the two trains
	var min_gap := INF; var at_gap := 0.0
	var tt2 := 0.0
	while tt2 < P:
		var A: Array = L.train_xfs(tt2, 0); var B: Array = L.train_xfs(tt2, 1)
		for xa in A:
			for xb in B:
				if (xa as Transform3D).origin.distance_to((xb as Transform3D).origin) > Subway.CAR_L + 6.0: continue
				var g := _sat_gap(xa, xb, Subway.CAR_W, Subway.CAR_L)
				if g < min_gap: min_gap = g; at_gap = tt2
		tt2 += 0.25
	check("S3b the two trains never meet: every car pair ≥ 0.3 m apart over a period", min_gap >= 0.3, "closest %.2f m at t %.0f" % [min_gap, at_gap])
	# ---- S3c: doors on the platform side
	var bad_side := 0; var side_n := 0
	var tt3 := 0.0
	while tt3 < P:
		for tr in Subway.TRAINS:
			var S3: Dictionary = L.state(tt3, tr)
			var ds: int = L.door_side(S3)
			if ds == 0: continue
			side_n += 1
			for xf in L.train_xfs(tt3, tr):
				var pnt: Vector3 = (xf as Transform3D) * Vector3(ds * (Subway.CAR_W * 0.5 + 0.3), Subway.FLOOR_H + 0.5, 0)
				var rq0 := PhysicsRayQueryParameters3D.create(pnt, pnt - Vector3(0, 1.0, 0)); rq0.exclude = excl
				var r0 := space.intersect_ray(rq0)
				if r0.is_empty() or absf(r0.position.y - (Subway.RAIL_Y + Subway.FLOOR_H)) > 0.05: bad_side += 1
		tt3 += 2.0
	check("S3c doors open only toward the platform (island: inside, side: outside)", bad_side == 0 and side_n > 0, "%d open moments, %d not over a platform" % [side_n, bad_side])
	# ---- S5
	var bad := []; var flr: float = Subway.RAIL_Y + Subway.FLOOR_H
	for i in L.stations.size():
		var pts: Array = L.arrive_spots(i)
		for pp in L.platform_pads(i): pts.append(pp.at)
		for p in pts:
			var rq := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.5, 0), p - Vector3(0, 3, 0)); rq.exclude = excl
			var r := space.intersect_ray(rq)
			if r.is_empty() or absf(r.position.y - flr) > 0.03: bad.append("%s %s → %s" % [L.stations[i].city, p, r.get("position", "none")])
		if L.platform_pads(i).size() < 2: bad.append("%s pads" % L.stations[i].city)
		var lift := L.get_node_or_null("Lift_" + str(L.stations[i].city))
		if lift == null or absf(lift.position.y - 0.16) > 0.01: bad.append("%s kiosk" % L.stations[i].city)
	check("S5 arrival spots + pads on the platform top, a street lift per station", bad.is_empty(), str(bad.slice(0, 3)))
	# ---- S6
	var L2 := Subway.new(); root3.add_child(L2); L2.build(SLOTS)
	var same: bool = is_equal_approx(L.length, L2.length) and is_equal_approx(L.period, L2.period) and L.describe().shapes == L2.describe().shapes
	for i in L.stations.size(): same = same and is_equal_approx(float(L.stations[i].s), float(L2.stations[i].s))
	check("S6 determinism", same, "len %.1f/%.1f period %.1f/%.1f" % [L.length, L2.length, L.period, L2.period])
	L2.queue_free()
	# ---- S4: ride car 1 out of station 1 (Dubai: a middle stop, the train leaves eastbound the first time)
	var leg = null
	for g in L.legs: if g.kind == "dwell" and int(g.station) == 1: leg = g; break
	var want: float = float(leg.t0) + 8.0                     # 8 s into the dwell (doors open)
	K.t_add = 0.0
	K.t_add = want - fposmod(K.now(), P)
	L._apply(K.now())
	await physics_frame; await physics_frame
	var car: Node3D = L.cars[1]
	var rider := CharacterBody3D.new(); rider.collision_layer = Layers.PLAYER_BODY; rider.collision_mask = Layers.WORLD
	var cs := CollisionShape3D.new(); var cap := CapsuleShape3D.new(); cap.radius = 0.3; cap.height = 1.7; cs.shape = cap; cs.position.y = 0.85
	rider.add_child(cs); root3.add_child(rider)
	rider.global_position = car.global_transform * Vector3(0.4, Subway.FLOOR_H + 0.05, 2.0)
	var start := rider.global_position; var car0 := car.global_position
	var t0 := Time.get_ticks_msec(); var moved := 0.0
	var sum_out := 0.0
	while Time.get_ticks_msec() - t0 < 60000:
		await physics_frame
		rider.velocity.y -= 9.8 / 90.0 * 1.0
		rider.move_and_slide()
		moved = car.global_position.distance_to(car0)
		if moved >= 150.0: break
	var loc := car.global_transform.affine_inverse() * rider.global_position
	var inside := absf(loc.x) < Subway.CAR_W * 0.5 and absf(loc.z) < Subway.CAR_L * 0.5 and absf(loc.y - Subway.FLOOR_H) < 0.25
	check("S4 a rider stays in the car while it runs ≥ 150 m (carried)", moved >= 150.0 and inside and rider.is_on_floor(),
		"car moved %.0f m, rider local %s, on floor %s, rider moved %.0f m" % [moved, loc, rider.is_on_floor(), rider.global_position.distance_to(start)])
	K.t_add = 0.0
	# ---- S7: walk every station's stairs, down and up (all walkers at once)
	var walkers := []
	for i in L.stations.size():
		var path: Array = L.walk_path(i)
		if path.is_empty(): continue
		for rev in [false, true]:
			var pp: Array = path.duplicate(); if rev: pp.reverse()
			var w := CharacterBody3D.new(); w.collision_layer = Layers.PLAYER_BODY; w.collision_mask = Layers.WORLD
			w.floor_max_angle = deg_to_rad(45.0); w.floor_snap_length = 0.45
			var wcs := CollisionShape3D.new(); var wcap := CapsuleShape3D.new(); wcap.radius = 0.3; wcap.height = 1.7; wcs.shape = wcap; wcs.position.y = 0.85
			w.add_child(wcs); root3.add_child(w); w.global_position = (pp[0] as Vector3) + Vector3(0, 0.05, 0)
			walkers.append({"w": w, "path": pp, "k": 1, "city": L.stations[i].city, "up": rev, "low": INF, "stuck": 0.0, "done": false, "last": w.global_position})
	var t7 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t7 < 120000:
		await physics_frame
		var all_done := true
		for wk in walkers:
			if wk.done: continue
			all_done = false
			var w: CharacterBody3D = wk.w
			var tgt: Vector3 = wk.path[wk.k]
			var to := Vector3(tgt.x - w.global_position.x, 0, tgt.z - w.global_position.z)
			if to.length() < 0.35:
				wk.k += 1
				if wk.k >= wk.path.size(): wk.done = true; continue
				continue
			var hv := to.normalized() * 2.0
			w.velocity = Vector3(hv.x, w.velocity.y - 9.8 / 60.0 if not w.is_on_floor() else -0.5, hv.z)
			w.move_and_slide()
			wk.low = minf(wk.low, w.global_position.y)
			if w.global_position.distance_to(wk.last) < 0.004: wk.stuck += 1.0 / 60.0
			else: wk.stuck = 0.0
			wk.last = w.global_position
			if wk.stuck > 3.0: wk.done = true; wk.k = -1
		if all_done: break
	var bad7 := []
	for wk in walkers:
		var endp: Vector3 = wk.path[-1]; var w: CharacterBody3D = wk.w
		var ok7: bool = wk.k >= 0 and wk.done and w.global_position.distance_to(endp) < 1.2 and wk.low > Subway.RAIL_Y + Subway.FLOOR_H - 0.3
		if not ok7: bad7.append("%s %s at %s (k %d, low %.2f)" % [wk.city, "up" if wk.up else "down", w.global_position, wk.k, wk.low])
	check("S7 the stairs are walkable: street → passage → platform and back up, at every station (%d walks)" % walkers.size(), bad7.is_empty() and walkers.size() == 2 * L.stations.size(), str(bad7))
	for wk in walkers: (wk.w as Node).queue_free()
	# ---- S8: Midtown's sidewalk opening (the city built with its holes)
	var mid := City2.new(); root3.add_child(mid); mid.position = SLOTS.midtown_nyc; mid.build("midtown_nyc")
	await physics_frame; await physics_frame
	var bad8 := []
	var mi8: int = L.station_index("midtown_nyc")
	var op: Dictionary = {}
	for o in L.openings: if o.city == "midtown_nyc": op = o
	if op.is_empty(): bad8.append("no opening")
	else:
		var cc: Vector3 = op.c; var dd: Vector3 = op.d; var xx := Vector3.UP.cross(dd).normalized()
		var r1 := space.intersect_ray(PhysicsRayQueryParameters3D.create(cc + Vector3(0, 2, 0), cc - Vector3(0, 6, 0)))
		if r1.is_empty() or r1.position.y > -0.3: bad8.append("centre → %s" % r1.get("position", "none"))
		var out8: Vector3 = cc + xx * (Subway.OPEN_W * 0.5 + 0.6)
		var r2 := space.intersect_ray(PhysicsRayQueryParameters3D.create(out8 + Vector3(0, 2, 0), out8 - Vector3(0, 6, 0)))
		if r2.is_empty() or absf(r2.position.y - 0.15) > 0.03: bad8.append("beside → %s" % r2.get("position", "none"))
		for sg in [-1.0, 1.0]:
			var a8: Vector3 = cc + xx * sg * (Subway.OPEN_W * 0.5 + 0.5) + Vector3(0, 0.95, 0)
			var r3 := space.intersect_ray(PhysicsRayQueryParameters3D.create(a8, cc + xx * sg * 0.3 + Vector3(0, 0.95, 0)))
			if r3.is_empty(): bad8.append("no railing %+d" % int(sg))
	check("S8 Midtown's sidewalk is cut open at the stair (centre → the stair, beside → the sidewalk, railings stop you)", bad8.is_empty(), str(bad8))
	mid.queue_free()
	# ---- S9: tempered glass
	var br := root.get_node_or_null("Breaks")
	var bad9 := []
	if br == null: bad9.append("no Breaks autoload")
	else:
		var gb: CollisionObject3D = L.glass[0]
		var held := [["punch 12 m/s", br.PUNCH_KG, 12.0, br.HARD.flesh], ["punch 20 m/s", br.PUNCH_KG, 20.0, br.HARD.flesh],
			["1 kg steel 15 m/s", 1.0, 15.0, 1.0], ["0.33 kg mug 12 m/s", 0.33, 12.0, 1.0], ["5 kg dumbbell 10 m/s", 5.0, 10.0, 1.0],
			["a 75 kg body 4 m/s", 75.0, 4.0, br.HARD.flesh]]
		for h in held:
			if br.pane_hit(gb, 0, (gb as Node3D).global_position, h[2], h[1], h[3], h[0]): bad9.append("broke: " + h[0])
		if not L._panes[0][0].broken_at < 0.0: bad9.append("pane 0 marked broken")
		var ordinary := StaticBody3D.new(); ordinary.name = "OrdinaryPane"; ordinary.set_meta("pane_class", "glass")
		var gs := GDScript.new(); gs.source_code = "extends Node\nvar hits := 0\nfunc pane_break(_b, _p, _a): hits += 1\n"; gs.reload()
		var dummy := Node.new(); dummy.set_script(gs)
		ordinary.set_meta("pane_owner", dummy); root3.add_child(ordinary); root3.add_child(dummy)
		if not br.pane_hit(ordinary, 0, Vector3.ZERO, 6.0, br.PUNCH_KG, br.HARD.flesh, "punch 6 m/s"): bad9.append("an ordinary pane held a 6 m/s punch")
		if dummy.hits != 1: bad9.append("ordinary pane_break not called")
		# an ordinary glass PROP (a 0.2 kg beaker) thrown at 6 m/s into the window: judged against it like a wall → it breaks
		var beaker := RigidBody3D.new(); beaker.mass = 0.2
		var eff: float = br.equivalent_dv(beaker, 6.0 * 0.9, gb)
		if eff < float(br.LIMIT.glass): bad9.append("a glass beaker survived the window (eff %.2f)" % eff)
		beaker.free()
		# extreme: a 75 kg body flung at 30 m/s → breaks; the pane's collider goes, the respawn brings it back
		if not br.pane_hit(gb, 0, (gb as Node3D).global_position, 30.0, 75.0, br.HARD.flesh, "body 30 m/s"): bad9.append("an extreme hit held")
		var pane0: Dictionary = L._panes[0][0]
		if not gb.is_shape_owner_disabled(pane0.owner): bad9.append("broken pane still solid")
		pane0.broken_at -= Subway.PANE_RESPAWN + 1.0; L._pane_respawn()
		if gb.is_shape_owner_disabled(pane0.owner): bad9.append("pane not restored")
		print("S9 judged: ", JSON.stringify(br.judged.slice(-9)))
	check("S9 tempered glass: punches + props hold, an ordinary pane breaks, a glass prop breaks on it, an extreme hit breaks it (+ respawn)", bad9.is_empty(), str(bad9))
	print("SUBWAY CHECKS %s (%d failed)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)


## the gap between two cars' plan outlines (CAR_W × CAR_L rectangles): the largest separating-axis gap (≤ the true
## distance; negative = overlap)
static func _sat_gap(a: Transform3D, b: Transform3D, w: float, l: float) -> float:
	var axes := [Vector2(a.basis.x.x, a.basis.x.z).normalized(), Vector2(a.basis.z.x, a.basis.z.z).normalized(),
		Vector2(b.basis.x.x, b.basis.x.z).normalized(), Vector2(b.basis.z.x, b.basis.z.z).normalized()]
	var best := -INF
	for ax: Vector2 in axes:
		var pa := _proj(a, ax, w, l); var pb := _proj(b, ax, w, l)
		best = maxf(best, maxf(pb.x - pa.y, pa.x - pb.y))
	return best

static func _proj(t: Transform3D, ax: Vector2, w: float, l: float) -> Vector2:
	var lo := INF; var hi := -INF
	for sx in [-0.5, 0.5]:
		for sz in [-0.5, 0.5]:
			var p := t * Vector3(sx * w, 0, sz * l)
			var d := Vector2(p.x, p.z).dot(ax)
			lo = minf(lo, d); hi = maxf(hi, d)
	return Vector2(lo, hi)

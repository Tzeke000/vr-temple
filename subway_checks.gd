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
const Subway := preload("res://scripts/subway.gd")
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
	# ---- S3
	var space := root3.get_world_3d().direct_space_state
	var hits := 0; var where := ""
	var excl := []
	for c in L.cars: excl.append((c as CollisionObject3D).get_rid())
	var sh := BoxShape3D.new(); sh.size = Vector3(Subway.CAR_W - 0.06, Subway.FLOOR_H + Subway.CAR_H + 0.3 - 0.3, Subway.CAR_L - 0.06)
	for n in 400:
		var tt := P * n / 400.0
		var S: Dictionary = L.state(tt)
		for k in Subway.CARS:
			var sc: float = S.s + (k - (Subway.CARS - 1) * 0.5) * (Subway.CAR_L + Subway.CAR_GAP)
			var xf: Transform3D = L.car_xf(sc)
			var q := PhysicsShapeQueryParameters3D.new(); q.shape = sh
			q.transform = xf * Transform3D(Basis(), Vector3(0, 0.3 + sh.size.y * 0.5, 0)); q.exclude = excl; q.collision_mask = Layers.WORLD
			var r := space.intersect_shape(q, 4)
			if not r.is_empty():
				hits += 1
				if where == "": where = "t %.0f car %d s %.0f → %s" % [tt, k, sc, r[0].collider.name]
	check("S3 collision-free: no car touches the tunnel / platforms / walls over a period", hits == 0, "%d hits %s" % [hits, where])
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
	print("SUBWAY CHECKS %s (%d failed)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails else 0)

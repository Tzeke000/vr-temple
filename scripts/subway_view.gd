extends "res://scripts/city2_view.gd"
## THE ROW LINE test scene (scenes/subway_test.tscn, cities4 11-01): Midtown + the whole line (subway.gd) under the
## game's sky, the train frozen at chosen moments of its timetable — stills + render cost for Iris to LOOK at:
##   godot --path . res://scenes/subway_test.tscn -- --shots=DIR [--perf=FILE.json] [--vantages=a,b] [--day]
const Subway := preload("res://scripts/subway.gd")
const KitK := preload("res://scripts/city_kit.gd")
const SLOTS := {"midtown_nyc": Vector3(0, 0, -2000), "dubai_downtown": Vector3(-1000, 0, -2000),
	"shinjuku_tokyo": Vector3(1000, 0, -2000), "loop_chicago": Vector3(-2000, 0, -2000)}
var line
var mid

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_env()
	cam = Camera3D.new(); cam.fov = 75.0; cam.far = 1200.0; add_child(cam); cam.current = true
	city = Node3D.new(); city.name = "World"; add_child(city)
	mid = City2.new(); city.add_child(mid); mid.position = SLOTS.midtown_nyc
	mid.build("midtown_nyc")
	line = Subway.new(); city.add_child(line); line.build(SLOTS)
	KitK.frozen = true                                      # (the timetable moment is set per vantage, not by the clock)
	print("SUBWAY ", JSON.stringify(line.describe()))
	if args.has("shots") or args.has("perf"): _shots.call_deferred()

## [camera, look-at, clock time in the period] per vantage (world coordinates)
## (subway2 11-01) + the station's concrete close up, the street stair from the sidewalk, down the stair, the passage,
## BOTH trains at the platform, the view OUT of a car's window
func _table() -> Dictionary:
	var i: int = line.station_index("midtown_nyc")
	var st: Dictionary = line.stations[i]
	var s0: float = st.s
	var dwell := 0.0; var run_leg = null
	for L in line.legs:
		if L.kind == "dwell" and int(L.station) == i and dwell == 0.0: dwell = float(L.t0) + 8.0
		if L.kind == "run" and run_leg == null and int(L.s1) == int(st.s): run_leg = L
	var t_run: float = float(run_leg.t0) + float(run_leg.T) * 0.45
	var s_run: float = line.state(t_run).s
	var a: Array = line.at(s0); var du: Vector3 = a[1]; var nv := Vector3(-du.z, 0, du.x)
	var side: float = st.plan.side
	var py := Subway.RAIL_Y + Subway.FLOOR_H
	var V := {}
	# BOTH trains: they run half a period apart on a time-symmetric timetable, so they never stand in the same station at
	# once — they PASS in a tunnel. The moment their fronts are 40 m apart, seen from the tunnel wall ahead of the eastbound
	var t_both := 0.0; var best := INF
	var tt := 0.0
	while tt < line.period:
		var S0: Dictionary = line.state(tt, 0); var S1: Dictionary = line.state(tt, 1)
		var gap: float = float(S1.s) - float(S0.s)
		if S0.station < 0 and S1.station < 0 and float(S0.v) > 10.0 and absf(gap) < best: best = absf(gap); t_both = tt   # (passing)
		tt += 0.25
	var sb: float = (float(line.state(t_both, 0).s) + float(line.state(t_both, 1).s)) * 0.5
	var ab: Array = line.at(sb); var nvb := Vector3(-ab[1].z, 0, ab[1].x)
	var P0: Vector3 = a[0] + Vector3(0, py - Subway.RAIL_Y, 0)
	V["platform_train"] = [P0 - du * side * 40.0 + nv * 1.0 + Vector3(0, 1.65, 0), P0 + du * side * 5.0 + nv * 4.0 + Vector3(0, 1.2, 0), dwell]
	V["both_trains"] = [line.at(sb + 46.0)[0] + nvb * 0.0 + Vector3(0, 3.7, 0), line.at(sb + 10.0)[0] + Vector3(0, 1.4, 0), t_both - 0.6]
	V["platform_empty"] = [P0 - du * side * 30.0 - nv * 1.0 + Vector3(0, 1.65, 0), P0 + du * side * 10.0 - nv * 2.5 + Vector3(0, 1.0, 0), t_run]
	V["concrete_close"] = [P0 - du * side * 20.0 - nv * 1.6 + Vector3(0, 2.3, 0), P0 - du * side * 17.6 - nv * 2.4 + Vector3(0, 3.3, 0), t_run]
	var ah: Array = line.at(s_run + 45.0)
	V["tunnel_train"] = [line.track_pt(s_run + 45.0, 1.0) + Vector3(0, 2.6, 0) + Vector3(-ah[1].z, 0, ah[1].x) * 1.2, line.track_pt(s_run + 10.0, 1.0) + Vector3(0, 1.8, 0), t_run]
	var cx: Transform3D = line.train_xfs(t_run, 0)[1]
	V["in_car"] = [cx * Vector3(0.6, Subway.FLOOR_H + 1.6, 6.5), cx * Vector3(-0.3, Subway.FLOOR_H + 1.2, -8.5), t_run]
	# out of the window: a car standing at the platform, looking out of its platform-side window
	var S: Dictionary = line.state(dwell, 0)
	var ds: int = line.door_side(S)
	if ds == 0: ds = -1
	var cw: Transform3D = line.train_xfs(dwell, 0)[1]
	V["window_view"] = [cw * Vector3(ds * 0.75, Subway.FLOOR_H + 1.5, -0.2), cw * Vector3(ds * 6.0, Subway.FLOOR_H + 1.2, -5.0), dwell + 9.0]
	# the street stair
	if not st.stairs.is_empty():
		var sr: Dictionary = st.stairs[0]; var d1: Vector3 = sr.d; var x1 := Vector3.UP.cross(d1).normalized()
		var head: Vector3 = sr.c - d1 * (Subway.OPEN_L * 0.5)
		V["stairs_street"] = [head - d1 * 2.6 + x1 * 2.4 + Vector3(0, 1.8, 0), sr.c + d1 * 0.5 + Vector3(0, -1.6, 0), dwell]
		V["stairs_down"] = [head + d1 * 0.4 + Vector3(0, 1.75, 0), head + d1 * 7.0 + Vector3(0, -3.0, 0), dwell]
		var route: Array = st.route
		var p1: Vector3 = route[-2] if route.size() > 2 else route[0]
		V["passage"] = [p1 + Vector3(0, 1.6, 0) + (p1 - route[-1]).normalized() * 1.0, route[-1] + Vector3(0, 1.3, 0), dwell]
		var h2: Vector3 = a[0] + du * float(st.plan.u_head) + nv * float(st.plan.vc); h2.y = Subway.MEZZ_Y
		var f2: Vector3 = -du * float(st.plan.out)
		V["platform_stair"] = [h2 + f2 * 10.5 + nv * 2.6 + Vector3(0, -8.0 - Subway.MEZZ_Y + 1.65, 0), h2 + Vector3(0, -1.5, 0), dwell]
	# (subway-1105) the look pass close up: a mosaic tablet + name sign across the track, the fare control in the passage,
	# a bench + column plate along the platform
	var nvw := nv * -side
	V["tablet_close"] = [P0 + nvw * 1.8 + du * 2.0 + Vector3(0, 1.65, 0), P0 + nvw * (line._half_w(st)) + du * 0.0 + Vector3(0, 2.6, 0), t_run]
	V["bench_column"] = [P0 + du * side * 30.0 - nvw * 0.4 + Vector3(0, 1.65, 0), P0 + du * side * 18.0 + nvw * 2.2 + Vector3(0, 0.9, 0), t_run]
	if st.has("fare_at"):
		var fc: Vector3 = st.fare_at[0]; var ff: Vector3 = st.fare_at[2]
		V["fare_control"] = [fc - ff * 4.5 + Vector3(0, 1.65, 0), fc + Vector3(0, 0.7, 0), dwell]
	var lift: Vector3 = st.lift + Vector3(0, 0.16, 0)
	V["street_lift"] = [lift + (-nv * 7.0 + du * 6.0) + Vector3(0, 1.7, 0), lift + Vector3(0, 1.8, 0), dwell]
	return V

func _shots() -> void:
	var T := _table()
	var names: Array = T.keys()
	if args.has("vantages"): names = args.vantages.split(",")
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var res := {}
	for k in 30: await get_tree().process_frame
	for nm in names:
		var v: Array = T[nm]
		line._apply(float(v[2]))
		cam.global_position = v[0]; cam.look_at(v[1], Vector3.UP)
		mid.visible = not (cam.global_position.y - 1.65 < -3.0 and not line.near_opening(cam.global_position))   # (as destinations.gd: by the feet)
		Subway.underground_env(get_viewport().find_world_3d().environment, not mid.visible)
		for k in 20: await get_tree().process_frame
		var acc := {"draws": 0.0, "prims": 0.0}
		for k in 30:
			await get_tree().process_frame
			acc.draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			acc.prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		res[nm] = {"draws": int(acc.draws / 30), "prims": int(acc.prims / 30), "gpu": snappedf(RenderingServer.viewport_get_measured_render_time_gpu(vp), 0.01)}
		print("VANTAGE %-16s draws %5d  prims %8d" % [nm, res[nm].draws, res[nm].prims])
		var nearest := INF
		for c in line.cars: nearest = minf(nearest, (c as Node3D).global_position.distance_to(cam.global_position))
		print("   cam %s t %.1f nearest car %.1f m" % [cam.global_position, float(v[2]), nearest])
		if args.has("shots"): get_viewport().get_texture().get_image().save_png(args.shots.path_join(nm + ".png"))
	if args.has("perf"):
		var f := FileAccess.open(args.perf, FileAccess.WRITE); f.store_string(JSON.stringify(res, " ")); f.close()
	get_tree().quit()

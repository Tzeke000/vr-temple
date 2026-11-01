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
func _table() -> Dictionary:
	var i: int = line.station_index("midtown_nyc")
	var st: Dictionary = line.stations[i]
	var dwell := 0.0; var run_leg = null
	for L in line.legs:
		if L.kind == "dwell" and int(L.station) == i and dwell == 0.0: dwell = float(L.t0) + 8.0
		if L.kind == "run" and run_leg == null and int(L.s1) == int(st.s): run_leg = L
	var t_run: float = float(run_leg.t0) + float(run_leg.T) * 0.45
	var s_run: float = line.state(t_run).s
	var a: Array = line.at(float(st.s)); var nv := Vector3(-a[1].z, 0, a[1].x) * float(st.side)
	var eye := Vector3(0, Subway.FLOOR_H + 1.65, 0)
	var V := {}
	V["platform_train"] = [line.platform_spot(i, -42.0) + Vector3(0, 1.65, 0) - nv * 1.2, line.platform_spot(i, 0.0) + Vector3(0, 1.4, 0) - nv * 3.6, dwell]
	V["platform_empty"] = [line.platform_spot(i, 30.0) + Vector3(0, 1.65, 0), line.platform_spot(i, -10.0) + Vector3(0, 1.0, 0) - nv * 1.5, t_run]
	var ah: Array = line.at(s_run + 45.0)
	V["tunnel_train"] = [ah[0] + Vector3(0, 2.6, 0) + Vector3(-ah[1].z, 0, ah[1].x) * 0.9, line.at(s_run + 10.0)[0] + Vector3(0, 1.8, 0), t_run]
	var cx: Transform3D = line.car_xf(s_run + (1 - (Subway.CARS - 1) * 0.5) * (Subway.CAR_L + Subway.CAR_GAP))
	V["in_car"] = [cx * Vector3(0.6, Subway.FLOOR_H + 1.6, 6.5), cx * Vector3(-0.3, Subway.FLOOR_H + 1.2, -8.5), t_run]
	var lift: Vector3 = st.lift + Vector3(0, 0.16, 0)
	V["street_lift"] = [lift + (-nv * 7.0 + a[1] * 6.0) + Vector3(0, 1.7, 0), lift + Vector3(0, 1.8, 0), dwell]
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
		mid.visible = cam.global_position.y > Subway.RAIL_Y + 6.0      # (destinations.gd hides the city above you underground)
		Subway.underground_env(get_viewport().find_world_3d().environment, not mid.visible)
		for k in 20: await get_tree().process_frame
		var acc := {"draws": 0.0, "prims": 0.0}
		for k in 30:
			await get_tree().process_frame
			acc.draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			acc.prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		res[nm] = {"draws": int(acc.draws / 30), "prims": int(acc.prims / 30), "gpu": snappedf(RenderingServer.viewport_get_measured_render_time_gpu(vp), 0.01)}
		print("VANTAGE %-16s draws %5d  prims %8d" % [nm, res[nm].draws, res[nm].prims])
		if args.has("shots"): get_viewport().get_texture().get_image().save_png(args.shots.path_join(nm + ".png"))
	if args.has("perf"):
		var f := FileAccess.open(args.perf, FileAccess.WRITE); f.store_string(JSON.stringify(res, " ")); f.close()
	get_tree().quit()

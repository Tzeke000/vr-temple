extends Node3D
## CITY v2 test scene (scenes/city2_test.tscn): the district ALONE under the game's dusk sky + fog, a free camera, and
## a scripted probe for the harness (city2shots.sh) — stills for Iris to LOOK at + render cost at fixed vantages, the
## same way for the current City (A/B):
##   godot --path . res://scenes/city2_test.tscn -- --city2=midtown_nyc [--shots=DIR] [--perf=FILE.json] [--old] [--seed=N]
##   --old            the CURRENT City (city.gd + the big city) instead, at the cityperf vantages
##   --vantages=a,b   only these
## Desktop: WASD + mouse (right button) to fly, shift = fast.
const City2 := preload("res://scripts/city2.gd")
var cam: Camera3D
var args := {}
var city: Node3D
var _look := Vector2.ZERO

## the current City (City-local, i.e. world − (0,0,−190)) — xr_cityperf.py's vantages + stills
const V_OLD := {
	"avenue_street": [Vector3(0, 1.7, 70), Vector3(0, 10, 0)],
	"avenue_high": [Vector3(0, 110, 95), Vector3(0, 90, 0)],
	"downtown_alley": [Vector3(90.5, 1.7, 30), Vector3(90.5, 10, -40)],
	"north_street": [Vector3(0, 1.7, -150), Vector3(0, 10, -250)],
	"north_high": [Vector3(0, 140, -150), Vector3(0, 110, -250)],
	"north_high_back": [Vector3(0, 140, -300), Vector3(0, 100, -200)],
	"kowloon_street": [Vector3(-250, 1.7, -256.5), Vector3(-320, 8, -256.5)],
	"precinct": [Vector3(200, 1.7, 48), Vector3(120, 8, 48)],
}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_env()
	get_viewport().use_occlusion_culling = args.has("occ")      # (cities4: destinations.gd turns it on in a real city)
	cam = Camera3D.new(); cam.fov = 75.0; cam.far = 2000.0; add_child(cam); cam.current = true
	if args.has("old"):
		city = Node3D.new(); city.set_script(load("res://scripts/city.gd")); city.name = "City"; add_child(city)
	elif args.has("hitch"):                      # (cities4) the ARRIVAL HITCH: trees prefetched like the game, then sync vs async build
		await _hitch(); return
	else:
		city = City2.new(); add_child(city)
		var ok: bool = city.build(args.get("city2", "midtown_nyc"), int(args.get("seed", "1031")))
		print("CITY2 ", JSON.stringify(city.describe()) if ok else "build failed")
	_place(V_OLD["avenue_street"] if args.has("old") else auto_vantages(city.data).values()[0])
	if args.has("shots") or args.has("perf"): _probe.call_deferred()

## vantages from the DATA (any city): along the widest long road (an avenue) and a narrow one (a side street),
## street level on the sidewalk + swing heights; a rooftop of a 60–140 m building near the middle; the overview
static func auto_vantages(d: Dictionary) -> Dictionary:
	var roads: Array = d.roads.filter(func(r): return r.cls != "service")
	var S: float = d.size * 0.5
	var info := []
	for r in roads:
		var L := 0.0; var pts: Array = r.pts
		for i in pts.size() - 1: L += Vector2(pts[i][0], pts[i][1]).distance_to(Vector2(pts[i + 1][0], pts[i + 1][1]))
		var mid := _along(r.pts, 0.5)
		if absf(mid.x) < S * 0.6 and absf(mid.y) < S * 0.6: info.append({"r": r, "L": L})
	var wide: Dictionary = info.reduce(func(a, b): return b if (b.L > 250.0 and b.r.w > a.r.w) or (a.L <= 250.0 and b.L > a.L) else a, info[0])
	var narrow: Dictionary = info.reduce(func(a, b): return b if b.L > 200.0 and b.r.w < a.r.w else a, wide)
	var V := {}
	for pick in [["avenue", wide], ["side", narrow]]:
		var r: Dictionary = pick[1].r
		var p := _along(r.pts, 0.38); var q := _along(r.pts, 0.62)
		var dir := (q - p).normalized(); var side := Vector2(-dir.y, dir.x)
		var walk := p + side * (float(r.w) * 0.5 + 2.0)
		V["street_" + pick[0]] = [Vector3(walk.x, 1.7, walk.y), Vector3(walk.x + dir.x * 80, 12, walk.y + dir.y * 80)]
		if pick[0] == "avenue":
			V["swing_30m"] = [Vector3(p.x, 30, p.y), Vector3(p.x + dir.x * 90, 18, p.y + dir.y * 90)]
			V["canyon_up"] = [Vector3(walk.x, 1.7, walk.y), Vector3(walk.x + dir.x * 30 + side.x * 4, 90, walk.y + dir.y * 30 + side.y * 4)]
			V["street_cross"] = [Vector3(walk.x, 1.7, walk.y), Vector3(walk.x - side.x * 60, 10, walk.y - side.y * 60)]
		else:
			V["swing_60m"] = [Vector3(p.x, 60, p.y), Vector3(p.x + dir.x * 120, 35, p.y + dir.y * 120)]
	var best = null
	for b in d.buildings:
		if b.h < 60.0 or b.h > 140.0: continue
		var c := Vector2.ZERO
		for p in b.p: c += Vector2(p[0], p[1])
		c /= b.p.size()
		var buried := false                                 # (a part under a taller part: the camera would be inside it)
		for o in d.buildings:
			if o.h <= b.h + 1.0: continue
			var r := PackedVector2Array()
			for p in o.p: r.append(Vector2(p[0], p[1]))
			if Geometry2D.is_point_in_polygon(c, r): buried = true; break
		if buried: continue
		if best == null or c.length() < best.c.length(): best = {"c": c, "h": b.h}
	if best: V["rooftop"] = [Vector3(best.c.x, best.h + 3.0, best.c.y), Vector3(-best.c.x * 0.5, best.h * 0.5, -best.c.y * 0.5 + 1.0)]
	V["overview"] = [Vector3(S * 0.85, S * 0.75, S * 1.1), Vector3(0, 0, 0)]
	# (cities4) THE SKYLINE through the real cities' thinner fog: from the return pad (street level) toward the tallest
	# tower, and from 120 m up on the far side of the district looking back at it
	var tall = d.buildings.reduce(func(a, b): return b if b.h > a.h else a)
	var tc := Vector2.ZERO
	for p in tall.p: tc += Vector2(p[0], p[1])
	tc /= tall.p.size()
	var pad: Array = d.get("pad", [0.0, 0.0, 0.0])
	var pp := Vector2(pad[0], pad[1 + 1])
	V["skyline"] = [Vector3(pp.x, float(pad[1]) + 1.7, pp.y), Vector3(tc.x, minf(tall.h * 0.3, 160.0), tc.y)]
	var away := (pp - tc).normalized() if (pp - tc).length() > 1.0 else Vector2(0, 1)
	var far := tc + away * S * 1.6
	V["skyline_far"] = [Vector3(far.x, 120.0, far.y), Vector3(tc.x, tall.h * 0.45, tc.y)]
	return V

static func _along(pts: Array, f: float) -> Vector2:
	var L := 0.0
	for i in pts.size() - 1: L += Vector2(pts[i][0], pts[i][1]).distance_to(Vector2(pts[i + 1][0], pts[i + 1][1]))
	var t := L * f
	for i in pts.size() - 1:
		var a := Vector2(pts[i][0], pts[i][1]); var b := Vector2(pts[i + 1][0], pts[i + 1][1]); var l := a.distance_to(b)
		if t <= l: return a.lerp(b, t / maxf(l, 1e-4))
		t -= l
	return Vector2(pts[-1][0], pts[-1][1])

func _env() -> void:
	var we := WorldEnvironment.new(); var env := Environment.new(); var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.18, 0.13, 0.32); sm.sky_horizon_color = Color(0.55, 0.35, 0.42)
	sm.ground_bottom_color = Color(0.08, 0.06, 0.12); sm.ground_horizon_color = Color(0.35, 0.25, 0.30); sm.sun_angle_max = 30.0
	sky.sky_material = sm
	if ResourceLoader.exists("res://textures/sky/sunset.hdr"):
		var pano := PanoramaSkyMaterial.new(); pano.panorama = load("res://textures/sky/sunset.hdr"); pano.energy_multiplier = 0.75
		sky.sky_material = pano
	env.background_mode = Environment.BG_SKY; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.ambient_light_energy = 0.9
	env.fog_enabled = true; env.fog_light_color = Color(0.55, 0.38, 0.30); env.fog_sun_scatter = 0.3
	env.fog_density = float(args.get("fog", "0.008"))       # (cities4: --fog=0.0025 = destinations.gd CITY_FOG, the real cities' thinner fog)
	env.glow_enabled = true; env.glow_intensity = 0.6; env.glow_bloom = 0.1
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC; env.tonemap_exposure = 0.82
	we.environment = env; add_child(we)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(float(args.get("sun_pitch", "-18")), 50, 0)
	sun.light_energy = 1.3; sun.light_color = Color(1.0, 0.82, 0.62); sun.shadow_enabled = not args.has("noshadow"); add_child(sun)
	if args.get("splits", "4") == "2": sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS   # (cities4 A/B: destinations.gd CITY_SPLITS)
	if args.has("day"):
		sun.rotation_degrees = Vector3(-48, 35, 0); sun.light_color = Color(1.0, 0.95, 0.88); env.fog_light_color = Color(0.62, 0.66, 0.72)

func _place(v: Array) -> void:
	var at: Vector3 = v[0]; var look: Vector3 = v[1]
	cam.global_position = city.global_position + at
	cam.look_at(city.global_position + look, Vector3.UP)

func vantage_table() -> Dictionary:                   ## (kit_view.gd overrides)
	var t: Dictionary = V_OLD if args.has("old") else auto_vantages(city.data)
	if args.has("cam"):                                 ## --cam=x,y,z,yaw (city-local feet + eye 1.7; yaw as xr_cityperf: 0 = −Z)
		var c: PackedFloat64Array = args.cam.split_floats(",")
		var at := Vector3(c[0], c[1] + 1.7, c[2])
		t["cam"] = [at, at + Vector3(-sin(c[3]), 0, -cos(c[3])) * 50.0]
	if args.has("signs"):                               ## (street-1105 W11) --signs: close looks at a few corner poles' blades
		var sg: Array = city.get("signs") if city.get("signs") != null else []
		for i in [0, sg.size() / 3, sg.size() * 2 / 3]:
			if i >= sg.size(): continue
			var s: Dictionary = sg[i]; var p: Vector3 = s.p; var d: Vector3 = s.d[0]
			var n := d.cross(Vector3.UP).normalized()
			t["sign_%d" % i] = [p + n * 2.0 + Vector3.UP * 2.6 - d * 0.6, p + Vector3.UP * 2.95 - d * 0.6]
		if not sg.is_empty():
			var s0: Dictionary = sg[0]
			t["sign_corner"] = [s0.p + (s0.d[0] + s0.d[1]) * -9.0 + Vector3.UP * 1.7, s0.p + Vector3.UP * 2.5]
	return t

## --hitch[=async|sync|both]: the worst frame while a district builds (trees prefetched + 4 s settle, as destinations.gd
## does at start) → "HITCH {mode, worst_frame_ms, frames, build_ms}" per mode, then quit
func _hitch() -> void:
	await City2.warm(self)
	await get_tree().create_timer(2.5).timeout
	var modes: Array = ["sync", "async"] if args.hitch in ["1", "both"] else [args.hitch]
	for mode in modes:
		var c := City2.new(); add_child(c); city = c
		_place(Array([Vector3(0, 1.7, 40), Vector3(0, 10, 0)]))
		var worst := 0.0; var n := 0; var t0 := Time.get_ticks_msec(); var done := [false]
		var last := Time.get_ticks_usec()
		if mode == "sync":
			await get_tree().process_frame; last = Time.get_ticks_usec()
			c.build(args.get("city2", "midtown_nyc")); done[0] = true
		else:
			_await_build(c, done)
		while not done[0] or n < 3:
			await get_tree().process_frame
			var now := Time.get_ticks_usec(); worst = maxf(worst, (now - last) / 1000.0); last = now; n += 1
		print("HITCH ", JSON.stringify({"mode": mode, "worst_frame_ms": snappedf(worst, 0.1), "frames": n, "build_ms": c.built_ms,
			"worst_step_ms": snappedf(c.worst_step_ms, 0.1), "worst_step": c.worst_step, "shapes": c.counts.shapes, "slow": c.slow_steps.slice(0, 30), "steps": c._q.size()}))
		c.queue_free(); await get_tree().create_timer(1.0).timeout
	get_tree().quit()

func _await_build(c, done: Array) -> void:
	await c.build_async(args.get("city2", "midtown_nyc"))
	done[0] = true

func _probe() -> void:
	var table: Dictionary = vantage_table()
	var names: Array = table.keys()
	if args.has("vantages"): names = args.vantages.split(",")
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var res := {}
	for i in 30: await get_tree().process_frame
	for nm in names:
		_place(table[nm])
		for i in 20: await get_tree().process_frame
		var acc := {"draws": 0.0, "prims": 0.0, "objs": 0.0, "gpu": 0.0, "cpu": 0.0}
		var gpus := []
		var N := 60
		for i in N:
			await get_tree().process_frame
			acc.draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
			acc.prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
			acc.objs += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
			var g := RenderingServer.viewport_get_measured_render_time_gpu(vp); gpus.append(g)
			acc.cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
		gpus.sort()
		var row := {"draws": int(acc.draws / N), "prims": int(acc.prims / N), "objs": int(acc.objs / N),
			"gpu_med": snappedf(gpus[N / 2], 0.01), "gpu_p95": snappedf(gpus[int(N * 0.95)], 0.01), "cpu": snappedf(acc.cpu / N, 0.01)}
		res[nm] = row
		print("VANTAGE %-16s draws %5d  objs %5d  prims %8d  gpu %5.2f ms (p95 %5.2f)  cpu %5.2f" % [nm, row.draws, row.objs, row.prims, row.gpu_med, row.gpu_p95, row.cpu])
		if args.has("shots"):
			var img := get_viewport().get_texture().get_image()
			img.save_png(args.shots.path_join("%s%s.png" % ["old_" if args.has("old") else "", nm]))
	if args.has("perf"):
		var f := FileAccess.open(args.perf, FileAccess.WRITE); f.store_string(JSON.stringify(res, " ")); f.close()
	get_tree().quit()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		cam.rotate_y(-e.relative.x * 0.004); cam.rotate_object_local(Vector3.RIGHT, -e.relative.y * 0.004)

func _process(dt: float) -> void:
	var d := Vector3(Input.get_axis("ui_left", "ui_right"), 0, Input.get_axis("ui_up", "ui_down"))
	if Input.is_key_pressed(KEY_W): d.z -= 1
	if Input.is_key_pressed(KEY_S): d.z += 1
	if Input.is_key_pressed(KEY_A): d.x -= 1
	if Input.is_key_pressed(KEY_D): d.x += 1
	if Input.is_key_pressed(KEY_E): d.y += 1
	if Input.is_key_pressed(KEY_Q): d.y -= 1
	if d != Vector3.ZERO: cam.translate(d.normalized() * dt * (60.0 if Input.is_key_pressed(KEY_SHIFT) else 12.0))

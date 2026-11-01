extends Node3D
## INTERSTATE test scene (scenes/highway_test.tscn): the interchange ALONE under a day sky + light haze (fog 0.003),
## a free camera, and a scripted probe — stills for Iris to LOOK at + render cost at fixed vantages:
##   godot --path . res://scenes/highway_test.tscn -- [--highway=nj_turnpike_15e] [--shots=DIR] [--perf] [--vantages=a,b]
##   --perf           print draw calls / primitives / objects per vantage (RenderingServer.get_rendering_info), and
##                    with --perf=FILE.json also write them (the city2_sheet.py contact sheet labels its tiles from it)
## Vantages come from the DATA: an overview ~150 m up, the stack from the ground by the return pad, a driver's eye
## (1.2 m) on an elevated ramp looking along its lanes, and a sign gantry from 20 m upstream.
## Desktop: WASD + mouse (right button) to fly, Q/E down/up, shift = fast.
const Highway := preload("res://scripts/highway.gd")
var cam: Camera3D
var args := {}
var hw: Node3D

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_env()
	cam = Camera3D.new(); cam.fov = 75.0; cam.far = 2000.0; add_child(cam); cam.current = true
	hw = Highway.new(); add_child(hw)
	var ok: bool = hw.build(args.get("highway", "nj_turnpike_15e"))
	print("HIGHWAY ", JSON.stringify(hw.describe()) if ok else "build failed")
	if not ok: get_tree().quit(1); return
	var V := vantages(hw)
	_place(V.values()[0])
	if args.has("shots") or args.has("perf"): _probe.call_deferred(V)

## [eye, look-at] pairs from the data
static func vantages(h: Node3D) -> Dictionary:
	var d: Dictionary = h.data
	var V := {}
	# the stack: the centroid of the highest decks (weighted by height²) within 220 m of the centre
	var c := Vector3.ZERO; var wsum := 0.0
	for w in d.ways:
		var P: Array = w.pts
		for i in range(0, P.size(), 3):
			var y: float = P[i + 2]
			if y > 6.0 and Vector2(P[i], P[i + 1]).length() < 220.0:
				c += Vector3(P[i], y, P[i + 1]) * y * y; wsum += y * y
	c = c / maxf(wsum, 1.0) if wsum > 0.0 else Vector3.ZERO
	V["overview"] = [Vector3(c.x + 70.0, 150.0, c.z + 95.0), Vector3(c.x - 20.0, 0.0, c.z - 30.0)]
	var pad: Vector3 = h.pad_spot()
	V["stack_from_pad"] = [pad + Vector3(0, 1.7, 0), Vector3(c.x, c.y * 0.7, c.z)]
	# the driver: on an elevated ramp (deck 6–16 m up, ≥ 50 m of it ahead) as near the stack as possible, eye 1.2 m,
	# looking 50 m down the lanes
	var best := []; var bd := INF
	for w in d.ways:
		if w.cls != "link": continue
		var P: Array = w.pts; var n: int = P.size() / 3
		for i in range(0, n - 14, 2):
			var a := Vector3(P[3 * i], P[3 * i + 2], P[3 * i + 1]); var b := Vector3(P[3 * (i + 12)], P[3 * (i + 12) + 2], P[3 * (i + 12) + 1])
			if a.y < 6.0 or a.y > 16.0 or w.f[i] != "0" or Vector2(b.x - a.x, b.z - a.z).length() < 40.0: continue
			var dd := Vector2(a.x - c.x, a.z - c.z).length()
			if dd < bd: bd = dd; best = [a, b]
	if best:
		var a: Vector3 = best[0]; var b: Vector3 = best[1]
		V["ramp_driver"] = [a + Vector3(0, 1.2, 0), b + Vector3(0, 1.0, 0)]
	if not d.gantries.is_empty():
		var g: Dictionary = d.gantries[0]
		var t := Vector3(g.dx, 0, g.dz)
		var r := Vector3(-t.z, 0, t.x); var off: float = float(g.span) * 0.5 - 4.0
		var at := Vector3(g.x, g.y, g.z) - t * 20.0 + r * off
		V["sign_gantry"] = [at + Vector3(0, 1.2, 0), Vector3(g.x, g.y + 6.0, g.z) + r * (off - 3.0)]
	return V

func _env() -> void:
	var we := WorldEnvironment.new(); var env := Environment.new(); var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.48, 0.72); sm.sky_horizon_color = Color(0.7, 0.74, 0.78)
	sm.ground_bottom_color = Color(0.2, 0.2, 0.18); sm.ground_horizon_color = Color(0.62, 0.64, 0.64)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.ambient_light_energy = 0.8
	env.fog_enabled = true; env.fog_light_color = Color(0.66, 0.7, 0.76); env.fog_sun_scatter = 0.15; env.fog_density = float(args.get("fog", "0.003"))
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC; env.tonemap_exposure = 0.9
	we.environment = env; add_child(we)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-42, 35, 0)
	sun.light_energy = 1.2; sun.light_color = Color(1.0, 0.95, 0.88); sun.shadow_enabled = not args.has("noshadow")
	sun.directional_shadow_max_distance = 150.0; add_child(sun)

func _place(v: Array) -> void:
	cam.global_position = hw.global_position + v[0]
	cam.look_at(hw.global_position + v[1], Vector3.UP)

func _probe(V: Dictionary) -> void:
	var names: Array = V.keys()
	if args.has("vantages"): names = args.vantages.split(",")
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	var res := {}
	for i in 30: await get_tree().process_frame
	for nm in names:
		_place(V[nm])
		for i in 20: await get_tree().process_frame
		var acc := {"draws": 0.0, "prims": 0.0, "objs": 0.0}; var gpus := []
		var N := 30
		for i in N:
			await get_tree().process_frame
			acc.draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			acc.prims += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
			acc.objs += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
			gpus.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		gpus.sort()
		var row := {"draws": int(acc.draws / N), "prims": int(acc.prims / N), "objs": int(acc.objs / N), "gpu_med": snappedf(gpus[N / 2], 0.01)}
		res[nm] = row
		print("VANTAGE %-16s draws %5d  objs %5d  prims %8d  gpu %5.2f ms" % [nm, row.draws, row.objs, row.prims, row.gpu_med])
		if args.has("shots"):
			get_viewport().get_texture().get_image().save_png(args.shots.path_join("%s.png" % nm))
	if args.has("perf") and args.perf.ends_with(".json"):
		var f := FileAccess.open(args.perf, FileAccess.WRITE); f.store_string(JSON.stringify(res, " ")); f.close()
	get_tree().quit()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		cam.rotate_y(-e.relative.x * 0.004); cam.rotate_object_local(Vector3.RIGHT, -e.relative.y * 0.004)

func _process(dt: float) -> void:
	var d := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): d.z -= 1
	if Input.is_key_pressed(KEY_S): d.z += 1
	if Input.is_key_pressed(KEY_A): d.x -= 1
	if Input.is_key_pressed(KEY_D): d.x += 1
	if Input.is_key_pressed(KEY_E): d.y += 1
	if Input.is_key_pressed(KEY_Q): d.y -= 1
	if d != Vector3.ZERO: cam.translate(d.normalized() * dt * (60.0 if Input.is_key_pressed(KEY_SHIFT) else 12.0))

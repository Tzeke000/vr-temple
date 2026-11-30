extends Node
## SPLASH LOOK stills + cost (splashlook-1107): --nettest=splashlook, an offline desktop client in Lumen's river (harness
## splashlook.py, Xvfb, the real renderer). The SAME four splashes at the SAME frames, by day and at dusk, so a look change
## can be judged A/B: a hand slap, a thrown can (0.35 kg, 5 m/s), a thrown crate (12 kg 0.5 m box, 4 m/s), a cannonball
## (a 75 kg body, 7.5 m/s) — each sized by splash_fx.strength like the real paths (river.hand_splash / water_tub.cross_in). --shots=DIR → DIR/<scene>_<day|dusk>.png.
## Then the WORST CASE: 8 splashes at once (6 small + 2 big, all full strength) 2–3 m in front of the camera — GPU ms per
## frame over the second after, vs the same view with none; and an OVERDRAW still (debug draw) of the burst at its height.
## Prints "[splashlook] PASS|FAIL …" + "[splashlook] info …".
var net
var T := {}
var info := []
var rv
var pl
var cam: Camera3D
var FX

func _f(n: int) -> void:
	for i in n: await get_tree().process_frame

func run(n, _which: String) -> void:
	net = n
	FX = load("res://scripts/splash_fx.gd")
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
	if rv == null: print("[splashlook] FAIL no river"); return
	printerr("[splashlook] stage world built")
	pl.global_position = rv.to_global(Vector3(-5.0, rv.water_y + 1.0, -rv.half_z - 3.0)); pl.velocity = Vector3.ZERO
	pl.swim.active = false
	for cl in get_tree().root.find_children("*", "CanvasLayer", true, false): (cl as CanvasLayer).visible = false
	cam = Camera3D.new(); cam.far = 600.0; add_child(cam); cam.current = true
	await _f(60)
	var dn = w.get("daynight")
	var dir: String = net.arg("shots")
	var at: Vector3 = rv.to_global(Vector3(-5.0, rv.water_y, -rv.half_z + 16.0))
	var along: Vector3 = rv.global_basis * Vector3(1, 0, 0)
	# the scenes: [name, call, still delay s, camera offset (river frame), look height]
	var scenes := [
		["hand", func(p): rv.hand_splash(p, 3.0, along * 1.5, "look_hand"), 0.15, Vector3(-0.6, 1.0, -2.0), 0.15],
		["can", func(p): _phys(p, 0.35, 5.0, 0.07, 1.0, along * 2.0), 0.15, Vector3(-1.0, 1.3, -3.2), 0.3],
		["crate", func(p): _phys(p, 12.0, 4.0, 0.5, 1.15, along * 1.0), 0.25, Vector3(-1.5, 1.6, -4.5), 0.5],
		["cannon", func(p): _phys(p, FX.BODY_KG, 7.5, 0.45, 1.0, Vector3.ZERO), 0.3, Vector3(-2.0, 1.7, -6.0), 0.6],
		["late", func(p): _phys(p, FX.BODY_KG, 7.5, 0.45, 1.0, Vector3.ZERO), 0.85, Vector3(-2.0, 2.4, -5.0), 0.0],   # the cannonball falling back: foam + drop rings
	]
	for ph in ([] if net.arg("only") == "worst" else [["day", 0.2], ["dusk", 0.508]]):
		if dn: dn.set_phase(float(ph[1]))
		await _f(30)
		for s in scenes:
			var p: Vector3 = rv.to_global(rv.to_local(at) + Vector3(0, 0, 0))
			p.y = rv.to_global(Vector3(0, rv.surf_local(rv.to_local(p), rv.clock()), 0)).y
			cam.global_position = p + rv.global_basis * (s[3] as Vector3); cam.look_at(p + Vector3(0, float(s[4]), 0), Vector3.UP)
			await _f(90)                                               # the previous splash gone
			FX.tokens = FX.PER_S
			(s[1] as Callable).call(p)
			await get_tree().create_timer(float(s[2])).timeout
			await RenderingServer.frame_post_draw
			if dir != "":
				DirAccess.make_dir_recursive_absolute(dir)
				get_viewport().get_texture().get_image().save_png(dir.path_join("%s_%s.png" % [s[0], ph[0]]))
			info.append("shot %s_%s" % [s[0], ph[0]]); printerr("[splashlook] stage shot %s_%s" % [s[0], ph[0]])
	if dn: dn.set_phase(0.2)
	await _worst(at)
	for line in info: print("[splashlook] info ", line)
	for k in T: print("[splashlook] %s %s" % ["PASS" if T[k] else "FAIL", k])

## (splashlook-1107) a thing of `kg` / size `m` going in at `v` m/s, sized by FX.strength (the real paths' formula)
func _phys(p: Vector3, kg: float, v: float, m: float, face: float, sweep: Vector3) -> void:
	var st: Dictionary = FX.strength(kg, v, m, face)
	info.append("%.2f kg %.2f m at %.1f m/s → R %.2f m, k %.2f, big %s" % [kg, m, v, st.r, st.k, st.big])
	_thing(p, st.k, st.big, sweep)

## a thing's splash exactly as water_tub.cross_in throws it (its ring + the pooled spray)
func _thing(p: Vector3, k: float, big: bool, sweep: Vector3) -> void:
	rv._xring(p, k, big, 0.3)
	FX.throw(p, k, big, sweep, "look")

## 8 at once, close: GPU ms (mean / max over 1 s) with vs without, best of 3 bursts; + an overdraw still at ~0.2 s
func _worst(at: Vector3) -> void:
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	cam.global_position = at + rv.global_basis * Vector3(0.0, 1.6, -2.6); cam.look_at(at + Vector3(0, 0.5, 0), Vector3.UP)
	await _f(90)
	var base := []; var burst := []
	for rep in 3:
		var b := await _gpu(60)
		base.append(b)
		FX.tokens = FX.PER_S
		_burst(at)
		var s := await _gpu(60)
		burst.append(s)
		await _f(60)
	var b0 := _best(base); var s0 := _best(burst)
	info.append("WORST CASE 8 splashes 2.6 m away (%dx%d, V100): GPU mean %.2f ms / max %.2f vs none %.2f / %.2f (+%.2f mean, +%.2f max), draws %.0f vs %.0f"
		% [get_viewport().size.x, get_viewport().size.y, s0[0], s0[1], b0[0], b0[1], s0[0] - b0[0], s0[1] - b0[1], s0[2], b0[2]])
	T["W1 8 splashes at once 2.6 m from the camera add ≤ 2.0 ms GPU mean (+%.2f)" % (s0[0] - b0[0])] = s0[0] - b0[0] <= 2.0
	# coverage: the share of the frame the burst changes at its height (~0.2 s) — the fill it costs; + the still
	await _f(30)
	await RenderingServer.frame_post_draw
	var im0 := get_viewport().get_texture().get_image()
	await _f(60)
	FX.tokens = FX.PER_S
	_burst(at)
	await get_tree().create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	var im1 := get_viewport().get_texture().get_image()
	var dir: String = net.arg("shots")
	if dir != "": im1.save_png(dir.path_join("worst_burst.png"))
	var ch := 0; var nn := 0
	for y in range(0, im1.get_height(), 2):
		for x in range(0, im1.get_width(), 2):
			var a := im0.get_pixel(x, y); var b := im1.get_pixel(x, y)
			nn += 1
			if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.12: ch += 1
	info.append("WORST CASE coverage: the burst changes %.1f %% of the frame at ~0.2 s" % (100.0 * ch / maxf(nn, 1)))

func _burst(at: Vector3) -> void:
	var t0: int = FX.thrown
	var off := [Vector3(-0.8, 0, 0.3), Vector3(0.8, 0, 0.3), Vector3(-0.4, 0, -0.5), Vector3(0.4, 0, -0.5), Vector3(0, 0, 0.8), Vector3(0, 0, -0.9)]
	for i in 6: _thing(at + rv.global_basis * (off[i] as Vector3), 1.0, false, Vector3.ZERO)
	_thing(at + rv.global_basis * Vector3(-0.5, 0, 0.0), 1.0, true, Vector3.ZERO)
	_thing(at + rv.global_basis * Vector3(0.5, 0, 0.0), 1.0, true, Vector3.ZERO)
	await get_tree().process_frame
	var h = FX.holder()
	info.append("burst: %d thrown, %d systems drawn" % [FX.thrown - t0, h.live() if h else -1])

func _gpu(n: int) -> Array:
	var vp := get_viewport().get_viewport_rid()
	var g := 0.0; var mx := 0.0; var dr := 0.0
	for i in n:
		await get_tree().process_frame
		var t := RenderingServer.viewport_get_measured_render_time_gpu(vp)
		g += t; mx = maxf(mx, t); dr += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	return [g / n, mx, dr / n]

func _best(a: Array) -> Array:
	var b: Array = a[0]
	for x in a: if float(x[0]) < float(b[0]): b = x
	return b


extends RefCounted
## CITY WINDOW-LIGHT FLICKER PROBE (flicker-1112; Bee + Zeke 11-11: "the lit windows flicker while swinging fast, and MORE
## buildings flicker the longer he plays" — a photosensitivity hazard). Driven from shot.gd (spot "flicker_run").
##
## A camera (+ the player under it, so Lumen's destination LOD shows the FULL city) swings Lumen's avenue loop (the
## renderbudget swing path, City-local) at FLK_SPEED m/s for FLK_TRAVEL s per cycle; before the first swing and after every
## cycle it stops at each fixed VANTAGE and saves:
##   <vantage>_c<cycle>_j<k>.png   k = 0..JIT-1: the camera yawed by k × ¼ pixel (a sub-pixel pan: what one frame of a
##                                 fast swing does to a far facade). Band-limited windows change a little; aliased ones BLINK.
##   <vantage>_c<cycle>_s.png      k = 0 again a few frames later (a still camera: anything that changes here is flapping)
## + one JSON line per vantage/cycle in probe.jsonl (LOD state, visible geometry counts, draws) — "more over time" shows up
## as cycle-to-cycle growth in the analysis (harness flicker_metric.py).
## FLK_MODES: full | standin | fullnosky (full, the stand-in cells not drawn — the overlap band A/B)
##   | zred (full + the stand-in flat red: who wins the depth test, per pixel) | skyred (the red stand-in alone: its coverage)
## env: FLK_CYCLES (6) FLK_TRAVEL (40 s) FLK_SPEED (30 m/s) FLK_PHASE (0.72 night) FLK_JIT (8) FLK_VANTAGES (all)
const CITY_LOCAL_SWING := [
	Vector3(0, 22, 80), Vector3(0, 32, -10), Vector3(2, 38, -90), Vector3(10, 37, -113.5), Vector3(22, 35, -113.5),
	Vector3(30, 34, -121.5), Vector3(30, 32, -146), Vector3(23, 31, -153), Vector3(9, 30.5, -153), Vector3(2, 30, -160),
	Vector3(0, 28, -175), Vector3(0, 26, -160), Vector3(-7, 25, -153), Vector3(-22, 24.5, -153), Vector3(-29, 24, -146),
	Vector3(-29, 23, -121.5), Vector3(-21, 22, -113.5), Vector3(-7.5, 21, -113.5), Vector3(0, 20, -105.5), Vector3(-3, 26, 40)]
## name: [cam, look] City-local. near street, swing height, a high look over the far (stand-in) handover band, a long avenue
const VANTAGES := {
	"street": [Vector3(2.5, 1.7, 84), Vector3(0, 16, 20)],
	"swing": [Vector3(2, 32, 44), Vector3(-4, 46, -8)],
	"high": [Vector3(-60, 95, 110), Vector3(0, 10, -10)],
	"avenue_far": [Vector3(0, 30, 60), Vector3(0, 40, -400)],
	"side_far": [Vector3(0, 40, -60), Vector3(-400, 30, -60)],
	"core_up": [Vector3(70, 40, 60), Vector3(0, 220, -170)],        # the tall core's building-kit supertalls
}

static func run(host: Node, w: Node, cam: Camera3D, outdir: String) -> void:
	var tree := host.get_tree()
	var cy = w.get_node("City")
	var big = cy.get("big")
	while big == null or not big.built:
		await tree.process_frame; big = cy.get("big")
	for k in 60: await tree.process_frame
	var cycles := int(_env("FLK_CYCLES", "6")); var travel := float(_env("FLK_TRAVEL", "40"))
	var speed := float(_env("FLK_SPEED", "30")); var jit := int(_env("FLK_JIT", "8"))
	var names: Array = VANTAGES.keys()
	var modes: Array = Array(_env("FLK_MODES", "full,standin").split(","))
	if _env("FLK_VANTAGES", "") != "": names = Array(_env("FLK_VANTAGES", "").split(","))
	if w.daynight:
		w.daynight.set_phase(float(_env("FLK_PHASE", "0.72")))
		w.daynight.set_process(false)                 # the light level held: a window that changes is the renderer, not dusk
	w.player.velocity = Vector3.ZERO; w.player.set_physics_process(false)
	var f := FileAccess.open(outdir.path_join("probe.jsonl"), FileAccess.WRITE)
	var px_rad: float = deg_to_rad(cam.fov) / float(host.get_viewport().get_visible_rect().size.y)   # (fov is vertical)
	var path: Array = []
	for p in CITY_LOCAL_SWING: path.append(cy.to_global(p))
	var seg := 0; var segt := 0.0
	if cy.get("skyline") != null and cy.skyline.get("sources") != null: _dump_sources(cy, outdir)
	var anim := _animated(w)                          # holo ads, signs, water: they change on their own (masked while measuring)
	print("[flicker] %d animated geometries hidden while measuring" % anim.size())
	for c in cycles + 1:
		if c > 0:                                     # SWING: cam + player move along the loop, facing the way they go
			var t0 := Time.get_ticks_msec(); var fr := 0; var flips := 0; var last_lod = cy.get("lod_state")
			while Time.get_ticks_msec() - t0 < int(travel * 1000.0):
				var a: Vector3 = path[seg]; var b: Vector3 = path[(seg + 1) % path.size()]
				var L := a.distance_to(b)
				segt += speed / 90.0                   # a fixed 90 Hz step: same path whatever the frame rate here
				while segt > L:
					segt -= L; seg = (seg + 1) % path.size()
					a = path[seg]; b = path[(seg + 1) % path.size()]; L = a.distance_to(b)
				var p: Vector3 = a.lerp(b, segt / L)
				cam.global_position = p
				if p.distance_to(b) > 0.5: cam.look_at(b, Vector3.UP)
				w.player.global_position = Vector3(p.x, cy.global_position.y + 0.3, p.z)
				await tree.process_frame; fr += 1
				if cy.get("lod_state") != last_lod: flips += 1; last_lod = cy.get("lod_state")
			print("[flicker] cycle %d swing %d frames, lod %s, lod flips %d" % [c, fr, cy.get("lod_state"), flips])
			f.store_line(JSON.stringify({"swing": c, "frames": fr, "lod_flips": flips})); f.flush()
		tree.paused = true                            # cars, movers, skylanes held: only the camera changes between frames
		var was: Array = []
		for g in anim:
			if is_instance_valid(g): was.append([g, g.visible]); g.visible = false
		for mode in modes:
			if mode in ["zred", "skyred"] and c > 0: continue   # (the z-fight proof is geometry, not time: cycle 0 only)
			if cy.get("skyline") != null:
				_reset(cy)
				cy._lod_apply(mode != "standin")             # the destination LOD forced (the tree is paused)
				if mode == "fullnosky":                        # full city, the far stand-in cells not DRAWN (layers 0: they still
					for k in cy.skyline.cells: (cy.skyline.cells[k] as VisualInstance3D).layers = 0   # govern their visibility children)
				if mode in ["zred", "skyred"]:                 # (flicker2-1112) the Z-FIGHT proof: the stand-in cells flat red
					for k in cy.skyline.cells: (cy.skyline.cells[k] as GeometryInstance3D).material_override = _red()
				if mode == "skyred":                           # … and the full city hidden: where the stand-in alone covers
					for n in cy._hidden:
						if is_instance_valid(n): (n as Node3D).visible = false
			for nm in names:
				await _measure(host, w, cy, cam, outdir, f, nm, mode, c, jit, px_rad)
		if cy.get("skyline") != null:
			_reset(cy); cy._lod_apply(true)
		for e in was:
			if is_instance_valid(e[0]): e[0].visible = e[1]
		tree.paused = false
	f.close()
	print("FLICKER DONE")

static func _measure(host: Node, w: Node, cy: Node, cam: Camera3D, outdir: String, f: FileAccess, nm: String, mode: String, c: int, jit: int, px_rad: float) -> void:
	var tree := host.get_tree()
	var v: Array = VANTAGES[nm]
	var tag := "%s_%s" % [nm, mode]
	var cp: Vector3 = cy.to_global(v[0]); var lp: Vector3 = cy.to_global(v[1])
	w.player.global_position = Vector3(cp.x, cy.global_position.y + 0.3, cp.z)
	cam.global_position = cp; cam.look_at(lp, Vector3.UP)
	for k in 20: await tree.process_frame
	var base := cam.global_transform
	for k in jit:
		cam.global_transform = base
		cam.rotate_object_local(Vector3.UP, px_rad * 0.25 * k)
		await tree.process_frame
		await RenderingServer.frame_post_draw
		host.get_viewport().get_texture().get_image().save_png(outdir.path_join("%s_c%d_j%d.png" % [tag, c, k]))
	cam.global_transform = base
	for k in 4: await tree.process_frame
	await RenderingServer.frame_post_draw
	host.get_viewport().get_texture().get_image().save_png(outdir.path_join("%s_c%d_s.png" % [tag, c]))
	var rec := {"vantage": tag, "cycle": c, "lod": cy.get("lod_state"), "t_ms": Time.get_ticks_msec(),
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"prims": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"city_lights": w.daynight.city_lights if w.daynight else -1.0}
	f.store_line(JSON.stringify(rec)); f.flush()
	print("[flicker] ", JSON.stringify(rec))

## every GeometryInstance3D drawn by a shader that reads TIME (or a particle system)
static func _animated(root: Node) -> Array:
	var out: Array = []
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if g is GPUParticles3D or g is CPUParticles3D: out.append(g); continue
		var mats: Array = [g.material_override]
		if g is MeshInstance3D and (g as MeshInstance3D).mesh:
			var mi := g as MeshInstance3D
			for i in mi.mesh.get_surface_count(): mats.append(mi.get_active_material(i))
		if g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh and (g as MultiMeshInstance3D).multimesh.mesh:
			var mm := (g as MultiMeshInstance3D).multimesh.mesh
			for i in mm.get_surface_count(): mats.append(mm.surface_get_material(i))
		if g is Label3D: continue
		for m in mats:
			var sm := m as ShaderMaterial
			if sm and sm.shader and sm.shader.code.contains("TIME"): out.append(g); break
	return out

## (flicker2-1112) every full-city geometry the stand-in copies: its range, footprint, how many stand-in cells it feeds
static func _dump_sources(cy: Node, outdir: String) -> void:
	var f := FileAccess.open(outdir.path_join("sources.jsonl"), FileAccess.WRITE)
	for gi in cy.skyline.sources:
		var g := gi as GeometryInstance3D
		var gb: AABB = g.global_transform * g.get_aabb()
		var src: Array = cy.skyline.sources[gi]
		f.store_line(JSON.stringify({"path": str(cy.get_path_to(g)), "end": g.visibility_range_end, "end0": src[3], "always": src[2],
			"home": [src[0].x, src[0].y], "fade": g.visibility_range_fade_mode, "parent": str(g.visibility_parent), "size": [gb.size.x, gb.size.y, gb.size.z],
			"pieces": src[1], "inst": (g as MultiMeshInstance3D).multimesh.instance_count if g is MultiMeshInstance3D else 1}))
	f.close()

## the stand-in back to how the game draws it (after a zred / skyred / fullnosky mode)
static func _reset(cy: Node) -> void:
	for k in cy.skyline.cells:
		var mi := cy.skyline.cells[k] as GeometryInstance3D
		mi.visible = true; mi.layers = 1; mi.material_override = cy.skyline._mat

static var _redm: ShaderMaterial
static func _red() -> ShaderMaterial:
	if _redm == null:
		var sh := Shader.new()
		# (the game's stand-in collapses its copies of the no-range full pieces while the full city shows — so does the red one)
		sh.code = "shader_type spatial;\nrender_mode unshaded, fog_disabled, shadows_disabled;\nvoid vertex() { if (COLOR.a < 0.5) { VERTEX = vec3(0.0); } }\nvoid fragment() { ALBEDO = vec3(1.0, 0.0, 0.0); }\n"
		_redm = ShaderMaterial.new(); _redm.shader = sh
	return _redm

static func _env(k: String, d: String) -> String:
	var v := OS.get_environment(k)
	return v if v != "" else d

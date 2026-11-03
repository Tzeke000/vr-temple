extends Node3D
## TREES (Zeke 10-31: "trees that look better — maybe off Sketchfab; licence-check, credit"). Real CC0/CC-BY street-tree
## models (assets/city_trees/: tree_<name>_lod0.glb ≤ 6k tris, _lod1.glb ≤ 1.2k, _impostor.png = 4 views, tree_<name>.json
## = height/crown/trunk + the impostor tile size; licences + credits in assets/city_trees/SOURCES.md + CREDITS.txt).
## THREE LEVELS, swapped by visibility range (the fade margins overlap so nothing pops):
##   LOD0  the model             0 … LOD0_END
##   LOD1  the decimated model   LOD0_END … LOD1_END
##   IMPOSTOR one camera-facing quad per tree (Y-axis billboard) — its shader picks the view tile (front/right/back/left)
##            from the camera's angle round the tree's own yaw … IMP_END
## RENDER: a MultiMesh per (species × level × CELL cell) ⇒ a street of 30 trees ≈ a handful of draws. Shadows only from
## LOD0's range, cast by a LOD1 proxy (level 3). COLLIDERS: a trunk cylinder each (web anchors) in one StaticBody.
## No model files ⇒ the procedural fallback (city2.gd's trunk + crown), so the kit always works.
const LOD0_END := 16.0                     ## (45 → 16 m, 11-01: a junction with 38 street trees drew 577k tris)
const LOD1_END := 90.0                     ## (130 → 90 m, 11-01: ~30 LOD1 trees added 34k tris to Midtown's worst VR street)
const IMP_END := 450.0
const CELL := 50.0
## per LEVEL: a range applies to a whole MultiMesh, so LOD0's cells must be small next to its 30 m range (50 m cells drew
## a whole cell's trees at full detail + shadows once its centre came within 30 m: 248k tris at one Dubai street tree)
const LVL_CELL := [16.0, 50.0, 120.0, 16.0]
## level 3 = LOD0's SHADOW PROXY: the LOD1 mesh, shadows-only, over LOD0's range — LOD0 itself casts none (its ~6k tris
## drawn again into the shadow map took Midtown's side street to 323k tris in VR; the ~1k proxy casts the same crown)
const DIR := "res://assets/city_trees"
static var _species: Array = []
static var _warm_task := -1                ## the worker task building _species (warm_species); -2 = done + collected
static var _pending: Array = []            ## the prefetched paths
static var _queue: Array = []              ## …not requested yet (ONE threaded load at a time)
static var _requested: Array = []          ## …requested (the one in flight + the finished ones)

## start loading every tree model + impostor on the loader's threads (destinations.gd at start): the first city you
## teleport to then doesn't wait for them (species() → load() picks the finished/ongoing threaded load up)
## ONE AT A TIME, no sub-threads, and only while LoadGate is open (client-watchdog-1102): all of them at once (with
## sub-threads) during the first frame's pipeline compiles were the 11-02 boot deadlock (load_gate.gd says why).
static func prefetch() -> void:
	if not _pending.is_empty(): return
	var d := DirAccess.open(DIR)
	if d == null: return
	for f in d.get_files():
		if f.begins_with("tree_") and (f.ends_with(".glb") or f.ends_with("_impostor.png")):
			_pending.append(DIR.path_join(f))
	_queue = _pending.duplicate()
	_pump()

## the next queued load once the one in flight is done (prefetch, then every 0.1 s on the main loop until the queue is empty)
static func _pump() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	while not _queue.is_empty():
		if not _in_flight() and LoadGate.open():
			var p: String = _queue.pop_front()
			ResourceLoader.load_threaded_request(p, "", false); _requested.append(p)
		if tree == null or _queue.is_empty(): return
		await tree.create_timer(0.1).timeout

static func _in_flight() -> bool:
	for p in _requested:
		if ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return true
	return false

## …then merge them into the species table on a WORKER thread (cities4 11-01: _mesh_of's per-vertex loops ran on the main
## thread inside the first city build — a 200 ms frame on arrival). Started only once every threaded load has FINISHED:
## a worker waiting on a load that needs the main thread, while the main thread waits on the worker, is a deadlock
## (the VR client building a city at start hung exactly so). Polls every 0.5 s; species() before that builds on the
## main thread as it always did.
static func warm_species(tree: SceneTree) -> void:
	while _warm_task == -1 and _species.is_empty():
		var ready := _queue.is_empty() and not _in_flight() and LoadGate.open()   # (its meshes + new alpha-scissor materials: same gate)
		if ready: _warm_task = WorkerThreadPool.add_task(_build_species, false, "tree species"); return
		await tree.create_timer(0.5).timeout

## the species table is built (or the worker building it has finished): species() won't block
static func species_ready() -> bool:
	return not _species.is_empty() or (_warm_task >= 0 and WorkerThreadPool.is_task_completed(_warm_task))

## a prefetched resource (waits for its thread if still loading), else a plain load
static func _res(path: String) -> Resource:
	_queue.erase(path)                     # needed before its turn: a plain load now
	if path in _requested and ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		return ResourceLoader.load_threaded_get(path)
	return load(path)

## [{name, h, crown, trunk, lod0: Mesh, lod1: Mesh, imp: Texture2D, imp_size: Vector2, credit}] (cached)
static func species() -> Array:
	if _warm_task >= 0: WorkerThreadPool.wait_for_task_completion(_warm_task); _warm_task = -2
	if _species.is_empty(): _build_species()
	return _species

static func _build_species() -> void:
	var out := []
	var d := DirAccess.open(DIR)
	if d:
		var names: Array = Array(d.get_files()).filter(func(f): return f.begins_with("tree_") and f.ends_with(".json"))
		names.sort()
		for fn in names:
			var meta = JSON.parse_string(FileAccess.get_file_as_string(DIR.path_join(fn)))
			if typeof(meta) != TYPE_DICTIONARY: continue
			var base: String = fn.get_basename()
			var l0 := _mesh_of(DIR.path_join(base + "_lod0.glb")); var l1 := _mesh_of(DIR.path_join(base + "_lod1.glb"))
			var imp: Texture2D = _res(DIR.path_join(base + "_impostor.png")) if ResourceLoader.exists(DIR.path_join(base + "_impostor.png")) else null
			if l0 == null: continue
			if l1 and l1.get_surface_count() == l0.get_surface_count():     # LOD1 shares LOD0's bark + leaf materials (one set of
				for k in l1.get_surface_count(): l1.surface_set_material(k, l0.surface_get_material(k))   # textures in memory)
			var im: Dictionary = meta.get("impostor", {})        # (research/city3_trees/scripts/build_tree.py writes these keys)
			var tr = meta.get("trunk_radius_m_at_1.3m", 0.2)
			out.append({"name": base.trim_prefix("tree_"), "h": float(meta.get("height_m", 10.0)), "crown": float(meta.get("crown_radius_m", 3.0)),
				"trunk": clampf(float(tr if tr != null else 0.2), 0.1, 0.6), "lod0": l0, "lod1": l1 if l1 else l0, "imp": imp,
				"imp_size": Vector2(float(im.get("tile_world_width_m", 8.0)), float(im.get("tile_world_height_m", 12.0))),
				"credit": str(meta.get("credit", ""))})
	if out.is_empty():
		out.append({"name": "procedural", "h": 9.0, "crown": 2.5, "trunk": 0.15, "lod0": _proc_tree(), "lod1": _proc_tree(), "imp": null,
			"imp_size": Vector2.ZERO, "credit": ""})
	_species = out                                # (assigned whole at the end: the main thread never sees half a table)

## every mesh surface of a glTF scene merged into one Mesh (its materials kept per surface)
static func _mesh_of(path: String) -> Mesh:
	if not ResourceLoader.exists(path): return null
	var ps = _res(path)
	if not ps is PackedScene: return null
	var root: Node = ps.instantiate()
	var out := ArrayMesh.new()
	var stack := [[root, Transform3D()]]
	while not stack.is_empty():
		var it: Array = stack.pop_back(); var n: Node = it[0]; var xf: Transform3D = it[1]
		if n is Node3D: xf = xf * (n as Node3D).transform
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			var m: Mesh = (n as MeshInstance3D).mesh
			for s in m.get_surface_count():
				var st := SurfaceTool.new(); st.create_from(m, s)
				var arr := st.commit_to_arrays()
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				for i in v.size(): v[i] = xf * v[i]
				arr[Mesh.ARRAY_VERTEX] = v
				if arr[Mesh.ARRAY_NORMAL] != null:
					var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
					for i in nn.size(): nn[i] = (xf.basis * nn[i]).normalized()
					arr[Mesh.ARRAY_NORMAL] = nn
				out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
				var mat: Material = (n as MeshInstance3D).get_surface_override_material(s)
				if mat == null: mat = m.surface_get_material(s)
				if mat is BaseMaterial3D:                               # leaves: alpha scissor (no sorting, cheap in VR)
					mat = mat.duplicate()
					if (mat as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
						mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; mat.alpha_scissor_threshold = 0.5
						mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				out.surface_set_material(out.get_surface_count() - 1, mat)
		for c in n.get_children(): stack.append([c, xf])
	root.free()
	return out

## the fallback: a trunk + a 3-tier crown (vertex colours)
static func _proc_tree() -> Mesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trunk := CylinderMesh.new(); trunk.top_radius = 0.12; trunk.bottom_radius = 0.17; trunk.height = 3.4; trunk.radial_segments = 6
	st.set_color(Color(0.3, 0.24, 0.18)); st.append_from(trunk, 0, Transform3D(Basis(), Vector3(0, 1.7, 0)))
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	for k in 5:
		var s := SphereMesh.new(); s.radius = rng.randf_range(1.4, 2.0); s.height = s.radius * 1.6; s.radial_segments = 8; s.rings = 4
		var at := Vector3(rng.randf_range(-1.1, 1.1), rng.randf_range(4.6, 6.6), rng.randf_range(-1.1, 1.1))
		st.append_from(s, 0, Transform3D(Basis(), at))
	var m := st.commit()
	var mat := StandardMaterial3D.new(); mat.vertex_color_use_as_albedo = true; mat.albedo_color = Color(0.45, 0.62, 0.32); mat.roughness = 0.95
	m.surface_set_material(0, mat)
	return m

static var _imp_sh: Shader
static func _imp_mat(tex: Texture2D) -> ShaderMaterial:
	if _imp_sh == null:
		_imp_sh = Shader.new()
		_imp_sh.code = """shader_type spatial;
render_mode cull_disabled;
uniform sampler2D atlas : source_color, filter_linear_mipmap;
varying float tile;
void vertex() {
	// a Y-axis billboard: the quad turns to the camera about the tree's base; the tile = the camera's side of the tree
	vec3 base = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 to_cam = CAMERA_POSITION_WORLD - base; to_cam.y = 0.0; to_cam = normalize(to_cam);
	vec3 fwd = normalize((MODEL_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz * vec3(1.0, 0.0, 1.0));
	float a = atan(dot(cross(fwd, to_cam), vec3(0.0, 1.0, 0.0)), dot(fwd, to_cam));
	tile = mod(floor((a + 0.7853982) / 1.5707963) + 4.0, 4.0);
	vec3 right = vec3(to_cam.z, 0.0, -to_cam.x);
	float sx = length(MODEL_MATRIX[0].xyz);
	vec3 wp = base + right * VERTEX.x * sx + vec3(0.0, VERTEX.y * length(MODEL_MATRIX[1].xyz), 0.0);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
	NORMAL = (VIEW_MATRIX * vec4(to_cam, 0.0)).xyz;
}
void fragment() {
	vec4 c = texture(atlas, vec2((tile + UV.x) * 0.25, UV.y));
	if (c.a < 0.5) discard;
	ALBEDO = c.rgb; ROUGHNESS = 0.95;
}
"""
	var m := ShaderMaterial.new(); m.shader = _imp_sh; m.set_shader_parameter("atlas", tex)
	return m

var _batches := {}                       ## [species, level, cell] -> [Transform3D]
var body: StaticBody3D

## plant one tree at each point (species + size + yaw from the seed). sizes[k] scales tree k (default 1); max_crown caps
## the crown radius (a street tree on a 4.5 m sidewalk: the wide island trees shrink to fit); colliders = false when the
## caller already has trunk colliders (city2.gd keeps them in its own merged body)
func plant(points: Array, seed: int, sizes := [], max_crown := INF, colliders := true) -> void:
	for st in plant_steps(points, seed, sizes, max_crown, colliders): st.call()

## the same planting as steps (city2.gd's build_async: ≤ 100 trees a step, then the MultiMeshes)
func plant_steps(points: Array, seed: int, sizes := [], max_crown := INF, colliders := true) -> Array:
	var rng := RandomNumberGenerator.new(); rng.seed = seed
	var sp := species()
	var picks := []                                  # (the rng sequence drawn up front: identical to planting in one go)
	for k in points.size():
		var i := rng.randi() % sp.size()
		var s := rng.randf_range(0.85, 1.15) * (float(sizes[k]) if k < sizes.size() else 1.0)
		s = minf(s, max_crown / maxf(float(sp[i].crown), 0.1))
		picks.append([i, points[k], rng.randf() * TAU, s])
	var out := []
	for a in range(0, picks.size(), 100):
		out.append(func(): for pk in picks.slice(a, a + 100): _add(pk[0], pk[1], pk[2], pk[3], colliders))
	out.append(_flush)
	return out

func plant_one(i: int, at: Vector3, yaw := 0.0, scale := 1.0) -> void:
	_add(i % species().size(), at, yaw, scale); _flush()

## the trunk's collider (height 40 % of the tree) — for callers with their own body: city2.gd
static func trunk_of(i: int, s: float) -> Vector2:
	var sp: Dictionary = species()[i]
	return Vector2(sp.trunk * s, sp.h * 0.4 * s)

func _add(i: int, at: Vector3, yaw: float, s: float, collider := true) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), at)
	for lvl in 4:
		var cl := Vector2i(int(floor(at.x / LVL_CELL[lvl])), int(floor(at.z / LVL_CELL[lvl])))
		_batches.get_or_add([i, lvl, cl], []).append(xf)
	if not collider: return
	if body == null:
		body = StaticBody3D.new(); body.name = "TreesSolid"; body.set_meta("surface", "wood")   # (into the tree after its shapes: _flush)
	var sp: Dictionary = species()[i]
	var cs := CollisionShape3D.new(); var cy := CylinderShape3D.new(); cy.radius = sp.trunk * s; cy.height = sp.h * 0.4 * s
	cs.shape = cy; cs.position = at + Vector3(0, cy.height * 0.5, 0); body.add_child(cs)

func _flush() -> void:
	var sp := species()
	for key in _batches:
		var s: Dictionary = sp[key[0]]; var lvl: int = key[1]
		var mesh: Mesh = s.lod0 if lvl == 0 else s.lod1             # (level 3: the LOD1 mesh as LOD0's shadow)
		var mat: Material = null
		if lvl == 2:
			if s.imp == null: continue
			var q := QuadMesh.new(); q.size = s.imp_size; q.center_offset = Vector3(0, s.imp_size.y * 0.5, 0); mesh = q
			mat = _imp_mat(s.imp)
		var xs: Array = _batches[key]
		var c := Vector3.ZERO
		for x in xs: c += x.origin
		c /= xs.size()
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = mesh; mm.instance_count = xs.size()
		for j in xs.size(): mm.set_instance_transform(j, Transform3D(xs[j].basis, xs[j].origin - c))
		var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.position = c; mi.name = "Tree_%s_%d" % [s.name, lvl]
		if mat: mi.material_override = mat
		var r0: float = [0.0, LOD0_END, LOD1_END, 0.0][lvl]; var r1: float = [LOD0_END, LOD1_END, IMP_END, LOD0_END][lvl]
		var far_lod := LOD1_END if s.imp != null else IMP_END                       # (no impostor: LOD1 runs to the end)
		if lvl == 1: r1 = far_lod
		mi.visibility_range_begin = r0; mi.visibility_range_end = r1
		mi.visibility_range_begin_margin = 6.0 if r0 > 0.0 else 0.0; mi.visibility_range_end_margin = 6.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if lvl == 3 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi); Solid.decor(mi)
	_batches.clear()
	if body and body.get_parent() == null: add_child(body)

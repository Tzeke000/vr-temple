extends Node
## LOD KIT (lod-1109, VR-234 — Zeke 11-08: "high, med and low resolution objs for honestly EVERYTHING — even if something is
## far away it's not drawing high res but just low polygon stuff until you get up close"). research/lod_pipeline_2026-11-09.md.
## No autoload references, so headless unit suites can load it. Two mechanical rules for every MeshInstance3D / CSG root that
## enters the tree under a root registered with watch() — now and later (props spawn, cities stream in):
##   1. MESH LODs for CODE-BUILT meshes. Imported .glb/.gltf meshes get theirs from the importer (meshes/generate_lods); a
##      PrimitiveMesh (SphereMesh 64×32 = 4,096 tris, TorusMesh, CylinderMesh …) or an ArrayMesh built in a script had none:
##      it drew every triangle at any distance. A code mesh with ≥ MIN_TRIS gets an ArrayMesh twin with the engine's own
##      LOD chain (ImporterMesh.generate_lods = the importer's meshoptimizer path, in every build incl. release templates:
##      modules/meshoptimizer "on release by default"). Godot picks the level by screen-space error (mesh_lod_threshold,
##      1 px; the quality governor coarsens it) — so near is the full mesh, far is the low one, and nothing visible changes.
##      Twins are cached: identical primitives (class + every property) share ONE twin. If the original is changed later
##      (a script animating a sphere's radius, an ArrayMesh re-filled) its `changed` signal puts the original back for good.
##   2. A FAR RANGE for small things that have none: longest world-space side s < SMALL ⇒ visibility_range_end = s × K
##      (25 m … RANGE_MAX), 10 % hysteresis margin, no fade (no transparency pass). K = 300 ⇒ it leaves at ~0.19° ≈ 3–5 px
##      on a 14–25 px/° headset, and it leaves the SHADOW passes with it (ranges are measured from the camera).
## Never touched: code meshes on a RigidBody3D prop (shards.gd fractures by mesh class), anything already ranged, MultiMesh batches (the city kits range those themselves), skinned / blend-shape /
## custom-format / dynamic-update meshes, anything under a player rig or avatar (Skeleton3D / XROrigin3D) or in group
## "lod_keep", and nodes with meta lod_keep. IRIS_NO_LOD_KIT=1 = A/B off.
const MIN_TRIS := 1000          ## a code mesh with at least this many triangles gets LODs
const SMALL := 8.0              ## m: longest side below this ⇒ a far range (if it has none)
const K := 300.0                ## range = size × K
const RANGE_MIN := 25.0
const RANGE_MAX := 1000.0
const BUDGET_MS := 2.0          ## per frame for the deferred queue (a city chunk adds hundreds of nodes at once)
static var _watcher: Node
static var _twins := {}         ## PrimitiveMesh key → ArrayMesh with LODs (null: can't be lodded) — capped, see twin()
static var _seams := {}         ## imported mesh path → [the original, its seam twin | null] — one per imported mesh
const TWIN_CACHE_MAX := 256     ## (7A perf) primitive twins kept for re-use (a key holds a material id: per-instance ones churn)
static var stats := {"lodded": 0, "ranged": 0, "reverted": 0, "skipped": 0, "twins": 0}
var roots: Array = []
var _queue: Array = []

static func enabled() -> bool: return OS.get_environment("IRIS_NO_LOD_KIT") != "1"

static func watch(root: Node) -> void:
	if root == null or not enabled(): return
	if _watcher == null or not is_instance_valid(_watcher):
		_watcher = (load("res://scripts/lod_kit.gd") as GDScript).new(); _watcher.name = "LodKit"
		var tree := root.get_tree() if root.is_inside_tree() else Engine.get_main_loop() as SceneTree
		if tree == null: return
		tree.node_added.connect(_watcher._on_node_added)
		tree.root.add_child.call_deferred(_watcher)
	if _watcher.roots.has(root): return
	_watcher.roots.append(root)
	for n in root.find_children("*", "GeometryInstance3D", true, false): _watcher._queue.append(n)

func _on_node_added(n: Node) -> void:
	if not (n is MeshInstance3D or n is CSGShape3D): return
	for r in roots:
		if is_instance_valid(r) and r.is_ancestor_of(n):
			_queue.append(n)
			return

func _process(_d: float) -> void:
	if _queue.is_empty(): return
	var t0 := Time.get_ticks_usec()
	while not _queue.is_empty() and Time.get_ticks_usec() - t0 < BUDGET_MS * 1000.0:
		apply(_queue.pop_back())

## both rules on one node (also callable directly: a builder that wants it now)
static func apply(n) -> void:
	if not is_instance_valid(n) or not n.is_inside_tree() or not (n is GeometryInstance3D): return
	if _kept(n): stats.skipped += 1; return
	if n is MeshInstance3D: lod_instance(n as MeshInstance3D)
	if n is MeshInstance3D or (n is CSGShape3D and (n as CSGShape3D).is_root_shape()): far_range(n as GeometryInstance3D)

static func _kept(n: Node) -> bool:
	var p := n
	while p != null:
		if p.is_in_group("lod_keep") or p.has_meta("lod_keep") or p is Skeleton3D or p is XROrigin3D: return true
		p = p.get_parent()
	return false

## rule 2
static func far_range(gi: GeometryInstance3D) -> void:
	if gi.visibility_range_end > 0.0 or gi.visibility_range_begin > 0.0: return
	var ab := gi.get_aabb()
	if ab.size == Vector3.ZERO: return
	var b := gi.global_transform.basis
	var side: float = max(ab.size.x * b.x.length(), max(ab.size.y * b.y.length(), ab.size.z * b.z.length()))
	if side <= 0.0 or side >= SMALL: return
	var end: float = clamp(side * K, RANGE_MIN, RANGE_MAX)
	gi.visibility_range_end = end; gi.visibility_range_end_margin = end * 0.1
	gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	stats.ranged += 1

## rule 1
static func lod_instance(mi: MeshInstance3D) -> void:
	var m := mi.mesh
	if m == null or mi.skin != null: return
	var tw: Mesh
	if m.resource_path == "":
		# a code mesh on a PROP stays as it is: shards.gd skips PrimitiveMeshes when it reads a prop's surfaces to fracture
		# it — an ArrayMesh twin would join the shards (props are small: rule 2's far range covers them)
		var p := mi.get_parent()
		while p != null:
			if p is RigidBody3D: return
			p = p.get_parent()
		tw = twin(m)
	else: tw = seam_twin(m)
	if tw == m: return
	mi.mesh = tw
	stats.lodded += 1
	# (7A perf, p7a-perf-1115) the revert hook must NOT hold the original strongly: a lambda capturing `m`, stored in m's own
	# `changed` signal, is a reference CYCLE — m (and its GPU vertex/index buffers) could never be freed. Every runtime code mesh
	# ≥ MIN_TRIS (each ice ball / icicle / a default 64×32 SphereMesh …) stayed in VRAM for the rest of the session after its node
	# was long gone. A WeakRef keeps the hook working while the original lives (a script that kept it and edits it) and lets it
	# go when nothing else wants it. Guard: unit/session_leak_unit SL5/SL6.
	var wm: WeakRef = weakref(m)
	var wi: WeakRef = weakref(mi)
	var cb := func() -> void:
		var o = wm.get_ref(); var n = wi.get_ref()
		if o != null and n != null and is_instance_valid(n) and (n as MeshInstance3D).mesh == tw: (n as MeshInstance3D).mesh = o; stats.reverted += 1
	m.changed.connect(cb, CONNECT_ONE_SHOT)

## rule 1b — an IMPORTED mesh the importer couldn't simplify (Meshy's auto-unwrap: every UV island edge is a locked border,
## so generate_lods stops at 0–1 levels — dock_xl 15k tris, 0 LODs). The same engine call on a copy WITHOUT the UV/tangent
## arrays welds the seams; its index buffers come back remapped to the ORIGINAL vertex buffer (importer_mesh.cpp "remap the
## LOD indices back"), so they're attached to the full arrays. A seam vertex takes one island's UV in those far levels, so
## they switch SEAM_BIAS× later than their geometric error says; the importer's own levels (good UVs) are kept in front.
const SEAM_MIN_TRIS := 2000
const SEAM_BIAS := 3.0
static func seam_twin(m: Mesh) -> Mesh:
	if not (m is ArrayMesh): return m
	# (7A perf) keyed by the mesh's RESOURCE PATH (stable for the session: one entry per imported mesh, however often its scene
	# is freed + loaded again) — the instance id gave a reloaded model a NEW twin while the old one stayed cached forever.
	# The original is kept beside its twin (it was kept before too, by the revert hook's reference cycle — the import is
	# cached either way; now on purpose and bounded by the number of imported meshes).
	var key := "seam:" + (m.resource_path if m.resource_path != "" else str(m.get_instance_id()))
	if _seams.has(key):
		var c: Array = _seams[key]
		return c[1] if c[1] != null else m
	var out := _build_seam_twin(m as ArrayMesh)
	_seams[key] = [m, out]
	if out != null: stats.twins += 1
	return out if out != null else m

static func _rs_lods(m: Mesh, i: int) -> Array:   # [[edge_length, PackedInt32Array], …] of the importer's own levels
	var d: Dictionary = RenderingServer.mesh_get_surface(m.get_rid(), i)
	var out: Array = []
	var wide: bool = int(d.get("vertex_count", 0)) > 65535
	for l in d.get("lods", []):
		var b: PackedByteArray = l.index_data
		var ix := PackedInt32Array()
		if wide: ix = b.to_int32_array()
		else:
			ix.resize(b.size() / 2)
			for k in ix.size(): ix[k] = b.decode_u16(k * 2)
		out.append([float(l.edge_length), ix])
	return out

static func _build_seam_twin(m: ArrayMesh) -> ArrayMesh:
	if m.get_blend_shape_count() > 0: return null
	var total := 0; var need := false
	for i in m.get_surface_count():
		if m.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES: return null
		var t := m.surface_get_array_index_len(i) / 3
		total += t
		if t >= SEAM_MIN_TRIS and _rs_lods(m, i).size() <= 1: need = true
	if not need: return null
	var out := ArrayMesh.new()
	var gained := false
	for i in m.get_surface_count():
		var arr: Array = m.surface_get_arrays(i)
		if arr[Mesh.ARRAY_BONES] != null or arr[Mesh.ARRAY_NORMAL] == null or arr[Mesh.ARRAY_INDEX] == null: return null
		for c in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			if arr[c] != null: return null
		var own := _rs_lods(m, i)
		var lods := {}
		for l in own: lods[l[0]] = l[1]
		var t0: int = (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
		if t0 / 3 >= SEAM_MIN_TRIS and own.size() <= 1:
			var bare := arr.duplicate()
			for c in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_TANGENT]: bare[c] = null
			var im := ImporterMesh.new(); im.add_surface(Mesh.PRIMITIVE_TRIANGLES, bare)
			im.generate_lods(60.0, 25.0, [])
			var floor_n: int = (own[-1][1] as PackedInt32Array).size() if own.size() > 0 else t0
			var floor_d: float = float(own[-1][0]) if own.size() > 0 else 0.0
			for k in im.get_surface_lod_count(0):
				var ix: PackedInt32Array = im.get_surface_lod_indices(0, k)
				var dist: float = max(im.get_surface_lod_size(0, k) * SEAM_BIAS, floor_d * 1.01)
				if ix.size() < floor_n * 0.75:
					lods[dist] = ix; floor_n = ix.size(); floor_d = dist; gained = true
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], lods)
		out.surface_set_material(i, m.surface_get_material(i))
		out.surface_set_name(i, m.surface_get_name(i))
	if not gained: return null
	if m.custom_aabb != AABB(): out.custom_aabb = m.custom_aabb
	out.resource_name = m.resource_name
	return out

static func _key(m: Mesh) -> String:
	if not (m is PrimitiveMesh): return "id:%d" % m.get_instance_id()
	var k := m.get_class()
	for p in m.get_property_list():
		if p.usage & PROPERTY_USAGE_STORAGE and p.name != "resource_name" and p.name != "resource_local_to_scene":
			var v = m.get(p.name)
			k += "|%s=%s" % [p.name, str(v.get_instance_id()) if v is Object else str(v)]
	return k

static func tri_count(m: Mesh) -> int:
	var t := 0
	if m is PrimitiveMesh:
		var a: Array = (m as PrimitiveMesh).get_mesh_arrays()
		var ix = a[Mesh.ARRAY_INDEX]; var vx = a[Mesh.ARRAY_VERTEX]
		return (ix.size() if ix != null else (vx.size() if vx != null else 0)) / 3
	for i in m.get_surface_count():
		if not (m is ArrayMesh) or (m as ArrayMesh).surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES: continue
		var il := (m as ArrayMesh).surface_get_array_index_len(i) if m is ArrayMesh else 0
		t += (il if il > 0 else ((m as ArrayMesh).surface_get_array_len(i) if m is ArrayMesh else 0)) / 3
	return t

## the LOD'd twin of a code mesh (cached), or the mesh itself when it can't / needn't be lodded
static func twin(m: Mesh) -> Mesh:
	# (7A perf) a CODE ArrayMesh is one of a kind (its key was its instance id — never reused): its twin lives ON the mesh (meta)
	# and goes when the mesh and its last user go. Only PrimitiveMeshes (shared by value: every identical sphere → one twin)
	# are in the static cache, and that cache is capped (TWIN_CACHE_MAX, oldest out; meshes in use keep their twin).
	# (The static dict kept every runtime ArrayMesh's full-copy twin in VRAM for the session.) Guard: session_leak_unit SL4.
	if not (m is PrimitiveMesh):
		if m.has_meta("_lod_twin"):
			var t = m.get_meta("_lod_twin")
			return t if t is Mesh else m
		var o := _build_twin(m)
		m.set_meta("_lod_twin", o if o != null else false)
		if o != null: stats.twins += 1
		return o if o != null else m
	var key := _key(m)
	if _twins.has(key):
		var c = _twins[key]
		return c if c != null else m
	var out := _build_twin(m)
	_twins[key] = out
	while _twins.size() > TWIN_CACHE_MAX: _twins.erase(_twins.keys()[0])
	if out != null: stats.twins += 1
	return out if out != null else m

static func _build_twin(m: Mesh) -> ArrayMesh:
	if not (m is PrimitiveMesh or m is ArrayMesh): return null
	if m is ArrayMesh and (m as ArrayMesh).get_blend_shape_count() > 0: return null
	if tri_count(m) < MIN_TRIS: return null
	var im := ImporterMesh.new()
	var n := m.get_surface_count()
	for i in n:
		if m is ArrayMesh and (m as ArrayMesh).surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES: return null
		var arr: Array = (m as PrimitiveMesh).get_mesh_arrays() if m is PrimitiveMesh else m.surface_get_arrays(i)
		if arr[Mesh.ARRAY_BONES] != null or arr[Mesh.ARRAY_NORMAL] == null: return null
		for c in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
			if arr[c] != null: return null
		if m is ArrayMesh and (m as ArrayMesh).surface_get_format(i) & Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE: return null
		if arr[Mesh.ARRAY_INDEX] == null:      # generate_lods needs an index buffer: weld it (same look, fewer verts)
			var st := SurfaceTool.new(); st.create_from_arrays(arr); st.index(); arr = st.commit_to_arrays()
		var mat: Material = (m as PrimitiveMesh).material if m is PrimitiveMesh else m.surface_get_material(i)
		var nm := (m as ArrayMesh).surface_get_name(i) if m is ArrayMesh else ""
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, mat, nm)
	im.generate_lods(60.0, 25.0, [])
	var lods := 0
	for i in im.get_surface_count(): lods = max(lods, im.get_surface_lod_count(i))
	if lods == 0: return null
	var out := im.get_mesh()
	if m is PrimitiveMesh and (m as PrimitiveMesh).custom_aabb != AABB(): out.custom_aabb = (m as PrimitiveMesh).custom_aabb
	elif m is ArrayMesh and (m as ArrayMesh).custom_aabb != AABB(): out.custom_aabb = (m as ArrayMesh).custom_aabb
	out.resource_name = m.resource_name
	return out

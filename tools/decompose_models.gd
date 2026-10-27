extends SceneTree
## COLLIDER = THE SHAPE (Zeke 10-26: "a cup shouldn't have a cylinder collider — the collider should be the exact same shape as
## the 3D object"). A moving body can't use the triangle mesh itself (Jolt/Godot: concave shapes are static-only), so every prop
## model is split OFFLINE into convex pieces that hug it (V-HACD, the engine's own MeshInstance3D.create_multiple_convex_collisions)
## and saved beside the model as <name>.glb.hulls.json; prop.gd uses them instead of one closed hull per mesh. A mug gets a real
## hollow + handle hole, a bowl a real dish, a helmet a real inside.
##   godot --headless --path . -s tools/decompose_models.gd [-- res://props/x/x.glb …]   (no args = every props/**/*.glb)
## Per mesh: {"hulls": [[x,y,z, …] per hull, mesh-local], "mesh_volume": the mesh's
## own enclosed volume (divergence theorem; 0 if it isn't closed)}. COL_ proxy meshes are ignored here and dropped by prop.gd when pieces exist.

var MAX_HULLS := int(OS.get_environment("DEC_HULLS")) if OS.get_environment("DEC_HULLS") != "" else 32
var RESOLUTION := int(OS.get_environment("DEC_RES")) if OS.get_environment("DEC_RES") != "" else 400000
var CONCAVITY := float(OS.get_environment("DEC_CONC")) if OS.get_environment("DEC_CONC") != "" else 0.0015
var VERTS := int(OS.get_environment("DEC_VERTS")) if OS.get_environment("DEC_VERTS") != "" else 64

func _init() -> void:
	var files: Array = []
	var args := OS.get_cmdline_user_args()
	if args.is_empty(): _scan("res://props", files)
	else: files = args
	var n := 0
	for f in files:
		if _do(str(f)): n += 1
	print("[decompose] wrote ", n, " / ", files.size())
	quit()

func _scan(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null: return
	for s in d.get_directories(): _scan(dir + "/" + s, out)
	for f in d.get_files():
		if f.ends_with(".glb"): out.append(dir + "/" + f)

func _do(path: String) -> bool:
	var ps = load(path)
	if not (ps is PackedScene): print("[decompose] skip (not a scene) ", path); return false
	var inst: Node = ps.instantiate()
	root.add_child(inst)
	var all := inst.find_children("*", "MeshInstance3D", true, false)
	all = all.filter(func(m): return not str(m.name).begins_with("COL_"))   # (hand-made COL_ proxies are superseded: the VISUAL mesh is the shape)
	if OS.get_environment("DEC_EXPORT") != "":                         # → OBJ per mesh for tools/coacd_models.py (CoACD)
		var dir := OS.get_environment("DEC_EXPORT").path_join(path.get_file().get_basename())
		DirAccess.make_dir_recursive_absolute(dir)
		var idx := {}
		var k := 0
		for mi in all:
			var m := mi as MeshInstance3D
			if m.mesh == null: continue
			var fn := "%d.obj" % k; k += 1
			idx[fn] = str(inst.get_path_to(m))
			var of := FileAccess.open(dir.path_join(fn), FileAccess.WRITE)
			var base := 1
			for si in m.mesh.get_surface_count():
				var a := m.mesh.surface_get_arrays(si)
				var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]; var ix = a[Mesh.ARRAY_INDEX]
				for v in vs: of.store_line("v %f %f %f" % [v.x, v.y, v.z])
				var n: int = (ix as PackedInt32Array).size() if ix != null else vs.size()
				for i in range(0, n - 2, 3):
					var i0: int = ix[i] if ix != null else i; var i1: int = ix[i + 1] if ix != null else i + 1; var i2: int = ix[i + 2] if ix != null else i + 2
					of.store_line("f %d %d %d" % [base + i0, base + i2, base + i1])     # (Godot winds CW → OBJ CCW)
				base += vs.size()
			of.close()
		var jf := FileAccess.open(dir.path_join("index.json"), FileAccess.WRITE)
		jf.store_string(JSON.stringify({"glb": path, "meshes": idx})); jf.close()
		inst.queue_free()
		return true
	var out := {"v": 1, "tool": "V-HACD max %d res %d concavity %s" % [MAX_HULLS, RESOLUTION, CONCAVITY], "meshes": {}}
	var t0 := Time.get_ticks_msec()
	var hulls_total := 0
	for mi in all:
		var m := mi as MeshInstance3D
		if m.mesh == null: continue
		var st := MeshConvexDecompositionSettings.new()
		st.max_convex_hulls = MAX_HULLS; st.resolution = RESOLUTION; st.max_concavity = CONCAVITY; st.max_num_vertices_per_convex_hull = VERTS
		for c in m.get_children(): c.free()
		m.create_multiple_convex_collisions(st)
		var hl := []
		for cs in m.find_children("*", "CollisionShape3D", true, false):
			var sh = (cs as CollisionShape3D).shape
			if not (sh is ConvexPolygonShape3D): continue
			# the shapes sit under a StaticBody child of the mesh: bring their points into the MESH's own frame
			var xf: Transform3D = _rel(m, cs)   # (not global_transform: in _init the scene isn't in the tree yet)
			var pts := PackedFloat32Array()
			for p in (sh as ConvexPolygonShape3D).points:
				var q: Vector3 = xf * p
				pts.append_array([snappedf(q.x, 0.00001), snappedf(q.y, 0.00001), snappedf(q.z, 0.00001)])
			hl.append(pts)
		hulls_total += hl.size()
		out.meshes[str(inst.get_path_to(m))] = {"hulls": hl, "mesh_volume": _mesh_volume(m.mesh)}
	var f := FileAccess.open(path + ".hulls.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	print("[decompose] ", path, ": ", all.size(), " meshes → ", hulls_total, " hulls in ", Time.get_ticks_msec() - t0, " ms")
	inst.queue_free()
	return true

## n's transform in a's frame (walk the parents — works outside the tree)
static func _rel(a: Node, n: Node) -> Transform3D:
	var t := Transform3D()
	while n != a and n != null:
		if n is Node3D: t = (n as Node3D).transform * t
		n = n.get_parent()
	return t

## the enclosed volume of a closed mesh (0 if it leaks) — the divergence theorem over every surface's triangles
static func _mesh_volume(mesh: Mesh) -> float:
	var v := 0.0
	for s in mesh.get_surface_count():
		var a := mesh.surface_get_arrays(s)
		var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var ix = a[Mesh.ARRAY_INDEX]
		var n: int = (ix as PackedInt32Array).size() if ix != null else vs.size()
		for i in range(0, n - 2, 3):
			var p0: Vector3 = vs[ix[i]] if ix != null else vs[i]
			var p1: Vector3 = vs[ix[i + 1]] if ix != null else vs[i + 1]
			var p2: Vector3 = vs[ix[i + 2]] if ix != null else vs[i + 2]
			v += p0.dot(p1.cross(p2)) / 6.0
	return absf(v)

extends SceneTree
## SERVER STRIP CHECK (srvexport-1104): an exported LinuxServer pack, loaded by the EDITOR binary (an export TEMPLATE ignores
## -s and boots the game) —
##   godot --headless --main-pack BUILD/VRIrisServer.pck -s …/server_strip_check.gd -- [--expect-stripped] [--world --server --port=P]
## (the voice GDExtension isn't loaded that way ⇒ twovoip is proven by the real template's "[voice] ready" — server_mem.sh)
## SS2 every exported scene instantiates; NO mesh in any of them is a PlaceholderMesh (the server builds colliders from them)
## SS3 FINGERPRINT: mesh count / face count / collision-shape count over every scene — must be IDENTICAL between the normal
##     and the stripped export (print it from both and compare)
## SS4 (--expect-stripped) image textures ARE placeholders with their size kept (the saving actually happened)
## SS5 (--world, + the game's --server --port=P, XDG_DATA_HOME with the server key) the REAL world built as the server: every
##     collider the scripts make at run time (hulls/trimeshes from meshes) → FINGERPRINT SS5 — must match between exports

var fails := 0

func _ok(c: bool, id: String, msg: String) -> void:
	print("%s %s %s" % ["PASS" if c else "FAIL", id, msg])
	if not c: fails += 1

func _scenes(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null: return
	d.include_hidden = false
	for f in d.get_files():
		var p := dir.path_join(f)
		for suf in [".tscn.remap", ".scn.remap", ".glb.import", ".gltf.import", ".vrm.import", ".blend.import", ".fbx.import"]:
			if p.ends_with(suf): out.append(p.trim_suffix(".remap").trim_suffix(".import"))
		if p.ends_with(".scn") and not p.ends_with(".remap"): out.append(p)
	for s in d.get_directories():
		if s.begins_with(".") or s == "android": continue
		_scenes(dir.path_join(s), out)

func _initialize() -> void:
	if "--world" in OS.get_cmdline_user_args():
		change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
		create_timer(float(OS.get_environment("SS_WORLD_WAIT")) if OS.get_environment("SS_WORLD_WAIT") != "" else 30.0).timeout.connect(_world_fp)
		return
	var stripped := "--expect-stripped" in OS.get_cmdline_user_args()
	var paths: Array = []
	_scenes("res://", paths)
	paths.sort()
	var n_mesh := 0; var n_faces := 0; var n_shapes := 0; var n_ph_mesh := 0; var ph_where := []; var bad_load := []
	var n_tex := 0; var n_ph_tex := 0; var n_ph_sized := 0
	for p in paths:
		var ps = ResourceLoader.load(p, "PackedScene")
		if not (ps is PackedScene):
			bad_load.append(p); continue
		var root: Node = (ps as PackedScene).instantiate()
		if root == null:
			bad_load.append(p); continue
		var st: Array = [root]
		while not st.is_empty():
			var nd: Node = st.pop_back()
			st.append_array(nd.get_children(true))
			if nd is MeshInstance3D and (nd as MeshInstance3D).mesh != null:
				var m: Mesh = (nd as MeshInstance3D).mesh
				n_mesh += 1
				if m is PlaceholderMesh:
					n_ph_mesh += 1
					if ph_where.size() < 5: ph_where.append("%s:%s" % [p, root.get_path_to(nd)])
				else:
					n_faces += m.get_faces().size() / 3
				for s in m.get_surface_count():
					var mat := (nd as MeshInstance3D).get_active_material(s)
					if mat is BaseMaterial3D and (mat as BaseMaterial3D).albedo_texture != null:
						n_tex += 1
						var t: Texture2D = (mat as BaseMaterial3D).albedo_texture
						if t is PlaceholderTexture2D:
							n_ph_tex += 1
							if t.get_width() > 0 and t.get_height() > 0: n_ph_sized += 1
			if nd is CollisionShape3D and (nd as CollisionShape3D).shape != null:
				n_shapes += 1
		root.free()
	_ok(bad_load.is_empty(), "SS2a", "%d scenes instantiate (failed: %s)" % [paths.size(), str(bad_load.slice(0, 5))])
	_ok(n_ph_mesh == 0, "SS2b", "%d MeshInstances, %d PlaceholderMesh %s" % [n_mesh, n_ph_mesh, str(ph_where)])
	print("FINGERPRINT SS3 scenes=%d meshes=%d faces=%d shapes=%d" % [paths.size(), n_mesh, n_faces, n_shapes])
	if stripped:
		_ok(n_tex > 0 and n_ph_tex == n_tex and n_ph_sized == n_ph_tex, "SS4", "albedo textures %d, placeholders %d (sized %d)" % [n_tex, n_ph_tex, n_ph_sized])
	else:
		print("INFO SS4 albedo textures %d, placeholders %d" % [n_tex, n_ph_tex])
	print("server_strip_check: %d fail" % fails)
	quit(1 if fails else 0)

func _world_fp() -> void:
	var by := {}      # shape class → [count, size measure]
	var n_bodies := 0; var n_empty := 0; var empty_where := []
	var st: Array = [root]
	while not st.is_empty():
		var nd: Node = st.pop_back()
		st.append_array(nd.get_children(true))
		if nd is CollisionObject3D: n_bodies += 1
		if nd is CollisionShape3D:
			var sh: Shape3D = (nd as CollisionShape3D).shape
			var k := sh.get_class() if sh else "null"
			var m := 0
			if sh is ConcavePolygonShape3D: m = (sh as ConcavePolygonShape3D).get_faces().size()
			elif sh is ConvexPolygonShape3D: m = (sh as ConvexPolygonShape3D).points.size()
			if sh == null or ((sh is ConcavePolygonShape3D or sh is ConvexPolygonShape3D) and m == 0):
				n_empty += 1
				if empty_where.size() < 8: empty_where.append(str(root.get_path_to(nd)))
			if not by.has(k): by[k] = [0, 0]
			by[k][0] += 1; by[k][1] += m
	var keys := by.keys(); keys.sort()
	var parts := []
	for k in keys: parts.append("%s=%d/%d" % [k, by[k][0], by[k][1]])
	print("FINGERPRINT SS5 bodies=%d %s" % [n_bodies, " ".join(parts)])
	_ok(n_empty == 0, "SS5", "%d empty mesh-derived shapes %s" % [n_empty, str(empty_where)])
	quit(1 if fails else 0)

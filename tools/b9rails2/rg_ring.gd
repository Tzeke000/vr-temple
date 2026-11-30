extends SceneTree
## (b9rails2-1124, Zeke 09:0x) MEASURE the railgun eyepiece's GREEN RING on its mesh: every triangle near the eyepiece axis (r < 30 mm,
## z −0.02..0.01) whose texture at its centroid is green (bright glass OR the tinted rim: g > r + 0.08 and g > b + 0.05) — prints a
## radial histogram (mm) per kind + the outer radius and z of each. Read-only.   godot --headless --path <project> -s tools/b9rails2/rg_ring.gd
func _init() -> void:
	await process_frame
	var FA = load("res://scripts/firearm.gd")
	var L: Dictionary = FA.LAYOUT["railgun"]
	var eye: Vector3 = L.scope_eye
	var root: Node3D = (load(str(L.glb)) as PackedScene).instantiate()
	get_root().add_child(root)
	await process_frame
	var rows := {"glass": [], "tint": [], "other": []}
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		for si in m.mesh.get_surface_count():
			var mat = m.get_active_material(si)
			var img: Image = null
			if mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_texture: img = (mat as StandardMaterial3D).albedo_texture.get_image()
			if img and img.is_compressed(): img.decompress()
			var arr := m.mesh.surface_get_arrays(si)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var uv = arr[Mesh.ARRAY_TEX_UV]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vs.size()))
			var x: Transform3D = root.global_transform.affine_inverse() * m.global_transform
			for i in range(0, idx.size(), 3):
				var a := x * vs[idx[i]]; var b := x * vs[idx[i + 1]]; var d := x * vs[idx[i + 2]]
				var c3 := (a + b + d) / 3.0
				if c3.z < eye.z - 0.02 or c3.z > eye.z + 0.01: continue
				var rr := 0.0
				for p in [a, b, d]: rr = maxf(rr, Vector2(p.x - eye.x, p.y - eye.y).length())
				if rr > 0.03: continue
				var kind := "other"
				if img and uv != null:
					var u: Vector2 = ((uv as PackedVector2Array)[idx[i]] + (uv as PackedVector2Array)[idx[i + 1]] + (uv as PackedVector2Array)[idx[i + 2]]) / 3.0
					var c: Color = img.get_pixel(clampi(int(fposmod(u.x, 1.0) * img.get_width()), 0, img.get_width() - 1), clampi(int(fposmod(u.y, 1.0) * img.get_height()), 0, img.get_height() - 1))
					if c.g >= 0.7 and c.g > c.r + 0.2 and c.g > c.b + 0.2: kind = "glass"
					elif c.g > c.r + 0.08 and c.g > c.b + 0.05: kind = "tint"
					if kind != "other": pass
				var nz: float = absf((b - a).cross(d - a).normalized().z)
				rows[kind].append([snappedf(rr * 1000.0, 0.1), snappedf(c3.z, 0.0001), snappedf(nz, 0.01)])
	for k in rows:
		var rs: Array = rows[k]
		rs.sort_custom(func(p, q): return p[0] < q[0])
		var mx := 0.0; var zs := {}
		for r in rs: mx = maxf(mx, float(r[0])); zs[snappedf(float(r[1]), 0.001)] = true
		print("RING %s: %d tris, outer r %.1f mm, z levels %s, sample %s" % [k, rs.size(), mx, str(zs.keys()), str(rs.slice(maxi(0, rs.size() - 8)))])
	quit(0)

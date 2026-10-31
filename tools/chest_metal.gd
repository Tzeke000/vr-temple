extends SceneTree
## (10-31) one-off: which triangles of the chest body are IRON (bands, corners, hasp) — from the baked ORM map's metallic
## channel (glTF ORM: B = metallic) at each triangle's UV centroid. Writes props/chest/chest_metal.json = triangle centroids
## in the chest body's frame + a 0/1 flag, for Pierce.mat_of(collider, point) (a stab on a band is a stab into iron).
##   godot --headless --path . -s res://tools/chest_metal.gd
func _init() -> void:
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://props/chest/chest_chest_orm.png"))
	var inst: Node3D = load("res://props/chest/chest.glb").instantiate()
	var body: MeshInstance3D = null
	for c in inst.get_children():
		if c.name == "chest_body": body = c
	var mdt := MeshDataTool.new(); mdt.create_from_surface(body.mesh, 0)
	var pts := []; var metal := 0
	for f in mdt.get_face_count():
		var p := Vector3.ZERO; var uv := Vector2.ZERO
		for k in 3:
			var vi := mdt.get_face_vertex(f, k); p += mdt.get_vertex(vi) / 3.0; uv += mdt.get_vertex_uv(vi) / 3.0
		var px := img.get_pixel(clampi(int(uv.x * img.get_width()), 0, img.get_width() - 1), clampi(int(uv.y * img.get_height()), 0, img.get_height() - 1))
		var m := 1 if px.b > 0.5 else 0
		metal += m
		p = body.transform * p
		pts.append([snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001), m])
	var fh := FileAccess.open("res://props/chest/chest_metal.json", FileAccess.WRITE)
	fh.store_string(JSON.stringify({"src": "chest_chest_orm.png B>0.5 at triangle UV centroids", "pts": pts}))
	print("chest_metal: %d triangles, %d iron (%.0f %%)" % [pts.size(), metal, 100.0 * metal / max(pts.size(), 1)])
	quit()

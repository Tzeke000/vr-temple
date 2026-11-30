@tool
extends EditorScenePostImport
## NEAR-TIER CITY CARS (vehicles-1105, tools/city_cars/build_cars_hd.py): materials finished at import by their ROLE name.
##   <car>_paint   car paint: a glossy clear coat over the base (glTF has no clearcoat for Godot's importer), DOUBLE-SIDED
##                 (the shell is one-sided — from inside the cabin, through a window, the roof's underside must not vanish)
##   <car>_glass*  thin dark tinted see-through, sharp reflection, seen from inside too
##   <car>_flat_*  the merged untextured parts: colour rides the vertex colour
##   car_seat / car_trim   the own-made cabin
## Every surface stays opaque-sorted except the glass. No LODs (meshes/generate_lods=false in the .import): Godot's
## auto-LOD on these + the quality governor's mesh_lod_threshold was half of "not rendered at all" (Zeke 11-04).
func _post_import(scene: Node) -> Object:
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null: continue
			var n := str(mat.resource_name)
			if n.ends_with("_paint"):
				mat.clearcoat_enabled = true; mat.clearcoat = 1.0; mat.clearcoat_roughness = 0.08
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			elif "_glass" in n:
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				var c := mat.albedo_color
				mat.albedo_color = Color(c.r * 0.25 + 0.01, c.g * 0.25 + 0.015, c.b * 0.25 + 0.02, 0.55)
				mat.metallic = 0.0; mat.roughness = 0.04; mat.metallic_specular = 0.6
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			elif "_flat_" in n:
				mat.vertex_color_use_as_albedo = true; mat.albedo_color = Color.WHITE
			elif n == "car_seat" or n == "car_trim":
				mat.vertex_color_use_as_albedo = false
	return scene

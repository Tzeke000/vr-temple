@tool
extends EditorScenePostImport
## CLIENT 10-31 (Zeke: "the CAR looks bad — like it's not rendered"): the city car's materials, set at IMPORT so the game
## just draws the model (prop.gd untouched). glTF gives albedo (baked AO) + the metal-rough map; Godot's glTF importer has no
## clearcoat, so: PAINT = a dielectric base under a glossy clear coat (real car paint), GLASS = thin dark tinted see-through
## with a sharp reflection, LAMPS = glossy lenses (parked: unlit), WHEELS = the map's rubber + chrome rims as-is.
## Every car mesh also sits on visual layer 20 (CAR_LAYER) so its own reflection probe (car_probe.gd) doesn't capture the car
## from inside; cameras and mirrors draw layer 20 (they cull only 2/4/8).
const CAR_LAYER := 1 << 19

func _post_import(scene: Node) -> Object:
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		m.layers = 1 | CAR_LAYER
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null: continue
			match mat.resource_name:
				"car_body":
					mat.clearcoat_enabled = true; mat.clearcoat = 1.0; mat.clearcoat_roughness = 0.06
					mat.roughness = 1.0                      # × the map: paint 0.1, satin trim 0.6, rubber seals 0.9
					mat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
					mat.cull_mode = BaseMaterial3D.CULL_DISABLED      # (vehicles-1105) one-sided shell: the roof seen from the cabin
				"car_glass":
					mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					mat.albedo_color = Color(0.015, 0.02, 0.025, 0.62)
					mat.metallic = 0.0; mat.roughness = 0.03; mat.metallic_specular = 0.6
					mat.cull_mode = BaseMaterial3D.CULL_DISABLED      # seen from inside the car too
					m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				"car_lamps":
					mat.roughness = 0.04; mat.metallic = 0.0         # (no emission: the map's tail lamps are white — they'd glow white)
	var probe := ReflectionProbe.new(); probe.name = "CarProbe"
	probe.set_script(load("res://props/car_sedan/car_probe.gd"))
	scene.add_child(probe); probe.owner = scene
	return scene

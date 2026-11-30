@tool
extends EditorScenePostImport
## FLYING CARS' LIGHT GLOWS (vehicles-1105, Zeke 11-04 "one flying car had headlight AND tail-light problems"): a material
## the glTF marks see-through whose texture has NO alpha channel is a GLOW ATLAS made for additive blending (the glider's
## head-light flare + tail bars + fan blades on black). Alpha-blended at alpha 1 it drew opaque black boards with a glow
## painted on (two off the nose, two big red ones off the tail). Here: ADDITIVE + unshaded, no shadow, both sides — black
## adds nothing, the glow lights up. (tools/flycars/fix_lights.py did the far copy + the raven's red head-lamps.)
func _post_import(scene: Node) -> Object:
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		for s in m.mesh.get_surface_count():
			var mat := m.mesh.surface_get_material(s) as StandardMaterial3D
			if mat == null or mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED or mat.albedo_texture == null: continue
			var img := mat.albedo_texture.get_image()
			if img == null or img.detect_alpha() != Image.ALPHA_NONE: continue
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			mat.albedo_color = Color(1.5, 1.5, 1.5, 1.0)        # (a lamp: a little over 1 so it reads as light, not paint)
			mat.set_meta("glow_additive", true)
	return scene

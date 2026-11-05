@tool
extends EditorExportPlugin
## (srvexport-1104) THE TEMPLE SERVER DOESN'T DRAW: a preset with dedicated_server=true (only LinuxServer) exports every IMAGE texture as a size-only placeholder. The headless dummy renderer otherwise keeps every
## decompressed Image in RAM: ~1.1 GB of a ~1.15 GB server that never shows a pixel (coop5b 11-04).
## Why not Godot's own "Strip Visuals" (export_filter="customized")? It calls create_placeholder() on EVERYTHING that has
## it — Mesh → PlaceholderMesh (an AABB, no faces) and Material too — and the server builds colliders from imported meshes
## at run time (prop.gd convex hulls, solid.gd/edm_stage/pedestal trimesh, floor_lever, robot_arm, fountain, temple_decor,
## training, shards' fracture, cloth arrays, avatar bones). Those would silently go empty. Here ONLY image data goes:
## meshes, materials (their texture slots get the placeholder), shapes, audio, scripts, JSON all ship as they are.
## Procedural textures (Gradient/Curve/Noise…) are made by scripts at run time and aren't touched; they're tiny anyway.
## KEEP = res:// paths (file or folder prefix) of textures the server must READ (get_image() etc.) — none today.

const KEEP: PackedStringArray = []
const STRIP_CLASSES: PackedStringArray = ["CompressedTexture2D", "CompressedTexture3D", "CompressedTexture2DArray",
	"CompressedCubemap", "CompressedCubemapArray", "ImageTexture", "ImageTexture3D", "Texture2DArray", "Cubemap",
	"CubemapArray", "PortableCompressedTexture2D"]

var _on := false
var _cur := ""        # the last resource WITH a path: embedded sub-resources (path "") belong to it (like Godot's own plugin)
var _n := 0

func _get_name() -> String:
	return "IrisServerStripTextures"

func _get_customization_configuration_hash() -> int:
	return hash(["strip_textures v1", KEEP, STRIP_CLASSES])

func _server(_features: PackedStringArray) -> bool:
	# the preset's own flag: the "dedicated_server" FEATURE isn't in the list the customize hooks get (seen on 4.7.2)
	var pr := get_export_preset()
	return pr != null and pr.is_dedicated_server()

func _begin_customize_resources(_platform: EditorExportPlatform, features: PackedStringArray) -> bool:
	_on = _server(features)
	_n = 0
	_cur = ""
	return _on

func _begin_customize_scenes(_platform: EditorExportPlatform, features: PackedStringArray) -> bool:
	return _server(features)    # only to learn which scene the embedded textures belong to (_customize_scene)

func _customize_scene(_scene: Node, path: String) -> Node:
	_cur = path
	return null

func _customize_resource(resource: Resource, path: String) -> Resource:
	if not _on or resource == null:
		return null
	if path != "":
		_cur = path
	if not (resource.get_class() in STRIP_CLASSES):
		return null
	for k in KEEP:
		if _cur.begins_with(k):
			return null
	_n += 1
	return resource.create_placeholder()

func _end_customize_resources() -> void:
	if _on:
		print("[server_export] %d image textures exported as placeholders (meshes/materials/shapes kept)" % _n)
	_on = false

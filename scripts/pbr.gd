class_name PBR
## Scanned CC0 materials (Poly Haven / ambientCG, 1K) with WORLD-SPACE triplanar mapping, so
## procedural primitives (cylinders, boxes, rings) get a consistent stone/wood scale without UVs.
## Cached per (name, scale, tint).
static var _cache := {}

static func mat(name: String, meters_per_tile := 2.0, tint := Color.WHITE) -> StandardMaterial3D:
	var key := "%s|%.2f|%s" % [name, meters_per_tile, tint.to_html()]
	if _cache.has(key): return _cache[key]
	var base := "res://textures/%s/" % name
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(base + "diff.jpg")
	m.albedo_color = tint
	if ResourceLoader.exists(base + "nor.jpg"):
		m.normal_enabled = true; m.normal_texture = load(base + "nor.jpg"); m.normal_scale = 1.0
	if ResourceLoader.exists(base + "rough.jpg"):
		m.roughness_texture = load(base + "rough.jpg"); m.roughness = 1.0
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE
	if ResourceLoader.exists(base + "ao.jpg"):
		m.ao_enabled = true; m.ao_texture = load(base + "ao.jpg"); m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE
	m.uv1_triplanar = true; m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE / meters_per_tile
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.resource_name = name                      # (Surfaces reads it: sandstone → stone, wood → wood …)
	_cache[key] = m
	return m

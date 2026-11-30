extends RefCounted
## (temple9-1123, DK-9-T) THE ELEMENT TEMPLES' MATERIALS — one table for the court (power_temple.gd) AND its gym (temple_gym.gd),
## so the whole temple is built of what fits its element (Zeke VR 11-22 22:12:28 / 22:24:31 / 22:24:59 / 22:25:39 / 22:26:19):
##   · EARTH = DIRT + STONE, MATTE ("all like wood, not dirt … they're SHINY, they reflect"): rock scans, low specular, full roughness
##   · FIRE  = SKYRITE — LUMEN's own stronger steel (headset_notes_2026-11-13 13:50 "tower metal = SKYRITE", Zeke picked): a cool
##             blue-grey brushed metal that takes a while to heat, never wood / dirt
##   · WATER = its own identity: pale sea-glass marble walls over a deep blue-green floor (cool, wet-looking, not the earth stone)
## Anything else (a future element) falls back to the old shared sandstone/travertine.

static var _cache := {}

## {wall, floor, trim} materials for element `el`
static func mats(el: String) -> Dictionary:
	if _cache.has(el): return _cache[el]
	var out := {}
	match el:
		"earth":
			out.wall = _matte(PBR.mat("rock_earth", 2.2, Color(0.78, 0.68, 0.55)))
			out.floor = _matte(PBR.mat("rock_earth2", 2.0, Color(0.62, 0.5, 0.38)))
			out.trim = _matte(PBR.mat("rock_earth", 1.2, Color(0.55, 0.47, 0.38)))
		"fire":
			# (stills 11-23: metallic 0.85 read near-BLACK wherever nothing bright reflects in it) a lighter, less mirror-like skyrite
			out.wall = _metal(PBR.mat("metal_brushed", 1.6, Color(0.8, 0.86, 0.96)), 0.62, 0.5)
			out.floor = _metal(PBR.mat("metal_brushed", 1.0, Color(0.52, 0.56, 0.64)), 0.6, 0.6)
			out.trim = _metal(PBR.mat("metal_brushed", 0.8, Color(0.88, 0.92, 1.0)), 0.7, 0.4)
		"water":
			out.wall = PBR.mat("marble", 2.0, Color(0.74, 0.88, 0.93))
			out.floor = PBR.mat("marble", 2.5, Color(0.36, 0.56, 0.62))
			out.trim = PBR.mat("ice", 1.5, Color(0.8, 0.93, 1.0))
		_:
			out.wall = PBR.mat("sandstone", 2.0, Color(0.66, 0.52, 0.38))
			out.floor = PBR.mat("travertine", 2.5, Color(0.6, 0.5, 0.4))
			out.trim = out.wall
	_cache[el] = out
	return out

## a MATTE copy: full roughness, low specular — no sheen under the torches (earth)
static func _matte(m: StandardMaterial3D) -> StandardMaterial3D:
	var d: StandardMaterial3D = m.duplicate()
	d.roughness_texture = null; d.roughness = 1.0; d.metallic = 0.0; d.metallic_specular = 0.12
	d.resource_name = m.resource_name
	return d

## a METAL copy (skyrite)
static func _metal(m: StandardMaterial3D, metallic: float, rough: float) -> StandardMaterial3D:
	var d: StandardMaterial3D = m.duplicate()
	d.metallic = metallic; d.roughness = rough; d.metallic_specular = 0.5
	d.resource_name = m.resource_name
	return d

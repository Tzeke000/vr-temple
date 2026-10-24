extends "res://scripts/water_tub.gd"
## The fountain basin's water: water_tub.gd's buoyancy (Archimedes + water drag, applied by whoever simulates the prop) in a
## CIRCLE of `radius` instead of the tub's rectangle, and without the tub's tiles/sign (the fountain draws itself).
## The surface sits water_tub.LEVEL (0.32 m) above this node.
var radius := 1.0

func _ready() -> void:
	pass                                         # no tub walls / water box / sign — the fountain has its own

func _inside_xz(local: Vector3, margin: float) -> bool:
	return Vector2(local.x, local.z).length() < radius + margin

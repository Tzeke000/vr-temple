extends "res://scripts/fountain_water.gd"
## (temple9-1123, DK-9-T) a RECTANGULAR open water: the water gym's RIVER and its WATERFALL (Zeke VR 11-22 22:20:12 "a WATERFALL you
## can also PULL water from", 22:20:27 "a RIVER flowing through the water gym"). fountain_water.gd's water (group water_body: Water
## .surface_at ⇒ draw / splash / buoyancy, like every pool) in a box of half_x × half_z instead of a circle. `top` = the surface's
## height above this node (water_tub.LEVEL by default): a waterfall's is the lip it falls from, so a palm anywhere along the
## falling sheet is IN water (it draws). Buoyancy stays water_tub's (the lowest LEVEL m).
var half_x := 1.0
var half_z := 1.0
var top := 0.32

func surface_y() -> float:
	return global_position.y + top

func _inside_xz(local: Vector3, margin: float) -> bool:
	return absf(local.x) < half_x + margin and absf(local.z) < half_z + margin

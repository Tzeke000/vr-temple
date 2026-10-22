extends Node3D
## The pressing volume of a VR hand: a capsule from the palm out past the fingertips (aim pose:
## -Z points forward). press_button.gd reads every node in group "hand_presser".
var radius := 0.045
var controller: XRController3D

func _ready() -> void:
	add_to_group("hand_presser")

func get_segment() -> Array:
	return [to_global(Vector3(0, 0, 0.04)), to_global(Vector3(0, 0, -0.12))]

func buzz() -> void:
	if controller: controller.trigger_haptic_pulse("haptic", 0.0, 0.6, 0.08, 0.0)

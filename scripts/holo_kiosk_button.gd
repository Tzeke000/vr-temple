extends StaticBody3D
## One LIVE button on a hologram kiosk's panel (holo_kiosk.gd): the VR laser + trigger (XR Tools pointer events on the UI
## layer — the same as point_button.gd and the big menu), desktop look + click (player_flat → point_press). The fingertip
## poke is the kiosk's own check (holo_kiosk.gd poke_step).
var kiosk: Node
var id := ""

func pointer_event(e) -> void:
	if e.event_type == XRToolsPointerEvent.Type.PRESSED: _fire("laser")

## desktop click / VR trigger (the same entry point_button.gd has)
func point_press() -> void:
	_fire("click")

func _fire(how: String) -> void:
	Haptics.click()
	if kiosk and is_instance_valid(kiosk): kiosk.press(id, how)

extends Node3D
## HELD PRESSER (guns8d-1121, DK-8D-0 item 7 — Zeke VR 11-21: "a held gun doesn't press buttons"). BONELAB's held gun is a normal body
## whose colliders push buttons (spec bonelab_gun_system_2026-11-21.md §8). Ours: every button reads "hand_presser" capsules (press_button,
## stage_fader) or fingertip points (holo_kiosk) — and a held prop is on Layers.HELD, which press_button's PROPS-only weight query never
## sees (and a weight test isn't a push anyway). The class fix: while a prop with a press segment (prop.press_segment(): a gun's BORE, the
## receiver → the muzzle face) is held in a hand, this node is in group "hand_presser" (+ "held_presser") with that segment, so EVERY
## button that a fingertip presses, the barrel presses too (depth, not weight). Guard: harness unit/guns8d_unit.gd K1–K3.
var item: Node3D
var radius := 0.012

func get_segment() -> Array:
	if item == null or not is_instance_valid(item): return [global_position, global_position]
	var s: Array = item.press_segment()
	radius = float(s[2]) if s.size() > 2 else 0.012
	return [s[0], s[1]]

func buzz() -> void:
	if item and is_instance_valid(item) and item.has_method("press_buzz"): item.press_buzz()

func set_on(on: bool) -> void:
	if on == is_in_group("hand_presser"): return
	if on: add_to_group("hand_presser"); add_to_group("held_presser")
	else: remove_from_group("hand_presser"); remove_from_group("held_presser")

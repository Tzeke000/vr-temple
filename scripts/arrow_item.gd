extends "res://scripts/prop.gd"
## A real ARROW you pick up (Zeke 10-23: "you'll need a bow and some arrows to actually pick up … grab the arrow on the
## shaft or anywhere, put it near the string and it attaches automatically, then pull back"). Research
## bs_archery_2026-10-23: Valve's Longbow (BSD-3) numbers — nock snaps within 8 cm of the string.
## A normal synced prop (grab, carry, drop, throw it). When it's NOCKED the bow takes over (its own arrow on the
## string) and this one goes back to its rack slot; the shot itself is the networked flying arrow (arrow.gd).
## Local frame: the shaft runs along Y — NOCK end at +Y, TIP at −Y.

const LEN := 0.78
var home := Transform3D()           # rack slot

func _init() -> void:
	material_name = "wood"
	# round 3: Zeke's Meshy target arrow is the LOOK (nock +Y, bodkin tip −Y, 0.78 m); colliders = its COL_ slabs along the shaft
	model_path = "res://props/arrow/arrow.glb"; mass_kg = 0.03

func _ready() -> void:
	super._ready()
	set_meta("arrow_item", true)
	add_to_group("arrow_item")

func nock_point() -> Vector3:
	return global_transform * Vector3(0, LEN * 0.5, 0)

func forward() -> Vector3:                  # tip direction
	return -global_transform.basis.y.normalized()

func free_to_take() -> bool:
	return not is_picked_up() and not desktop_held and (not Net.online() or owner_peer == 1 or owner_peer == Props.my_id())

## back to the rack (I simulate it now, so I put it there and let it settle back to the server)
func return_home() -> void:
	if is_picked_up(): drop()
	desktop_held = false
	global_transform = home
	linear_velocity = Vector3.ZERO; angular_velocity = Vector3.ZERO
	sleeping = false
	Props.snap(self)                                    # others see it vanish to the rack, not streak there
	Props.local_dropped(self)

extends ReflectionProbe
## CLIENT 10-31: the city car's REFLECTIONS. The mobile renderer has no SSR, so the paint/chrome/glass would only mirror the sky;
## one box-projected probe at the car's parking spot captures the street canyon (tower wall, road, kiosk) ONCE (Godot renders
## a ONCE probe a face per frame — no hitch) and again only after the car has been moved ≥ RECAPTURE_M and come to rest.
## It never follows the car frame by frame (UPDATE_ALWAYS = 6 extra scene renders a frame). The day/night sun moves ~1°/min:
## re-captured when it has moved ≥ RELIGHT_DEG (a night car must not shine with the noon street).
## Culls the car itself (layer 20, sedan_import.gd) and avatars/first-person/vignette (2/4/8).
const RECAPTURE_M := 4.0
const REST_S := 1.5
const RELIGHT_DEG := 5.0
var _rest := 0.0
var _elev := 0.0
var captures := 0                         ## how many times it was (re)placed — tests read it

func _ready() -> void:
	top_level = true                          # stays in the street while the car is hoisted/flung
	update_mode = ReflectionProbe.UPDATE_ONCE
	size = Vector3(16, 14, 22); origin_offset = Vector3(0, 0.8, 0)
	box_projection = true; interior = false; blend_distance = 2.0
	cull_mask = 0xFFFFF & ~((1 << 19) | 2 | 4 | 8)
	if DisplayServer.get_name() == "headless": set_process(false); return   # bots/server draw nothing
	_place()

func _place() -> void:
	var car := get_parent() as Node3D
	if car == null: return
	# a moved probe re-renders (ONCE); the same spot again needs a nudge, so alternate 1 mm
	var nudge := Vector3(0, 0.001 * (captures % 2), 0)
	global_transform = Transform3D(Basis(), car.global_position + Vector3(0, 0.6, 0) + nudge)
	_elev = _sun_elev(); captures += 1

func _sun_elev() -> float:
	var dn = get_tree().current_scene.get("daynight") if get_tree().current_scene else null
	return float(dn.elev_deg) if dn else 0.0

func _process(delta: float) -> void:
	var car := get_parent() as Node3D
	if car == null: return
	var rb := car as RigidBody3D
	var still := rb == null or rb.linear_velocity.length() < 0.05
	_rest = _rest + delta if still else 0.0
	if _rest > REST_S and car.global_position.distance_to(global_position - Vector3(0, 0.6, 0)) > RECAPTURE_M: _place()
	elif absf(_sun_elev() - _elev) > RELIGHT_DEG: _place()

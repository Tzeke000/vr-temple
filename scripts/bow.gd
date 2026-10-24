extends "res://scripts/prop.gd"
## A BOW (Zeke 10-23: "a person could use a bow and arrow and have to aim like in Blade & Sorcery").
## A real prop (pick it up like anything). Arrows are endless — you draw one from the string.
##  · VR: hold the bow in one hand; put your OTHER hand's grip on the string (near the nock point) → an arrow nocks;
##    pull back (up to DRAW_MAX) — the arrow points from your string hand through the bow, that's your aim;
##    let go of the grip ⇒ it flies at V_MAX × draw/DRAW_MAX. Under MIN_DRAW it just drops off.
##  · Desktop: hold the bow (E), hold LEFT CLICK to draw (full in ~1.2 s), release to shoot where you look.
## Bow local frame: grip at the origin, limbs along ±Y, arrows fly along −Z, the string sits on +Z.

const V_MAX := 45.0
const DRAW_MAX := 0.6
const MIN_DRAW := 0.08
const TIP_Y := 0.62
const STRING_Z := 0.09
var drawing_hand: Node3D = null        # VR: the palm holding the string
var desk_draw := -1.0                  # desktop: 0..1 while drawing, −1 = not
var _string: MeshInstance3D
var _im: ImmediateMesh
var _nocked: Node3D

func _init() -> void:
	material_name = "wood"
	var wood := Color(0.45, 0.28, 0.15)
	parts = [
		{"k": "box", "s": Vector3(0.035, 0.22, 0.04), "c": wood, "m": "wood", "o": Transform3D()},                                   # riser / grip
		{"k": "box", "s": Vector3(0.025, 0.46, 0.018), "c": wood, "m": "wood", "o": Transform3D(Basis(Vector3.RIGHT, 0.22), Vector3(0, 0.33, 0.045))},
		{"k": "box", "s": Vector3(0.025, 0.46, 0.018), "c": wood, "m": "wood", "o": Transform3D(Basis(Vector3.RIGHT, -0.22), Vector3(0, -0.33, 0.045))},
	]

func _ready() -> void:
	super._ready()
	second_hand_grab = SecondHandGrab.IGNORE          # your other hand draws the STRING, it doesn't grab the bow
	add_to_group("bow")
	_im = ImmediateMesh.new()
	_string = MeshInstance3D.new(); _string.mesh = _im
	var sm := StandardMaterial3D.new(); sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; sm.albedo_color = Color(0.95, 0.93, 0.85)
	_string.material_override = sm; add_child(_string); Solid.decor(_string)
	_nocked = Node3D.new(); add_child(_nocked); _nocked.visible = false
	var shaft := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.004; cm.bottom_radius = 0.004; cm.height = 0.72
	shaft.mesh = cm; shaft.rotation_degrees = Vector3(90, 0, 0); shaft.position = Vector3(0, 0, -0.36)
	var am := StandardMaterial3D.new(); am.albedo_color = Color(0.55, 0.4, 0.25); shaft.material_override = am
	_nocked.add_child(shaft); Solid.decor(shaft)
	_draw_string(Vector3(0, 0, STRING_Z))

func _draw_string(nock_local: Vector3) -> void:
	_im.clear_surfaces()
	_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	_im.surface_add_vertex(Vector3(0, TIP_Y, STRING_Z * 0.6)); _im.surface_add_vertex(nock_local); _im.surface_add_vertex(Vector3(0, -TIP_Y, STRING_Z * 0.6))
	_im.surface_end()

func nock_world() -> Vector3:
	return global_transform * Vector3(0, 0, STRING_Z)

## VR: the free hand grabbed near the string
func try_draw(palm: Node3D) -> bool:
	if not is_picked_up() or drawing_hand != null: return false
	if palm.global_position.distance_to(nock_world()) > 0.14: return false
	drawing_hand = palm
	Haptics.pulse("L", 0.3, 0.03); Haptics.pulse("R", 0.3, 0.03)
	return true

func vr_release() -> void:
	if drawing_hand == null: return
	var d := _vr_draw()
	var aim := _vr_aim()
	drawing_hand = null; _nocked.visible = false; _draw_string(Vector3(0, 0, STRING_Z))
	if d >= MIN_DRAW: _fire(global_transform * Vector3(0, 0.02, -0.1), aim * V_MAX * d / DRAW_MAX)
	Haptics.pulse("L", 0.7, 0.06); Haptics.pulse("R", 0.7, 0.06)

func _vr_draw() -> float:
	var h := to_local(drawing_hand.global_position)
	return clamp(h.z - STRING_Z, 0.0, DRAW_MAX)

func _vr_aim() -> Vector3:
	return (global_transform * Vector3(0, 0.02, 0) - drawing_hand.global_position).normalized()

## DESKTOP
func desktop_draw_start() -> void:
	desk_draw = 0.0; _desk_t = 0.0; _nocked.visible = true

func desktop_fire(from: Vector3, dir: Vector3) -> void:
	if desk_draw < 0.0: return
	var d := desk_draw
	desk_draw = -1.0; _nocked.visible = false; _draw_string(Vector3(0, 0, STRING_Z))
	if d * DRAW_MAX >= MIN_DRAW: _fire(from + dir * 0.4, dir * V_MAX * d)

func _process(delta: float) -> void:
	if drawing_hand != null:
		if not is_picked_up(): drawing_hand = null; _nocked.visible = false; return
		var d := _vr_draw()
		var nock := Vector3(0, 0, STRING_Z + d)
		_draw_string(nock)
		_nocked.visible = true
		_nocked.global_transform = Transform3D(Basis.looking_at(_vr_aim(), Vector3.UP), global_transform * nock)
		if int(d * 50) != int(_last_d * 50): Haptics.pulse("R", 0.1 + 0.4 * d / DRAW_MAX, 0.02); Haptics.pulse("L", 0.1 + 0.4 * d / DRAW_MAX, 0.02)
		_last_d = d
	elif desk_draw >= 0.0 and not desktop_held and not is_picked_up():
		desk_draw = -1.0; _nocked.visible = false; _draw_string(Vector3(0, 0, STRING_Z))   # dropped mid-draw
	elif desk_draw >= 0.0:
		_desk_t += delta
		desk_draw = 1.0 - exp(-_desk_t / 0.45)                       # full draw ≈ 1.2 s
		var nock := Vector3(0, 0, STRING_Z + desk_draw * DRAW_MAX)
		_draw_string(nock)
		_nocked.transform = Transform3D(Basis(), nock)
var _desk_t := 0.0
var _last_d := 0.0

func _fire(from: Vector3, v: Vector3) -> void:
	var rg = Net.world.get_node_or_null("ShootingRange") if Net.world else null
	var ex: Array[RID] = [get_rid()]                  # fire_arrow wants Array[RID] — an untyped literal made EVERY shot fail
	if rg: rg.fire_arrow(from, v, ex)

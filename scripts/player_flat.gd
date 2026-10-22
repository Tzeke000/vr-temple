extends CharacterBody3D
## Shares the player interface with rig_xr.gd: rig_kind, display_name, get_pose(), action_pressed.
## Flatscreen player — mouse+keyboard walk-around for Parsec testing before VR.
## WASD move, mouse look, Shift run, Space jump, Esc release mouse, F toggle.
## Built in code so no InputMap setup is needed (reads raw keys).

const WALK := 3.2
const RUN := 6.0
const JUMP := 4.8
const MOUSE_SENS := 0.0024
const EYE_H := 1.70

signal action_pressed(action: String)
var rig_kind := "desktop"
var display_name := "Zeke"
var hud_note := ""

var _yaw := 0.0
var _pitch := 0.0
var _cam: Camera3D
var _captured := false
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)

func _ready() -> void:
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new(); cap.height = 1.7; cap.radius = 0.3
	col.shape = cap
	col.position = Vector3(0, 0.85, 0)
	add_child(col)
	_cam = Camera3D.new()
	_cam.position = Vector3(0, EYE_H, 0)
	_cam.current = true
	add_child(_cam)
	# face the dais (-Z toward centre from the spawn at +Z)
	_yaw = PI
	_apply_look()
	_capture(true)
	# a small HUD hint
	var lbl := Label.new()
	lbl.text = "WASD move  ·  mouse look  ·  Shift run  ·  Space jump  ·  Esc free mouse   ·   G = summon/dismiss EDM stage"
	if hud_note != "":
		lbl.text += "\n" + hud_note
	lbl.position = Vector2(16, 12)
	lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	var ci := CanvasLayer.new(); ci.add_child(lbl); add_child(ci)

func _capture(on: bool) -> void:
	_captured = on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and _captured:
		_yaw -= e.relative.x * MOUSE_SENS
		_pitch = clamp(_pitch - e.relative.y * MOUSE_SENS, -1.4, 1.4)
		_apply_look()
	elif e is InputEventMouseButton and e.pressed and not _captured:
		_capture(true)
	elif e is InputEventKey and e.pressed:
		if e.keycode == KEY_ESCAPE:
			_capture(false)
		elif e.keycode == KEY_F:
			_capture(not _captured)
		elif e.keycode == KEY_G and not e.echo:
			action_pressed.emit("toggle_stage")

func _apply_look() -> void:
	rotation.y = _yaw
	if _cam:
		_cam.rotation.x = _pitch

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif Input.is_key_pressed(KEY_SPACE):
		velocity.y = JUMP
	var dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): dir -= transform.basis.z
	if Input.is_key_pressed(KEY_S): dir += transform.basis.z
	if Input.is_key_pressed(KEY_A): dir -= transform.basis.x
	if Input.is_key_pressed(KEY_D): dir += transform.basis.x
	dir.y = 0
	dir = dir.normalized()
	var speed := RUN if (Input.is_key_pressed(KEY_SHIFT)) else WALK
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	move_and_slide()

## Desktop players have no tracked hands — give them procedural ones held out in front,
## so multiplayer peers still see two hands move with the head.
func get_pose() -> Dictionary:
	var head := _cam.global_transform
	var l := head.translated_local(Vector3(-0.22, -0.35, -0.35))
	var r := head.translated_local(Vector3(0.22, -0.35, -0.35))
	return {"head": head, "left": l, "right": r}

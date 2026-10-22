extends CharacterBody3D
## Shares the player interface with rig_xr.gd: rig_kind, display_name, get_pose(), action_pressed.
## Flatscreen player — mouse+keyboard walk-around for Parsec testing before VR.
## WASD move, mouse look, Shift run, Space jump, Esc release mouse, F toggle.
## Built in code so no InputMap setup is needed (reads raw keys).

const WALK := 3.2
const RUN := 6.0
const JUMP := 4.8
const MOUSE_SENS := 0.0024   # × Settings input/mouse_sens
const EYE_H := 1.70

signal action_pressed(action: String)
var rig_kind := "desktop"
var display_name := "Zeke"
var hud_note := ""
var _menu_layer: CanvasLayer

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
	_yaw = 0.0   # camera looks down -Z = toward the dais
	_apply_look()
	_capture(true)
	# a small HUD hint
	var lbl := Label.new()
	lbl.text = "WASD move  ·  mouse look  ·  Shift run  ·  Space jump  ·  Esc free mouse  ·  Tab settings  ·  E = press the button you're looking at"
	if hud_note != "":
		lbl.text += "\n" + hud_note
	lbl.position = Vector2(16, 12)
	lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	var ci := CanvasLayer.new(); ci.add_child(lbl); add_child(ci)
	# Settings overlay (Tab). Same Control the VR panel uses.
	_menu_layer = CanvasLayer.new(); _menu_layer.layer = 10
	var menu: Control = load("res://scenes/settings_menu.tscn").instantiate()
	var center := CenterContainer.new(); center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.add_child(menu); _menu_layer.add_child(center)
	_menu_layer.visible = false
	add_child(_menu_layer)
	menu.close_requested.connect(func(): set_menu(false))
	display_name = Settings.get_value("profile", "name")
	Settings.changed.connect(_on_setting)
	Net.notice.connect(show_notice)

func _capture(on: bool) -> void:
	_captured = on
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE

func _unhandled_input(e: InputEvent) -> void:
	if _menu_layer.visible:
		return
	if e is InputEventMouseMotion and _captured:
		var sens: float = MOUSE_SENS * float(Settings.get_value("input", "mouse_sens"))
		var inv := -1.0 if Settings.get_value("input", "invert_y") else 1.0
		_yaw -= e.relative.x * sens
		_pitch = clamp(_pitch - e.relative.y * sens * inv, -1.4, 1.4)
		_apply_look()
	elif e is InputEventMouseButton and e.pressed and not _captured:
		_capture(true)
	elif e is InputEventKey and e.pressed:
		if e.keycode == KEY_ESCAPE:
			_capture(false)
		elif e.keycode == KEY_F:
			_capture(not _captured)
		elif e.keycode == KEY_E and not e.echo:
			_press_looked_at()
		elif e.keycode == KEY_V:
			Voice.set_ptt(true)
	elif e is InputEventKey and not e.pressed and e.keycode == KEY_V:
		Voice.set_ptt(false)

## Desktop stand-in for a hand: press the pressable you're looking at, if it's within reach.
func _press_looked_at() -> void:
	var best: Node = null
	var best_ang := deg_to_rad(18.0)
	var eye := _cam.global_position
	var look := -_cam.global_transform.basis.z
	for btn in get_tree().get_nodes_in_group("pressable"):
		var to: Vector3 = btn.global_position - eye
		if to.length() > 2.3: continue
		var ang := look.angle_to(to)
		if ang < best_ang:
			best_ang = ang
			best = btn
	if best: best.desktop_press()
	else: show_notice("Get closer and look at the button.")

var _notice: Label
var _notice_t := 0.0
func show_notice(t: String) -> void:
	if not _notice:
		_notice = Label.new(); _notice.add_theme_font_size_override("font_size", 22)
		_notice.add_theme_color_override("font_color", Color(1, 0.85, 0.5))
		_notice.position = Vector2(16, 60)
		var l := CanvasLayer.new(); l.add_child(_notice); add_child(l)
	_notice.text = t; _notice.visible = true; _notice_t = 3.5

func _process(delta: float) -> void:
	if _notice_t > 0.0:
		_notice_t -= delta
		if _notice_t <= 0.0: _notice.visible = false

func _on_setting(section: String, key: String, value: Variant) -> void:
	if section == "profile" and key == "name":
		display_name = value

## Tab (and Esc while open) handled in _input, BEFORE the GUI eats Tab for focus navigation.
func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_TAB or (e.keycode == KEY_ESCAPE and _menu_layer.visible):
			set_menu(not _menu_layer.visible)
			get_viewport().set_input_as_handled()

func set_menu(on: bool) -> void:
	_menu_layer.visible = on
	_capture(not on)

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
	if _menu_layer.visible:
		velocity.x = 0; velocity.z = 0
		move_and_slide()
		return
	if Input.is_key_pressed(KEY_W): dir -= transform.basis.z
	if Input.is_key_pressed(KEY_S): dir += transform.basis.z
	if Input.is_key_pressed(KEY_A): dir -= transform.basis.x
	if Input.is_key_pressed(KEY_D): dir += transform.basis.x
	dir.y = 0
	dir = dir.normalized()
	var speed := RUN if (Input.is_key_pressed(KEY_SHIFT)) else WALK
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	_step_up(delta)
	move_and_slide()

## Climb small ledges (≤ 30 cm) instead of being stopped dead by them.
const STEP_H := 0.3
func _step_up(delta: float) -> void:
	var horiz := Vector3(velocity.x, 0, velocity.z) * delta
	if not is_on_floor() or horiz.length() < 0.0001: return
	if not test_move(global_transform, horiz): return                 # nothing in the way
	if test_move(global_transform, Vector3(0, STEP_H, 0)): return     # no headroom
	var up := global_transform.translated(Vector3(0, STEP_H, 0))
	if test_move(up, horiz): return                                    # a wall, not a ledge
	global_position.y += STEP_H                                        # gravity settles us onto it

## Desktop players have no tracked hands — give them procedural ones held out in front,
## so multiplayer peers still see two hands move with the head.
func get_pose() -> Dictionary:
	var head := _cam.global_transform
	var l := head.translated_local(Vector3(-0.22, -0.35, -0.35))
	var r := head.translated_local(Vector3(0.22, -0.35, -0.35))
	return {"head": head, "left": l, "right": r}

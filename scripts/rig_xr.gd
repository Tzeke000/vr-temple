extends XROrigin3D
## VR rig — the headset player. Same "player" interface as player_flat.gd so the world,
## multiplayer sync and nameplates never care which rig a person is using:
##   rig_kind, display_name, get_pose() -> {head, left, right} (global Transform3D)
## Movement via Godot XR Tools: left stick = smooth walk, right stick = snap turn,
## real-world walking is collided by the PlayerBody. Press world buttons with your actual hands.
## LEFT menu button = settings panel (right-hand laser + trigger to click).

signal action_pressed(action: String)

const XRT := "res://addons/godot-xr-tools/"
var rig_kind := "vr"
var display_name := "Zeke"
var camera: XRCamera3D
var left: XRController3D
var right: XRController3D
var body: Node
var move: Node
var turn: Node
var pointer: Node
var vignette: Node
var menu_panel: Node3D

func _ready() -> void:
	camera = XRCamera3D.new()
	camera.name = "Camera"          # XR Tools looks it up by this name (or by owned child)
	add_child(camera)
	camera.owner = self
	left = _controller("left_hand")
	right = _controller("right_hand")
	# PlayerBody (collision + gravity + height calibration) must sit directly under the origin.
	body = load(XRT + "player/player_body.tscn").instantiate()
	add_child(body)
	body.owner = self
	# Left stick: smooth locomotion. Right stick: snap turn (comfort default; smooth = setting later).
	move = load(XRT + "functions/movement_direct.tscn").instantiate()
	move.strafe = true
	left.add_child(move)
	turn = load(XRT + "functions/movement_turn.tscn").instantiate()
	right.add_child(turn)
	# Right-hand laser pointer (trigger = click) for menus.
	pointer = load(XRT + "functions/function_pointer.tscn").instantiate()
	right.add_child(pointer)
	for lm in pointer.find_children("*", "MeshInstance3D", true, false): Solid.decor(lm)   # a beam of light
	# Comfort vignette: narrows the view while moving/turning (XR Tools auto mode).
	vignette = load(XRT + "effects/vignette.tscn").instantiate()
	camera.add_child(vignette)
	# Floating settings panel — hidden until the LEFT menu button.
	menu_panel = load(XRT + "objects/viewport_2d_in_3d.tscn").instantiate()
	menu_panel.screen_size = Vector2(0.9, 0.72)
	menu_panel.viewport_size = Vector2(600, 480)
	menu_panel.scene = load("res://scenes/settings_menu.tscn")
	add_child(menu_panel)
	menu_panel.visible = false
	menu_panel.enabled = false
	menu_panel.connect_scene_signal("close_requested", func(): set_menu(false))
	display_name = Settings.get_value("profile", "name")
	_apply_settings()
	Settings.changed.connect(func(_s, _k, _v): _apply_settings())
	Net.notice.connect(show_notice)
	right.button_pressed.connect(func(b: String): _on_button("right", b))
	left.button_pressed.connect(func(b: String): _on_button("left", b))

func _controller(tracker: String) -> XRController3D:
	var c := XRController3D.new()
	c.name = "LeftHandController" if tracker == "left_hand" else "RightHandController"
	c.tracker = tracker
	c.pose = "aim"
	add_child(c)
	c.owner = self   # XR Tools' child search skips un-owned (code-built) nodes
	var m := MeshInstance3D.new()
	var box := BoxMesh.new(); box.size = Vector3(0.05, 0.05, 0.12)
	m.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.88, 0.95); mat.roughness = 0.3
	mat.emission_enabled = true; mat.emission = Color(0.3, 0.4, 0.6); mat.emission_energy_multiplier = 1.5
	m.material_override = mat
	# Collision hand (XR Tools): the visible hand follows the controller but STOPS at walls,
	# tables and other people instead of passing through. Mesh + presser ride on it.
	var ch: Node3D = load(XRT + "hands/collision_hand.gd").new()
	ch.name = "CollisionHand"
	c.add_child(ch)
	ch.owner = self
	ch.add_child(m)
	Solid.decor(m)
	# the hand's physical pressing volume (buttons in the world read these)
	var pr := Node3D.new(); pr.set_script(load("res://scripts/hand_presser.gd"))
	pr.controller = c
	ch.add_child(pr)
	return c

func _on_button(hand: String, b: String) -> void:
	if b == "menu_button" and hand == "left":
		set_menu(not menu_panel.visible)

## Opens the settings panel ~0.8 m in front of the head, upright, facing you.
func set_menu(on: bool) -> void:
	menu_panel.visible = on
	menu_panel.enabled = on
	if on:
		var head := camera.global_transform
		var fwd := -head.basis.z; fwd.y = 0
		fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
		var at := head.origin + fwd * 0.8 + Vector3(0, -0.15, 0)
		menu_panel.global_transform = Transform3D(Basis.looking_at(-fwd, Vector3.UP), at)

func _apply_settings() -> void:
	var smooth: bool = Settings.get_value("comfort", "turn_mode") == "smooth"
	turn.turn_mode = 2 if smooth else 1      # XRToolsMovementTurn.TurnMode SMOOTH / SNAP
	turn.step_turn_angle = float(Settings.get_value("comfort", "snap_angle"))
	turn.smooth_turn_speed = float(Settings.get_value("comfort", "smooth_turn_speed"))
	move.max_speed = float(Settings.get_value("comfort", "move_speed"))
	vignette.visible = bool(Settings.get_value("comfort", "vignette"))
	display_name = Settings.get_value("profile", "name")

func get_pose() -> Dictionary:
	return {"head": camera.global_transform, "left": left.global_transform, "right": right.global_transform}

## A short message floating in front of your eyes for a few seconds.
var _notice: Label3D
func show_notice(t: String) -> void:
	if not _notice:
		_notice = Label3D.new(); _notice.font_size = 40; _notice.pixel_size = 0.0012
		_notice.outline_size = 8; _notice.modulate = Color(1, 0.85, 0.5); _notice.no_depth_test = true
		_notice.position = Vector3(0, -0.12, -0.9)
		camera.add_child(_notice)
	_notice.text = t; _notice.visible = true
	await get_tree().create_timer(3.5).timeout
	if _notice and _notice.text == t: _notice.visible = false

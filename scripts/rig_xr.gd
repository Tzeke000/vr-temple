extends XROrigin3D
## VR rig — the headset player. Same "player" interface as player_flat.gd so the world,
## multiplayer sync and nameplates never care which rig a person is using:
##   rig_kind, display_name, get_pose() -> {head, left, right} (global Transform3D)
## Movement via Godot XR Tools: left stick = smooth walk, right stick = snap turn,
## real-world walking is collided by the PlayerBody. Right B/Y button = summon/dismiss EDM stage.

signal action_pressed(action: String)

const XRT := "res://addons/godot-xr-tools/"
var rig_kind := "vr"
var display_name := "Zeke"
var camera: XRCamera3D
var left: XRController3D
var right: XRController3D
var body: Node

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
	var move = load(XRT + "functions/movement_direct.tscn").instantiate()
	move.max_speed = 3.0
	move.strafe = true
	left.add_child(move)
	var turn = load(XRT + "functions/movement_turn.tscn").instantiate()
	turn.turn_mode = 1          # SNAP
	turn.step_turn_angle = 30.0
	right.add_child(turn)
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
	c.add_child(m)
	return c

func _on_button(_hand: String, b: String) -> void:
	if b == "by_button":
		action_pressed.emit("toggle_stage")

func get_pose() -> Dictionary:
	return {"head": camera.global_transform, "left": left.global_transform, "right": right.global_transform}

extends AnimatableBody3D
## MY OWN body for VR (Boneworks-style "you are solid to yourself"): a torso and two legs hung
## under the headset that only MY hands collide with — so a hand can't sink into my own chest
## or legs. Follows the head's position + yaw every physics step. Always on — a fact of the game (Zeke 10-22).
var camera: XRCamera3D
var _torso: CollisionShape3D
var _legs: Array[CollisionShape3D] = []

func _ready() -> void:
	top_level = true
	sync_to_physics = false
	collision_layer = Layers.SELF_BODY
	collision_mask = 0
	_torso = CollisionShape3D.new(); var tc := CapsuleShape3D.new(); tc.radius = 0.13; tc.height = 0.62
	_torso.shape = tc; add_child(_torso)
	var legs := AnimatableBody3D.new(); legs.name = "Legs"; legs.sync_to_physics = false   # (9HF-26) legs on SELF_LEGS: props don't scan them
	legs.collision_layer = Layers.SELF_LEGS; legs.collision_mask = 0; add_child(legs)
	for side in [-1, 1]:
		var l := CollisionShape3D.new(); var lc := CapsuleShape3D.new(); lc.radius = 0.075; lc.height = 0.8
		l.shape = lc; legs.add_child(l); _legs.append(l)
		l.set_meta("side", side)

func _physics_process(_d: float) -> void:
	if not camera: return
	var head := camera.global_transform
	var fwd := -head.basis.z; fwd.y = 0
	var yaw := atan2(-fwd.x, -fwd.z) if fwd.length() > 0.01 else rotation.y
	var floor_y: float = get_parent().global_position.y            # the XROrigin is on the floor
	var head_h: float = max(head.origin.y - floor_y, 0.9)
	var b := Basis(Vector3.UP, yaw)
	# neck sits a little behind the eyes; scale the body to the real head height (crouch shrinks it)
	global_transform = Transform3D(b, Vector3(head.origin.x, floor_y, head.origin.z) + b * Vector3(0, 0, 0.07))
	var hip_y := head_h * 0.53
	var chest_top := head_h - 0.22
	(_torso.shape as CapsuleShape3D).height = max(chest_top - hip_y, 0.3)
	_torso.position = Vector3(0, (chest_top + hip_y) * 0.5, 0)
	for l in _legs:
		(l.shape as CapsuleShape3D).height = max(hip_y, 0.3)
		l.position = Vector3(0.1 * float(l.get_meta("side")), hip_y * 0.5, 0)

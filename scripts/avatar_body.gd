extends Node3D
## A player's VRM avatar, driven by head + two hands (later: full-body trackers).
## - scaled so the avatar's EYES sit at the player's real eye height (height_m × 0.935)
## - body turns with the head's yaw (smoothly, like VRChat), hips follow the head down when you crouch
## - arms + legs: Godot 4.6 TwoBoneIK3D (hands on the controllers, feet planted under the hips)
## - head bone copies the headset's rotation
## Visual only: collision is the RemoteAvatar capsule/hands (and later the BONELAB-style body).

const AVATAR_DIR := "res://avatars/%s/%s.vrm"
var avatar_id := ""
var user_height := 1.74
var skel: Skeleton3D
var model: Node3D
var _ik: TwoBoneIK3D
var _t := {}                  # target / pole nodes by name
var _rest_eye := 1.6          # avatar eye height at scale 1 (measured)
var _rest_hips := 0.9
var _scale := 1.0
var _yaw := 0.0
var _bone := {}
var ready_ok := false
var physique: Node3D              ## AvatarPhysique (fitted collision + mass)
var is_self := false

static func available() -> PackedStringArray:
	var out := PackedStringArray()
	for d in DirAccess.get_directories_at("res://avatars"):
		if ResourceLoader.exists(AVATAR_DIR % [d, d]): out.append(d)
	return out

func setup(id: String, height_m: float) -> bool:
	if model: model.queue_free(); model = null; ready_ok = false
	avatar_id = id; user_height = clamp(height_m, 1.0, 2.3)
	var path := AVATAR_DIR % [id, id]
	if not ResourceLoader.exists(path): return false
	var ps: PackedScene = load(path)
	model = ps.instantiate()
	add_child(model)
	var sks := model.find_children("*", "Skeleton3D", true, false)
	if sks.is_empty(): return false
	skel = sks[0]
	for b in ["Hips", "Head", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
			"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"]:
		_bone[b] = skel.find_bone(b)
	if _bone["Head"] < 0 or _bone["Hips"] < 0: return false
	# Face -Z (Godot forward): a model facing -Z has its RIGHT hand at +X.
	var rh := _rest_global(_bone["RightHand"]).origin
	var lh := _rest_global(_bone["LeftHand"]).origin
	if rh.x < lh.x: model.rotation.y = PI
	_rest_eye = _rest_global(_bone["Head"]).origin.y + 0.07
	_rest_hips = _rest_global(_bone["Hips"]).origin.y
	_scale = (user_height * 0.935) / max(_rest_eye, 0.3)
	model.scale = Vector3.ONE * _scale
	_route_layers()
	_build_ik()
	physique = Node3D.new(); physique.name = "Physique"; physique.set_script(load("res://scripts/avatar_physique.gd"))
	add_child(physique)
	physique.fit(skel, model, is_self)
	ready_ok = true
	return true

## godot-vrm head hiding (import option BothLayersWithShadow, first-person layer 8 / third-person 16):
## each head mesh comes as FULL (16) + "(Headless)" (8) + "(Shadow)" shadow-only (8).
## Me:     headless copy → my eyes (layer 8, mirrors skip it) so I see my body but not inside my head;
##         full mesh → mirrors only (layer 2), no shadow; the Shadow copy gives my shadow its head.
## Others: full mesh → everyone (layer 4); their headless/shadow copies hidden.
func _route_layers() -> void:
	for m in model.find_children("*", "MeshInstance3D", true, false):
		Solid.decor(m)
		var L: int = m.layers
		var first := (L & 8) != 0; var third := (L & 16) != 0
		if not first and not third: third = true; first = true      # unannotated: treat as both
		if is_self:
			if third and not first:
				m.layers = 2; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif first and not third:
				m.layers = 8                                           # keeps its own shadow setting
			else:
				m.layers = 2 | 8
		else:
			if first and not third:
				m.visible = false
			else:
				m.layers = 4; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

func _rest_global(b: int) -> Transform3D:
	return skel.get_bone_global_rest(b) if b >= 0 else Transform3D()

func _target(n: String) -> Node3D:
	var t := Node3D.new(); t.name = n; t.top_level = true
	add_child(t); _t[n] = t
	return t

func _build_ik() -> void:
	_ik = TwoBoneIK3D.new(); _ik.name = "LimbIK"
	skel.add_child(_ik)
	var chains := [["LeftUpperArm", "LeftLowerArm", "LeftHand", "LHand", "LElbow"],
		["RightUpperArm", "RightLowerArm", "RightHand", "RHand", "RElbow"],
		["LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LFoot", "LKnee"],
		["RightUpperLeg", "RightLowerLeg", "RightFoot", "RFoot", "RKnee"]]
	_ik.set_setting_count(chains.size())
	for i in chains.size():
		var c: Array = chains[i]
		_ik.set_root_bone_name(i, c[0]); _ik.set_middle_bone_name(i, c[1]); _ik.set_end_bone_name(i, c[2])
		var tgt := _target(c[3]); var pole := _target(c[4])
		_ik.set_target_node(i, _ik.get_path_to(tgt))
		_ik.set_pole_node(i, _ik.get_path_to(pole))

## head / left / right: global transforms of the headset and hands. floor_y: where their feet are.
func drive(head: Transform3D, left: Transform3D, right: Transform3D, floor_y: float, delta: float) -> void:
	if not ready_ok: return
	var fwd := -head.basis.z; fwd.y = 0
	var head_yaw := atan2(-fwd.x, -fwd.z) if fwd.length() > 0.05 else _yaw
	# body follows the head's yaw smoothly (turning your head a little doesn't spin your whole body)
	var diff := wrapf(head_yaw - _yaw, -PI, PI)
	if abs(diff) > deg_to_rad(35.0): _yaw += diff * clamp(delta * 4.0, 0.0, 1.0)
	_yaw = wrapf(_yaw, -PI, PI)
	var body := Basis(Vector3.UP, _yaw)
	global_transform = Transform3D(body, Vector3(head.origin.x, floor_y, head.origin.z) + body * Vector3(0, 0, 0.06))
	# hips: drop with the head when crouching, never stretch above standing height
	var eye_h := head.origin.y - floor_y
	var hips_h: float = min(_rest_hips * _scale, eye_h - (_rest_eye - _rest_hips) * _scale)
	hips_h = max(hips_h, 0.25)
	var hips_world := global_transform * Vector3(0, hips_h, 0)
	var hp := skel.get_bone_pose_position(_bone["Hips"])
	var hips_skel := (skel.global_transform.affine_inverse() * hips_world)
	skel.set_bone_pose_position(_bone["Hips"], Vector3(hp.x, hips_skel.y, hp.z))
	# head bone: the headset's rotation RELATIVE TO THE BODY, applied to the head's rest pose in WORLD
	# space, then taken back into skeleton space. (The skeleton itself is turned — VRMs import facing
	# +Z and are rotated 180° — so composing in skeleton space put the face on backwards. 10-23 bug.)
	var hg := skel.get_bone_global_pose(_bone["Head"])
	var S := skel.global_transform.basis.orthonormalized()
	var B := global_transform.basis.orthonormalized()
	var H := head.basis.orthonormalized()
	var world_rest := S * _rest_global(_bone["Head"]).basis.orthonormalized()
	var world_want := (H * B.inverse()) * world_rest
	skel.set_bone_global_pose(_bone["Head"], Transform3D(S.inverse() * world_want, hg.origin))
	# limb targets
	_t["LHand"].global_transform = left
	_t["RHand"].global_transform = right
	_t["LElbow"].global_position = global_transform * Vector3(-0.45, hips_h + 0.1, 0.35)
	_t["RElbow"].global_position = global_transform * Vector3(0.45, hips_h + 0.1, 0.35)
	_t["LFoot"].global_position = global_transform * Vector3(-0.11 * _scale, 0.08 * _scale, 0.0)
	_t["RFoot"].global_position = global_transform * Vector3(0.11 * _scale, 0.08 * _scale, 0.0)
	_t["LKnee"].global_position = global_transform * Vector3(-0.12, hips_h * 0.5, -0.6)
	_t["RKnee"].global_position = global_transform * Vector3(0.12, hips_h * 0.5, -0.6)

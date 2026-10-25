extends Node3D
## A player's VRM avatar, driven by head + two hands (later: full-body trackers).
## - scaled so the avatar's EYES sit at the player's real eye height (height_m × 0.935)
## - body turns with the head's yaw (smoothly, like VRChat), hips follow the head down when you crouch
## - arms + legs: Godot 4.6 TwoBoneIK3D (hands on the controllers, feet planted under the hips)
## - head bone copies the headset's rotation
## Visual only: collision is the RemoteAvatar capsule/hands (and later the BONELAB-style body).

const AVATAR_DIR := "res://avatars/%s/%s.vrm"
const NECK_SHARE := 0.4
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
var _hand_off := {}               ## "L"/"R" → controller palm frame → hand bone (from the VRM T-pose)
var _palm_local := {}             ## palm centre in the hand bone's (orthonormal) frame, world units
var _shoulder_local := {}         ## shoulder in the body frame at rest
var _upper_len := {}
var _arm_len := {}
var _pole_dir := {}               ## smoothed elbow pole direction (body frame)
var _eye_up := 0.07
var is_self := false
var curl := Vector4(0.15, 0.15, 0.15, 0.15)   ## finger curl: (left grip, left trigger, right grip, right trigger) 0..1
var thumb := Vector2(-1, -1)    ## per-hand thumb curl from the thumb's touch sensors (my own avatar), -1 = derive from curl
var _fingers := []                ## [bone, rest_rotation, curl_axis_local, max_angle, side, which]  which: 0 grip, 1 trigger, 2 thumb
var eye_target = null            ## world point their eyes should rest on (someone near them), or null
var _eye_dir := Vector3.ZERO
var talk_level := 0.0            ## 0..1 how loud this person is talking right now (drives the mouth)
var _mouth := []                  ## [MeshInstance3D, blend index] — the "aa" / open-mouth shape(s)
var _blink := []                  ## [MeshInstance3D, blend index] — eyes-closed shape(s)
var _mouth_v := 0.0
var _blink_t := 2.5
var _blink_p := -1.0
var seat = null                   ## Transform3D while sitting (origin = seat surface, basis = facing), else null
var seat_floor := 0.0
var springs: SkeletonModifier3D = null   ## avatar_springs.gd when the rig has antenna/tail/wing bones (the Bee)
var peer_id := 0                  ## whose body this is (Net peer id; my own = my id) — grabs are looked up by it

static func available() -> PackedStringArray:
	return AvatarBodyList.ids()

func setup(id: String, height_m: float) -> bool:
	if model: model.queue_free(); model = null; ready_ok = false
	avatar_id = id; user_height = clamp(height_m, 1.0, 2.3)
	if AvatarBodyList.is_private(id):
		model = _load_private(id)                    # runtime glTF import from the player's own PC
		if model == null: return false
	elif AvatarShare.is_shared(id):
		model = _load_shared(AvatarShare.parse(id)[0])   # someone else's own avatar, held in memory only
		if model == null: return false
	else:
		var path := AvatarBodyList.bundled_path(id)          # .vrm, or a .glb already on Godot humanoid bones
		if path == "": return false
		var ps: PackedScene = load(path)
		model = ps.instantiate()
	add_child(model)
	var sks := model.find_children("*", "Skeleton3D", true, false)
	if sks.is_empty(): return false
	skel = sks[0]
	for b in ["Hips", "Neck", "Head", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
			"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"]:
		_bone[b] = skel.find_bone(b)
	if _bone["Head"] < 0 or _bone["Hips"] < 0: return false
	# Face -Z (Godot forward): a model facing -Z has its RIGHT hand at +X.
	var rh := _rest_global(_bone["RightHand"]).origin
	var lh := _rest_global(_bone["LeftHand"]).origin
	if rh.x < lh.x: model.rotation.y = PI
	var look := model.find_child("LookOffset", true, false) as Node3D
	if look:
		var look_pos := look.global_position
		# a glTF avatar's LookOffset hangs off a BoneAttachment3D that hasn't followed its bone yet: use the bone's rest
		var ba := look.get_parent() as BoneAttachment3D
		if ba and ba.bone_idx >= 0: look_pos = skel.global_transform * (skel.get_bone_global_rest(ba.bone_idx) * look.transform).origin
		_eye_up = max((look_pos - (skel.global_transform * _rest_global(_bone["Head"])).origin).y / max(model.scale.y, 0.01), 0.02)
	_rest_eye = _rest_global(_bone["Head"]).origin.y + _eye_up
	_rest_hips = _rest_global(_bone["Hips"]).origin.y
	_scale = (user_height * 0.935) / max(_rest_eye, 0.3)
	model.scale = Vector3.ONE * _scale
	_route_layers()
	_build_ik()
	_build_springs()
	_calibrate_hands()
	_find_face()
	_find_fingers()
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
	if not is_self:                                    # performance: other people's avatars fade out past 90 m
		for mi in model.find_children("*", "MeshInstance3D", true, false):
			mi.visibility_range_end = 90.0; mi.visibility_range_end_margin = 10.0
	for m in model.find_children("*", "MeshInstance3D", true, false):
		Solid.decor(m)
		var L: int = m.layers
		var first := (L & 8) != 0; var third := (L & 16) != 0
		if not first and not third:
			# unannotated (private glTF): a helmet/head mesh is third-person-only, everything else both
			var nm := str(m.name).to_lower()
			if "helmet" in nm or "head" in nm or "hair" in nm: third = true
			else: third = true; first = true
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

## Bring-your-own avatar: glTF/GLB with Godot-humanoid bone names, imported at runtime.
## (godot-vrm registers its extension at editor import only, so private .vrm files load as plain glTF.)
func _load_private(id: String) -> Node3D:
	var path := AvatarBodyList.private_path(id)
	if path == "": return null
	var doc := GLTFDocument.new(); var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK: return null
	var scene: Node = doc.generate_scene(state)
	return scene as Node3D

## Another player's own avatar, streamed by AvatarShare (validated, sha256-checked, never on disk).
func _load_shared(hash: String) -> Node3D:
	var b := AvatarShare.blob(hash)
	if b.is_empty(): return null
	var doc := GLTFDocument.new(); var state := GLTFState.new()
	if doc.append_from_buffer(b, "", state) != OK: return null
	return doc.generate_scene(state) as Node3D

## head (with the neck's share) + hands + elbows — shared by standing and sitting
func _drive_upper(head: Transform3D, left: Transform3D, right: Transform3D, delta: float, hips_h: float) -> void:
	# head bone: the headset's rotation RELATIVE TO THE BODY, applied to the head's rest pose in WORLD
	# space, then taken back into skeleton space. (The skeleton itself is turned — VRMs import facing
	# +Z and are rotated 180° — so composing in skeleton space put the face on backwards. 10-23 bug.)
	# The NECK takes NECK_SHARE of the turn (real necks do most of a nod and a good part of a turn —
	# and a head that pivots alone swings a helmet's rim into the throat/shoulders: 10-23 clip test).
	var S := skel.global_transform.basis.orthonormalized()
	var B := global_transform.basis.orthonormalized()
	var Q := (head.basis.orthonormalized() * B.inverse()).get_rotation_quaternion()
	if _bone["Neck"] >= 0:
		var Qn := Quaternion().slerp(Q, NECK_SHARE)
		var ng := skel.get_bone_global_pose(_bone["Neck"])
		var n_world := Basis(Qn) * (S * _rest_global(_bone["Neck"]).basis.orthonormalized())
		skel.set_bone_global_pose(_bone["Neck"], Transform3D(S.inverse() * n_world, ng.origin))
	var hg := skel.get_bone_global_pose(_bone["Head"])
	var world_rest := S * _rest_global(_bone["Head"]).basis.orthonormalized()
	var world_want := Basis(Q) * world_rest
	skel.set_bone_global_pose(_bone["Head"], Transform3D(S.inverse() * world_want, hg.origin))
	_aim_eyes(head, S)
	# hands: the avatar's palm sits on the controller's PALM pose, hand bone rotated with it
	for side in ["L", "R"]:
		if not _hand_off.has(side): continue
		var palm: Transform3D = left if side == "L" else right
		var hb: Basis = palm.basis.orthonormalized() * _hand_off[side]
		_t[side + "Hand"].global_transform = Transform3D(hb, palm.origin - hb * _palm_local[side])
		# elbow pole (research §2.7): out, down, a little back; flare out overhead, out+down across the body
		var sh: Vector3 = global_transform * (_shoulder_local[side] + Vector3(0, hips_h - _rest_hips * _scale, 0))
		var rel: Vector3 = global_transform.basis.inverse() * (palm.origin - sh)      # body frame: x right, y up, z back
		var side_v := Vector3(-1 if side == "L" else 1, 0, 0)
		var L: float = max(_arm_len[side], 0.1)
		var h: float = clamp(rel.y / L, -1.0, 1.0)
		var c: float = clamp(-(rel.x * side_v.x) / (0.5 * L), 0.0, 1.0)
		var ahead: float = clamp(-rel.z / L, 0.0, 1.0)
		var pole := 0.5 * side_v + Vector3.DOWN + 0.6 * Vector3.BACK
		pole += max(h, 0.0) * (1.2 * side_v - 0.8 * Vector3.DOWN)
		pole += c * (0.6 * side_v + 0.3 * Vector3.DOWN)
		pole += (1.0 - ahead) * 0.4 * Vector3.BACK
		if h < 0.3 and pole.y > 0.0: pole.y = 0.0
		var k := 1.0 - exp(-delta / 0.1)
		_pole_dir[side] = (_pole_dir[side] as Vector3).lerp(pole.normalized(), k).normalized()
		_t[("LElbow" if side == "L" else "RElbow")].global_position = sh + global_transform.basis * (_pole_dir[side] * (_upper_len[side] + 0.3))

## SITTING: hips on the seat, thighs forward, shins down, feet on the floor; head + hands still tracked.
func _drive_seated(head: Transform3D, left: Transform3D, right: Transform3D, delta: float) -> void:
	var st: Transform3D = seat
	var face: Vector3 = -st.basis.z                                   # the way the sitter faces
	_yaw = atan2(-face.x, -face.z)
	var body := Basis(Vector3.UP, _yaw)
	var hips_h: float = st.origin.y - seat_floor + 0.06 * _scale
	global_transform = Transform3D(body, Vector3(st.origin.x, seat_floor, st.origin.z) - body * Vector3(0, 0, -0.04))
	var hips_world := global_transform * Vector3(0, hips_h, 0)
	var hp := skel.get_bone_pose_position(_bone["Hips"])
	var hips_skel := (skel.global_transform.affine_inverse() * hips_world)
	skel.set_bone_pose_position(_bone["Hips"], Vector3(hp.x, hips_skel.y, hp.z))
	# this avatar's own thigh length (rest skeleton, world scale): the knee goes straight out from the hip,
	# the foot drops under the knee (or as far down as the shin reaches)
	var g := skel.global_transform
	var thigh: float = (g * _rest_global(skel.find_bone("LeftUpperLeg"))).origin.distance_to((g * _rest_global(skel.find_bone("LeftLowerLeg"))).origin)
	var shin: float = (g * _rest_global(skel.find_bone("LeftLowerLeg"))).origin.distance_to((g * _rest_global(skel.find_bone("LeftFoot"))).origin)
	var ankle: float = max(hips_h - shin, 0.08 * _scale)
	for sd in [["LFoot", "LKnee", -1.0], ["RFoot", "RKnee", 1.0]]:
		var x: float = sd[2] * 0.11 * _scale
		_t[sd[0]].global_position = global_transform * Vector3(x, ankle, -thigh * 1.02)
		_t[sd[1]].global_position = global_transform * Vector3(x * 1.2, hips_h - 0.05, -thigh - 0.6)
	_drive_upper(head, left, right, delta, hips_h)

## EYES: they look at whoever is near and in front of them (the eyes move, the head stays the headset's),
## clamped like real eyes (±25° side, ±15° up/down), with a soft lag so they don't snap.
func _aim_eyes(head: Transform3D, S: Basis) -> void:
	var fwd: Vector3 = -head.basis.z.normalized()
	var want := fwd
	if eye_target != null:
		var d: Vector3 = (eye_target as Vector3) - head.origin
		if d.length() > 0.05 and d.normalized().dot(fwd) > 0.5: want = d.normalized()
	_eye_dir = want if _eye_dir == Vector3.ZERO else _eye_dir.lerp(want, 0.15).normalized()
	var up: Vector3 = head.basis.y.normalized(); var right: Vector3 = fwd.cross(up).normalized()
	var yaw: float = clamp(atan2(_eye_dir.dot(right), _eye_dir.dot(fwd)), deg_to_rad(-25), deg_to_rad(25))
	var pitch: float = clamp(asin(clamp(_eye_dir.dot(up), -1.0, 1.0)), deg_to_rad(-15), deg_to_rad(15))
	var q := Basis(up, -yaw) * Basis(right, pitch)
	for nm in ["LeftEye", "RightEye"]:
		var e := skel.find_bone(nm)
		if e < 0: continue
		skel.set_bone_pose_rotation(e, skel.get_bone_rest(e).basis.get_rotation_quaternion())
		var eg := skel.get_bone_global_pose(e)
		skel.set_bone_global_pose(e, Transform3D(S.inverse() * (q * (S * eg.basis.orthonormalized())), eg.origin))

## FINGERS (research #2): curl follows the controller — trigger bends the index finger, grip the other three,
## both together close the thumb. The curl axis per bone comes from the rest pose (finger direction × palm
## normal, palms face −Y in the T-pose), so it works for any humanoid rig.
func _find_fingers() -> void:
	_fingers.clear()
	var angles := {"Metacarpal": 25.0, "Proximal": 70.0, "Intermediate": 95.0, "Distal": 65.0}
	for side in ["Left", "Right"]:
		for f in ["Thumb", "Index", "Middle", "Ring", "Little"]:
			var chain := ["Metacarpal", "Proximal", "Distal"] if f == "Thumb" else ["Proximal", "Intermediate", "Distal"]
			for k in chain.size():
				var b := skel.find_bone(side + f + chain[k])
				if b < 0: continue
				var nxt := skel.find_bone(side + f + chain[k + 1]) if k + 1 < chain.size() else -1
				var p0 := _rest_global(b).origin
				var dir: Vector3 = (_rest_global(nxt).origin - p0) if nxt >= 0 else (p0 - _rest_global(skel.get_bone_parent(b)).origin)
				if dir.length() < 1e-5: continue
				var axis_g: Vector3 = dir.normalized().cross(Vector3.DOWN)
				if axis_g.length() < 1e-4: continue
				var axis_l: Vector3 = (_rest_global(b).basis.orthonormalized().inverse() * axis_g).normalized()
				var which := 2 if f == "Thumb" else (1 if f == "Index" else 0)
				var ang: float = angles[chain[k]] * (0.6 if f == "Thumb" else 1.0)
				_fingers.append([b, skel.get_bone_rest(b).basis.get_rotation_quaternion(), axis_l, deg_to_rad(ang), 0 if side == "Left" else 1, which])

func _pose_fingers() -> void:
	for fd in _fingers:
		var g: float = curl.x if fd[4] == 0 else curl.z
		var t: float = curl.y if fd[4] == 0 else curl.w
		var th: float = thumb[fd[4]]
		var c: float = g if fd[5] == 0 else (t if fd[5] == 1 else (th if th >= 0.0 else min(g, max(t, g * 0.6))))
		skel.set_bone_pose_rotation(fd[0], fd[1] * Quaternion(fd[2], fd[3] * clamp(c, 0.0, 1.0)))

## FACE: the mouth opens with the voice (VRChat-style "aa" lip flap) and the eyes blink every few seconds.
## Shape names differ per avatar family: VRoid (Fcl_MTH_A / Fcl_EYE_Close), VRChat (vrc.v_aa / vrc.blink), others.
func _find_face() -> void:
	_mouth.clear(); _blink.clear()
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if not (mi.mesh is ArrayMesh): continue
		for i in mi.mesh.get_blend_shape_count():
			var n := str(mi.mesh.get_blend_shape_name(i)).to_lower()
			if n.ends_with("mth_a") or n.ends_with("v_aa") or n.ends_with("mouth_wide") or n.ends_with("mouth_a"): _mouth.append([mi, i])
			elif n.ends_with("fcl_eye_close") or n.ends_with("vrc_blink") or n.ends_with("v_blink") or n == "eye_close" or n.ends_with("_blink") or n == "blink": _blink.append([mi, i])

func _face(delta: float) -> void:
	if not _mouth.is_empty():
		var want: float = clamp(talk_level * 3.5, 0.0, 1.0)
		_mouth_v = lerpf(_mouth_v, want, clamp(delta * (22.0 if want > _mouth_v else 12.0), 0.0, 1.0))
		for m in _mouth: if is_instance_valid(m[0]): m[0].set_blend_shape_value(m[1], _mouth_v * 0.85)
	if _blink.is_empty(): return
	var v := 0.0
	if _blink_p >= 0.0:
		_blink_p += delta / 0.16
		v = 1.0 - abs(_blink_p * 2.0 - 1.0)
		if _blink_p >= 1.0: _blink_p = -1.0; _blink_t = randf_range(2.0, 6.0); v = 0.0
	else:
		_blink_t -= delta
		if _blink_t <= 0.0: _blink_p = 0.0
	for b in _blink: if is_instance_valid(b[0]): b[0].set_blend_shape_value(b[1], v)

func _process(delta: float) -> void:
	if ready_ok: _face(delta); _pose_fingers()

func _rest_global(b: int) -> Transform3D:
	return skel.get_bone_global_rest(b) if b >= 0 else Transform3D()

## Hand offsets from the VRM T-pose (research 10-23 §2.6): palms face −Y, fingers along the arm.
## Virtual grip_surface frame of the rest hand: Z = −fingers, X = palm normal (left) / −palm (right).
func _calibrate_hands() -> void:
	var g := skel.global_transform
	for side in ["L", "R"]:
		var pre := "Left" if side == "L" else "Right"
		var hand: int = _bone[pre + "Hand"]
		if hand < 0: continue
		var hw: Transform3D = g * _rest_global(hand)
		var mid := skel.find_bone(pre + "MiddleProximal")
		var mid_w: Vector3 = (g * _rest_global(mid)).origin if mid >= 0 else hw.origin + (hw.origin - (g * _rest_global(_bone[pre + "LowerArm"])).origin).normalized() * 0.06 * _scale
		var f := (mid_w - hw.origin).normalized()
		var z := -f
		var x := Vector3.DOWN if side == "L" else Vector3.UP
		x = (x - z * x.dot(z)).normalized()
		var grip := Basis(x, z.cross(x), z)
		var hb := hw.basis.orthonormalized()
		_hand_off[side] = grip.inverse() * hb
		var palm_w := (hw.origin + mid_w) * 0.5 + Vector3.DOWN * 0.012 * _scale
		_palm_local[side] = hb.inverse() * (palm_w - hw.origin)
		var sh: Vector3 = (g * _rest_global(_bone[pre + "UpperArm"])).origin
		var el: Vector3 = (g * _rest_global(_bone[pre + "LowerArm"])).origin
		_shoulder_local[side] = global_transform.affine_inverse() * sh
		_upper_len[side] = sh.distance_to(el)
		_arm_len[side] = _upper_len[side] + el.distance_to(hw.origin)
		_pole_dir[side] = Vector3(-0.5 if side == "L" else 0.5, -1.0, 0.6).normalized()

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
	# after the IK: copy the controllers' rotation onto the hand bones (TwoBoneIK3D leaves hands at rest)
	for i in chains.size():
		var c: Array = chains[i]
		_ik.set_root_bone_name(i, c[0]); _ik.set_middle_bone_name(i, c[1]); _ik.set_end_bone_name(i, c[2])
		var tgt := _target(c[3]); var pole := _target(c[4])
		_ik.set_target_node(i, _ik.get_path_to(tgt))
		_ik.set_pole_node(i, _ik.get_path_to(pole))
	var ho := SkeletonModifier3D.new(); ho.set_script(load("res://scripts/hand_orient.gd")); ho.name = "HandOrient"
	ho.pairs = [[skel.find_bone("LeftHand"), _t["LHand"]], [skel.find_bone("RightHand"), _t["RHand"]]]
	skel.add_child(ho)

## SECONDARY MOTION (avatar_springs.gd): spring antennae/tail, grabbable by other players, wings that flutter in the
## air — only when the rig has those bones. Added last, so it reads the IK'd + hand-oriented pose.
func _build_springs() -> void:
	var sp := SkeletonModifier3D.new(); sp.set_script(load("res://scripts/avatar_springs.gd")); sp.name = "Springs"
	if not sp.setup(skel): sp.free(); return
	skel.add_child(sp)
	springs = sp
	sp.pull_source = func() -> Array:
		var id: int = Net.self_id() if is_self else peer_id
		return Net.pulls_for(id) if id != 0 else []

## airborne (jumping/falling) ⇒ wings flutter. Own body: from my rig; others: from Net (air_down).
func set_air(on: bool) -> void:
	if springs: springs.set_air(on)

## MY body only: the rig reports whether I'm on the ground every frame; a short debounce (stairs/slopes flicker)
## then the wings + everyone else are told (Net.send_air).
var airborne := false
var _air_t := 0.0
func feed_ground(on_ground: bool, delta: float) -> void:
	if on_ground == airborne:                       # the reading disagrees with the state
		_air_t += delta
		if _air_t > (0.05 if airborne else 0.1):
			airborne = not on_ground; _air_t = 0.0
			set_air(airborne)
			if springs: Net.send_air(airborne)       # only avatars that HAVE wings bother the network
	else:
		_air_t = 0.0

## head / left / right: global transforms of the headset and hands. floor_y: where their feet are.
func drive(head: Transform3D, left: Transform3D, right: Transform3D, floor_y: float, delta: float) -> void:
	if not ready_ok: return
	if seat != null:
		_drive_seated(head, left, right, delta); return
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
	_drive_upper(head, left, right, delta, hips_h)
	_t["LFoot"].global_position = global_transform * Vector3(-0.11 * _scale, 0.08 * _scale, 0.0)
	_t["RFoot"].global_position = global_transform * Vector3(0.11 * _scale, 0.08 * _scale, 0.0)
	_t["LKnee"].global_position = global_transform * Vector3(-0.12, hips_h * 0.5, -0.6)
	_t["RKnee"].global_position = global_transform * Vector3(0.12, hips_h * 0.5, -0.6)

extends Node3D
## A player's VRM avatar, driven by head + two hands (later: full-body trackers).
## - scaled so the avatar's EYES sit at the player's real eye height (height_m × 0.935)
## - body turns with the head's yaw (smoothly, like VRChat), hips follow the head down when you crouch
## - arms + legs: Godot 4.6 TwoBoneIK3D (hands on the controllers, feet planted under the hips)
## - head bone copies the headset's rotation
## Visual only: collision is the RemoteAvatar capsule/hands (and later the BONELAB-style body).

const AVATAR_DIR := "res://avatars/%s/%s.vrm"
const NECK_SHARE := 0.4                  ## of what's left after the spine (cumulative: neck ends at ~55 % of the look)
static var OLD_IK := OS.get_environment("IRIS_ARM_IK") == "old"   ## A/B: the pre-10-25 arm + neck chain
const SPINE_SHARES := [["Spine", 0.08], ["Chest", 0.06], ["UpperChest", 0.06]]   ## cumulative shares of the look
var avatar_id := ""
var user_height := 1.74
var skel: Skeleton3D
var model: Node3D
var _ik: TwoBoneIK3D
var _t := {}                  # target / pole nodes by name
var _rest_eye := 1.6          # avatar eye height at scale 1 (measured)
var _rest_hips := 0.9
var _rest_ankle := 0.08            ## this avatar's ankle (foot bone) height when standing, unscaled — FBT feet sit here + their lift
var _hips_rest := Vector3.ZERO     ## the Hips bone's rest pose position (parent space)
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
var _eye_vec = null                ## head bone → eyes at rest (skeleton space): the VRM LookOffset, else up + 7 cm forward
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
var gesture := [0, 0]             ## displayed hand gesture per hand (gestures.gd ids; 0 = none → live curl)
var _gw := [0.0, 0.0]             ## blend toward the gesture's finger preset
## per gesture: [thumb, index, middle, ring, little] curl (0 straight … 1 curled) — Touch moves middle/ring/pinky together, so a
## peace sign / rock-on / finger-gun need presets (research gestures_menus_mocap §2.2)
const GESTURE_CURL := [[], [1.0, 1.0, 1.0, 1.0, 1.0], [0.0, 0.0, 0.0, 0.0, 0.0], [0.8, 0.0, 1.0, 1.0, 1.0],
	[0.9, 0.0, 0.0, 1.0, 1.0], [0.9, 0.0, 1.0, 1.0, 0.0], [0.0, 0.0, 1.0, 1.0, 1.0], [0.0, 1.0, 1.0, 1.0, 1.0]]
var fbt := {}                     ## FULL-BODY TRACKING targets this frame (fbt.gd keys; world space) — {} = none: legs are guessed
var peer_id := 0                  ## whose body this is (Net peer id; my own = my id) — grabs are looked up by it

static func available() -> PackedStringArray:
	return AvatarBodyList.ids()

## CALIBRATED ARM LENGTH (Zeke 10-29: "a T-pose for wingspans"): both arms' LowerArm + Hand rest offsets × arm_scale (set
## before setup; 1 = the model's own proportions). The mesh follows its bones, so the arms lengthen/shorten ±15 %.
var arm_scale := 1.0
func _apply_arm_scale(s: float) -> void:
	if absf(s - 1.0) < 0.001: return
	for pre in ["Left", "Right"]:
		for nm in [pre + "LowerArm", pre + "Hand"]:
			var b: int = _bone.get(nm, -1)
			if b < 0: continue
			var r := skel.get_bone_rest(b); r.origin *= s
			skel.set_bone_rest(b, r); skel.set_bone_pose_position(b, r.origin)
	skel.force_update_all_bone_transforms()

## the arm_scale that makes MY avatar's palm-to-palm span (arms straight out) equal `palm_span_m` — the T-pose measure
func arm_scale_for(palm_span_m: float) -> float:
	if not _shoulder_local.has("L") or not _arm_len.has("L"): return arm_scale
	var shoulders: float = (_shoulder_local["L"] as Vector3).distance_to(_shoulder_local["R"])
	var palm_off: float = 0.07 * user_height / 1.74                     # wrist → palm centre
	var arm_now: float = (float(_arm_len["L"]) + float(_arm_len["R"])) * 0.5
	var want: float = (palm_span_m - shoulders - 2.0 * palm_off) * 0.5
	return clampf(arm_scale * want / maxf(arm_now, 0.1), 0.85, 1.15)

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
	var eyes: Array = _locate_eyes()          # [world point at rest, source] — see _locate_eyes (10-30, "eyes in the NECK")
	eye_source = str(eyes[1])
	if eyes[0] != null:
		var look_pos: Vector3 = eyes[0]
		_eye_up = max((look_pos - (skel.global_transform * _rest_global(_bone["Head"])).origin).y / max(model.scale.y, 0.01), 0.02)
		_eye_vec = skel.global_transform.affine_inverse() * look_pos - _rest_global(_bone["Head"]).origin   # skeleton space, rest
	_rest_eye = _rest_global(_bone["Head"]).origin.y + _eye_up
	_rest_hips = _rest_global(_bone["Hips"]).origin.y
	_rest_ankle = _rest_global(_bone["LeftFoot"]).origin.y if _bone.has("LeftFoot") else 0.08
	_hips_rest = skel.get_bone_rest(_bone["Hips"]).origin
	_scale = (user_height * 0.935) / max(_rest_eye, 0.3)
	model.scale = Vector3.ONE * _scale
	_apply_arm_scale(arm_scale)
	_fit_eye_and_legs()
	_route_layers()
	_build_ik()
	_build_springs()
	_calibrate_hands()
	_find_face()
	_find_fingers()
	_idx_bones = [[skel.find_bone("LeftIndexIntermediate"), skel.find_bone("LeftIndexDistal")], [skel.find_bone("RightIndexIntermediate"), skel.find_bone("RightIndexDistal")]]
	index_tip = [null, null]
	if not skel.skeleton_updated.is_connected(_read_tips): skel.skeleton_updated.connect(_read_tips)
	physique = Node3D.new(); physique.name = "Physique"; physique.set_script(load("res://scripts/avatar_physique.gd"))
	add_child(physique)
	physique.fit(skel, model, is_self)
	ready_ok = true
	return true

## ---------- WHERE MY EYES ARE IN THIS BODY + HOW I CROUCH (10-27, spec P1: "crouching puts knees ~6 in too far forward and
## hips ~6 in back, kicking props" → "head/hand-only IK crouch pose and collision alignment; no full-body tracking") ----------
## Measured in the sim (harness/xr/xr_body.py C1–C3): (1) the feet stood a fixed 6 cm behind the headset whatever the avatar, while
## the hips go where the avatar's EYES land on the headset — so the body leaned: anna's hips 11 cm behind her feet standing.
## Its cause: VRM eye offsets are all over the place (0 on kyle and most others, −6 cm = BEHIND the head on base_male/shino —
## a VRM0 axis flip — and +15 cm on anna/bee), so the eye point is sanity-checked here (the eye bones when the rig has them).
## (2) Crouching dropped the hips straight down over feet that stayed put: the only way the legs can fold then is knees out
## front — 21 cm ahead of the eyes at a 47 cm crouch (into the chess table you're crouched at). A real squat keeps the body's
## centre of mass over the feet: the trunk leans forward more the deeper you go (squat kinematics review: Schoenfeld 2010,
## J Strength Cond Res 24(12)), the hips sit back, the knees end up roughly under the eyes. Now: trunk lean ≤ LEAN_MAX with
## depth, hips placed by that lean, feet under the trunk's centre of mass and moved back only as far as it takes to keep the
## knees ≤ KNEE_AHEAD in front of the eyes (shin tilt ≤ SHIN_MAX). Standing = feet under the hips. LEAN_MAX / KNEE_AHEAD /
## SHIN_MAX are MY ESTIMATES of a natural deep squat — to be tuned against Zeke's own crouch in the headset.
const EYE_FWD_FALLBACK := 0.07          ## m: eyes ahead of the head bone when the rig doesn't say (the old fallback)
const LEAN_MAX := 45.0                  ## degrees of trunk lean at a full crouch
const CROUCH_FULL := 0.42               ## a full crouch = the eyes this fraction of standing eye height lower
const KNEE_AHEAD := 0.05                ## m: knees at most this far ahead of the eyes (a squat's knees sit about under them)
const SHIN_MAX := 45.0                  ## degrees: shin tilt (ankle dorsiflexion) the feet-back search may use — ~40° is a
                                        ## heels-down squat's limit, a little more with the heels coming up
## (kylecrouch-1103) PROPORTIONS: LEAN_MAX was tuned on anna. kyle — every new friend's DEFAULT — has long legs on a short
## trunk (hips at 72% of eye height, anna 65%; thigh+shin 1.00 m vs 0.89 m at 1.74 m), so at the same eye height his hips
## stay ~10 cm higher, the folded thigh points out front, and with the shin already at SHIN_MAX his knees were 15–17 cm
## ahead of the eyes (bruno, thigh 0.52 / shin 0.36: 18–19 cm). The feet can't fix it — at depth moving them back barely moves
## the knee (scratch sim). What a long-femured squatter really does: lean the trunk further, and open the knees out
## over the toes (the bend leaves the sagittal plane, so the knee sticks out less). Both are now in the model: the knees
## open up to KNEE_OUT with depth on every avatar, and the lean goes past LEAN_MAX — toward LEAN_LIMIT, only as far as
## THIS body needs to bring its knees to KNEE_AHEAD (anna & co. never need it and keep the 45° squat).
const LEAN_LIMIT := 65.0                ## degrees: the most a long-legged body leans at a full crouch to keep its knees in
const KNEE_OUT := 30.0                  ## degrees: knees open outward (out of the sagittal plane) at a full crouch
const HIPS_BEHIND := 0.04              ## m: the hips sit at most this far behind the ankles (xr/body C3 allows 5 cm)
var _splay := 0.0                       ## this frame's knee opening (rad)
var _crouch_key := -1.0                 ## the eye height (mm) the cached crouch solve below was made for
var _crouch_sol := Vector4.ZERO          ## cached (lean, hips_back, hips_h, feet_back)
var _eye_fwd := 0.0                     ## rest: eyes ahead of the hips (model units)
var _hip_drop := 0.08                   ## rest: hip joint (UpperLeg) below the Hips bone (model units)
var _thigh := 0.42
var _shin := 0.42
var _lean_len := 0.4                    ## rest: Spine bone → Head bone height — the part that leans (the head stays level)
var _lean := 0.0                        ## this frame's trunk lean (rad)
var crouch := {}                        ## tests: this frame's crouch numbers

## ---------- WHERE THIS MODEL'S EYES ARE (10-30, Zeke in the Bee: "my eyes are inside its NECK") ----------
## The camera sits wherever this point lands (drive() puts it on the headset) and the avatar is SCALED by it (eyes at
## height × 0.935), so a wrong eye point = you look out of the neck AND the avatar comes out too tall. Measured on every
## bundled avatar (harness/unit/avatar_eyes_unit.gd): the old rule — LookOffset height, forward only if 2–12 cm ahead of
## the head bone — put the camera AT THE HEAD BONE (the top of the neck) on 9 of 13: 100Avatars/most VRMs leave the
## LookOffset on the head bone, and godot-vrm's eye bones were used for depth only. Eyes 6.6–37 cm above the camera
## (kyle 11, olivia 13, jimmy 17, jennifer 37 cm) ⇒ those avatars stood 9–37 cm taller than the player. The Bee's
## LookOffset (put between its compound eyes by the build) was RIGHT but 15 cm ahead of its head bone ⇒ thrown away for
## the 7 cm fallback ⇒ camera 8 cm behind its eyes, where the head meets the fur collar.
## Evidence, best first (each is a point ON this model, not a rule of thumb):
##   lids         an eyes-closed blend shape: the eyelid vertices' travel midpoint (≈ the eye's centre line), 1.2 cm
##                in (the eyeball centre sits ~12 mm behind the lid surface)
##   eye_bones    LeftEye/RightEye midpoint (VRoid puts these deep — only when there's no blink shape)
##   look_offset  a LookOffset that is OFF the head bone and inside the head's own geometry
##   mouth        a mouth-open shape's moved vertices + EYE_ABOVE_MOUTH up, EYE_BEHIND_MOUTH in (fitted on the avatars
##                that have both lids and a mouth: see the unit suite)
##   (else)       the old LookOffset/fallback rule ("look_raw" / "none")
const LID_IN := 0.012
const EYE_ABOVE_MOUTH := 0.065
const EYE_BEHIND_MOUTH := 0.02
var eye_source := ""
static var _eye_cache := {}            ## bundled avatar id → [skeleton-space eye point, source] (the meshes never change)

func _locate_eyes() -> Array:
	var key := avatar_id if not (AvatarBodyList.is_private(avatar_id) or AvatarShare.is_shared(avatar_id)) else ""
	if key != "" and _eye_cache.has(key):
		var c: Array = _eye_cache[key]
		return [skel.global_transform * (c[0] as Vector3) if c[0] != null else null, c[1]]
	var f: Vector3 = (global_transform.basis * Vector3.FORWARD).normalized()
	var res: Array = [null, "none"]
	var lids = _shape_centroid(func(n: String) -> bool:
		return n.ends_with("fcl_eye_close") or n.ends_with("vrc_blink") or n.ends_with("v_blink") or n == "eye_close" or n.ends_with("_blink") or n == "blink")
	var le := skel.find_bone("LeftEye"); var re := skel.find_bone("RightEye")
	if lids != null:
		res = [(lids as Vector3) - f * LID_IN, "lids"]
	elif le >= 0 and re >= 0:
		res = [skel.global_transform * ((_rest_global(le).origin + _rest_global(re).origin) * 0.5), "eye_bones"]
	else:
		var look := model.find_child("LookOffset", true, false) as Node3D
		var lp = null
		if look:
			lp = look.global_position
			# a glTF avatar's LookOffset hangs off a BoneAttachment3D that hasn't followed its bone yet: use the bone's rest
			var ba := look.get_parent() as BoneAttachment3D
			if ba and ba.bone_idx >= 0: lp = skel.global_transform * (skel.get_bone_global_rest(ba.bone_idx) * look.transform).origin
		var hb: Vector3 = skel.global_transform * _rest_global(_bone["Head"]).origin
		if lp != null and (lp as Vector3).distance_to(hb) > 0.01 and _inside_head(lp, f):
			res = [lp, "look_offset"]
		else:
			var mouth = _shape_centroid(func(n: String) -> bool:
				return n.ends_with("mth_a") or n.ends_with("v_aa") or n.ends_with("mouth_wide") or n.ends_with("mouth_a") or n.ends_with("_a"))
			if mouth != null: res = [(mouth as Vector3) + Vector3.UP * EYE_ABOVE_MOUTH - f * EYE_BEHIND_MOUTH, "mouth"]
			elif lp != null: res = [lp, "look_raw"]
	if key != "": _eye_cache[key] = [skel.global_transform.affine_inverse() * (res[0] as Vector3) if res[0] != null else null, res[1]]
	return res

## world centroid of the vertices a blend shape moves (> 1 mm), at the MIDDLE of their travel; null if no such shape
func _shape_centroid(want: Callable) -> Variant:
	var sum := Vector3.ZERO; var n := 0
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var nm := str(mi.name)
		if not (mi.mesh is ArrayMesh) or nm.ends_with("(Shadow)") or nm.ends_with("(Headless)"): continue
		var am: ArrayMesh = mi.mesh
		for bi in am.get_blend_shape_count():
			if not want.call(str(am.get_blend_shape_name(bi)).to_lower()): continue
			for s in am.get_surface_count():
				var bsa: Array = am.surface_get_blend_shape_arrays(s)
				if bi >= bsa.size(): continue
				var base: PackedVector3Array = am.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
				var bv: PackedVector3Array = bsa[bi][Mesh.ARRAY_VERTEX]
				for k in mini(base.size(), bv.size()):
					if base[k].distance_squared_to(bv[k]) > 1e-6:
						sum += mi.global_transform * ((base[k] + bv[k]) * 0.5); n += 1
			break
	return sum / float(n) if n >= 6 else null

## a point is inside this avatar's head: between the head's lowest and highest vertex and no further forward than its
## front (vertices skinned mostly to the Head bone or its children — antennae, eyes, jaw)
func _inside_head(p: Vector3, f: Vector3) -> bool:
	var head: int = _bone["Head"]
	var lo := INF; var hi := -INF; var front := -INF
	var hb: Vector3 = skel.global_transform * _rest_global(head).origin
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var nm := str(mi.name)
		if mi.mesh == null or mi.skin == null or nm.ends_with("(Shadow)") or nm.ends_with("(Headless)"): continue
		var sk: Skin = mi.skin
		var in_head := {}
		for bi in sk.get_bind_count():
			var b := sk.get_bind_bone(bi)
			if b < 0: b = skel.find_bone(sk.get_bind_name(bi))
			var p2 := b
			while p2 >= 0 and p2 != head: p2 = skel.get_bone_parent(p2)
			if p2 == head: in_head[bi] = true
		if in_head.is_empty(): continue
		for s in mi.mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(s)
			var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var B = arr[Mesh.ARRAY_BONES]; var W = arr[Mesh.ARRAY_WEIGHTS]
			if B == null or W == null or V.is_empty(): continue
			var per: int = (B as PackedInt32Array).size() / V.size()
			for i in range(0, V.size(), maxi(1, V.size() / 4000)):
				var best := 0; var bw := -1.0
				for k in per:
					if W[i * per + k] > bw: bw = W[i * per + k]; best = B[i * per + k]
				if not in_head.has(best): continue
				var w: Vector3 = mi.global_transform * V[i]
				lo = minf(lo, w.y); hi = maxf(hi, w.y); front = maxf(front, (w - hb).dot(f))
	return p.y > lo and p.y < hi and (p - hb).dot(f) < front

func _fit_eye_and_legs() -> void:
	var sb := skel.global_transform.basis.orthonormalized().inverse()
	var f: Vector3 = (sb * (global_transform.basis * Vector3.FORWARD)).normalized()       # body forward, skeleton space
	var u: Vector3 = (sb * Vector3.UP).normalized()
	var fw: float = EYE_FWD_FALLBACK / max(_scale, 0.01)
	if eye_source in ["lids", "eye_bones", "look_offset", "mouth"]:
		fw = (_eye_vec as Vector3).dot(f)                       # measured on THIS model (_locate_eyes): keep it whole
	elif _eye_vec != null and (_eye_vec as Vector3).dot(f) * _scale >= 0.02 and (_eye_vec as Vector3).dot(f) * _scale <= 0.12:
		fw = (_eye_vec as Vector3).dot(f)                       # a plausible LookOffset: keep it
	var ev: Vector3 = _eye_vec if _eye_vec != null else u * _eye_up
	_eye_vec = ev - f * ev.dot(f) + f * fw                     # (only the forward part changes: the height sets the scale)
	_eye_fwd = (_rest_global(_bone["Head"]).origin + (_eye_vec as Vector3) - _rest_global(_bone["Hips"]).origin).dot(f)
	var spn := skel.find_bone("Spine")
	_lean_len = (_rest_global(_bone["Head"]).origin.y - _rest_global(spn).origin.y) if spn >= 0 else 0.75 * (_rest_eye - _rest_hips)
	_crouch_key = -1.0                                   # (a new model or height: the cached crouch is stale)
	var ul := skel.find_bone("LeftUpperLeg")
	if ul >= 0 and _bone["LeftLowerLeg"] >= 0 and _bone["LeftFoot"] >= 0:
		_hip_drop = _rest_global(_bone["Hips"]).origin.y - _rest_global(ul).origin.y
		_thigh = _rest_global(ul).origin.distance_to(_rest_global(_bone["LeftLowerLeg"]).origin)
		_shin = _rest_global(_bone["LeftLowerLeg"]).origin.distance_to(_rest_global(_bone["LeftFoot"]).origin)

## crouch depth for an eye height: 0 standing (or bobbing a little) … 1 at a full crouch — the lean is LEAN_MAX × this
func _crouch_depth(eye_h: float) -> float:
	var E := _rest_eye * _scale
	var u: float = clamp((E - eye_h) / (CROUCH_FULL * E), 0.0, 1.0)
	return smoothstep(0.08, 1.0, u)

## hips (back, height) for a trunk lean at an eye height — the lean pivots at the Spine bone, the head stays level
func _hips_for(eye_h: float, lean: float) -> Vector2:
	var Lt := (_rest_eye - _rest_hips) * _scale; var Ll := _lean_len * _scale
	var hh: float = max(min(_rest_hips * _scale, eye_h - (Lt - Ll * (1.0 - cos(lean)))), 0.25)
	return Vector2(_eye_fwd * _scale + Ll * sin(lean), hh)

## (kylecrouch-1103) the whole crouch for an eye height: knees open with depth; lean = LEAN_MAX's squat unless THIS body's
## knees are still > KNEE_AHEAD out front, then the least extra lean (≤ LEAN_LIMIT) that brings them in. Continuous in
## eye_h (bisections, no candidate jumps); cached per mm of eye height (standing costs one knee evaluation).
func _crouch_solve(eye_h: float) -> Vector4:
	var key := roundf(eye_h * 1000.0)
	if key == _crouch_key: return _crouch_sol
	var d := _crouch_depth(eye_h)
	_splay = deg_to_rad(KNEE_OUT) * d
	var lo := deg_to_rad(LEAN_MAX) * d
	var sol := _crouch_at(eye_h, lo)
	if sol.w > KNEE_AHEAD and LEAN_LIMIT > LEAN_MAX:
		var hi := deg_to_rad(LEAN_LIMIT) * d
		var top := _crouch_at(eye_h, hi)
		if top.w > KNEE_AHEAD: sol = top
		else:
			for i in 10:
				var mid := (lo + hi) * 0.5
				if _crouch_at(eye_h, mid).w > KNEE_AHEAD: lo = mid
				else: hi = mid
			sol = _crouch_at(eye_h, hi)
	_lean = sol.x
	_crouch_key = key; _crouch_sol = Vector4(sol.x, sol.y, sol.z, _feet_back(sol.y, sol.z))
	return _crouch_sol
## (lean, hips_back, hips_h, knee ahead of the eyes) for one lean — _feet_back reads _lean
func _crouch_at(eye_h: float, lean: float) -> Vector4:
	_lean = lean
	var hp := _hips_for(eye_h, lean)
	var fb := _feet_back(hp.x, hp.y)
	return Vector4(lean, hp.x, hp.y, _knee_x(hp.x, hp.y, fb, 0.08 * _scale))

## the knee's forward position (m ahead of the eyes) for hips at (−hb, hh) and the ankle at (−fb, ah): two-bone geometry,
## bending forward (the knee pole is in front) and opened out by _splay (the bend's forward part shrinks by cos)
func _knee(hb: float, hh: float, fb: float, ah: float) -> Vector2:
	var T := _thigh * _scale; var S := _shin * _scale
	var H := Vector2(-hb, hh - _hip_drop * _scale); var A := Vector2(-fb, ah)
	var d: float = clamp(H.distance_to(A), 1e-4, T + S - 1e-4)
	var u := (A - H).normalized()
	var a := (T * T - S * S + d * d) / (2.0 * d)
	var h := sqrt(maxf(T * T - a * a, 0.0))
	var perp := Vector2(-u.y, u.x) if -u.y >= 0.0 else Vector2(u.y, -u.x)      # the side toward the front (+x)
	var b := perp * h
	b.x *= cos(_splay)
	return H + u * a + b
func _knee_x(hb: float, hh: float, fb: float, ah: float) -> float: return _knee(hb, hh, fb, ah).x
## shin tilt from vertical (degrees) for those feet
func _shin_deg(hb: float, hh: float, fb: float, ah: float) -> float:
	var k := _knee(hb, hh, fb, ah)
	return rad_to_deg(atan2(absf(k.x + fb), maxf(k.y - ah, 1e-4)))

## feet: under the trunk's centre of mass (standing: under the hips), then back until the knees are ≤ KNEE_AHEAD ahead of
## the eyes — at most 10 cm behind the hips (further would be a kneel, not a crouch)
func _feet_back(hb: float, hh: float) -> float:
	var ah := 0.08 * _scale
	var fb: float = hb - 0.5 * _lean_len * _scale * sin(_lean)
	# (kylecrouch-1103) …and back under the hips (≤ HIPS_BEHIND behind them) as far as a heels-down shin (SHIN_MAX) allows.
	# This used to come free with the knee search below; with the knees opening out it stops early, and anna's hips sat
	# 11 cm behind her ankles (base_male's 14 cm already, on main). Short legs at depth (jennifer, kate) can't: their deep
	# squat sits behind the heels, as a real one does
	var want := hb - HIPS_BEHIND
	if fb < want:
		if _shin_deg(hb, hh, want, ah) <= SHIN_MAX: fb = want
		elif _shin_deg(hb, hh, fb, ah) < SHIN_MAX:
			var a0 := fb; var a1 := want
			for i in 12:
				var m := (a0 + a1) * 0.5
				if _shin_deg(hb, hh, m, ah) <= SHIN_MAX: a0 = m
				else: a1 = m
			fb = a0
	if _knee_x(hb, hh, fb, ah) <= KNEE_AHEAD: return fb
	var lo := fb; var hi := hb + 0.10
	for i in 14:                                    # back until the knees are in, or the shin can't tilt further
		var mid := (lo + hi) * 0.5
		if _knee_x(hb, hh, mid, ah) > KNEE_AHEAD and _shin_deg(hb, hh, mid, ah) < SHIN_MAX: lo = mid
		else: hi = mid
	return lo if _shin_deg(hb, hh, hi, ah) > SHIN_MAX else hi

class FootFlat extends SkeletonModifier3D:
	var feet := []
	func _process_modification() -> void:
		var sk := get_skeleton()
		if sk == null: return
		for b in feet:
			if b < 0: continue
			sk.set_bone_global_pose(b, Transform3D(sk.get_bone_global_rest(b).basis, sk.get_bone_global_pose(b).origin))

## godot-vrm head hiding (import option BothLayersWithShadow, first-person layer 8 / third-person 16):
## each head mesh comes as FULL (16) + "(Headless)" (8) + "(Shadow)" shadow-only (8).
## Me:     headless copy → my eyes (layer 8, mirrors skip it) so I see my body but not inside my head;
##         full mesh → mirrors only (layer 2), no shadow; the Shadow copy gives my shadow its head.
## Others: full mesh → everyone (layer 4); their headless/shadow copies hidden.
func _route_layers() -> void:
	var need_shadow: Array = []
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
				if m.get_parent() and m.get_parent().get_node_or_null(NodePath(str(m.name) + " (Shadow)")) == null: need_shadow.append(m)
			elif first and not third:
				m.layers = 8                                           # keeps its own shadow setting
			else:
				m.layers = 2 | 8
		else:
			if first and not third:
				m.visible = false
			else:
				m.layers = 4; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# MY HEAD'S SHADOW (spec P1 "player avatar head casts no shadow", 10-27): a mesh shown only in mirrors (my head/helmet)
	# had its shadow switched off and relied on godot-vrm's "(Shadow)" copy — which only .vrm imports have. A private glTF
	# avatar (Zeke's: R_Avatar + SpartanHelmet, unannotated ⇒ the helmet is mirror-only) had NO head shadow. Give every
	# mirror-only mesh without one a shadow-only twin on my eyes' layer (same skin + skeleton ⇒ the same pose).
	for m in need_shadow:
		var sc: MeshInstance3D = m.duplicate()
		sc.name = str(m.name) + " (Shadow)"
		sc.layers = 8; sc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		m.get_parent().add_child(sc); Solid.decor(sc)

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
	# SPINE SHARE (10-25, joint sweep): the upper back takes part of a TURN too — Spine 8 %, Chest/UpperChest 12 %, then
	# the neck and head — so no single joint turns more than ~half a look (was neck 40 % / head 60 %). The hips slide to
	# keep the EYES on the headset (_eyes_on_headset: looking down = hips back, like a real body).
	# ...of the TURN (yaw) only: pitch in the spine lowers the pivot, so looking down 60° swung the avatar's eyes 23 cm
	# down — more than standing up straight could take back (measured). Pitch stays neck 40 % / head 60 %.
	var q_tw := Quaternion(0, Q.y, 0, Q.w).normalized() if absf(Q.y) + absf(Q.w) > 1e-6 else Quaternion()   # yaw about world up
	var q_sw := Q * q_tw.inverse()
	var acc := 0.0
	# CHEST TRACKER (10-26): the spine BENDS so my upper chest sits where the real one is — a lean, a hunch, an arch the
	# headset alone can't tell from a craned neck. The bend (hips→upper-chest rest direction → hips→tracker), ≤ 60°, is spread
	# from the Spine bone up; the head still answers only to the headset.
	var q_ch := Quaternion()
	var uc := skel.find_bone("UpperChest")
	var sp := skel.find_bone("Spine")
	if fbt.has("chest") and uc >= 0 and sp >= 0 and _bone["Hips"] >= 0 and not OLD_IK:
		# aim: the point on the hips→tracker line at MY hips→upper-chest length; the spine pivots at the Spine bone (above
		# the pelvis) so the upper chest LANDS on that point (measured: aiming the direction alone gave half the lean)
		var hw: Vector3 = skel.global_transform * skel.get_bone_global_pose(_bone["Hips"]).origin
		var so: Vector3 = skel.global_transform * skel.get_bone_global_pose(sp).origin
		var L_uc: float = (S * (_rest_global(uc).origin - _rest_global(_bone["Hips"]).origin)).length()
		var dirw: Vector3 = ((fbt["chest"] as Vector3) - hw).normalized()
		var v_rest: Vector3 = Basis(q_tw) * (S * (_rest_global(uc).origin - _rest_global(sp).origin))
		var v_want: Vector3 = (hw + dirw * L_uc) - so
		if v_rest.length() > 1e-4 and v_want.length() > 1e-4:
			var ax := v_rest.normalized().cross(v_want.normalized())
			var ang := v_rest.normalized().angle_to(v_want.normalized())
			if ax.length() > 1e-5: q_ch = Quaternion(ax.normalized(), minf(ang, deg_to_rad(60.0)))
	elif _lean > 0.001 and not OLD_IK:
		# CROUCH (10-27): the trunk leans forward with depth (_crouch_solve) — the head still answers only to the headset
		q_ch = Quaternion(B.x.normalized(), -_lean)
	var bend := {"Spine": 1.0, "Chest": 1.0, "UpperChest": 1.0}   # (one tracker = one point: the upper chest must LAND on it)
	for sb in (SPINE_SHARES if not OLD_IK else []):
		var bi := skel.find_bone(sb[0])
		if bi < 0: continue
		acc += sb[1]
		var bg := skel.get_bone_global_pose(bi)
		var qb := Quaternion().slerp(q_ch, float(bend.get(sb[0], 0.0)))
		skel.set_bone_global_pose(bi, Transform3D(S.inverse() * (Basis(qb) * Basis(Quaternion().slerp(q_tw, acc)) * (S * _rest_global(bi).basis.orthonormalized())), bg.origin))
	if _bone["Neck"] >= 0:
		var Qn := Quaternion().slerp(q_sw, NECK_SHARE) * Quaternion().slerp(q_tw, acc + NECK_SHARE * (1.0 - acc))   # (old: acc = 0 ⇒ NECK_SHARE of all)
		if _lean > 0.001 and not fbt.has("chest") and not OLD_IK: Qn = q_ch * Qn          # (crouch: the neck leans with the trunk)
		var ng := skel.get_bone_global_pose(_bone["Neck"])
		var n_world := Basis(Qn) * (S * _rest_global(_bone["Neck"]).basis.orthonormalized())
		skel.set_bone_global_pose(_bone["Neck"], Transform3D(S.inverse() * n_world, ng.origin))
	var hg := skel.get_bone_global_pose(_bone["Head"])
	var world_rest := S * _rest_global(_bone["Head"]).basis.orthonormalized()
	var world_want := Basis(Q) * world_rest
	skel.set_bone_global_pose(_bone["Head"], Transform3D(S.inverse() * world_want, hg.origin))
	if not OLD_IK: _eyes_on_headset(head)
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
		var ek := ("l" if side == "L" else "r") + "_elbow"
		if fbt.has(ek):                                      # an ELBOW tracker: the elbow bends toward where it really is (10-26)
			var ep: Vector3 = fbt[ek]
			_t[("LElbow" if side == "L" else "RElbow")].global_position = sh + (ep - sh).normalized() * (_upper_len[side] + 0.3)

## SITTING: hips on the seat, thighs forward, shins down, feet on the floor; head + hands still tracked.
func _drive_seated(head: Transform3D, left: Transform3D, right: Transform3D, delta: float) -> void:
	_lean = 0.0; _splay = 0.0; _crouch_key = -1.0; crouch = {}
	var st: Transform3D = seat
	var face: Vector3 = -st.basis.z                                   # the way the sitter faces
	_yaw = atan2(-face.x, -face.z)
	var body := Basis(Vector3.UP, _yaw)
	var hips_h: float = st.origin.y - seat_floor + 0.06 * _scale
	global_transform = Transform3D(body, Vector3(st.origin.x, seat_floor, st.origin.z) - body * Vector3(0, 0, -0.04))
	var hips_world := global_transform * Vector3(0, hips_h, 0)
	var hp := skel.get_bone_pose_position(_bone["Hips"])
	var hips_skel := (skel.global_transform.affine_inverse() * hips_world)
	skel.set_bone_pose_position(_bone["Hips"], Vector3(_hips_rest.x, hips_skel.y, _hips_rest.z))   # x/z from REST: _drive_upper offsets them per frame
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
## THE FINGERTIP YOU SEE (10-30, Zeke: the wrist-menu buttons are "off"): each index finger's tip after IK + finger curl, read
## in skeleton_updated (the only time the posed bones exist) — the distal joint + its phalanx, extrapolated from the middle one
## (distal ≈ 0.75 × middle phalanx: Buryanov & Kotiuk 2010 phalanx ratios). null until the first update / without the bones.
var index_tip := [null, null]              ## [left, right] world Vector3
var _idx_bones := [[-1, -1], [-1, -1]]
func _read_tips() -> void:
	var g := skel.global_transform
	for i in 2:
		var mb: int = _idx_bones[i][0]; var db: int = _idx_bones[i][1]
		if mb < 0 or db < 0: index_tip[i] = null; continue
		var pd := g * skel.get_bone_global_pose(db).origin; var pm := g * skel.get_bone_global_pose(mb).origin
		index_tip[i] = pd + (pd - pm) * 0.75 + (pd - pm).normalized() * 0.004 * _scale   # + the fingertip pad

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
				_fingers.append([b, skel.get_bone_rest(b).basis.get_rotation_quaternion(), axis_l, deg_to_rad(ang), 0 if side == "Left" else 1, which,
					["Thumb", "Index", "Middle", "Ring", "Little"].find(f)])

func _pose_fingers() -> void:
	var dt := get_process_delta_time()
	for h in 2: _gw[h] = move_toward(_gw[h], 1.0 if int(gesture[h]) > 0 else 0.0, dt / 0.08)   # blend over 80 ms
	for fd in _fingers:
		var g: float = curl.x if fd[4] == 0 else curl.z
		var t: float = curl.y if fd[4] == 0 else curl.w
		var th: float = thumb[fd[4]]
		var c: float = g if fd[5] == 0 else (t if fd[5] == 1 else (th if th >= 0.0 else min(g, max(t, g * 0.6))))
		var gid: int = int(gesture[fd[4]])
		if gid > 0 and gid < GESTURE_CURL.size() and fd.size() > 6 and int(fd[6]) >= 0:
			var preset: float = GESTURE_CURL[gid][int(fd[6])]
			if gid == 1 and int(fd[6]) == 1: preset = maxf(t, 0.6)          # a fist's index follows the trigger
			c = lerpf(c, preset, _gw[fd[4]])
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

## ---------- JOINT HEALTH (10-25, Zeke: "so the joints don't look twisted") ----------
## Angles (degrees) of one arm's FINAL pose (call from skeleton_updated — modifiers' output only exists then):
##   elbow_flex   0 = straight · elbow_hinge_err  how far the elbow bends about an axis OTHER than the anatomical hinge
##   (a sideways "broken" elbow — only meaningful when flexed) · forearm_roll  forearm twist vs the upper arm (pronation
##   share; the elbow's skin sees it) · wrist_twist  hand twist vs the forearm about its axis (a real wrist can't twist —
##   the candy-wrapper) · wrist_flex / wrist_dev  bend toward palm(+)/back(−) and toward thumb(+)/little finger(−)
##   · elbow_up / elbow_in  where the elbow points (body frame, 1 = straight up / into the torso).
## Bones point along +Y (Godot humanoid); the rest hinge = arm direction × body forward in the T-pose.
static func _swing_twist(q: Quaternion) -> Array:
	var tw := Quaternion(0, q.y, 0, q.w).normalized() if abs(q.y) + abs(q.w) > 1e-6 else Quaternion()
	var sw := q * tw.inverse()
	return [sw, wrapf(2.0 * atan2(q.y, q.w), -PI, PI)]

func joint_report(pre: String) -> Dictionary:
	if not ready_ok: return {}
	var ua := skel.find_bone(pre + "UpperArm"); var la := skel.find_bone(pre + "LowerArm"); var hd := skel.find_bone(pre + "Hand")
	if ua < 0 or la < 0 or hd < 0: return {}
	var gu := skel.get_bone_global_pose(ua); var gl := skel.get_bone_global_pose(la); var gh := skel.get_bone_global_pose(hd)
	var ru := _rest_global(ua); var rl := _rest_global(la); var rh := _rest_global(hd)
	var out := {}
	# elbow: forearm vs upper arm, relative to rest
	var de := Quaternion((ru.basis.orthonormalized().inverse() * rl.basis.orthonormalized()).inverse() * (gu.basis.orthonormalized().inverse() * gl.basis.orthonormalized()))
	var st := _swing_twist(de)
	var sw: Quaternion = st[0]
	out["forearm_roll"] = rad_to_deg(st[1])
	out["elbow_flex"] = rad_to_deg(gu.basis.y.normalized().angle_to(gl.basis.y.normalized()))
	# anatomical hinge in the forearm's rest frame (skeleton space: body forward = model forward)
	var fwd_s: Vector3 = (skel.global_transform.basis.orthonormalized().inverse() * (global_transform.basis * Vector3.FORWARD)).normalized()
	var arm_s: Vector3 = (rl.origin - ru.origin).normalized()
	var hinge_s: Vector3 = arm_s.cross(fwd_s).normalized()
	var hinge_l: Vector3 = (rl.basis.orthonormalized().inverse() * hinge_s).normalized()
	if out["elbow_flex"] > 20.0:
		var ax := Vector3(sw.x, sw.y, sw.z)
		out["elbow_hinge_err"] = rad_to_deg(ax.normalized().angle_to(hinge_l)) if ax.length() > 1e-5 else 0.0
		if out["elbow_hinge_err"] > 90.0: out["elbow_hinge_err"] = 180.0 - out["elbow_hinge_err"]
	else:
		out["elbow_hinge_err"] = 0.0
	# wrist: hand vs forearm, relative to rest
	var dw := Quaternion((rl.basis.orthonormalized().inverse() * rh.basis.orthonormalized()).inverse() * (gl.basis.orthonormalized().inverse() * gh.basis.orthonormalized()))
	var sw2: Array = _swing_twist(dw)
	out["wrist_twist"] = rad_to_deg(sw2[1])
	# flex/deviation: the swing's effect on the finger direction, in the hand's rest frame — palm normal = −Y (T-pose)
	var palm_s := Vector3.DOWN; var thumb_s := fwd_s
	var fing_rest := Vector3.UP                                    # hand bone axis (local)
	var fing_now: Vector3 = (sw2[0] as Quaternion) * fing_rest
	var to_world := rh.basis.orthonormalized()                     # hand rest local → skeleton
	var f := (to_world * fing_now).normalized(); var f0 := (to_world * fing_rest).normalized()
	out["wrist_bend"] = rad_to_deg(f.angle_to(f0))                               # total (real wrists: ≲ 80°)
	out["wrist_flex"] = rad_to_deg(asin(clamp(f.dot(palm_s), -1.0, 1.0)))       # toward the palm (+) / back (−)
	out["wrist_dev"] = rad_to_deg(asin(clamp(f.dot(thumb_s), -1.0, 1.0)))       # toward the thumb (+) / little finger (−)
	# where the elbow points: elbow offset from the shoulder→wrist line, in the body frame
	var S := gu.origin; var E := gl.origin; var W := gh.origin
	var u := (W - S).normalized()
	var off := (E - S) - u * (E - S).dot(u)
	if off.length() > 0.005:
		var o := off.normalized()
		var side := 1.0 if pre == "Right" else -1.0
		var right_s: Vector3 = (skel.global_transform.basis.orthonormalized().inverse() * (global_transform.basis * Vector3.RIGHT)).normalized()
		out["elbow_up"] = o.dot((skel.global_transform.basis.orthonormalized().inverse() * Vector3.UP).normalized())
		out["elbow_in"] = -o.dot(right_s) * side
	# how far the hand target is beyond this avatar's arm (m, world): out of reach ⇒ the arm points at it, hand lags
	var tgt: Node3D = _t.get(("L" if pre == "Left" else "R") + "Hand")
	if tgt:
		var reach := (rl.origin.distance_to(ru.origin) + rh.origin.distance_to(rl.origin)) * skel.global_transform.basis.get_scale().x
		var sh_w := skel.global_transform * gu.origin
		out["overreach"] = snappedf(max(0.0, sh_w.distance_to(tgt.global_position) - reach * (1.0 + 0.15 if not OLD_IK else 1.0)), 0.001)   # arm_ik STRETCH
	for k in out: if k != "overreach": out[k] = snappedf(out[k], 0.1)
	return out

## EYES ON THE HEADSET (10-25): after the spine/neck/head have turned, slide the hips so this avatar's eyes are exactly
## where the player's eyes are — looking down, up or tilting no longer swings the avatar's head 4–8 cm off the real one
## (measured, harness/xr/xr_ik.py SPINE). Horizontal ≤ 20 cm, vertical ≤ 12 cm (the legs' IK absorbs it).
func _eye_world() -> Vector3:
	var hg := skel.get_bone_global_pose(_bone["Head"])
	if _eye_vec == null:                                              # no LookOffset: eyes above + in front of the head bone
		var sb := skel.global_transform.basis.orthonormalized().inverse()
		_eye_vec = (sb * Vector3.UP).normalized() * _eye_up + (sb * (global_transform.basis * Vector3.FORWARD)).normalized() * 0.07 / max(_scale, 0.01)
	var rh := _rest_global(_bone["Head"]).basis.orthonormalized()
	return skel.global_transform * (hg.origin + hg.basis.orthonormalized() * (rh.inverse() * (_eye_vec as Vector3)))

func _eyes_on_headset(head: Transform3D) -> void:
	# (no force_update_all_bone_transforms here: it runs the MODIFIER pipeline mid-frame — get_bone_global_pose already
	#  re-derives dirty bones, measured 10-25)
	var d: Vector3 = head.origin - _eye_world()
	# (a WAIST TRACKER pins the hips where the real hips are: only a little slide toward the eyes, the spine does the rest)
	var dh := Vector3(d.x, 0, d.z).limit_length(0.05 if fbt.has("waist") else 0.2)
	var stand_room: float = (_rest_hips * _scale) - (skel.global_transform * skel.get_bone_global_pose(_bone["Hips"]).origin).y + global_position.y
	var dv: float = clamp(d.y, -0.12, maxf(stand_room, 0.0))         # never lift the hips above standing (feet would float)
	var ds := skel.global_transform.basis.inverse() * (dh + Vector3(0, dv, 0))      # world → skeleton space (incl. scale)
	skel.set_bone_pose_position(_bone["Hips"], skel.get_bone_pose_position(_bone["Hips"]) + _to_bone_parent(_bone["Hips"], ds))

## a skeleton-space vector → the bone's parent-local space (for pose_position offsets)
func _to_bone_parent(b: int, v: Vector3) -> Vector3:
	var p := skel.get_bone_parent(b)
	return (skel.get_bone_global_pose(p).basis.inverse() * v) if p >= 0 else v

## head/neck/spine: each joint's rotation vs its rest (degrees) — the look should be spread, not one hinge
func spine_report() -> Dictionary:
	if not ready_ok: return {}
	var out := {}
	for nm in ["Spine", "Chest", "UpperChest", "Neck", "Head"]:
		var b := skel.find_bone(nm)
		if b < 0: continue
		var p := skel.get_bone_parent(b)
		var rel := skel.get_bone_global_pose(p).basis.orthonormalized().inverse() * skel.get_bone_global_pose(b).basis.orthonormalized()
		var rr := _rest_global(p).basis.orthonormalized().inverse() * _rest_global(b).basis.orthonormalized()
		out[nm] = snappedf(rad_to_deg(Quaternion(rr.inverse() * rel).get_angle()), 0.1)
	var hd := _eye_world()
	out["eye_pos"] = [snappedf(hd.x, 0.001), snappedf(hd.y, 0.001), snappedf(hd.z, 0.001)]
	return out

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
	# legs: Godot's TwoBoneIK3D. ARMS: arm_ik.gd (anatomical hinge elbow, swivel chosen from the hand's orientation,
	# forearm/wrist twist split, clavicle assist — 10-25, measured by harness/xr/xr_ik.py); targets + poles are the same nodes
	for n in ["LHand", "LElbow", "RHand", "RElbow"]: _target(n)
	var chains := [["LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LFoot", "LKnee"],
		["RightUpperLeg", "RightLowerLeg", "RightFoot", "RFoot", "RKnee"]]
	_ik.set_setting_count(chains.size())
	# FEET FLAT (10-27): TwoBoneIK3D leaves the foot at its rest angle RELATIVE TO THE SHIN, so a crouch (shin tilted) pitched
	# the soles toe-down off the floor. After the leg IK, each foot gets its standing orientation back (sole on the floor).
	var ff := FootFlat.new(); ff.name = "FootFlat"; ff.feet = [_bone["LeftFoot"], _bone["RightFoot"]]
	skel.add_child(ff)
	# after the IK: copy the controllers' rotation onto the hand bones (TwoBoneIK3D leaves hands at rest)
	for i in chains.size():
		var c: Array = chains[i]
		_ik.set_root_bone_name(i, c[0]); _ik.set_middle_bone_name(i, c[1]); _ik.set_end_bone_name(i, c[2])
		var tgt := _target(c[3]); var pole := _target(c[4])
		_ik.set_target_node(i, _ik.get_path_to(tgt))
		_ik.set_pole_node(i, _ik.get_path_to(pole))
	var arm := SkeletonModifier3D.new(); arm.set_script(load("res://scripts/arm_ik.gd")); arm.name = "ArmIK"
	arm.arms = [{"side": "L", "target": _t["LHand"], "pole": _t["LElbow"]}, {"side": "R", "target": _t["RHand"], "pole": _t["RElbow"]}]
	arm.body = self
	if not OLD_IK and arm.setup(skel):     # (IRIS_ARM_IK=old: A/B the previous chain)
		skel.add_child(arm)
	else:                                # a rig without a full arm chain: the old generic IK + hand copy
		arm.free()
		var ik2 := TwoBoneIK3D.new(); ik2.name = "ArmTwoBone"; skel.add_child(ik2); ik2.set_setting_count(2)
		for i in 2:
			var c: Array = [["LeftUpperArm", "LeftLowerArm", "LeftHand", "LHand", "LElbow"], ["RightUpperArm", "RightLowerArm", "RightHand", "RHand", "RElbow"]][i]
			ik2.set_root_bone_name(i, c[0]); ik2.set_middle_bone_name(i, c[1]); ik2.set_end_bone_name(i, c[2])
			ik2.set_target_node(i, ik2.get_path_to(_t[c[3]])); ik2.set_pole_node(i, ik2.get_path_to(_t[c[4]]))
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
	if fbt.has("waist"):                                     # a waist tracker: my body faces where my HIPS face (10-26)
		var wf2: Vector3 = -(fbt["waist"] as Transform3D).basis.z
		_yaw += wrapf(atan2(-wf2.x, -wf2.z) - _yaw, -PI, PI) * clamp(delta * 12.0, 0.0, 1.0)
	elif abs(diff) > deg_to_rad(35.0): _yaw += diff * clamp(delta * 4.0, 0.0, 1.0)
	_yaw = wrapf(_yaw, -PI, PI)
	var body := Basis(Vector3.UP, _yaw)
	# hips: drop with the head when crouching (and sit back as the trunk leans), never stretch above standing height;
	# feet under the body's centre of mass (see _fit_eye_and_legs)
	var eye_h := head.origin.y - floor_y
	# (the lean pivots at the Spine bone and tips the spine + neck; the head stays level, looking where you look)
	var hips_back: float; var hips_h: float; var feet_back: float
	if fbt.has("waist") or fbt.has("chest"):
		_lean = 0.0; _splay = 0.0; _crouch_key = -1.0
		var hp := _hips_for(eye_h, 0.0); hips_back = hp.x; hips_h = hp.y; feet_back = _feet_back(hips_back, hips_h)
	else:
		var cs := _crouch_solve(eye_h); _lean = cs.x; hips_back = cs.y; hips_h = cs.z; feet_back = cs.w
	global_transform = Transform3D(body, Vector3(head.origin.x, floor_y, head.origin.z) + body * Vector3(0, 0, feet_back))
	crouch = {"lean_deg": snappedf(rad_to_deg(_lean), 0.1), "hips_back": snappedf(hips_back, 0.001), "feet_back": snappedf(feet_back, 0.001),
		"knee_x_pred": snappedf(_knee_x(hips_back, hips_h, feet_back, 0.08 * _scale), 0.001), "hips_h": snappedf(hips_h, 0.001),
		"shin_deg": snappedf(_shin_deg(hips_back, hips_h, feet_back, 0.08 * _scale), 0.1), "knee_out_deg": snappedf(rad_to_deg(_splay), 0.1)}
	if fbt.has("waist"):
		# WAIST TRACKER: the body stands where the waist is (lean, step, sit back) and the hips ride its height, scaled by
		# the tracker's standing height (calibration) so a belt-high tracker puts THIS avatar's hips at their hips
		var w: Transform3D = fbt["waist"]
		var wf := -w.basis.z; wf.y = 0
		global_transform = Transform3D(body, Vector3(w.origin.x, floor_y, w.origin.z))
		var rest_w: float = float(fbt.get("waist_rest_h", 0.0))
		var wh: float = w.origin.y - floor_y
		hips_h = clamp(wh * (_rest_hips * _scale / rest_w) if rest_w > 0.3 else wh, 0.2, _rest_hips * _scale * 1.05)
	var hips_world := global_transform * Vector3(0, hips_h, 0)
	var hp := skel.get_bone_pose_position(_bone["Hips"])
	var hips_skel := (skel.global_transform.affine_inverse() * hips_world)
	# x/z from REST (_drive_upper's eyes-on-headset fine-tunes them per frame) + the crouch's sit-back behind the feet
	var sit: Vector3 = skel.global_transform.affine_inverse() * (hips_world + body * Vector3(0, 0, hips_back - feet_back)) - hips_skel
	if fbt.has("waist"): sit = Vector3.ZERO
	skel.set_bone_pose_position(_bone["Hips"], Vector3(_hips_rest.x + sit.x, hips_skel.y, _hips_rest.z + sit.z))
	_drive_upper(head, left, right, delta, hips_h)
	_t["LFoot"].global_position = global_transform * Vector3(-0.11 * _scale, 0.08 * _scale, 0.0)
	_t["RFoot"].global_position = global_transform * Vector3(0.11 * _scale, 0.08 * _scale, 0.0)
	# knee poles 0.6 m out front, opened out by the crouch's _splay (kylecrouch-1103: knees out over the toes)
	var ko := 0.12 + 0.6 * tan(_splay)
	_t["LKnee"].global_position = global_transform * Vector3(-ko, hips_h * 0.5, -0.6)
	_t["RKnee"].global_position = global_transform * Vector3(ko, hips_h * 0.5, -0.6)
	# FEET / KNEES from trackers when they're on (fbt.gd): the foot goes where the foot is; a knee tracker becomes the
	# knee's POLE (40 cm in front of the knee, along the body's forward) so the leg bends the way the real one does
	var bf := global_transform.basis * Vector3.FORWARD
	for sd in [["l", "L"], ["r", "R"]]:
		if fbt.has(sd[0] + "_foot"):
			var fp: Vector3 = fbt[sd[0] + "_foot"]               # fbt.gd: y = floor + how far the foot is LIFTED
			fp.y = max(fp.y, floor_y) + _rest_ankle * _scale         # … on top of THIS avatar's own ankle height
			_t[sd[1] + "Foot"].global_position = fp
		if fbt.has(sd[0] + "_knee"):
			_t[sd[1] + "Knee"].global_position = (fbt[sd[0] + "_knee"] as Vector3) + bf * 0.4

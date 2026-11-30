extends Node3D
## A player's VRM avatar, driven by head + two hands (later: full-body trackers).
## - at its OWN size (real_size; the player's tracking is scaled to it — see TRACKING SCALE), or, with Settings
##   "Match my height", scaled so its EYES sit at the player's real eye height (height_m × 0.935)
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
## (armik-1105) the OpenXR palm pose's finger axis vs the real hand's: Zeke's 11-05 take (arms hanging, walking) showed every
## avatar's wrist at ~30° RADIAL deviation with his real wrist neutral — the pose's −Z runs toward the thumb. Rotating the
## controller→hand mapping about the palm normal by this much puts a relaxed real wrist at a relaxed avatar wrist.
## (armik2-1106) 30 → 24: re-measured the same way (take t = 180–200 s, tilt 0, the adult rigs' median deviation: 17–35°,
## mean 24°) on the CORRECTED wrist reading — orthonormal palm frame + read on the radius; the old thumb axis leaned along
## the fingers and read ~6° more radial. Take K1 at 24 vs 30: anna 3.3 vs 5.0 %, seed_san 6.9 vs 12.2, oldmoustache 10.6 vs 16.1
static var PALM_TILT := float(OS.get_environment("IRIS_PALM_TILT")) if OS.get_environment("IRIS_PALM_TILT") != "" else 24.0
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
var seat_pegs = null              ## (moto9-1123) [left, right] foot-peg points (world) while RIDING a motorcycle: the riding pose — hips on
                                  ## the saddle and the body leaning WITH the bike (seat's full basis), feet on the pegs. null = a chair.
var springs: SkeletonModifier3D = null   ## avatar_springs.gd when the rig has antenna/tail/wing bones (the Bee)
var gesture := [0, 0]             ## displayed hand gesture per hand (gestures.gd ids; 0 = none → live curl)
var _gw := [0.0, 0.0]             ## blend toward the gesture's finger preset
## (holdposes-1114, DK-48) HAND POSES FOR HELD OBJECTS: per hand the grip type it holds (hold_poses.gd / data/hand_poses.json;
## "" = empty). Set every frame — my own rig (rig_xr.hold_poses), remotes from the co-op holders (remote_avatar._coop_hands).
## The fingers blend live → pose over HoldPoses.blend_in_s (BONELAB grab 0.25 s) and back over blend_out_s on release.
var hold := ["", ""]
var _hw := [0.0, 0.0]             ## blend weight toward the hold pose
var _hj := [[Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO], [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]]   ## this frame's pose joints per hand × finger
var _hpose := ["", ""]            ## the pose being blended (kept through the blend-out after the hand lets go)
static var HOLD_POSES := OS.get_environment("IRIS_HOLD_POSES") != "0"   ## A/B: =0 ⇒ the old 2-number hand_curl shape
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
## (d7a-body-1115, Zeke D7 answer 9: "YES drop the ±15 % arm stretch") RETIRED: the avatar keeps its own arms and the BONELAB-style
## mapping (body_model.gd, _remap_palms) puts the player's reach onto them. arm_scale stays READABLE (old calibration.cfg files, the
## net look's 3rd field) and is IGNORED; IRIS_ARM_STRETCH=1 = the old stretch (A/B).
var arm_scale := 1.0
static var ARM_STRETCH := OS.get_environment("IRIS_ARM_STRETCH") == "1"
func _apply_arm_scale(s: float) -> void:
	if absf(s - 1.0) < 0.001 or not ARM_STRETCH: return
	for pre in ["Left", "Right"]:
		for nm in [pre + "LowerArm", pre + "Hand"]:
			var b: int = _bone.get(nm, -1)
			if b < 0: continue
			var r := skel.get_bone_rest(b); r.origin *= s
			skel.set_bone_rest(b, r); skel.set_bone_pose_position(b, r.origin)
	skel.force_update_all_bone_transforms()

## the arm_scale that makes MY avatar's palm-to-palm span (arms straight out) equal `palm_span_m` — the T-pose measure
func arm_scale_for(palm_span_m: float) -> float:
	if not ARM_STRETCH: return 1.0                                      # (d7a-body-1115: the stretch is retired)
	if not _shoulder_local.has("L") or not _arm_len.has("L"): return arm_scale
	var shoulders: float = (_shoulder_local["L"] as Vector3).distance_to(_shoulder_local["R"])
	var palm_off: float = 0.07 * eye_height() / (1.74 * EYE_OF_HEIGHT)    # wrist → palm centre (this body's size)
	var arm_now: float = (float(_arm_len["L"]) + float(_arm_len["R"])) * 0.5
	var want: float = (palm_span_m - shoulders - 2.0 * palm_off) * 0.5
	return clampf(arm_scale * want / maxf(arm_now, 0.1), 0.85, 1.15)

## ---------- TRACKING SCALE (avatarscale-1105, docket A7 — Zeke 11-05: "research how it's done for huge and tall avatars") ----------
## Until now every avatar was RESIZED to the player (eyes at height × 0.935): a 2.4 m giant came out 1.74 m. The industry
## method (VRChat "Adjusting your avatar's height" / Avatar Scaling; Prismic247/ScaledColliderSystem for the collider) keeps
## the AVATAR at its own size and scales the PLAYER instead: tracking × (avatar eye height ÷ the player's real eye height), so
## every real motion — head, hands, crouch, reach — is multiplied by that ratio, the eyes' IPD with it (a giant sees the world
## smaller), and the avatar keeps its own proportions. The rigs do the scaling (rig_xr.gd: XROrigin3D.world_scale; the
## desktop camera: eye_height()); here only the size: real_size = the avatar's own eye height, clamped to EYE_MIN..EYE_MAX
## (1.5–5 m tall — VRChat's default world range is 0.2–5 m eye height; below 1.5 m the world gets huge + the floor close,
## past 5 m the IPD scale makes everything a toy model). size_note says when the clamp changed it. real_size = false ⇒
## Settings "Match my height": the old resize. true_eye > 0 = a REMOTE body: the eye height its owner's own game chose (net
## look[4]) — everyone sees the same size the wearer sees in the mirror.
const EYE_OF_HEIGHT := 0.935            ## eyes ≈ 93.5 % of standing height (Drillis & Contini)
const EYE_MIN := 1.5 * EYE_OF_HEIGHT
const EYE_MAX := 5.0 * EYE_OF_HEIGHT
var real_size := false                  ## set before setup(): the avatar's own height (true) or resized to the player (false)
var true_eye := 0.0                     ## set before setup(): > 0 ⇒ this exact standing eye height (a remote: what its owner uses)
var size_note := ""                     ## set by setup(): why the shown size differs from the avatar's own ("" = it doesn't)
## TESTS ONLY: pretend avatar `id` was AUTHORED ×mult (every bundled avatar is 1.0–2.0 m; the giant cases need a tall one).
## Env IRIS_AVATAR_SIZE_TEST="kyle:1.5,anna:2" (the mp/xr harness) or the probe's {"cmd":"avatar_size"}. Real players: empty.
static var size_test := {}
static var _size_env_read := false
static func _size_test() -> Dictionary:
	if not _size_env_read:
		_size_env_read = true
		for kv in OS.get_environment("IRIS_AVATAR_SIZE_TEST").split(",", false):
			var p := kv.split(":")
			if p.size() == 2 and p[1].is_valid_float(): size_test[p[0]] = clampf(float(p[1]), 0.1, 10.0)
	return size_test
## this body's standing eye height above its floor in the world (m) — the camera height the player's rig must reach
func eye_height() -> float: return _rest_eye * _scale
## (stride-1105) this body's leg length in the world (m): the standing hip-joint height — what Gait's walk/sprint speeds scale by
func leg_length() -> float: return _rest_leg * _scale
## the avatar's own standing eye height (m) at its authored size — before any clamp or resize
func native_eye() -> float: return _rest_eye * float(_size_test().get(avatar_id, 1.0))
## the tracking scale a player of real height `height_m` needs to see out of THIS body's eyes (1 = no scaling)
func tracking_scale(height_m: float) -> float:
	return eye_height() / maxf(clampf(height_m, 1.0, 2.3) * EYE_OF_HEIGHT, 0.5)

func setup(id: String, height_m: float) -> bool:
	if model: model.queue_free(); model = null; ready_ok = false
	_palm_pts = {}; _fing_src = {}; finger_rel = [null, null]; finger_is_index = [null, null]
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
	_rest_ankle = _rest_global(_bone["LeftFoot"]).origin.y if _bone.get("LeftFoot", -1) >= 0 else 0.08
	_hips_rest = skel.get_bone_rest(_bone["Hips"]).origin
	_fit_feet()                                    # (avatarfix-1104) THIS avatar's own feet + its straight-legged standing height
	_rest_eye += _stand_lift; _rest_hips += _stand_lift
	_scale = (user_height * 0.935) / max(_rest_eye, 0.3)
	size_note = ""
	if true_eye > 0.0:                             # (avatarscale-1105) the avatar's OWN size — see TRACKING SCALE below
		_scale = clampf(true_eye, EYE_MIN, EYE_MAX) / max(_rest_eye, 0.3)
	elif real_size:
		var native: float = _rest_eye * float(_size_test().get(id, 1.0))
		_scale = clampf(native, EYE_MIN, EYE_MAX) / max(_rest_eye, 0.3)
		if absf(clampf(native, EYE_MIN, EYE_MAX) - native) > 0.001:
			size_note = "This avatar is %.2f m tall — shown at %.2f m (the comfortable range is %.1f–%.0f m)" % [
				native / EYE_OF_HEIGHT, eye_height() / EYE_OF_HEIGHT, EYE_MIN / EYE_OF_HEIGHT, EYE_MAX / EYE_OF_HEIGHT]
	model.scale = Vector3.ONE * _scale
	_centre_hips()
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
const SHIN_MAX := 40.0                  ## degrees: shin tilt (ankle dorsiflexion) the feet-back search may use — ~40° is a
                                        ## heels-down squat's limit (avatarfix-1104: was 45; past 40 FootFlat lifts the heel)
const SHIN_UNDER := 42.0                ## (toeout-1113) degrees: the sagittal shin tilt the feet-under-the-hips step may use
const SHIN_HEEL := 50.0                 ## degrees: …and the most the knee search tilts it to keep the knees in, heel coming up
## (kylecrouch-1103) PROPORTIONS: LEAN_MAX was tuned on anna. kyle — every new friend's DEFAULT — has long legs on a short
## trunk (hips at 72% of eye height, anna 65%; thigh+shin 1.00 m vs 0.89 m at 1.74 m), so at the same eye height his hips
## stay ~10 cm higher, the folded thigh points out front, and with the shin already at SHIN_MAX his knees were 15–17 cm
## ahead of the eyes (bruno, thigh 0.52 / shin 0.36: 18–19 cm). The feet can't fix it — at depth moving them back barely moves
## the knee (scratch sim). What a long-femured squatter really does: lean the trunk further, and open the knees out
## over the toes (the bend leaves the sagittal plane, so the knee sticks out less). Both are now in the model: the knees
## open up to KNEE_OUT with depth on every avatar, and the lean goes past LEAN_MAX — toward LEAN_LIMIT, only as far as
## THIS body needs to bring its knees to KNEE_AHEAD (anna & co. never need it and keep the 45° squat).
const LEAN_LIMIT := 65.0                ## degrees: the most a long-legged body leans at a full crouch to keep its knees in
const KNEE_OUT := 12.5                  ## degrees: knees open outward (out of the sagittal plane) at a full crouch
## (toeout-1113, DK-87) was 30°, and the feet followed the knees out 25–40°. Zeke 11-13: "let's have the outward angle go at
## like a smooth 10 to 15" ⇒ the knees open 12.5° — the toes follow them (knee over the 2nd toe, so the ankle doesn't roll) —
## and only a body that still has its knees > KNEE_AHEAD out front at its full lean (bruno's long thighs) opens them further,
## up to KNEE_OUT_LONG; its toes stay capped at TOE_OUT_MAX (avatar_legs L4 allows the knee 10° off the toes).
const KNEE_OUT_LONG := 20.0             ## degrees: the most a long-thighed body's knees open at a full crouch — ≤ TOE_OUT_MAX + 5°, so
                                        ## the knee stays over the toes (30° = the old KNEE_OUT put bruno's knee 14° off his capped toes)
const HIPS_BEHIND := 0.04              ## m: the hips sit at most this far behind the ankles (xr/body C3 allows 5 cm)
var _splay := 0.0                       ## this frame's knee opening (rad)
var _pole_splay := [0.0, 0.0]           ## (toeout-1113) per leg: the knee POLE's opening — _splay, or less where the 3D leg would
                                        ## put that knee more than TOE_OUT_MAX out of its rest toes (_knee_out)
var _toe_out_rest := [0.0, 0.0]         ## (toeout-1113) each foot's rest toe-out vs body forward (rad, + = outward, unclamped)
var _crouch_key := -1.0                 ## the eye height (mm) the cached crouch solve below was made for
var _crouch_sol := Vector4.ZERO          ## cached (lean, hips_back, hips_h, feet_back)
var _eye_fwd := 0.0                     ## rest: eyes ahead of the hips (model units)
var _hip_drop := 0.08                   ## rest: hip joint (UpperLeg) below the Hips bone (model units)
var _thigh := 0.42
var _shin := 0.42
var _lean_len := 0.4                    ## rest: Spine bone → Head bone height — the part that leans (the head stays level)
var _lean := 0.0                        ## this frame's trunk lean (rad)
## (armik2-1106) SPINE FIRST: a real body takes a small head drop in the NECK and the SPINE (flexion), the knees only for a real
## crouch. Looking down, the drop the neck's own pitch doesn't produce goes into a trunk flexion (pivot = the Spine bone, as
## the crouch's lean) up to SPINE_FLEX_MAX, reached once the head pitches NECK_FLEX_FULL down — only then the knees.
## ROM: AAOS thoracolumbar flexion 80°, cervical flexion 45° (AAOS 1965 "Joint Motion"; Youdas et al. 1992, Phys Ther 72:770,
## active cervical flexion 50–60° in 20–40-year-olds): the posture lean uses under half the trunk's range.
const SPINE_FLEX_MAX := 35.0
const NECK_FLEX_FULL := 45.0
static var SPINE_FIRST := OS.get_environment("IRIS_SPINE_FIRST") != "0"   ## A/B: =0 ⇒ the head drop goes to the knees (armik-1105)
static var POLE_FROM_WRIST := OS.get_environment("IRIS_POLE_FROM_WRIST") != "0"   ## (headsetfix1-1106) A/B: =0 ⇒ elbow pole from the palm pose
static var THUMBS_UP := OS.get_environment("IRIS_THUMBS_UP") != "0"   ## (headsetfix1-1106) A/B: =0 ⇒ ThumbsUp = rest thumb
static var POINT_UNTILT := OS.get_environment("IRIS_POINT_UNTILT") != "0"   ## (headsetfix1-1106) A/B: =0 ⇒ PALM_TILT on a pointing hand too
var _point_w := [0.0, 0.0]               ## (headsetfix1-1106) per hand: 1 = pointing (the index aims down the controller −Z)
static var POINT_HAND := OS.get_environment("IRIS_POINT_HAND") == "1"   ## (grabfix-1108) A/B: =1 ⇒ the old whole-hand untilt
var _web_xf: Array = [null, null]        ## (grabfix-1108) per hand: the visible hand's web frame at the WRIST (see web_muzzle)
var _index_prox := [-2, -2]              ## (grabfix-1108) per hand: the IndexProximal bone (-2 = not looked up yet, -1 = none)
static var TOE_DIR_FIX := OS.get_environment("IRIS_TOE_DIR_FIX") != "0"   ## (pigeontoe-1113) A/B: =0 ⇒ the old toe direction (toe-less rigs pigeon-toe)
static var KNEE_OVER_TOES := OS.get_environment("IRIS_KNEE_OVER_TOES") != "0"   ## (headsetfix1-1106) A/B: =0 ⇒ knee poles dead ahead, feet may yaw in
var _posture := 0.0                     ## this frame's spine-first trunk flexion (rad)
var _sag := []                          ## rest (forward, up) Spine→Neck, Neck→Head, Head→eyes (skeleton units)
var _lock_used := 0.0                   ## this frame's knee lock (m the avatar's eyes already sit above the headset)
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

## ---------- FEET FROM THIS AVATAR'S OWN REST (avatarfix-1104, research/vr_avatar_ik_2026-11-04.md Issue 1) ----------
## The foot targets were constants — ±0.11·scale wide, the ankle 0.08·scale up — whatever the avatar: where the rest ankle
## is higher (anna 13.5 cm, the Bee 20 cm, base_male, shino, bruno) a crouch pulled it down and the flat foot's toes sank
## 4–11 cm into the floor; where it's lower (kyle 6.6 cm) the knees stayed bent standing (23°); jennifer (a child's
## proportions ×1.7) stood at twice her hip width. Now each foot goes to ITS rest ankle: the rest width, the rest height,
## under its own hip joint. And standing = STRAIGHT rest legs: several rigs' rest knees are bent 15–25° (jimmy, kate,
## oldmoustache, olivia, jennifer — the 100Avatars T-pose), so the standing hips sit _stand_lift above the rest hips —
## the height a straight leg puts them at over the rest ankle — and the eye height (hence the scale) includes it.
var _foot_x := [-0.11, 0.11]            ## rest ankle, sideways from the Hips bone (model units; [left, right], + = right)
var _hip_x := [-0.09, 0.09]             ## rest hip joints, sideways from the Hips bone (model units)
var _foot_y := [0.08, 0.08]             ## rest ankle height (model units)
var _hip_dz := 0.0                      ## hip joints ahead of the Hips bone (model units, body forward)
var _rest_leg := 0.85                   ## (stride-1105) standing hip-JOINT height above the floor (model units) — Gait's leg length
var _stand_lift := 0.0                  ## straight legs: the Hips this much above their rest height (model units)
var _toe_v := [Vector2(0.15, -0.08), Vector2(0.15, -0.08)]   ## ankle → toes at rest (forward, up; model units)
var _heel := [0.0, 0.0]                 ## this frame's heel lift (rad, from FootFlat) — the ankle target rises by it
var _toe_yaw := [0.0, 0.0]              ## (headsetfix1-1106) rest toe direction vs body forward (rad, + = toward body RIGHT)
## (pigeontoe-1113, DK-87) each foot's REST TOE DIRECTION, level (skeleton space) — FootFlat's "straight ahead" for that foot.
## FootFlat used to take it from the Toes bone, or, with none, the foot bone's own +Z axis. A bought VRChat rig's leg ends at
## the ankle (Zeke's own avatar: no toe bones, a leaf foot whose +Z points 48° off, down and BACK): every knee bend then
## yawed both feet ~37° IN with the heels swung OUT — the pigeon-toe he sees "every time I bend down"; the bundled avatars
## all have toe bones, so every test was green. Now: the Toes bone, else the foot's child bone, else the bone's own axis
## toward its tail (+Y), and anything more than 45° off body forward (or vertical) counts as straight ahead.
var _toe_dir := [Vector3.ZERO, Vector3.ZERO]
func _rest_toe_dir(ft: int, to: int, A: Vector3, f: Vector3, u: Vector3) -> Vector3:
	var tv := Vector3.ZERO
	if to >= 0: tv = _rest_global(to).origin - A
	else:
		for c in skel.get_bone_children(ft):
			var cv := _rest_global(c).origin - A
			if cv.length() > tv.length(): tv = cv
		if tv.length() < 1e-4: tv = _rest_global(ft).basis.y
	tv -= u * tv.dot(u)
	if tv.length() < 1e-4 or tv.normalized().dot(f) < cos(deg_to_rad(45.0)): return f
	return tv.normalized()
func _fit_feet() -> void:
	var sb := skel.global_transform.basis.orthonormalized().inverse()
	var f: Vector3 = (sb * (global_transform.basis * Vector3.FORWARD)).normalized()
	var r: Vector3 = (sb * (global_transform.basis * Vector3.RIGHT)).normalized()
	var u: Vector3 = (sb * Vector3.UP).normalized()
	var hips: Vector3 = _rest_global(_bone["Hips"]).origin
	var lift := -INF; var dz := 0.0; var n := 0; var hip_y := 0.0
	for i in 2:
		var pre: String = ["Left", "Right"][i]
		var ul := skel.find_bone(pre + "UpperLeg"); var ll: int = _bone.get(pre + "LowerLeg", -1); var ft: int = _bone.get(pre + "Foot", -1)
		if ul < 0 or ll < 0 or ft < 0: continue
		var H := _rest_global(ul).origin; var K := _rest_global(ll).origin; var A := _rest_global(ft).origin
		_foot_x[i] = (A - hips).dot(r); _foot_y[i] = A.dot(u); _hip_x[i] = (H - hips).dot(r)
		hip_y = maxf(hip_y, H.dot(u))
		var to := skel.find_bone(pre + "Toes")
		if to >= 0:
			var tv := _rest_global(to).origin - A
			_toe_v[i] = Vector2(maxf(tv.dot(f), 0.02), tv.dot(u))
			_toe_yaw[i] = clampf(atan2(tv.dot(r), maxf(tv.dot(f), 1e-3)), -deg_to_rad(10.0), deg_to_rad(10.0))   # (≤ 10°: jennifer's 17° put her deep-crouch ankle at 44° dorsiflexion — legs L3)
		_toe_dir[i] = _rest_toe_dir(ft, to, A, f, u)
		if to < 0: _toe_yaw[i] = clampf(atan2(_toe_dir[i].dot(r), maxf(_toe_dir[i].dot(f), 1e-3)), -deg_to_rad(10.0), deg_to_rad(10.0))
		_toe_out_rest[i] = atan2(_toe_dir[i].dot(r), maxf(_toe_dir[i].dot(f), 1e-3)) * (-1.0 if i == 0 else 1.0)
		var L := H.distance_to(K) + K.distance_to(A)
		var dx := (H - A).dot(r)
		_shin_tilt0[i] = atan2((K - A).dot(f), (K - A).dot(u))
		lift = maxf(lift, (A.dot(u) + sqrt(maxf(L * L - dx * dx, 0.0))) - H.dot(u))   # (the LONGER leg: olivia's are 5 mm apart —
		                                                                                # the shorter one hangs straight, its foot ≤ 5 mm up)
		dz += (H - hips).dot(f); n += 1
	_hip_dz = dz / maxf(n, 1)
	_stand_lift = clampf(lift, 0.0, 0.1) if lift > -INF else 0.0
	_rest_leg = (hip_y + _stand_lift) if hip_y > 0.0 else _rest_hips * 0.95 + _stand_lift

## (avatarfix-1104, Issue 4 — "the Bee: looking down I see the inside of its chest") every avatar's Hips rest over its own
## body origin. The Bee (a Meshy GLB) has its Hips 30 cm ahead of the model origin; drive() put the hips there and
## _eyes_on_headset may slide them only 20 cm (a sanity cap on MOTION), so its eyes stayed 11.5 cm ahead of the headset —
## the camera inside its thorax — and its legs raked back. The rig offset is taken out here, once, so the cap only ever
## sees motion.
func _centre_hips() -> void:
	var rel: Transform3D = global_transform.affine_inverse() * skel.global_transform
	var h: Vector3 = rel * _rest_global(_bone["Hips"]).origin
	model.position -= Vector3(h.x, 0.0, h.z)

func _ankle_h(i: int) -> float: return _foot_y[i] * _scale
func _ankle_avg() -> float: return (_foot_y[0] + _foot_y[1]) * 0.5 * _scale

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
	# (avatarfix-1104) ON THE MIDLINE: anna's measured eye point sat 4.6 cm to one side of her head bone (her blink shape
	# moves one side's lids more), so _eyes_on_headset slid her hips 5 cm sideways and her crouch came out lopsided (one
	# ankle 9° more bent). Eyes are symmetric about the head: the sideways part goes.
	var rt: Vector3 = f.cross(u).normalized()
	ev -= rt * ev.dot(rt)
	_eye_vec = ev - f * ev.dot(f) + f * fw                     # (only the forward part changes: the height sets the scale)
	_eye_fwd = (_rest_global(_bone["Head"]).origin + (_eye_vec as Vector3) - _rest_global(_bone["Hips"]).origin).dot(f)
	var spn := skel.find_bone("Spine")
	_lean_len = (_rest_global(_bone["Head"]).origin.y - _rest_global(spn).origin.y) if spn >= 0 else 0.75 * (_rest_eye - _rest_hips)
	_crouch_key = -1.0                                   # (a new model or height: the cached crouch is stale)
	_sag = []
	var nk: int = _bone.get("Neck", -1)
	if spn >= 0:
		var Sp := _rest_global(spn).origin; var Hd := _rest_global(_bone["Head"]).origin
		var Nk := _rest_global(nk).origin if nk >= 0 else Hd
		var v2 := func(v: Vector3) -> Vector2: return Vector2(v.dot(f), v.dot(u))
		_sag = [v2.call(Nk - Sp), v2.call(Hd - Nk), v2.call(_eye_vec as Vector3)]
	var ul := skel.find_bone("LeftUpperLeg")
	if ul >= 0 and _bone["LeftLowerLeg"] >= 0 and _bone["LeftFoot"] >= 0:
		_hip_drop = _rest_global(_bone["Hips"]).origin.y - _rest_global(ul).origin.y
		_thigh = _rest_global(ul).origin.distance_to(_rest_global(_bone["LeftLowerLeg"]).origin)
		_shin = _rest_global(_bone["LeftLowerLeg"]).origin.distance_to(_rest_global(_bone["LeftFoot"]).origin)

## (armik2-1106) how far the avatar's eyes drop (m, world) for a trunk flexion th and a head pitch pd (rad, + = forward/down)
## — the pose _drive_upper builds: the trunk pivots at the Spine bone, the neck turns th + NECK_SHARE·pd, the head pd
func _eye_drop(th: float, pd: float) -> float:
	if _sag.is_empty(): return _lean_len * _scale * (1.0 - cos(th))
	var rot := func(v: Vector2, a: float) -> float: return v.y * cos(a) - v.x * sin(a)     # (the up part after pitching by a)
	var y0: float = (_sag[0] as Vector2).y + (_sag[1] as Vector2).y + (_sag[2] as Vector2).y
	var y: float = rot.call(_sag[0], th) + rot.call(_sag[1], th + NECK_SHARE * pd) + rot.call(_sag[2], pd)
	return (y0 - y) * _scale

## (armik2-1106) the spine-first trunk flexion for a head drop r (m below standing) at a head pitch pd: none while the neck's
## pitch alone drops the eyes that far, else the least flexion that does (bisection), ≤ SPINE_FLEX_MAX × pd / NECK_FLEX_FULL
func _posture_for(r: float, pd: float) -> float:
	if not SPINE_FIRST or r <= 0.0 or pd <= 0.0: return 0.0
	var cap := deg_to_rad(SPINE_FLEX_MAX) * clampf(pd / deg_to_rad(NECK_FLEX_FULL), 0.0, 1.0)
	if _eye_drop(0.0, pd) >= r: return 0.0
	if _eye_drop(cap, pd) <= r: return cap
	var lo := 0.0; var hi := cap
	for i in 12:
		var m := (lo + hi) * 0.5
		if _eye_drop(m, pd) < r: lo = m
		else: hi = m
	return hi

## crouch depth for an eye height: 0 standing (or bobbing a little) … 1 at a full crouch — the lean is LEAN_MAX × this
func _crouch_depth(eye_h: float) -> float:
	var E := _rest_eye * _scale
	var u: float = clamp((E - eye_h) / (_crouch_full() * E), 0.0, 1.0)
	return smoothstep(0.08, 1.0, u)

## hips (back, height) for a trunk lean at an eye height — the lean pivots at the Spine bone, the head stays level
func _hips_for(eye_h: float, lean: float) -> Vector2:
	var Lt := (_rest_eye - _rest_hips) * _scale; var Ll := _lean_len * _scale
	var hh: float = max(min(_rest_hips * _scale, eye_h - (Lt - Ll * (1.0 - cos(lean)))), _hips_floor())
	return Vector2(_eye_fwd * _scale + Ll * sin(lean), hh)

## (avatarfix-1104) the lowest the hips go: the hip joints HIP_FOLD_MIN of a leg above the ankles — a full squat's fold. It was a
## flat 0.25 m: jennifer (a child's legs, 0.50 m, under an adult eye height) put her hip joints at her ankles at 0.68 m down
## and the leg IK folded through itself (knee 180° off the toes). Below it the trunk leans further (to LEAN_DEEP) instead.
const HIP_FOLD_MIN := 0.35
const LEAN_DEEP := 80.0                 ## degrees: the most the trunk folds forward when the hips can't go lower
var _floor_extra := 0.0                 ## the heel lift's ankle rise, while the crouch solve accounts for it
var _folded := false                    ## this crouch's hips are at the fold: the trunk leans past LEAN_LIMIT (≤ LEAN_DEEP)
func _hips_floor() -> float:
	return maxf(_ankle_avg() + _floor_extra + (_hip_drop + HIP_FOLD_MIN * (_thigh + _shin)) * _scale, 0.25)

## (kylecrouch-1103) the whole crouch for an eye height: knees open with depth; lean = LEAN_MAX's squat unless THIS body's
## knees are still > KNEE_AHEAD out front, then the least extra lean (≤ LEAN_LIMIT) that brings them in. Continuous in
## eye_h (bisections, no candidate jumps); cached per mm of eye height (standing costs one knee evaluation).
func _crouch_solve(eye_h: float) -> Vector4:
	var key := roundf(eye_h * 1000.0) + 1e6 * roundf(rad_to_deg(_posture) * 4.0)   # (+ the posture, in ¼°)
	if key == _crouch_key: return _crouch_sol
	var d := _crouch_depth(eye_h)
	_floor_extra = 0.0; _folded = false
	var sol := _crouch_pass(eye_h, d)
	_crouch_key = key; _crouch_sol = Vector4(sol.x, sol.y, sol.z, _feet_back(sol.y, sol.z))
	_heel_plan = _plan_heel(sol.y, sol.z, _crouch_sol.w)
	# a heel lift raises the ankles: if that leaves the hips below the squat's fold, solve again with the floor raised by it
	# (jennifer: a child's 0.5 m legs + 22 cm feet under an adult eye height folded to 155° at 0.25 m down)
	var rise := _heel_rise_at(_heel_plan)
	if rise > 0.002 and sol.z < _hips_floor() + rise - 1e-4:
		_floor_extra = rise
		sol = _crouch_pass(eye_h, d)
		_crouch_sol = Vector4(sol.x, sol.y, sol.z, _feet_back(sol.y, sol.z))
		_heel_plan = _plan_heel(sol.y, sol.z, _crouch_sol.w)
	_floor_extra = 0.0
	# (batch3body-1107) NO TIPTOE WHILE STANDING: a head dip / look-down (crouch depth < HEEL_D1) never lifts the heels — on a
	# child-legged rig under an adult eye height (jennifer) a 70° look down planned a 41° heel lift (up on her toes, toes
	# drawn in to 0.21 m: lookdown D2) and Zeke stands, and squats, with his weight back on his heels (deploy 1 21:50:59)
	if HEEL_STAND_GATE and _heel_plan > 0.0: _heel_plan *= smoothstep(HEEL_D0, HEEL_D1, d)
	_lean = sol.x
	# (toeout-1113) KNEE OVER THE CAPPED TOES: the feet turn out with the knees only up to TOE_OUT_MAX, so a knee the leg's 3D
	# geometry carries further out (jennifer: a child's legs folded under an adult eye height — the thighs fan out past the
	# pole, knee 20° off her rest toes) left the ankle rolling 12.4° (avatar_legs L3 ±12°). Pull that leg's pole in until its
	# knee sits over where the toes can go (bisected on the same two-bone model _dorsi_leg uses).
	var ah := _ankle_avg() + _heel_rise_at(_heel_plan)
	for i in 2:
		_pole_splay[i] = _splay
		var lim: float = _toe_out_rest[i] + deg_to_rad(TOE_OUT_MAX - 1.0)
		if _knee_out(i, _crouch_sol.y, _crouch_sol.z, _crouch_sol.w, ah, _splay) > lim:
			var a0 := 0.0; var a1 := _splay
			for k in 10:
				var m := (a0 + a1) * 0.5
				if _knee_out(i, _crouch_sol.y, _crouch_sol.z, _crouch_sol.w, ah, m) > lim: a1 = m
				else: a0 = m
			_pole_splay[i] = a0
	return _crouch_sol
## (toeout-1113) the knee's horizontal direction off the hip–ankle line, outward from body forward (rad), for leg i with
## the knee pole drive() sets opened by sp — the two-bone model of _dorsi_leg
func _knee_out(i: int, hb: float, hh: float, fb: float, ah: float, sp: float) -> float:
	var s := _scale; var side := -1.0 if i == 0 else 1.0
	var H := Vector3(_hip_x[i] * s, hh - _hip_drop * s, hb - fb - _hip_dz * s)
	var A := Vector3(_foot_x[i] * s, ah, -_hip_dz * s)
	var ko := maxf(absf(_foot_x[1] - _foot_x[0]) * 0.5 * s, 0.04) + 0.6 * tan(sp)
	var P := Vector3(side * ko + 0.6 * tan(_toe_yaw[i] if KNEE_OVER_TOES else 0.0), hh * 0.5, -0.6)
	var T := _thigh * s; var S := _shin * s
	var d: float = clampf(H.distance_to(A), 1e-4, T + S - 1e-4)
	var u := (A - H).normalized()
	var a := (T * T - S * S + d * d) / (2.0 * d)
	var perp := (P - H) - u * (P - H).dot(u)
	if perp.length() < 1e-5: return 0.0
	var K := H + u * a + perp.normalized() * sqrt(maxf(T * T - a * a, 0.0))
	var off := (K - H) - u * (K - H).dot(u); off.y = 0.0
	if off.length() < 1e-5: return 0.0
	return atan2(off.x * side, -off.z)

func _crouch_pass(eye_h: float, d: float) -> Vector4:
	_splay = deg_to_rad(KNEE_OUT) * d
	var lo := maxf(deg_to_rad(LEAN_MAX) * d, _posture)         # (armik2-1106: the spine-first flexion is the least lean)
	var sol := _crouch_at(eye_h, lo)
	if sol.w > KNEE_AHEAD and LEAN_LIMIT > LEAN_MAX:
		# (toeout-1113) the extra lean reaches LEAN_LIMIT by 60 % depth (was ∝ depth: bruno, with his knees no longer opened
		# 30°, sat 9.5 cm ahead at 1.15 m on a 49° lean his body would have taken). Bisected: only as much as this body needs.
		var hi := maxf(deg_to_rad(LEAN_LIMIT) * minf(d / 0.6, 1.0), lo)
		var top := _crouch_at(eye_h, hi)
		if top.w > KNEE_AHEAD:
			sol = top
			# (toeout-1113) still out front at the full lean: open THIS body's knees further (≤ KNEE_OUT_LONG), the least that
			# brings them to KNEE_AHEAD — the same rule as the lean, so short-thighed bodies keep the 12.5° knees
			var s0 := _splay; var s1 := maxf(deg_to_rad(KNEE_OUT_LONG) * d, s0)
			if s1 > s0 + 1e-4:
				_splay = s1
				var wide := _crouch_at(eye_h, hi)
				if wide.w > KNEE_AHEAD: sol = wide
				else:
					for i in 10:
						_splay = (s0 + s1) * 0.5
						if _crouch_at(eye_h, hi).w > KNEE_AHEAD: s0 = _splay
						else: s1 = _splay
					_splay = s1
					sol = _crouch_at(eye_h, hi)
		else:
			for i in 10:
				var mid := (lo + hi) * 0.5
				if _crouch_at(eye_h, mid).w > KNEE_AHEAD: lo = mid
				else: hi = mid
			sol = _crouch_at(eye_h, hi)
	if sol.z <= _hips_floor() + 1e-4:                    # (avatarfix-1104) the hips are as low as they go: fold the trunk
		var Lt := (_rest_eye - _rest_hips) * _scale; var Ll := _lean_len * _scale
		var need := acos(clampf(1.0 - (Lt - eye_h + _hips_floor()) / maxf(Ll, 0.05), -1.0, 1.0))
		if need > sol.x: sol = _crouch_at(eye_h, minf(need, deg_to_rad(LEAN_DEEP))); _folded = true
	_lean = sol.x
	return sol

## (avatarfix-1104) the heel lift this crouch needs: the shin's tilt IN THE LEG'S OWN PLANE (the foot turns with the knee, so
## that is the ankle's dorsiflexion) over its rest tilt, past DORSI_MAX — solved with the ankle raised by the lift itself
## (the leg folds a little more as the ankle comes up). Planned here, not measured after the IK: feeding the measured
## angle back made jennifer's short legs run away (raise → more fold → more raise).
var _heel_plan := 0.0
var _shin_tilt0 := [0.0, 0.0]           ## each rest shin's tilt forward of vertical (rad) — dorsiflexion is measured from it
func _plan_heel(hb: float, hh: float, fb: float) -> float:
	var ah := _ankle_avg()
	var lim := deg_to_rad(DORSI_MAX - 2.0)              # (2° of margin: the IK's knee lands a little off this model)
	var g := func(th: float) -> float: return _dorsi_3d(hb, hh, fb, ah + _heel_rise_at(th)) - th - lim
	var out := 0.0
	if g.call(0.0) > 0.0:
		var lo := 0.0; var hi := deg_to_rad(HEEL_MAX)
		if g.call(hi) > 0.0: out = hi
		else:
			for i in 12:
				var m := (lo + hi) * 0.5
				if g.call(m) > 0.0: lo = m
				else: hi = m
			out = hi
	return out
## the left leg as the IK will solve it (body frame, x right / y up / z back): hip joint, ankle target, and the knee in the
## plane through the knee POLE drive() sets — then the shin's forward tilt over a foot turned with the knee (rad)
func _dorsi_3d(hb: float, hh: float, fb: float, ah: float) -> float:
	return maxf(_dorsi_leg(0, hb, hh, fb, ah) - _shin_tilt0[0], _dorsi_leg(1, hb, hh, fb, ah) - _shin_tilt0[1])
func _dorsi_leg(i: int, hb: float, hh: float, fb: float, ah: float) -> float:
	var s := _scale
	var H := Vector3(_hip_x[i] * s, hh - _hip_drop * s, hb - fb - _hip_dz * s)
	var A := Vector3(_foot_x[i] * s, ah, -_hip_dz * s)
	var ko := maxf(absf(_foot_x[1] - _foot_x[0]) * 0.5 * s, 0.04) + 0.6 * tan(_splay)
	var P := Vector3(ko * (1.0 if i == 1 else -1.0), hh * 0.5, -0.6)
	var T := _thigh * s; var S := _shin * s
	var d: float = clampf(H.distance_to(A), 1e-4, T + S - 1e-4)
	var u := (A - H).normalized()
	var a := (T * T - S * S + d * d) / (2.0 * d)
	var perp := (P - H) - u * (P - H).dot(u)
	if perp.length() < 1e-5: return 0.0
	var K := H + u * a + perp.normalized() * sqrt(maxf(T * T - a * a, 0.0))
	var t1 := perp; t1.y = 0.0
	var sv := (K - A).normalized()
	return atan2(sv.dot(t1.normalized()), sv.y) if t1.length() > 1e-5 else atan2(-sv.z, sv.y)
func _heel_rise_at(th: float) -> float:
	var v: Vector2 = (_toe_v[0] + _toe_v[1]) * 0.5 * _scale
	return v.x * sin(th) + v.y * (1.0 - cos(th))
## (lean, hips_back, hips_h, knee ahead of the eyes) for one lean — _feet_back reads _lean
func _crouch_at(eye_h: float, lean: float) -> Vector4:
	_lean = lean
	var hp := _hips_for(eye_h, lean)
	var fb := _feet_back(hp.x, hp.y)
	return Vector4(lean, hp.x, hp.y, _knee_x(hp.x, hp.y, fb, _ankle_avg()))

## the knee's forward position (m ahead of the eyes) for hips at (−hb, hh) and the ankle at (−fb, ah): two-bone geometry,
## bending forward (the knee pole is in front) and opened out by _splay (the bend's forward part shrinks by cos)
func _knee(hb: float, hh: float, fb: float, ah: float) -> Vector2:
	var T := _thigh * _scale; var S := _shin * _scale
	var dz := _hip_dz * _scale                        # (the ankle stands under the hip JOINT, which may sit off the Hips bone)
	var H := Vector2(-hb + dz, hh - _hip_drop * _scale); var A := Vector2(-fb + dz, ah)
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
	return rad_to_deg(atan2(absf(k.x + fb - _hip_dz * _scale), maxf(k.y - ah, 1e-4)))

## feet: under the trunk's centre of mass (standing: under the hips), then back until the knees are ≤ KNEE_AHEAD ahead of
## the eyes — at most 10 cm behind the hips (further would be a kneel, not a crouch)
func _feet_back(hb: float, hh: float) -> float:
	var ah := _ankle_avg()
	var fb: float = hb - 0.5 * _lean_len * _scale * sin(_lean)
	# (kylecrouch-1103) …and back under the hips (≤ HIPS_BEHIND behind them) as far as a heels-down shin (SHIN_MAX) allows.
	# This used to come free with the knee search below; with the knees opening out it stops early, and anna's hips sat
	# 11 cm behind her ankles (base_male's 14 cm already, on main). Short legs at depth (jennifer, kate) can't: their deep
	# squat sits behind the heels, as a real one does
	var want := hb - HIPS_BEHIND
	# (toeout-1113) …to SHIN_UNDER, not SHIN_MAX: _shin_deg is the SAGITTAL tilt, and with the knees open 30° that read ~4° under
	# the shin's tilt in its own leg plane (40 ⇔ 44°), so this step really allowed ~44°. With the knees at 12.5° the same 40
	# left kyle's hips 5.8 cm behind his feet at 0.95 m (xr/body C3 ≤ 5). 42 = avatar_legs L3's dorsiflexion limit; the heel
	# lift (DORSI_MAX) still takes anything past 40 in the leg plane
	if fb < want:
		if _shin_deg(hb, hh, want, ah) <= SHIN_UNDER: fb = want
		elif _shin_deg(hb, hh, fb, ah) < SHIN_UNDER:
			var a0 := fb; var a1 := want
			for i in 12:
				var m := (a0 + a1) * 0.5
				if _shin_deg(hb, hh, m, ah) <= SHIN_UNDER: a0 = m
				else: a1 = m
			fb = a0
		else:
			# (toeout-1113) the shin is already past SHIN_MAX with the feet under the centre of mass (jennifer folded at 0.40–
			# 0.45 m down: 46° / 42°, then 40° deeper — her knees FLEXED LESS as she went lower, avatar_legs L5, once her knees
			# stopped opening 30°): the feet come forward (≤ 10 cm) to the heels-down shin — only for a body whose hips ALREADY
			# sit > HIPS_BEHIND behind its heels (a short-legged deep squat); the rest keep xr/body C3 (kyle: 5.8 cm without this)
			var a0 := fb - 0.10; var a1 := fb
			if hb - fb > HIPS_BEHIND and _shin_deg(hb, hh, a0, ah) <= SHIN_MAX:
				for i in 12:
					var m := (a0 + a1) * 0.5
					if _shin_deg(hb, hh, m, ah) <= SHIN_MAX: a0 = m
					else: a1 = m
				fb = a0
	if _knee_x(hb, hh, fb, ah) <= KNEE_AHEAD: return fb
	var lo := fb; var hi := hb + 0.10
	for i in 14:                                    # back until the knees are in, or the shin can't tilt further
		var mid := (lo + hi) * 0.5
		if _knee_x(hb, hh, mid, ah) > KNEE_AHEAD and _shin_deg(hb, hh, mid, ah) < SHIN_HEEL: lo = mid
		else: hi = mid
	return lo if _shin_deg(hb, hh, hi, ah) > SHIN_HEEL else hi

## (avatarfix-1104, research Issue 1) the ankle the crouch asks for. FootFlat used to put each foot back at its standing
## orientation — toes straight ahead, sole level — while the knees opened KNEE_OUT outward, so the ankle took the whole
## mismatch: 18–57° of inversion/eversion (a real one allows ~20–30° / 10–15°), knees 23–32° off the toes. A real squatter
## turns the toes out WITH the knees (the knee tracks over the 2nd toe), keeps the sole flat, and past ~40° of ankle
## dorsiflexion (heels-down deep squat 38.5 ± 5.9°: Hemmerich 2006 via Kim 2015) the heels come up.
const TOE_OUT_MAX := 13.0               ## degrees: the most a foot turns out with its knee, past its standing stance. (toeout-1113)
                                        ## was 35 (MY estimate of a wide squat); Zeke 11-13: "a smooth 10 to 15" — 13 leaves the
                                        ## skinned toes ≤ 15 (they read ~1–2° past the bone: kate 16 at a 15 cap)
const DORSI_MAX := 40.0                 ## degrees: ankle dorsiflexion before the heel lifts
static var HEEL_STAND_GATE := OS.get_environment("IRIS_HEEL_STAND_GATE") != "0"   ## (batch3body-1107) A/B: =0 ⇒ old
static var HEEL_D0 := float(OS.get_environment("IRIS_HEEL_D0")) if OS.get_environment("IRIS_HEEL_D0") != "" else 0.08   ## crouch depth: no lift below…
static var HEEL_D1 := float(OS.get_environment("IRIS_HEEL_D1")) if OS.get_environment("IRIS_HEEL_D1") != "" else 0.20   ## …the full planned lift from
const HEEL_MAX := 45.0                  ## degrees: the most a heel comes up (a heels-up deep squat — MY estimate)
const TIBIA_MAX := 25.0                 ## degrees: shin axial rotation a bent knee may take (flexed knees allow ~30–40°)
func _heel_rise(i: int) -> float:       ## the ankle's rise for this foot's heel lift (pivoting on the toes), m
	var th: float = _heel[i]
	if th <= 0.0: return 0.0
	var v: Vector2 = _toe_v[i] * _scale
	return v.x * sin(th) + v.y * (1.0 - cos(th))

class FootFlat extends SkeletonModifier3D:
	var feet := []
	var legs := []                      ## per foot [UpperLeg, LowerLeg, Toes] (−1 = missing)
	var heel := [0.0, 0.0]              ## heel lift this frame (rad), planned by drive() (the ankle target is raised by it)
	var heel_ok := [true, true]         ## false = a tracked foot (fbt): its position is the tracker's, no heel lift
	var hinge := Vector3.RIGHT          ## the knee's rest hinge axis (body right, skeleton space)
	var no_toe_in := true               ## (headsetfix1-1106) a foot never yaws IN past its rest (= KNEE_OVER_TOES)
	var splay := 0.0                    ## (headsetfix1-1106) this frame's planned knee opening (rad): the most a foot turns out
	var toe_dir := []                   ## (pigeontoe-1113) per foot: its rest toe direction, level, skeleton space (_rest_toe_dir)
	var track := [null, null]           ## (d7a-fbt-1115) a TRACKED foot's rotation: Vector3(toe yaw vs the body's facing, pitch + = toes
	                                    ## down, weight 0..1 — fading back to the estimated foot) or null; replaces the knee/heel rules
	var pitch := [0.0, 0.0]             ## (d7a-legs-1115) a floor pose's foot pitch (rad, + = toes down): kneel ≈ 160° (toes back,
	                                    ## sole up), lying on the back ≈ −75° (toes up); 0 = none
	var _m := []                        ## per leg [thigh, shin] rest hinge frame → bone (constant)
	static func _frame(y: Vector3, n: Vector3) -> Basis:
		y = y.normalized(); n = (n - y * n.dot(y)).normalized()
		return Basis(n, y, n.cross(y))
	## PURE-HINGE KNEE (as arm_ik's elbow): TwoBoneIK3D leaves the thigh's + shin's twist at whatever its swing gives, so with
	## the knees opened out and the foot turned with them the ankle skin twisted 20–60° (shin vs foot). Both leg bones get
	## their rest hinge axis put on the leg's bend plane (blended in as the knee bends — a straight leg's plane is undefined).
	func _hinge_leg(sk: Skeleton3D, i: int, lg: Array, H: Vector3, K: Vector3, A: Vector3) -> void:
		if _m.size() <= i: _m.resize(i + 1)
		if _m[i] == null:
			var rH := sk.get_bone_global_rest(lg[0]); var rK := sk.get_bone_global_rest(lg[1]); var rA := sk.get_bone_global_rest(feet[i]).origin
			_m[i] = [_frame(rK.origin - rH.origin, hinge).inverse() * rH.basis.orthonormalized(), _frame(rA - rK.origin, hinge).inverse() * rK.basis.orthonormalized()]
		var n := (K - H).cross(A - K)
		var flex := PI - (H - K).angle_to(A - K)
		var w := smoothstep(deg_to_rad(4.0), deg_to_rad(15.0), flex)
		if w <= 0.0 or n.length() < 1e-8: return
		n = n.normalized()
		if n.dot(hinge) < 0.0: n = -n
		var gt := sk.get_bone_global_pose(lg[0]); var gs := sk.get_bone_global_pose(lg[1])
		var bt: Basis = _frame(K - H, n) * _m[i][0]; var bs: Basis = _frame(A - K, n) * _m[i][1]
		var qt := gt.basis.orthonormalized().get_rotation_quaternion().slerp(bt.get_rotation_quaternion(), w)
		var qs := gs.basis.orthonormalized().get_rotation_quaternion().slerp(bs.get_rotation_quaternion(), w)
		var sc_t := gt.basis.get_scale(); var sc_s := gs.basis.get_scale()
		sk.set_bone_global_pose(lg[0], Transform3D(Basis(qt).scaled_local(sc_t), H))
		sk.set_bone_global_pose(lg[1], Transform3D(Basis(qs).scaled_local(sc_s), K))
	func _process_modification() -> void:
		var sk := get_skeleton()
		if sk == null: return
		for i in feet.size():
			var b: int = feet[i]
			if b < 0: continue
			var rest := sk.get_bone_global_rest(b).basis
			var A := sk.get_bone_global_pose(b).origin
			var lg: Array = legs[i] if i < legs.size() else [-1, -1, -1]
			if lg[0] < 0 or lg[1] < 0:
				sk.set_bone_global_pose(b, Transform3D(rest, A)); continue
			var H := sk.get_bone_global_pose(lg[0]).origin; var K := sk.get_bone_global_pose(lg[1]).origin
			_hinge_leg(sk, i, lg, H, K, A)
			var rA := sk.get_bone_global_rest(b).origin
			var mid := Vector3.ZERO
			for fb in feet: mid += sk.get_bone_global_rest(fb).origin / float(feet.size())
			var t0: Vector3 = toe_dir[i] if i < toe_dir.size() and (toe_dir[i] as Vector3).length() > 0.5 else ((sk.get_bone_global_rest(lg[2]).origin - rA) if lg[2] >= 0 else rest * Vector3.BACK)
			t0.y = 0.0; t0 = t0.normalized()   # (pigeontoe-1113: toe_dir = the avatar's rest toe direction, see _rest_toe_dir)
			# TOES WITH THE KNEE: yaw the foot (about up, sole stays level) toward where the knee points, as the knee bends
			var u := (A - H).normalized()
			var off := (K - H) - u * (K - H).dot(u); off.y = 0.0
			var flex := PI - (H - K).angle_to(A - K)
			var yaw := 0.0
			if off.length() > 1e-4 and t0.length() > 0.5:
				yaw = smoothstep(deg_to_rad(5.0), deg_to_rad(25.0), flex) * clampf(t0.signed_angle_to(off, Vector3.UP), -deg_to_rad(TOE_OUT_MAX), deg_to_rad(TOE_OUT_MAX))
				# (headsetfix1-1106) NEVER PIGEON-TOED: a foot may turn OUT with its knee (a wide squat), never IN past its rest
				# (a knee that drifts in — the hips sliding to the headset, a lean — is the knee's problem, not the foot's)
				if no_toe_in:
					var lat := rA - mid; lat.y = 0.0
					if lat.length() > 1e-4:
						var outs := signf(t0.signed_angle_to(lat.normalized(), Vector3.UP))
						yaw = outs * maxf(yaw * outs, 0.0)
			var tk = track[i] if i < track.size() else null
			var tpitch := 0.0
			if tk is Vector3:                  # (d7a-fbt-1115) a foot TRACKER turns + pitches the foot: its toe yaw is taken relative to
				# the body's facing, so "feet straight" at calibration = this avatar's own rest toe line (its natural toe-out stays)
				yaw = lerp_angle(yaw, tk.x, tk.z); tpitch = tk.y * tk.z
			var B := Basis(Vector3.UP, yaw) * rest
			if absf(tpitch) > 1e-4: B = Basis((Basis(Vector3.UP, yaw) * t0).cross(Vector3.UP).normalized(), -tpitch) * B
			# HEEL LIFT (drive() plans it from the crouch: past DORSI_MAX of ankle dorsiflexion the heel comes up): the foot pitches
			# toes-down about the ankle by heel[i] while drive() has raised the ankle by the same angle about the toes
			var t1 := Basis(Vector3.UP, yaw) * t0
			var th: float = heel[i] if heel_ok[i] else 0.0
			if th > 0.0: B = Basis(t1.cross(Vector3.UP).normalized(), -th) * B
			if i < pitch.size() and absf(pitch[i]) > 1e-4: B = Basis(t1.cross(Vector3.UP).normalized(), -float(pitch[i])) * B
			# TIBIAL ROTATION: a bent knee lets the shin turn about its own axis (~±30° flexed); the shin takes up to TIBIA_MAX of
			# any twist left between it and the foot, so the ankle's skin doesn't
			var sax := (A - K).normalized()
			var sh := sk.get_bone_global_pose(lg[1])
			var rig: Basis = sh.basis.orthonormalized() * (sk.get_bone_global_rest(lg[1]).basis.orthonormalized().inverse() * rest.orthonormalized())
			var q := Quaternion((B.orthonormalized() * rig.inverse()).orthonormalized())
			var tw := wrapf(2.0 * atan2(Vector3(q.x, q.y, q.z).dot(sax), q.w), -PI, PI)
			var tib := clampf(tw, -deg_to_rad(TIBIA_MAX), deg_to_rad(TIBIA_MAX)) * smoothstep(deg_to_rad(20.0), deg_to_rad(60.0), flex)
			if absf(tib) > 1e-4:
				var sc := sh.basis.get_scale()
				sk.set_bone_global_pose(lg[1], Transform3D(Basis(Quaternion(sax, tib) * sh.basis.orthonormalized().get_rotation_quaternion()).scaled_local(sc), sh.origin))
			sk.set_bone_global_pose(b, Transform3D(B, A))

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
			else:
				third = true; first = true
				# (avatarfix-1104, research Issue 4) …except its head + neck: a mesh that is ALSO skinned to them gets godot-vrm's
				# "auto" first-person treatment one bone further down — my eyes see a copy without those triangles, the full
				# mesh goes to mirrors. The Bee (a GLB, no VRM annotation) showed its fur collar + the inside of its head when
				# looking down.
				if is_self and not str(m.name).ends_with(")"):
					var hl := _headless_copy(m)
					if hl != null:
						m.layers = 2; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						if m.get_parent().get_node_or_null(NodePath(str(m.name) + " (Shadow)")) == null: need_shadow.append(m)
						continue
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

## my-eyes copy of an unannotated skinned mesh without the triangles that touch a vertex mostly skinned to the Neck, the Head
## or anything under the Head (layer 8, no shadow — the mirror copy's shadow twin casts); null if it has none. The vertex
## arrays are kept whole (blend shapes stay valid): only the index list loses triangles. Idempotent (an existing copy wins).
func _headless_copy(m: MeshInstance3D) -> MeshInstance3D:
	if m.mesh == null or m.skin == null or not (m.mesh is ArrayMesh) or m.get_parent() == null: return null
	var existing := m.get_parent().get_node_or_null(NodePath(str(m.name) + " (Headless)"))
	if existing: return existing
	var head: int = _bone["Head"]; var neck: int = _bone.get("Neck", -1)
	var hide := {}
	var sk: Skin = m.skin
	for bi in sk.get_bind_count():
		var b := sk.get_bind_bone(bi)
		if b < 0: b = skel.find_bone(sk.get_bind_name(bi))
		var p := b
		while p >= 0 and p != head: p = skel.get_bone_parent(p)
		if p == head or (neck >= 0 and b == neck): hide[bi] = true
	if hide.is_empty(): return null
	var src: ArrayMesh = m.mesh
	var out := ArrayMesh.new(); out.blend_shape_mode = src.blend_shape_mode
	for bs in src.get_blend_shape_count(): out.add_blend_shape(src.get_blend_shape_name(bs))
	var dropped := 0
	for si in src.get_surface_count():
		var arr: Array = src.surface_get_arrays(si)
		var B = arr[Mesh.ARRAY_BONES]; var W = arr[Mesh.ARRAY_WEIGHTS]; var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx = arr[Mesh.ARRAY_INDEX]
		if B != null and W != null and not V.is_empty() and src.surface_get_primitive_type(si) == Mesh.PRIMITIVE_TRIANGLES:
			var per: int = (B as PackedInt32Array).size() / V.size()
			var gone := PackedByteArray(); gone.resize(V.size())
			for i in V.size():
				var best := 0; var bw := -1.0
				for k in per:
					if W[i * per + k] > bw: bw = W[i * per + k]; best = B[i * per + k]
				gone[i] = 1 if hide.has(best) else 0
			if idx == null or (idx as PackedInt32Array).is_empty():
				idx = PackedInt32Array(range(V.size()))
			var keep := PackedInt32Array()
			for t in range(0, (idx as PackedInt32Array).size() - 2, 3):
				if gone[idx[t]] == 0 and gone[idx[t + 1]] == 0 and gone[idx[t + 2]] == 0: keep.append_array([idx[t], idx[t + 1], idx[t + 2]])
				else: dropped += 1
			arr[Mesh.ARRAY_INDEX] = keep
		var fmt := src.surface_get_format(si)            # (keep the custom-channel formats + 8-weight skinning; arrays come uncompressed)
		var flags := (fmt & (((1 << 12) - 1) << Mesh.ARRAY_FORMAT_CUSTOM_BASE)) | (fmt & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) | (fmt & Mesh.ARRAY_FLAG_USE_2D_VERTICES)
		out.add_surface_from_arrays(src.surface_get_primitive_type(si), arr, src.surface_get_blend_shape_arrays(si), {}, flags)
		out.surface_set_material(out.get_surface_count() - 1, src.surface_get_material(si))
	if dropped == 0: return null
	var c: MeshInstance3D = m.duplicate()
	c.name = str(m.name) + " (Headless)"; c.mesh = out
	c.layers = 8; c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for si in m.get_surface_override_material_count(): c.set_surface_override_material(si, m.get_surface_override_material(si))
	m.get_parent().add_child(c); Solid.decor(c)
	return c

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
	if floor_pose == "lie": q_tw = Quaternion()          # (d7a-legs-1115) lying: no spine twist about world up — the neck + head turn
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
	elif absf(_lean) > 0.001 and not OLD_IK:
		# CROUCH (10-27) (+ d7a-legs-1115: a NEGATIVE lean = lying on the back, the trunk tipped back with the pelvis): the trunk leans forward with depth (_crouch_solve) — the head still answers only to the headset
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
		elif _lean < -0.001 and not OLD_IK: Qn = Quaternion().slerp(Q * q_ch.inverse(), NECK_SHARE) * q_ch   # (d7a: lying — share of the look past the trunk)
		var ng := skel.get_bone_global_pose(_bone["Neck"])
		var n_world := Basis(Qn) * (S * _rest_global(_bone["Neck"]).basis.orthonormalized())
		skel.set_bone_global_pose(_bone["Neck"], Transform3D(S.inverse() * n_world, ng.origin))
	var hg := skel.get_bone_global_pose(_bone["Head"])
	var world_rest := S * _rest_global(_bone["Head"]).basis.orthonormalized()
	var world_want := Basis(Q) * world_rest
	skel.set_bone_global_pose(_bone["Head"], Transform3D(S.inverse() * world_want, hg.origin))
	if not OLD_IK: _eyes_on_headset(head)
	_aim_eyes(head, S, delta)
	# (d7a-body-1115) BONELAB-STYLE MAPPING: the player's palms re-expressed on THIS avatar's body (chest/head touch, arm extension,
	# hand-to-hand) — positions only, the palm rotation stays the controller's
	_remap_bases = [left.basis, right.basis]
	var rp := _remap_palms(head, left.origin, right.origin, delta)
	left = Transform3D(left.basis, rp[0]); right = Transform3D(right.basis, rp[1])
	# hands: the avatar's palm sits on the controller's PALM pose, hand bone rotated with it
	for side in ["L", "R"]:
		if not _hand_off.has(side): continue
		var palm: Transform3D = left if side == "L" else right
		# (headsetfix1-1106) POINTING: PALM_TILT turns the hand about the palm normal so a RELAXED real wrist shows a relaxed
		# avatar wrist — but the controller's palm −Z IS the straightened index finger (OpenXR grip_surface/palm_ext), so the
		# same turn aimed a POINTING finger 24–30° off the real one toward the little finger: thumb up, that's "it points
		# lower", and the miss swings round as the wrist rolls (Zeke deploy 1, 21:44–21:45). While the index is out (point /
		# finger-gun, or grip held + index off the trigger) the tilt fades to 0 over 120 ms.
		var hi := 0 if side == "L" else 1
		var pointing := POINT_UNTILT and str(hold[hi]) == "" and (int(gesture[hi]) in [3, 6] or ((curl.x if hi == 0 else curl.z) > 0.5 and (curl.y if hi == 0 else curl.w) < 0.15))   # (holdposes-1114) a hold is not a point
		_point_w[hi] = move_toward(_point_w[hi], 1.0 if pointing else 0.0, delta / 0.12)
		# (grabfix-1108, Zeke 11-08: "pressing GRIP rotates my wrist upward" — grip held + index off the trigger IS "pointing",
		# so the fade above turned the WHOLE HAND 24° about a palm-fixed axis on every grip, and the arm IK followed the wrist;
		# grip + trigger (a fist) put it back. His rule: the hand NEVER rotates on grip.) The hand keeps PALM_TILT always; the
		# pointing correction is on the INDEX FINGER only (_point_index, after the finger curls) — it still aims down −Z.
		# IRIS_POINT_HAND=1 = the old whole-hand untilt (A/B).
		var untilt: float = _point_w[hi] if POINT_HAND else 0.0
		var hb: Basis = palm.basis.orthonormalized() * Basis(Vector3.RIGHT, -deg_to_rad(PALM_TILT * (1.0 - untilt))) * _hand_off[side]
		_t[side + "Hand"].global_transform = Transform3D(hb, palm.origin - hb * _palm_local[side])
		# (grabfix-1108) the web-shooter frame of the hand I SEE: X = palm normal (L) / −palm (R), −Z = wrist → middle knuckle
		_web_xf[hi] = Transform3D(palm.basis.orthonormalized() * Basis(Vector3.RIGHT, -deg_to_rad(PALM_TILT * (1.0 - untilt))), palm.origin - hb * _palm_local[side])
		# elbow pole (research §2.7): out, down, a little back; flare out overhead, out+down across the body
		var sh: Vector3 = global_transform * (_shoulder_local[side] + Vector3(0, hips_h - _rest_hips * _scale, 0))
		# (headsetfix1-1106) from the WRIST, not the palm pose: the palm sits ~8 cm out along the hand, so a wrist roll/flex with
		# the arm still swung the palm point — and the pole, and the elbow — around (unit/avatar_elbow_unit E2/E3)
		var rel: Vector3 = global_transform.basis.inverse() * ((palm.origin - hb * _palm_local[side] if POLE_FROM_WRIST else palm.origin) - sh)   # body frame: x right, y up, z back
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

## ---------- (d7a-body-1115) BONELAB-STYLE AVATAR MAPPING (research deploy7 §4; body_model.gd) ----------
## The player's body model (height + weight + size + calibration — mine from Settings; a remote's from its look height with the
## median build, since weight/size aren't synced yet) vs THIS avatar's (torso ellipses sampled from its mesh, its shoulders and
## arms, its head). Each frame the palms are re-expressed size-free and rebuilt on the avatar. Off: IRIS_BODY_REMAP=0. A hand
## that HOLDS something is not remapped (the drawn hand must stay on the held prop — aiming down sights sits next to the face),
## blending out/in over 0.25 s. remap_info = the last frame's numbers (probes + tests).
static var BODY_REMAP := OS.get_environment("IRIS_BODY_REMAP") != "0"
var player_model := {}                  ## BodyModel.player(...) — set by set_player_model(); {} = built from user_height on first use
var remap_info := {}
var _remap_w := [1.0, 1.0]
static var ARM_MAP_ELBOW := OS.get_environment("IRIS_ARM_MAP") != "ext"   ## (d7a-mapfix-1115) A/B: =ext ⇒ the extension-fraction arm
var _remap_bases := [null, null]   ## (d7a-mapfix-1115) this frame's palm rotations (the IK root prediction)
## my own body: the REAL palms this frame (rig_xr, without the blocked-collision-hand gap). My collision hand stops on my
## AVATAR's body (SELF_BODY), so on a broad avatar the gapped palm reads "5 cm off my chest" and would be warped 5 cm off its
## chest too: near the torso/head the coordinates come from the raw palm, away from them the gapped one (walls, tables) wins.
var raw_palms := [null, null]
func set_player_model(H: float, W: float, size: String, cal: Dictionary) -> void:
	player_model = BodyModel.player(H, W, size, cal)

## the avatar's torso in the world this frame (posed spine line) for BodyModel; {} = can't (no stations / bones)
func avatar_torso() -> Dictionary:
	if physique == null or (physique.get("torso_stations") as Array).is_empty(): return {}
	var nb := skel.find_bone("Neck"); var lu := skel.find_bone("LeftUpperLeg"); var ru := skel.find_bone("RightUpperLeg")
	var la := skel.find_bone("LeftUpperArm"); var ra := skel.find_bone("RightUpperArm")
	if nb < 0 or lu < 0 or ru < 0 or la < 0 or ra < 0: return {}
	var g := skel.global_transform
	var top: Vector3 = g * skel.get_bone_global_pose(nb).origin
	var bot: Vector3 = (g * skel.get_bone_global_pose(lu).origin + g * skel.get_bone_global_pose(ru).origin) * 0.5
	var down := (bot - top).normalized()
	var rt: Vector3 = g * skel.get_bone_global_pose(ra).origin - g * skel.get_bone_global_pose(la).origin
	var right := (rt - down * rt.dot(down)).normalized()
	if right.length() < 0.5: right = global_transform.basis.x.normalized()
	return {"top": top, "down": down, "right": right, "len": top.distance_to(bot), "stations": physique.torso_stations, "scale": _scale}

func _remap_palms(head: Transform3D, lp: Vector3, rp: Vector3, delta: float) -> Array:
	if not BODY_REMAP or OLD_IK: remap_info = {}; return [lp, rp]
	if player_model.is_empty():
		if is_self: _load_player_model()
		else: player_model = BodyModel.player(user_height, 0.0, "AUTO", {})
	var AT := avatar_torso()
	if AT.is_empty() or not _shoulder_local.has("L"): remap_info = {}; return [lp, rp]
	var P := player_model
	var s: float = tracking_scale(float(P["H"]))
	var R := {"head": head, "s": s, "P": P, "AT": AT, "PT": BodyModel.player_torso(P, head, AT["down"], AT["right"], s, fbt, AT["top"])}   # (trackers override the head estimate)
	# shoulders: the player's from the head (calibrated pivots), the avatar's posed UpperArm bones; arms to the palm centre
	var g := skel.global_transform
	var sh_a := []; var arm_a := 0.0
	for side in ["L", "R"]:
		sh_a.append(g * skel.get_bone_global_pose(_bone[("Left" if side == "L" else "Right") + "UpperArm"]).origin)
		arm_a += (float(_arm_len[side]) + (_palm_local[side] as Vector3).length()) * 0.5
	R["sh_a"] = sh_a; R["arm_a"] = arm_a; R["arm_p"] = float(P["arm_len"]) * s
	if ARM_MAP_ELBOW: R["upper_a"] = [float(_upper_len["L"]), float(_upper_len["R"])]   # (d7a-mapfix-1115) the elbow-angle mapping (BodyModel.elbow_angle_reach)
	R["sh_p"] = [BodyModel.player_shoulder(P, head, AT["down"], AT["right"], s, -1.0), BodyModel.player_shoulder(P, head, AT["down"], AT["right"], s, 1.0)]
	# (d7a-mapfix-1115) the arm IK's clavicle-assisted root for a palm (its target = the hand bone ≈ palm − the palm's offset; the
	# offset is turned by this frame's palm rotation when known)
	var aik := skel.get_node_or_null("ArmIK")
	if aik != null and aik.has_method("assisted_root"):
		var woff := [Vector3.ZERO, Vector3.ZERO]
		for i in 2:
			var sd: String = "L" if i == 0 else "R"
			var pb = _remap_bases[i]
			if pb is Basis and _hand_off.has(sd):
				woff[i] = ((pb as Basis).orthonormalized() * Basis(Vector3.RIGHT, -deg_to_rad(PALM_TILT)) * _hand_off[sd]) * (_palm_local[sd] as Vector3)
		R["sh_a_ik"] = func(i: int, q: Vector3) -> Vector3: return aik.assisted_root("L" if i == 0 else "R", q - (woff[i] as Vector3))
	# heads: the player's ellipsoid from the eyes; the avatar's from its head segment (centre 9 cm × size above the head bone)
	var hb: int = _bone["Head"]
	var hs: Dictionary = physique.segs.get("head", {}) if physique else {}
	if hb >= 0 and not hs.is_empty():
		var HB := head.basis.orthonormalized()
		R["head_p"] = {"c": head.origin + HB * ((P["head_c"] as Vector3) * s), "r": (P["head_r"] as Vector3) * s}
		var rx: float = float(hs.get("rx", hs["r"])); var rz: float = float(hs.get("rz", hs["r"]))
		R["head_a"] = {"c": g * skel.get_bone_global_pose(hb).origin + HB * Vector3(0, 0.09 * _scale, 0), "r": Vector3(rx, maxf(rx, rz) * 1.17, rz)}
	var out := BodyModel.remap(R, [lp, rp])
	if raw_palms[0] is Vector3 and raw_palms[1] is Vector3 and ((raw_palms[0] as Vector3).distance_to(lp) > 0.002 or (raw_palms[1] as Vector3).distance_to(rp) > 0.002):
		var o2 := BodyModel.remap(R, raw_palms)
		for i in 2:
			var w := maxf(float(o2["w_torso"][i]), float(o2["w_head"][i]))
			out["pts"][i] = (out["pts"][i] as Vector3).lerp(o2["pts"][i], w)
			out["w_torso"][i] = maxf(out["w_torso"][i], o2["w_torso"][i]); out["w_head"][i] = maxf(out["w_head"][i], o2["w_head"][i])
	var pts: Array = out["pts"]
	for i in 2:                                                     # holding ⇒ no remap for that hand
		_remap_w[i] = move_toward(_remap_w[i], 0.0 if str(hold[i]) != "" else 1.0, delta / 0.25)
		pts[i] = ([lp, rp][i] as Vector3).lerp(pts[i], _remap_w[i])
	out["pts"] = pts; out["hold_w"] = _remap_w.duplicate(); out["s"] = s; out["raw"] = [lp, rp]
	out["player_torso"] = R["PT"]; out["avatar_torso"] = AT; out["sh_a"] = R["sh_a"]; out["sh_p"] = R["sh_p"]
	remap_info = out
	if _REMAP_DEBUG and (float(out["warp"][0]) > 0.03 or float(out["warp"][1]) > 0.03):
		print("[remap] %s wt %s wh %s whh %.2f warp %s" % [avatar_id, out["w_torso"], out["w_head"], out["w_hh"], out["warp"]])
	return pts
static var _REMAP_DEBUG := OS.get_environment("BODY_DEBUG") == "1"

const BODY_KEYS := ["weight_kg", "body_size", "height_m", "stand_eye_m", "shoulder_w_m", "shoulder_drop_m", "shoulder_fwd_m", "arm_len_m", "wingspan_m"]
func _load_player_model() -> void:
	var st := get_node_or_null("/root/Settings")
	if st == null: player_model = BodyModel.player(user_height, 0.0, "AUTO", {}); return
	if not st.changed.is_connected(_on_body_setting):
		st.changed.connect(_on_body_setting)
	var cal := {}
	for k in ["stand_eye_m", "shoulder_w_m", "shoulder_drop_m", "shoulder_fwd_m", "arm_len_m", "wingspan_m"]:
		var v = st.get_value("profile", k)
		cal[k] = float(v) if v != null else 0.0
	var w = st.get_value("profile", "weight_kg"); var sz = st.get_value("profile", "body_size")
	player_model = BodyModel.player(user_height, float(w) if w != null else 0.0, str(sz) if sz != null else "AUTO", cal)

func _on_body_setting(sec: String, key: String, _v) -> void:
	if sec == "profile" and key in BODY_KEYS: player_model = {}           # rebuilt lazily next frame

## SITTING: hips on the seat, thighs forward, shins down, feet on the floor; head + hands still tracked.
func _drive_seated(head: Transform3D, left: Transform3D, right: Transform3D, delta: float) -> void:
	_lean = 0.0; _splay = 0.0; _pole_splay = [0.0, 0.0]; _crouch_key = -1.0; crouch = {}; _heel_plan = 0.0; _heel = [0.0, 0.0]
	var ff := skel.get_node_or_null("FootFlat")
	if ff: ff.heel = [0.0, 0.0]; ff.pitch = [0.0, 0.0]
	if floor_pose == "lie": skel.set_bone_pose_rotation(_bone["Hips"], skel.get_bone_rest(_bone["Hips"]).basis.get_rotation_quaternion())
	floor_pose = ""; _lp.reset(); _lp_prev = null
	var st: Transform3D = seat
	var face: Vector3 = -st.basis.z                                   # the way the sitter faces
	_yaw = atan2(-face.x, -face.z)
	var body := Basis(Vector3.UP, _yaw)
	if seat_pegs is Array and (seat_pegs as Array).size() == 2:
		_drive_riding(st, head, left, right, delta); return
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
	var ankle: float = max(hips_h - shin, _ankle_avg())
	for sd in [["LFoot", "LKnee", -1.0], ["RFoot", "RKnee", 1.0]]:
		var x: float = _foot_x[0 if sd[2] < 0.0 else 1] * _scale
		_t[sd[0]].global_position = global_transform * Vector3(x, ankle, -thigh * 1.02)
		_t[sd[1]].global_position = global_transform * Vector3(x * 1.2, hips_h - 0.05, -thigh - 0.6)
	_drive_upper(head, left, right, delta, hips_h)

## (moto9-1123) RIDING a motorcycle: the seated drive in the BIKE's frame (its lean + pitch, so the body leans into the turn with it),
## the hips on the saddle, the feet on the pegs (rear-sets on a sport bike, forward controls on a cruiser — per bike: moto.gd MODELS
## peg), the knees out along the tank. Head + hands stay tracked (_drive_upper), as on any seat.
func _drive_riding(st: Transform3D, head: Transform3D, left: Transform3D, right: Transform3D, delta: float) -> void:
	var body: Basis = st.basis.orthonormalized()
	var hips_h: float = 0.9 * _scale                                  # a virtual floor 0.9 m (× my size) under the saddle, along the bike's up
	global_transform = Transform3D(body, st.origin - body * Vector3(0, hips_h - 0.06 * _scale, -0.04))
	var hips_world := global_transform * Vector3(0, hips_h, 0)
	var hips_skel := (skel.global_transform.affine_inverse() * hips_world)
	skel.set_bone_pose_position(_bone["Hips"], Vector3(_hips_rest.x, hips_skel.y, _hips_rest.z))
	var g := skel.global_transform
	var thigh: float = (g * _rest_global(skel.find_bone("LeftUpperLeg"))).origin.distance_to((g * _rest_global(skel.find_bone("LeftLowerLeg"))).origin)
	for sd in [["LFoot", "LKnee", 0, -1.0], ["RFoot", "RKnee", 1, 1.0]]:
		var peg: Vector3 = seat_pegs[sd[2]]
		_t[sd[0]].global_position = peg
		var mid: Vector3 = (hips_world + peg) * 0.5
		_t[sd[1]].global_position = mid + body * Vector3(float(sd[3]) * 0.25, 0.25, -thigh * 0.8)   # knee pole: out + up + forward
	_drive_upper(head, left, right, delta, hips_h)

## EYES: they look at whoever is near and in front of them (the eyes move, the head stays the headset's),
## clamped like real eyes (±25° side, ±15° up/down), with a soft lag so they don't snap.
## (bp-rig-1116) the eyes' lag as a TIME constant: it was a fixed 0.15 per DRAWN FRAME, so the same glance took 2× as long at
## 45 fps as at 90 (reprojection, a heavy scene, other players' copies drawn at the viewer's rate). 0.15/frame at 90 Hz kept.
const EYE_FOLLOW_90 := 0.15
static func eye_follow_k(delta: float) -> float:
	return 1.0 - pow(1.0 - EYE_FOLLOW_90, clampf(delta, 0.0, 0.25) * 90.0)
func _aim_eyes(head: Transform3D, S: Basis, delta := 1.0 / 90.0) -> void:
	var fwd: Vector3 = -head.basis.z.normalized()
	var want := fwd
	if eye_target != null:
		var d: Vector3 = (eye_target as Vector3) - head.origin
		if d.length() > 0.05 and d.normalized().dot(fwd) > 0.5: want = d.normalized()
	_eye_dir = want if _eye_dir == Vector3.ZERO else _eye_dir.lerp(want, eye_follow_k(delta)).normalized()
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
## (wristmenu-1109, DK-59 — Zeke 11-08 21:30: "I cannot poke that" free-falling; the menu button "moved from the middle of my wrist
## to my thumb") THE DRAWN HAND, IN ITS PALM'S FRAME. index_tip above is WORLD space and is read in skeleton_updated — i.e. after
## everything that used it this frame (the wrist menu's poke runs in _process, before the skeleton's deferred update), so every
## reader got LAST frame's tip: off by (my speed + my hand's speed) × one frame — 28 cm free-falling at 20 m/s / 72 fps, 4 cm
## for a 3 m/s poke. Here the same drawn tip and the drawn wrist (the hand bone) are kept RELATIVE to the palm pose that drove
## them (drive()'s left/right), so a reader puts them on THIS frame's palm pose (rig._palm_pose(i) * rel) — zero lag from
## moving, only last frame's finger curl. (Meta's poke interactor / XR Tools' poke follow the hand's own frame the same way.)
## (solid9-1123) THE DRAWN PALM for the hand collider (rig_xr fits its palm box + the finger slab's knuckle line to it): the
## vertices whose dominant bone is the HAND bone (not a finger), in that bone's own space (bind pose × vertex) — rigid with the
## bone, so wrist_rel[i] × these = the drawn palm in the palm frame on any frame. Built once per avatar (≤ 400 points).
var _palm_pts := {}
var _fing_src := {}                        ## (solid9) "L"/"R" → [PackedInt32Array bone, PackedVector3Array bone-local point, PackedByteArray is_index]
var want_finger_rel := false               ## (solid9) rig_xr sets it on MY body: _read_tips then fills finger_rel each frame
var finger_rel := [null, null]             ## (solid9) [left, right] the drawn FINGERS (no thumb) in drive()'s palm frame
var finger_is_index := [null, null]        ## … per point: bits 0–1 = which finger (0 = index … 3 = little), bits 2–3 = which phalanx (0 proximal, 1 middle, 2 distal)
func _build_hand_points(i: int) -> void:
	var side := "L" if i == 0 else "R"
	var out := PackedVector3Array()
	var fb := PackedInt32Array(); var fp := PackedVector3Array(); var fi := PackedByteArray()
	var hb: int = int(_bone.get("LeftHand" if i == 0 else "RightHand", -1))
	_palm_pts[side] = out; _fing_src[side] = [fb, fp, fi]
	if skel == null or model == null or hb < 0: return
	# the hand's finger bones (every descendant of the hand bone except the thumb's chain)
	var fingers := {}
	var st := Array(skel.get_bone_children(hb))
	while not st.is_empty():
		var b: int = st.pop_back()
		var nm := str(skel.get_bone_name(b)).to_lower()
		if nm.contains("thumb"): continue
		var fid := 0 if nm.contains("index") else (1 if nm.contains("middle") else (2 if nm.contains("ring") else 3))
		fingers[b] = fid | ((0 if nm.contains("proximal") else (8 if nm.contains("distal") else 4)))   # bits 0–1 finger (0 = index … 3 = little), bits 2–3 phalanx (0 prox, 1 mid, 2 distal)
		for c in skel.get_bone_children(b): st.append(c)
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or m.skin == null or not m.visible: continue
		var skin: Skin = m.skin
		var bind_bone := {}
		for bi in skin.get_bind_count():
			var bb := skin.get_bind_bone(bi)
			if bb < 0: bb = skel.find_bone(skin.get_bind_name(bi))
			if bb == hb or fingers.has(bb): bind_bone[bi] = bb
		if bind_bone.is_empty(): continue
		for sfi in m.mesh.get_surface_count():
			var arr := m.mesh.surface_get_arrays(sfi)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var bo = arr[Mesh.ARRAY_BONES]; var we = arr[Mesh.ARRAY_WEIGHTS]
			if bo == null or we == null or vs.is_empty(): continue
			var nb: int = int(bo.size() / vs.size())
			for vi in vs.size():
				var best := -1; var bw := 0.0
				for k in nb:
					var w: float = we[vi * nb + k]
					if w > bw: bw = w; best = int(bo[vi * nb + k])
				if not bind_bone.has(best): continue
				var b2: int = bind_bone[best]
				var lp: Vector3 = skin.get_bind_pose(best) * vs[vi]
				if b2 == hb: out.append(lp)
				else: fb.append(b2); fp.append(lp); fi.append(int(fingers[b2]))
	if out.size() > 400:
		var stp := int(ceil(out.size() / 400.0)); var sub := PackedVector3Array()
		for k in range(0, out.size(), stp): sub.append(out[k])
		_palm_pts[side] = sub
	else: _palm_pts[side] = out
	if fp.size() > 240:
		var stp2 := int(ceil(fp.size() / 240.0)); var b3 := PackedInt32Array(); var p3 := PackedVector3Array(); var i3 := PackedByteArray()
		for k in range(0, fp.size(), stp2): b3.append(fb[k]); p3.append(fp[k]); i3.append(fi[k])
		_fing_src[side] = [b3, p3, i3]
func palm_points(i: int) -> PackedVector3Array:
	if not _palm_pts.has("L" if i == 0 else "R"): _build_hand_points(i)
	return _palm_pts["L" if i == 0 else "R"]
var tip_rel := [null, null]                ## [left, right] index tip in drive()'s palm frame (Vector3) — null until drawn
var wrist_rel := [null, null]              ## [left, right] the hand BONE (the drawn wrist) in drive()'s palm frame (Transform3D)
var _drive_palm := [null, null]            ## the palm poses the current skeleton pose was solved for
## (solid9) the drawn fingers in the palm frame — rig_xr fits the hand's finger collider to them (only my own body asks)
func _read_fingers(i: int, to_palm: Transform3D) -> void:
	var side := "L" if i == 0 else "R"
	if not _fing_src.has(side): _build_hand_points(i)
	var src: Array = _fing_src[side]
	var bs: PackedInt32Array = src[0]; var ps: PackedVector3Array = src[1]
	var out := PackedVector3Array(); out.resize(ps.size())
	var cache := {}
	for k in ps.size():
		var b: int = bs[k]
		if not cache.has(b): cache[b] = to_palm * skel.get_bone_global_pose(b)
		out[k] = (cache[b] as Transform3D) * ps[k]
	finger_rel[i] = out; finger_is_index[i] = src[2]
func _read_tips() -> void:
	var g := skel.global_transform
	for i in 2:
		var dp = _drive_palm[i]
		var hb: int = int(_bone.get("LeftHand" if i == 0 else "RightHand", -1))
		wrist_rel[i] = (dp as Transform3D).affine_inverse() * (g * skel.get_bone_global_pose(hb)) if dp is Transform3D and hb >= 0 else null
		var mb: int = _idx_bones[i][0]; var db: int = _idx_bones[i][1]
		if mb < 0 or db < 0: index_tip[i] = null; tip_rel[i] = null; continue
		var pd := g * skel.get_bone_global_pose(db).origin; var pm := g * skel.get_bone_global_pose(mb).origin
		index_tip[i] = pd + (pd - pm) * 0.75 + (pd - pm).normalized() * 0.004 * _scale   # + the fingertip pad
		tip_rel[i] = (dp as Transform3D).affine_inverse() * (index_tip[i] as Vector3) if dp is Transform3D else null
		if want_finger_rel and dp is Transform3D: _read_fingers(i, (dp as Transform3D).affine_inverse() * g)

## (avatarfix-1104, research Issue 2) THE PALM IS MEASURED, THE THUMB HAS ITS OWN AXES. Every finger used to curl about
## (bone direction × −Y) — "palms face exactly −Y" — the thumb too. The thumb sits turned ~90° about its own axis, so that
## bent it out of the palm, AWAY from the index (anna's tip 4.7 → 6.3 cm from the index knuckle as the hand closed, kyle's
## 11 → 14 cm) instead of wrapping it onto the fingers; and anna's palm is 10–14° off −Y, so her index curled sideways.
## Now each hand's palm frame comes from its own bones (normal = side · fingers × (index − little)): the fingers curl about
## (bone × palm normal); the thumb's MCP + IP flex across the palm toward the little finger (MCP ≤ 60°, IP ≤ 80°: thumb
## ROM, Physiotutors), and its CMC gets the flexion + opposition (+ pronation) that lands a closed hand's thumb tip ON the
## index/middle middle phalanx — fitted once per hand against this rig's own curled fingers (_fit_thumb).
const THUMB_MCP_MAX := 60.0                ## (the biomechanical max, core.ac.uk thesis: 60°; clinical 50–55°)
const THUMB_IP_MAX := 80.0
const FINGER_ANG := {"Proximal": 70.0, "Intermediate": 95.0, "Distal": 65.0}
static var _thumb_cache := {}           ## bundled avatar id + side → the fitted thumb [[bone, axis_local, max_angle] ×3]
func _palm_frame(side: String) -> Array:
	var hd := skel.find_bone(side + "Hand"); var mp := skel.find_bone(side + "MiddleProximal")
	var ip := skel.find_bone(side + "IndexProximal"); var lp := skel.find_bone(side + "LittleProximal")
	if hd < 0 or mp < 0 or ip < 0 or lp < 0: return []
	var fdir := (_rest_global(mp).origin - _rest_global(hd).origin).normalized()
	var across := _rest_global(ip).origin - _rest_global(lp).origin
	var pn := ((1.0 if side == "Left" else -1.0) * fdir.cross(across)).normalized()
	var to_little := -(across - pn * across.dot(pn)).normalized()
	return [pn, to_little]

## ── 7A (h7a-hands-1115, Zeke 22:42 "pointing is weird: the curled fingers ANGLE OUTWARD") CONVERGING CURL. Each finger curled
## about (its own T-pose direction × the palm normal) ⇒ in its own FANNED plane, so the T-pose fan survived into the fist. Real
## fingers converge as they flex (B&S HandPoses, forward kinematics in research/7a_hands_climb_scope_rea_2026-11-15.md §1.2/§3.4:
## index→little tip spread 10.1 cm open → 7.2 DefaultClose → 6.3 HandleDefault; the little finger moves 1.8–3.5 cm toward the
## index). Now every joint of a finger flexes toward w = the palm normal TILTED by FINGER_CONVERGE° toward the middle finger, so
## the whole finger closes in a plane leaning in. Degrees ours, ESTIMATED toward that spread, not yet measured (unit/finger_converge7a C1 checks ≤ 0.8×).
## A/B: IRIS_FINGER_CONVERGE=0 = the 6C per-finger planes.
const FINGER_CONVERGE := {"Index": 8.0, "Middle": 0.0, "Ring": 10.0, "Little": 18.0}
static var converge_on := OS.get_environment("IRIS_FINGER_CONVERGE") != "0"
## the direction a finger flexes toward: the palm normal pn tilted toward the middle finger (to_little = across the palm toward
## the little finger; the index tilts along +to_little, ring + little along −to_little)
static func converge_dir(pn: Vector3, to_little: Vector3, finger: String, deg_override := -1.0) -> Vector3:
	var deg: float = deg_override if deg_override >= 0.0 else (float(FINGER_CONVERGE.get(finger, 0.0)) if converge_on else 0.0)
	if deg == 0.0 or to_little.length() < 1e-4: return pn
	var m: Vector3 = to_little.normalized() * (1.0 if finger == "Index" else -1.0)
	return (pn * cos(deg_to_rad(deg)) + m * sin(deg_to_rad(deg))).normalized()

## (h3hands-1117) THE CONVERGENCE STOPS BEFORE FINGERS MEET. 123e0e0's degrees are one set for every hand, but the hands differ:
## on the narrow-knuckled avatars (anna / base_male / sendagaya_shino: knuckle gap 1.7–1.8 cm, short fingers) ring 10° vs
## middle 0° brought the two bone lines to 0.44–0.79 cm at a fist (6C 1.0–1.6) — the fingers pass through each other
## (finger_converge7a C2 red on anna). Now each hand fits its own degrees, outward from the middle (index, ring, then little
## against the fitted ring): the largest share of FINGER_CONVERGE (steps of 5 %) whose curled finger (curl 0.5, 0.75 and 1,
## rest hand, the same FK as _pose_fingers) keeps its bone line ≥ CONVERGE_CLEAR × that pair's rest knuckle gap from its
## neighbour — or, where the 6C fan already curls closer than that, no closer than 6C did. Wide hands keep the full degrees.
const CONVERGE_CLEAR := 0.6
var converge_deg := [{}, {}]      ## (h3hands-1117) the degrees each hand's fingers actually converge by (left, right)
func _finger_axes(side: String, f: String, wdir: Vector3) -> Array:
	var out := []
	var chain := ["Proximal", "Intermediate", "Distal"]
	for k in chain.size():
		var b := skel.find_bone(side + f + chain[k])
		if b < 0: continue
		var nxt := skel.find_bone(side + f + chain[k + 1]) if k + 1 < chain.size() else -1
		var p0 := _rest_global(b).origin
		var dir: Vector3 = (_rest_global(nxt).origin - p0) if nxt >= 0 else (p0 - _rest_global(skel.get_bone_parent(b)).origin)
		if dir.length() < 1e-5: continue
		var axis_g: Vector3 = dir.normalized().cross(wdir)
		if axis_g.length() < 1e-4: continue
		out.append([b, (_rest_global(b).basis.orthonormalized().inverse() * axis_g).normalized(), deg_to_rad(FINGER_ANG[chain[k]]), k])
	return out
## skeleton-space segments [[a, b] …] of a finger curled to c with these axes: proximal→intermediate, intermediate→distal, distal→tip
func _finger_segs(side: String, f: String, axes: Array, c: float) -> Array:
	var bs := [skel.find_bone(side + f + "Proximal"), skel.find_bone(side + f + "Intermediate"), skel.find_bone(side + f + "Distal")]
	if bs.has(-1): return []
	var cur := {}
	for e in axes: cur[e[0]] = _fk_local(e[0], e[1], e[2] * c)
	var gg := {}; var pts := []
	for b in bs:
		var par := skel.get_bone_parent(b)
		var gp: Transform3D = gg[par] if gg.has(par) else _rest_global(par)
		gg[b] = gp * (cur[b] if cur.has(b) else skel.get_bone_rest(b))
		pts.append((gg[b] as Transform3D).origin)
	pts.append(pts[2] + (pts[2] - pts[1]) * 0.75)
	return [[pts[0], pts[1]], [pts[1], pts[2]], [pts[2], pts[3]]]
static func _segseg_dist(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1; var d2 := q2 - p2; var r := p1 - p2
	var a := d1.dot(d1); var e := d2.dot(d2); var f := d2.dot(r)
	var s := 0.0; var t := 0.0
	if a < 1e-12 and e < 1e-12: return r.length()
	if a < 1e-12: t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e < 1e-12: s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2); var den := a * e - b * b
			s = clampf((b * f - c * e) / den, 0.0, 1.0) if den > 1e-12 else 0.0
			t = (b * s + f) / e
			if t < 0.0: t = 0.0; s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0: t = 1.0; s = clampf((b - c) / a, 0.0, 1.0)
	return (p1 + d1 * s).distance_to(p2 + d2 * t)
## the closest the two curled fingers' middle + distal phalanges (and tips) come, over curl 0.5 / 0.75 / 1
func _pair_clear(side: String, fa: String, xa: Array, fb: String, xb: Array) -> float:
	var mn := INF
	for c in [0.5, 0.75, 1.0]:
		var sa := _finger_segs(side, fa, xa, c); var sb := _finger_segs(side, fb, xb, c)
		if sa.is_empty() or sb.is_empty(): return INF
		for i in [1, 2]:
			for j in [1, 2]: mn = minf(mn, _segseg_dist(sa[i][0], sa[i][1], sb[j][0], sb[j][1]))
	return mn
func _fit_converge(side: String, pn: Vector3, tl: Vector3) -> Dictionary:
	var deg := {}
	for f in ["Index", "Middle", "Ring", "Little"]: deg[f] = float(FINGER_CONVERGE.get(f, 0.0)) if converge_on else 0.0
	if not converge_on or tl.length() < 1e-4: return deg
	var ax := func(f: String, d: float) -> Array: return _finger_axes(side, f, converge_dir(pn, tl, f, d))
	for pr in [["Index", "Middle"], ["Ring", "Middle"], ["Little", "Ring"]]:
		var f: String = pr[0]; var nb: String = pr[1]
		var full: float = deg[f]
		if full <= 0.0: continue
		var kf := skel.find_bone(side + f + "Proximal"); var kn := skel.find_bone(side + nb + "Proximal")
		if kf < 0 or kn < 0: continue
		var gap := _rest_global(kf).origin.distance_to(_rest_global(kn).origin)
		var xn: Array = ax.call(nb, deg[nb])
		var need := minf(CONVERGE_CLEAR * gap, _pair_clear(side, f, ax.call(f, 0.0), nb, ax.call(nb, 0.0)))
		var k := 1.0
		while k > 0.0 and _pair_clear(side, f, ax.call(f, full * k), nb, xn) < need: k -= 0.05
		deg[f] = full * maxf(k, 0.0)
	return deg

func _find_fingers() -> void:
	_fingers.clear()
	for side in ["Left", "Right"]:
		var pf := _palm_frame(side)
		var pn: Vector3 = pf[0] if not pf.is_empty() else Vector3.DOWN
		var tl: Vector3 = pf[1] if not pf.is_empty() else Vector3.ZERO
		var cdeg := _fit_converge(side, pn, tl)
		converge_deg[0 if side == "Left" else 1] = cdeg
		for f in ["Index", "Middle", "Ring", "Little"]:
			var wdir: Vector3 = converge_dir(pn, tl, f, float(cdeg.get(f, 0.0)))   # (7A) flex toward the middle, not straight down the fan
			var chain := ["Proximal", "Intermediate", "Distal"]
			for k in chain.size():
				var b := skel.find_bone(side + f + chain[k])
				if b < 0: continue
				var nxt := skel.find_bone(side + f + chain[k + 1]) if k + 1 < chain.size() else -1
				var p0 := _rest_global(b).origin
				var dir: Vector3 = (_rest_global(nxt).origin - p0) if nxt >= 0 else (p0 - _rest_global(skel.get_bone_parent(b)).origin)
				if dir.length() < 1e-5: continue
				var axis_g: Vector3 = dir.normalized().cross(wdir)
				if axis_g.length() < 1e-4: continue
				var axis_l: Vector3 = (_rest_global(b).basis.orthonormalized().inverse() * axis_g).normalized()
				_fingers.append([b, skel.get_bone_rest(b).basis.get_rotation_quaternion(), axis_l, deg_to_rad(FINGER_ANG[chain[k]]), 0 if side == "Left" else 1,
					1 if f == "Index" else 0, ["Thumb", "Index", "Middle", "Ring", "Little"].find(f), k])   # [7] joint 0 prox / 1 mid / 2 distal
		var key: String = avatar_id + "/" + side if not (AvatarBodyList.is_private(avatar_id) or AvatarShare.is_shared(avatar_id)) else ""
		var th: Array = _thumb_cache[key] if key != "" and _thumb_cache.has(key) else _fit_thumb(side, pf)
		if key != "": _thumb_cache[key] = th
		for ti in th.size():                          # [7] the thumb's joint from its TIP end (base → 0…2, a missing CMC drops the base)
			var e: Array = th[ti]
			_fingers.append([e[0], skel.get_bone_rest(e[0]).basis.get_rotation_quaternion(), e[1], e[2], 0 if side == "Left" else 1, 2, 0, 3 - th.size() + ti])
		_thumb_up[0 if side == "Left" else 1] = _fit_thumb_up(side, pf)

## (headsetfix1-1106) THUMBS-UP: Zeke deploy 1 "thumbs-up renders as a plain FIST", "the thumb shape looks weird". The
## ThumbsUp gesture's preset only UNcurled the thumb (curl 0 = the rig's REST thumb, which lies forward along the index —
## next to a fist it reads as a fist). A real thumbs-up EXTENDS the thumb at its base (CMC) so it points along the hand's
## radial axis, away from the curled fingers. Per hand: [base bone, its local rotation pointing the thumb there], from rest.
var _thumb_up := [[], []]
const THUMB_UP_PALM := 0.12                ## palm-side lean of the thumbs-up thumb (≈ +7°); negative leaned it to the back
func _fit_thumb_up(side: String, pf: Array) -> Array:
	var b0 := skel.find_bone(side + "ThumbMetacarpal"); var bt := skel.find_bone(side + "ThumbDistal")
	if b0 < 0: b0 = skel.find_bone(side + "ThumbProximal")
	var hd := skel.find_bone(side + "Hand"); var mp := skel.find_bone(side + "MiddleProximal")
	if b0 < 0 or bt < 0 or hd < 0 or mp < 0 or pf.is_empty(): return []
	var pn: Vector3 = pf[0]; var to_little: Vector3 = pf[1]
	var fdir := (_rest_global(mp).origin - _rest_global(hd).origin).normalized()
	# (fingers6a-1114, DK-48; Zeke 11-08 20:58 "thumbs-up THUMB angles to the RIGHT (sideways) — anatomically impossible")
	# was −pn·0.15 = a 9° lean toward the BACK of the hand (measured on all 11 avatars, both hands: avatar_thumb_unit T3) —
	# the right hand's back faces right in a thumbs-up. A real thumb rises from the palm side of the index metacarpal and
	# rests on the curled index ⇒ a small lean toward the PALM (+pn).
	var want := (-to_little * 0.9 + pn * THUMB_UP_PALM + fdir * 0.2).normalized()   # radial, a little toward the palm + forward
	var have := (_rest_global(bt).origin - _rest_global(b0).origin)
	if have.length() < 1e-5: return []
	var qg := Quaternion(have.normalized(), want)
	var par := skel.get_bone_parent(b0)
	var Pg := _rest_global(par).basis.orthonormalized().get_rotation_quaternion() if par >= 0 else Quaternion()
	return [b0, (Pg.inverse() * qg * Pg) * skel.get_bone_rest(b0).basis.get_rotation_quaternion()]

## local pose of finger bone b curled to (axis_l, ang) — as _pose_fingers sets it — and the skeleton-space chain to it
func _fk_local(b: int, axis_l: Vector3, ang: float) -> Transform3D:
	var r := skel.get_bone_rest(b)
	return Transform3D(Basis(r.basis.get_rotation_quaternion() * Quaternion(axis_l, ang)).scaled_local(r.basis.get_scale()), r.origin)

## the thumb's three joints for this hand: [[bone, axis_local, max_angle] ×3]. MCP + IP flex toward the little finger; the
## CMC rotation (flexion across the palm + abduction out of it + pronation about its own axis) and the MCP/IP amounts are
## searched so that, with the fingers fully curled too, the thumb tip ends 1.6 cm from the index/middle middle phalanx,
## not inside those fingers and not through the palm. Rigs without thumb bones: [].
func _fit_thumb(side: String, pf: Array) -> Array:
	var tb := [skel.find_bone(side + "ThumbMetacarpal"), skel.find_bone(side + "ThumbProximal"), skel.find_bone(side + "ThumbDistal")]
	if tb[1] < 0 or tb[2] < 0 or pf.is_empty(): return []
	var pn: Vector3 = pf[0]; var lt: Vector3 = pf[1]
	var hd := skel.find_bone(side + "Hand")
	var G0 := _rest_global(hd)
	# the fully curled index + middle, in skeleton space (rest hand)
	var segs := []
	var curled := {}
	for fd in _fingers:
		if fd[4] == (0 if side == "Left" else 1): curled[fd[0]] = _fk_local(fd[0], fd[2], fd[3])
	for f in ["Index", "Middle"]:
		var g := G0
		var pts := []
		var chain := [skel.find_bone(side + f + "Proximal"), skel.find_bone(side + f + "Intermediate"), skel.find_bone(side + f + "Distal")]
		if chain.has(-1): continue
		var gg := {}
		for b in chain:
			var par := skel.get_bone_parent(b)
			var gp: Transform3D = gg[par] if gg.has(par) else _rest_global(par)
			gg[b] = gp * (curled[b] if curled.has(b) else skel.get_bone_rest(b))
			pts.append(gg[b].origin)
		pts.append(pts[2] + (pts[2] - pts[1]) * 0.75)
		segs.append([pts[0], pts[1], pts[2], pts[3]])      # proximal, intermediate, distal joints + the tip
	if segs.is_empty(): return []
	# rest directions of the thumb bones → their flexion axes (toward the little finger)
	var dirs := []
	for k in 3:
		var b: int = tb[k]
		if b < 0: dirs.append(Vector3.ZERO); continue
		var nxt: int = tb[k + 1] if k < 2 else -1
		var p0 := _rest_global(b).origin
		var d: Vector3 = (_rest_global(nxt).origin - p0) if nxt >= 0 else (p0 - _rest_global(skel.get_bone_parent(b)).origin)
		dirs.append(d.normalized())
	var ax_l := func(k: int, axis_g: Vector3) -> Vector3: return (_rest_global(tb[k]).basis.orthonormalized().inverse() * axis_g).normalized()
	var flex_g := func(k: int) -> Vector3: return (dirs[k] as Vector3).cross(lt).normalized()
	var t0: Vector3 = dirs[0] if tb[0] >= 0 else dirs[1]
	var seg_d := func(p: Vector3, a: Vector3, b: Vector3) -> float:
		var ab := b - a
		return p.distance_to(a + ab * clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0))
	var tip_for := func(qc: Quaternion, am: float, ai: float) -> Vector3:
		var gm: Transform3D
		if tb[0] >= 0:
			var rr := skel.get_bone_rest(tb[0])
			# qc is a SKELETON-space rotation of the metacarpal; in its local frame: R_l = B⁻¹ qc B
			var B := _rest_global(tb[0]).basis.orthonormalized().get_rotation_quaternion()
			gm = _rest_global(skel.get_bone_parent(tb[0])) * Transform3D(Basis(rr.basis.get_rotation_quaternion() * (B.inverse() * qc * B)).scaled_local(rr.basis.get_scale()), rr.origin)
		var g1: Transform3D = (gm if tb[0] >= 0 else _rest_global(skel.get_bone_parent(tb[1]))) * _fk_local(tb[1], ax_l.call(1, flex_g.call(1)), am)
		var g2: Transform3D = g1 * _fk_local(tb[2], ax_l.call(2, flex_g.call(2)), ai)
		return g2.origin + (g2.origin - g1.origin) * 0.75
	var mcp: Vector3 = _rest_global(skel.find_bone(side + "IndexProximal")).origin
	var open_d: float = (tip_for.call(Quaternion(), 0.0, 0.0) as Vector3).distance_to(mcp)
	var scl: float = (_rest_global(skel.find_bone(side + "MiddleProximal")).origin - G0.origin).length() / 0.095   # hand size vs an adult's
	var has_cmc: bool = tb[0] >= 0
	var qc_of := func(p: Array) -> Quaternion:
		var axc := (cos(deg_to_rad(p[0])) * (flex_g.call(0) as Vector3) + sin(deg_to_rad(p[0])) * t0.cross(pn).normalized()).normalized()
		return Quaternion(axc, deg_to_rad(p[1])) * Quaternion(t0, deg_to_rad(p[2]))
	var cost := func(p: Array) -> float:
		var tip: Vector3 = tip_for.call(qc_of.call(p), deg_to_rad(p[3]), deg_to_rad(p[4]))
		var d_ph := INF; var d_in := INF
		for sg in segs:
			d_ph = minf(d_ph, seg_d.call(tip, sg[1], sg[2]))
			for j in 3: d_in = minf(d_in, seg_d.call(tip, sg[j], sg[j + 1]))
		var palmar := (tip - G0.origin).dot(pn)
		# on the middle phalanx (1.6 cm: pad on finger), not inside a finger, not through the palm, nearer the index knuckle
		# than the open thumb (wrapping onto the fingers, not past them); a little preference for small angles
		return absf(d_ph - 0.016 * scl) * 10.0 + maxf(0.010 * scl - d_in, 0.0) * 40.0 + maxf(-palmar - 0.005, 0.0) * 40.0 \
			+ maxf(tip.distance_to(mcp) - (open_d - 0.008 * scl), 0.0) * 20.0 + 0.002 * (p[1] + absf(p[2]) + p[3] + p[4]) / 100.0
	var lo := [-40.0, 0.0, -90.0, 0.0, 0.0]; var hi := [100.0, 70.0, 90.0, THUMB_MCP_MAX, THUMB_IP_MAX]
	if not has_cmc: lo[1] = 0.0; hi[1] = 0.0; lo[2] = 0.0; hi[2] = 0.0
	var bp := [0.0, 0.0, 0.0, 0.0, 0.0]; var best := INF
	for beta in [0.0, 30.0, 60.0, 90.0]:                 # coarse grid…
		for ac in ([0.0, 20.0, 40.0, 60.0] if has_cmc else [0.0]):
			for gam in ([-75.0, -40.0, 0.0, 40.0, 75.0] if has_cmc else [0.0]):
				for am in [0.0, 25.0, THUMB_MCP_MAX]:
					for ai in [20.0, 50.0, THUMB_IP_MAX]:
						var p := [beta, ac, gam, am, ai]
						var c: float = cost.call(p)
						if c < best: best = c; bp = p
	for step in [12.0, 6.0, 3.0, 1.5]:                  # …then a coordinate search around the best
		for it in 3:
			var moved := false
			for k in 5:
				for sgn in [-1.0, 1.0]:
					var p: Array = bp.duplicate(); p[k] = clampf(p[k] + sgn * step, lo[k], hi[k])
					var c: float = cost.call(p)
					if c < best - 1e-7: best = c; bp = p; moved = true
			if not moved: break
	bp = [qc_of.call(bp), deg_to_rad(bp[3]), deg_to_rad(bp[4])]
	var out := []
	if tb[0] >= 0:
		var B := _rest_global(tb[0]).basis.orthonormalized().get_rotation_quaternion()
		var ql: Quaternion = (B.inverse() * (bp[0] as Quaternion) * B).normalized()
		if ql.w < 0.0: ql = -ql                         # (the short way: _pose_fingers scales the angle by the curl)
		var ang := ql.get_angle()
		if ang > 1e-4: out.append([tb[0], ql.get_axis().normalized(), ang])
	out.append([tb[1], ax_l.call(1, flex_g.call(1)), bp[1]])
	out.append([tb[2], ax_l.call(2, flex_g.call(2)), bp[2]])
	return out

## (holdposes-1114) per hand: blend toward the held pose on a grab (blend_in_s), back to the live curl on release (blend_out_s);
## a switch straight from one held pose to another (hand-to-hand, regrip) blends out then in
func _step_hold(dt: float) -> void:
	for h in 2:
		var want: String = str(hold[h]) if HOLD_POSES and HoldPoses.has(str(hold[h])) else ""
		if want != "" and (_hpose[h] == "" or _hw[h] <= 0.0): _hpose[h] = want
		if want != "" and want == _hpose[h]:
			_hw[h] = move_toward(_hw[h], 1.0, dt / maxf(HoldPoses.blend_in_s(), 1e-3))
		else:
			_hw[h] = move_toward(_hw[h], 0.0, dt / maxf(HoldPoses.blend_out_s(), 1e-3))
			if _hw[h] <= 0.0: _hpose[h] = want
		if _hw[h] > 0.0:                              # the 5 fingers' joints ONCE per hand per frame (not per bone: 15 → 5 lookups)
			var tr: float = curl.y if h == 0 else curl.w
			for f in 5: _hj[h][f] = HoldPoses.joints(_hpose[h], f, 1.0, tr)

## (fingers6a-1114) the eased curl each _fingers entry was last DRAWN at (same order); rebuilt when the finger list changes
static var FINGER_EASE := OS.get_environment("IRIS_FINGER_EASE") != "0"   ## A/B: =0 ⇒ fingers snap to the target (old)
var _fcur := PackedFloat32Array()
var _fcur_ok := false
var _fi := 0
func _pose_fingers() -> void:
	var dt := get_process_delta_time()
	if _fcur.size() != _fingers.size(): _fcur.resize(_fingers.size()); _fcur_ok = false
	_fi = 0
	for h in 2: _gw[h] = move_toward(_gw[h], 1.0 if int(gesture[h]) > 0 else 0.0, dt / 0.08)   # blend over 80 ms
	_step_hold(dt)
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
		var hw: float = _hw[fd[4]]
		if hw > 0.0 and fd.size() > 7:                # (holdposes-1114) the held object's shape, each finger stopped at its surface
			# grip input 1: a hold IS a squeeze (the pickup lets go below grip 0.6 = finger curl 0.68, past every pose's surface
			# key) — and a remote's grip byte carries the object's legacy shape number, not the squeeze. The index stays live.
			c = lerpf(c, (_hj[fd[4]][int(fd[6])] as Vector3)[int(fd[7])], hw)
		c = clampf(c, 0.0, 1.0)
		if FINGER_EASE:                               # (fingers6a-1114) BONELAB: every drawn finger eases ≈ 50 ms — no popping
			var k: int = _fi
			c = FingerMap.ease(_fcur[k], c, dt) if _fcur_ok else c
			_fcur[k] = c
		_fi += 1
		skel.set_bone_pose_rotation(fd[0], fd[1] * Quaternion(fd[2], fd[3] * c))
	_fcur_ok = true
	_point_index()
	for h in 2:                                       # (headsetfix1-1106) ThumbsUp: the thumb's base extends it upward
		var tu: Array = _thumb_up[h]
		if tu.is_empty() or not THUMBS_UP: continue
		var w: float = (_gw[h] if int(gesture[h]) == 7 else 0.0) * (1.0 - _hw[h])   # (holdposes-1114) not while holding
		if w > 0.0: skel.set_bone_pose_rotation(tu[0], skel.get_bone_pose_rotation(tu[0]).slerp(tu[1], w))

## (grabfix-1108, Zeke 11-08 spec) THE WEB-SHOOTER: the web leaves from the UNDERSIDE (palm side) of the WRIST of the hand I
## SEE and goes along its MIDDLE-FINGER line (wrist → middle knuckle = the forearm axis). [origin, dir] or [] (no body yet).
const WEB_UNDER_M := 0.022                ## wrist centre → its palm-side skin (an adult wrist is ~4–5 cm thick)
func web_muzzle(i: int) -> Array:
	var x = _web_xf[i]
	if not (x is Transform3D): return []
	var b: Basis = (x as Transform3D).basis
	var dir: Vector3 = (b * Vector3.FORWARD).normalized()
	var out_palm: Vector3 = (b.x if i == 0 else -b.x).normalized()
	return [(x as Transform3D).origin + out_palm * WEB_UNDER_M * _scale, dir]

## (grabfix-1108) POINTING without turning the hand: the hand bone carries PALM_TILT (R_x(−a) in the palm frame P), so a
## straight index sits a° off the controller's −Z. Undo it on the INDEX only: world Q = P·R_x(+a·w)·P⁻¹ about the knuckle;
## in the hand bone's frame Hw = P·R_x(−a)·H that is Hw⁻¹·Q·Hw = H⁻¹·R_x(a·w)·H (rotations about one axis commute) — a
## constant per hand, pre-multiplied on IndexProximal's local rotation (its children follow).
func _point_index() -> void:
	if POINT_HAND or not POINT_UNTILT: return
	for h in 2:
		var side := "L" if h == 0 else "R"
		if _index_prox[h] == -2:                     # (only a bone _pose_fingers re-sets every frame — else the turn would pile up)
			var b := skel.find_bone(("Left" if h == 0 else "Right") + "IndexProximal")
			_index_prox[h] = b if _fingers.any(func(fd): return int(fd[0]) == b) else -1
		var w: float = _point_w[h]
		if _index_prox[h] < 0 or w <= 0.0 or not _hand_off.has(side): continue
		var H: Basis = (_hand_off[side] as Basis).orthonormalized()
		var c := Quaternion(H.inverse() * Basis(Vector3.RIGHT, deg_to_rad(PALM_TILT * w)) * H)
		skel.set_bone_pose_rotation(_index_prox[h], (c * skel.get_bone_pose_rotation(_index_prox[h])).normalized())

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
	# (armik2-1106) against the VIRTUALLY STRAIGHTENED rest forearm — the reference arm_ik bends from. A bent-elbow rest
	# (the Bee: 31° about a non-hinge axis) leaves the anatomical hinge (upper arm × forward) 24° off perpendicular to the
	# REST forearm, so swing-twist about the rest forearm read a pure hinge bend as roll: 2·atan(0.41·tan(θ/2)) = 82° at
	# θ = 130° — the Bee's "elbow-skin twist 96–117°" was that, not skin twist. Straight rigs: straighten = identity.
	var arm_r: Vector3 = (rl.origin - ru.origin).normalized(); var fore_r: Vector3 = (rh.origin - rl.origin).normalized()
	var rl_b := rl.basis.orthonormalized()
	if fore_r.angle_to(arm_r) > 1e-4: rl_b = Basis(Quaternion(fore_r, arm_r)) * rl_b
	var de := Quaternion((ru.basis.orthonormalized().inverse() * rl_b).inverse() * (gu.basis.orthonormalized().inverse() * gl.basis.orthonormalized()))
	var st := _swing_twist(de)
	var sw: Quaternion = st[0]
	out["forearm_roll"] = rad_to_deg(st[1])
	out["elbow_flex"] = rad_to_deg(gu.basis.y.normalized().angle_to(gl.basis.y.normalized()))
	# anatomical hinge in the forearm's rest frame (skeleton space: body forward = model forward)
	var fwd_s: Vector3 = (skel.global_transform.basis.orthonormalized().inverse() * (global_transform.basis * Vector3.FORWARD)).normalized()
	var arm_s: Vector3 = (rl.origin - ru.origin).normalized()
	var hinge_s: Vector3 = arm_s.cross(fwd_s).normalized()
	# (avatarfix-1104) GEOMETRIC: the plane the elbow is bent in vs the anatomical hinge the upper arm carries. It was the
	# swing axis of the elbow's rotation RELATIVE TO REST, which can't be right on a rig whose rest elbow is already bent about
	# another axis (the Bee: 31°) — identical on straight T-pose arms
	if out["elbow_flex"] > 20.0:
		var bend_n: Vector3 = (gl.origin - gu.origin).cross(gh.origin - gl.origin)
		var carried: Vector3 = gu.basis.orthonormalized() * (ru.basis.orthonormalized().inverse() * hinge_s)
		out["elbow_hinge_err"] = rad_to_deg(bend_n.angle_to(carried)) if bend_n.length() > 1e-8 else 0.0
		if out["elbow_hinge_err"] > 90.0: out["elbow_hinge_err"] = 180.0 - out["elbow_hinge_err"]
	else:
		out["elbow_hinge_err"] = 0.0
	# wrist: hand vs forearm, relative to rest
	var dw := Quaternion((rl.basis.orthonormalized().inverse() * rh.basis.orthonormalized()).inverse() * (gl.basis.orthonormalized().inverse() * gh.basis.orthonormalized()))
	# flex/deviation/twist on the hand's MEASURED palm frame (avatarfix-1104; was palm normal = −Y, thumb = forward, fingers =
	# the bone's +Y — the T-pose assumption, 7–14° off on anna/base_male/kyle/shino); rigs without fingers keep it
	var to_world := rh.basis.orthonormalized()                     # hand rest local → skeleton
	# (armik2-1106) fingerless: the fingers are the rest forearm's direction (as _calibrate_hands + arm_ik read them)
	var palm_s := Vector3.DOWN; var thumb_s := fwd_s; var fing_rest := (to_world.inverse() * fore_r).normalized()
	var pf := _palm_frame(pre)
	var mp := skel.find_bone(pre + "MiddleProximal")
	if not pf.is_empty() and mp >= 0:
		fing_rest = (to_world.inverse() * (_rest_global(mp).origin - rh.origin)).normalized()
		palm_s = pf[0]; thumb_s = -(pf[1] as Vector3)
	else:                       # (armik2-1106) fingerless: the humanoid hand convention (palm = hand +Z) — arm_ik.setup
		palm_s = to_world * Vector3.BACK; palm_s = (palm_s - fore_r * palm_s.dot(fore_r)).normalized()
		thumb_s = fore_r.cross(palm_s) if pre == "Right" else palm_s.cross(fore_r)
	var qv := Vector3(dw.x, dw.y, dw.z)
	var twq := Quaternion(fing_rest.x * qv.dot(fing_rest), fing_rest.y * qv.dot(fing_rest), fing_rest.z * qv.dot(fing_rest), dw.w)
	twq = twq.normalized() if twq.length() > 1e-6 else Quaternion()
	out["wrist_twist"] = rad_to_deg(wrapf(2.0 * atan2(qv.dot(fing_rest), dw.w), -PI, PI))
	# (armik2-1106) on the RADIUS' frame (the wrist's axes ride on the radius, which carries all the pronation; the forearm
	# bone only FOREARM_SHARE of it): the hand's swing with the residual wrist twist undone — arm_ik._wrist_angles
	var fing_now: Vector3 = twq.inverse() * (dw * fing_rest)
	var f := (to_world * fing_now).normalized(); var f0 := (to_world * fing_rest).normalized()
	# (armik2-1106) the palm frame must be ORTHONORMAL to the rest fingers: on a fingerless rig palm = skeleton DOWN, and the
	# Bee's A-pose hand points 55° down ⇒ an unbent wrist read 59° "flexion" (wrist_bend 3°); the thumb axis (= across the
	# knuckles / body forward) can lean along the fingers too ⇒ a rest-offset in deviation
	palm_s = (palm_s - f0 * palm_s.dot(f0)).normalized()
	thumb_s = thumb_s - f0 * thumb_s.dot(f0); thumb_s = (thumb_s - palm_s * thumb_s.dot(palm_s)).normalized()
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
	if floor_pose != "":                                              # (d7a-legs-1115) kneel / sit / lie: the pose sets the hips; the
		dh = Vector3(d.x, 0, d.z).limit_length(0.35 if floor_pose == "lie" else 0.15)   # slide only fine-tunes (never under the floor)
		var hy: float = (skel.global_transform * skel.get_bone_global_pose(_bone["Hips"]).origin).y - global_position.y
		var dvf: float = clampf(d.y, -0.15, 0.15); dvf = clampf(dvf, _floor_hips_min - hy, maxf(_floor_hips_max - hy, _floor_hips_min - hy))
		var dsf := skel.global_transform.basis.inverse() * (dh + Vector3(0, dvf, 0))
		skel.set_bone_pose_position(_bone["Hips"], skel.get_bone_pose_position(_bone["Hips"]) + _to_bone_parent(_bone["Hips"], dsf))
		return
	var stand_room: float = (_rest_hips * _scale) - (skel.global_transform * skel.get_bone_global_pose(_bone["Hips"]).origin).y + global_position.y
	stand_room -= _walk_drop if _lp_on else 0.0                        # (d7a-legs-1115) a walking hip dip stays dipped
	var dv: float = clamp(d.y, -0.12, maxf(stand_room, 0.0))         # never lift the hips above standing (feet would float)
	# (armik2-1106) LOOKING UP while standing: the avatar's eyes swing UP about its neck pivot (higher than a real head's,
	# which turns mostly at the skull's base), and pulling them back down put 12–35° into the knees (the take: standing
	# frames with the head pitched up had the most knee). Standing, the eyes may sit up to STAND_LOCK above the headset
	# (on top of the knee lock: a real head rises a little looking up too, ~2–3 cm about the skull's base — the avatar's
	# lower pivot overshoots it; sharing one 3 cm band with the lock left ~0 for it on the Bee), blending out as the hips go
	# a lock below standing
	if SPINE_FIRST and dv < 0.0 and not fbt.has("waist"):
		var band := STAND_LOCK * clampf(1.0 - maxf(stand_room, 0.0) / STAND_LOCK, 0.0, 1.0)
		dv = minf(dv + band, 0.0)
	if not fbt.has("waist"):                                          # …nor push them below the squat's fold (_hips_floor)
		dv = maxf(dv, minf(_hips_floor() - ((skel.global_transform * skel.get_bone_global_pose(_bone["Hips"]).origin).y - global_position.y), 0.0))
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
		if mid < 0:                 # (armik2-1106) fingerless: its palm is the humanoid hand's +Z (the Bee's faces FORWARD at
			# rest — the anatomical position); "palm = down" mapped a palm-down controller onto a mitt turned 90° (arm_ik.setup)
			var pz: Vector3 = hw.basis.orthonormalized() * Vector3.BACK
			x = pz if side == "L" else -pz
		x = (x - z * x.dot(z)).normalized()
		var grip := Basis(x, z.cross(x), z)
		var hb := hw.basis.orthonormalized()
		_hand_off[side] = grip.inverse() * hb
		var palm_w := (hw.origin + mid_w) * 0.5 + Vector3.DOWN * 0.012 * _scale
		_palm_local[side] = hb.inverse() * (palm_w - hw.origin)
		var sh: Vector3 = (g * _rest_global(_bone[pre + "UpperArm"])).origin
		var el: Vector3 = (g * _rest_global(_bone[pre + "LowerArm"])).origin
		_shoulder_local[side] = global_transform.affine_inverse() * sh + Vector3(0, _stand_lift * _scale, 0)   # (at STANDING height)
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
	ff.legs = [[skel.find_bone("LeftUpperLeg"), _bone["LeftLowerLeg"], skel.find_bone("LeftToes")],
		[skel.find_bone("RightUpperLeg"), _bone["RightLowerLeg"], skel.find_bone("RightToes")]]
	ff.no_toe_in = KNEE_OVER_TOES
	ff.toe_dir = _toe_dir.duplicate() if TOE_DIR_FIX else []
	ff.hinge = (skel.global_transform.basis.orthonormalized().inverse() * (global_transform.basis.orthonormalized() * Vector3.RIGHT)).normalized()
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

## ---------- (d7a-legs-1115) LEGS WITHOUT TRACKERS: footstep planner + pose by head height ----------
## Spec: research/deploy7_body_tracking_plan_2026-11-14.md §9.4 (planner) + §9.1 (poses); Zeke D7 answer 7 + 11-14 22:14 in VR.
## A/B: IRIS_LEG_PLANNER=0 ⇒ the feet glued to the body as before · IRIS_FLOOR_POSES=0 ⇒ no kneel/sit/lie (crouch only).
static var LEG_PLANNER := OS.get_environment("IRIS_LEG_PLANNER") != "0"
static var FLOOR_POSES := OS.get_environment("IRIS_FLOOR_POSES") != "0"
var _lp := LegPlanner.new()
var _lp_on := false                     ## the planner owned the feet this frame
var _lp_prev = null                     ## last frame's anchor (Transform3D) — the body under the head, WITHOUT the crouch's feet_back
var _lp_fb := 0.0                       ## last frame's feet_back
var _picker := PosePicker.new()
var floor_pose := ""                    ## "" (standing / crouch) · "kneel" · "sit" · "lie"
var legs := {}                          ## tests/debug: this frame's planner + pose numbers
var calib := {}                         ## the D7A calibration (PosePicker.calib()) — my own body reads it; remotes use the defaults
var _calib_t := 99.0
var _floor_hips_min := 0.0              ## this floor pose's lowest hips (m above the floor)
var _floor_hips_max := 99.0             ## …and highest (kneel: thigh vertical, knees on the floor — never float the knees)
var _walk_drop := 0.0                   ## this frame's walking hip dip (m), see drive()

## the heel lift (rad, ≤ HEEL_MAX) that raises this foot's ankle by `rise` about the toes
func _heel_for_rise(i: int, rise: float) -> float:
	var lo := 0.0; var hi := deg_to_rad(HEEL_MAX)
	var v: Vector2 = _toe_v[i] * _scale
	if v.x * sin(hi) + v.y * (1.0 - cos(hi)) <= rise: return hi
	for it in 14:
		var m := 0.5 * (lo + hi)
		if v.x * sin(m) + v.y * (1.0 - cos(m)) < rise: lo = m
		else: hi = m
	return hi

func _plan_legs(anchor: Transform3D, fb: float, delta: float) -> void:
	_lp_on = LEG_PLANNER and ready_ok and not airborne and floor_pose == "" and seat == null
	if not _lp_on or _lp_prev == null:
		_lp.reset(); _lp_prev = anchor if _lp_on else null; _lp_fb = fb; _lp.leg = leg_length(); return
	_lp.leg = leg_length()
	var drift := []
	for i in 2:
		var loc := Vector3(_foot_x[i] * _scale, 0.0, -_hip_dz * _scale + _lp_fb)      # last frame's home, at last frame's feet_back
		drift.append(anchor * loc - (_lp_prev as Transform3D) * loc)
	_lp.update(drift, delta)
	_lp_prev = anchor; _lp_fb = fb

## the pose by head height (pose_picker.gd): true = a floor pose (kneel / sit / lie) drives the body this frame
func _pick_floor_pose(head: Transform3D, left: Transform3D, right: Transform3D, eye_h: float, delta: float) -> bool:
	if not FLOOR_POSES or fbt.has("waist") or fbt.has("chest") or seat != null:
		floor_pose = ""; _picker.pose = "stand"; return false
	if is_self:
		_calib_t += delta
		if _calib_t > 2.0: _calib_t = 0.0; calib = PosePicker.calib()
	var fr := PosePicker.fractions(calib, eye_height())
	var hf := -head.basis.z.normalized()
	var pitch := rad_to_deg(asin(clampf(hf.y, -1.0, 1.0)))
	# (lying on the back the headset looks UP — that's not "looking down at the floor"; the picker's pitch test is for kneel only)
	var hands := ((left.origin.y + right.origin.y) * 0.5 - (head.origin.y - eye_h)) / maxf(eye_height(), 0.3)
	var p := _picker.pick(eye_h / maxf(eye_height(), 0.3), pitch, hands, fr, delta)
	var was := floor_pose
	floor_pose = p if p in ["kneel", "sit", "lie"] else ""
	if floor_pose != was:
		_crouch_key = -1.0; _lp_prev = null
		if was == "lie":                                       # the pelvis tilt goes back to rest
			var hb: int = _bone["Hips"]; skel.set_bone_pose_rotation(hb, skel.get_bone_rest(hb).basis.get_rotation_quaternion())
		var ff := skel.get_node_or_null("FootFlat")
		if ff and floor_pose == "": ff.pitch = [0.0, 0.0]
	return floor_pose != ""

## the calibrated crouch depth (D7A crouch_eye_m) for the crouch model, else CROUCH_FULL
func _crouch_full() -> float:
	if calib.is_empty() or not is_self: return CROUCH_FULL
	var fr := PosePicker.fractions(calib, eye_height())
	return 1.0 - float(fr["crouch"]) if "crouch" in (fr["calibrated"] as Array) else CROUCH_FULL

## KNEEL (both knees on the floor, trunk upright, shins back, toes back) · SIT on the floor cross-legged (hips on the floor, the
## trunk leans to reach the headset, feet crossed in front, knees out) · LIE on the back (pelvis + trunk tipped back flat, legs
## out along the floor, toes up). The head + hands stay tracked; _eyes_on_headset fine-tunes the hips.
func _drive_floor_pose(head: Transform3D, left: Transform3D, right: Transform3D, floor_y: float, eye_h: float, body: Basis, delta: float) -> void:
	_splay = 0.0; _pole_splay = [0.0, 0.0]; _crouch_key = -1.0; _heel_plan = 0.0; _folded = false; _floor_extra = 0.0; _heel = [0.0, 0.0]
	_lp.reset(); _lp_on = false
	var s := _scale; var T := _thigh * s; var Sh := _shin * s; var hd := _hip_drop * s; var hz := _hip_dz * s
	var Lt := (_rest_eye - _rest_hips) * s; var Ll := _lean_len * s
	var hx := [_hip_x[0] * s, _hip_x[1] * s]; var fx := [_foot_x[0] * s, _foot_x[1] * s]
	var feet := [Vector3.ZERO, Vector3.ZERO]; var poles := [Vector3.ZERO, Vector3.ZERO]; var pitch := [0.0, 0.0]
	var hips_h := 0.0; var root := Vector3(head.origin.x, floor_y, head.origin.z)
	_floor_hips_max = 99.0
	var tilt := Basis()
	match floor_pose:
		"kneel":
			_lean = 0.0
			var kr := 0.055 * s
			hips_h = clampf(eye_h - Lt, hd + 0.10 * s, hd + T + kr)
			var hj := hips_h - hd
			var dz := sqrt(maxf(T * T - (hj - kr) * (hj - kr), 0.0))
			root += body * Vector3(0, 0, _eye_fwd * s)
			for i in 2:
				var kz := -dz - hz
				feet[i] = Vector3(fx[i], 0.05 * s, kz + sqrt(maxf(Sh * Sh - (kr - 0.05 * s) * (kr - 0.05 * s), 0.0)) * 0.97)
				poles[i] = Vector3(hx[i], kr, kz - 0.6)
				pitch[i] = deg_to_rad(160.0)
			_floor_hips_min = hd + 0.08 * s; _floor_hips_max = hd + T + kr + 0.01 * s
		"sit":
			hips_h = hd + 0.09 * s
			var drop := Lt - (eye_h - hips_h)
			_lean = acos(clampf(1.0 - maxf(drop, 0.0) / maxf(Ll, 0.05), -1.0, 1.0)) if drop > 0.0 else 0.0
			_lean = minf(_lean, deg_to_rad(60.0))
			root += body * Vector3(0, 0, _eye_fwd * s + Ll * sin(_lean))
			# legs crossed in front: each ankle under the OTHER knee (left in front of right), knees out to the sides
			feet[0] = Vector3(0.30 * T, 0.07 * s, -hz - 0.55 * T)
			feet[1] = Vector3(-0.30 * T, 0.07 * s, -hz - 0.75 * T)
			poles[0] = Vector3(hx[0] - 0.9, hips_h + 0.25, -hz - 0.4)
			poles[1] = Vector3(hx[1] + 0.9, hips_h + 0.25, -hz - 0.4)
			_floor_hips_min = hd + 0.05 * s
		"lie":
			# the body's long axis from the head: lying on the back the head's UP points away from the feet
			var f := -head.basis.y; f.y = 0.0
			if f.length() < 0.3: f = body * Vector3.FORWARD
			f = f.normalized()
			_yaw = atan2(-f.x, -f.z); body = Basis(Vector3.UP, _yaw)
			_lean = -deg_to_rad(88.0)
			tilt = Basis(body.x.normalized(), deg_to_rad(88.0))           # pelvis + trunk tipped back
			hips_h = 0.11 * s
			root += f * Lt
			for i in 2:
				feet[i] = Vector3(fx[i] * 1.2, 0.07 * s, -hd - 0.97 * (T + Sh))
				poles[i] = Vector3(hx[i], hips_h + 0.6, -hd - T)
				pitch[i] = deg_to_rad(-75.0)
			_floor_hips_min = 0.06 * s
	global_transform = Transform3D(body, root)
	var hips_world := global_transform * Vector3(0, hips_h, 0)
	var hips_skel := (skel.global_transform.affine_inverse() * hips_world)
	skel.set_bone_pose_position(_bone["Hips"], Vector3(_hips_rest.x, hips_skel.y, _hips_rest.z))
	var hb: int = _bone["Hips"]
	var S := skel.global_transform.basis.orthonormalized()
	var hpose := skel.get_bone_global_pose(hb)
	skel.set_bone_global_pose(hb, Transform3D(S.inverse() * tilt * (S * _rest_global(hb).basis.orthonormalized()), hpose.origin))
	_drive_upper(head, left, right, delta, hips_h)
	if floor_pose == "lie":            # elbows: up and out from the (lying) shoulders — the standing pole points into the floor
		for sd in [["L", "LeftUpperArm", -1.0], ["R", "RightUpperArm", 1.0]]:
			var ub := skel.find_bone(sd[1])
			if ub < 0 or not _upper_len.has(sd[0]): continue
			var shw: Vector3 = skel.global_transform * skel.get_bone_global_pose(ub).origin
			var pd: Vector3 = (body.x * float(sd[2]) * 0.6 + Vector3.UP).normalized()
			_t[("LElbow" if sd[0] == "L" else "RElbow")].global_position = shw + pd * (float(_upper_len[sd[0]]) + 0.3)
	var ff := skel.get_node_or_null("FootFlat")
	if ff: ff.heel = [0.0, 0.0]; ff.heel_ok = [false, false]; ff.splay = 0.0; ff.pitch = pitch
	for i in 2:
		_t[["LFoot", "RFoot"][i]].global_position = global_transform * (feet[i] as Vector3)
		_t[["LKnee", "RKnee"][i]].global_position = global_transform * (poles[i] as Vector3)
	crouch = {}
	legs = {"gear": "", "pose": floor_pose, "speed": 0.0, "steps": _lp.steps, "lift": [0.0, 0.0], "stepping": [false, false], "hips_h": snappedf(hips_h, 0.001), "lean_deg": snappedf(rad_to_deg(_lean), 0.1)}

## head / left / right: global transforms of the headset and hands. floor_y: where their feet are.
## (armik-1105) STANDING-HEIGHT AUTO-CALIBRATION (VRChat measures the player's real standing eye; we were trusting the typed
## height): Zeke's 11-05 take stood with his eyes 2.4 cm below 1.79 m × 0.935 — and 2.4 cm lower hips on a 0.9 m leg is
## already ~26° of knee bend: "standing straight my knees are bent, straight only on my tiptoes". The body tracks the
## player's observed standing eye (rises at once, settles down slowly and only while near standing) and lifts its head
## reference by the shortfall (≤ STAND_FIX_MAX), so a real stand is an avatar stand. IRIS_STAND_FIX=0 = off.
const STAND_FIX_MAX := 0.08
const STAND_LOCK := 0.03
static var STAND_FIX := OS.get_environment("IRIS_STAND_FIX") != "0"
var _stand_obs := -1.0
var _fix_last := 0.0                    ## (harness) this frame's stand_fix lift, m
func stand_fix(eye_h: float, delta: float) -> float:
	if not STAND_FIX: return 0.0
	if _stand_obs < 0.0: _stand_obs = eye_height()                  # (assume the typed height is right until seen otherwise)
	# (armik2-1106) capped at the avatar's OWN eye: an observed stand above it never lifts anything (fix is ≥ 0) — it only
	# blocked the settle. It was eye + 10 cm: the take's crouch-to-jump (t ≈ 175 s) pinned it 7 cm up, past the 6 cm settle
	# window, and the fix stayed OFF for the rest of the session (standing knees 20–36° from there on: Zeke's eyes are 2.6 cm
	# under the typed height and a hip 2 mm low is already 15° of knee)
	if eye_h > _stand_obs: _stand_obs = minf(lerpf(_stand_obs, eye_h, 1.0 - exp(-delta / 2.0)), eye_height())   # (a jump / tiptoe barely moves it)
	elif _stand_obs - eye_h < 0.06: _stand_obs = lerpf(_stand_obs, eye_h, 1.0 - exp(-delta / 10.0))   # (a crouch holds it)
	var fix := clampf(eye_height() - _stand_obs, 0.0, STAND_FIX_MAX)
	# KNEE LOCK: 2 cm of hip drop on a 0.9 m leg is already ~24° of knee (measured on the take: eyes on the headset, hips 2 cm
	# low ⇒ 22°). Real knees lock straight and a small head dip is posture, not a squat: the first LOCK of drop below
	# standing is absorbed (the avatar's eyes sit up to LOCK above the headset), blending back to 1:1 by 2 × LOCK.
	var r := eye_height() - (eye_h + fix)
	_lock_used = 0.0
	if r > 0.0 and r < 2.0 * STAND_LOCK:
		_lock_used = r - maxf(0.0, 2.0 * (r - STAND_LOCK)); fix += _lock_used
	return fix

## ── 7A CLIMBING LEGS (h7a-hands-1115, Zeke 22:40 "the body seems to crouch but the AVATAR legs don't show it"; research 7a §2.3:
## BONELAB PhysicsRig.CheckClimb raises knee + ball onto the ledge (_climbingOffset), CheckDangle ⇒ limp legs) — while I climbed the
## legs solved from the eye height over the rig floor as if standing [hyp, not verified in a headset: straight legs, or a squat if
## the floor drifts while XR Tools collapses the climbing body]. Now the rig names the climb (movement_climb_phys.climb_state): the legs
## solve as STANDING (floor = eyes − my eye height) and then take the climb's leg shape, in the body frame, × my leg length (hips height):
##   "dangle" — legs hang: feet CLIMB_LEGS.dangle (just under the hips' line, toes down via the knee pole), knees ~15–25°
##   "wall"   — smearing on a wall face: knees ~60–80°, feet forward on the wall
##   "up"     — pulling up (rising > 0.2 m/s): knees up toward the ledge (BONELAB's tuck)
## [ours: the shapes are fractions of the leg — BONELAB's offsets are physics-rig springs, not read as numbers] Own body only
## (others see a standing avatar while I climb: the pose packet has no climb byte yet — NOT built, owed).
var climb_state := ""                         ## "" | "dangle" | "wall" | "up" — my rig sets it every frame
const CLIMB_LEGS := {"dangle": Vector2(0.94, -0.06), "wall": Vector2(0.62, 0.42), "up": Vector2(0.50, 0.30)}   ## (down from the hips, forward) × leg
static var climb_legs_on := OS.get_environment("IRIS_CLIMB_LEGS") != "0"
## (rp7a, climb_legs7a L1) DANGLE from THIS avatar's own thigh + shin: the hanging foot sits where the knee bends DANGLE_KNEE_DEG,
## a little behind the hip joint. CLIMB_LEGS.dangle (0.94 of the hip HEIGHT) was past the leg's reach on most avatars — knees
## 0° (anna/kate/oldmoustache) while kyle's longer chain read 44° at 0.88: a fraction of hip height can't fit every leg.
const DANGLE_KNEE_DEG := 20.0
const DANGLE_BACK_DEG := 6.0
static func dangle_reach(thigh: float, shin: float, knee_deg := DANGLE_KNEE_DEG) -> float:
	return sqrt(thigh * thigh + shin * shin + 2.0 * thigh * shin * cos(deg_to_rad(knee_deg)))
func _dangle_foot(i: int, hips_h: float) -> Vector3:
	var d := dangle_reach(_thigh * _scale, _shin * _scale); var a := deg_to_rad(DANGLE_BACK_DEG)
	return Vector3(_foot_x[i] * _scale, hips_h - _hip_drop * _scale - d * cos(a), -_hip_dz * _scale + d * sin(a))

func drive(head: Transform3D, left: Transform3D, right: Transform3D, floor_y: float, delta: float) -> void:
	if not ready_ok: return
	_drive_palm = [left, right]
	var ff0 := skel.get_node_or_null("FootFlat") if skel else null
	if ff0: ff0.track = [null, null]                   # (d7a-fbt-1115) set again below while a foot tracker drives
	if seat != null:
		_drive_seated(head, left, right, delta); return
	if climb_legs_on and climb_state in CLIMB_LEGS and not fbt.has("l_foot"):   # (7A) climbing: solve standing, legs from the climb
		floor_y = head.origin.y - eye_height()
	_fix_last = stand_fix(head.origin.y - floor_y, delta)
	head.origin.y += _fix_last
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
	if _pick_floor_pose(head, left, right, eye_h, delta):     # (d7a-legs-1115) kneel / sit on the floor / lie on the back
		_drive_floor_pose(head, left, right, floor_y, eye_h, body, delta); return
	# (the lean pivots at the Spine bone and tips the spine + neck; the head stays level, looking where you look)
	var hips_back: float; var hips_h: float; var feet_back: float
	if fbt.has("waist") or fbt.has("chest"):
		_lean = 0.0; _splay = 0.0; _pole_splay = [0.0, 0.0]; _crouch_key = -1.0; _heel_plan = 0.0; _folded = false
		var hp := _hips_for(eye_h, 0.0); hips_back = hp.x; hips_h = hp.y; feet_back = _feet_back(hips_back, hips_h)
	else:
		var hf := -head.basis.z.normalized()
		_posture = _posture_for(eye_height() - eye_h, asin(clampf(-hf.y, -1.0, 1.0)))
		var cs := _crouch_solve(eye_h); _lean = cs.x; hips_back = cs.y; hips_h = cs.z; feet_back = cs.w
	global_transform = Transform3D(body, Vector3(head.origin.x, floor_y, head.origin.z) + body * Vector3(0, 0, feet_back))
	crouch = {"lean_deg": snappedf(rad_to_deg(_lean), 0.1), "hips_back": snappedf(hips_back, 0.001), "feet_back": snappedf(feet_back, 0.001),
		"knee_x_pred": snappedf(_knee_x(hips_back, hips_h, feet_back, _ankle_avg()), 0.001), "hips_h": snappedf(hips_h, 0.001),
		"shin_deg": snappedf(_shin_deg(hips_back, hips_h, feet_back, _ankle_avg()), 0.1), "knee_out_deg": snappedf(rad_to_deg(_splay), 0.1),
		"rest_ankle": snappedf(_ankle_avg(), 0.001), "heel_deg": snappedf(rad_to_deg(_heel_plan), 0.1), "folded": _folded}
	if fbt.has("waist"):
		# WAIST TRACKER: the body stands where the waist is (lean, step, sit back) and the hips ride its height, scaled by
		# the tracker's standing height (calibration) so a belt-high tracker puts THIS avatar's hips at their hips
		var w: Transform3D = fbt["waist"]
		var wf := -w.basis.z; wf.y = 0
		global_transform = Transform3D(body, Vector3(w.origin.x, floor_y, w.origin.z))
		var rest_w: float = float(fbt.get("waist_rest_h", 0.0))
		var wh: float = w.origin.y - floor_y
		hips_h = clamp(wh * (_rest_hips * _scale / rest_w) if rest_w > 0.3 else wh, 0.2, _rest_hips * _scale * 1.05)
	# (d7a-legs-1115) WALKING HIP DROP: a straight standing leg can't reach a foot half a stride ahead — real hips dip a few cm
	# at heel strike. _walk_drop (planned from last frame's feet, see the feet loop) lowers them; the eyes may sit that much
	# under the headset (_eyes_on_headset leaves it), so the planted foot isn't dragged in by the IK.
	if _lp_on and not fbt.has("waist"): hips_h -= _walk_drop
	var hips_world := global_transform * Vector3(0, hips_h, 0)
	var hp := skel.get_bone_pose_position(_bone["Hips"])
	var hips_skel := (skel.global_transform.affine_inverse() * hips_world)
	# x/z from REST (_drive_upper's eyes-on-headset fine-tunes them per frame) + the crouch's sit-back behind the feet
	var sit: Vector3 = skel.global_transform.affine_inverse() * (hips_world + body * Vector3(0, 0, hips_back - feet_back)) - hips_skel
	if fbt.has("waist"): sit = Vector3.ZERO
	skel.set_bone_pose_position(_bone["Hips"], Vector3(_hips_rest.x + sit.x, hips_skel.y, _hips_rest.z + sit.z))
	_drive_upper(head, left, right, delta, hips_h)
	# feet: THIS avatar's rest ankles (width + height), under its hip joints (avatarfix-1104); a heel lift past the ankle's
	# dorsiflexion limit (FootFlat) raises the ankle about the toes
	var ff := skel.get_node_or_null("FootFlat")
	if ff: ff.pitch = [0.0, 0.0]
	# (d7a-legs-1115) THE FOOTSTEP PLANNER (leg_planner.gd): each foot = its home (today's crouch-solved rest foot) + a planted
	# offset that cancels the body's own motion — roomscale steps, stick walking, a turn — so a planted foot holds still in the
	# world and the feet STEP (gears: shuffle/walk/jog/sprint). Standing still with no drift the offsets stay 0: the crouch
	# feet are exactly today's. Off while airborne / a tracked foot (the tracker owns it) / IRIS_LEG_PLANNER=0.
	var anchor := Transform3D(global_transform.basis, global_transform.origin - global_transform.basis * Vector3(0, 0, 0.0 if fbt.has("waist") else feet_back))
	_plan_legs(anchor, feet_back if not fbt.has("waist") else 0.0, delta)
	var hips_c: Vector3 = global_transform * Vector3(0, 0, (hips_back - feet_back) if not fbt.has("waist") else 0.0)
	var bfw: Vector3 = global_transform.basis * Vector3.FORWARD
	var need_front := 0.0
	for i in 2:
		var tracked: bool = fbt.has(["l", "r"][i] + "_foot") and float(fbt.get(["l", "r"][i] + "_foot_w", 1.0)) >= 1.0   # (fading = the planner's)
		_heel[i] = _heel_plan if not tracked else 0.0
		var lift := 0.0; var o := Vector3.ZERO
		if _lp_on and not tracked:
			o = _lp.off[i]; lift = _lp.lift[i]
			if _lp.stepping[i]: _heel[i] = maxf(_heel[i], deg_to_rad(minf(_lp.heel[i], HEEL_MAX)))
			# REACH: a foot further from its hip joint than the leg is long — behind the hips the heel comes up (toe-off, the
			# ankle rises about the toes); ahead of them (or in the air) the hips dip next frame (_walk_drop)
			# (vs THIS leg's own standing reach: hip joint → rest ankle, so a straight standing leg with its foot a little
			# wider than its hip needs nothing, and a crouch — hips lower than standing — has reach to spare)
			var hj: Vector3 = hips_c + global_transform.basis * Vector3(_hip_x[i] * _scale, 0.0, -_hip_dz * _scale)
			var home: Vector3 = global_transform * Vector3(_foot_x[i] * _scale, 0.0, -_hip_dz * _scale)
			var ft: Vector3 = home + o
			var dr := Vector2(home.x - hj.x, home.z - hj.z).length(); var dd := Vector2(ft.x - hj.x, ft.z - hj.z).length()
			var V0 := (_rest_hips - _hip_drop) * _scale - _ankle_h(i)     # (standing: hips_h is capped at _rest_hips — the same V)
			var Lr := sqrt(V0 * V0 + dr * dr)                          # this leg standing (a 0.995 × chain cap left a 5 mm dip ⇒ 12° knee)
			var V := hips_h - _hip_drop * _scale - _ankle_h(i) - lift + _walk_drop
			var need := V - sqrt(maxf(Lr * Lr - dd * dd, 0.0)) - 0.002 * _scale     # (2 mm deadband: standing stays straight)
			if need > 0.0:
				if (ft - hj).dot(bfw) < 0.0 and not _lp.stepping[i]: _heel[i] = maxf(_heel[i], _heel_for_rise(i, need))
				else: need_front = maxf(need_front, need)
		if ff: ff.heel[i] = _heel[i]; ff.heel_ok[i] = _heel[i] > 0.0; ff.splay = _splay
		_t[["LFoot", "RFoot"][i]].global_position = global_transform * Vector3(_foot_x[i] * _scale, _ankle_h(i) + _heel_rise(i) + lift, -_hip_dz * _scale) + o
	var wd := minf(need_front, 0.08 * _lp.k()) if _lp_on else 0.0
	_walk_drop = wd if wd > _walk_drop else lerpf(_walk_drop, wd, 1.0 - exp(-delta / 0.15))
	legs = {"gear": (LegPlanner.gears()[_lp.gear]["name"] if _lp_on and not LegPlanner.gears().is_empty() else ""), "pose": _picker.pose,
		"speed": snappedf(_lp.speed, 0.01) if _lp_on else 0.0, "steps": _lp.steps if _lp_on else 0,
		"lift": [snappedf(_lp.lift[0], 0.001), snappedf(_lp.lift[1], 0.001)] if _lp_on else [0.0, 0.0],
		"stepping": [_lp.stepping[0], _lp.stepping[1]] if _lp_on else [false, false]}
	# knee poles 0.6 m out front, opened out by the crouch's _splay (kylecrouch-1103: knees out over the toes)
	# (headsetfix1-1106) …ALONG EACH FOOT'S OWN REST TOE LINE: the poles pointed dead ahead while most rigs stand with their
	# toes turned out 4–17° (oldmoustache 12°, jennifer 17°), and FootFlat turns a bent leg's foot toward its knee — so every
	# knee bend (a head drop: looking down, a squat) swung the feet IN by their whole natural toe-out (Zeke deploy 1: "when I
	# look down, bam, instant pigeon-toe"). The knee now tracks over the toes (real squat cue), so the feet stay as they stand.
	var kb := maxf(absf(_foot_x[1] - _foot_x[0]) * 0.5 * _scale, 0.04)
	var kl: float = kb + 0.6 * tan(_pole_splay[0]); var kr: float = kb + 0.6 * tan(_pole_splay[1])   # (toeout-1113: per leg)
	_t["LKnee"].global_position = global_transform * Vector3(-kl + 0.6 * tan(_toe_yaw[0] if KNEE_OVER_TOES else 0.0), hips_h * 0.5, -0.6)
	_t["RKnee"].global_position = global_transform * Vector3(kr + 0.6 * tan(_toe_yaw[1] if KNEE_OVER_TOES else 0.0), hips_h * 0.5, -0.6)
	if climb_legs_on and climb_state in CLIMB_LEGS and not fbt.has("l_foot"):   # (7A) the climb's leg shape (see CLIMB_LEGS)
		var cl: Vector2 = CLIMB_LEGS[climb_state]; var leg: float = _rest_hips * _scale
		for i in 2:
			var side_up := 0.04 * leg if (climb_state == "up" and i == 1) else 0.0      # one knee a little higher (a real step-up)
			var fp := Vector3(_foot_x[i] * _scale, hips_h - cl.x * leg + side_up, -cl.y * leg)
			if climb_state == "dangle": fp = _dangle_foot(i, hips_h)
			_t[["LFoot", "RFoot"][i]].global_position = global_transform * fp
	# FEET / KNEES from trackers when they're on (fbt.gd): the foot goes where the foot is; a knee tracker becomes the
	# knee's POLE (40 cm in front of the knee, along the body's forward) so the leg bends the way the real one does
	var bf := global_transform.basis * Vector3.FORWARD
	for sd in [["l", "L"], ["r", "R"]]:
		if fbt.has(sd[0] + "_foot"):
			var fp: Vector3 = fbt[sd[0] + "_foot"]               # fbt.gd: y = floor + how far the foot is LIFTED
			fp.y = max(fp.y, floor_y) + _rest_ankle * _scale         # … on top of THIS avatar's own ankle height
			var fw := clampf(float(fbt.get(sd[0] + "_foot_w", 1.0)), 0.0, 1.0)   # (d7a-fbt-1115) drift ignored ⇒ fading to the estimate
			_t[sd[1] + "Foot"].global_position = _t[sd[1] + "Foot"].global_position.lerp(fp, fw)
			var rot = fbt.get(sd[0] + "_foot_rot")
			if ff and rot is Vector2:                            # the tracked foot's toe yaw (vs my facing) + pitch → FootFlat
				ff.track[0 if sd[0] == "l" else 1] = Vector3(wrapf(rot.x - _yaw, -PI, PI), rot.y, fw)
		if fbt.has(sd[0] + "_knee"):
			_t[sd[1] + "Knee"].global_position = (fbt[sd[0] + "_knee"] as Vector3) + bf * 0.4

extends Node3D
## FULL-BODY TRACKING (Zeke 10-26: "SlimeTora … connect to SteamVR … have it for every possible place you can put it,
## and if a person is using them then it's actually used").
##
## SteamVR ▸ Manage Trackers gives every tracker a ROLE; OpenXR (XR_HTCX_vive_tracker_interaction) exposes each as
## /user/vive_tracker_htcx/role/<role> with the `default_pose` action (openxr_action_map.tres: the vive_tracker_htcx
## profile, added 10-26). SlimeVR / SlimeTora (HaritoraX) publish their virtual trackers the same way, so ONE path covers
## Vive trackers, Tundra, SlimeVR and HaritoraX. Every role SteamVR offers gets a node here; a role is USED only while
## that tracker actually reports tracking — nobody needs to set anything.
##
## Output (`targets`, world space, rebuilt every frame): waist (Transform3D), l_foot / r_foot, l_knee / r_knee, chest,
## l_elbow / r_elbow (Vector3). Foot targets prefer the FOOT role, then ANKLE.
## Height calibration: when a tracker first appears while you stand tall (head ≥ 92 % of your height) its rest height is
## remembered, so a tracker on the top of your foot puts the avatar's ANKLE at ankle height (not 8 cm up). The wrist
## panel's "Body" button re-takes it any time (stand straight, look ahead).

signal changed(roles: Array)             ## the set of live roles changed

const ROLES := ["waist", "chest", "left_foot", "right_foot", "left_ankle", "right_ankle", "left_knee", "right_knee",
	"left_elbow", "right_elbow", "left_shoulder", "right_shoulder", "left_wrist", "right_wrist", "camera", "keyboard"]
const PREFIX := "/user/vive_tracker_htcx/role/"

var rig: Node3D
var nodes := {}                          ## role -> XRController3D
var live: Array = []                     ## roles tracking right now
var targets := {}                        ## see header
var rest_y := {}                         ## role -> tracker height above the floor when calibrated (standing)
var waist_yaw_off = null                 ## (10-26) waist tracker's mounting yaw vs my facing, taken while I stand facing ahead
var chest_rest = null                   ## the waist→chest line standing tall (waist frame) — 'upright' for the chest tracker
var test_poses = null                    ## tests: {role: Transform3D (origin-local)} instead of real trackers

func _ready() -> void:
	name = "FBT"
	for r in ROLES:
		var c := XRController3D.new(); c.name = "Tracker_" + r
		c.tracker = PREFIX + r; c.pose = "default_pose"
		get_parent().add_child.call_deferred(c)          # a child of the XROrigin3D (the rig), like the hands
		nodes[r] = c
	XRServer.tracker_added.connect(func(n, _t): if str(n).begins_with(PREFIX): print("[fbt] tracker added: ", n))
	XRServer.tracker_removed.connect(func(n, _t): if str(n).begins_with(PREFIX): print("[fbt] tracker removed: ", n))

func _pose(r: String):
	if test_poses != null:
		return (rig.global_transform * (test_poses[r] as Transform3D)) if test_poses.has(r) else null
	var c: XRController3D = nodes.get(r)
	if c == null or not c.is_inside_tree() or not c.get_has_tracking_data(): return null
	return c.global_transform

func _physics_process(_d: float) -> void:
	if rig == null: return
	var now := []
	var xf := {}
	for r in ROLES:
		var p = _pose(r)
		if p != null: now.append(r); xf[r] = p
	if now != live:
		live = now
		print("[fbt] live roles: ", live)
		changed.emit(live)
	targets = {}
	if live.is_empty(): return
	var floor_y: float = rig.global_position.y
	var standing: bool = (rig.camera.global_position.y - floor_y) >= 0.92 * float(Settings.get_value("profile", "height_m")) * 0.935
	for r in live:
		if not rest_y.has(r) and standing: rest_y[r] = (xf[r] as Transform3D).origin.y - floor_y
	for sd in [["l", "left"], ["r", "right"]]:
		var src := ""
		if xf.has(sd[1] + "_foot"): src = sd[1] + "_foot"
		elif xf.has(sd[1] + "_ankle"): src = sd[1] + "_ankle"
		if src != "":
			# foot target y = floor + how far the foot is LIFTED above where its tracker sat standing (calibration);
			# the avatar adds its OWN ankle height (avatar_body), so any tracker mounting works on any avatar
			var p: Vector3 = (xf[src] as Transform3D).origin
			p.y = floor_y + maxf(p.y - floor_y - float(rest_y.get(src, p.y - floor_y)), 0.0)
			targets[sd[0] + "_foot"] = p
		if xf.has(sd[1] + "_knee"): targets[sd[0] + "_knee"] = (xf[sd[1] + "_knee"] as Transform3D).origin
		if xf.has(sd[1] + "_elbow"): targets[sd[0] + "_elbow"] = (xf[sd[1] + "_elbow"] as Transform3D).origin
	if xf.has("waist"):
		# the WAIST tracker's facing → my body's facing (hips turn on their own, not with my head). Its mounting angle is
		# arbitrary, so the offset to my head's yaw is taken when I first stand tall with it (and on "Body")
		var w: Transform3D = xf["waist"]
		var wf := -w.basis.z; wf.y = 0
		var wy: float = atan2(-wf.x, -wf.z) if wf.length() > 0.1 else 0.0
		if waist_yaw_off == null and standing:
			var hf: Vector3 = -rig.camera.global_basis.z; hf.y = 0
			waist_yaw_off = wrapf(atan2(-hf.x, -hf.z) - wy, -PI, PI)
		var yaw: float = wy + (float(waist_yaw_off) if waist_yaw_off != null else 0.0)
		targets["waist"] = Transform3D(Basis(Vector3.UP, yaw), w.origin)
	if xf.has("chest"):
		# CHEST: a tracker sits on the sternum (or the back), not on the spine — so its raw point reads as a lean. With a
		# waist tracker, the waist→chest line taken standing tall is "upright"; the target is then a point straight up the
		# SPINE from the waist, tilted by exactly how far that line has tilted since (the mounting offset cancels)
		var cp: Vector3 = (xf["chest"] as Transform3D).origin
		if targets.has("waist"):
			var wt: Transform3D = targets["waist"]
			var loc: Vector3 = wt.basis.inverse() * (cp - wt.origin)
			if chest_rest == null and standing and loc.length() > 0.1: chest_rest = loc
			if chest_rest != null and loc.length() > 1e-3:
				var a: Vector3 = (chest_rest as Vector3).normalized(); var b: Vector3 = loc.normalized()
				var ax := a.cross(b)
				var q := Quaternion(ax.normalized(), a.angle_to(b)) if ax.length() > 1e-6 else Quaternion()
				cp = wt.origin + wt.basis * (q * (Vector3.UP * loc.length()))
		targets["chest"] = cp

## re-take the standing heights (wrist panel "Body"): stand straight, feet flat
func calibrate() -> void:
	rest_y.clear(); waist_yaw_off = null; chest_rest = null
	var floor_y: float = rig.global_position.y
	for r in live:
		var p = _pose(r)
		if p != null: rest_y[r] = (p as Transform3D).origin.y - floor_y
	print("[fbt] calibrated: ", rest_y)

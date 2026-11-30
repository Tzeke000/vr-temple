class_name TrackerRoles
## (floor8c-1120, Zeke 11-20 17:15: "be READY for extra trackers later — hips, knees, ankles/feet, elbows, chest") THE TRACKER-ROLE
## SEAM of the body calibration: which body part each extra tracker is on, and where that body part sits relative to the
## tracker — measured at calibration time, never a constant. Pure (no nodes), so harness/unit/tracker_roles_unit checks it.
##
## WHERE A ROLE COMES FROM
##   • "runtime": the OpenXR runtime's role. XR_HTCX_vive_tracker_interaction exposes every tracker SteamVR ▸ Manage Trackers
##     has given a role as /user/vive_tracker_htcx/role/<role> (Vive trackers, Tundra, SlimeVR, HaritoraX all publish there);
##     Godot names its XRPositionalTracker by that path (fbt.gd builds one XRController3D per role on it).
##   • "manual": the player assigned it (tracker id → role). A manual role WINS over the runtime's: a tracker the runtime calls
##     "left_foot" that the player says is on the left knee is the left knee, and any other tracker the runtime gave that role
##     loses it (one tracker per role).
## WHAT IS MEASURED
##   offset = tracker⁻¹ × body point, both world Transform3D at the SAME instant of the calibration (body points = the rig's
##   own body model for the standing pose — FbtCalib.expected — or anything better a caller has). Applying it later:
##   body point = tracker × offset (FbtCalib.apply). A tracker that moves on the strap moves the measurement with it, so it
##   is re-measured on every calibration.
## WHERE IT LIVES
##   Settings.tracker_cal = {"manual": {id: role}, "offsets": {role: [12 floats]}} — saved per player in user://calibration.cfg
##   (settings_manager save/load_calibration, key "trackers"). Zero trackers ⇒ {"manual": …, "offsets": {}} ⇒ no behaviour change.
##   Tracker-driven IK is NOT built here: fbt.gd still drives the avatar from its own session bind (7B); this is the
##   calibration's record of what was present + measured.

const PREFIX := "/user/vive_tracker_htcx/role/"
## every role the body can use → the body part (FbtCalib.PART keys/values; the hands are the controllers, never trackers)
const ROLES := ["waist", "chest", "left_foot", "right_foot", "left_ankle", "right_ankle", "left_knee", "right_knee",
	"left_elbow", "right_elbow", "left_shoulder", "right_shoulder", "left_wrist", "right_wrist"]

## the runtime's role from a tracker path ("/user/vive_tracker_htcx/role/left_knee" → "left_knee"); "" = none / not a body role
static func role_from_path(path: String) -> String:
	if not path.begins_with(PREFIX): return ""
	var r := path.substr(PREFIX.length())
	return r if r in ROLES else ""

## present: {id: path} (id = the tracker's stable name — its path, or a serial for a manual assignment). manual: {id: role}.
## → {role: {"id": id, "source": "runtime" | "manual"}}. Manual wins; a role taken manually is removed from the runtime claimant.
static func resolve(present: Dictionary, manual: Dictionary) -> Dictionary:
	var out := {}
	for id in present:
		var m := str(manual.get(id, ""))
		if m in ROLES: out[m] = {"id": id, "source": "manual"}
	for id in present:
		if manual.has(id) and str(manual[id]) in ROLES: continue
		var r := role_from_path(str(present[id]))
		if r != "" and not out.has(r): out[r] = {"id": id, "source": "runtime"}
	return out

## roles: resolve(); poses: {id: Transform3D world}; body: {part: Transform3D world} (FbtCalib.expected or better), same instant.
## → {role: Transform3D offset}: the body part in the tracker's frame. A role with no pose or no body point is left out.
static func measure(roles: Dictionary, poses: Dictionary, body: Dictionary) -> Dictionary:
	var out := {}
	for r in roles:
		var id = roles[r]["id"]
		var part := str(FbtCalib.PART.get(r, ""))
		if not poses.has(id) or part == "" or not body.has(part): continue
		out[r] = (poses[id] as Transform3D).affine_inverse() * (body[part] as Transform3D)
	return out

## the whole calibration step: → {"manual": manual, "roles": {role: {id, source}}, "offsets": {role: [12 floats]}}
static func calibrate(present: Dictionary, manual: Dictionary, poses: Dictionary, body: Dictionary) -> Dictionary:
	var roles := resolve(present, manual)
	var off := measure(roles, poses, body)
	var enc := {}
	for r in off: enc[r] = encode(off[r])
	return {"manual": manual.duplicate(), "roles": roles, "offsets": enc}

static func encode(x: Transform3D) -> Array:
	var b := x.basis
	return [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, x.origin.x, x.origin.y, x.origin.z]
static func decode(a: Array) -> Transform3D:
	if a.size() != 12: return Transform3D.IDENTITY
	return Transform3D(Basis(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8])), Vector3(a[9], a[10], a[11]))

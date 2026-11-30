class_name FbtCalib
## (d7a-fbt-1115, DEPLOY 7A part 4 — FULL-BODY TRACKING v2, VRChat-shaped; plan §3 + Zeke answers 5–8)
## PURE (no nodes): the tracker CALIBRATION + the DRIFT check that fbt.gd runs. Learned from VRChat's public FBT docs (stand
## straight, calibrate, every tracker binds to the body part it is nearest/assigned, trackers further than `--calibration-range`
## (0.6 m default) from their part are left out) and BONELAB's rig (each tracked point stores a FULL offset to its bone in the
## player's own frame) — rewritten for LUMEN, no code copied.
##
## CALIBRATE (wrist Body button on the shared countdown, or both triggers held 1 s when drift is flagged):
##   1. `expected(head, floor_y)` — where each body part of THIS player is when standing straight under the headset, feet a foot
##      apart, arms relaxed (the player's own height from the eye height right now, ANSUR fractions, BodyModel's constants)
##   2. `bind(poses, expected)` — every live role must be within RANGE (0.6 m) of its part; out of range ⇒ a warning and that
##      tracker is NOT used (legs for it stay estimated). Left/right auto-swap ONLY when both of a pair are out and swapped fits.
##      offset = tracker⁻¹ × bone (a full Transform3D) — at runtime bone = tracker × offset, so any mounting (top of the foot, the
##      shin, a belt clip turned 40°) puts THIS player's bone where it is: foot ROTATION (toe direction + pitch) included.
## DRIFT (IMU trackers — SlimeVR / HaritoraX drift in yaw; Zeke answer 8: do what VRChat does = re-calibrate, + an amber Body
## button when we notice): `Drift` checks only while standing still upright, against the calibrated pose; a tripped role is
## logged + flagged; ignored for IGNORE_S it FADES back to the estimated legs (fbt.gd). No auto-straighten.

const RANGE := 0.6                       ## VRChat's calibration range (m, × tracking scale)
const SWAP_GAIN := 0.08                  ## a left/right pair is swapped when each tracker is ≥ this much nearer the other side's part
const SPINE_BACK := 0.09                 ## the spine line sits this far behind the eyes (BodyModel.NECK_PIVOT.z ≈ 0.08)
const FOOT_HALF := 0.15                  ## "feet a foot apart": ankle centres ±15 cm
const KNEE_HALF := 0.12
const F_KNEE := 0.285                    ## knee joint height / stature (ANSUR-ish, as the leg planner)
const F_ANKLE := 0.039                   ## ankle (foot bone) height / stature
const F_CHEST_T := 0.72                  ## a chest tracker's bone point on the spine (mid-sternum height)
const F_ELBOW := 0.63
const F_WRIST := 0.485
## every SteamVR role → the body part it drives (fbt targets key). Foot + ankle both drive the foot.
const PART := {"waist": "waist", "chest": "chest", "left_foot": "l_foot", "right_foot": "r_foot", "left_ankle": "l_foot",
	"right_ankle": "r_foot", "left_knee": "l_knee", "right_knee": "r_knee", "left_elbow": "l_elbow", "right_elbow": "r_elbow",
	"left_shoulder": "l_shoulder", "right_shoulder": "r_shoulder", "left_wrist": "l_wrist", "right_wrist": "r_wrist"}

static func yaw_of(b: Basis) -> float:
	var f := -b.z; f.y = 0.0
	return atan2(-f.x, -f.z) if f.length() > 1e-4 else 0.0

## the head's facing (level) — the body faces where the eyes look while standing straight
static func head_yaw(head: Transform3D) -> float: return yaw_of(head.basis)

## where each body part (PART value) is for a player standing straight under `head` (world). Level bases facing the head's yaw.
## Stature from the eye height right now (the pose IS standing straight), so tracking scale and calibration are folded in.
static func expected(head: Transform3D, floor_y: float, shoulder_w := -1.0) -> Dictionary:
	var eye := maxf(head.origin.y - floor_y, 0.5)
	var H := eye / BodyModel.F_EYE
	var B := Basis(Vector3.UP, head_yaw(head))
	var sp := head.origin + B * Vector3(0, 0, SPINE_BACK * H / 1.75)       # the spine line (behind the eyes), world
	var sw := (shoulder_w if shoulder_w > 0.0 else BodyModel.F_SHOULDER_W * H) * 0.5
	var at := func(x: float, h: float) -> Transform3D: return Transform3D(B, Vector3(sp.x, floor_y, sp.z) + B * Vector3(x, h, 0.0))
	return {"waist": at.call(0.0, BodyModel.F_HIP * H), "chest": at.call(0.0, F_CHEST_T * H),
		"l_foot": at.call(-FOOT_HALF * H / 1.75, F_ANKLE * H), "r_foot": at.call(FOOT_HALF * H / 1.75, F_ANKLE * H),
		"l_knee": at.call(-KNEE_HALF * H / 1.75, F_KNEE * H), "r_knee": at.call(KNEE_HALF * H / 1.75, F_KNEE * H),
		"l_elbow": at.call(-(sw + 0.03), F_ELBOW * H), "r_elbow": at.call(sw + 0.03, F_ELBOW * H),
		"l_shoulder": at.call(-sw, BodyModel.F_STERNUM * H), "r_shoulder": at.call(sw, BodyModel.F_STERNUM * H),
		"l_wrist": at.call(-(sw + 0.05), F_WRIST * H), "r_wrist": at.call(sw + 0.05, F_WRIST * H),
		"_H": H, "_floor": floor_y}

static func _other(role: String) -> String:
	if role.begins_with("left_"): return "right_" + role.substr(5)
	if role.begins_with("right_"): return "left_" + role.substr(6)
	return ""

static func nice(role: String) -> String: return role.replace("_", " ").to_upper()

## bind live trackers to body parts. poses: {role: Transform3D world}; ex: expected(). range_m: × tracking scale already.
## → {"bind": {role: {"part": part, "offset": Transform3D}}, "warn": [String], "swapped": [[a, b]], "out": [role], "dist": {role: m}}
## Foot beats ankle for the same part (both live ⇒ the ankle is left out, as fbt.gd always preferred FOOT).
static func bind(poses: Dictionary, ex: Dictionary, range_m := RANGE) -> Dictionary:
	var out := {"bind": {}, "warn": [], "swapped": [], "out": [], "dist": {}}
	var part_of := {}
	for r in poses:
		if not PART.has(r): continue
		var p: String = PART[r]
		if r.ends_with("_ankle") and poses.has(r.replace("_ankle", "_foot")): continue
		part_of[r] = p
	var dist := func(r: String, p: String) -> float: return (poses[r] as Transform3D).origin.distance_to((ex[p] as Transform3D).origin)
	var done := {}
	# SWAPPED PAIRS first: VRChat's plain range check can't see a swap at a normal stance (feet 30 cm apart are both inside
	# 0.6 m of either foot), so a pair is swapped when EACH tracker sits clearly nearer the other side's part (≥ SWAP_GAIN),
	# or (the plan's rule) both are out of range and swapped both fit
	for r in part_of:
		var o := _other(r)
		if done.has(r) or o == "" or not part_of.has(o) or not r.begins_with("left_"): continue
		var p: String = part_of[r]; var po: String = part_of[o]
		var d_rr: float = dist.call(r, p); var d_oo: float = dist.call(o, po)
		var d_ro: float = dist.call(r, po); var d_or: float = dist.call(o, p)
		var nearer := d_ro + SWAP_GAIN <= d_rr and d_or + SWAP_GAIN <= d_oo
		var both_out := d_rr > range_m and d_oo > range_m
		if (nearer or both_out) and d_ro <= range_m and d_or <= range_m:
			out.bind[r] = {"part": po, "offset": (poses[r] as Transform3D).affine_inverse() * (ex[po] as Transform3D)}
			out.bind[o] = {"part": p, "offset": (poses[o] as Transform3D).affine_inverse() * (ex[p] as Transform3D)}
			out.dist[r] = snappedf(d_ro, 0.001); out.dist[o] = snappedf(d_or, 0.001)
			out.swapped.append([r, o]); done[r] = true; done[o] = true
			out.warn.append("Your %s and %s trackers look swapped — using them swapped. Fix the roles in SteamVR ▸ Manage Trackers." % [nice(r), nice(o)])
	for r in part_of:
		if done.has(r): continue
		var p: String = part_of[r]
		var d: float = dist.call(r, p)
		out.dist[r] = snappedf(d, 0.001); done[r] = true
		if d <= range_m:
			out.bind[r] = {"part": p, "offset": (poses[r] as Transform3D).affine_inverse() * (ex[p] as Transform3D)}
		else:
			out.out.append(r)
			out.warn.append("Your %s tracker is %.1f m from your %s — not used. Is the role right in SteamVR?" % [nice(r), d, nice(r).to_lower()])
	return out

## the bone (world) for a tracker pose and its stored offset
static func apply(tracker: Transform3D, offset: Transform3D) -> Transform3D: return tracker * offset

## the foot's toe yaw (world, rad, 0 = −Z) and pitch (rad, + = toes DOWN) from a foot bone basis (level at calibration)
static func foot_yaw_pitch(b: Basis) -> Vector2:
	var f := -b.z.normalized()
	var lv := Vector2(f.x, f.z).length()
	return Vector2(atan2(-f.x, -f.z) if lv > 1e-4 else yaw_of(b), atan2(-f.y, lv))

## ── session store: offsets are kept for SESSION_S (straps move between sessions — mounting offsets never carry over days) ──
const SESSION_S := 6 * 3600
const SESSION_PATH := "user://fbt_session.cfg"

static func save_session(bound: Dictionary, now_unix: int, path := SESSION_PATH) -> void:
	var c := ConfigFile.new()
	c.set_value("fbt", "time", now_unix)
	for r in bound:
		var o: Transform3D = bound[r]["offset"]
		c.set_value("bind", r, {"part": bound[r]["part"], "basis": [o.basis.x, o.basis.y, o.basis.z], "origin": o.origin})
	c.save(path)

## → the bound dict (as bind()), {} when there is none or it's older than SESSION_S
static func load_session(now_unix: int, path := SESSION_PATH) -> Dictionary:
	var c := ConfigFile.new()
	if c.load(path) != OK: return {}
	var t := int(c.get_value("fbt", "time", 0))
	if t <= 0 or now_unix - t > SESSION_S or now_unix < t: return {}
	var out := {}
	if not c.has_section("bind"): return {}
	for r in c.get_section_keys("bind"):
		var v = c.get_value("bind", r)
		if typeof(v) != TYPE_DICTIONARY: continue
		var bb: Array = v.get("basis", [])
		if bb.size() != 3: continue
		out[r] = {"part": str(v.get("part", "")), "offset": Transform3D(Basis(bb[0], bb[1], bb[2]), v.get("origin", Vector3.ZERO))}
	return out

## ── DRIFT ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────
## Fed every physics frame with the head and this frame's tracked PARTS (bone transforms, world). Checks only while STANDING
## STILL UPRIGHT (eyes ≥ 95 % of the calibrated standing eye height, head < 5 cm/s) — a WINDOW is 1.5 s of that; each full
## window is judged against the calibrated pose:
##   (a) YAW of waist / chest / feet vs a robust reference (the median of the tracked yaws; the head votes only when there are
##       fewer than three) — IMU drift is per tracker, so one tracker turning away from the rest is drift; the head turning to
##       look at something is not. > 15° on 2 windows in a row ⇒ that role trips.
##   (b) POSITION: a foot ≤ 35 cm (horizontal) from under the hips and ≤ 5 cm above its calibrated height, (c) LEG LENGTH: waist →
##       foot ≤ calibrated + 5 cm, knee → foot within 8 cm of calibrated — failing on 3 windows in a row ⇒ that foot trips.
## A lighthouse tracker's error stays ~0, so it never trips: no tracker-type setting needed.
class Drift extends RefCounted:
	const STILL_S := 1.5
	const STILL_V := 0.05               ## m/s × scale
	const STAND_F := 0.95
	const YAW_MAX := deg_to_rad(15.0)
	const YAW_WINDOWS := 2
	const POS_WINDOWS := 3
	const UNDER_HIPS := 0.35
	const LIFT_MAX := 0.05
	const LEG_SLACK := 0.05
	const SHIN_TOL := 0.08
	const YAW_PARTS := ["waist", "chest", "l_foot", "r_foot"]
	var cal := {}                       ## set by calibrate(): stand_eye (m above floor, world), yaw[part] (vs head), foot_h[part], leg[part], shin[part]
	var flags := {}                     ## part → {"why": String, "t": s} — tripped (cleared by a re-calibrate)
	var trips := []                     ## every trip (the silent drift log; fbt.gd prints it too)
	var windows := 0                    ## (tests) full still windows judged
	var last := {}                      ## (tests) the last window's numbers: part → {"yaw": deg, "pos": bool}
	var _t := 0.0
	var _still := 0.0
	var _hp = null
	var _acc := {}
	var _n := 0
	var _yc := {}
	var _pc := {}

	## the calibrated relation (call right after a bind, with the parts that bind produced)
	func calibrate(head: Transform3D, floor_y: float, parts: Dictionary) -> void:
		flags.clear(); _yc.clear(); _pc.clear(); _reset()
		var hy := FbtCalib.head_yaw(head)
		cal = {"stand_eye": head.origin.y - floor_y, "yaw": {}, "foot_h": {}, "leg": {}, "shin": {}}
		for p in parts:
			var x: Transform3D = parts[p]
			if p in YAW_PARTS: cal.yaw[p] = wrapf(_yaw(p, x) - hy, -PI, PI)
			if p.ends_with("_foot"):
				cal.foot_h[p] = x.origin.y - floor_y
				if parts.has("waist"): cal.leg[p] = (parts["waist"] as Transform3D).origin.distance_to(x.origin)
				var k: String = p.replace("_foot", "_knee")
				if parts.has(k): cal.shin[p] = (parts[k] as Transform3D).origin.distance_to(x.origin)

	func _yaw(p: String, x: Transform3D) -> float:
		return FbtCalib.foot_yaw_pitch(x.basis).x if p.ends_with("_foot") else FbtCalib.yaw_of(x.basis)

	func _reset() -> void:
		_still = 0.0; _acc = {}; _n = 0

	## one frame. s = tracking scale. → the parts that tripped THIS frame ([] mostly)
	func feed(dt: float, head: Transform3D, floor_y: float, parts: Dictionary, s := 1.0) -> Array:
		_t += dt
		if cal.is_empty(): return []
		var v := 0.0
		if _hp != null and dt > 0.0: v = (head.origin - (_hp as Vector3)).length() / dt
		_hp = head.origin
		var upright: bool = head.origin.y - floor_y >= STAND_F * float(cal.stand_eye)
		if not upright or v > STILL_V * s:
			_reset(); return []
		_still += dt; _n += 1
		_add("head", Vector3(sin(FbtCalib.head_yaw(head)), 0, cos(FbtCalib.head_yaw(head))))
		for p in parts:
			var x: Transform3D = parts[p]
			if p in YAW_PARTS and cal.yaw.has(p):
				var y := _yaw(p, x)
				_add("y_" + p, Vector3(sin(y), 0, cos(y)))
			_add("p_" + p, x.origin)
		if _still < STILL_S: return []
		var tripped := _judge(floor_y, s)
		_reset()
		return tripped

	func _add(k: String, v: Vector3) -> void:
		_acc[k] = (_acc.get(k, Vector3.ZERO) as Vector3) + v
		_acc[k + "#"] = int(_acc.get(k + "#", 0)) + 1

	func _mean(k: String) -> Vector3: return (_acc[k] as Vector3) / float(_acc[k + "#"])

	static func _median_angle(a: Array) -> float:
		var best := 0.0; var bc := INF
		for c in a:
			var sum := 0.0
			for x in a: sum += absf(wrapf(float(x) - float(c), -PI, PI))
			if sum < bc: bc = sum; best = c
		return best

	func _judge(floor_y: float, s: float) -> Array:
		windows += 1; last = {}
		var out := []
		# (a) YAW — each part's yaw minus its calibrated relation to the head = where "the body" faces according to that tracker
		var hv := _mean("head"); var hy := atan2(hv.x, hv.z)
		var body := {}
		for p in YAW_PARTS:
			if not _acc.has("y_" + p) or not cal.yaw.has(p): continue
			var m := _mean("y_" + p)
			body[p] = wrapf(atan2(m.x, m.z) - float(cal.yaw[p]), -PI, PI)
		var votes := body.values()
		if votes.size() < 3: votes.append(hy)
		var ref := _median_angle(votes) if votes.size() >= 2 else hy
		for p in body:
			var e := absf(wrapf(float(body[p]) - ref, -PI, PI))
			last[p] = {"yaw": snappedf(rad_to_deg(e), 0.1)}
			_yc[p] = int(_yc.get(p, 0)) + 1 if e > YAW_MAX else 0
			if int(_yc[p]) >= YAW_WINDOWS and not flags.has(p): out.append(_trip(p, "yaw %.0f°" % rad_to_deg(e)))
		# (b)/(c) feet: under the hips, on the floor, leg + shin lengths
		var hips: Vector3 = _mean("p_waist") if _acc.has("p_waist") else _mean("head")   # (no waist: the head's line)
		for p in ["l_foot", "r_foot"]:
			if not _acc.has("p_" + p): continue
			var f := _mean("p_" + p)
			var bad := []
			if Vector2(f.x - hips.x, f.z - hips.z).length() > UNDER_HIPS * s: bad.append("not under the hips")
			if cal.foot_h.has(p) and f.y - floor_y - float(cal.foot_h[p]) > LIFT_MAX * s: bad.append("off the floor")
			if cal.leg.has(p) and _acc.has("p_waist") and _mean("p_waist").distance_to(f) > float(cal.leg[p]) + LEG_SLACK * s: bad.append("leg too long")
			var k: String = p.replace("_foot", "_knee")
			if cal.shin.has(p) and _acc.has("p_" + k) and absf(_mean("p_" + k).distance_to(f) - float(cal.shin[p])) > SHIN_TOL * s: bad.append("shin length")
			var lp: Dictionary = last.get(p, {}); lp["pos"] = bad.is_empty(); last[p] = lp
			_pc[p] = int(_pc.get(p, 0)) + 1 if not bad.is_empty() else 0
			if int(_pc[p]) >= POS_WINDOWS and not flags.has(p): out.append(_trip(p, ", ".join(bad)))
		return out

	func _trip(p: String, why: String) -> String:
		flags[p] = {"why": why, "t": _t}
		trips.append({"part": p, "why": why, "t": snappedf(_t, 0.01)})
		return p

	func clear() -> void:
		flags.clear(); _yc.clear(); _pc.clear(); _reset()

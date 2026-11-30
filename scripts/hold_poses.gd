extends RefCounted
class_name HoldPoses
## HAND POSES FOR HELD OBJECTS, THE BONELAB WAY (holdposes-1114, 6A item 5, DK-48; research bonelab_hands_blunt_2026-11-13
## §B.3/§B.4 + grab_snap_and_bow §A.2 — learn + rewrite, our own code and numbers). Data: res://data/hand_poses.json.
## A held prop names a GRIP TYPE (pistol, rifle_fore, handle, box, sphere, pinch, cylinder, open) — its grip dict's "pose",
## else a default from the grip / the prop's shape (for_grip). While a hand holds it, avatar_body blends every finger from
## its live curl to the pose over blend_in_s, and back over blend_out_s on release. Each finger of a pose is a piecewise
## curve in ONE live input (the grip squeeze or the trigger finger), whose LAST key is the object's surface: a harder
## squeeze clamps there (BONELAB's per-finger max), so fingers never sink into the object. Precomputed per grip type —
## no per-finger rays (see the report: a ray per finger costs ~10 queries per hand per frame per avatar for a few mm).
## Other players: zero extra bytes — co-op holders (Props.holders: peer, hand, palm-in-prop) name the prop + grip on every
## client, and the trigger finger already rides the curl bytes (rig_xr.curl()).

const PATH := "res://data/hand_poses.json"
const FINGERS := ["thumb", "index", "middle", "ring", "little"]

static var _data := {}           ## parsed: {ids, blend_in, blend_out, poses: {name: [5 × [src_is_index, ins: PackedFloat32Array, vals: Array[Vector3]]]}}

static func _load() -> void:
	if not _data.is_empty(): return
	var f := FileAccess.open(PATH, FileAccess.READ)
	var raw = JSON.parse_string(f.get_as_text()) if f else null
	if not (raw is Dictionary): push_error("[hold_poses] cannot read " + PATH); _data = {"ids": [], "poses": {}, "blend_in": 0.25, "blend_out": 0.1}; return
	var poses := {}
	for name in raw.poses:
		var fs := []
		for fn in FINGERS:
			var fd: Dictionary = raw.poses[name][fn]
			var ins := PackedFloat32Array(); var vals := []
			for k in fd["keys"]:
				ins.append(float(k[0])); vals.append(Vector3(float(k[1][0]), float(k[1][1]), float(k[1][2])))
			fs.append([str(fd.get("src", "grip")) == "index", ins, vals])
		poses[name] = fs
	_data = {"ids": raw.ids, "poses": poses, "blend_in": float(raw.get("blend_in_s", 0.25)), "blend_out": float(raw.get("blend_out_s", 0.1))}

static func ids() -> Array:
	_load(); return _data.ids
static func has(pose: String) -> bool:
	_load(); return _data.poses.has(pose)
static func blend_in_s() -> float:
	_load(); return _data.blend_in
static func blend_out_s() -> float:
	_load(); return _data.blend_out

## does this pose's finger (0 thumb … 4 little) follow the trigger finger (else the grip squeeze)?
static func uses_index(pose: String, finger: int) -> bool:
	_load(); return _data.poses.has(pose) and bool(_data.poses[pose][finger][0])

## the 3 joint curls (proximal, intermediate, distal; fractions of the rig's max bend) of `finger` in `pose` for live inputs
## grip (middle/ring/little squeeze, 0..1) and index (trigger finger, 0..1). Clamped at the first key (open pre-shape) and
## the last (the surface).
static func joints(pose: String, finger: int, grip: float, index: float) -> Vector3:
	_load()
	var fs = _data.poses.get(pose)
	if fs == null: return Vector3.ZERO
	var fd: Array = fs[finger]
	var x: float = index if fd[0] else grip
	var ins: PackedFloat32Array = fd[1]; var vals: Array = fd[2]
	if x <= ins[0]: return vals[0]
	for i in range(1, ins.size()):
		if x <= ins[i]: return (vals[i - 1] as Vector3).lerp(vals[i], (x - ins[i - 1]) / maxf(ins[i] - ins[i - 1], 1e-6))
	return vals[vals.size() - 1]

## the surface: the joints at the last key (what a full squeeze lands on)
static func surface(pose: String, finger: int) -> Vector3:
	_load()
	var fs = _data.poses.get(pose)
	if fs == null: return Vector3.ZERO
	var vals: Array = fs[finger][2]
	return vals[vals.size() - 1]

## one number per finger for tests/readouts: the angle-weighted curl of a joint triple (70 / 95 / 65° rig maxima) — 0 straight, 1 fist
static func eff(j: Vector3) -> float:
	return (j.x * 70.0 + j.y * 95.0 + j.z * 65.0) / 230.0

## the legacy 2-number curl (grip fingers, index) of a pose at a full squeeze — what clients without poses draw (old curl bytes)
static func summary(pose: String) -> Vector2:
	if not has(pose): return Vector2(0.85, 0.8)
	return Vector2((eff(surface(pose, 2)) + eff(surface(pose, 3)) + eff(surface(pose, 4))) / 3.0, eff(joints(pose, 1, 1.0, 0.3)))

## THE DEFAULT GRIP TYPE. grip: the held grip dict ({} = held anywhere) — its "pose" wins; a declared grip point otherwise is a
## handle (something MEANT to be held: hilt, haft, bar, door/mug handle, the bow's riser). Held anywhere: by the prop's shape
## (the same size rules prop.hand_curl used for its 2 numbers). kind: "box" | "sphere" | "cylinder"; size: prop.size (radius in
## x for sphere/cylinder); e: the sorted full extents (smallest → largest, metres).
static func for_grip(grip: Dictionary, kind: String, size: Vector3, e: Vector3) -> String:
	if grip.has("pose") and has(str(grip.pose)): return str(grip.pose)
	if not grip.is_empty(): return "handle"
	match kind:
		"sphere":
			if size.x < 0.03: return "pinch"          # a marble
			if size.x < 0.09: return "sphere"         # a ball in the hand
			return "open"                             # a big ball
		"cylinder":
			return "cylinder" if size.x <= 0.05 else "open"
	if e.x < 0.03: return "pinch"                    # thin: a card, a plate edge
	if e.x <= 0.1: return "box"                      # hand-sized
	return "open"                                    # big

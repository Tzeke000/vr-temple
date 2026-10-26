extends Node3D
## BONELAB-style physical body FITTED TO THE AVATAR. At load: every skinned vertex is assigned to its
## dominant bone → grouped into body segments (head, chest, belly, hips, upper/lower arms, thighs,
## shins, feet) → each segment gets a capsule whose radius is the 80th-percentile vertex distance
## from the bone axis (so a bulky avatar is bulky, a slim one slim) and a MASS from its volume ×
## body density. Every frame the capsules follow the POSED bones (read in skeleton_updated, after IK).
## self_mode = my own body: torso/legs/feet on SELF_BODY (my hands stop on them, props bounce off my
## legs), arms on OWN_ARMS (props collide, my own hands don't). Remote: everything on REMOTE_HAND.

const SEGS := [
	["head", "Head", ""], ["chest", "Chest", "Neck"], ["belly", "Spine", "Chest"], ["hips", "Hips", "Spine"],
	["l_upperarm", "LeftUpperArm", "LeftLowerArm"], ["l_forearm", "LeftLowerArm", "LeftHand"],
	["r_upperarm", "RightUpperArm", "RightLowerArm"], ["r_forearm", "RightLowerArm", "RightHand"],
	["l_thigh", "LeftUpperLeg", "LeftLowerLeg"], ["l_shin", "LeftLowerLeg", "LeftFoot"],
	["r_thigh", "RightUpperLeg", "RightLowerLeg"], ["r_shin", "RightLowerLeg", "RightFoot"],
	["l_foot", "LeftFoot", "LeftToes"], ["r_foot", "RightFoot", "RightToes"]]
const DENSITY := 1000.0          # body ≈ water; legs a bit denser
const LEG_DENSITY := 1060.0
var self_mode := false
var skel: Skeleton3D
var segs := {}                   # name -> {body, bone, end, r, len, mass}
var total_mass := 0.0
var _bone_seg := {}              # bone idx -> segment name

func fit(sk: Skeleton3D, model: Node3D, is_self: bool) -> void:
	skel = sk; self_mode = is_self
	for c in get_children(): c.queue_free()
	segs.clear(); _bone_seg.clear(); total_mass = 0.0
	var idx := {}
	for s in SEGS:
		var b := sk.find_bone(s[1])
		if b < 0: continue
		var e := sk.find_bone(s[2]) if s[2] != "" else -1
		if s[0] == "chest" and e < 0: e = sk.find_bone("Head")
		idx[s[0]] = [b, e]
	# which segment owns each bone: nearest segment bone up the parent chain (hands/fingers: none)
	var seg_bones := {}
	for n in idx: seg_bones[idx[n][0]] = n
	if idx.has("chest") and sk.find_bone("UpperChest") >= 0: seg_bones[sk.find_bone("UpperChest")] = "chest"
	if idx.has("chest") and sk.find_bone("Neck") >= 0: seg_bones[sk.find_bone("Neck")] = "chest"
	for b in sk.get_bone_count():
		var p := b
		while p >= 0:
			var nm := sk.get_bone_name(p)
			if nm in ["LeftHand", "RightHand"]: break
			if nm.begins_with("Antenna") or nm.begins_with("Tail") or nm.begins_with("Wing"): break   # floppy bits: no capsule
			if seg_bones.has(p): _bone_seg[b] = seg_bones[p]; break
			p = sk.get_bone_parent(p)
	# rest-pose geometry in world space
	var rest := {}
	for n in idx:
		var a: Vector3 = (sk.global_transform * sk.get_bone_global_rest(idx[n][0])).origin
		var z: Vector3 = (sk.global_transform * sk.get_bone_global_rest(idx[n][1])).origin if idx[n][1] >= 0 else a + Vector3(0, 0.15 * model.scale.y, 0)
		rest[n] = [a, z]
	var right := Vector3.RIGHT
	var lu := sk.find_bone("LeftUpperArm"); var ru := sk.find_bone("RightUpperArm")
	if lu >= 0 and ru >= 0:
		right = ((sk.global_transform * sk.get_bone_global_rest(ru)).origin - (sk.global_transform * sk.get_bone_global_rest(lu)).origin).normalized()
	# per segment: perpendicular frame (width axis ≈ body right, depth axis = the other one)
	var frame := {}
	for n in idx:
		var ax: Vector3 = (rest[n][1] - rest[n][0]).normalized() if n != "head" else Vector3.UP
		var wx := (right - ax * right.dot(ax))
		if wx.length() < 0.2: wx = Vector3.FORWARD - ax * Vector3.FORWARD.dot(ax)   # arms run along "right"
		wx = wx.normalized()
		frame[n] = [wx, ax.cross(wx).normalized()]
	var dists := {}
	var wid := {}; var dep := {}
	for n in idx: dists[n] = []; wid[n] = []; dep[n] = []
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var m: Mesh = mi.mesh
		var skin: Skin = mi.skin
		if m == null or skin == null: continue
		var bind_bone := []
		for i in skin.get_bind_count():
			var bb := skin.get_bind_bone(i)
			if bb < 0: bb = sk.find_bone(skin.get_bind_name(i))
			bind_bone.append(bb)
		for s_i in m.get_surface_count():
			var arr := m.surface_get_arrays(s_i)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var bones = arr[Mesh.ARRAY_BONES]; var weights = arr[Mesh.ARRAY_WEIGHTS]
			if bones == null or weights == null or verts.is_empty(): continue
			var per: int = bones.size() / verts.size()
			var step: int = max(1, verts.size() / 4000)          # sample big meshes
			for v in range(0, verts.size(), step):
				var best_w := 0.0; var best_b := -1
				for k in per:
					if weights[v * per + k] > best_w: best_w = weights[v * per + k]; best_b = bones[v * per + k]
				if best_b < 0 or best_b >= bind_bone.size(): continue
				var sb: int = bind_bone[best_b]
				if not _bone_seg.has(sb): continue
				var n: String = _bone_seg[sb]
				var wp: Vector3 = mi.global_transform * verts[v]
				var a: Vector3 = rest[n][0]; var z: Vector3 = rest[n][1]
				var o: Vector3
				if n == "head":
					o = wp - (a + Vector3(0, 0.09 * model.scale.y, 0))
				else:
					var t: float = clamp((wp - a).dot(z - a) / max((z - a).length_squared(), 1e-6), 0.0, 1.0)
					o = wp - a.lerp(z, t)
				dists[n].append(o.length())
				wid[n].append(abs(o.dot(frame[n][0]))); dep[n].append(abs(o.dot(frame[n][1])))
	# anatomical caps (fraction of eye height) so clothes/hair/held props don't inflate a segment
	var eye: float = (sk.global_transform * sk.get_bone_global_rest(sk.find_bone("Head"))).origin.y - (sk.global_transform * sk.get_bone_global_rest(sk.find_bone("Hips"))).origin.y + 0.9
	var cap := {"head": 0.075, "chest": 0.12, "belly": 0.11, "hips": 0.12, "arm": 0.045, "forearm": 0.038, "thigh": 0.075, "shin": 0.055, "foot": 0.05}
	for n in idx:
		var key: String = "forearm" if "forearm" in n else ("arm" if "arm" in n else n.trim_prefix("l_").trim_prefix("r_"))
		var lim: float = cap.get(key, 0.1) * eye
		var rx: float = _pct(wid[n], 0.75, 0.05); var rz: float = _pct(dep[n], 0.75, 0.05)
		rx = clamp(rx, 0.02, lim); rz = clamp(rz, 0.02, lim)
		var r: float = (rx + rz) * 0.5                       # collision capsule: mean radius
		var L: float = rest[n][0].distance_to(rest[n][1]) if n != "head" else 0.0
		var vol: float = (PI * rx * rz * L + 4.0 / 3.0 * PI * rx * rz * r) if n != "head" else 4.0 / 3.0 * PI * rx * rz * r
		var dens: float = LEG_DENSITY if ("thigh" in n or "shin" in n or "foot" in n) else DENSITY
		var mass: float = vol * dens
		total_mass += mass
		var body := AnimatableBody3D.new(); body.name = "Seg_" + n
		body.top_level = true; body.sync_to_physics = false
		var cs := CollisionShape3D.new()
		if n == "head":
			var sp := SphereShape3D.new(); sp.radius = r; cs.shape = sp
		else:
			var cp := CapsuleShape3D.new(); cp.radius = r; cp.height = max(L + 2.0 * r, 2.0 * r + 0.01); cs.shape = cp
		body.add_child(cs)
		var arm: bool = "arm" in n
		if self_mode:
			body.collision_layer = Layers.OWN_ARMS if arm else Layers.SELF_BODY
		else:
			body.collision_layer = Layers.REMOTE_HAND
		body.collision_mask = 0
		add_child(body)
		segs[n] = {"body": body, "bone": idx[n][0], "end": idx[n][1], "r": r, "len": L, "mass": mass}
	# BONELAB: blend the raw volume mass halfway toward an 82 kg reference
	total_mass = lerp(total_mass, 82.0, 0.5)
	if not skel.skeleton_updated.is_connected(_follow): skel.skeleton_updated.connect(_follow)

## After IK has posed the skeleton: put every segment on its bones.
func _follow() -> void:
	if not is_instance_valid(skel): return
	var g := skel.global_transform
	for n in segs:
		var s: Dictionary = segs[n]
		var a: Vector3 = (g * skel.get_bone_global_pose(s.bone)).origin
		if n == "head":
			var hb := g * skel.get_bone_global_pose(s.bone)
			s.body.global_transform = Transform3D(Basis(), a + hb.basis.y.normalized() * 0.09 * skel.global_transform.basis.get_scale().y)
			continue
		var z: Vector3 = (g * skel.get_bone_global_pose(s.end)).origin if s.end >= 0 else a + Vector3(0, s.len, 0)
		var axis := z - a
		if axis.length() < 1e-4: continue
		var y := axis.normalized()
		var x := y.cross(Vector3.FORWARD) if abs(y.dot(Vector3.FORWARD)) < 0.95 else y.cross(Vector3.RIGHT)
		x = x.normalized(); var zz := x.cross(y)
		s.body.global_transform = Transform3D(Basis(x, y, zz), (a + z) * 0.5)

static func _pct(a: Array, q: float, fallback: float) -> float:
	if a.size() < 8: return fallback
	a.sort()
	return a[int(a.size() * q)]

func describe() -> String:
	var parts := []
	for n in ["head", "chest", "hips", "l_upperarm", "l_thigh"]:
		if segs.has(n): parts.append("%s r%.0fcm %.1fkg" % [n, segs[n].r * 100.0, segs[n].mass])
	return "total %.1f kg (%s)" % [total_mass, ", ".join(parts)]

## a segment passes THROUGH things for a moment (the kick: the leg's kinematic capsules would hit with infinite mass —
## the kick's own foot model transfers the momentum instead; kick.gd 10-26)
func ghost(names: Array, secs: float) -> void:
	for n in names:
		if not segs.has(n): continue
		var b: AnimatableBody3D = segs[n].body
		if not b.has_meta("layer0"): b.set_meta("layer0", b.collision_layer)
		b.collision_layer = 0
	await get_tree().create_timer(secs).timeout
	for n in names:
		if segs.has(n) and is_instance_valid(segs[n].body):
			var b: AnimatableBody3D = segs[n].body
			b.collision_layer = int(b.get_meta("layer0", b.collision_layer))

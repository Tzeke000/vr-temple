extends Node3D
## BONELAB-style physical body FITTED TO THE AVATAR. At load: every skinned vertex is assigned to its
## dominant bone → grouped into body segments (head, chest, belly, hips, upper/lower arms, thighs,
## shins, feet) → each segment gets a capsule whose radius is the 80th-percentile vertex distance
## from the bone axis (so a bulky avatar is bulky, a slim one slim) and a MASS from its volume ×
## body density. Every frame the capsules follow the POSED bones (read in skeleton_updated, after IK).
## self_mode = my own body: head/torso on SELF_BODY (my hands stop on them, props bounce off), legs/feet on SELF_LEGS (my
## hands stop on them, props don't — 9HF-26), arms on OWN_ARMS (my own hands don't). Remote: everything on REMOTE_HAND.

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
## (wristmenu3-1109, DK-59) MY OWN segments ride my RIG between drawn frames. They are placed on skeleton_updated = once per
## DRAWN frame, in world space, but my body moves every PHYSICS tick (1–3 per drawn frame in the sim, ≥ 1 on a headset) — so while
## I fell they trailed ABOVE me by fall speed × the frames since the last draw (≈ 1.3 m at 40 m/s in the sim), and my own
## collision hand, which does move with me every tick, met my stale left FOOT (Seg_l_foot) at chest height: the right hand was
## held 14–39 cm off its controller, the drawn hand (palm + the BONELAB gap) went with it, and a falling poke crossed the wrist
## menu 4–11 cm off the button (xr/wristdrift D3, xr/wristglue P2). Each segment is kept in the rig's frame and re-placed with
## it every tick, before the collision hands move (priority −100 < −90).
var carry: Node3D = null         ## self: the rig (rig_xr sets it); null = segments only follow the skeleton (remote avatars)
var _rel := {}                   # name -> segment transform in the rig's frame, from the last drawn pose
## (d7a-body-1115) THE AVATAR'S TORSO ELLIPSES for the BONELAB-style mapping (body_model.gd): BodyModel.STATIONS sampled from the
## skinned torso vertices at rest — [{name, t, a (half-breadth), bf (front depth), bb (back depth)}] in world m at the fitted size,
## measured from the spine line (Neck bone → the hip joints' midpoint). [] = no Neck/UpperLeg bones (mapping falls back to plain).
var torso_stations := []
var head_off := Vector3(0, 0.09, 0)   ## the head sphere's centre in the Head bone's frame (fit: the head vertices' centroid)

func fit(sk: Skeleton3D, model: Node3D, is_self: bool) -> void:
	skel = sk; self_mode = is_self
	for c in get_children(): c.queue_free()
	segs.clear(); _bone_seg.clear(); _rel.clear(); total_mass = 0.0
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
	# (d7a-body-1115) the torso spine line at rest + the body's right/back axes (the avatar_body frame: x right, y up, z back)
	var nb := sk.find_bone("Neck"); var lul := sk.find_bone("LeftUpperLeg"); var rul := sk.find_bone("RightUpperLeg")
	var t_top := Vector3.ZERO; var t_bot := Vector3.ZERO; var t_ok := nb >= 0 and lul >= 0 and rul >= 0
	var t_samples := []                                     # [t, x, z] per torso vertex
	var body_b: Basis = (get_parent() as Node3D).global_transform.basis.orthonormalized() if get_parent() is Node3D else Basis()
	var bx: Vector3 = body_b.x; var bz: Vector3 = body_b.z
	if t_ok:
		t_top = (sk.global_transform * sk.get_bone_global_rest(nb)).origin
		t_bot = ((sk.global_transform * sk.get_bone_global_rest(lul)).origin + (sk.global_transform * sk.get_bone_global_rest(rul)).origin) * 0.5
	for n in idx: dists[n] = []; wid[n] = []; dep[n] = []
	var head_pts := PackedVector3Array()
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
				if n == "head": head_pts.append(wp); continue          # (measured round their own centre, below)
				var t: float = clamp((wp - a).dot(z - a) / max((z - a).length_squared(), 1e-6), 0.0, 1.0)
				var o: Vector3 = wp - a.lerp(z, t)
				if t_ok and n in ["chest", "belly", "hips"]:
					var tl: float = (wp - t_top).dot(t_bot - t_top) / maxf((t_bot - t_top).length_squared(), 1e-6)
					var ow: Vector3 = wp - t_top.lerp(t_bot, tl)
					t_samples.append([tl, ow.dot(bx), ow.dot(bz)])
				dists[n].append(o.length())
				wid[n].append(abs(o.dot(frame[n][0]))); dep[n].append(abs(o.dot(frame[n][1])))
	# (hf9npc-1129, 9HF-2) the head sphere sits on the head's OWN vertices, kept in the Head bone's frame (head_off). It sat on the bone + 9 cm,
	# but on jennifer/jimmy/kate/oldmoustache the Head bone is ~30 cm behind + under the drawn face: a hand went straight through their faces
	# (harness unit/avatar_colfit_unit C3) — hidden until then behind the 0.25 m standing capsule that stopped hands ~20 cm short (C1).
	if idx.has("head"):
		var hr: Transform3D = sk.global_transform * sk.get_bone_global_rest(idx.head[0])
		var c: Vector3 = hr.origin + Vector3(0, 0.09 * model.scale.y, 0)
		if not head_pts.is_empty():
			c = Vector3.ZERO
			for q in head_pts: c += q
			c /= head_pts.size()
		head_off = hr.affine_inverse() * c
		for q in head_pts:
			var o: Vector3 = q - c
			dists.head.append(o.length()); wid.head.append(abs(o.dot(frame.head[0]))); dep.head.append(abs(o.dot(frame.head[1])))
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
		body.collision_layer = seg_layer(n, self_mode)
		body.collision_mask = 0
		add_child(body)
		segs[n] = {"body": body, "bone": idx[n][0], "end": idx[n][1], "r": r, "rx": rx, "rz": rz, "len": L, "mass": mass}
	torso_stations = _torso_ellipses(t_samples) if t_ok else []
	# BONELAB: blend the raw volume mass halfway toward an 82 kg reference
	total_mass = lerp(total_mass, 82.0, 0.5)
	if not skel.skeleton_updated.is_connected(_follow): skel.skeleton_updated.connect(_follow)

## my arms OWN_ARMS, my legs SELF_LEGS (props scan neither: kinematic = infinite mass, 10-26 / 9HF-26), the rest SELF_BODY;
## someone else's segments all REMOTE_HAND (bullets, rays and my hands hit them)
static func seg_layer(n: String, self_mode: bool) -> int:
	if not self_mode: return Layers.REMOTE_HAND
	if "arm" in n: return Layers.OWN_ARMS
	return Layers.SELF_LEGS if ("thigh" in n or "shin" in n or "foot" in n) else Layers.SELF_BODY

## After IK has posed the skeleton: put every segment on its bones.
func _follow() -> void:
	if not is_instance_valid(skel): return
	var g := skel.global_transform
	for n in segs:
		var s: Dictionary = segs[n]
		var a: Vector3 = (g * skel.get_bone_global_pose(s.bone)).origin
		if n == "head":
			s.body.global_transform = Transform3D(Basis(), g * skel.get_bone_global_pose(s.bone) * head_off)
			continue
		var z: Vector3 = (g * skel.get_bone_global_pose(s.end)).origin if s.end >= 0 else a + Vector3(0, s.len, 0)
		var axis := z - a
		if axis.length() < 1e-4: continue
		var y := axis.normalized()
		var x := y.cross(Vector3.FORWARD) if abs(y.dot(Vector3.FORWARD)) < 0.95 else y.cross(Vector3.RIGHT)
		x = x.normalized(); var zz := x.cross(y)
		s.body.global_transform = Transform3D(Basis(x, y, zz), (a + z) * 0.5)
	if carry != null and is_instance_valid(carry):
		var inv := carry.global_transform.affine_inverse()
		for n in segs: _rel[n] = inv * (segs[n].body as Node3D).global_transform

func _ready() -> void:
	process_physics_priority = -100

func _physics_process(_d: float) -> void:
	if carry == null or not is_instance_valid(carry) or _rel.is_empty(): return
	var cx := carry.global_transform
	for n in _rel:
		if not segs.has(n): continue
		var b: CollisionObject3D = segs[n].body
		if not is_instance_valid(b) or not b.is_inside_tree(): continue
		var t: Transform3D = cx * (_rel[n] as Transform3D)
		b.global_transform = t
		PhysicsServer3D.body_set_state(b.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, t)   # (now, not at the xform flush)

## (d7a-body-1115) per BodyModel station: the 90th-percentile half-breadth and front/back depth of the torso vertices within ±5 % of
## its spine fraction (a slice, widened to ±10/15 % on a low-poly torso). Arms are their own segments, so they don't widen it; a slice
## still short of vertices borrows its nearest neighbour.
static func _torso_ellipses(samples: Array) -> Array:
	var out := []
	for s in BodyModel.STATIONS:
		var t0: float = s[1]
		var xs := []; var fr := []; var bk := []
		for win in [0.05, 0.10, 0.15]:                       # a low-poly torso: widen the slice until it has vertices
			xs = []; fr = []; bk = []
			for v in samples:
				if absf(float(v[0]) - t0) > win: continue
				xs.append(absf(v[1]))
				if float(v[2]) < 0.0: fr.append(-float(v[2]))
				else: bk.append(float(v[2]))
			if xs.size() >= 12 and fr.size() >= 4 and bk.size() >= 4: break
		if OS.get_environment("BODY_DEBUG") == "1": print("[torso] ", s[0], " n=", xs.size(), " fr=", fr.size(), " bk=", bk.size())
		if xs.size() < 12 or fr.size() < 4 or bk.size() < 4:
			out.append({"name": s[0], "t": t0, "a": -1.0, "bf": -1.0, "bb": -1.0}); continue
		out.append({"name": s[0], "t": t0, "a": _pct(xs, 0.9, 0.12), "bf": _pct(fr, 0.9, 0.1), "bb": _pct(bk, 0.9, 0.1)})
	# fill unsampled slices from the nearest good one
	for i in out.size():
		if float(out[i]["a"]) > 0.0: continue
		for j in range(1, out.size()):
			for k in [i - j, i + j]:
				if k >= 0 and k < out.size() and float(out[k]["a"]) > 0.0 and float(out[i]["a"]) < 0.0:
					out[i] = {"name": out[i]["name"], "t": out[i]["t"], "a": out[k]["a"], "bf": out[k]["bf"], "bb": out[k]["bb"]}
	for e in out:
		if float(e["a"]) < 0.0: return []
	return out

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

extends RefCounted
## PROP FIT AUDIT (Zeke 10-29: "make sure everything relating to the object is the same shape and size as the object"):
## for EVERY prop, what you SEE (visible meshes' box) vs what you TOUCH (collision shapes' box), in the prop's own frame.
## A misfit = centres > 2.5 cm apart or a size off by > 25 %. Run: --nettest=propfit (harness/propfit.py).
static func _box_vis(p: Node3D) -> AABB:
	var inv := p.global_transform.affine_inverse(); var box := AABB(); var first := true
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if not m.is_visible_in_tree() or m.mesh == null: continue
		var bb: AABB = (inv * m.global_transform) * m.get_aabb()
		box = bb if first else box.merge(bb); first = false
	return box if not first else AABB()

static func _box_col(p: Node3D) -> AABB:
	var inv := p.global_transform.affine_inverse(); var box := AABB(); var first := true
	for c in p.get_children():
		if not (c is CollisionShape3D) or (c as CollisionShape3D).shape == null or (c as CollisionShape3D).disabled: continue
		var dm := (c as CollisionShape3D).shape.get_debug_mesh()
		if dm == null: continue
		var bb: AABB = (inv * (c as Node3D).global_transform) * dm.get_aabb()
		box = bb if first else box.merge(bb); first = false
	return box if not first else AABB()


static func audit() -> Array:
	var out := []
	for pid in Props._props:
		var p = Props._props[pid]
		if not is_instance_valid(p): continue
		var v := _box_vis(p); var c := _box_col(p)
		if v.size == Vector3.ZERO or c.size == Vector3.ZERO: continue
		var dc: float = (v.get_center() - c.get_center()).length()
		var ratio := Vector3(v.size.x / maxf(c.size.x, 1e-4), v.size.y / maxf(c.size.y, 1e-4), v.size.z / maxf(c.size.z, 1e-4))
		var worst: float = maxf(maxf(absf(ratio.x - 1.0), absf(ratio.y - 1.0)), absf(ratio.z - 1.0))
		out.append({"id": pid, "kind": str(p.get("shape_kind")), "model": str(p.get("vis_model")), "centre_m": dc, "ratio": ratio, "misfit": dc > 0.025 or worst > 0.25})
	return out

## (10-29 giant glass cubes) every BREAKABLE prop: the box its shards are cut from must not exceed its collision box
static func audit_shards() -> Array:
	var out := []
	var S = load("res://scripts/shards.gd")
	var B = Engine.get_main_loop().root.get_node_or_null("/root/Breaks")
	for pid in Props._props:
		var p = Props._props[pid]
		if not is_instance_valid(p): continue
		if B and B.has_method("is_breakable") and not B.is_breakable(p): continue
		var sb: AABB = S._local_box(p); var c := _box_col(p)
		if c.size == Vector3.ZERO: continue
		var r: float = maxf(maxf(sb.size.x / maxf(c.size.x, 1e-4), sb.size.y / maxf(c.size.y, 1e-4)), sb.size.z / maxf(c.size.z, 1e-4))
		out.append({"id": pid, "model": str(p.get("vis_model")), "ratio": r, "bad": r > 1.25})
	return out

## ── COLLIDER OVERSHOOT (q7a-props-1115, list: 7A — Zeke VR test 11-15 #7: "my hand was 6–7 inches AWAY when the fan lever
## moved"). audit() above is a BOX-vs-BOX ratio with a 25 % / 2.5 cm tolerance: on a 0.6 m lever that is 15 cm of slack, and a
## collider filling the empty corner of an L-shaped mesh has the same box as the mesh, so it can never see a collider that POKES
## OUT of what you see. This one works PER COLLIDER SHAPE, in WORLD METRES (every scale on the way included): each point of the
## shape's outline (its debug mesh) is measured to the nearest visible mesh piece of the same body (that piece's own oriented
## box, so it can't be fooled by another piece); the shape's overshoot = its worst point. BONELAB's rule is the same in spirit:
## prop colliders are hand-placed primitives INSIDE the art (bonelab_prop_collision §1: 64 % boxes, hulls are artist col_* meshes
## inside the model, 5 mm parts allowed) — what you touch is never bigger than what you see.
## Bodies judged: every registered prop (Props._props — every grabbable, lever arm, hinge, door) + every push-button's cap body.
## A body with a visible mesh and NO enabled collider is a MISSING row. Returns rows:
##   {id, path, kind ("prop"|"jointed"|"button"), over_m, shape, missing}
const OVERSHOOT_M := 0.02

static func _owner_body(n: Node) -> Node:
	var q := n.get_parent()
	while q != null and not (q is CollisionObject3D): q = q.get_parent()
	return q

## visible mesh pieces that belong to body `b` (not to a body nested inside it); none ⇒ its parent's (a button's cap mesh sits
## beside its cap body, on the button node)
static func _pieces(b: Node) -> Array:
	var out := []
	for mi in b.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.is_visible_in_tree() or _owner_body(m) != b: continue
		out.append(m)
	if out.is_empty() and b.get_parent() != null:
		for c in b.get_parent().get_children():
			if c is MeshInstance3D and (c as MeshInstance3D).mesh != null and (c as MeshInstance3D).is_visible_in_tree(): out.append(c)
	return out

## world distance from a world point to a mesh piece's oriented local box (0 inside)
static func _piece_dist(pt: Vector3, mi: MeshInstance3D) -> float:
	var bb := mi.get_aabb(); var xf := mi.global_transform
	var l := xf.affine_inverse() * pt
	var c := Vector3(clampf(l.x, bb.position.x, bb.end.x), clampf(l.y, bb.position.y, bb.end.y), clampf(l.z, bb.position.z, bb.end.z))
	return (xf * c).distance_to(pt)

static func _shape_points(cs: CollisionShape3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	var sh := cs.shape
	if sh is BoxShape3D:                                               # the 8 corners, exactly
		var h := (sh as BoxShape3D).size * 0.5
		for sx in [-1, 1]: for sy in [-1, 1]: for sz in [-1, 1]: out.append(cs.global_transform * Vector3(h.x * sx, h.y * sy, h.z * sz))
		return out
	if sh is ConvexPolygonShape3D:
		for p in (sh as ConvexPolygonShape3D).points: out.append(cs.global_transform * p)
		return out
	var dm := sh.get_debug_mesh()
	if dm == null: return out
	for s in dm.get_surface_count():
		var arr := dm.surface_get_arrays(s)
		for p in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array): out.append(cs.global_transform * p)
	return out

static func overshoot_of(b: Node) -> Dictionary:
	var pieces := _pieces(b)
	var worst := 0.0; var wshape := ""; var nshape := 0
	for c in b.get_children():
		if not (c is CollisionShape3D) or (c as CollisionShape3D).shape == null or (c as CollisionShape3D).disabled: continue
		nshape += 1
		if pieces.is_empty(): continue
		# (tf7a-1116) a collider that stands in for ANOTHER body's visible mesh (magwell's "SeatedMag" box = the seated mag, folded
		# into the gun: the mag still draws, as its own body) is measured against that body's mesh too
		var cov = (c as Node).get_meta("covered_by") if (c as Node).has_meta("covered_by") else null   # (lf7a) get_meta(k, null) = NO default in 4.x: ~2000 errors a propfit run
		var ps: Array = pieces + (_pieces(cov) if cov is Node and is_instance_valid(cov) else [])
		for pt in _shape_points(c):
			var d := INF
			for mi in ps: d = minf(d, _piece_dist(pt, mi))
			if d > worst: worst = d; wshape = "%s %s" % [c.name, c.shape.get_class()]
	return {"over_m": worst, "shape": wshape, "missing": nshape == 0 and not pieces.is_empty(), "pieces": pieces.size(), "shapes": nshape}

static func _jointed_ids(root: Node) -> Dictionary:
	var out := {}
	for j in root.find_children("*", "Joint3D", true, false):
		for np in [(j as Joint3D).node_a, (j as Joint3D).node_b]:
			var o = (j as Node).get_node_or_null(np) if np != NodePath("") else null
			if o: out[o.get_instance_id()] = true
	return out

static func audit_overshoot() -> Array:
	var root: Node = Engine.get_main_loop().root
	var jointed := _jointed_ids(root)
	var out := []
	for pid in Props._props:
		var p = Props._props[pid]
		if not is_instance_valid(p) or p.get_meta("broken", false): continue
		var r := overshoot_of(p)
		r["id"] = str(pid); r["path"] = str(p.get_path()).replace("/root/", "")
		r["on_joint"] = jointed.has(p.get_instance_id()); r["flag"] = p.get("jointed") == true
		r["kind"] = "jointed" if (r.on_joint or r.flag) else "prop"
		out.append(r)
	for bt in root.find_children("*", "Node3D", true, false):
		if bt.get_script() == null or not str(bt.get_script().resource_path).ends_with("press_button.gd"): continue
		var cb = bt.get("_cap_body")
		if cb == null or not is_instance_valid(cb): continue
		var r := overshoot_of(cb)
		r["id"] = "button:" + str(bt.name); r["path"] = str(bt.get_path()).replace("/root/", ""); r["kind"] = "button"
		out.append(r)
	return out

## every authored GRIP's reach (prop.gd grips[].reach, default GRIP_REACH): how far the reach sphere sticks out past the mesh
## (info — a grip reach only chooses WHERE a body already grabbed is held; whether it is grabbed is the palm sphere's call)
static func grip_reaches() -> Array:
	var out := []
	for pid in Props._props:
		var p = Props._props[pid]
		if not is_instance_valid(p): continue
		var gr = p.get("grips")
		if not (gr is Array) or (gr as Array).is_empty(): continue
		var pieces := _pieces(p)
		for g in gr:
			var at: Vector3 = (p as Node3D).global_transform * (g.at as Vector3)
			var depth := INF
			for mi in pieces: depth = minf(depth, _piece_dist(at, mi))
			var reach := float(g.get("reach", 0.10))
			out.append({"id": str(pid), "reach": reach, "grip_off_mesh_m": depth, "past_mesh_m": reach + (depth if depth < INF else 0.0)})
	return out

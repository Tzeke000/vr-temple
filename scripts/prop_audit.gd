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

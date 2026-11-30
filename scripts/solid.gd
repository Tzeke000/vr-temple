class_name Solid
## Make a visible mesh physically solid. Adds a StaticBody3D as a CHILD of the mesh so it
## follows any later move/rotate. Box = cheap AABB fit (good for blocks); trimesh = exact
## (static-only, good for odd shapes like rings/steps). Purely-decorative meshes (fireflies,
## glows, button caps) join group "decor" instead so the collision audit skips them.

static func box(mi: MeshInstance3D) -> StaticBody3D:
	var aabb := mi.mesh.get_aabb()
	var sh := BoxShape3D.new(); sh.size = aabb.size
	return _attach(mi, sh, aabb.get_center())

## (solid9-1123) the drawn mesh's CONVEX HULL — exact for frusta/drums/blocks (a tapered cylinder is NOT a CylinderShape)
static func hull(mi: MeshInstance3D) -> StaticBody3D:
	return _attach(mi, mi.mesh.create_convex_shape(true, false), Vector3.ZERO)

static func exact(mi: MeshInstance3D) -> StaticBody3D:
	return _attach(mi, mi.mesh.create_trimesh_shape(), Vector3.ZERO)

static func _attach(mi: MeshInstance3D, sh: Shape3D, at: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new(); cs.shape = sh; cs.position = at
	sb.add_child(cs)
	mi.add_child(sb)
	return sb

static func decor(n: Node) -> void:
	n.add_to_group("decor")

## (solid9-1123, DK-9-S) boxes drawn as [size, Transform3D (may carry a UNIFORM scale)] → ONE static body whose shapes ARE those
## boxes (scale baked into the box size — Jolt and scaled shapes don't mix), built off-tree. For batched meshes (one draw of many
## boxes) that still must be solid where they're drawn.
static func boxes(parts: Array, nm: String) -> StaticBody3D:
	var sb := StaticBody3D.new(); sb.name = nm; sb.collision_layer = 1; sb.collision_mask = 0
	for p in parts:
		var xf: Transform3D = p[1]
		var sc := xf.basis.get_scale()
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = (p[0] as Vector3) * sc; cs.shape = bs
		cs.transform = Transform3D(xf.basis.orthonormalized(), xf.origin); sb.add_child(cs)
	return sb

## (fix9a3-1124) how far to RAISE a tilted group of boxes ([size, centre] in the group's frame, `b` = the group's basis) so its
## lowest corner sits ON the surface its origin was put on instead of sinking into it. A leaned diagram set on a plinth top
## dipped its near edge ~4.6 cm into the plinth (water/fire W6/F6) — invisible until solid9 made the diagrams solid as drawn.
static func rest_lift(parts: Array, b: Basis) -> float:
	var lo := INF
	for p in parts:
		var h: Vector3 = (p[0] as Vector3) * 0.5; var c: Vector3 = p[1]
		for i in 8:
			var k := Vector3(h.x if i & 1 else -h.x, h.y if i & 2 else -h.y, h.z if i & 4 else -h.z)
			lo = minf(lo, (b * (c + k)).y)
	return maxf(0.0, -lo) if is_finite(lo) else 0.0

## visible, but not solid BY DESIGN — the solidity audit (solid_audit.gd) skips it and prints the reason
static func non_solid(n: Node, why: String) -> void:
	n.set_meta("non_solid", why)

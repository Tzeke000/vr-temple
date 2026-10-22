class_name Solid
## Make a visible mesh physically solid. Adds a StaticBody3D as a CHILD of the mesh so it
## follows any later move/rotate. Box = cheap AABB fit (good for blocks); trimesh = exact
## (static-only, good for odd shapes like rings/steps). Purely-decorative meshes (fireflies,
## glows, button caps) join group "decor" instead so the collision audit skips them.

static func box(mi: MeshInstance3D) -> StaticBody3D:
	var aabb := mi.mesh.get_aabb()
	var sh := BoxShape3D.new(); sh.size = aabb.size
	return _attach(mi, sh, aabb.get_center())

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

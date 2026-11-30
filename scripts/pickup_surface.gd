extends XRToolsFunctionPickup
## GRAB WHAT YOUR HAND IS ON (Zeke 10-29: "the grab part for this cube is BESIDE the cube", "I'm 4 inches away from the
## ball and it says I'm grabbing it", "I grabbed the orange one but it said I grabbed the yellow one").
## Research (Meta Interaction SDK grab specs; Unity XRI XRInteractableUtility; HurricaneVR grab points):
##   · the grab origin is ON THE PALM, not the controller's grip point (Meta: palm grab origin "on or near the surface
##     of the hand palm"); enter radius ≈ 0.08 m for a palm grab
##   · the candidate is chosen by the CLOSEST POINT ON ITS COLLIDER (XRI's volume/surface mode), not by the distance to
##     its origin — XR Tools picked the nearest ORIGIN inside a 12 cm sphere around the grip, so a ball whose centre was
##     closer won over the cube the hand was actually touching, and a 12 cm reach made a 4-inch gap a valid grab
## (10-30) this node now rides the collision hand ON THE VISIBLE PALM (rig_xr._hand_targets) — the grab sphere's centre is
## the palm surface you see. Before, it sat at aim × XR Tools' fixed palm guess — 11 cm off the palm on a runtime whose
## aim pose differs from that table (the "4 inches beside the cube"; harness xr/xr_palmgrab).
## RANGED grabs (pointing at something up to ranged_distance away) still aim like the laser: along the AIM pose.

func _physics_process(_delta: float) -> void:
	if _ranged_area and is_instance_valid(_controller):
		_ranged_area.global_transform = _controller.global_transform

## (9HF-9, Zeke 11-28 "floor gun pickup too hard") the aim is judged against the thing's nearest COLLIDER SURFACE, not its origin (BONELAB
## far-hovers the item's colliders): a shotgun's origin sits 0.30 m from its middle, so pointing AT it was > 5° off and never offered
## (harness unit/floor_pickup_unit F1). Off-aim = the smallest surface gap ÷ range, at the aim ray's points abreast of each collider.
func _get_closest_ranged() -> Node3D:
	if not is_instance_valid(_controller): return super._get_closest_ranged()
	var best: Node3D = null
	var best_k := tan(deg_to_rad(ranged_angle))
	var at := _controller.global_position; var fwd := -_controller.global_basis.z
	for o in _object_in_ranged_area:
		if not o.can_pick_up(self): continue
		for cs in o.get_children():                       # the body's own (coarse) colliders: an aim needs no hand-skin detail
			if not (cs is CollisionShape3D and cs.shape and not cs.disabled): continue
			var xf: Transform3D = (cs as Node3D).global_transform
			var inv := xf.affine_inverse(); var tc := fwd.dot(xf.origin - at)
			for dt in [-0.05, 0.0, 0.05]:
				var tj := clampf(tc + dt, 0.2, ranged_distance)
				var k := gap(cs.shape, inv * (at + fwd * tj)) / tj
				if k < best_k: best = o; best_k = k
	return best

func _get_closest_grab() -> Node3D:
	var best: Node3D = null
	var bd := INF
	var p := global_position
	for o in _object_in_grab_area:
		if not is_instance_valid(o) or not o.can_pick_up(self): continue
		var d := surface_dist(o, p)
		if d < bd:
			bd = d; best = o
	return best

## metres from `p` to the nearest point of `o`'s collision shapes (0 inside). No shapes: the origin distance.
static func surface_dist(o: Node3D, p: Vector3) -> float:
	var best := INF
	if o is CollisionObject3D:
		# (proxy8e-1123) what a HAND meets, in o's frame: a skinned gun's skin leaves (prop.hand_shape_xfs), else every collider under o
		var xfs: Array = o.hand_shape_xfs() if o.has_method("hand_shape_xfs") else []
		if xfs.is_empty():
			for cs in o.find_children("*", "CollisionShape3D", true, false): xfs.append([cs, o.global_transform.affine_inverse() * (cs as Node3D).global_transform])
		for e in xfs:
			var c := e[0] as CollisionShape3D
			if c.disabled or c.shape == null: continue
			best = minf(best, gap(c.shape, (o.global_transform * (e[1] as Transform3D)).affine_inverse() * p))
	if best == INF: best = o.global_position.distance_to(p)
	return best

## metres from `lp` (in the shape's frame) to the shape (0 inside). Box / sphere / capsule / cylinder exact, anything else its debug mesh's AABB.
static func gap(sh: Shape3D, lp: Vector3) -> float:
	if sh is BoxShape3D:
		var q: Vector3 = lp.abs() - (sh as BoxShape3D).size * 0.5
		return Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length()
	if sh is SphereShape3D: return maxf(lp.length() - (sh as SphereShape3D).radius, 0.0)
	if sh is CapsuleShape3D:
		var hh := maxf((sh as CapsuleShape3D).height * 0.5 - (sh as CapsuleShape3D).radius, 0.0)
		return maxf((lp - Vector3(0, clampf(lp.y, -hh, hh), 0)).length() - (sh as CapsuleShape3D).radius, 0.0)
	if sh is CylinderShape3D:
		var cy := sh as CylinderShape3D
		return Vector2(maxf(Vector2(lp.x, lp.z).length() - cy.radius, 0.0), maxf(absf(lp.y) - cy.height * 0.5, 0.0)).length()
	var m := sh.get_debug_mesh()
	if m == null: return INF
	var bb := m.get_aabb()
	return Vector3(clampf(lp.x, bb.position.x, bb.end.x), clampf(lp.y, bb.position.y, bb.end.y), clampf(lp.z, bb.position.z, bb.end.z)).distance_to(lp)

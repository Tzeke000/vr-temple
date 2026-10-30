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

func _get_closest_ranged() -> Node3D:
	if not is_instance_valid(_controller): return super._get_closest_ranged()
	var best: Node3D = null
	var best_dp := cos(deg_to_rad(ranged_angle))
	var fwd := -_controller.global_basis.z
	for o in _object_in_ranged_area:
		if not o.can_pick_up(self): continue
		var dp := fwd.dot((o.global_position - _controller.global_position).normalized())
		if dp > best_dp: best = o; best_dp = dp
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

## metres from `p` to the nearest point of `o`'s collision shapes (0 inside). Box / sphere / capsule / cylinder exact
## (in the shape's frame), anything else by its debug mesh's AABB. No shapes: the origin distance.
static func surface_dist(o: Node3D, p: Vector3) -> float:
	var best := INF
	if o is CollisionObject3D:
		for cs in o.find_children("*", "CollisionShape3D", true, false):
			var c := cs as CollisionShape3D
			if c.disabled or c.shape == null: continue
			var lp: Vector3 = c.global_transform.affine_inverse() * p
			var d := INF
			var sh := c.shape
			if sh is BoxShape3D:
				var q: Vector3 = lp.abs() - (sh as BoxShape3D).size * 0.5
				d = Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length()
			elif sh is SphereShape3D:
				d = maxf(lp.length() - (sh as SphereShape3D).radius, 0.0)
			elif sh is CapsuleShape3D:
				var cap := sh as CapsuleShape3D
				var hh := maxf(cap.height * 0.5 - cap.radius, 0.0)
				d = maxf((lp - Vector3(0, clampf(lp.y, -hh, hh), 0)).length() - cap.radius, 0.0)
			elif sh is CylinderShape3D:
				var cy := sh as CylinderShape3D
				var dr := maxf(Vector2(lp.x, lp.z).length() - cy.radius, 0.0); var dy := maxf(absf(lp.y) - cy.height * 0.5, 0.0)
				d = Vector2(dr, dy).length()
			else:
				var m := sh.get_debug_mesh()
				if m:
					var bb := m.get_aabb()
					var cl := Vector3(clampf(lp.x, bb.position.x, bb.end.x), clampf(lp.y, bb.position.y, bb.end.y), clampf(lp.z, bb.position.z, bb.end.z))
					d = cl.distance_to(lp)
			best = minf(best, d)
	if best == INF: best = o.global_position.distance_to(p)
	return best

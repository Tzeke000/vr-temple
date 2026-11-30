extends RefCounted
## PROJECTILE WALL GUARD (7A §4 class guard, w7a-water-1115, list: 7A). Zeke 11-15 21:03: "ICE BALL PASSES THROUGH THE WATER
## TEMPLE WALL — All walls should have collisions." The temple walls DO have colliders on WORLD (power_temple._merge_boxes);
## the hole was the ARM ZONE: ice (ICE_ARM_M 0.35 m) and water (PARCEL_ARM_M 0.25 m) skipped EVERY hit for their first
## metres — so the thrower's own hands/body don't catch it — and a ball thrown standing at a wall (or a fast one whose first
## tick already reached past the wall: an 18 m/s ball moves 0.2 m per 90 Hz tick, a 28 m/s icicle 0.31 m) flew through.
## Fire balls had the same hole (ARM_M 0.4 m). The rule now, for every projectile with an arm zone (water parcels, icicles/ice
## balls, fire balls; earth rocks + bullets sweep from the start — unit/water7a_unit G1/G2 audit all five): inside the arm zone the step is still checked against STATIC world geometry
## (StaticBody3D / AnimatableBody3D on WORLD — walls, floors, pillars), excluding the thrower's own bodies. Only players +
## loose props wait for the arm distance. PLAYER capsules (remote_avatar._body — an AnimatableBody3D on WORLD, also the
## thrower's own on a dedicated server) never count as a wall here.
const WORLD := 1

## (fix9d2-1128) THE per-tick projectile sweep (fire balls, ice, water parcels): a sphere of radius r moving p → p+step against
## `mask`, where its centre stops (null = nothing in the way). The cast starts 1 cm BACK along the flight (space the last tick
## swept): a tick that ENDS exactly touching a wall starts the next cast in contact, and Jolt's cast_motion ignores a shape it
## starts in — 800 m out float32 lands that a hair inside and the ball went THROUGH the wall (firepow B4). Guard:
## harness unit/sweep_contact_unit.gd.
static func sweep(space: PhysicsDirectSpaceState3D, p: Vector3, step: Vector3, r: float, mask: int, exclude: Array[RID] = []):
	var q := PhysicsShapeQueryParameters3D.new(); var sp := SphereShape3D.new(); sp.radius = r
	var back := step.normalized() * 0.01
	q.shape = sp; q.transform = Transform3D(Basis(), p - back); q.motion = step + back; q.collision_mask = mask; q.exclude = exclude
	var cm := space.cast_motion(q)
	if cm.is_empty() or float(cm[1]) >= 1.0: return null
	return p - back + (step + back) * float(cm[0])

## the first static-world point the sphere (radius r) centre meets moving p → p+step: Vector3 | null
static func wall_hit(space: PhysicsDirectSpaceState3D, p: Vector3, step: Vector3, r: float, exclude: Array[RID] = []):
	if space == null or step.length() < 1e-6 or not p.is_finite(): return null
	var d := step.normalized()
	var q := PhysicsRayQueryParameters3D.create(p, p + step + d * r, WORLD)
	q.exclude = exclude; q.hit_from_inside = false
	for i in 4:                                              # skip non-static WORLD things (other players' capsules), ≤ 4 deep
		var h := space.intersect_ray(q)
		if h.is_empty(): return null
		var c = h.collider
		var par = (c as Node).get_parent() if c is Node else null
		var is_player: bool = par != null and par.get("_body") == c           # a remote_avatar capsule (AnimatableBody3D on WORLD)
		if (c is StaticBody3D or c is AnimatableBody3D) and not is_player:
			return (h.position as Vector3) - d * minf(r, p.distance_to(h.position))
		var ex: Array[RID] = q.exclude; ex.append(h.rid); q.exclude = ex
	return null

## my own collision bodies on this peer (the local player's body + anything in group "my_body") — a projectile I threw ignores them
static func my_body_rids() -> Array[RID]:
	var out: Array[RID] = []
	var w = Net.world if Net and "world" in Net else null
	var p = w.player if w != null and is_instance_valid(w) and "player" in w else null
	if p == null or not is_instance_valid(p): return out
	if p is CollisionObject3D: out.append((p as CollisionObject3D).get_rid())
	var b = p.get("body")
	if b != null and is_instance_valid(b) and b is CollisionObject3D: out.append((b as CollisionObject3D).get_rid())
	var tree := (p as Node).get_tree()
	if tree:
		for n in tree.get_nodes_in_group("my_body"): if n is CollisionObject3D: out.append((n as CollisionObject3D).get_rid())
	return out

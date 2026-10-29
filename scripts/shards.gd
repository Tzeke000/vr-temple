extends RefCounted
## REAL FRAGMENTS (field test 10-26 P0: "breakables leave only COSMETIC shards → pickable, web-able fragments"; research
## water_fracture_cutting §3). A broken thing becomes N real RIGID pieces that split ITS volume and ITS mass:
##  · cells: the object's own box split by jittered random planes (a cheap Voronoi), each shrunk 8 % and its corners jittered
##    so the pieces look broken, built as CONVEX HULLS (good, stable Jolt colliders)
##  · mass = the object's mass × the piece's share of the volume (so a heavy pot gives heavy shards)
##  · velocity = the object's own velocity at the break + a small burst away from the impact (0.4–1.4 m/s) — NOT the old
##    v·0.3 + ±15 rad/s spin; siblings ignore each other for 0.3 s so they don't explode apart from overlap at spawn
##  · layer PROPS ⇒ hands grab them (XR Tools pickable), they knock things, they float/sink by density, magnets take steel ones
##  · local to each client (seeded so everyone sees the same burst); a budget of BUDGET live pieces, oldest go first; they
##    sleep and disappear after LIFE_S (pieces you're holding stay until you let go)
## Counts by family: glass 12, ceramic 9, stone 6, wood 5, other 6.

const BUDGET := 40
const LIFE_S := 60.0
const PICKABLE := preload("res://addons/godot-xr-tools/objects/pickable.gd")
static var _live: Array = []

static func count_for(fam: String) -> int:
	return {"glass": 12, "ceramic": 9, "stone": 6, "wood": 5}.get(fam, 6)

## the object's local box (AABB of its meshes in its own frame)
static func _local_box(p: Node3D) -> AABB:
	# (10-29, Zeke: "every time you break one of these glasses it spawns GIGANTIC glass cubes") — the box took EVERY mesh under
	# the prop, hidden stand-ins and big attached effects included (a pour stream / ripple disc on the water-bar glasses), so
	# the cells were metres wide. Now: VISIBLE meshes only, clipped to the prop's own COLLISION box (+10 %).
	var box := AABB(); var first := true
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.is_visible_in_tree(): continue
		var xf: Transform3D = p.global_transform.affine_inverse() * m.global_transform
		var bb: AABB = xf * m.get_aabb()
		box = bb if first else box.merge(bb); first = false
	var cbox := AABB(); var cfirst := true
	for c in p.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape != null:
			var dm := (c as CollisionShape3D).shape.get_debug_mesh()
			if dm == null: continue
			var cb: AABB = (c as Node3D).transform * dm.get_aabb()
			cbox = cb if cfirst else cbox.merge(cb); cfirst = false
	if not cfirst:
		var lim := cbox.grow(maxf(cbox.size.length() * 0.05, 0.005))
		box = lim if first else (box.intersection(lim) if box.intersects(lim) else lim)
	if first and cfirst: box = AABB(Vector3(-0.05, -0.05, -0.05), Vector3(0.1, 0.1, 0.1))
	return box

## split a box into n cells by random planes along its longest axis (seeded)
static func _cells(box: AABB, n: int, rng: RandomNumberGenerator) -> Array:
	var cells := [box]
	while cells.size() < n:
		var big := 0
		for i in cells.size(): if (cells[i] as AABB).get_volume() > (cells[big] as AABB).get_volume(): big = i
		var c: AABB = cells[big]
		var ax := 0
		if c.size.y > c.size[ax]: ax = 1
		if c.size.z > c.size[ax]: ax = 2
		var cut := rng.randf_range(0.35, 0.65)
		var a := c; var b := c
		a.size[ax] = c.size[ax] * cut
		b.position[ax] = c.position[ax] + a.size[ax]; b.size[ax] = c.size[ax] - a.size[ax]
		cells.remove_at(big); cells.append(a); cells.append(b)
	return cells

static func spawn(p: RigidBody3D, at: Vector3, v: Vector3, seed: int, fam: String, look: Material) -> Array:
	var rng := RandomNumberGenerator.new(); rng.seed = seed
	var box := _local_box(p)
	var n := count_for(fam)
	var cells := _cells(box, n, rng)
	var total_v := 0.0
	for c in cells: total_v += (c as AABB).get_volume()
	var root: Node = p.get_parent()
	var xf: Transform3D = p.global_transform
	var made: Array = []
	for c in cells:
		var cell: AABB = c
		var pts := PackedVector3Array()
		var ctr := cell.get_center()
		for i in 8:                                              # the 8 corners, shrunk + jittered ⇒ a broken chunk
			var corner := cell.get_endpoint(i)
			var j := Vector3(rng.randf_range(-0.25, 0.25), rng.randf_range(-0.25, 0.25), rng.randf_range(-0.25, 0.25)) * cell.size
			pts.append(ctr + (corner - ctr) * 0.92 + j * 0.3 - ctr)
		for i in 2:                                              # + a couple of points poking out of the faces
			pts.append(Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * cell.size * 0.9)
		var hull := ConvexPolygonShape3D.new(); hull.points = pts; hull.margin = 0.001
		var b := RigidBody3D.new(); b.set_script(PICKABLE)
		var cs := CollisionShape3D.new(); cs.shape = hull; b.add_child(cs)
		var mi := MeshInstance3D.new(); mi.mesh = hull.get_debug_mesh(); mi.material_override = look; b.add_child(mi)
		var share: float = cell.get_volume() / maxf(total_v, 1e-9)
		b.mass = maxf(p.mass * share, 0.003)
		b.physics_material_override = p.physics_material_override
		b.collision_layer = Layers.PROPS
		b.collision_mask = Layers.PROP_MASK
		b.continuous_cd = true
		b.set_meta("shard_of", str(p.get("prop_id")))
		b.set_meta("born", Time.get_ticks_msec())
		root.add_child(b)
		b.global_transform = Transform3D(xf.basis.orthonormalized(), xf * ctr)
		var away: Vector3 = (b.global_position - at)
		away = away.normalized() if away.length() > 1e-3 else Vector3.UP
		b.linear_velocity = v + away * rng.randf_range(0.4, 1.4)
		b.angular_velocity = Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		made.append(b)
	# siblings start overlapping-free for 0.3 s (no depenetration "explosions"), then collide normally
	for i in made.size():
		for j in range(i + 1, made.size()): (made[i] as RigidBody3D).add_collision_exception_with(made[j])
	var tree := p.get_tree()
	tree.create_timer(0.3).timeout.connect(func():
		for i in made.size():
			for j in range(i + 1, made.size()):
				if is_instance_valid(made[i]) and is_instance_valid(made[j]): (made[i] as RigidBody3D).remove_collision_exception_with(made[j]))
	for b in made:
		_live.append(b)
		tree.create_timer(LIFE_S).timeout.connect(func(): _retire(b))
	while _live.size() > BUDGET: _retire(_live[0])
	return made

static func _retire(b) -> void:
	_live.erase(b)
	if not is_instance_valid(b): return
	if b.has_method("is_picked_up") and b.is_picked_up():           # held: it stays until let go
		b.dropped.connect(func(_x): if is_instance_valid(b): b.queue_free(), CONNECT_ONE_SHOT); return
	b.queue_free()

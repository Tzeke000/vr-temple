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

## ── SHAPE-TRUE FRACTURE (10-31, Zeke 10-29: "the pieces don't look like the ORIGINAL object — a broken cup's shards should be
## curved pieces of THAT cup … a MUG → curved pieces + the HANDLE splits … take whatever the object is and break THAT — make
## RANDOM CRACKS across it and the cracks define the pieces"; "the pieces are different colours of blue" — spec §4 P1
## "material- and geometry-specific fracture meshes"). The object's OWN surface is cut into Voronoi cells: n seeds in its
## box (half of them clustered round the impact — real glass shatters finer where it's hit), every triangle of the visible
## model goes to its nearest seed, so a cell's piece is a patch of the real shell — curved glass from a glass, a rim wedge
## from a plate, the handle (or half of it) from a mug — drawn with the object's own materials (its exact colour + gloss),
## colliding as the convex hull of that patch, weighing its share of the surface. Cracks run along triangle edges (a jagged
## line, like a real crack front). No model mesh (a primitive prop) ⇒ the old box cells. ~1–9 k triangles: a few ms.
const MESH_MIN_TRIS := 3
static func _model_surfaces(p: Node3D) -> Array:
	var out := []
	var inv := p.global_transform.affine_inverse()
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.visible or m.top_level or m.mesh is PrimitiveMesh: continue
		var skip := false
		var n: Node = m.get_parent()
		while n != null and n != p:                           # a liquid / pour stream / effect under the prop isn't the object;
			if n.has_method("capacity") or (n is Node3D and ((n as Node3D).top_level or not (n as Node3D).visible)): skip = true; break
			n = n.get_parent()                                # (visible BELOW the prop: Breaks hides the prop itself first)
		if skip: continue
		var xf: Transform3D = inv * m.global_transform
		for si in m.mesh.get_surface_count():
			if m.mesh.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES: continue
			var a := m.mesh.surface_get_arrays(si)
			var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var lv := PackedVector3Array(); lv.resize(vs.size())
			for i in vs.size(): lv[i] = xf * vs[i]
			var ln := PackedVector3Array()
			if a[Mesh.ARRAY_NORMAL] != null:
				var ns: PackedVector3Array = a[Mesh.ARRAY_NORMAL]; ln.resize(ns.size())
				for i in ns.size(): ln[i] = (xf.basis * ns[i]).normalized()
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vs.size()))
			out.append({"v": lv, "n": ln, "uv": a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array(),
				"i": idx, "mat": m.get_active_material(si)})
	return out

## the pieces of the object's own surface: [{surfs: [{mat, v, n, uv}], centre, area, pts}] in the prop's local frame
static func mesh_pieces(p: Node3D, n: int, at_local: Vector3, rng: RandomNumberGenerator) -> Array:
	var surfs := _model_surfaces(p)
	if surfs.is_empty(): return []
	var box := _local_box(p)
	var seeds := PackedVector3Array()
	var hit := at_local.clamp(box.position, box.end)
	for k in n:
		var sp: Vector3
		if k < (n * 2) / 3: sp = hit + Vector3(rng.randfn(0, 0.15), rng.randfn(0, 0.15), rng.randfn(0, 0.15)) * box.size
		else: sp = box.position + Vector3(rng.randf(), rng.randf(), rng.randf()) * box.size
		seeds.append(sp.clamp(box.position, box.end))
	var pieces := []
	for k in n: pieces.append({"surfs": {}, "area": 0.0, "c": Vector3.ZERO})
	for si in surfs.size():
		var S: Dictionary = surfs[si]
		var CA: Array = _centroids(p, si, S)                  # [centroids, areas] — cached per prop (it breaks again after respawn)
		var CT: PackedVector3Array = CA[0]; var AR: PackedFloat32Array = CA[1]
		for ti in CT.size():
			var ctr: Vector3 = CT[ti]
			var best := 0; var bd := INF
			for k in n:
				var d := ctr.distance_squared_to(seeds[k])
				if d < bd: bd = d; best = k
			var P: Dictionary = pieces[best]
			if not P.surfs.has(si): P.surfs[si] = []             # (a plain Array: a Packed array out of a Dictionary is a COPY)
			(P.surfs[si] as Array).append(ti * 3)
			var ar: float = AR[ti]
			P.area += ar; P.c += ctr * ar
	var out := []
	for P in pieces:
		var nt := 0
		for si in P.surfs: nt += (P.surfs[si] as Array).size()
		if nt < MESH_MIN_TRIS or P.area <= 0.0: continue
		P.c /= P.area
		var built := []; var pts := PackedVector3Array()
		for si in P.surfs:
			var S: Dictionary = surfs[si]
			var V: PackedVector3Array = S.v; var N: PackedVector3Array = S.n; var UV: PackedVector2Array = S.uv; var I: PackedInt32Array = S.i
			var ov := PackedVector3Array(); var on := PackedVector3Array(); var ouv := PackedVector2Array()
			for t in P.surfs[si]:
				for q in 3:
					var vi: int = I[t + q]
					ov.append(V[vi] - P.c)
					if N.size() > vi: on.append(N[vi])
					if UV.size() > vi: ouv.append(UV[vi])
			built.append({"mat": S.mat, "v": ov, "n": on if on.size() == ov.size() else PackedVector3Array(), "uv": ouv if ouv.size() == ov.size() else PackedVector2Array()})
			var stride: int = maxi(1, ov.size() / 96)
			for j in range(0, ov.size(), stride): pts.append(ov[j])
		out.append({"surfs": built, "centre": P.c, "area": P.area, "pts": pts})
	return out

static var _ctr_cache := {}          ## "prop instance id:surface" -> [centroids, areas] (prop-local; props don't change shape)
static func _centroids(p: Node, si: int, S: Dictionary) -> Array:
	var key := "%d:%d:%d" % [p.get_instance_id(), si, (S.i as PackedInt32Array).size()]
	if _ctr_cache.has(key): return _ctr_cache[key]
	var V: PackedVector3Array = S.v; var I: PackedInt32Array = S.i
	var CT := PackedVector3Array(); var AR := PackedFloat32Array()
	CT.resize(I.size() / 3); AR.resize(I.size() / 3)
	for t in range(0, I.size() - 2, 3):
		var a: Vector3 = V[I[t]]; var b: Vector3 = V[I[t + 1]]; var c: Vector3 = V[I[t + 2]]
		CT[t / 3] = (a + b + c) / 3.0; AR[t / 3] = (b - a).cross(c - a).length() * 0.5
	if _ctr_cache.size() > 256: _ctr_cache.clear()
	_ctr_cache[key] = [CT, AR]
	return _ctr_cache[key]

static func _piece_mesh(P: Dictionary) -> ArrayMesh:
	var am := ArrayMesh.new()
	for S in P.surfs:
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = S.v
		if (S.n as PackedVector3Array).size() > 0: arr[Mesh.ARRAY_NORMAL] = S.n
		if (S.uv as PackedVector2Array).size() > 0: arr[Mesh.ARRAY_TEX_UV] = S.uv
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mt = S.mat
		if mt is BaseMaterial3D:                               # a shell piece is seen from inside too
			mt = (mt as BaseMaterial3D).duplicate(); (mt as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
		if mt: am.surface_set_material(am.get_surface_count() - 1, mt)
	return am

static var last_mode := ""          ## (tests) "mesh" | "box" — how the last break was cut
static var last_ms := 0.0           ## (tests) how long cutting it took

static func spawn(p: RigidBody3D, at: Vector3, v: Vector3, seed: int, fam: String, look: Material) -> Array:
	var rng := RandomNumberGenerator.new(); rng.seed = seed
	var t0 := Time.get_ticks_usec()
	var mp := mesh_pieces(p, count_for(fam), p.to_local(at), rng)
	if not mp.is_empty():
		last_mode = "mesh"; last_ms = (Time.get_ticks_usec() - t0) / 1000.0
		return _spawn_pieces(p, at, v, rng, mp)
	last_mode = "box"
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

static func _spawn_pieces(p: RigidBody3D, at: Vector3, v: Vector3, rng: RandomNumberGenerator, mp: Array) -> Array:
	var total_a := 0.0
	for P in mp: total_a += float(P.area)
	var root: Node = p.get_parent()
	var xf: Transform3D = p.global_transform
	var made: Array = []
	for P in mp:
		var hull := ConvexPolygonShape3D.new(); hull.points = P.pts; hull.margin = 0.001
		var b := RigidBody3D.new(); b.set_script(PICKABLE)
		var cs := CollisionShape3D.new(); cs.shape = hull; b.add_child(cs)
		var mi := MeshInstance3D.new(); mi.mesh = _piece_mesh(P); b.add_child(mi)
		b.mass = maxf(p.mass * float(P.area) / maxf(total_a, 1e-9), 0.003)
		b.physics_material_override = p.physics_material_override
		b.collision_layer = Layers.PROPS
		b.collision_mask = Layers.PROP_MASK
		b.continuous_cd = true
		b.set_meta("shard_of", str(p.get("prop_id")))
		b.set_meta("born", Time.get_ticks_msec())
		b.set_meta("shard_area", float(P.area))
		root.add_child(b)
		b.global_transform = Transform3D(xf.basis.orthonormalized(), xf * (P.centre as Vector3))
		var away: Vector3 = (b.global_position - at)
		away = away.normalized() if away.length() > 1e-3 else Vector3.UP
		b.linear_velocity = v + away * rng.randf_range(0.4, 1.4)
		b.angular_velocity = Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		made.append(b)
	return _settle_and_budget(p, made)

static func _settle_and_budget(p: Node, made: Array) -> Array:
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

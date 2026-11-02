extends SceneTree
## SHAPE-TRUE FRACTURE unit suite (10-31, Zeke 10-29 in VR: "the shards don't look like the ORIGINAL object — a cup's should be
## CURVED pieces of THAT cup, a mug's handle splits … make random cracks across it and the cracks define the pieces"; "the
## pieces are different colours of blue"; spec §4 P1 "material- and geometry-specific fracture meshes"). shards.gd cuts the
## object's OWN surface into Voronoi cells. Headless can't draw, but it can cut, weigh and check the pieces.
##   godot --headless --path <project> -s <harness>/unit/fracture_unit.gd
var Shards
var fails := 0
func t(name: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + name); if not ok: fails += 1

func _prop(model: String, mat: String, kg: float, at: Vector3) -> RigidBody3D:
	var p := RigidBody3D.new(); p.set_script(load("res://scripts/prop.gd"))
	p.prop_id = "fx_" + model.get_file().get_basename(); p.model_path = model; p.material_name = mat; p.mass_kg = kg
	root.add_child(p); p.global_position = at
	return p

static func _cell(v: Vector3) -> Vector3i: return Vector3i(floori(v.x * 500.0), floori(v.y * 500.0), floori(v.z * 500.0))   # 2 mm
static func _on(grid: Dictionary, v: Vector3) -> bool:       # a source vertex within 0.1 mm of v?
	var c := _cell(v)
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				for w in grid.get(c + Vector3i(dx, dy, dz), []):
					if (w as Vector3).distance_to(v) < 1e-4: return true
	return false

func _init() -> void:
	await process_frame
	Shards = load("res://scripts/shards.gd")                # (load, not preload: XR Tools' scripts need the autoloads first)
	var floor_ := StaticBody3D.new(); var fc := CollisionShape3D.new(); var fb := BoxShape3D.new(); fb.size = Vector3(20, 1, 20)
	fc.shape = fb; floor_.add_child(fc); root.add_child(floor_); floor_.position = Vector3(0, -0.5, 0)
	var cases := [["res://props/mug/mug.glb", "ceramic", 0.33], ["res://props/pint_glass/pint_glass.glb", "glass", 0.4],
		["res://props/dinner_plate/dinner_plate.glb", "ceramic", 0.6], ["res://props/wine_bottle/wine_bottle.glb", "glass", 0.5],
		["res://props/potion_flask/potion_flask.glb", "glass", 0.3]]
	var props := []
	for i in cases.size():
		var c: Array = cases[i]
		props.append(_prop(c[0], c[1], c[2], Vector3(i * 1.0, 0.5, 0)))
	for k in 6: await physics_frame
	var worst_ms := 0.0; var worst_again := 0.0
	# (bugpass2 11-01) F8 judges the cut on the thread's CPU clock (Shards.last_cpu_ms); wall time also counts the OS running
	# other processes — under load it failed with the same code (puddlelag 10-31, main + branch). Wall ms printed beside it
	Shards.measure_cpu = true
	var wall_ms := 0.0; var wall_again := 0.0
	for i in cases.size():
		var p: RigidBody3D = props[i]; var c: Array = cases[i]; var nm: String = str(c[0]).get_file().get_basename()
		# the source surface: every triangle vertex (prop-local) + total area + the materials it's drawn with
		var surfs: Array = Shards._model_surfaces(p)
		var keys := {}; var area := 0.0; var mats := []
		for S in surfs:
			var V: PackedVector3Array = S.v; var I: PackedInt32Array = S.i
			for j in I.size():
				var cc := _cell(V[I[j]])
				if not keys.has(cc): keys[cc] = []
				keys[cc].append(V[I[j]])
			for tt in range(0, I.size() - 2, 3): area += (V[I[tt + 1]] - V[I[tt]]).cross(V[I[tt + 2]] - V[I[tt]]).length() * 0.5
			mats.append(S.mat)
		var hit := p.global_position + Vector3(0.03, 0.02, 0.0)
		var made: Array = Shards.spawn(p, hit, Vector3.ZERO, 1234 + i, str(c[1]), null)
		worst_ms = maxf(worst_ms, Shards.last_cpu_ms if Shards.last_cpu_ms >= 0.0 else Shards.last_ms); wall_ms = maxf(wall_ms, Shards.last_ms)
		var a_sum := 0.0; var kg := 0.0; var on_surface := 0; var verts := 0; var mat_ok := true; var curved := 0; var near := []
		for b in made:
			a_sum += float(b.get_meta("shard_area", 0.0)); kg += (b as RigidBody3D).mass
			var mi: MeshInstance3D = null
			for ch in b.get_children(): if ch is MeshInstance3D: mi = ch
			var lx: Transform3D = p.global_transform.affine_inverse() * (b as Node3D).global_transform
			var nmin := Vector3.ZERO; var spread := 0.0; var first := true
			for si in mi.mesh.get_surface_count():
				var arr: Array = mi.mesh.surface_get_arrays(si)
				for v in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array):
					verts += 1; if _on(keys, lx * v): on_surface += 1
				if arr[Mesh.ARRAY_NORMAL] != null:
					for nn in (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array):
						if first: nmin = nn; first = false
						else: spread = maxf(spread, rad_to_deg(nmin.angle_to(nn)))
				var sm = mi.mesh.surface_get_material(si)
				var src_ok := false
				for m0 in mats:
					if m0 == null and sm == null: src_ok = true
					elif m0 is BaseMaterial3D and sm is BaseMaterial3D and (m0 as BaseMaterial3D).albedo_color.is_equal_approx((sm as BaseMaterial3D).albedo_color): src_ok = true
					elif m0 != null and m0 == sm: src_ok = true
				if not src_ok: mat_ok = false
			if spread > 25.0: curved += 1
			near.append([(b as Node3D).global_position.distance_to(hit), float(b.get_meta("shard_area", 0.0))])
		near.sort_custom(func(x, y): return x[0] < y[0])
		var third: int = maxi(1, near.size() / 3)
		var a_near := 0.0; var a_far := 0.0
		for k in third: a_near += near[k][1]; a_far += near[near.size() - 1 - k][1]
		print("%s: %d pieces (%s, %.1f ms), area %.5f / %.5f m², %d/%d verts on the surface, %d curved (normals spread > 25°), near/far area %.5f/%.5f, kg %.3f/%.3f" % [
			nm, made.size(), Shards.last_mode, Shards.last_ms, a_sum, area, on_surface, verts, curved, a_near, a_far, kg, p.mass])
		t("F1 %s: cut from its OWN mesh (not box cells): %d pieces" % [nm, made.size()], Shards.last_mode == "mesh" and made.size() >= 4)
		t("F2 %s: the pieces cover its whole surface (area %.4f of %.4f m², ±1 %%)" % [nm, a_sum, area], absf(a_sum - area) <= 0.01 * area)
		t("F3 %s: every shard vertex is a vertex of the real object's surface (%d / %d)" % [nm, on_surface, verts], verts > 0 and on_surface == verts)
		t("F4 %s: shards are drawn with the object's own material(s) — its exact colour + gloss" % nm, mat_ok)
		t("F5 %s: shards weigh the object's mass between them (%.3f of %.3f kg)" % [nm, kg, p.mass], absf(kg - p.mass) <= 0.02 * p.mass + 0.003 * made.size())
		if nm in ["mug", "pint_glass", "wine_bottle"]:
			t("F6 %s: the pieces are CURVED pieces of the shell, not flat boxes (%d of %d bend > 25°)" % [nm, curved, made.size()], curved * 2 >= made.size())
		for b in made: if is_instance_valid(b): b.queue_free()
		for extra in 3:                                      # the near/far contrast over 3 more breaks (one break of 9 pieces is noisy)
			var m2: Array = Shards.spawn(p, hit, Vector3.ZERO, 777 + 31 * extra + i, str(c[1]), null)
			worst_again = maxf(worst_again, Shards.last_cpu_ms if Shards.last_cpu_ms >= 0.0 else Shards.last_ms); wall_again = maxf(wall_again, Shards.last_ms)
			var nr := []
			for b in m2: nr.append([(b as Node3D).global_position.distance_to(hit), float(b.get_meta("shard_area", 0.0))])
			nr.sort_custom(func(x, y): return x[0] < y[0])
			var th: int = maxi(1, nr.size() / 3)
			for k in th: a_near += nr[k][1]; a_far += nr[nr.size() - 1 - k][1]
			for b in m2: if is_instance_valid(b): b.queue_free()
		t("F7 %s: finer where it was hit (over 4 breaks the nearest third of the pieces add up smaller than the farthest third: %.4f < %.4f m²)" % [nm, a_near, a_far], a_near < a_far)
	print("F8 wall clock (for comparison — includes time the OS ran other processes): first %.1f ms, repeat %.1f ms" % [wall_ms, wall_again])
	t("F8 cutting is quick (thread CPU time): slowest FIRST break of a prop %.1f ms (≤ 40; up to 9 k triangles), slowest repeat break %.1f ms (≤ 30)" % [worst_ms, worst_again], worst_ms <= 40.0 and worst_again <= 30.0)
	# a primitive prop (no model) still breaks the old way: box cells
	var q := RigidBody3D.new(); q.set_script(load("res://scripts/prop.gd")); q.prop_id = "fx_box"; q.shape_kind = "box"; q.size = Vector3(0.1, 0.1, 0.1)
	q.material_name = "glass"; root.add_child(q); q.global_position = Vector3(-2, 0.5, 0)
	for k in 3: await physics_frame
	var mb: Array = Shards.spawn(q, q.global_position, Vector3.ZERO, 7, "glass", StandardMaterial3D.new())
	t("F9 a primitive prop (no model) still breaks into box cells (%s, %d pieces)" % [Shards.last_mode, mb.size()], Shards.last_mode == "box" and mb.size() >= 6)
	# (10-31 puddle lag) a real break cuts on a WORKER THREAD (spawn_async): the same seed must give the SAME pieces as spawn()
	if Shards.has_method("spawn_async"):
		var pg: RigidBody3D = props[1]; var hit2 := pg.global_position + Vector3(0.03, 0.02, 0.0)
		var sync_: Array = Shards.spawn(pg, hit2, Vector3(0.5, -2.0, 0.0), 4242, "glass", null)
		var sig := func(arr: Array) -> Array:
			var o := []
			for b in arr: o.append([snappedf((b as RigidBody3D).mass, 1e-6), (b as Node3D).global_position.snappedf(1e-5), (b as RigidBody3D).linear_velocity.snappedf(1e-5)])
			return o
		var s1: Array = sig.call(sync_)
		for b in sync_: if is_instance_valid(b): b.queue_free()
		var got := {"made": null}
		Shards.spawn_async(pg, hit2, Vector3(0.5, -2.0, 0.0), 4242, "glass", null, func(m: Array): got.made = m)
		var waited := 0
		while got.made == null and waited < 120: await process_frame; waited += 1
		var s2: Array = sig.call(got.made) if got.made != null else []
		t("F10 the threaded cut (spawn_async) gives the same pieces as spawn() — masses, places, velocities (%d vs %d, ready after %d frames)" % [s1.size(), s2.size(), waited],
			s1.size() > 0 and s1 == s2 and Shards.pending == 0)
	print("RESULTS fails=%d" % fails)
	quit(1 if fails else 0)

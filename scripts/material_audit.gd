extends RefCounted
## MATERIAL AUDIT (DK-96 guard, OFFLINE TESTS ONLY — rig_iris "materials_audit"; harness/materials.py judges it).
## Zeke 11-12/13: "everything that happens to be wood automatically gets the properties of wood … the SIZE decides the
## WEIGHT"; "a cubic area of brick is different than a cubic thing of wood". This reports, for the built world:
##  · every PROP: its material (and whether the registry knows it), its class, mass vs density × its REAL collider volume
##    (point-sampled inside its own collision shapes — not a guessed box), the friction/bounce it carries vs its material's,
##    the pierce row a blade would meet, declared overrides (meta "mass_why" / "material_why")
##  · every STATIC body (world layer): the material it names (meta "material"/"surface") and whether its PhysicsMaterial is
##    that material's registry surface row.
const Materials = preload("res://scripts/materials.gd")
const GRID := 14                        ## samples per axis (14³ = 2744 points per prop; a box-filling shape errs < 2 %)

## the collider volume of a body, m³: a regular grid of points over its shapes' box, counted inside ITS OWN shapes
static func collider_volume(b: CollisionObject3D) -> float:
	var space := b.get_world_3d().direct_space_state
	var bx := b.global_transform; var inv := bx.affine_inverse()
	var box := AABB(); var first := true                   # in the BODY's own frame (a sword lying diagonally stays tight)
	for cs in b.find_children("*", "CollisionShape3D", false, false):
		if cs.shape == null or cs.disabled: continue
		var dm: Mesh = cs.shape.get_debug_mesh()
		if dm == null: continue
		var ab: AABB = (inv * cs.global_transform) * dm.get_aabb()
		box = ab if first else box.merge(ab); first = false
	if first or box.get_volume() <= 0.0: return 0.0
	var q := PhysicsPointQueryParameters3D.new()
	q.collision_mask = b.collision_layer if b.collision_layer != 0 else 0xFFFFFFFF
	q.collide_with_areas = false; q.collide_with_bodies = true
	var inside := 0
	var st := box.size / GRID
	var rid := b.get_rid()
	for i in GRID:
		for j in GRID:
			for k in GRID:
				q.position = bx * (box.position + Vector3((i + 0.5) * st.x, (j + 0.5) * st.y, (k + 0.5) * st.z))
				for h in space.intersect_point(q, 32):
					if h.rid == rid: inside += 1; break
	return box.get_volume() * float(inside) / float(GRID * GRID * GRID)

## the volume ENCLOSED by a body's drawn meshes, m³ (signed tetrahedra over every triangle — exact for a closed mesh; an open
## one (a single-sided sheet) reads low, so it is reported next to the collider volume, never alone). Hidden COL_ proxies
## are already gone from a built prop.
static func mesh_volume(b: Node3D) -> float:
	var inv := b.global_transform.affine_inverse()
	var v := 0.0
	for mi in b.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh
		if m == null or not (mi as MeshInstance3D).visible: continue
		var xf: Transform3D = inv * (mi as MeshInstance3D).global_transform
		var part := 0.0
		for si in m.get_surface_count():
			if m.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES: continue
			var arr := m.surface_get_arrays(si)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ix = arr[Mesh.ARRAY_INDEX]
			if ix is PackedInt32Array and (ix as PackedInt32Array).size() > 0:
				for t in range(0, ix.size() - 2, 3):
					part += (xf * vs[ix[t]]).dot((xf * vs[ix[t + 1]]).cross(xf * vs[ix[t + 2]]))
			else:
				for t in range(0, vs.size() - 2, 3):
					part += (xf * vs[t]).dot((xf * vs[t + 1]).cross(xf * vs[t + 2]))
		v += absf(part) / 6.0
	return v

## the mass the RULE gives a prop: density × collider volume (× its declared shell fraction); a BUILT prop of several parts
## sums each part's own density × volume (prop.gd records that as meta "rule_kg" while it builds)
static func rule_mass(p) -> Dictionary:
	if p.has_meta("rule_kg") and str(p.model_path) == "":     # a primitive or BUILT prop: its exact size × density (× shell fraction)
		return {"kg": float(p.get_meta("rule_kg")), "vol": -1.0, "how": "parts" if not (p.parts as Array).is_empty() else "primitive"}
	var v := collider_volume(p)
	var h: float = p.hollow if p.hollow > 0.0 else 1.0
	return {"kg": v * Materials.density(str(p.material_name)) * h, "vol": v, "how": "collider×density" + ("×hollow" if p.hollow > 0.0 else "")}

static func props(all: Dictionary, with_volume := true) -> Dictionary:
	var out := {}
	for pid in all:
		var p = all[pid]
		if not is_instance_valid(p): continue
		var m := str(p.material_name)
		var pm: PhysicsMaterial = p.physics_material_override
		var row := {"mat": m, "known": Materials.known(m), "cls": Materials.cls(m), "id": Materials.resolve(m),
			"kg": snappedf(p.mass, 0.0001), "mass_kg": p.mass_kg, "mass_model": not (p.mass_model as Array).is_empty(),
			"mass_why": str(p.get("mass_why") if p.get("mass_why") != null else ""), "material_why": str(p.get("material_why") if p.get("material_why") != null else ""),
			"shell_kg": float(p.get_meta("shell_kg", -1.0)),
			"model": str(p.model_path), "parts": (p.parts as Array).size(), "hollow": p.hollow, "finish": str(p.finish),
			"f": snappedf(pm.friction, 0.0001) if pm else -1.0, "b": snappedf(pm.bounce, 0.0001) if pm else -1.0,
			"absorb": pm.absorbent if pm else false, "prop_bounce": float(p.get("bounce")) if p.get("bounce") != null else -1.0,
			"no_pierce": p.has_meta("no_pierce"), "pierce": Materials.pierce_row(m),
			"pierce_seen": load("res://scripts/pierce.gd").row(load("res://scripts/pierce.gd").mat_of(p))}
		var ref := Materials.physics_material(m, str(p.finish)) if Materials.known(m) and Materials.has(m) else null
		row["f_mat"] = snappedf(ref.friction, 0.0001) if ref else -1.0
		row["b_mat"] = snappedf(ref.bounce, 0.0001) if ref else -1.0
		if with_volume:
			var r := rule_mass(p)
			row["rule_kg"] = snappedf(float(r.kg), 0.0001); row["vol"] = snappedf(float(r.vol), 0.000001); row["rule_how"] = r.how
			var mv := mesh_volume(p)
			row["mesh_vol"] = snappedf(mv, 0.000001)
			row["mesh_kg"] = snappedf(mv * Materials.density(m) * (p.hollow if p.hollow > 0.0 else 1.0), 0.0001)
		out[pid] = row
	return out

static func statics(root: Node) -> Dictionary:
	var by := {}; var untagged := []; var unknown := []; var mismatch := []; var n := 0
	for sb in root.find_children("*", "StaticBody3D", true, false):
		var s := sb as StaticBody3D
		if (s.collision_layer & Layers.WORLD) == 0: continue
		var has_shape := false
		for cs in s.find_children("*", "CollisionShape3D", false, false): if cs.shape != null and not cs.disabled: has_shape = true
		if not has_shape: continue
		n += 1
		var name := str(s.get_meta("material", s.get_meta("surface", "")))
		if name == "":
			if untagged.size() < 60: untagged.append(str(s.get_path()).trim_prefix("/root/"))
			by["<untagged>"] = int(by.get("<untagged>", 0)) + 1
			continue
		by[name] = int(by.get(name, 0)) + 1
		if not Materials.known(name):
			if unknown.size() < 60: unknown.append([str(s.get_path()).trim_prefix("/root/"), name])
			continue
		var row := Materials.surface(name)
		var pm := s.physics_material_override
		if pm == null or absf(pm.friction - float(row.f)) > 1e-4 or absf(pm.bounce - float(row.b)) > 1e-4 or pm.absorbent != bool(row.absorb):
			if mismatch.size() < 60: mismatch.append([str(s.get_path()).trim_prefix("/root/"), name, [pm.friction, pm.bounce, pm.absorbent] if pm else null, [row.f, row.b, row.absorb]])
			by["<mismatch>"] = int(by.get("<mismatch>", 0)) + 1
	return {"n": n, "by": by, "untagged": untagged, "unknown": unknown, "mismatch": mismatch}

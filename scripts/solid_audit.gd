extends Node
## THE SOLIDITY AUDIT (solid9-1123, DK-9-S — Zeke VR 11-22 22:18/22:56, recurring: "everything that LOOKS solid must BE solid,
## nothing invisible may block — what's visually there is what you interact with"; the water-temple fountain had a collider
## ~30 cm off under its lowest bowl + ice the hand went through, the gym targets had no collider at all).
## Run through Net's self test: --nettest=solid. Prints "[solid] PASS|FAIL <name>" + "[solid] info …" (harness solid.py).
##   S1 <area>  LOOKS SOLID ⇒ IS SOLID: every visible static mesh's exposed surface has a hand-blocking collider within TOL
##   S2 <area>  NO INVISIBLE WALLS: every exposed surface of every hand-blocking static collider has a visible mesh within TOL
##   S3        the fountain both ways (flowing water: reach in; frozen: the ice stops you), the audit itself discriminates (a
##             planted invisible box + a planted collider-less block are both FOUND)
## HOW: each item (a visible mesh, or one collision shape) goes ALONE into a private sampling space; a grid of parallel rays from
## the 6 axis directions over its AABB finds its EXPOSED surface points (what a hand could touch from outside). A visual point is
## covered if a sphere of TOL in the REAL world meets a hand-blocking collider; a collider point is covered if a sphere of TOL meets
## the visible-mesh copy (all visible meshes as two-sided triangles, like hole_audit's). A collider point is skipped when it is
## buried (TOL·1.5 outward is inside another collider) or under the floor (y < FLOOR_Y). An item fails when its uncovered area is
## ≥ MIN_BAD_M2 AND ≥ MIN_BAD_FRAC of what was sampled.
## Areas: the TEMPLE area (the hub yard + every element temple, gym, statue, fountain = where people play) is a hard FAIL; the
## rest of the world (no cities unless --solid-all=1 / --buildall=1) is reported, and FAILS only above the KNOWN count
## (a ratchet: it may only go down — a new offender anywhere fails).
## Non-solid BY DESIGN: group "decor" (Solid.decor), meta "non_solid" (a reason), Label3D/sprites/particles, skinned meshes (bodies,
## avatars), transparent/unshaded materials (light, glass handled as solid only if opaque), and the NON_SOLID names below.
## env/args: --solid-only=temple|world · --solid-out=FILE.json (every offender) · --solid-all=1 (cities too)
const TOL := 0.02                     ## m: Zeke's "~2 cm"
const MIN_BAD_M2 := 0.01              ## m² of uncovered exposed surface (a 10 × 10 cm patch)
const MIN_BAD_FRAC := 0.08
const FLOOR_Y := -0.05
const MAX_RAYS_AXIS := 18             ## per axis per item (18 × 18 grid)
const KNOWN_HUB := 100                ## [ratchet] hub-yard offenders (solid9-1123: 113; avatars9d-1127: 98 + the 2 headroom main had — round plinths got hull colliders; may only go DOWN — lower it as they are fixed)
const KNOWN_WORLD := 0                ## [ratchet] offenders elsewhere (no cities) on 11-23: none
## mask of what stops a HAND (XR Tools default L1–5): the world, props, plus earth rocks
var HAND_STOP := Layers.WORLD | (1 << 1) | (1 << 3) | (1 << 4) | Layers.EARTH_ROCK
const NON_SOLID := {
	"tree": "trees (the trunk is the collider)", "foliage": "plants", "leaves": "plants", "grass": "grass",
	"hologram": "holograms (light)", "holo": "holograms (light)", "glow": "glow cards (light)", "flame": "fire", "fire_fx": "fire",
	"smoke": "smoke", "beam": "light beams", "watersurf": "water surfaces (swim/reach in)", "splash": "water spray", "overgrowth": "ivy/overgrowth (plants)",
	"sky": "sky", "cloud": "clouds", "rain": "rain", "spark": "sparks", "ring_flash": "hit flashes", "shadow": "fake shadows",
	"decal": "decals", "marker": "marker lights", "hint": "hints", "aura": "auras", "halo": "halos",
}
const TEMPLE_ROOTS := ["FireTemple", "WaterTemple", "EarthTemple", "Temple", "Yard", "TeachingStatues", "Statues", "Fountain"]
var net
var T := {}
var info := []
var offenders := []
var vspace: RID
var sspace: RID
var _keep := []
var _vbodies := []
var world_space: PhysicsDirectSpaceState3D
var temple_aabbs: Array[AABB] = []

func run(n, _which: String) -> void:
	net = n
	Engine.max_fps = 0
	var w: Node3D = net.world
	if w.has_method("until_fully_built"): await w.until_fully_built(180.0)
	for i in 30: await get_tree().physics_frame
	if w.player: (w.player as Node).set_physics_process(false)   # (left where it is: its own body is skipped below)
	for i in 4: await get_tree().physics_frame
	world_space = w.get_world_3d().direct_space_state
	sspace = PhysicsServer3D.space_create(); PhysicsServer3D.space_set_active(sspace, true)
	_temple_area(w)
	var only := Net.arg("solid-only")
	# S3 first: the fountain both ways + the audit discriminates (planted offenders)
	await _fountain_checks(w)
	await _discriminates(w)
	# every fountain PINNED frozen for the scan (the live cycle flips water ↔ ice every few seconds; frozen = where the ice must be
	# solid — the flowing side is S3a)
	for f in _fountains(w):
		f.test_t = f.FLOW_S + f.FREEZE_S + 1.0; f.apply(f.cycle_state(float(f.test_t))); f.set_process(false)
	for i in 2: await get_tree().physics_frame
	var t0 := Time.get_ticks_msec()
	var vis := _visuals(w)
	var cols := _colliders(w)
	_build_vspace(vis)
	await get_tree().physics_frame
	info.append("items: %d visible meshes, %d collision shapes (%d ms to gather)" % [vis.size(), cols.size(), Time.get_ticks_msec() - t0])
	var bad := {"temples": {"S1": [], "S2": []}, "hub": {"S1": [], "S2": []}, "world": {"S1": [], "S2": []}}
	var k := 0
	for g in vis:
		var r := _check_visual(g)
		if r.bad: bad[_area(g.node, r.aabb)]["S1"].append(r)
		k += 1
		if k % 40 == 0: await get_tree().process_frame
	for c in cols:
		var r := _check_collider(c)
		if r.bad: bad[_area(c.node, r.aabb)]["S2"].append(r)
		k += 1
		if k % 40 == 0: await get_tree().process_frame
	for area in ["temples", "hub", "world"]:
		if only != "" and only != area: continue
		for chk in ["S1", "S2"]:
			var L: Array = bad[area][chk]
			L.sort_custom(func(a, b): return a.bad_m2 > b.bad_m2)
			for r in L:
				offenders.append({"area": area, "check": chk, "src": r.src, "bad_m2": snappedf(r.bad_m2, 0.001), "frac": snappedf(r.frac, 0.01), "at": [snappedf(r.at.x, 0.01), snappedf(r.at.y, 0.01), snappedf(r.at.z, 0.01)], "max_gap": snappedf(r.get("gap", 0.0), 0.01)})
			var lines := []
			for r in L.slice(0, 25): lines.append("%s %.3f m² (%d%%) at (%.1f, %.1f, %.1f)" % [r.src, r.bad_m2, int(r.frac * 100), r.at.x, r.at.y, r.at.z])
			if not lines.is_empty(): info.append("%s %s offenders (%d): %s" % [chk, area, L.size(), " | ".join(lines)])
	var name1 := "S1 looks solid ⇒ is solid"; var name2 := "S2 no invisible walls (every hand-stopping collider is drawn)"
	if only == "" or only == "temples":
		T["%s: the ELEMENT TEMPLES (courts, gyms, statues, fountain) — %d offenders" % [name1, bad.temples.S1.size()]] = bad.temples.S1.is_empty()
		T["%s: the ELEMENT TEMPLES — %d offenders" % [name2, bad.temples.S2.size()]] = bad.temples.S2.is_empty()
	if only == "" or only == "hub":
		var nh: int = bad.hub.S1.size() + bad.hub.S2.size()
		T["S12h the hub yard: %d offenders ≤ the known %d (a ratchet: may only go DOWN — lower KNOWN_HUB as they're fixed)" % [nh, KNOWN_HUB]] = nh <= KNOWN_HUB
	if only == "" or only == "world":
		var nw: int = bad.world.S1.size() + bad.world.S2.size()
		T["S12w the rest of the world (no cities unless --solid-all): %d offenders ≤ the known %d (ratchet)" % [nw, KNOWN_WORLD]] = nw <= KNOWN_WORLD
	var out := Net.arg("solid-out")
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		if f: f.store_string(JSON.stringify({"tol": TOL, "offenders": offenders}, " "))
	for line in info: print("[solid] info ", line)
	for key in T: print("[solid] %s %s" % ["PASS" if T[key] else "FAIL", key])
	_free_vspace()
	PhysicsServer3D.space_set_active(sspace, false); PhysicsServer3D.free_rid(sspace)

# ---------------------------------------------------------------- areas
func _temple_area(w: Node3D) -> void:
	var yr: float = float(w.get("YARD_R")) if w.get("YARD_R") != null else 30.0
	temple_aabbs.append(AABB(TempleSite.AT + Vector3(-yr, -2, -yr), Vector3(2 * yr, 40, 2 * yr)))
	for c in w.get_children():
		var nm := str(c.name)
		if not (c is Node3D): continue
		var hit := false
		for r in TEMPLE_ROOTS: if nm.contains(r): hit = true
		if nm.to_lower().contains("gym") or nm.to_lower().contains("statue"): hit = true
		if hit:
			var bb := _tree_aabb(c as Node3D)
			if bb.size != Vector3.ZERO: temple_aabbs.append(bb.grow(1.0))
	info.append("temple area: %d boxes" % temple_aabbs.size())

func _tree_aabb(n: Node3D) -> AABB:
	var bb := AABB(); var first := true
	for g in n.find_children("*", "VisualInstance3D", true, false):
		var gi := g as VisualInstance3D
		var a := gi.global_transform * gi.get_aabb()
		if not (a.position.is_finite() and a.size.is_finite()) or a.size.length() > 500.0: continue
		if first: bb = a; first = false
		else: bb = bb.merge(a)
	return bb

## temples = inside an ELEMENT TEMPLE (its court, gym, statues, fountain — Zeke's 11-22 reports; a hard FAIL) · hub = the rest of
## the yard area · world = everything else
const ELEMENT_TEMPLES := ["FireTemple", "WaterTemple", "EarthTemple"]
func _area(n: Node, bb: AABB) -> String:
	var p := n
	while p != null:
		if str(p.name) in ELEMENT_TEMPLES: return "temples"
		p = p.get_parent()
	var c := bb.get_center()
	for a in temple_aabbs: if a.has_point(c): return "hub"
	return "world"

# ---------------------------------------------------------------- what's in scope
func _skipped_tree(n: Node, w: Node) -> bool:
	var p := n
	while p != null and p != w:
		if p is RigidBody3D or p is CharacterBody3D or p is XROrigin3D or p is AnimatableBody3D: return true   # (moving: props, bodies)
		if p.is_in_group("decor") or p.has_meta("non_solid"): return true
		var nm := str(p.name)
		if (nm == "City" or nm == "Destinations") and Net.arg("solid-all") != "1" and Net.arg("buildall") != "1": return true
		if p == w.get("player"): return true
		p = p.get_parent()
	return false

## by the node's OWN name (not its path: everything in the WaterTemple isn't water)
func _non_solid_name(n: Node, _w: Node) -> String:
	var nm := str(n.name).to_lower()
	for k in NON_SOLID: if nm.contains(k): return NON_SOLID[k]
	return ""

func _transparent(g: GeometryInstance3D) -> bool:
	var m: Material = g.material_override
	if m == null and g is MeshInstance3D and (g as MeshInstance3D).mesh != null and (g as MeshInstance3D).mesh.get_surface_count() > 0:
		m = (g as MeshInstance3D).get_active_material(0)
	if m is BaseMaterial3D:
		var bm := m as BaseMaterial3D
		return bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and bm.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR and bm.albedo_color.a < 0.9 \
			or bm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED and bm.emission_enabled
	return false

func _visuals(w: Node3D) -> Array:
	var out := []
	for g in w.find_children("*", "GeometryInstance3D", true, false):
		if g is Label3D or g is SpriteBase3D or g is GPUParticles3D or g is CPUParticles3D: continue
		var gi := g as GeometryInstance3D
		if not gi.is_visible_in_tree() or gi.visibility_range_begin > 0.0 or gi.layers == 0: continue
		if gi is MeshInstance3D and ((gi as MeshInstance3D).mesh == null or (gi as MeshInstance3D).skin != null): continue
		if gi is MultiMeshInstance3D and ((gi as MultiMeshInstance3D).multimesh == null or (gi as MultiMeshInstance3D).multimesh.mesh == null): continue
		if _skipped_tree(gi, w) or _non_solid_name(gi, w) != "" or _transparent(gi): continue
		var faces := _faces(gi)
		if faces.size() < 3: continue
		var src := _src(gi, w)
		if src.begins_with("@") and gi is MeshInstance3D:              # (anonymous: say what it is)
			var mm: Mesh = (gi as MeshInstance3D).mesh
			src += "[%s %s mat=%s]" % [mm.get_class(), str(mm.get_aabb().size.snappedf(0.1)), str(gi.material_override.resource_name if gi.material_override else "")]
		out.append({"node": gi, "faces": faces, "src": src})
	return out

func _faces(g: GeometryInstance3D) -> PackedVector3Array:
	var faces := PackedVector3Array()
	if g is MeshInstance3D:
		faces = g.global_transform * (g as MeshInstance3D).mesh.get_faces()
	elif g is MultiMeshInstance3D:
		var mm: MultiMesh = (g as MultiMeshInstance3D).multimesh
		var base := mm.mesh.get_faces()
		var cnt := mm.instance_count if mm.visible_instance_count < 0 else mini(mm.visible_instance_count, mm.instance_count)
		for i in cnt:
			var xf := mm.get_instance_transform(i)
			if absf(xf.basis.determinant()) < 1e-9: continue
			faces.append_array((g.global_transform * xf) * base)
	for v in faces: if not v.is_finite(): return PackedVector3Array()
	return faces

func _colliders(w: Node3D) -> Array:
	var out := []
	for cs in w.find_children("*", "CollisionShape3D", true, false):
		var c := cs as CollisionShape3D
		if c.disabled or c.shape == null: continue
		var b := c.get_parent() as CollisionObject3D
		if not (b is StaticBody3D) or b.collision_layer & HAND_STOP == 0 or not b.is_inside_tree(): continue
		if _skipped_tree(b, w) or c.is_in_group("decor") or c.has_meta("non_solid"): continue
		if c.shape is WorldBoundaryShape3D or c.shape is HeightMapShape3D: continue
		out.append({"node": c, "body": b, "src": _src(c, w)})
	return out

func _src(n: Node, w: Node) -> String:
	var parts := str(w.get_path_to(n)).split("/")
	var k := parts.size() - 3
	while k > 0 and parts[k].begins_with("@"): k -= 1                 # (an anonymous node: show its named ancestor)
	return "/".join(parts.slice(maxi(0, k)))

# ---------------------------------------------------------------- the visible copy (two-sided triangles)
func _build_vspace(vis: Array) -> void:
	vspace = PhysicsServer3D.space_create(); PhysicsServer3D.space_set_active(vspace, true)
	for v in vis: _vbody(v.faces)
	# non-solid-by-design visuals still COUNT as "something drawn there" for S2 (a collider under glass/water/a hologram is not
	# INVISIBLE) — but only things you actually see: the glass, the water bed's surface
	for g in get_tree().root.find_children("*", "MeshInstance3D", true, false):
		var gi := g as MeshInstance3D
		if gi.mesh == null or gi.skin != null or not gi.is_visible_in_tree() or gi.layers == 0: continue
		if gi.has_meta("non_solid") or _transparent(gi) or _in_decor(gi):
			var f := _faces(gi)
			if f.size() >= 3: _vbody(f)

func _vbody(faces: PackedVector3Array) -> void:
	var s := ConcavePolygonShape3D.new(); s.backface_collision = true; s.set_faces(faces); _keep.append(s)
	var b := PhysicsServer3D.body_create(); PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_add_shape(b, s.get_rid()); PhysicsServer3D.body_set_space(b, vspace); _vbodies.append(b)

func _in_decor(n: Node) -> bool:
	var p := n
	while p != null:
		if p.is_in_group("decor"): return true
		p = p.get_parent()
	return false

func _free_vspace() -> void:
	for b in _vbodies: PhysicsServer3D.body_set_space(b, RID()); PhysicsServer3D.free_rid(b)
	_vbodies.clear(); _keep.clear()
	PhysicsServer3D.space_set_active(vspace, false); PhysicsServer3D.free_rid(vspace)

# ---------------------------------------------------------------- sampling: exposed surface points of ONE item
## → [[point, normal, area]] (area each sample stands for)
func _sample(shape_rid: RID, xf: Transform3D, bb: AABB) -> Array:
	var b := PhysicsServer3D.body_create(); PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_add_shape(b, shape_rid, xf); PhysicsServer3D.body_set_space(b, sspace)
	var ss := PhysicsServer3D.space_get_direct_state(sspace)
	var out := []
	var q := PhysicsRayQueryParameters3D.new(); q.hit_back_faces = false
	for ax in 3:
		var u := (ax + 1) % 3; var v := (ax + 2) % 3
		var su := bb.size[u]; var sv := bb.size[v]
		var nu := clampi(int(ceil(su / 0.08)), 1, MAX_RAYS_AXIS); var nv := clampi(int(ceil(sv / 0.08)), 1, MAX_RAYS_AXIS)
		var cell := (su / nu) * (sv / nv)
		for sgn: float in [-1.0, 1.0]:
			for i in nu:
				for j in nv:
					var p := Vector3()
					p[u] = bb.position[u] + su * (i + 0.5) / nu; p[v] = bb.position[v] + sv * (j + 0.5) / nv
					var a := p; var e := p
					a[ax] = (bb.end[ax] + 0.5) if sgn > 0 else (bb.position[ax] - 0.5)
					e[ax] = (bb.position[ax] - 0.5) if sgn > 0 else (bb.end[ax] + 0.5)
					q.from = a; q.to = e
					var h := ss.intersect_ray(q)
					if h.is_empty(): continue
					out.append([h.position, (h.normal as Vector3).normalized(), cell])
	PhysicsServer3D.body_set_space(b, RID()); PhysicsServer3D.free_rid(b)
	return out

var _sph := SphereShape3D.new()
func _near(space: PhysicsDirectSpaceState3D, p: Vector3, r: float, mask: int, exclude: Array[RID] = []) -> bool:
	_sph.radius = r
	var q := PhysicsShapeQueryParameters3D.new(); q.shape = _sph; q.transform = Transform3D(Basis(), p)
	q.collision_mask = mask; q.collide_with_areas = false; q.exclude = exclude
	return not space.intersect_shape(q, 1).is_empty()

func _check_visual(v: Dictionary) -> Dictionary:
	var faces: PackedVector3Array = v.faces
	var bb := AABB(faces[0], Vector3.ZERO)
	for p in faces: bb = bb.expand(p)
	var s := ConcavePolygonShape3D.new(); s.backface_collision = true; s.set_faces(faces)
	var pts := _sample(s.get_rid(), Transform3D(), bb)
	var tot := 0.0; var badm := 0.0; var at := bb.get_center(); var worst := 0.0
	for e in pts:
		var p: Vector3 = e[0]
		if p.y < FLOOR_Y: continue
		tot += float(e[2])
		var nrm: Vector3 = e[1]                                    # (the probe just OUTSIDE too: a trimesh collider ignores back faces —
		if not _near(world_space, p, TOL, HAND_STOP) and not _near(world_space, p + nrm * TOL * 0.5, TOL, HAND_STOP):   #  a hand comes from outside)
			badm += float(e[2])
			if badm > worst: at = p; worst = badm
	var frac := badm / maxf(tot, 1e-6)
	return {"bad": badm >= MIN_BAD_M2 and frac >= MIN_BAD_FRAC, "bad_m2": badm, "frac": frac, "at": at, "src": v.src, "aabb": bb}

func _check_collider(c: Dictionary) -> Dictionary:
	var cs: CollisionShape3D = c.node
	var xf := cs.global_transform
	var bb := xf * _shape_aabb(cs.shape)
	var pts := _sample(cs.shape.get_rid(), xf, bb)
	var tot := 0.0; var badm := 0.0; var at := bb.get_center(); var gap := 0.0
	var vstate := PhysicsServer3D.space_get_direct_state(vspace)
	var brid := (c.body as CollisionObject3D).get_rid()
	var ex: Array[RID] = [brid]
	var own := _shape_index(cs)
	for e in pts:
		var p: Vector3 = e[0]; var nrm: Vector3 = e[1]
		if p.y < FLOOR_Y: continue
		if _buried(p + nrm * TOL * 1.5, brid, own, ex): continue     # buried in another collider (a SIBLING shape of this body too)
		tot += float(e[2])
		if not _near(vstate, p, TOL, 0xFFFFFFFF):
			badm += float(e[2]); at = p
			if _near(vstate, p, 0.5, 0xFFFFFFFF):                                    # (how far off: a coarse ladder)
				for r: float in [0.05, 0.1, 0.2, 0.3, 0.5]:
					if _near(vstate, p, r, 0xFFFFFFFF): gap = maxf(gap, r); break
			else: gap = maxf(gap, 0.5)
	var frac := badm / maxf(tot, 1e-6)
	return {"bad": badm >= MIN_BAD_M2 and frac >= MIN_BAD_FRAC, "bad_m2": badm, "frac": frac, "at": at, "src": c.src, "aabb": bb, "gap": gap}

## (int9a2-1124) BURIED = the probe point is inside ANY other hand-stopping shape — including a SIBLING shape of the SAME body. It
## used to exclude the whole body: a body built of several hulls (temple_fountain's lip = 32 wedge hulls round a torus) then read
## every wedge's END CAP — a flat disc INSIDE the stone, shared with the next wedge, unreachable by any hand — as an "undrawn
## collider" (S2: 60 FountainBody offenders on int9a once temple9 made the lip 14 cm thick; solid9's thin lip hid it under TOL).
## GUARD: S3e (_discriminates: two boxes of one body sharing an inner face, drawn as one block ⇒ clean; same pair, the drawn block
## shrunk ⇒ still FOUND). IRIS_SOLID_BURIED_BODY=1 = the old whole-body rule (A/B only).
static var BURIED_BODY := OS.get_environment("IRIS_SOLID_BURIED_BODY") == "1"
func _buried(p: Vector3, brid: RID, own: int, ex: Array[RID]) -> bool:
	if BURIED_BODY or own < 0: return _near(world_space, p, TOL * 0.5, HAND_STOP, ex)
	_sph.radius = TOL * 0.5
	var q := PhysicsShapeQueryParameters3D.new(); q.shape = _sph; q.transform = Transform3D(Basis(), p)
	q.collision_mask = HAND_STOP; q.collide_with_areas = false
	for h in world_space.intersect_shape(q, 16):
		if h.rid != brid or int(h.shape) != own: return true
	return false

## the body-level shape index of a CollisionShape3D (what intersect_shape reports as "shape"); −1 = not found
static func _shape_index(cs: CollisionShape3D) -> int:
	var b := cs.get_parent() as CollisionObject3D
	if b == null: return -1
	var n := 0
	for oid in b.get_shape_owners(): n += b.shape_owner_get_shape_count(oid)
	for i in n:
		if b.shape_owner_get_owner(b.shape_find_owner(i)) == cs: return i
	return -1

static func _shape_aabb(s: Shape3D) -> AABB:
	if s is BoxShape3D: return AABB(-(s as BoxShape3D).size * 0.5, (s as BoxShape3D).size)
	if s is SphereShape3D: var r := (s as SphereShape3D).radius; return AABB(Vector3(-r, -r, -r), Vector3(2 * r, 2 * r, 2 * r))
	if s is CylinderShape3D: var c := s as CylinderShape3D; return AABB(Vector3(-c.radius, -c.height * 0.5, -c.radius), Vector3(2 * c.radius, c.height, 2 * c.radius))
	if s is CapsuleShape3D: var c := s as CapsuleShape3D; return AABB(Vector3(-c.radius, -c.height * 0.5, -c.radius), Vector3(2 * c.radius, c.height, 2 * c.radius))
	var pts := PackedVector3Array()
	if s is ConvexPolygonShape3D: pts = (s as ConvexPolygonShape3D).points
	elif s is ConcavePolygonShape3D: pts = (s as ConcavePolygonShape3D).get_faces()
	if pts.is_empty(): return AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE)
	var bb := AABB(pts[0], Vector3.ZERO)
	for p in pts: bb = bb.expand(p)
	return bb

# ---------------------------------------------------------------- S3: the fountain + the audit discriminates
func _fountain_checks(w: Node3D) -> void:
	var fs := _fountains(w)
	if fs.is_empty(): T["S3a the fountain exists"] = false; return
	for f in fs:
		f.test_t = 1.0; f.apply(f.cycle_state(1.0))                   # FLOWING
		await get_tree().physics_frame; await get_tree().physics_frame
		var reach := 0; var ice := 0; var n := 0
		var probes := []                                              # the middle of one stream per path (jet umbrella + every spill)
		for pa in f.paths:
			var pts: PackedVector3Array = (pa.pts as Array)[0]
			probes.append((f as Node3D).to_global(pts[pts.size() / 2]))
		n = probes.size()
		for c in probes: if not _near(world_space, c, 0.008, Layers.WORLD): reach += 1
		var cy: float = f.FLOW_S + f.FREEZE_S + 1.0
		f.test_t = cy; f.apply(f.cycle_state(cy))                     # FROZEN
		await get_tree().physics_frame; await get_tree().physics_frame
		for c in probes: if _near(world_space, c, 0.008, Layers.WORLD): ice += 1
		T["S3a %s: flowing — a hand goes INTO every falling stream (%d/%d)" % [f.name, reach, n]] = n >= 3 and reach == n
		T["S3b %s: frozen — the ICE of every stream stops a hand (%d/%d)" % [f.name, ice, n]] = n >= 3 and ice == n
		# the stone: a hand 4 cm off the column (above its base drum) is FREE; at the stone it is stopped; under the lowest bowl's
		# rim (where the old drum was) it is free
		var o: Vector3 = (f as Node3D).global_position
		var cr: float = f.COLUMN_R
		var free_col := not _near(world_space, o + Vector3(cr + 0.06 + 0.04, 2.6, 0).rotated(Vector3.UP, 0.2), 0.01, Layers.WORLD)
		var t0: Array = f.TIERS[0]
		var under := o + Vector3(float(t0[0]) - 0.1, float(t0[1]) - 0.28, 0)
		var free_under := not _near(world_space, under, 0.01, Layers.WORLD)
		var on_rim := _near(world_space, o + Vector3(float(t0[0]) - 0.02, float(t0[1]) - 0.05, 0), 0.01, Layers.WORLD)
		T["S3c %s: the stone's collider = the stone (free 4 cm off the column: %s · free under the lowest bowl's rim: %s · the rim stops: %s)" % [f.name, free_col, free_under, on_rim]] = free_col and free_under and on_rim
		f.test_t = null

func _fountains(w: Node) -> Array:
	return w.find_children("*", "", true, false).filter(func(n): return n.get_script() != null and str(n.get_script().resource_path).ends_with("temple_fountain.gd"))

func _discriminates(w: Node3D) -> void:
	# a planted INVISIBLE box (collider, nothing drawn) and a planted DRAWN block with no collider, in the temple area: both must be FOUND
	var inv := StaticBody3D.new(); inv.name = "SolidAuditPlantInvisible"; inv.collision_layer = Layers.WORLD
	var cs := CollisionShape3D.new(); var bx := BoxShape3D.new(); bx.size = Vector3(0.5, 0.5, 0.5); cs.shape = bx; inv.add_child(cs)
	var mi := MeshInstance3D.new(); mi.name = "SolidAuditPlantGhost"; var bm := BoxMesh.new(); bm.size = Vector3(0.5, 0.5, 0.5); mi.mesh = bm
	w.add_child(inv); w.add_child(mi)
	inv.global_position = Vector3(0.0, 950.0, 0.0); mi.global_position = Vector3(3.0, 950.0, 0.0)   # (in the sky: nothing else there)
	for i in 3: await get_tree().physics_frame
	var vis := [{"node": mi, "faces": _faces(mi), "src": "plant"}]
	_build_vspace(vis)
	await get_tree().physics_frame
	var r1 := _check_visual(vis[0])
	var r2 := _check_collider({"node": cs, "body": inv, "src": "plant"})
	# and the honest pair: the drawn block made solid (Solid.box) → both clean
	var sb := Solid.box(mi)
	for i in 3: await get_tree().physics_frame
	var r3 := _check_visual(vis[0])
	var r4 := _check_collider({"node": sb.get_child(0), "body": sb, "src": "plant ok"})
	_free_vspace()
	# (int9a2-1124) S3e: ONE body of TWO boxes sharing an inner face (x = 0), drawn as ONE 1.0 × 0.5 × 0.5 block ⇒ clean (the shared
	# face is inside the stone: no hand reaches it); the same pair under a drawn block 0.2 m SHORTER ⇒ still found (the guard bites)
	var pair := StaticBody3D.new(); pair.name = "SolidAuditPlantPair"; pair.collision_layer = Layers.WORLD
	for sx: float in [-0.25, 0.25]:
		var pc := CollisionShape3D.new(); var pb := BoxShape3D.new(); pb.size = Vector3(0.5, 0.5, 0.5); pc.shape = pb; pc.position = Vector3(sx, 0, 0); pair.add_child(pc)
	var pm := MeshInstance3D.new(); pm.name = "SolidAuditPlantPairMesh"; var pbm := BoxMesh.new(); pbm.size = Vector3(1.0, 0.5, 0.5); pm.mesh = pbm
	w.add_child(pair); w.add_child(pm)
	pair.global_position = Vector3(8.0, 950.0, 0.0); pm.global_position = Vector3(8.0, 950.0, 0.0)
	for i in 3: await get_tree().physics_frame
	_build_vspace([{"node": pm, "faces": _faces(pm), "src": "pair"}])
	await get_tree().physics_frame
	var r5 := _check_collider({"node": pair.get_child(0), "body": pair, "src": "pair A"})
	var r6 := _check_collider({"node": pair.get_child(1), "body": pair, "src": "pair B"})
	_free_vspace()
	pbm.size = Vector3(0.6, 0.5, 0.5)
	_build_vspace([{"node": pm, "faces": _faces(pm), "src": "pair short"}])
	await get_tree().physics_frame
	var r7 := _check_collider({"node": pair.get_child(1), "body": pair, "src": "pair B short"})
	_free_vspace()
	T["S3e two hulls of ONE body sharing an inner face, drawn as one block, are clean (%.3f / %.3f m²) — a face buried in a SIBLING shape is no invisible wall; the drawn block 0.4 m shorter is still found (%.2f m²)" % [r5.bad_m2, r6.bad_m2, r7.bad_m2]] = not r5.bad and not r6.bad and r7.bad
	pair.queue_free(); pm.queue_free()
	T["S3d the audit FINDS a drawn block with no collider (%.2f m² bare) and an invisible box (%.2f m² undrawn); the same block made solid is clean (%.3f / %.3f m²)" % [r1.bad_m2, r2.bad_m2, r3.bad_m2, r4.bad_m2]] = r1.bad and r2.bad and not r3.bad and not r4.bad
	inv.queue_free(); mi.queue_free()
	await get_tree().physics_frame

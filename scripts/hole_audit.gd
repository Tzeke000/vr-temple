extends Node
## THE HOLE AUDIT (holes-1105 — Zeke fell THROUGH THE WORLD 3× on 11-04). Run through Net's self test (an offline desktop
## client, every real city built): --nettest=holes --buildall=1. Prints "[holes] PASS|FAIL <name>" + "[holes] info …"
## (harness holes.py). Optional: --holes-only=temple,lumen,midtown_nyc,… (regions) · --holes-step=M (grid, default 1.0)
## · --holes-out=FILE.json (every cluster).
##
## HOW: every visible mesh in the world (MeshInstance3D + every MultiMesh instance, the kit's batches included) is copied
## into a PRIVATE physics space as one-sided triangles (front faces only — exactly what you SEE from above). Over a grid
## covering each walkable area a ray goes down through that copy, layer by layer (a street, the platform under it, the
## track under that…); at every UP-facing surface it finds, a ray in the REAL world asks: is there a floor collider
## within 1 m below it? Then:
##   ABYSS   a surface you can see (or open air inside a walkable area) with NO collider under it down to the rescue
##           depth: you fall out of the world. Always a FAIL.
##   SINK    a visible horizontal surface with no collider within 1 m below it, ≥ SINK_MIN_M2 of it in one piece, and
##           the floor you'd drop to more than 1 m down: you stand on it and go through. A FAIL unless its source is on
##           the NON_SOLID_BY_DESIGN list (tree crowns, the course rings, glow strips…), which is printed as info.
## Clusters are 8-connected grid cells of one kind; each is reported with its region, centre, size, depth and the
## mesh(es) it came from.
const Movers := preload("res://scripts/city_movers.gd")
const RESCUE_Y := -25.0
const FLOOR_TOL := 1.0                ## a collider within this below a visible surface = you stand on it
const SINK_MIN_M2 := 4.0
## …and it must hold a 2 × 2 block of grid cells somewhere: a line or ring of single cells is a ledge / sill / bar / glass
## edge seen end-on (≤ ~1 m across), not a floor you'd stand on
const UP_MIN := 0.7                   ## normal.y of a surface you can stand on (≈ 45°)
## visible-but-not-solid by design (matched against the mesh source name): you can't stand on these and aren't meant to
const NON_SOLID_BY_DESIGN := {
	"tree": "trees (crowns: the trunk is the collider)", "foliage": "trees", "leaves": "trees",
	"city/ring": "the swing course's rings (you swing THROUGH them: a solid rim would stop a swing dead)",
	"flycar": "flying cars (people pass through the hull: ride the strand)",
	"skylanes/farcars": "flying cars' FAR band (integ3-1106: ONE MultiMesh of all 7 far models, the shader shows one per car — the car body is the collider)",
	"hologram": "holograms (Lumen Tower's 3D boards, tower2-1105: light, not matter — you pass through them)",
	"holo": "hologram billboards (city1-1107, holo_board.gd: every billboard is a light volume, not matter — its projector bar / puck / ledge is the solid part)",
	"skylanes/skycodegates": "the Sky Code's lane gates (skycode-1111: holo frames 130–160 m up that the flying cars fly THROUGH — light, not matter)",
	"skylanes/holotunnels": "the holo-tunnel columns (skylevels-1111, DK-67: translucent tubes + exit arrows 120–840 m up where the flying cars change level — light, not matter)",
	"skypads/box_neon": "the sky parking's neon (space lines, rail tops, P glyphs on solid decks/walls) + every Sky Code marker folded into it on clients (skyrb-1111, RB2: gates + lift rings in ONE neon batch — light, not matter; the Aurelion lift's plaza pads too: flat holo, no collider since d7c-vert-1115 DK-113)",
	"skylanes/skycodelift": "the lift shafts' holo rings, chevrons + alignment lights (skycode-1111: light in the sky round the cars' path) + the flat yellow holo PADS at the shafts' feet (d7c-vert-1115 DK-113: the solid beacon posts are gone)",
	"riversurface": "the river's water (water-1105: you SWIM in it; the bed under it is the collider)",
}
var net
var T := {}
var info := []
var step := 1.0
var vspace: RID
var _vbodies := []
var bad_src := 0
var _vshapes := []                    ## keep the shapes alive
var vsrc := PackedStringArray()       ## source index → where the triangles came from
var vinfo := []                       ## source index → [node, triangles per MultiMesh instance (0 = a plain mesh)]
var mask := Layers.WORLD | Layers.PROPS | Layers.BODY_BLOCK
var world_space: PhysicsDirectSpaceState3D
var clusters := []
var _t_yield := 0

func run(n, _which: String) -> void:
	net = n
	Engine.max_fps = 0
	var w: Node3D = net.world
	if Net.arg("holes-step") != "": step = maxf(0.25, float(Net.arg("holes-step")))
	var only := PackedStringArray()
	if Net.arg("holes-only") != "": only = Net.arg("holes-only").split(",")
	await get_tree().create_timer(1.0).timeout
	var city = w.get_node_or_null("City")
	var big = city.get("big") if city else null
	for i in 900:
		if big and big.built: break
		await get_tree().process_frame; big = city.get("big") if city else null
	if city and city.get("skyline") != null and city.has_method("_lod_apply"):   # (perf-1105: from outside Lumen its full city is
		city._lod_apply(true); city.set("_lod_t", 1e12)          #  HIDDEN behind a skyline stand-in — audit the real one)
	var dest = w.get_node_or_null("Destinations")
	if dest:                                                    # every city live + shown, the streaming switched off
		dest.set_physics_process(false)                         # (its streaming hides + DISABLES far cities: their colliders leave)
		for id in dest.cities:
			dest.ensure(id)
			var c: Dictionary = dest.cities[id]
			if c.node:
				c.node.visible = true; c.node.process_mode = Node.PROCESS_MODE_INHERIT; c.shown = true
		if dest.line: dest.line.visible = true; dest.line.process_mode = Node.PROCESS_MODE_INHERIT
	# the player out of the way (its own body isn't a floor): far up over the temple
	var pl = w.player
	if pl and pl is Node3D:
		pl.set_physics_process(false)
		(pl as Node3D).global_position = Vector3(0, 3000, 0)
	for i in 4: await get_tree().physics_frame
	world_space = w.get_world_3d().direct_space_state
	var t0 := Time.get_ticks_msec()
	_build_visual(w)
	info.append("visual copy: %d sources (%d left out: non-finite) in %d ms" % [vsrc.size(), bad_src, Time.get_ticks_msec() - t0])
	await get_tree().physics_frame; await get_tree().physics_frame
	var regions := _regions(w, city, big, dest)
	for pr in Net.arg("holes-probe").split(";", false):              # --holes-probe=x,z[;x,z…]: every layer at a spot
		var xz := pr.split(","); _probe(float(xz[0]), float(xz[1]))
	for r in regions:
		if not only.is_empty() and not (r.name in only): continue
		await _scan(r)
	_verdicts(regions, only)
	if only.is_empty() or "elevators" in only: await _thresholds()
	if only.is_empty() or "lumen" in only: _yellow_near_pads(w, city, big)
	if only.is_empty() or "rescue" in only:
		await _rescue_checks(w, dest)
		# (fix8e-1123 GUARD) the same rescue checks again with every RENDERED frame +120 ms (a loaded box / a 7 fps client): the rescue
		# runs per rendered frame, so a check that counts physics steps reads a mid-fall position. Ids "H3s-H3x". Old 6-step wait: red.
		if _slow_ms <= 0:
			var keep := T.duplicate(); T = {}
			_slow_ms = 120
			await _rescue_checks(w, dest)
			_slow_ms = 0
			for k in T: keep["H3s-" + str(k)] = T[k]
			T = keep
	var out := Net.arg("holes-out")
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		if f: f.store_string(JSON.stringify({"step": step, "clusters": clusters}, " "))
	for line in info: print("[holes] info ", line)
	for k in T: print("[holes] %s %s" % ["PASS" if T[k] else "FAIL", k])
	for b in _vbodies: PhysicsServer3D.body_set_space(b, RID()); PhysicsServer3D.free_rid(b)
	_vbodies.clear(); _vshapes.clear()
	PhysicsServer3D.space_set_active(vspace, false); PhysicsServer3D.free_rid(vspace)

# ---------------------------------------------------------------- the visible world, copied as one-sided triangles
func _build_visual(w: Node3D) -> void:
	vspace = PhysicsServer3D.space_create(); PhysicsServer3D.space_set_active(vspace, true)
	var skip_under := []
	if w.player: skip_under.append(w.player)
	for g in w.find_children("*", "GeometryInstance3D", true, false):
		if g is Label3D or g is SpriteBase3D or g is GPUParticles3D or g is CPUParticles3D: continue
		var gi := g as GeometryInstance3D
		if not gi.is_visible_in_tree() or gi.visibility_range_begin > 0.0: continue     # (far-only impostors aren't there up close)
		if _skipped(gi, skip_under): continue
		var faces := PackedVector3Array()
		var per := 0                                            # (MultiMesh: triangles per instance → the hit's instance colour)
		if g is MeshInstance3D:
			var mi := g as MeshInstance3D
			if mi.mesh == null or mi.skin != null: continue
			faces = mi.global_transform * mi.mesh.get_faces()
		elif g is MultiMeshInstance3D:
			var mm: MultiMesh = (g as MultiMeshInstance3D).multimesh
			if mm == null or mm.mesh == null: continue
			var base := mm.mesh.get_faces()
			per = base.size() / 3
			var gx := (g as Node3D).global_transform
			var cnt := mm.instance_count if mm.visible_instance_count < 0 else mini(mm.visible_instance_count, mm.instance_count)
			for i in cnt:
				var xf := mm.get_instance_transform(i)
				if xf.basis.determinant() == 0.0: continue                          # (a hidden instance: scaled to nothing)
				faces.append_array((gx * xf) * base)
		if faces.size() < 3: continue
		var aabb := AABB(faces[0], Vector3.ZERO)
		for v in faces: aabb = aabb.expand(v)
		if not (aabb.position.is_finite() and aabb.size.is_finite()):   # (one NaN vertex poisons a whole compound: keep it out)
			bad_src += 1; continue
		var s := ConcavePolygonShape3D.new(); s.backface_collision = false; s.set_faces(faces)
		_vshapes.append(s)
		var b := PhysicsServer3D.body_create(); PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_add_shape(b, s.get_rid()); PhysicsServer3D.body_set_space(b, vspace)
		PhysicsServer3D.body_attach_object_instance_id(b, vsrc.size())   # (the hit's collider_id = the source index)
		_vbodies.append(b)
		vsrc.append(_src_name(g, w))
		vinfo.append([g, per])

func _skipped(n: Node, skip_under: Array) -> bool:
	var p := n.get_parent()
	while p != null:
		if p in skip_under or p is RigidBody3D or p is CharacterBody3D or p is XROrigin3D: return true
		if p is AnimatableBody3D or p is Movers.Wheel or p is Movers.Train or p is Movers.Crane or p is Movers.SlewJib: return true          # (MOVING things — the train, the wheel, cranes, flying cars: their pose at the
		                                               #  copy ≠ their pose a second later when the floor ray runs; not a static hole)
		p = p.get_parent()
	return false

func _src_name(n: Node, w: Node) -> String:
	var path := str(w.get_path_to(n))
	var parts := path.split("/")
	return "/".join(parts.slice(maxi(0, parts.size() - 3)))

# ---------------------------------------------------------------- the walkable areas
## {name, x0, z0, x1, z1 (world), top (ray start), void_ok (open air allowed: false = a floor is expected everywhere)}
func _regions(w: Node3D, city, big, dest) -> Array:
	var R := []
	var yr: float = w.YARD_R
	var ta := TempleSite.AT
	R.append({"name": "temple", "x0": ta.x - yr, "z0": ta.z - yr, "x1": ta.x + yr, "z1": ta.z + yr, "top": 60.0, "circle": yr})
	if city:
		var c0: Vector3 = (city as Node3D).global_position
		if big:
			var b: Rect2 = big.BOUNDS
			R.append({"name": "lumen", "x0": c0.x + b.position.x, "z0": c0.z + b.position.y, "x1": c0.x + b.end.x, "z1": c0.z + b.end.y, "top": 260.0})
			var tc: Dictionary = big.features.get("tallcore", {})   # (tallcore-1112) the TALL CORE + Civic Center from over its 840 m
			if not tc.is_empty():                                     # spire: the roofs, crowns, skywalks + the Town Hall's bridges too
				var a: Rect2 = tc.area
				R.append({"name": "tallcore", "x0": c0.x + a.position.x, "z0": c0.z + a.position.y, "x1": c0.x + a.end.x, "z1": c0.z + a.end.y, "top": 900.0})
			var d1: Dictionary = big.features.get("oldcity_d1", {})   # (oldcityB-1114) D1 Aurelion Square (IRIS_OLDCITY_D1=1): its kit tower's roof
			if not d1.is_empty():
				var a1: Rect2 = d1.area
				R.append({"name": "oldcity_d1", "x0": c0.x + a1.position.x, "z0": c0.z + a1.position.y, "x1": c0.x + a1.end.x, "z1": c0.z + a1.end.y, "top": 900.0})
		else:
			R.append({"name": "lumen", "x0": c0.x - 88.0, "z0": c0.z - 78.0, "x1": c0.x + 122.0, "z1": c0.z + 122.0, "top": 260.0})
	if city and city.get("gallery") != null and is_instance_valid(city.gallery):   # (skydoor-1111) the gallery's SKY ENTRANCE row +
		var gx: Transform3D = (city.gallery as Node3D).global_transform           #  the sky-bay demo deck + ramp (walk-in modules)
		var a: Vector3 = gx * Vector3(-54.0, 0, -84.0); var b: Vector3 = gx * Vector3(66.0, 0, -46.0)
		R.append({"name": "gallery_entrances", "x0": minf(a.x, b.x), "z0": minf(a.z, b.z), "x1": maxf(a.x, b.x), "z1": maxf(a.z, b.z), "top": gx.origin.y + 15.0})
	if dest:
		for id in dest.cities:
			var c: Dictionary = dest.cities[id]
			if c.node == null: continue
			var half: float = float(c.node.data.get("size", 800.0)) * 0.5
			R.append({"name": id, "x0": c.pos.x - half, "z0": c.pos.z - half, "x1": c.pos.x + half, "z1": c.pos.z + half, "top": 900.0})
		if dest.line and not dest.line.pts.is_empty():
			R.append({"name": "subway", "line": dest.line, "top": 40.0})
	return R

# ---------------------------------------------------------------- the scan
func _scan(r: Dictionary) -> void:
	var t0 := Time.get_ticks_msec()
	var cells := {}                      # Vector3i(ix, iz, kind) -> sample dict
	var n := 0
	var vstate := PhysicsServer3D.space_get_direct_state(vspace)
	var pts := []                        # [x, z, ix, iz]
	if r.has("line"):
		var L = r.line
		var k := 0
		for i in range(0, L.pts.size(), maxi(1, int(round(step)))):
			var p: Vector3 = L.pts[i]
			var q: Vector3 = L.pts[mini(i + 1, L.pts.size() - 1)] - p
			var side := Vector3(-q.z, 0, q.x).normalized() if q.length() > 0.01 else Vector3.RIGHT
			var half: float = L.hs(float(i)) + L.WALL_V - 0.3          # (inside the tunnel walls: between the city slots
			for j in range(-int(half / step), int(half / step) + 1):  #  there's no ground over it, by design)
				var s := p + side * (j * step)
				pts.append([s.x, s.z, k, j])
			k += 1
	else:
		var nx := int(ceil((r.x1 - r.x0) / step)); var nz := int(ceil((r.z1 - r.z0) / step))
		for ix in nx:
			for iz in nz:
				var x: float = r.x0 + (ix + 0.5) * step + 0.013; var z: float = r.z0 + (iz + 0.5) * step + 0.017
				if r.has("circle") and Vector2(x - TempleSite.AT.x, z - TempleSite.AT.z).length() > float(r.circle) - 0.5: continue
				pts.append([x, z, ix, iz])
	var vq := PhysicsRayQueryParameters3D.new(); vq.hit_back_faces = false
	var pq := PhysicsRayQueryParameters3D.new(); pq.collision_mask = mask; pq.hit_from_inside = true; pq.collide_with_areas = false
	_t_yield = Time.get_ticks_msec()
	for P in pts:
		var x: float = P[0]; var z: float = P[1]
		var y: float = r.top
		var any := false
		for layer in 12:
			vq.from = Vector3(x, y, z); vq.to = Vector3(x, RESCUE_Y, z)
			var h := vstate.intersect_ray(vq)
			if h.is_empty(): break
			var hy: float = h.position.y
			y = hy - 0.03
			if (h.normal as Vector3).y < UP_MIN: continue
			any = true
			pq.from = Vector3(x, hy + 0.3, z); pq.to = Vector3(x, hy - FLOOR_TOL, z)
			if not world_space.intersect_ray(pq).is_empty(): continue
			pq.from = Vector3(x, hy - FLOOR_TOL, z); pq.to = Vector3(x, RESCUE_Y, z); pq.hit_from_inside = false
			var below := world_space.intersect_ray(pq); pq.hit_from_inside = true
			var kind := 0 if below.is_empty() else 1                          # 0 abyss, 1 sink
			if kind == 0 and not _falls(Vector3(x, hy - 0.05, z)): kind = 1    # (a sliver a body can't pass / has no room in:
			                                                                  #  not an abyss — e.g. a 15 cm lip beside a wall)
			var drop: float = hy - RESCUE_Y if below.is_empty() else hy - float(below.position.y)
			var key := Vector3i(P[2], P[3], kind)
			if not cells.has(key) or float(cells[key].y) < hy:
				cells[key] = {"x": x, "z": z, "y": hy, "drop": drop, "src": int(h.get("collider_id", -1))}
		if not any:                                                           # open air: is there any floor at all?
			pq.from = Vector3(x, r.top, z); pq.to = Vector3(x, RESCUE_Y, z); pq.hit_from_inside = false
			var hit := world_space.intersect_ray(pq); pq.hit_from_inside = true
			if hit.is_empty() and _falls(Vector3(x, r.top, z)):
				cells[Vector3i(P[2], P[3], 2)] = {"x": x, "z": z, "y": 0.0, "drop": -RESCUE_Y, "src": -1}
		n += 1
		if Time.get_ticks_msec() - _t_yield > 400:
			await get_tree().physics_frame
			vstate = PhysicsServer3D.space_get_direct_state(vspace)
			_t_yield = Time.get_ticks_msec()
	var found := _cluster(r.name, cells)
	info.append("%s: %d points at %.2f m in %d ms → %d cluster(s)" % [r.name, n, step, Time.get_ticks_msec() - t0, found])

func _cluster(region: String, cells: Dictionary) -> int:
	var seen := {}
	var found := 0
	for key in cells:
		if seen.has(key): continue
		var stack := [key]; seen[key] = true
		var members := []
		while not stack.is_empty():
			var k: Vector3i = stack.pop_back(); members.append(k)
			for dx in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					var nk := Vector3i(k.x + dx, k.y + dz, k.z)
					if cells.has(nk) and not seen.has(nk) and absf(float(cells[nk].y) - float(cells[k].y)) < 1.0: seen[nk] = true; stack.append(nk)
		var lo := Vector3(INF, INF, INF); var hi := -lo; var drop := 0.0; var srcs := {}
		var cen := Vector3.ZERO
		for k in members:
			var s: Dictionary = cells[k]
			var p := Vector3(s.x, s.y, s.z)
			lo = lo.min(p); hi = hi.max(p); cen += p; drop = maxf(drop, float(s.drop))
			if not srcs.has(s.src): srcs[s.src] = [0, p]
			srcs[s.src][0] += 1
		cen /= members.size()
		var kind: String = ["abyss", "sink", "void"][(members[0] as Vector3i).z]
		var order := srcs.keys(); order.sort_custom(func(a, b): return srcs[a][0] > srcs[b][0])
		var top_src := []
		for si in order.slice(0, 3):
			top_src.append("(nothing visible)" if si < 0 or si >= vsrc.size() else vsrc[si] + _colour_of(si, srcs[si][1]))
		var allowed := ""
		if kind == "sink":
			for s in top_src.slice(0, 1):
				for word in NON_SOLID_BY_DESIGN:
					if word in String(s).to_lower(): allowed = NON_SOLID_BY_DESIGN[word]
		# (carhole-1105) the 2×2 block must be made of THIS cluster's cells: testing the whole region's let a 5 cm glass lip on a
		# sky-bridge 38 m up borrow its "block" from a parked pickup's cells straight under it (Lumen North box_neon_0_-2)
		var mine := {}
		for k in members: mine[k] = true
		var block := false
		for k in members:
			if mine.has(Vector3i(k.x + 1, k.y, k.z)) and mine.has(Vector3i(k.x, k.y + 1, k.z)) and mine.has(Vector3i(k.x + 1, k.y + 1, k.z)): block = true; break
		clusters.append({"region": region, "kind": kind, "cells": members.size(), "m2": members.size() * step * step, "block": block,
			"centre": [snappedf(cen.x, 0.1), snappedf(cen.y, 0.1), snappedf(cen.z, 0.1)],
			"min": [snappedf(lo.x, 0.1), snappedf(lo.y, 0.1), snappedf(lo.z, 0.1)], "max": [snappedf(hi.x, 0.1), snappedf(hi.y, 0.1), snappedf(hi.z, 0.1)],
			"drop": snappedf(drop, 0.1), "src": top_src.slice(0, 3), "allowed": allowed})
		found += 1
	return found

# ---------------------------------------------------------------- verdicts
func _bad(c: Dictionary) -> bool:
	if c.kind == "abyss" or c.kind == "void": return true
	return c.kind == "sink" and float(c.m2) >= SINK_MIN_M2 and c.block and c.allowed == ""

func _verdicts(regions: Array, only: PackedStringArray) -> void:
	clusters.sort_custom(func(a, b): return float(a.m2) > float(b.m2))
	for r in regions:
		if not only.is_empty() and not (r.name in only): continue
		var bad := []; var allowed := []; var small := 0; var thin := 0
		for c in clusters:
			if c.region != r.name: continue
			if _bad(c): bad.append(c)
			elif c.allowed != "": allowed.append(c)
			elif c.kind == "sink" and float(c.m2) >= SINK_MIN_M2: thin += 1
			else: small += 1
		for c in bad.slice(0, 25): info.append("HOLE %s" % _fmt(c))
		if bad.size() > 25: info.append("HOLE … %d more in %s" % [bad.size() - 25, r.name])
		var al := {}
		for c in allowed: al[c.allowed] = int(al.get(c.allowed, 0)) + int(c.cells)
		if not al.is_empty(): info.append("%s: not solid by design (not holes): %s" % [r.name, al])
		var ab := bad.filter(func(c): return c.kind != "sink").size()
		T["H1 %s: no bottomless spot (abyss/void clusters: %d)" % [r.name, ab]] = ab == 0
		var sk := bad.size() - ab
		T["H2 %s: every surface you can stand on has a floor collider ≤ %.0f m under it (sink clusters ≥ %.0f m² with a 2×2 m block: %d · thin lines/rings: %d · smaller: %d)" % [r.name, FLOOR_TOL, SINK_MIN_M2, sk, thin, small]] = sk == 0

# ---------------------------------------------------------------- (DK-138) H4: every elevator stop's door threshold
## Zeke 11-13 13:28 (Aurelion's top stop): NO floor under the open doors, "I can see straight through the tower". H1/H2 were
## blind twice over: their 1 m grid stepped over the 0.3 m strip, and an open-air cell passes when ANY floor is below it (the
## lobby, 855 m down). Here every node in the "elevator_stops" group (tower_elevator.gd audit_stops/park/release) is parked at
## each stop with its doors open and the strip you WALK across — from inside the car to past the landing door, the opening's
## width — is sampled every TH_STEP: a floor COLLIDER within TH_TOL of the floor's level (the real world) AND, outside the car,
## a VISIBLE up-facing surface there (the copy: what you see). A run of ≥ 2 bad samples across the walk (≥ ~5 cm) is a hole —
## a 2 cm sill gap between the landing slab and the car floor is a real elevator's, not a hole.
const TH_STEP := 0.05
const TH_TOL := 0.06
func _thresholds() -> void:
	var els := get_tree().get_nodes_in_group("elevator_stops")
	var n_stops := 0; var holes := []
	var vstate := PhysicsServer3D.space_get_direct_state(vspace)
	var vq := PhysicsRayQueryParameters3D.new(); vq.hit_back_faces = false
	var pq := PhysicsRayQueryParameters3D.new(); pq.collision_mask = mask; pq.collide_with_areas = false
	for el in els:
		if not el.has_method("audit_stops"): continue
		for st in el.audit_stops():
			n_stops += 1
			el.audit_park(int(st.floor))
			for i in 3: await get_tree().physics_frame
			var xf: Transform3D = st.xf; var y: float = st.y
			var x0: float = minf(st.x_in, st.x_out); var x1: float = maxf(st.x_in, st.x_out)
			var hw: float = st.half_w
			var bad_runs := []                                     # [z, x from, x to, what]
			var z := -hw + 0.013
			while z <= hw:
				var run_n := 0; var run_a := 0.0; var what := ""
				var x := x0 + 0.011
				while x <= x1 + 0.0001:
					var why := ""
					var at: Vector3 = xf * Vector3(x, y, z)
					pq.from = at + Vector3(0, 0.25, 0); pq.to = at - Vector3(0, TH_TOL + 0.1, 0)
					var h := world_space.intersect_ray(pq)
					if h.is_empty() or absf(float(h.position.y) - at.y) > TH_TOL or (h.normal as Vector3).y < UP_MIN: why = "no floor collider"
					if why == "" and x < float(st.car_edge):              # (the car itself isn't in the copy: it moves)
						vq.from = at + Vector3(0, 0.25, 0); vq.to = at - Vector3(0, TH_TOL + 0.1, 0)
						var v := vstate.intersect_ray(vq)
						if v.is_empty() or absf(float(v.position.y) - at.y) > TH_TOL: why = "no visible floor"
					if why != "":
						if run_n == 0: run_a = x; what = why
						run_n += 1
					else:
						if run_n >= 2: bad_runs.append([z, run_a, x - TH_STEP, what])
						run_n = 0
					x += TH_STEP
				if run_n >= 2: bad_runs.append([z, run_a, x - TH_STEP, what])
				z += TH_STEP
			el.audit_release()
			if not bad_runs.is_empty():
				var xa := INF; var xb := -INF; var za := INF; var zb := -INF
				for b in bad_runs: xa = minf(xa, b[1]); xb = maxf(xb, b[2]); za = minf(za, b[0]); zb = maxf(zb, b[0])
				holes.append(st.name)
				info.append("HOLE elevator threshold %s: %d bad walk lines (%s) — local x %.2f…%.2f z %.2f…%.2f at floor y %.2f (world %s)" % [st.name,
					bad_runs.size(), bad_runs[0][3], xa, xb, za, zb, y, (xf * Vector3((xa + xb) * 0.5, y, 0)).snapped(Vector3.ONE * 0.1)])
	info.append("elevator thresholds: %d elevator(s), %d stop(s) sampled every %.2f m" % [els.size(), n_stops, TH_STEP])
	T["H4 elevators: every stop's door threshold has a floor collider + a visible floor under it, car to landing (%d stops; holes: %s)" % [n_stops, ", ".join(holes) if not holes.is_empty() else "none"]] = holes.is_empty() and n_stops > 0

func _fmt(c: Dictionary) -> String:
	return "%s %s %.0f m² at %s (x %.1f…%.1f z %.1f…%.1f y %.1f…%.1f) drop %.1f m — %s" % [c.region, c.kind, c.m2, c.centre,
		c.min[0], c.max[0], c.min[2], c.max[2], c.min[1], c.max[1], c.drop, ", ".join(c.src)]

func _probe(x: float, z: float) -> void:
	var vstate := PhysicsServer3D.space_get_direct_state(vspace)
	var vq := PhysicsRayQueryParameters3D.new(); vq.hit_back_faces = false
	var y := 900.0
	for i in 12:
		vq.from = Vector3(x, y, z); vq.to = Vector3(x, RESCUE_Y, z)
		var h := vstate.intersect_ray(vq)
		if h.is_empty(): break
		info.append("probe %.1f,%.1f visual y %.2f n %s %s" % [x, z, h.position.y, h.normal, _src_of(h)])
		y = h.position.y - 0.03
	var pq := PhysicsRayQueryParameters3D.new(); pq.collision_mask = mask
	y = 900.0
	for i in 12:
		pq.from = Vector3(x, y, z); pq.to = Vector3(x, RESCUE_Y, z)
		var h := world_space.intersect_ray(pq)
		if h.is_empty(): break
		info.append("probe %.1f,%.1f solid y %.2f %s" % [x, z, h.position.y, h.collider.get_path() if h.collider else "?"])
		y = h.position.y - 0.03

func _src_of(h: Dictionary) -> String:
	var i := int(h.get("collider_id", -1))
	if i < 0 or i >= vsrc.size(): return "?"
	return vsrc[i] + _colour_of(i, h.position)

## " #rrggbb" — the colour you SEE there (a MultiMesh instance's colour, else the material's albedo), "" if unknown
func _colour_of(i: int, at: Vector3) -> String:
	var g = vinfo[i][0]; var per: int = vinfo[i][1]
	if not is_instance_valid(g): return ""
	var c = null
	if g is MultiMeshInstance3D and per > 0 and g.multimesh.use_colors:     # the instance whose box holds the hit (smallest)
		var mm: MultiMesh = g.multimesh; var ab := mm.mesh.get_aabb(); var best := INF
		var local: Vector3 = (g as Node3D).global_transform.affine_inverse() * at
		for k in mm.instance_count:
			var xf := mm.get_instance_transform(k)
			if xf.basis.determinant() == 0.0: continue
			var lp := xf.affine_inverse() * local
			if ab.grow(0.02).has_point(lp):
				var vol := absf(xf.basis.determinant())
				if vol < best: best = vol; c = mm.get_instance_color(k)
	if c == null and g is GeometryInstance3D and g.material_override is BaseMaterial3D:
		c = (g.material_override as BaseMaterial3D).albedo_color
	if c == null and g is MeshInstance3D and g.mesh and g.mesh.get_surface_count() > 0 and g.mesh.surface_get_material(0) is BaseMaterial3D:
		c = (g.mesh.surface_get_material(0) as BaseMaterial3D).albedo_color
	return " #" + (c as Color).to_html(false) if c != null else ""

# ---------------------------------------------------------------- H3 the rescue lands where you last stood, same destination
## (fix8e-1123, DK-8E — the 8E gate's holes H3a/H3c/H3e, red 2 of 4 runs on main, green on live) world.gd rescues a fallen player and
## records safe spots in _process (once per RENDERED frame); _fall waited a fixed 6 PHYSICS frames. On a loaded box (every city built,
## frames > 6/90 s ≈ 67 ms) all 6 steps ran inside one render frame ⇒ no rescue yet ⇒ "landed" mid-fall (H3e read y −31.36 = −30 − 20 m/s
## × 6/90 s: six unrescued steps). The rule (vrgame-testing §2b): wait for the OUTCOME — the rescue counter moving — not a step count;
## _stand also waits for a few RENDERED frames so _track_safe has run. Guard: HOLES_SLOW_MS=120 (every rendered frame +120 ms during H3)
## must stay green (old code: H3a/H3c/H3e red under it).
var _w_rescue: Node = null
func _stand(pl, at: Vector3, secs := 0.8) -> void:
	pl.global_position = at + Vector3(0, 0.3, 0); pl.velocity = Vector3.ZERO
	var t := 0.0
	while t < secs:
		await get_tree().physics_frame; t += get_physics_process_delta_time()
	for i in 3: await get_tree().process_frame                       # (fix8e) _track_safe runs per rendered frame

func _fall(pl, at: Vector3) -> Vector3:
	var r0: int = int(_w_rescue.get("rescues")) if _w_rescue else -1
	pl.global_position = Vector3(at.x, -30.0, at.z); pl.velocity = Vector3(0, -20, 0)
	if _w_rescue == null:
		for i in 6: await get_tree().physics_frame
		return pl.global_position
	var n := 0
	while int(_w_rescue.get("rescues")) == r0 and n < 600:            # (fix8e) until the rescue has RUN (≤ 600 steps ≈ 6.7 s game time)
		await get_tree().physics_frame; n += 1
	for i in 2: await get_tree().physics_frame                       # (the landing settles, as the old 6-step wait allowed)
	return pl.global_position

var _slow_ms := int(OS.get_environment("HOLES_SLOW_MS")) if OS.get_environment("HOLES_SLOW_MS").is_valid_int() else 0
func _slow_frame() -> void: OS.delay_msec(_slow_ms)

func _rescue_checks(w: Node3D, dest) -> void:
	var pl = w.player
	if not (pl is CharacterBody3D) or dest == null: T["H3 rescue: a desktop player + the destinations"] = false; return
	pl.set_physics_process(true)
	_w_rescue = w
	if _slow_ms > 0 and not get_tree().process_frame.is_connected(_slow_frame): get_tree().process_frame.connect(_slow_frame)   # (fix8e guard)
	await _rescue_checks_body(w, dest, pl)
	if get_tree().process_frame.is_connected(_slow_frame): get_tree().process_frame.disconnect(_slow_frame)

func _rescue_checks_body(w: Node3D, dest, pl) -> void:
	w.safe_spots.clear(); w._last_rescue = {"t": -100.0, "p": Vector3.INF}
	# (a) Midtown: stand on its street beside the pad, then 8.5 m on, fall from elsewhere in Midtown → the last spot, in Midtown
	var mt: Vector3 = dest.cities.midtown_nyc.pad
	await _stand(pl, mt + Vector3(-3, 0, 3)); await _stand(pl, mt + Vector3(3, 0, -3))
	var last: Dictionary = w.safe_spots.back() if not w.safe_spots.is_empty() else {}
	var r0: int = w.rescues
	var got := await _fall(pl, mt + Vector3(120, 0, -90))
	info.append("rescue midtown: spots %d, last %s, landed %s (%s), rescues %d → %d" % [w.safe_spots.size(), last.get("p"), got, w.dest_at(got), r0, w.rescues])
	T["H3a a fall in Midtown lands on the last spot I stood on in Midtown (not the temple)"] = w.rescues == r0 + 1 and not last.is_empty() \
		and last.dest == "midtown_nyc" and got.distance_to(last.p) < 0.8 and w.dest_at(got) == "midtown_nyc"
	# (b) the SAME spot again within RESCUE_LOOP_S (it let me fall again) → an older spot, still Midtown
	var got2 := await _fall(pl, mt + Vector3(120, 0, -90))
	T["H3b falling again right after a rescue lands on an OLDER spot, not the same one"] = got2.distance_to(got) > 2.0 and w.dest_at(got2) == "midtown_nyc"
	# (c) a destination I never stood in (Chicago) → beside its arrival pad, on a floor, not on the pad
	var ch: Vector3 = dest.cities.loop_chicago.pad
	var got3 := await _fall(pl, ch + Vector3(-150, 0, 80))
	var flat := Vector2(got3.x - ch.x, got3.z - ch.z).length()
	T["H3c a fall in a city I never stood in lands beside its pad (%.1f m off it, not on it)" % flat] = w.dest_at(got3) == "loop_chicago" and flat > dest.PAD_R + 0.5 and flat < 6.0
	# (d) Lumen: the last spot in Lumen, even with newer spots elsewhere (the temple) on the list
	var city: Node3D = w.get_node("City")
	await _stand(pl, city.to_global(Vector3(0, 0.0, -300)))           # (the north avenue)
	var lum: Dictionary = w.safe_spots.back() if not w.safe_spots.is_empty() else {}
	await _stand(pl, w.SPAWN + Vector3(2, 0, 2))
	w._last_rescue = {"t": -100.0, "p": Vector3.INF}
	var got4 := await _fall(pl, city.to_global(Vector3(-116, 0, -60)))  # (the old tram gap's x/z)
	T["H3d a fall in Lumen lands on my last Lumen spot (not the temple I stood in since)"] = not lum.is_empty() and lum.dest == "city" and got4.distance_to(lum.p) < 0.8
	# (e) the temple: back where I stood in the temple
	w._last_rescue = {"t": -100.0, "p": Vector3.INF}
	var got5 := await _fall(pl, TempleSite.AT + Vector3(60, 0, 60))
	T["H3e a fall from the temple yard lands in the temple (%s)" % got5] = w.dest_at(got5) == "temple" and got5.distance_to(w.SPAWN + Vector3(2, 0, 2)) < 1.5
	# (f) a spot ON a teleport pad is never used
	w.safe_spots.clear(); w._last_rescue = {"t": -100.0, "p": Vector3.INF}
	w.safe_spots.append({"p": mt + Vector3(0, 0.05, 0), "dest": "midtown_nyc"})
	var got6 := await _fall(pl, mt + Vector3(50, 0, 50))
	T["H3f a remembered spot on a teleport pad is skipped (landed %.1f m from the pad)" % Vector2(got6.x - mt.x, got6.z - mt.z).length()] = \
		Vector2(got6.x - mt.x, got6.z - mt.z).length() > dest.PAD_R + 0.5 and w.dest_at(got6) == "midtown_nyc"

# ---------------------------------------------------------------- Zeke 11-04: "a YELLOW RING" near the pads / the course
## every YELLOW piece you can see within NEAR_M of a landing pad or a course ring: its top, and whether a collider holds
## you there (info lines; a yellow piece with no collider under its top is also an H2 sink above if it's big enough)
const NEAR_M := 60.0
func _yellow_near_pads(w: Node3D, city, big) -> void:
	var marks := []
	if big and big.skylanes: for pd in big.skylanes.pads: marks.append(["pad", (city as Node3D).to_global(pd.top)])
	if city and city.get("rings") != null: for rg in city.rings: marks.append(["ring", (rg.node as Node3D).global_position])
	var pq := PhysicsRayQueryParameters3D.new(); pq.collision_mask = mask; pq.hit_from_inside = true
	var n := 0; var bad := 0
	for i in vinfo.size():
		var g = vinfo[i][0]
		if not is_instance_valid(g): continue
		var items := []                                         # [top centre (world), size, colour]
		if g is MultiMeshInstance3D and g.multimesh.use_colors:
			var mm: MultiMesh = g.multimesh; var ab := mm.mesh.get_aabb()
			for k in mm.instance_count:
				var c := mm.get_instance_color(k)
				if not _yellow(c): continue
				var xf: Transform3D = (g as Node3D).global_transform * mm.get_instance_transform(k)
				var wb: AABB = xf * ab
				items.append([Vector3(wb.get_center().x, wb.end.y, wb.get_center().z), wb.size, c])
		elif g is MeshInstance3D:
			var c = (g.material_override as BaseMaterial3D).albedo_color if g.material_override is BaseMaterial3D else null
			if c == null or not _yellow(c): continue
			var wb: AABB = (g as Node3D).global_transform * (g as MeshInstance3D).get_aabb()
			items.append([Vector3(wb.get_center().x, wb.end.y, wb.get_center().z), wb.size, c])
		for it in items:
			var top: Vector3 = it[0]; var near := ""; var nd := NEAR_M
			for m in marks:
				var d: float = (m[1] as Vector3).distance_to(top)
				if d < nd: nd = d; near = "%s %.0f m" % [m[0], d]
			if near == "": continue
			var sz: Vector3 = it[1]
			if sz.x < 0.5 or sz.z < 0.5: continue                # (too small to stand on)
			var by_design := ""
			for word in NON_SOLID_BY_DESIGN: if word in vsrc[i].to_lower(): by_design = NON_SOLID_BY_DESIGN[word]
			if by_design != "":
				info.append("yellow %s #%s top %s — %s — not solid by design: %s" % [vsrc[i], (it[2] as Color).to_html(false), top.snapped(Vector3.ONE * 0.1), near, by_design])
				continue
			var held := _piece_holds(i, top, sz, pq)
			n += 1
			if not held: bad += 1
			if not held or n <= 12:
				info.append("yellow %s #%s top %s size %s — %s — %s" % [vsrc[i], (it[2] as Color).to_html(false), top.snapped(Vector3.ONE * 0.1), sz.snapped(Vector3.ONE * 0.1), near, "SOLID on top" if held else "NO COLLIDER (you'd fall through)"])
	info.append("yellow pieces ≥ 0.5 m within %.0f m of a pad or ring: %d, with no collider on top: %d" % [NEAR_M, n, bad])
	T["H4 every yellow piece you can stand on near the pads + the swing course holds you (%d of %d don't)" % [bad, n]] = bad == 0

## a ≤ 25 cm grid over the piece's footprint: wherever the VISIBLE top you'd land on is this source, is there a floor under it?
func _piece_holds(i: int, top: Vector3, sz: Vector3, pq: PhysicsRayQueryParameters3D) -> bool:
	var vstate := PhysicsServer3D.space_get_direct_state(vspace)
	var vq := PhysicsRayQueryParameters3D.new(); vq.hit_back_faces = false
	var na := clampi(int(sz.x / 0.25), 4, 40); var nb := clampi(int(sz.z / 0.25), 4, 40)      # (≤ 25 cm apart: a 36 cm ring tube)
	for a in na + 1:
		for b in nb + 1:
			var x := top.x + (float(a) / na - 0.5) * sz.x; var z := top.z + (float(b) / nb - 0.5) * sz.z
			vq.from = Vector3(x, top.y + 1.0, z); vq.to = Vector3(x, top.y - sz.y - 0.5, z)
			var h := vstate.intersect_ray(vq)
			if h.is_empty() or int(h.get("collider_id", -1)) != i or (h.normal as Vector3).y < UP_MIN: continue
			pq.from = h.position + Vector3(0, 0.3, 0); pq.to = h.position - Vector3(0, FLOOR_TOL, 0)
			if world_space.intersect_ray(pq).is_empty(): return false
	return true

static func _yellow(c: Color) -> bool:
	return c.s > 0.45 and c.v > 0.55 and c.h > 0.09 and c.h < 0.19

## can a body (a 0.25 m sphere — the player capsule is 0.3) drop from `p` all the way to the rescue depth?
var _sph: SphereShape3D
func _falls(p: Vector3) -> bool:
	if _sph == null: _sph = SphereShape3D.new(); _sph.radius = 0.25
	var q := PhysicsShapeQueryParameters3D.new(); q.shape = _sph; q.collision_mask = mask
	q.transform = Transform3D(Basis(), p + Vector3(0, -0.3, 0)); q.motion = Vector3(0, RESCUE_Y - p.y, 0)
	if not world_space.intersect_shape(q, 1).is_empty(): return false     # (no room for a body here at all)
	var r := world_space.cast_motion(q)
	return r.size() > 0 and float(r[0]) >= 0.999

extends SceneTree
## CITY v2 colliders + determinism (headless, no bot):  godot --headless --path <project> -s <harness>/city2_colliders.gd -- [district]
## K1 roofs: a ray straight down onto a building (inside its footprint, clear of roof units) stops at its real height
## K2 walls: a ray toward a footprint edge at mid-height (from 3 m out) stops at the edge (± modules' 1.4 m max depth)
## K3 sidewalks stand at +0.15 (the kerb), roadway at 0 · K4 same seed → the same city (instances, shapes, styles)
## K5 build time
const City2 := preload("res://scripts/city2.gd")
var city
var T := {}

func _initialize() -> void:
	var d := "midtown_nyc"
	for a in OS.get_cmdline_user_args(): d = a
	var root3 := Node3D.new(); get_root().add_child(root3)
	city = City2.new(); root3.add_child(city); city.build(d)
	var city_b = City2.new(); city_b.build(d)
	var A: Dictionary = city.describe(); var B: Dictionary = city_b.describe()
	T["K4 same seed → same city (instances %d, shapes %d)" % [A.instances, A.shapes]] = A.instances == B.instances and A.shapes == B.shapes and JSON.stringify(A.styles) == JSON.stringify(B.styles)
	city_b.free()
	T["K5 builds in < 5 s (%d ms)" % A.built_ms] = A.built_ms < 5000
	_run.call_deferred()

func _run() -> void:
	for i in 3: await physics_frame
	var space: PhysicsDirectSpaceState3D = city.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var roof_ok := 0; var roof_n := 0; var wall_ok := 0; var wall_n := 0; var worst := []; var blocked := 0
	var rings := []                                       # (K2: every footprint, to tell a neighbour in the ray's way)
	for b in city.data.buildings:
		var r := PackedVector2Array()
		for p in b.p: r.append(Vector2(p[0], p[1]))
		rings.append([b, r])
	for b in city.data.buildings:
		var ring := PackedVector2Array()
		for p in b.p: ring.append(Vector2(p[0], p[1]))
		# K1: a point well inside the footprint
		for t in 12:
			var lo := Vector2(INF, INF); var hi := -lo
			for p in ring: lo = lo.min(p); hi = hi.max(p)
			var q := Vector2(rng.randf_range(lo.x, hi.x), rng.randf_range(lo.y, hi.y))
			if not Geometry2D.is_point_in_polygon(q, ring): continue
			var near := false
			for i in ring.size():
				if Geometry2D.get_closest_point_to_segment(q, ring[i], ring[(i + 1) % ring.size()]).distance_to(q) < 1.5: near = true
			if near: continue
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(q.x, b.h + 0.5, q.y), Vector3(q.x, b.h - 3.0, q.y)))
			roof_n += 1
			if hit and absf(hit.position.y - b.h) < 0.1: roof_ok += 1
			elif worst.size() < 5: worst.append("roof %s h %.1f hit %s" % [b.id, b.h, str(hit.position.y) if hit else "none"])
			break
		# K2: the longest exposed edge, mid-height above any neighbour
		var best := -1; var bl := 0.0
		for i in ring.size():
			var L := ring[i].distance_to(ring[(i + 1) % ring.size()])
			if L > bl and float(b.e[i][0]) == 0.0: bl = L; best = i
		if best < 0 or bl < 4.0 or b.min_h > 0.5: continue
		var a: Vector2 = ring[best]; var c: Vector2 = ring[(best + 1) % ring.size()]
		var m := (a + c) * 0.5; var tn := (c - a).normalized(); var n := Vector2(tn.y, -tn.x)
		if Geometry2D.is_point_in_polygon(m + n * 0.05, ring): n = -n
		var y: float = minf(b.h * 0.5, b.h - 2.0)
		var from := Vector3(m.x + n.x * 3.0, y, m.y + n.y * 3.0); var to := Vector3(m.x - n.x * 1.0, y, m.y - n.y * 1.0)
		var hw := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
		if hw and Vector2(hw.position.x, hw.position.z).distance_to(m) >= 1.45 and _on_other(rings, b, Vector2(hw.position.x, hw.position.z), y):
			blocked += 1; continue                       # another real building stands < 3 m off this wall (Tokyo, Dubai's towers)
		wall_n += 1
		if hw and Vector2(hw.position.x, hw.position.z).distance_to(m) < 1.45: wall_ok += 1
	T["K1 roofs where the real height is (%d/%d)" % [roof_ok, roof_n]] = roof_ok >= roof_n * 0.97
	T["K2 walls where the real footprint edge is (%d/%d; %d rays blocked by a neighbour < 3 m away)" % [wall_ok, wall_n, blocked]] = wall_ok >= wall_n * 0.95
	# K3 kerb + roadway
	var kerb_ok := 0; var kerb_n := 0; var road_ok := 0; var road_n := 0
	for blk in city.data.blocks:
		var t: Array = blk.tris
		if t.size() < 6: continue
		var cx: float = (t[0] + t[2] + t[4]) / 3.0; var cz: float = (t[1] + t[3] + t[5]) / 3.0
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(cx, 2.0, cz), Vector3(cx, -1.0, cz)))
		var inside_b := false
		for b in city.data.buildings:
			var ring := PackedVector2Array()
			for p in b.p: ring.append(Vector2(p[0], p[1]))
			if Geometry2D.is_point_in_polygon(Vector2(cx, cz), ring): inside_b = true; break
		if inside_b: continue
		kerb_n += 1
		if hit and absf(hit.position.y - 0.15) < 0.02: kerb_ok += 1
	for r in city.data.roads:
		if r.cls == "service": continue
		var p: Array = r.pts[r.pts.size() / 2]
		if absf(p[0]) > city.data.size * 0.5 - 5 or absf(p[1]) > city.data.size * 0.5 - 5: continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p[0], 2.0, p[1]), Vector3(p[0], -1.0, p[1])))
		road_n += 1
		if hit and absf(hit.position.y) < 0.03: road_ok += 1
	T["K3 sidewalks at +0.15 (%d/%d), roadway at 0 (%d/%d)" % [kerb_ok, kerb_n, road_ok, road_n]] = kerb_ok >= kerb_n * 0.9 and road_ok >= road_n * 0.9
	for k in T: print("%s %s" % ["PASS" if T[k] else "FAIL", k])
	for w in worst: print("info ", w)
	quit()

## a point on (≤ 1.5 m outside — its modules) or inside ANOTHER building's footprint, at a height that building reaches
static func _on_other(rings: Array, me: Dictionary, p: Vector2, y: float) -> bool:
	for e in rings:
		if e[0] == me or y > float(e[0].h) or y < float(e[0].get("min_h", 0.0)): continue
		var r: PackedVector2Array = e[1]
		if Geometry2D.is_point_in_polygon(p, r): return true
		for i in r.size():
			if Geometry2D.get_closest_point_to_segment(p, r[i], r[(i + 1) % r.size()]).distance_to(p) < 1.5: return true
	return false

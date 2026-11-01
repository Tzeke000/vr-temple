extends SceneTree
## INTERSTATE colliders + geometry (headless, no GPU):
##   godot --headless --path <project> -s <harness>/highway_checks.gd -- [id=nj_turnpike_15e]
## H1 every deck is solid: a ray down at the centreline every 10 m (from 0.3 m above the expected deck) lands within
##    0.15 m of the JSON's height (skipped: a ramp's first metres sunk under the mainline — flags 4/8)
## H2 bridge edges are walled: from 1.5 m in from the edge, 0.5 m above the deck, a ray outward hits the barrier
## H3 clearance: at every crossing of two decks, from the upper deck's soffit down to the first surface under it ≥ 4.9 m (16 ft)
## H4 grades: the JSON's points ≤ 7 % between neighbours; and the collider along each centreline (a ray every 1 m) has
##    no step > 0.1 m beyond that grade
## H5 determinism: two builds → identical counts + collider hash · H6 the pad: on the grass, ≥ 3 m headroom, ≥ 8 m off
##    every ribbon + pier
## Exits 1 on any FAIL.
const Highway := preload("res://scripts/highway.gd")
var hw
var T := {}

func _initialize() -> void:
	var id := "nj_turnpike_15e"
	for a in OS.get_cmdline_user_args(): id = a
	var root3 := Node3D.new(); get_root().add_child(root3)
	hw = Highway.new(); root3.add_child(hw)
	if not hw.build(id): print("FAIL build %s" % id); quit(1); return
	var b = Highway.new(); b.build(id)
	var A: Dictionary = hw.describe(); var B: Dictionary = b.describe()
	print("HIGHWAY ", JSON.stringify(A))
	T["H5 two builds identical (shapes %d, hash %d)" % [A.shapes, A.collider_hash]] = _sig(A) == _sig(B) \
		and A.shapes == B.shapes and A.collider_hash == B.collider_hash and A.barrier_m == B.barrier_m
	b.body.free(); b.free()
	_run.call_deferred()

func _sig(D: Dictionary) -> String:
	var c := D.duplicate(); c.erase("built_ms")
	return JSON.stringify(c)

## the way's points as Vector3 (x, y, z) + flags
func _pts(w: Dictionary) -> Array:
	var P := []; var raw: Array = w.pts
	for i in range(0, raw.size(), 3): P.append(Vector3(raw[i], raw[i + 2], raw[i + 1]))
	return P

func _down(space: PhysicsDirectSpaceState3D, x: float, z: float, y0: float, y1: float):
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, y0, z), Vector3(x, y1, z)))
	return hit.position.y if hit else null

func _run() -> void:
	for i in 3: await physics_frame
	var space: PhysicsDirectSpaceState3D = hw.get_world_3d().direct_space_state
	var d: Dictionary = hw.data
	# H1 + H4 (collider continuity)
	var n1 := 0; var bad1 := []; var n4 := 0; var bad4 := []; var grade_bad := []; var max_g := 0.0
	for wi in d.ways.size():
		var w: Dictionary = d.ways[wi]
		var P := _pts(w); var f: String = w.f
		var acc := 0.0; var next10 := 0.0; var prev_y = null; var prev_s := 0.0
		for i in P.size() - 1:
			var a: Vector3 = P[i]; var b: Vector3 = P[i + 1]
			var L := Vector2(b.x - a.x, b.z - a.z).length()
			if L < 0.01: continue
			var g := absf(b.y - a.y) / L
			if L > 2.0:                                           # (the JSON is rounded to 1 cm: allow that over short spans)
				g = maxf(0.0, absf(b.y - a.y) - 0.01) / L
				max_g = maxf(max_g, g)
				if g > 0.07 and grade_bad.size() < 6: grade_bad.append("way %d (%s) at %.0f,%.0f: %.1f %%" % [wi, w.id, a.x, a.z, g * 100])
			var sunk := (f[i].hex_to_int() | f[i + 1].hex_to_int()) & 12      # (under another ribbon: the ray finds that one)
			var s := 0.37                                         # (never exactly ON a segment's end: that's a seam)
			while s < L:
				var p := a.lerp(b, s / L)
				var here := acc + s
				if not sunk:
					var y = _down(space, p.x, p.z, p.y + 0.3, p.y - 1.0)
					if here >= next10 and here > 0.5 and (i < P.size() - 2 or L - s > 0.5):   # (not ON a run's end: the seam)
						n1 += 1; next10 = here + 10.0
						if y == null or absf(y - p.y) > 0.15:
							if bad1.size() < 8: bad1.append("way %d (%s) %.0f,%.0f want %.2f got %s" % [wi, w.id, p.x, p.z, p.y, str(y)])
							bad1.append(null)
					if y != null and prev_y != null and here - prev_s <= 1.5:
						n4 += 1
						if absf(y - prev_y) > 0.1 + 0.07 * (here - prev_s):
							if bad4.size() < 8: bad4.append("way %d (%s) %.0f,%.0f step %.2f" % [wi, w.id, p.x, p.z, y - prev_y])
							bad4.append(null)
					prev_y = y; prev_s = here
				else:
					prev_y = null
				s += 1.0
			acc += L
	T["H1 decks solid at the centreline every 10 m (%d rays, %d off)" % [n1, bad1.count(null)]] = bad1.is_empty()
	for x in bad1: if x: print("  H1 ", x)
	T["H4 grades ≤ 7 %% (max %.2f %%), collider steps ≤ 0.1 m (%d pairs, %d steps)" % [max_g * 100, n4, bad4.count(null)]] = grade_bad.is_empty() and bad4.is_empty()
	for x in grade_bad + bad4: if x: print("  H4 ", x)
	# H2: bridge edges (the builder's rule: y ≥ 3.5, or a bridge way ≥ 2 m; edge not open)
	var n2 := 0; var bad2 := []
	for wi in d.ways.size():
		var w: Dictionary = d.ways[wi]
		var P := _pts(w); var f: String = w.f; var hwid: float = float(w.w) * 0.5
		var acc := 0.0; var nxt := 10.0
		for i in range(1, P.size() - 1):
			acc += Vector2(P[i].x - P[i - 1].x, P[i].z - P[i - 1].z).length()
			if acc < nxt: continue
			var walled := func(k: int, flag: int) -> bool:
				return not (f[k].hex_to_int() & (flag | 4)) and (P[k].y >= 3.5 or (w.bridge and P[k].y >= 2.0))
			var t: Vector3 = P[i + 1] - P[i - 1]; t.y = 0; t = t.normalized(); var r := Vector3(-t.z, 0, t.x)
			for sd in [[-1.0, 1], [1.0, 2]]:
				var flag: int = sd[1]
				var ok_run := true
				for k in range(maxi(0, i - 2), mini(P.size(), i + 3)):
					if not walled.call(k, flag): ok_run = false
				if not ok_run: continue
				var o: Vector3 = P[i] + r * (float(sd[0]) * (hwid - 1.5))
				var ys = _down(space, o.x, o.z, P[i].y + 1.0, P[i].y - 1.5)
				if ys == null: continue
				n2 += 1; nxt = acc + 20.0
				var from := Vector3(o.x, ys + 0.5, o.z)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + r * float(sd[0]) * 3.0))
				if not hit:
					if bad2.size() < 8: bad2.append("way %d (%s) %.0f,%.0f side %d" % [wi, w.id, o.x, o.z, flag])
					bad2.append(null)
	T["H2 bridge edges stop a walker (%d rays, %d open)" % [n2, bad2.count(null)]] = bad2.is_empty() and n2 > 0
	for x in bad2: if x: print("  H2 ", x)
	# H3: clearance at the crossings
	var n3 := 0; var bad3 := []; var min_gap := INF
	for c in d.crossings:
		var yl := _y_at(d.ways[int(c[3])], c[0], c[1]); var yu := _y_at(d.ways[int(c[2])], c[0], c[1])
		# from inside the upper slab down: its soffit (the lowest one, if a sunk ramp's deck overlaps it), then the first
		# surface under that — whatever is there (the lower deck, or another ramp on fill above it) is what you drive on
		var soffit = _down(space, c[0], c[1], yu - 0.3, yl - 1.0)
		var below = null
		while soffit != null:
			below = _down(space, c[0], c[1], soffit - 0.05, yl - 1.0)
			if below == null or below < soffit - 2.2: break
			soffit = below; below = null
		n3 += 1
		var gap: float = (soffit - below) if soffit != null and below != null else -1.0
		if gap >= 0.0: min_gap = minf(min_gap, gap)
		if gap < 4.9:
			bad3.append("crossing %.0f,%.0f lower %.2f upper %.2f soffit %s below %s" % [c[0], c[1], yl, yu, str(soffit), str(below)])
	T["H3 clearance ≥ 4.9 m at %d crossings (min %.2f m)" % [n3, min_gap]] = bad3.is_empty() and n3 > 0
	for x in bad3.slice(0, 8): print("  H3 ", x)
	# H6: the pad
	var pad: Vector3 = hw.pad_spot()
	var g = _down(space, pad.x, pad.z, pad.y + 1.0, pad.y - 1.0)
	var head := space.intersect_ray(PhysicsRayQueryParameters3D.create(pad + Vector3(0, 0.1, 0), pad + Vector3(0, 3.1, 0)))
	var clear := INF
	for w in d.ways:
		var P := _pts(w)
		for i in P.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(Vector2(pad.x, pad.z), Vector2(P[i].x, P[i].z), Vector2(P[i + 1].x, P[i + 1].z))
			clear = minf(clear, q.distance_to(Vector2(pad.x, pad.z)) - float(w.w) * 0.5)
	for p in d.piers: clear = minf(clear, Vector2(p[0], p[1]).distance_to(Vector2(pad.x, pad.z)) - float(p[5]) * 0.5)
	T["H6 pad %s on the ground (y %s), headroom ≥ 3 m (%s), %.1f m off every ribbon/pier" % [str(pad), str(g), "clear" if head.is_empty() else "BLOCKED", clear]] = \
		g != null and absf(g - pad.y) < 0.05 and head.is_empty() and clear >= 8.0
	var fails := 0
	for k in T:
		print(("PASS " if T[k] else "FAIL ") + k)
		if not T[k]: fails += 1
	quit(1 if fails else 0)

## the JSON deck height of a way at (x, z): the nearest segment's interpolated y
func _y_at(w: Dictionary, x: float, z: float) -> float:
	var P := _pts(w); var best := INF; var y := 0.0
	for i in P.size() - 1:
		var a := Vector2(P[i].x, P[i].z); var b := Vector2(P[i + 1].x, P[i + 1].z)
		var q := Geometry2D.get_closest_point_to_segment(Vector2(x, z), a, b)
		var dd := q.distance_to(Vector2(x, z))
		if dd < best:
			best = dd; var t := 0.0 if a.distance_to(b) < 1e-4 else a.distance_to(q) / a.distance_to(b)
			y = lerpf(P[i].y, P[i + 1].y, t)
	return y

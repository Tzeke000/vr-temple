extends RefCounted
## HULL CHECK (hullfix-1113): can Jolt build this convex hull? Deploy 4C's boot-clean gate held on 8 ERROR lines — PropGuard.shrunk()
## pulled every point of t_bowl's tiny decomposed rim pieces (1.9 mm / 1 mm thick) 6 mm toward their centroid, so 4 query hulls
## collapsed to ~a point: Jolt "Could not find a suitable initial triangle because its area was too small" + "jolt_shape is null",
## and those queries silently saw nothing. The CLASS: never hand Jolt a hull it can't build — check with ok() BEFORE assigning
## ConvexPolygonShape3D.points (or querying with one), fall back when it fails. The guard: harness unit/hull_guard_unit.gd.
##   ok(pts)          — Jolt-buildable: ≥ 3 finite points and Jolt's own seed triangle (ConvexHullBuilder::Initialize: the point
##                      furthest from the origin, the point furthest from it, the point making the biggest triangle with both)
##                      has |cross|² ≥ 1e-12 (cMinTriangleAreaSq) — × SAFETY for float32 vs GDScript's float64
##   solid(pts, eps)  — ok() AND not flat: some point is ≥ eps off that seed triangle's plane (a real collider has a thickness)
##   why(pts)         — "" when ok(), else the reason (for a FAIL line / a log)
const MIN_TRI_AREA_SQ := 1.0e-12
const SAFETY := 16.0

static func why(pts: PackedVector3Array) -> String:
	if pts.size() < 3: return "%d points (< 3)" % pts.size()
	for p in pts:
		if not p.is_finite(): return "a non-finite point %s" % p
	var tri := _seed(pts)
	if tri[3] < MIN_TRI_AREA_SQ * SAFETY:
		return "seed triangle |cross|² " + str(tri[3]) + " < " + str(MIN_TRI_AREA_SQ * SAFETY) + " (collinear / collapsed to a point)"   # (no %g in GDScript)
	return ""

static func ok(pts: PackedVector3Array) -> bool:
	return why(pts) == ""

static func solid(pts: PackedVector3Array, eps := 0.0005) -> bool:
	if not ok(pts): return false
	var tri := _seed(pts)
	var a: Vector3 = pts[tri[0]]; var n := ((pts[tri[1]] as Vector3) - a).cross((pts[tri[2]] as Vector3) - a).normalized()
	var d := 0.0
	for p in pts: d = maxf(d, absf((p - a).dot(n)))
	return d >= eps

## [idx1, idx2, idx3, |cross|²] exactly as Jolt picks them
static func _seed(pts: PackedVector3Array) -> Array:
	var i1 := 0; var best := -1.0
	for i in pts.size():
		var d := pts[i].length_squared()
		if d > best: best = d; i1 = i
	var i2 := -1; best = -1.0
	for i in pts.size():
		if i == i1: continue
		var d := (pts[i] - pts[i1]).length_squared()
		if d > best: best = d; i2 = i
	var i3 := -1; best = -1.0
	for i in pts.size():
		if i == i1 or i == i2: continue
		var c := (pts[i1] - pts[i]).cross(pts[i2] - pts[i]).length_squared()
		if c > best: best = c; i3 = i
	return [i1, i2, i3, best]

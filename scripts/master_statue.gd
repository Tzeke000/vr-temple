extends RefCounted
## THE TEMPLE MASTER IN STONE (8D, statues8d-1121, list: DK-8D-1 — Zeke VR 11-21 21:37 "the earth temple statue doesn't look
## like a statue, it just kind of looks like a pillar"; 21:38 "it should look BETTER than a teaching statue … model it after one
## of the NPCs"; DECISION 21:38: each temple statue = that temple's MASTER NPC carved in stone). Until Deploy 9's master NPC
## exists this is a PLACEHOLDER master: a robed figure on a rough rock plinth, palms pressed together at the chest, looking out.
## Deploy 9 swaps the figure part for the NPC's likeness — the plinth, the fit rule and the guard stay.
##
## THE FIT RULE (earth_casts' look rule, guard G6): the centrepiece is an earth ROCK ("statue" kind — every earth move works on
## it, it rebuilds when destroyed) whose collider is the frustum of earth_power.STATUE. Every vertex of this look is clamped
## INSIDE that frustum, so no hand ever sinks into visible stone and the collider never shows as air around a thin figure.
## The look carries the rock shader's vertex colours (R cavity, G tint, B soil height) like every other rock.

const E := preload("res://scripts/earth_power.gd")

## the figure, frustum-centred (y from −h/2 at the floor to +h/2 at the top): [primitive, transform, chip depth, soil?]
static func parts() -> Array:
	var sp: Dictionary = E.STATUE
	var h: float = float(sp.height); var y0 := -h * 0.5
	var out := []
	var plinth := CylinderMesh.new(); plinth.bottom_radius = float(sp.radius) * 0.97; plinth.top_radius = float(sp.radius) * 0.84
	plinth.height = 0.55; plinth.radial_segments = 14; plinth.rings = 2
	out.append([plinth, Transform3D(Basis(), Vector3(0, y0 + 0.275, 0)), 0.05, true])
	var s := (h - 0.55) / 1.75                                    # the figure is ~1.75 m of a person, scaled to fill the rest
	var f0 := y0 + 0.55                                           # its feet
	var robe := CylinderMesh.new(); robe.bottom_radius = 0.34 * s; robe.top_radius = 0.17 * s; robe.height = 0.95 * s
	robe.radial_segments = 16; robe.rings = 4
	out.append([robe, Transform3D(Basis().scaled(Vector3(1, 1, 0.85)), Vector3(0, f0 + 0.475 * s, 0)), 0.012, false])
	var torso := CylinderMesh.new(); torso.top_radius = 0.2 * s; torso.bottom_radius = 0.165 * s; torso.height = 0.5 * s
	torso.radial_segments = 16; torso.rings = 3
	out.append([torso, Transform3D(Basis().scaled(Vector3(1, 1, 0.62)), Vector3(0, f0 + 1.18 * s, 0)), 0.01, false])
	var sash := CylinderMesh.new(); sash.top_radius = 0.175 * s; sash.bottom_radius = 0.18 * s; sash.height = 0.06 * s; sash.radial_segments = 16
	out.append([sash, Transform3D(Basis().scaled(Vector3(1, 1, 0.66)), Vector3(0, f0 + 0.97 * s, 0)), 0.005, false])
	for sx in [-1.0, 1.0]:
		var sh := SphereMesh.new(); sh.radius = 0.075 * s; sh.height = 0.15 * s; sh.radial_segments = 12; sh.rings = 6
		var shp := Vector3(sx * 0.17 * s, f0 + 1.38 * s, 0)
		out.append([sh, Transform3D(Basis(), shp), 0.008, false])
		# upper arm hangs down + slightly forward; the forearm comes in to the chest; the palms press together at the centre
		var elb := Vector3(sx * 0.2 * s, f0 + 1.12 * s, -0.07 * s)
		var wri := Vector3(sx * 0.035 * s, f0 + 1.2 * s, -0.2 * s)
		out.append([_limb(0.055 * s), _seg(shp, elb), 0.006, false])
		out.append([_limb(0.047 * s), _seg(elb, wri), 0.006, false])
		var hand := BoxMesh.new(); hand.size = Vector3(0.025, 0.16, 0.085) * s
		out.append([hand, Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-15.0)), Vector3(sx * 0.016 * s, f0 + 1.28 * s, -0.215 * s)), 0.003, false])
	var neck := CylinderMesh.new(); neck.top_radius = 0.05 * s; neck.bottom_radius = 0.06 * s; neck.height = 0.1 * s; neck.radial_segments = 10
	out.append([neck, Transform3D(Basis(), Vector3(0, f0 + 1.47 * s, 0)), 0.004, false])
	var head := SphereMesh.new(); head.radius = 0.1 * s; head.height = 0.24 * s; head.radial_segments = 16; head.rings = 10
	out.append([head, Transform3D(Basis(), Vector3(0, f0 + 1.6 * s, 0)), 0.006, false])
	var knot := SphereMesh.new(); knot.radius = 0.045 * s; knot.height = 0.08 * s; knot.radial_segments = 10; knot.rings = 5
	out.append([knot, Transform3D(Basis(), Vector3(0, f0 + 1.72 * s, 0.03 * s)), 0.004, false])   # a top-knot: reads as a master, not a dummy
	var nose := BoxMesh.new(); nose.size = Vector3(0.025, 0.045, 0.035) * s
	out.append([nose, Transform3D(Basis(), Vector3(0, f0 + 1.59 * s, -0.1 * s)), 0.0, false])
	var beard := CylinderMesh.new(); beard.top_radius = 0.06 * s; beard.bottom_radius = 0.02 * s; beard.height = 0.12 * s; beard.radial_segments = 10
	out.append([beard, Transform3D(Basis(), Vector3(0, f0 + 1.49 * s, -0.07 * s)), 0.003, false])
	return out

static func _limb(r: float) -> CylinderMesh:
	var c := CylinderMesh.new(); c.top_radius = r; c.bottom_radius = r * 0.9; c.height = 1.0; c.radial_segments = 10; c.rings = 1
	return c

static func _seg(a: Vector3, b: Vector3) -> Transform3D:
	var v := b - a; var l := maxf(v.length(), 1e-4); var y := v / l
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized(); var z := x.cross(y)
	return Transform3D(Basis(x, y * l, z), (a + b) * 0.5)

## the look (frustum-centred), every vertex inside the statue's collider. chip = the rock look's chipper (earth_casts.chipped).
static func mesh(seed: int, chip: Callable, inside: Callable, frustum: PrimitiveMesh) -> ArrayMesh:
	var stl := SurfaceTool.new(); stl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var i := 0
	for p in parts():
		var m: ArrayMesh = chip.call(p[0], seed + i * 31, float(p[2]), bool(p[3]), 0.0)
		stl.append_from(m, 0, p[1]); i += 1
	var arr := stl.commit_to_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for k in v.size(): v[k] = inside.call(frustum, v[k])
	arr[Mesh.ARRAY_VERTEX] = v
	var out := ArrayMesh.new(); out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return out

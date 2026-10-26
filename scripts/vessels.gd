extends RefCounted
## REAL VESSEL SHAPES (field test 10-26 P1: "a mug is a cylinder + boxes; beakers look closed"; research
## rope_magnets_mirror_shapes §4 — real dimensions). LATHE meshes: a profile (radius, height) revolved — an OPEN top, a real
## inner and outer wall of the right thickness, a rounded lip, a thicker base — and a curved mug handle. Visual only: the
## colliders (and so the physics, mass, liquid volume) stay as they were; the LOOK now matches what they are.
## Use: const Vessels = preload("res://scripts/vessels.gd")

const SEG := 28

## a profile from base centre → outside → lip → inside → inner floor (r, y), all relative to the vessel's centre
static func cup_profile(r: float, h: float, wall: float, base: float, taper := 0.0) -> PackedVector2Array:
	var y0 := -h * 0.5; var y1 := h * 0.5
	var rb := r * (1.0 - taper)                                  # (a shaker pint narrows toward its base)
	var lip := wall * 0.5
	var p := PackedVector2Array()
	p.append(Vector2(0.0, y0))                                   # outer base centre
	p.append(Vector2(rb - wall, y0))
	p.append(Vector2(rb, y0 + wall))                             # bevelled foot
	p.append(Vector2(r, y1 - lip))                               # outer wall up
	for k in range(1, 6):                                        # the rounded lip, outside → inside
		var a := PI * k / 6.0
		p.append(Vector2(r - lip + cos(a) * lip, y1 - lip + sin(a) * lip))
	p.append(Vector2(r - wall, y1 - lip))
	p.append(Vector2(rb - wall, y0 + base))                      # inner wall down
	p.append(Vector2(0.0, y0 + base))                            # inner floor
	return p

## revolve a profile around +Y
static func lathe(profile: PackedVector2Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in profile.size() - 1:
		var a := profile[i]; var b := profile[i + 1]
		for s in SEG:
			var t0 := TAU * s / SEG; var t1 := TAU * (s + 1) / SEG
			var a0 := Vector3(a.x * cos(t0), a.y, a.x * sin(t0)); var a1 := Vector3(a.x * cos(t1), a.y, a.x * sin(t1))
			var b0 := Vector3(b.x * cos(t0), b.y, b.x * sin(t0)); var b1 := Vector3(b.x * cos(t1), b.y, b.x * sin(t1))
			st.add_vertex(a0); st.add_vertex(b0); st.add_vertex(b1)
			st.add_vertex(a0); st.add_vertex(b1); st.add_vertex(a1)
	st.generate_normals()
	return st.commit()

## a mug handle: a half-torus loop on +X between y_lo and y_hi, sticking out `out` from the wall at radius r
static func handle(r: float, y_lo: float, y_hi: float, out: float, thick: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cy := (y_lo + y_hi) * 0.5
	var ry := (y_hi - y_lo) * 0.5
	var steps := 18; var ring := 8
	for i in steps:
		for j in ring:
			var u0 := -PI * 0.5 + PI * i / steps; var u1 := -PI * 0.5 + PI * (i + 1) / steps
			var v0 := TAU * j / ring; var v1 := TAU * (j + 1) / ring
			var p00 := _hp(r, cy, ry, out, thick, u0, v0); var p10 := _hp(r, cy, ry, out, thick, u1, v0)
			var p01 := _hp(r, cy, ry, out, thick, u0, v1); var p11 := _hp(r, cy, ry, out, thick, u1, v1)
			st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
			st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()

static func _hp(r: float, cy: float, ry: float, out: float, thick: float, u: float, v: float) -> Vector3:
	var cx := r - thick * 0.5 + out * cos(u)                     # the loop's centre line: an ellipse out from the wall
	var c := Vector3(cx, cy + ry * sin(u), 0.0)
	var tang := Vector3(-out * sin(u), ry * cos(u), 0.0).normalized()
	var n1 := tang.cross(Vector3(0, 0, 1)).normalized(); var n2 := Vector3(0, 0, 1)
	return c + (n1 * cos(v) + n2 * sin(v)) * thick * 0.5

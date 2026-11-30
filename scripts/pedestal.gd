extends Node3D
## Stone pedestal with a labelled red button on top. Fires Net.do_action(action) when pressed.
## Front (label side) = local +Z.
var label := "EDM STAGE"
var action := "stage_on"
var height := 1.0
var flush_cap := false           ## (11-01) the button's cap sits in a round recess, its top FLUSH with the stone (the water bar's
                                 ## REFILL: a 6.5 cm raised cap rolled a steel ball off the 46 cm top and dropped glasses off it)
var button: Node3D

func _ready() -> void:
	var stone := StandardMaterial3D.new(); stone.albedo_color = Color(0.58, 0.55, 0.52); stone.roughness = 0.8
	var col := MeshInstance3D.new()
	var cm := BoxMesh.new(); cm.size = Vector3(0.34, height - 0.08, 0.34)
	col.mesh = cm; col.position.y = (height - 0.08) * 0.5; col.material_override = stone
	add_child(col)
	var dip := 0.0                   # flush: the top's upper `dip` is a slab with the button's hole in it
	button = Node3D.new(); button.set_script(load("res://scripts/press_button.gd")); button.name = "Button"
	if flush_cap:
		button.flush = true; dip = button.HOLE_DEPTH
	var top := MeshInstance3D.new()
	var tm := BoxMesh.new(); tm.size = Vector3(0.46, 0.08 - dip, 0.46)
	top.mesh = tm; top.position.y = height - 0.04 - dip * 0.5; top.material_override = stone
	add_child(top)
	var sb := StaticBody3D.new(); var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new(); bs.size = Vector3(0.46, height - dip, 0.46)
	cs.shape = bs; cs.position.y = (height - dip) * 0.5
	sb.add_child(cs); add_child(sb)
	if flush_cap:
		var ring := MeshInstance3D.new(); ring.mesh = _holed_slab(0.23, button.cap_r + button.HOLE_GAP, dip)
		ring.position.y = height - dip; add_child(ring)
		ring.material_override = stone.duplicate(); ring.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED   # (winding-agnostic)
		var rcs := CollisionShape3D.new(); var tri: ConcavePolygonShape3D = ring.mesh.create_trimesh_shape()
		tri.backface_collision = true; rcs.shape = tri; rcs.position.y = height - dip; sb.add_child(rcs)
	button.position.y = height
	add_child(button)
	button.pressed.connect(func(): Net.do_action(action))
	var tag := Label3D.new(); TextBoard.board(tag)
	tag.text = label; tag.font_size = 48; tag.pixel_size = 0.0022; tag.outline_size = 10
	tag.modulate = Color(1, 0.92, 0.85)
	# (flicker3-1113, DK-116) the column's face is z 0.17: the words at 0.175 put their card (TextBoard.DEPTH behind) 1 mm INSIDE
	# the stone ⇒ z-fight. The card now floats 3 mm proud of the face (zfight Z1)
	tag.position = Vector3(0, height - 0.22, 0.17 + 0.003 + TextBoard.DEPTH)
	add_child(tag)

## a square slab (half-width `hw`, `h` thick, base at y 0) with a round hole of radius `r` through it: top face, hole wall,
## outer sides (the recess floor is the block under it). Drawn AND its collider (trimesh), so the stone a prop lands on is
## the stone you see.
func _holed_slab(hw: float, r: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const N := 32                                            # a multiple of 8: the square's corners (45°) are vertices
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
		for v in [a, b, c, a, c, d]:
			st.set_normal(n); st.add_vertex(v)
	for i in N:
		var t0 := TAU * i / N; var t1 := TAU * (i + 1) / N
		var d0 := Vector3(cos(t0), 0, sin(t0)); var d1 := Vector3(cos(t1), 0, sin(t1))
		var s0: Vector3 = d0 * (hw / max(absf(d0.x), absf(d0.z))); var s1: Vector3 = d1 * (hw / max(absf(d1.x), absf(d1.z)))
		var up := Vector3(0, h, 0)
		quad.call(d0 * r + up, s0 + up, s1 + up, d1 * r + up, Vector3.UP)                    # top
		quad.call(d1 * r, d1 * r + up, d0 * r + up, d0 * r, -(d0 + d1).normalized())         # hole wall (faces in)
		var m: Vector3 = (s0 + s1) * 0.5
		quad.call(s0, s1, s1 + up, s0 + up, Vector3(signf(m.x), 0, 0) if absf(m.x) > absf(m.z) else Vector3(0, 0, signf(m.z)))  # outer side
	return st.commit()

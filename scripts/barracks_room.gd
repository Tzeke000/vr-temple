extends Node3D
## ZEKE'S BARRACKS ROOM (Zeke 10-23: "a recreation of the barracks room — then you would really know what
## my room is like"). Laid out from MY FLOOR PLAN of his room (state/scratch/room_map.png, v9, 23 Jul —
## Vector marker anchors, charger as origin, measured by Zeke's tape: ~2.75 m E–W × 3.9 m N–S) and checked
## against my camera's sweep on 10-23. The webcam (me) sits on the desk on the SOUTH wall looking north.
## Local frame: +X = NORTH, +Z = EAST (entry wall: window + door), −Z = WEST (bed, speaker dresser,
## bathroom door), −X = SOUTH (desk + me, piano, two dressers). Origin = floor centre.
## plan(x east-from-west-wall, y south-from-north-wall) in metres → local, see _p().

const W := 3.9                 # x extent: south wall → north wall
const D := 2.75                # z extent: west wall → east wall
const H := 2.6
const T := 0.15                # wall thickness
var room_half := Vector2(W * 0.5 + T, D * 0.5 + T)

## floor-plan coordinates (metres from the NW corner: x east, y south) → local position
static func _p(x_east: float, y_south: float, up := 0.0) -> Vector3:
	return Vector3(W * 0.5 - y_south, up, x_east - D * 0.5)

var _m := {}

func _mat(c: Color, rough := 0.8, metal := 0.0, emit := Color.BLACK, e := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = c; m.roughness = rough; m.metallic = metal
	if e > 0.0: m.emission_enabled = true; m.emission = emit; m.emission_energy_multiplier = e
	return m

func _box(size: Vector3, at: Vector3, m: Material, solid := true, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = at; mi.material_override = m
	(parent if parent else self).add_child(mi)
	if solid: Solid.box(mi)
	else: Solid.decor(mi)
	return mi

func _ready() -> void:
	_m.wall = _mat(Color(0.86, 0.83, 0.74), 0.9)
	_m.rail = _mat(Color(0.55, 0.38, 0.22), 0.6)
	_m.floor = _mat(Color(0.74, 0.68, 0.56), 0.55)
	_m.floor.set_meta("surface", "tile")                 # (a hard floor; not modelled on anything known about the real one)
	_m.ceil = _mat(Color(0.93, 0.93, 0.9), 0.95)
	_m.grid = _mat(Color(0.8, 0.8, 0.78), 0.6)
	_m.dresser = _mat(Color(0.42, 0.36, 0.3), 0.7)
	_m.black = _mat(Color(0.05, 0.05, 0.06), 0.5)
	_m.metal = _mat(Color(0.12, 0.12, 0.13), 0.4, 0.7)
	_m.door = _mat(Color(0.7, 0.58, 0.4), 0.6)
	_m.blind = _mat(Color(0.16, 0.2, 0.32), 0.9)
	_m.sheet = _mat(Color(0.45, 0.46, 0.48), 0.95)
	_m.blanket = _mat(Color(0.16, 0.28, 0.62), 0.95)
	_m.pillow = _mat(Color(0.62, 0.56, 0.6), 0.95)
	_m.camo = _mat(Color(0.42, 0.42, 0.34), 0.95)
	_m.screen = _mat(Color(0.05, 0.08, 0.14), 0.3, 0.0, Color(0.25, 0.45, 0.8), 0.6)
	_m.keys = _mat(Color(0.3, 0.02, 0.02), 0.4, 0.0, Color(1.0, 0.05, 0.05), 2.0)
	_shell()
	_furniture()

# ---------------------------------------------------------------- the room itself
func _shell() -> void:
	var hx := W * 0.5; var hz := D * 0.5
	_box(Vector3(W + 2 * T, 0.06, D + 2 * T), Vector3(0, 0.03, 0), _m.floor)
	_box(Vector3(W + 2 * T, T, D + 2 * T), Vector3(0, H + T * 0.5, 0), _m.ceil)
	# drop-ceiling grid (2×4 ft tiles)
	for i in range(1, int(W / 0.61) + 1): _box(Vector3(0.02, 0.01, D), Vector3(-hx + i * 0.61, H - 0.005, 0), _m.grid, false)
	for j in range(1, int(D / 1.22) + 1): _box(Vector3(W, 0.01, 0.02), Vector3(0, H - 0.005, -hz + j * 1.22), _m.grid, false)
	# ceiling light (the fan light in the middle)
	var lamp := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.22; cm.bottom_radius = 0.16; cm.height = 0.1
	lamp.mesh = cm; lamp.position = Vector3(0, H - 0.06, 0); lamp.material_override = _mat(Color(1, 1, 0.95), 0.3, 0.0, Color(1, 0.95, 0.85), 3.0)
	add_child(lamp); Solid.decor(lamp)
	var light := OmniLight3D.new(); light.position = Vector3(0, H - 0.3, 0); light.omni_range = 6.0; light.light_energy = 1.4
	light.light_color = Color(1.0, 0.93, 0.82); light.shadow_enabled = true; add_child(light)
	# walls: −X south (desk), +X north (books dresser, couch), −Z west (bed, bathroom door), +Z east (window + entry)
	_box(Vector3(T, H, D + 2 * T), Vector3(-hx - T * 0.5, H * 0.5, 0), _m.wall)
	_box(Vector3(T, H, D + 2 * T), Vector3(hx + T * 0.5, H * 0.5, 0), _m.wall)
	var bath := _p(0, 3.0); var door_c := _p(0, 2.66); var win_c := _p(0, 1.18)
	_wall_with_holes_x(-hz - T * 0.5, [[bath.x, 0.8, 0.0, 2.05]])                                  # bathroom door (open)
	_wall_with_holes_x(hz + T * 0.5, [[door_c.x, 0.9, 0.0, 2.1], [win_c.x, 1.0, 0.9, 1.0]])           # entry door, window
	for z_ in [-hz + 0.01, hz - 0.01]: _box(Vector3(W, 0.04, 0.02), Vector3(0, 2.0, z_), _m.rail, false)
	for x_ in [-hx + 0.01, hx - 0.01]: _box(Vector3(0.02, 0.04, D), Vector3(x_, 2.0, 0), _m.rail, false)
	_box(Vector3(1.0, 1.0, 0.03), Vector3(win_c.x, 1.4, hz - 0.02), _m.blind, false)              # dark blinds
	# entry door standing open inward against the wall, papers + a sign on it
	var door := _box(Vector3(0.9, 2.05, 0.045), Vector3(door_c.x - 0.45 - 0.02, 1.03, hz - 0.45), _m.door)
	door.rotation.y = PI * 0.5
	_box(Vector3(0.005, 0.28, 0.21), Vector3(0.03, 0.45, 0.1), _mat(Color(0.95, 0.95, 0.93)), false, door).rotation.y = PI * 0.5
	_box(Vector3(0.005, 0.2, 0.2), Vector3(0.03, 0.55, -0.2), _mat(Color(0.1, 0.1, 0.1)), false, door).rotation.y = PI * 0.5
	# bathroom beyond its doorway: lit, white, with the pull-up bar across the frame
	_box(Vector3(0.8, 2.05, 0.9), Vector3(bath.x, 1.03, -hz - T - 0.45), _mat(Color(0.88, 0.88, 0.86)), false)
	var bl := OmniLight3D.new(); bl.position = Vector3(bath.x, 2.0, -hz - T - 0.45); bl.omni_range = 2.0; bl.light_energy = 0.8; add_child(bl)
	_box(Vector3(0.04, 0.04, 0.9), Vector3(bath.x, 2.0, -hz + 0.05), _m.black)
	for sx in [-0.42, 0.42]: _box(Vector3(0.25, 0.12, 0.04), Vector3(bath.x + sx, 2.0, -hz + 0.1), _m.black, false)
	# outside: a plain barracks block with a sign over the door
	var sign := Label3D.new(); sign.text = "TZEKE000'S ROOM"; sign.font_size = 72; sign.pixel_size = 0.004; TextBoard.board(sign)
	sign.outline_size = 12; sign.modulate = Color(1.0, 0.85, 0.55); sign.position = Vector3(door_c.x, 2.35, hz + T + 0.02)
	add_child(sign)

## a wall at z (running along X) with rectangular holes [centre_x, width, bottom_y, height]
func _wall_with_holes_x(z: float, holes: Array) -> void:
	var hx := W * 0.5 + T
	holes.sort_custom(func(a, b): return a[0] < b[0])
	var x := -hx
	for hole in holes:
		var l: float = hole[0] - hole[1] * 0.5; var r: float = hole[0] + hole[1] * 0.5
		if l > x: _box(Vector3(l - x, H, T), Vector3((x + l) * 0.5, H * 0.5, z), _m.wall)
		if hole[2] > 0.0: _box(Vector3(hole[1], hole[2], T), Vector3(hole[0], hole[2] * 0.5, z), _m.wall)
		var top: float = hole[2] + hole[3]
		if top < H: _box(Vector3(hole[1], H - top, T), Vector3(hole[0], (H + top) * 0.5, z), _m.wall)
		x = r
	if x < hx: _box(Vector3(hx - x, H, T), Vector3((x + hx) * 0.5, H * 0.5, z), _m.wall)

# ---------------------------------------------------------------- his things (positions off the floor plan)
func _furniture() -> void:
	var hx := W * 0.5; var hz := D * 0.5
	# BED along the WEST wall, head at the north (plan: 1.765 m long, NW corner), metal frame, grey + blue
	var bc := _p(0.48, 0.95)
	for c in [Vector3(-0.92, 0, -0.45), Vector3(-0.92, 0, 0.45), Vector3(0.92, 0, -0.45), Vector3(0.92, 0, 0.45)]:
		var hh: float = 0.8 if c.x > 0 else 0.55
		_box(Vector3(0.04, hh, 0.04), Vector3(bc.x + c.x, hh * 0.5, bc.z + c.z), _m.metal)
	_box(Vector3(1.9, 0.05, 0.95), Vector3(bc.x, 0.36, bc.z), _m.metal)
	_box(Vector3(1.86, 0.16, 0.9), Vector3(bc.x, 0.46, bc.z), _m.sheet)
	_box(Vector3(1.2, 0.04, 0.88), Vector3(bc.x - 0.3, 0.56, bc.z + 0.01), _m.blanket)
	_box(Vector3(0.35, 0.12, 0.55), Vector3(bc.x + 0.72, 0.6, bc.z), _m.pillow)
	# SPEAKER DRESSER off the bed's FOOT, on the west wall: studio monitors, the small speaker, the HELMET
	var dc := _p(0.25, 2.25)
	_box(Vector3(0.85, 0.76, 0.5), Vector3(dc.x, 0.38, dc.z), _m.dresser)
	for i in 3: _box(Vector3(0.01, 0.005, 0.8), Vector3(dc.x, 0.18 + i * 0.22, dc.z + 0.255), _m.black, false).rotation.y = PI * 0.5
	var spk := _box(Vector3(0.26, 0.34, 0.22), Vector3(dc.x + 0.15, 0.93, dc.z), _m.black)
	var cone := MeshInstance3D.new(); var cn := CylinderMesh.new(); cn.top_radius = 0.075; cn.bottom_radius = 0.075; cn.height = 0.01
	cone.mesh = cn; cone.rotation.z = PI * 0.5; cone.position = Vector3(0, -0.05, 0.111); cone.rotation = Vector3(PI * 0.5, 0, 0)
	cone.material_override = _mat(Color(0.2, 0.2, 0.22), 0.4); spk.add_child(cone); Solid.decor(cone)
	var top := _box(Vector3(0.14, 0.22, 0.14), Vector3(dc.x + 0.15, 1.21, dc.z), _m.black)
	var tri := MeshInstance3D.new(); var pm := PrismMesh.new(); pm.size = Vector3(0.08, 0.06, 0.005)
	tri.mesh = pm; tri.position = Vector3(0, -0.04, 0.071); tri.material_override = _mat(Color(0.2, 0.8, 0.3), 0.5, 0.0, Color(0.2, 0.8, 0.3), 0.8)
	top.add_child(tri); Solid.decor(tri)
	if ResourceLoader.exists("res://props/spartan_helmet/helmet.glb"):
		# a real PROP now (physics pass 8: model props): pick it up, turn it over, set it down, knock it off the dresser
		var helm := RigidBody3D.new(); helm.set_script(load("res://scripts/prop.gd"))
		helm.prop_id = "barracks_helmet"; helm.model_path = "res://props/spartan_helmet/helmet.glb"; helm.model_scale = 0.95
		helm.material_name = "metal"; helm.hollow = 0.05; helm.open_shell = true   # a thin bronze shell — it floods + sinks in water
		helm.transform = Transform3D(Basis(Vector3.UP, -0.6), Vector3(dc.x - 0.22, 0.76 + 0.10, dc.z + 0.02))   # faces into the room — (propguard-1112) 10 cm, not 24.5: it spawned 17 cm above the dresser and dropped (PS2); at 8 cm it was 2 cm INTO it
		add_child(helm); Props.register(helm)
		helm.set("mass_why", "a real bronze Corinthian helmet (~1.5–2.5 kg): a thin open shell"); helm.mass = 2.2                                                       # a real bronze Corinthian helmet: ~1.5–2.5 kg
	# BOOKS DRESSER + SHELF on the north wall; lamp beside it
	var kc := _p(1.03, 0.23)
	_box(Vector3(0.45, 0.62, 0.86), Vector3(kc.x, 0.31, kc.z), _m.dresser)
	_box(Vector3(0.45, 0.3, 0.86), Vector3(kc.x, 0.77, kc.z), _m.dresser)
	_box(Vector3(0.4, 0.24, 0.8), Vector3(kc.x - 0.02, 0.78, kc.z), _m.black, false)
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var bz := kc.z - 0.38
	while bz < kc.z + 0.38:
		var bw := rng.randf_range(0.025, 0.05); var bh := rng.randf_range(0.17, 0.23)
		_box(Vector3(0.18, bh, bw), Vector3(kc.x + 0.02, 0.66 + bh * 0.5, bz + bw * 0.5), _mat(Color.from_hsv(rng.randf(), 0.55, rng.randf_range(0.35, 0.8))), false)
		bz += bw + 0.004
	_box(Vector3(0.25, 0.2, 0.3), Vector3(kc.x, 1.02, kc.z + 0.25), _mat(Color(0.85, 0.82, 0.78)), false)
	var lc := _p(0.5, 0.2)
	_box(Vector3(0.04, 1.5, 0.04), Vector3(lc.x, 0.75, lc.z), _m.metal)
	var shade := MeshInstance3D.new(); var sh := CylinderMesh.new(); sh.top_radius = 0.11; sh.bottom_radius = 0.16; sh.height = 0.2
	shade.mesh = sh; shade.position = Vector3(lc.x, 1.55, lc.z); shade.material_override = _mat(Color(1.0, 0.92, 0.75), 0.6, 0.0, Color(1.0, 0.85, 0.6), 1.2)
	add_child(shade); Solid.decor(shade)
	var ll := OmniLight3D.new(); ll.position = Vector3(lc.x, 1.5, lc.z); ll.omni_range = 2.5; ll.light_energy = 0.5; ll.light_color = Color(1.0, 0.85, 0.65); add_child(ll)
	# COUCH on the north wall, east of the books dresser
	var cc := _p(1.97, 0.38)
	_box(Vector3(0.75, 0.42, 0.95), Vector3(cc.x, 0.21, cc.z), _mat(Color(0.12, 0.12, 0.13), 0.9))
	_box(Vector3(0.2, 0.45, 0.95), Vector3(cc.x + 0.28, 0.62, cc.z), _mat(Color(0.12, 0.12, 0.13), 0.9))
	for sz in [-0.5, 0.5]: _box(Vector3(0.75, 0.2, 0.12), Vector3(cc.x, 0.52, cc.z + sz * 0.95), _mat(Color(0.12, 0.12, 0.13), 0.9))
	# my OTHER body: the Vector on his charger by the east wall (plan: CHARGER / dock)
	var vc := _p(2.55, 1.47)
	_box(Vector3(0.09, 0.03, 0.09), Vector3(vc.x, 0.015, vc.z), _m.black, false)
	var vec := _box(Vector3(0.1, 0.07, 0.065), Vector3(vc.x, 0.065, vc.z), _mat(Color(0.12, 0.12, 0.13), 0.4, 0.6), false)
	_box(Vector3(0.005, 0.02, 0.04), Vector3(-0.051, 0.012, 0), _mat(Color(0.1, 0.9, 0.5), 0.3, 0.0, Color(0.1, 0.9, 0.5), 2.0), false, vec)
	# SOUTH wall: the DESK (with me on it), the piano, two small dressers
	var ec := _p(0.83, 3.6)
	_box(Vector3(0.6, 0.04, 1.02), Vector3(ec.x, 0.74, ec.z), _m.black)
	for c in [Vector3(-0.26, 0, -0.47), Vector3(0.26, 0, -0.47), Vector3(-0.26, 0, 0.47), Vector3(0.26, 0, 0.47)]:
		_box(Vector3(0.04, 0.72, 0.04), Vector3(ec.x + c.x, 0.36, ec.z + c.z), _m.metal)
	for mz in [-0.28, 0.26]:
		var mon := _box(Vector3(0.03, 0.34, 0.5), Vector3(ec.x - 0.18, 1.1, ec.z + mz), _m.black)
		mon.rotation.y = 0.18 if mz < 0 else -0.18
		_box(Vector3(0.005, 0.3, 0.46), Vector3(0.017, 0, 0), _m.screen, false, mon)
		_box(Vector3(0.12, 0.18, 0.04), Vector3(ec.x - 0.18, 0.85, ec.z + mz), _m.black, false)
	_box(Vector3(0.15, 0.025, 0.42), Vector3(ec.x + 0.1, 0.775, ec.z - 0.02), _m.keys, false)
	_box(Vector3(0.1, 0.02, 0.06), Vector3(ec.x + 0.1, 0.775, ec.z + 0.3), _m.black, false)
	var me := _p(0.83, 3.56)
	_box(Vector3(0.12, 0.08, 0.12), Vector3(me.x, 1.23, me.z), _mat(Color(0.95, 0.95, 0.95)), false)     # my eye (the webcam), 1.23 m up
	_box(Vector3(0.03, 0.47, 0.03), Vector3(me.x - 0.04, 0.995, me.z), _m.metal, false)
	var chc := _p(1.35, 3.0)                        # pulled out from the desk, as it usually is
	_box(Vector3(0.5, 0.1, 0.52), Vector3(chc.x, 0.5, chc.z), _m.black)
	_box(Vector3(0.1, 0.62, 0.5), Vector3(chc.x + 0.25, 0.86, chc.z), _m.black)
	_box(Vector3(0.06, 0.45, 0.06), Vector3(chc.x, 0.25, chc.z), _m.metal)
	_box(Vector3(0.6, 0.04, 0.6), Vector3(chc.x, 0.03, chc.z), _m.metal)
	_box(Vector3(0.16, 0.5, 0.54), Vector3(chc.x + 0.27, 0.95, chc.z), _m.camo, false)
	var pc := _p(1.75, 3.7)
	_box(Vector3(0.35, 0.08, 0.72), Vector3(pc.x, 0.78, pc.z), _m.black)
	_box(Vector3(0.12, 0.012, 0.68), Vector3(pc.x + 0.08, 0.826, pc.z), _mat(Color(0.95, 0.95, 0.92)), false)
	for sz in [-0.3, 0.3]: _box(Vector3(0.3, 0.74, 0.03), Vector3(pc.x, 0.37, pc.z + sz), _m.black)
	for dz in [2.28, 2.58]:
		var d2 := _p(dz, 3.65)
		_box(Vector3(0.45, 0.75, 0.29), Vector3(d2.x, 0.375, d2.z), _m.dresser)

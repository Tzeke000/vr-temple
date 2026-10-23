extends Node3D
## ZEKE'S BARRACKS ROOM (Zeke 10-23: "a recreation of the barracks room — then you would really know what
## my room is like"). FIRST PASS, laid out from my own camera's 14-stop sweep of the real room (the eye sits
## on his desk in the south-west corner). The parts behind my camera (desk wall) and the exact size are my
## best reading; he corrects, I move things.
## Local frame: +Z = the entry wall (window + door), +X = the bed wall, −Z = the speaker-dresser + closet wall,
## −X = the desk wall. Origin = floor centre. world.gd turns it so the entry faces the temple.

const W := 3.6                 # x extent (desk wall → bed wall)
const D := 4.0                 # z extent (closet wall → entry wall)
const H := 2.6
const T := 0.15                # wall thickness
var room_half := Vector2(W * 0.5 + T, D * 0.5 + T)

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
	# walls: −X desk wall, +X bed wall, −Z closet wall (closet doorway), +Z entry wall (window + entry doorway)
	_box(Vector3(T, H, D + 2 * T), Vector3(-hx - T * 0.5, H * 0.5, 0), _m.wall)
	_box(Vector3(T, H, D + 2 * T), Vector3(hx + T * 0.5, H * 0.5, 0), _m.wall)
	_wall_with_holes(-hz - T * 0.5, [[-1.15, 0.85, 0.0, 2.05]])                    # closet door (open)
	_wall_with_holes(hz + T * 0.5, [[-0.95, 0.95, 0.0, 2.1], [0.75, 1.0, 0.9, 1.0]])  # entry door, window
	# the brown rail that runs round the room at ~2 m
	for z_ in [-hz + 0.01, hz - 0.01]: _box(Vector3(W, 0.04, 0.02), Vector3(0, 2.0, z_), _m.rail, false)
	for x_ in [-hx + 0.01, hx - 0.01]: _box(Vector3(0.02, 0.04, D), Vector3(x_, 2.0, 0), _m.rail, false)
	# window: dark blinds in the hole
	_box(Vector3(1.0, 1.0, 0.03), Vector3(0.75, 1.4, hz - 0.02), _m.blind, false)
	# entry door, standing open against the wall, papers + a sign on it
	var door := _box(Vector3(0.9, 2.05, 0.045), Vector3(-0.95 - 0.45 + 0.02, 1.03, hz - 0.45), _m.door)
	door.rotation.y = PI * 0.5
	_box(Vector3(0.005, 0.28, 0.21), Vector3(0.03, 0.45, 0.1), _mat(Color(0.95, 0.95, 0.93)), false, door).rotation.y = PI * 0.5
	_box(Vector3(0.005, 0.2, 0.2), Vector3(0.03, 0.55, -0.2), _mat(Color(0.1, 0.1, 0.1)), false, door).rotation.y = PI * 0.5
	# closet: dark inside, lit, with the pull-up bar across the frame
	_box(Vector3(0.85, 2.05, 0.6), Vector3(-1.15, 1.03, -hz - T - 0.3), _mat(Color(0.75, 0.74, 0.7)), false)
	_box(Vector3(0.9, 0.04, 0.04), Vector3(-1.15, 2.0, -hz + 0.05), _m.black)
	for sx in [-0.45, 0.45]: _box(Vector3(0.04, 0.12, 0.25), Vector3(-1.15 + sx, 2.0, -hz + 0.1), _m.black, false)
	# outside: a plain barracks block with a sign over the door
	var sign := Label3D.new(); sign.text = "TZEKE000'S ROOM"; sign.font_size = 72; sign.pixel_size = 0.004
	sign.outline_size = 12; sign.modulate = Color(1.0, 0.85, 0.55); sign.position = Vector3(-0.95, 2.35, hz + T + 0.02)
	add_child(sign)

## a wall at z with rectangular holes [centre_x, width, bottom_y, height]
func _wall_with_holes(z: float, holes: Array) -> void:
	var hx := W * 0.5 + T
	var cuts := [-hx]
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

# ---------------------------------------------------------------- his things
func _furniture() -> void:
	var hx := W * 0.5; var hz := D * 0.5
	# BED along the +X wall, head in the far corner: black metal frame, grey sheet, blue blanket, pillow
	var bx := hx - 0.5; var bz := -hz + 1.02
	for c in [Vector3(-0.45, 0, -0.98), Vector3(0.45, 0, -0.98), Vector3(-0.45, 0, 0.98), Vector3(0.45, 0, 0.98)]:
		_box(Vector3(0.04, 0.8 if c.z < 0 else 0.55, 0.04), Vector3(bx + c.x, (0.8 if c.z < 0 else 0.55) * 0.5, bz + c.z), _m.metal)
	_box(Vector3(0.95, 0.05, 2.0), Vector3(bx, 0.36, bz), _m.metal)
	_box(Vector3(0.9, 0.16, 1.95), Vector3(bx, 0.46, bz), _m.sheet)
	_box(Vector3(0.88, 0.04, 1.3), Vector3(bx - 0.02, 0.56, bz + 0.3), _m.blanket)
	_box(Vector3(0.55, 0.12, 0.35), Vector3(bx, 0.6, bz - 0.75), _m.pillow)
	# BOOKSHELF-DRESSER further along the bed wall: drawers + a shelf of books on top
	var kx := hx - 0.24; var kz := 1.15
	_box(Vector3(0.46, 0.62, 0.9), Vector3(kx, 0.31, kz), _m.dresser)
	_box(Vector3(0.46, 0.3, 0.9), Vector3(kx, 0.77, kz), _m.dresser)
	_box(Vector3(0.4, 0.24, 0.84), Vector3(kx + 0.02, 0.78, kz), _m.black, false)
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var bzp := kz - 0.4
	while bzp < kz + 0.4:
		var bw := rng.randf_range(0.025, 0.05); var bh := rng.randf_range(0.17, 0.23)
		_box(Vector3(0.18, bh, bw), Vector3(kx - 0.02, 0.66 + bh * 0.5, bzp + bw * 0.5), _mat(Color.from_hsv(rng.randf(), 0.55, rng.randf_range(0.35, 0.8))), false)
		bzp += bw + 0.004
	_box(Vector3(0.3, 0.2, 0.25), Vector3(kx, 1.02, kz + 0.25), _mat(Color(0.85, 0.82, 0.78)), false)     # the box/frame on top
	# DRESSER in the far corner of the closet wall: the studio speakers, the little speaker, the HELMET
	var dx := 0.45; var dz := -hz + 0.26
	_box(Vector3(0.95, 0.76, 0.5), Vector3(dx, 0.38, dz), _m.dresser)
	for i in 3: _box(Vector3(0.9, 0.005, 0.01), Vector3(dx, 0.18 + i * 0.22, dz + 0.255), _m.black, false)
	var spk := _box(Vector3(0.22, 0.34, 0.26), Vector3(dx + 0.15, 0.93, dz), _m.black)
	var cone := MeshInstance3D.new(); var cn := CylinderMesh.new(); cn.top_radius = 0.075; cn.bottom_radius = 0.075; cn.height = 0.01
	cone.mesh = cn; cone.rotation.x = PI * 0.5; cone.position = Vector3(0, -0.05, 0.131); cone.material_override = _mat(Color(0.2, 0.2, 0.22), 0.4)
	spk.add_child(cone); Solid.decor(cone)
	var top := _box(Vector3(0.14, 0.22, 0.14), Vector3(dx + 0.15, 1.21, dz), _m.black)
	var tri := MeshInstance3D.new(); var pm := PrismMesh.new(); pm.size = Vector3(0.08, 0.06, 0.005)
	tri.mesh = pm; tri.position = Vector3(0, -0.04, 0.071); tri.material_override = _mat(Color(0.2, 0.8, 0.3), 0.5, 0.0, Color(0.2, 0.8, 0.3), 0.8)
	top.add_child(tri); Solid.decor(tri)
	if ResourceLoader.exists("res://props/spartan_helmet/helmet.glb"):
		var hp: PackedScene = load("res://props/spartan_helmet/helmet.glb")
		var helm: Node3D = hp.instantiate(); helm.scale = Vector3.ONE * 0.95
		helm.position = Vector3(dx - 0.22, 0.76 + 0.07 * 0.95 + 0.18, dz + 0.02); helm.rotation.y = 0.5
		add_child(helm)
		for mi in helm.find_children("*", "MeshInstance3D", true, false): Solid.decor(mi)
	# the black tower standing in the closet doorway
	_box(Vector3(0.45, 0.9, 0.45), Vector3(-1.15, 0.45, -hz - T - 0.25), _m.black)
	# DESK along the desk wall (where my eye sits): two monitors, the red keyboard, the gaming chair
	var ex := -hx + 0.33; var ez := 0.15
	_box(Vector3(0.66, 0.04, 1.5), Vector3(ex, 0.74, ez), _m.black)
	for c in [Vector3(-0.28, 0, -0.7), Vector3(0.28, 0, -0.7), Vector3(-0.28, 0, 0.7), Vector3(0.28, 0, 0.7)]:
		_box(Vector3(0.04, 0.72, 0.04), Vector3(ex + c.x, 0.36, ez + c.z), _m.metal)
	for mz in [-0.38, 0.32]:
		var mon := _box(Vector3(0.03, 0.36, 0.6), Vector3(ex - 0.18, 1.12, ez + mz), _m.black)
		mon.rotation.y = 0.18 if mz < 0 else -0.18
		_box(Vector3(0.005, 0.32, 0.56), Vector3(0.017, 0, 0), _m.screen, false, mon)
		_box(Vector3(0.12, 0.2, 0.04), Vector3(ex - 0.18, 0.86, ez + mz), _m.black, false)
	_box(Vector3(0.15, 0.025, 0.44), Vector3(ex + 0.12, 0.775, ez - 0.05), _m.keys, false)
	_box(Vector3(0.1, 0.02, 0.06), Vector3(ex + 0.12, 0.775, ez + 0.3), _m.black, false)
	_box(Vector3(0.16, 0.06, 0.16), Vector3(ex + 0.1, 0.79, ez - 0.68), _mat(Color(0.95, 0.95, 0.95)), false)   # that's me, roughly
	# gaming chair, his uniform hung over the back
	var cx := ex + 0.72
	_box(Vector3(0.52, 0.1, 0.5), Vector3(cx, 0.5, ez), _m.black)
	_box(Vector3(0.1, 0.8, 0.5), Vector3(cx + 0.25, 0.95, ez), _m.black)
	_box(Vector3(0.06, 0.45, 0.06), Vector3(cx, 0.25, ez), _m.metal)
	_box(Vector3(0.6, 0.04, 0.6), Vector3(cx, 0.03, ez), _m.metal)
	_box(Vector3(0.16, 0.55, 0.54), Vector3(cx + 0.27, 1.05, ez), _m.camo, false)

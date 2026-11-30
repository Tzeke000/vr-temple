extends Node3D
## DOWNTOWN (Zeke 10-29: "make the city bigger — more buildings, some even taller skyscrapers, some NARROW ALLEYS between
## skyscrapers, a TUNNEL you'd have to aim your body through in a straight line, maybe a couple at ANGLES"). No free
## CC0 skyscraper set matched the city's look (the only CC0 packs were stylised low-poly kits), so the city grows itself.
## A child of City (local frame = City's: +Z toward the temple). East of the main grid, across a 10 m service street:
##   · a 3 × 6 grid of SLIM towers (10 m footprints) with 3 m ALLEYS between every one — 60–150 m tall, the core tallest
##     (heights were kept inside the net's old 300 m pose limit; it's PosePack.MAX_RANGE since the big city, 10-29)
##   · TUNNELS (5 m × 5 m inside, open ends with glowing rims so you can line up a shot): T1 STRAIGHT along the service
##     street at 20 m, T2 CLIMBING (pitched 12°) above it, T3 YAWED + DIPPING on the city's west side
## Same window shader + the same ONE-MultiMesh / ONE-StaticBody pattern as city.gd (one draw call for every tower).
var towers: Array = []                  ## [{c, s, col}] like city.gd (tests read these)
var tunnels: Array = []                 ## [{name, centre (local), basis, length, inner}]
const COLS := [84.0, 97.0, 110.0]       ## tower centres across (x)
const ROWS := [62.0, 49.0, 36.0, 23.0, 10.0, -3.0]   ## tower centres along (z)
const FOOT := 10.0
const INNER := 5.0                      ## tunnel inside width = height
const WALL := 0.4
const SEED := 2910

func build(window_mat: Material) -> void:
	name = "Downtown"
	var rng := RandomNumberGenerator.new(); rng.seed = SEED
	var asphalt := StandardMaterial3D.new(); asphalt.albedo_color = Color(0.16, 0.16, 0.17); asphalt.roughness = 0.95
	var g := _box(self, Vector3(34, 0.2, 86), Vector3(105, -0.14, 29), asphalt)       # ground east of the main grid (from x 88: the main ground ends there)
	g.set_meta("surface", "asphalt")                                                    # (DK-96) an asphalt ground
	for x in COLS:
		for z in ROWS:
			var core: bool = abs(x - 97.0) < 1.0 and z < 40.0 and z > 0.0
			var h: float = rng.randf_range(115.0, 150.0) if core else rng.randf_range(60.0, 125.0)
			var tint := rng.randf()
			var col := Color(0.42, 0.46, 0.52).lerp(Color(0.6, 0.56, 0.5), tint) * rng.randf_range(0.85, 1.1)
			towers.append({"c": Vector3(x, 0, z), "s": Vector3(FOOT, h, FOOT), "col": col})
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true
	mm.mesh = BoxMesh.new(); mm.instance_count = towers.size()
	var sb := StaticBody3D.new(); sb.name = "DowntownTowers"; sb.set_meta("surface", "concrete"); sb.set_meta("city", true); add_child(sb)
	for i in towers.size():
		var t: Dictionary = towers[i]
		var c: Vector3 = t.c + Vector3(0, t.s.y * 0.5, 0)
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(t.s), c)); mm.set_instance_color(i, t.col)
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = t.s; cs.shape = bs; cs.position = c; sb.add_child(cs)
	var mmi := MultiMeshInstance3D.new(); mmi.name = "DowntownMeshes"; mmi.multimesh = mm
	mmi.material_override = window_mat; add_child(mmi); Solid.decor(mmi)
	# the tunnels
	_tunnel("T1 straight", Vector3(73.5, 20.0, 35.0), 0.0, 0.0, 44.0)
	_tunnel("T2 climbing", Vector3(73.5, 50.0, 22.0), 0.0, deg_to_rad(12.0), 40.0)
	_tunnel("T3 yawed + dipping", Vector3(-76.5, 34.0, 20.0), deg_to_rad(15.0), deg_to_rad(-10.0), 40.0)

## a square tube along its local −Z: 4 solid walls (+ collision) and a glowing rim at each mouth
func _tunnel(nm: String, centre: Vector3, yaw: float, pitch: float, length: float) -> void:
	var root := Node3D.new(); root.name = nm.split(" ")[0]
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	root.transform = Transform3D(b, centre); add_child(root)
	var shell := StandardMaterial3D.new(); shell.albedo_color = Color(0.34, 0.35, 0.38); shell.roughness = 0.6; shell.metallic = 0.3
	var glow := StandardMaterial3D.new(); glow.albedo_color = Color(0.2, 0.75, 1.0); glow.emission_enabled = true
	glow.emission = Color(0.2, 0.75, 1.0); glow.emission_energy_multiplier = 2.5
	var half := INNER * 0.5 + WALL * 0.5
	var o := INNER + WALL * 2.0
	_box(root, Vector3(o, WALL, length), Vector3(0, half, 0), shell)              # roof
	_box(root, Vector3(o, WALL, length), Vector3(0, -half, 0), shell)             # floor
	_box(root, Vector3(WALL, INNER, length), Vector3(half, 0, 0), shell)          # walls
	_box(root, Vector3(WALL, INNER, length), Vector3(-half, 0, 0), shell)
	for e in [-1.0, 1.0]:                                                         # glowing rims (decor) at both mouths
		var z: float = e * length * 0.5
		for side in [[Vector3(o, 0.25, 0.25), Vector3(0, half + 0.05, z)], [Vector3(o, 0.25, 0.25), Vector3(0, -half - 0.05, z)],
				[Vector3(0.25, o, 0.25), Vector3(half + 0.05, 0, z)], [Vector3(0.25, o, 0.25), Vector3(-half - 0.05, 0, z)]]:
			var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = side[0]; mi.mesh = bm
			mi.position = side[1]; mi.material_override = glow; root.add_child(mi); Solid.decor(mi)
	tunnels.append({"name": nm, "centre": centre, "basis": b, "length": length, "inner": INNER})

func _box(parent: Node3D, size: Vector3, at: Vector3, m: Material) -> StaticBody3D:
	var mi := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = size; mi.mesh = bm
	mi.position = at; mi.material_override = m; parent.add_child(mi)
	return Solid.box(mi)

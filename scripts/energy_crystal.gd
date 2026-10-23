extends Node3D
## The temple's centrepiece (Zeke 10-23: "some kind of floating 3D shape of like an energy rock"):
## a faceted energy crystal hovering over the dais — slowly turning and bobbing, glowing from inside,
## with three orbiting shards, drifting sparks and a pulsing light. Solid (you can bump into it).

var _core: MeshInstance3D
var _shards: Array[Node3D] = []
var _light: OmniLight3D
var _mat: StandardMaterial3D
var _t := 0.0
const COL := Color(0.45, 0.75, 1.0)

static func crystal_mesh(h: float, r: float, sides := 7, seed := 1) -> ArrayMesh:
	# an uneven bipyramid with a waist ring — reads as a natural cut crystal
	var rng := RandomNumberGenerator.new(); rng.seed = seed
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0, h * 0.55, 0); var bot := Vector3(0, -h * 0.45, 0)
	var ring := []
	for i in sides:
		var a := TAU * i / sides + rng.randf_range(-0.15, 0.15)
		ring.append(Vector3(cos(a) * r * rng.randf_range(0.8, 1.15), rng.randf_range(-0.06, 0.08) * h, sin(a) * r * rng.randf_range(0.8, 1.15)))
	for i in sides:
		var a: Vector3 = ring[i]; var b: Vector3 = ring[(i + 1) % sides]
		for tri in [[top, b, a], [bot, a, b]]:
			var n: Vector3 = ((tri[1] - tri[0]).cross(tri[2] - tri[0])).normalized()
			for v in tri: st.set_normal(n); st.add_vertex(v)
	return st.commit()

func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.55, 0.8, 1.0, 0.55); _mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.metallic = 0.2; _mat.roughness = 0.05; _mat.emission_enabled = true; _mat.emission = COL
	_mat.emission_energy_multiplier = 2.2; _mat.rim_enabled = true; _mat.rim = 0.8
	_core = MeshInstance3D.new(); _core.mesh = crystal_mesh(1.5, 0.42, 7, 4); _core.material_override = _mat
	add_child(_core); Solid.decor(_core)
	var inner := MeshInstance3D.new(); inner.mesh = crystal_mesh(0.9, 0.2, 6, 9)
	var im := StandardMaterial3D.new(); im.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; im.albedo_color = Color(0.85, 0.95, 1.0)
	inner.material_override = im; _core.add_child(inner); Solid.decor(inner)
	for i in 3:
		var s := MeshInstance3D.new(); s.mesh = crystal_mesh(0.32, 0.09, 5, 20 + i); s.material_override = _mat
		var pivot := Node3D.new(); pivot.rotation.y = TAU * i / 3.0; add_child(pivot)
		s.position = Vector3(0.95, 0.1 * i, 0); pivot.add_child(s); Solid.decor(s); _shards.append(pivot)
	_light = OmniLight3D.new(); _light.light_color = COL; _light.light_energy = 2.5; _light.omni_range = 12.0
	add_child(_light)
	var sparks := GPUParticles3D.new(); sparks.amount = 60; sparks.lifetime = 3.0
	var pm := ParticleProcessMaterial.new(); pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.7; pm.gravity = Vector3(0, 0.15, 0); pm.initial_velocity_min = 0.05; pm.initial_velocity_max = 0.2
	pm.direction = Vector3.UP; pm.spread = 180.0; pm.scale_min = 0.5; pm.scale_max = 1.0
	sparks.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(0.05, 0.05)
	var qm := StandardMaterial3D.new(); qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; qm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES; qm.albedo_color = Color(0.6, 0.85, 1.0)
	q.material = qm; sparks.draw_pass_1 = q; add_child(sparks)
	var body := StaticBody3D.new(); var cs := CollisionShape3D.new(); var sh := SphereShape3D.new(); sh.radius = 0.55
	cs.shape = sh; body.add_child(cs); add_child(body)

func _process(delta: float) -> void:
	_t += delta
	_core.rotation.y += delta * 0.25
	_core.position.y = sin(_t * 0.8) * 0.12
	for i in _shards.size(): _shards[i].rotation.y += delta * (0.6 + i * 0.15)
	var pulse := 0.5 + 0.5 * sin(_t * 1.7)
	_mat.emission_energy_multiplier = 1.8 + pulse * 1.2
	_light.light_energy = 2.0 + pulse * 1.2

extends Node3D
## A wall torch: iron bracket + wooden stick angled out from the column, a particle flame, and a
## warm OmniLight that flickers (layered noise, so it never loops visibly). The stick/bracket are
## solid; the flame and light are not. `seed` decorrelates neighbouring torches.
var seed := 0
var _light: OmniLight3D
var _t := 0.0
var _noise := FastNoiseLite.new()

## (temple9-1123) THE torch, as data: every torch in LUMEN is these parts (the temple gyms stamp them merged — Zeke 11-22 "one torch
## everywhere"). [mesh, xf (torch-local), material key "iron"|"wood", solid]
const FLAME_AT := Vector3(0, 0.5, 0.27)
static var _parts: Array = []
static func parts() -> Array:
	if not _parts.is_empty(): return _parts
	var bm := BoxMesh.new(); bm.size = Vector3(0.08, 0.16, 0.12)
	var sm := CylinderMesh.new(); sm.top_radius = 0.03; sm.bottom_radius = 0.022; sm.height = 0.5
	var cm := CylinderMesh.new(); cm.top_radius = 0.07; cm.bottom_radius = 0.04; cm.height = 0.1
	var tilt := Basis.from_euler(Vector3(deg_to_rad(28.0), 0, 0))
	_parts = [[bm, Transform3D(), "iron", true], [sm, Transform3D(tilt, Vector3(0, 0.18, 0.12)), "wood", true], [cm, Transform3D(tilt, Vector3(0, 0.4, 0.24)), "iron", false]]
	return _parts
static var _iron: StandardMaterial3D
static func iron_material() -> StandardMaterial3D:
	if _iron: return _iron
	_iron = StandardMaterial3D.new(); _iron.albedo_color = Color(0.12, 0.11, 0.1); _iron.metallic = 0.8; _iron.roughness = 0.5
	return _iron
static func wood_material() -> Material: return PBR.mat("wood", 0.5)

func _ready() -> void:
	_noise.seed = seed; _noise.frequency = 1.6
	for p in parts():
		var mi := MeshInstance3D.new(); mi.mesh = p[0]; mi.transform = p[1]
		mi.material_override = iron_material() if str(p[2]) == "iron" else wood_material()
		add_child(mi)
		if bool(p[3]): Solid.box(mi)
		else: Solid.decor(mi)
	var flame_at := FLAME_AT
	add_child(_flame(flame_at))
	var fp := Node3D.new(); fp.name = "FlamePoint"; fp.position = flame_at; fp.add_to_group("fire_static")   # (fire-1104) a static flame: Fire lights what's held in it
	add_child(fp)
	_light = OmniLight3D.new(); _light.light_color = Color(1.0, 0.58, 0.28); _light.omni_range = 10.0
	_light.light_energy = 1.8; _light.position = flame_at + Vector3(0, 0.1, 0.05)
	_light.shadow_enabled = false
	add_child(_light)

func _flame(at: Vector3) -> GPUParticles3D:
	var p := GPUParticles3D.new(); p.position = at; p.amount = 28; p.lifetime = 0.55
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; pm.emission_sphere_radius = 0.04
	pm.direction = Vector3.UP; pm.spread = 12.0; pm.initial_velocity_min = 0.35; pm.initial_velocity_max = 0.7
	pm.gravity = Vector3(0, 1.2, 0); pm.damping_min = 0.5; pm.damping_max = 1.0
	var sc := Curve.new(); sc.add_point(Vector2(0, 1.0)); sc.add_point(Vector2(1, 0.1))
	var sct := CurveTexture.new(); sct.curve = sc; pm.scale_curve = sct
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.95, 0.6, 1.0)); g.set_color(1, Color(0.9, 0.15, 0.02, 0.0))
	g.add_point(0.35, Color(1.0, 0.55, 0.12, 0.9))
	var gt := GradientTexture1D.new(); gt.gradient = g; pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(0.14, 0.2)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_texture = _soft_dot()
	q.material = mat
	p.draw_pass_1 = q
	return p

static var _dot: Texture2D
static func _soft_dot() -> Texture2D:
	if _dot: return _dot
	var g := Gradient.new(); g.set_color(0, Color(1, 1, 1, 1)); g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new(); t.gradient = g; t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5); t.fill_to = Vector2(1.0, 0.5); t.width = 64; t.height = 64
	_dot = t
	return t

func _process(delta: float) -> void:
	_t += delta
	var n := _noise.get_noise_1d(_t) * 0.6 + _noise.get_noise_1d(_t * 4.3 + 50.0) * 0.25
	_light.light_energy = 1.8 + n * 0.9
	_light.position.x = n * 0.03

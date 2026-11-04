extends Node3D
## A TORCH FLAME that travels with whatever it's a child of (10-24, Zeke's Meshy dungeon torch): additive billboard
## flame particles in WORLD space (swing the torch and the flame streams behind it) + a few rising sparks + a warm
## OmniLight that FLICKERS (two layers of noise, so it never loops visibly). Cheap for Quest/PCVR: ~30 particles, one
## light, NO shadows from it. The light rides at the flame, so it moves with the torch on every peer.
var seed := 0
var cyan := false               ## the temple's precursor ENERGY fire (wall braziers): cyan instead of warm orange
var energy := 1.5
var light_range := 6.0
var light: OmniLight3D
var flicker_min := INF          ## (tests) the light's energy really varies
var flicker_max := -INF
var _t := 0.0
var _noise := FastNoiseLite.new()

func _ready() -> void:
	_noise.seed = seed; _noise.frequency = 1.7
	light = OmniLight3D.new(); light.name = "TorchLight"
	light.light_color = Color(0.35, 0.85, 1.0) if cyan else Color(1.0, 0.6, 0.3); light.omni_range = light_range; light.omni_attenuation = 1.4
	light.light_energy = energy; light.shadow_enabled = false; light.position = Vector3(0, 0.08, 0)
	light.distance_fade_enabled = true; light.distance_fade_begin = 30.0; light.distance_fade_length = 10.0
	add_child(light)
	if DisplayServer.get_name() == "headless": return                 # (the server + my body: no particles to draw)
	add_child(_flame())
	add_child(_sparks())

func _flame() -> GPUParticles3D:
	var p := GPUParticles3D.new(); p.amount = 24; p.lifetime = 0.5; p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-0.5, -0.5, -0.5), Vector3(1, 1.5, 1))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; pm.emission_sphere_radius = 0.035
	pm.direction = Vector3.UP; pm.spread = 10.0; pm.initial_velocity_min = 0.3; pm.initial_velocity_max = 0.6
	pm.gravity = Vector3(0, 1.4, 0); pm.damping_min = 0.6; pm.damping_max = 1.2
	pm.scale_min = 0.7; pm.scale_max = 1.2
	var sc := Curve.new(); sc.add_point(Vector2(0, 0.6)); sc.add_point(Vector2(0.25, 1.0)); sc.add_point(Vector2(1, 0.1))
	var sct := CurveTexture.new(); sct.curve = sc; pm.scale_curve = sct
	var g := Gradient.new()
	if cyan:
		g.set_color(0, Color(0.85, 1.0, 1.0, 1.0)); g.set_color(1, Color(0.05, 0.3, 0.8, 0.0)); g.add_point(0.3, Color(0.3, 0.85, 1.0, 0.9))
	else:
		g.set_color(0, Color(1.0, 0.95, 0.7, 1.0)); g.set_color(1, Color(0.8, 0.12, 0.02, 0.0)); g.add_point(0.3, Color(1.0, 0.6, 0.15, 0.9))
	var gt := GradientTexture1D.new(); gt.gradient = g; pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(0.11, 0.16); q.material = _additive()
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

func _sparks() -> GPUParticles3D:
	var p := GPUParticles3D.new(); p.amount = 8; p.lifetime = 1.2; p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-1, -0.5, -1), Vector3(2, 2.5, 2))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; pm.emission_sphere_radius = 0.04
	pm.direction = Vector3.UP; pm.spread = 25.0; pm.initial_velocity_min = 0.4; pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0, 0.5, 0); pm.scale_min = 0.15; pm.scale_max = 0.3
	pm.turbulence_enabled = false
	var g := Gradient.new()
	if cyan: g.set_color(0, Color(0.7, 1.0, 1.0, 1.0)); g.set_color(1, Color(0.1, 0.5, 1.0, 0.0))
	else: g.set_color(0, Color(1.0, 0.8, 0.4, 1.0)); g.set_color(1, Color(1.0, 0.3, 0.05, 0.0))
	var gt := GradientTexture1D.new(); gt.gradient = g; pm.color_ramp = gt
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(0.03, 0.03); q.material = _additive()
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

static var _mat: StandardMaterial3D
static func _additive() -> StandardMaterial3D:
	if _mat: return _mat
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.vertex_color_use_as_albedo = true
	_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_mat.albedo_texture = load("res://scripts/torch.gd")._soft_dot()      # the wall torches' soft dot (one shared texture)
	return _mat

func _process(delta: float) -> void:
	_t += delta
	var n := _noise.get_noise_1d(_t) * 0.6 + _noise.get_noise_1d(_t * 4.3 + 50.0) * 0.3
	# (fire-1104 comfort, research §5: < 3 Hz, ≤ ±30 %) — was n·0.55 (≈ ±50 %); Settings ▸ Comfort ▸ Fire flicker off = steady
	light.light_energy = energy * (1.0 + n * (0.3 if Settings.get_value("comfort", "fire_flicker") != false else 0.0))
	light.position = Vector3(n * 0.025, 0.08 + n * 0.02, 0)
	flicker_min = min(flicker_min, light.light_energy); flicker_max = max(flicker_max, light.light_energy)

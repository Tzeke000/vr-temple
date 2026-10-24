extends Node3D
## TIERED WATER FOUNTAIN (Zeke's Meshy model, 10-24 round 3): the carved fountain (static) with its cyan conduits PULSING,
## animated WATER (a rippling, see-through surface in the basin + the middle bowl) and falling water: two rings of droplets
## from the lion spouts (top tier → middle bowl, middle tier → basin) + a splash ring where they land. The basin is REAL
## water: an open stone basin (floor + a ring of wall blocks + the tiers' hull) holding the buoyancy zone from the water tub
## (water_tub.gd's Archimedes, circular here) — wood floats in it, a steel ball sinks. Cheap: 3 particle systems, 2 quads.
const GLB := "res://props/water_fountain/water_fountain.glb"
const R_IN := 1.06                    ## basin inner radius (m) — the rim wall is from here to R_OUT
const R_OUT := 1.2
const RIM_H := 0.51                   ## basin rim height (build meta)
const WATER_Y := 0.44                 ## basin water level
const FLOOR_Y := 0.12                 ## basin floor (the water is ~0.32 m deep)
const MID_Y := 1.14                   ## the middle bowl's water
const MID_R := 0.5
var body: StaticBody3D
var water: Node3D                     ## the buoyancy zone
var _mats: Array[ShaderMaterial] = []
var _glow: StandardMaterial3D
var _t := 0.0

const WATER_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, blend_mix;
uniform vec4 tint : source_color = vec4(0.25, 0.75, 0.9, 0.55);
uniform float t = 0.0;
void fragment() {
	vec2 p = UV * 14.0;
	float h = sin(p.x * 1.3 + t * 1.7) * 0.5 + sin(p.y * 1.7 - t * 1.3) * 0.5 + sin((p.x + p.y) * 0.9 + t * 2.1) * 0.35;
	float dx = cos(p.x * 1.3 + t * 1.7) * 0.65 + cos((p.x + p.y) * 0.9 + t * 2.1) * 0.3;
	float dy = cos(p.y * 1.7 - t * 1.3) * 0.85 + cos((p.x + p.y) * 0.9 + t * 2.1) * 0.3;
	NORMAL = normalize((VIEW_MATRIX * vec4(dx * 0.12, 1.0, dy * 0.12, 0.0)).xyz);
	ALBEDO = tint.rgb * (0.85 + h * 0.08); ALPHA = tint.a;
	ROUGHNESS = 0.04; SPECULAR = 0.8; EMISSION = vec3(0.02, 0.12, 0.16) * (1.0 + h * 0.3);
}
"""

func _ready() -> void:
	body = StaticBody3D.new(); body.name = "FountainBody"; add_child(body)
	var inst: Node3D = load(GLB).instantiate(); body.add_child(inst)
	for c in inst.get_children():
		if str(c.name).begins_with("COL_") and c is MeshInstance3D:
			var cs := CollisionShape3D.new(); cs.shape = (c as MeshInstance3D).mesh.create_convex_shape(true, true); cs.transform = c.transform; body.add_child(cs)
			inst.remove_child(c); c.free()
		elif c is MeshInstance3D:
			Solid.decor(c)
			var m = (c as MeshInstance3D).mesh.surface_get_material(0)
			if m is StandardMaterial3D and m.emission_enabled:
				_glow = m.duplicate(); (c as MeshInstance3D).set_surface_override_material(0, _glow)
	# the basin: a floor + a ring of wall blocks (open inside)
	var fl := CollisionShape3D.new(); var fs := CylinderShape3D.new(); fs.radius = R_IN; fs.height = FLOOR_Y
	fl.shape = fs; fl.position = Vector3(0, FLOOR_Y * 0.5, 0); body.add_child(fl)
	var n := 24
	for i in n:
		var a := TAU * i / n
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new()
		bs.size = Vector3(R_OUT - R_IN, RIM_H, TAU * R_OUT / n * 1.05); cs.shape = bs
		cs.transform = Transform3D(Basis(Vector3.UP, -a), Vector3(cos(a), 0, sin(a)) * (R_IN + R_OUT) * 0.5 + Vector3(0, RIM_H * 0.5, 0))
		body.add_child(cs)
	body.set_meta("surface", "stone")
	# water surfaces
	_surface(R_IN - 0.01, WATER_Y)
	_surface(MID_R - 0.02, MID_Y)
	# the buoyancy zone: water_tub's physics, circular, its surface at WATER_Y
	water = Node3D.new(); water.set_script(load("res://scripts/fountain_water.gd")); water.name = "BasinWater"
	water.radius = R_IN; water.position = Vector3(0, WATER_Y - 0.32, 0)        # (water_tub.LEVEL = 0.32 above its origin)
	add_child(water)
	if DisplayServer.get_name() != "headless":
		add_child(_drops(0.28, 1.50, 0.55, 18))        # top-tier lions → the middle bowl
		add_child(_drops(0.63, 0.98, 0.9, 30))         # middle-tier lions → the basin
		add_child(_splash())
	var l := OmniLight3D.new(); l.light_color = Color(0.3, 0.8, 1.0); l.omni_range = 4.5; l.light_energy = 0.6; l.shadow_enabled = false
	l.position = Vector3(0, 0.9, 0); add_child(l)

func _surface(r: float, y: float) -> void:
	var mi := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = r; cm.bottom_radius = r; cm.height = 0.004; cm.radial_segments = 48
	mi.mesh = cm; mi.position = Vector3(0, y, 0)
	var sh := Shader.new(); sh.code = WATER_SHADER; var m := ShaderMaterial.new(); m.shader = sh
	mi.material_override = m; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi); Solid.decor(mi); _mats.append(m)

## a ring of falling water drops: emitted round a ring at `r` / height `y`, pushed outward, falling under gravity
func _drops(r: float, y: float, out_v: float, amount: int) -> GPUParticles3D:
	var p := GPUParticles3D.new(); p.amount = amount; p.lifetime = 0.55; p.position = Vector3(0, y, 0)
	p.visibility_aabb = AABB(Vector3(-1.5, -1.8, -1.5), Vector3(3, 2.2, 3))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING; pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = r; pm.emission_ring_inner_radius = r * 0.97; pm.emission_ring_height = 0.02
	pm.direction = Vector3.ZERO; pm.spread = 0.0; pm.radial_velocity_min = out_v * 0.8; pm.radial_velocity_max = out_v
	pm.gravity = Vector3(0, -9.8, 0); pm.scale_min = 0.6; pm.scale_max = 1.0
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(0.03, 0.07)
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES; m.albedo_color = Color(0.7, 0.92, 1.0, 0.55)
	m.albedo_texture = load("res://scripts/torch.gd")._soft_dot(); q.material = m
	p.draw_pass_1 = q; p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

func _splash() -> GPUParticles3D:
	var p := GPUParticles3D.new(); p.amount = 24; p.lifetime = 0.4; p.position = Vector3(0, WATER_Y + 0.01, 0)
	p.visibility_aabb = AABB(Vector3(-1.5, -0.2, -1.5), Vector3(3, 1, 3))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING; pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = 0.95; pm.emission_ring_inner_radius = 0.75; pm.emission_ring_height = 0.0
	pm.direction = Vector3.UP; pm.spread = 35.0; pm.initial_velocity_min = 0.4; pm.initial_velocity_max = 0.9; pm.gravity = Vector3(0, -6, 0)
	p.process_material = pm
	var q := QuadMesh.new(); q.size = Vector2(0.03, 0.03)
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES; m.albedo_color = Color(0.85, 0.97, 1.0, 0.6)
	m.albedo_texture = load("res://scripts/torch.gd")._soft_dot(); q.material = m
	p.draw_pass_1 = q; p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

func _process(delta: float) -> void:
	_t += delta
	for m in _mats: m.set_shader_parameter("t", _t)
	if _glow: _glow.emission_energy_multiplier = 1.3 + 0.5 * sin(_t * 1.4)        # the conduits breathe

func state() -> Dictionary:
	return {"water_y": snappedf(global_position.y + WATER_Y, 0.001), "radius": R_IN}

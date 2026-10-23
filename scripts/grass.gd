extends MultiMeshInstance3D
## Overgrowth: procedural grass clumps (no textures — tapered blades with a dark-root-to-sunlit-tip
## colour ramp) swaying in the wind via a vertex shader. Decorative: no collision, you walk through
## it. Placed by world.gd: thick on the open courtyard beyond the temple, creeping in at the
## platform's rim and around column bases (stone that's been left alone for a while).

const SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.4;
varying float tip;
void vertex() {
	tip = UV.y;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = sin(TIME * wind_speed + wp.x * 0.6 + wp.z * 0.45) + 0.4 * sin(TIME * 2.7 + wp.x * 1.7);
	VERTEX.x += w * wind_strength * UV.y * UV.y;
	VERTEX.z += w * wind_strength * 0.5 * UV.y * UV.y;
}
void fragment() {
	vec3 root = vec3(0.10, 0.17, 0.05);
	vec3 tipc = COLOR.rgb;
	ALBEDO = mix(root, tipc, tip);
	ROUGHNESS = 0.9;
	BACKLIGHT = vec3(0.25, 0.35, 0.1) * tip;
}
"""

static func clump_mesh(blades := 9) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new(); rng.seed = 11
	for b in blades:
		var a := rng.randf() * TAU
		var off := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.0, 0.07)
		var h := rng.randf_range(0.18, 0.42)
		var w := rng.randf_range(0.012, 0.022)
		var lean := Vector3(cos(a + 1.3), 0, sin(a + 1.3)) * rng.randf_range(0.02, 0.1)
		var side := Vector3(-sin(a), 0, cos(a)) * w
		var tipc := Color.from_hsv(rng.randf_range(0.2, 0.3), rng.randf_range(0.45, 0.7), rng.randf_range(0.45, 0.75))
		var p0 := off - side; var p1 := off + side; var p2 := off + Vector3(0, h, 0) + lean
		for v in [[p0, 0.0], [p1, 0.0], [p2, 1.0]]:
			st.set_color(tipc); st.set_uv(Vector2(0, v[1])); st.set_normal(Vector3.UP); st.add_vertex(v[0])
	return st.commit()

func setup(points: PackedVector3Array, rng_seed := 3) -> void:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = clump_mesh()
	mm.instance_count = points.size()
	var rng := RandomNumberGenerator.new(); rng.seed = rng_seed
	for i in points.size():
		var s := rng.randf_range(0.7, 1.5)
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.8, 1.3), s)), points[i]))
	multimesh = mm
	var mat := ShaderMaterial.new(); var sh := Shader.new(); sh.code = SHADER; mat.shader = sh
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_range_end = 45.0

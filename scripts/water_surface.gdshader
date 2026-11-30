shader_type spatial;
// (lk7a look pass 11-16, list: 7A) FLAT WATER — spilled/power PUDDLES (puddles.gd + water_casts' ledger puddles) and the
// water temple's round INFINITE POOL. Zeke 11-16: "textures so the water looks better".
//  · the project's own CC0 water normal map (textures/water_calm, Iris 10-26: exactly periodic swell + ripples) sampled TWICE
//    in WORLD xz at two scales drifting different ways — the surface is never still and never visibly tiles; world space so a
//    puddle's ripples stay the same size however big the puddle (its quad is scaled by its radius).
//  · Schlick fresnel: a puddle is mostly REFLECTION (dark, see-through face-on, sky-bright at a glance angle);
//    the pool (`deep` 1) has a deep blue-green body.
//  · `edge_mode` 1 = a puddle: an irregular, not-quite-round rim (seeded), a darker WET-GROUND ring just inside it and a
//    thin bright meniscus line; 0 = no cut (the pool's cylinder).
// world-anchored: puddles + the temple pool never move; world xz keeps ripples their real size on a radius-scaled quad.
// COST: 2 texture samples (one 1K map), no screen/depth texture ⇒ foveation-safe; puddles are capped + culled at 40–60 m.
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;
uniform vec4 tint : source_color = vec4(0.55, 0.78, 0.95, 0.5);
uniform float seed = 0.0;
uniform float edge_mode = 1.0;
uniform float deep = 0.0;
uniform sampler2D nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float has_nor = 0.0;
uniform vec3 deep_color : source_color = vec3(0.02, 0.17, 0.26);
uniform vec3 sky_color : source_color = vec3(0.70, 0.84, 0.97);

varying vec3 w_pos;

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float rim = 0.0;
	float d = 0.0;
	if (edge_mode > 0.5) {
		vec2 p = UV * 2.0 - 1.0;
		float a = atan(p.y, p.x);
		float edge = 0.86 + 0.06 * sin(a * 3.0 + seed) + 0.04 * sin(a * 7.0 + seed * 2.3) + 0.02 * sin(a * 13.0 + seed * 4.1);
		d = length(p) / edge;
		if (d > 1.0) discard;
		rim = smoothstep(0.72, 0.97, d);
	}
	if (has_nor > 0.5) {
		vec2 xz = w_pos.xz;
		vec3 n1 = texture(nor, xz / 0.9 + vec2(0.031, 0.017) * TIME + seed * 0.13).xyz * 2.0 - 1.0;
		vec3 n2 = texture(nor, xz / 0.37 - vec2(0.019, 0.043) * TIME).xyz * 2.0 - 1.0;
		vec3 nm = normalize(vec3(n1.xy + n2.xy, n1.z * n2.z));
		NORMAL_MAP = nm * 0.5 + 0.5;
		NORMAL_MAP_DEPTH = mix(0.6, 1.0, deep) * (1.0 - rim * 0.7);
	}
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	vec3 body = mix(tint.rgb * 0.55, mix(tint.rgb * 0.35, deep_color, 0.6), deep);
	vec3 col = mix(body, sky_color, clamp(fres, 0.0, 0.9));
	float wet = rim * (1.0 - smoothstep(0.96, 1.0, d));                      // the dark wet ground just inside the rim
	float men = smoothstep(0.93, 0.975, d) * (1.0 - smoothstep(0.975, 1.0, d));   // a thin bright meniscus line
	col = mix(col, vec3(0.03, 0.03, 0.035), wet * 0.6 * (1.0 - deep));
	col += vec3(0.25, 0.3, 0.32) * men * (1.0 - deep);
	ALBEDO = col;
	float a_puddle = tint.a * (0.55 + 0.45 * (1.0 - rim)) + fres * 0.35 + wet * 0.25;
	float a_pool = 0.82 + fres * 0.15;
	ALPHA = clamp(mix(a_puddle, a_pool, deep), 0.0, 0.97);
	ROUGHNESS = 0.03 + wet * 0.25;
	SPECULAR = 0.7;
	METALLIC = 0.0;
}

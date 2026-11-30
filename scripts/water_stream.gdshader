shader_type spatial;
// (lk7a look pass 11-16, list: 7A) A WATER JET's core — Zeke 6C "jets … look like plain CYLINDERS", 11-16 "the water should
// look better … the way the water should move". On water_fx._core (a CylinderMesh, its +Y = the stream, top = the palm; the
// node is scaled along +Y by the live reach, so the real length is |MODEL_MATRIX[1]|).
//  · MOTION: the surface FLOWS outward — bulges travel palm → reach at stream speed, the radius pulses + twists (a rope of
//    water, never a pipe), and the stream frays wider + thinner toward the reach.
//  · LOOK: glassy fresnel body (clear face-on, bright rim), fast white FOAM STREAKS racing along it, soft fade-in at the palm
//    and break-up at the far end (no hard cut where the cylinder ends).
// COST: a 12×16 tube, sin-only, no textures, no screen texture. One per jet (≤ 2 per player).
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;
uniform vec4 tint : source_color = vec4(0.35, 0.68, 1.0, 0.5);
uniform vec3 sky_color : source_color = vec3(0.75, 0.88, 1.0);
uniform float speed = 9.0;               // m/s the pattern runs outward (≈ the jet's own speed)

varying float s_m;                       // metres from the palm along the stream
varying float v_ang;
varying float v_len;

void vertex() {
	float L = max(length(MODEL_MATRIX[1].xyz), 0.02);
	v_len = L;
	float v = clamp(0.5 - VERTEX.y, 0.0, 1.0);       // the mesh is 1 m tall, +0.5 = the palm (top) … −0.5 = the reach
	                                                 // (object Y, not UV: CylinderMesh packs its side UVs into v 0..0.5)
	s_m = v * L;
	v_ang = atan(VERTEX.z, VERTEX.x);
	float ph = (s_m - TIME * speed) * 7.0;           // crests travel OUTWARD at `speed` m/s
	float bulge = 0.22 * sin(ph) + 0.12 * sin(ph * 2.3 + v_ang * 2.0) + 0.08 * sin(v_ang * 3.0 + s_m * 11.0 - TIME * speed * 1.6);
	float fray = 1.0 + 0.35 * v;                     // wider + rougher toward the reach
	VERTEX.xz *= (1.0 + bulge * (0.4 + 0.6 * v)) * fray;
}

void fragment() {
	float ndv = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 4.0);
	float streak = smoothstep(0.72, 1.0, sin(v_ang * 5.0 + sin(s_m * 3.0)) * 0.5 + 0.5)
		* smoothstep(0.3, 1.0, sin((s_m - TIME * speed) * 9.0 + v_ang * 2.0) * 0.5 + 0.5);
	vec3 col = mix(tint.rgb * 0.7, sky_color, fres * 0.85);
	col = mix(col, vec3(0.96, 0.99, 1.0), streak * 0.8);
	float v = s_m / v_len;
	float ends = smoothstep(0.0, 0.08, s_m) * (1.0 - smoothstep(0.7, 1.0, v));
	float breakup = smoothstep(0.55, 1.0, v) * (0.5 + 0.5 * sin(v_ang * 7.0 + s_m * 17.0 - TIME * speed * 2.0));
	ALBEDO = col;
	ALPHA = clamp((tint.a * 0.8 + fres * 0.4 + streak * 0.35) * ends * (1.0 - breakup * 0.6), 0.0, 0.95);
	ROUGHNESS = 0.04 + streak * 0.3;
	SPECULAR = 0.6;
	EMISSION = tint.rgb * 0.05 + sky_color * fres * 0.1;
}

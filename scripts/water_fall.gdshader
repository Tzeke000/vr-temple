shader_type spatial;
// (8C water8c-1121, Zeke VR 11-21 "the water fan … should LOOK like actively flowing water") THE FREEZING FOUNTAIN's running
// water (temple_fountain.gd): the falling SHEETS off each bowl rim, the rising JET, the bowls' surfaces. Was a flat
// StandardMaterial3D whose uv1 scroll moved nothing (no texture) ⇒ a still glass skirt. Now the water RUNS:
//  · MOTION: ripples travel ALONG the flow (sheets: down at the fall speed, the jet: up, a bowl surface: rings outward), the
//    sheet's skin wavers sideways, never a rigid tube
//  · LOOK: glassy fresnel body, fast white streaks racing with the flow (narrow vertical threads on a sheet = a falling
//    curtain), foam where it lands (the bottom of a sheet), soft break-up — same family as water_stream.gdshader (the jet)
// `flow` is an INSTANCE uniform (one material, one pipeline for every part): −1 falls, +1 rises, 0 a still surface,
// +2 a STREAM along its own path (temples8d-1121: the jet's apex arcs + the tiers' spills, ballistic tubes whose UV.y runs
// 0 → 1 from where the water leaves to where it lands, UV.x round the tube; `span` = the path's length in m).
// COST: a 32×8 tube per sheet, sin-only, no textures, no screen texture.
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;
uniform vec4 tint : source_color = vec4(0.45, 0.72, 0.95, 0.55);
uniform vec3 sky_color : source_color = vec3(0.75, 0.88, 1.0);
uniform float speed = 2.6;               // m/s the pattern runs with the flow (a ~0.4 m fall off a bowl rim)
instance uniform float flow = -1.0;
instance uniform float span = 1.0;       // the part's length along its flow (m): the foam sits at its far end

varying vec3 o_pos;
varying float v_ang;
varying float v_s;

float along(vec3 p) {                    // metres along the flow from its start
	if (flow < -0.5) return span * 0.5 - p.y;   // a sheet: from its rim down
	if (flow > 0.5) return p.y + span * 0.5;    // the jet: from its base up
	return length(p.xz);                         // a surface: from the middle out
}

void vertex() {
	v_ang = atan(VERTEX.z, VERTEX.x);
	float s = along(VERTEX);
	if (flow > 1.5) { v_ang = UV.x * 6.2832; s = UV.y * span; }
	v_s = s;
	float ph = (s - TIME * speed) * 9.0;
	float w = 0.010 * sin(ph + v_ang * 3.0) + 0.006 * sin(v_ang * 13.0 + s * 5.0 - TIME * speed * 3.0);
	vec2 rad = VERTEX.xz / max(length(VERTEX.xz), 1e-4);
	if (flow > 1.5) VERTEX += NORMAL * w * 0.6;
	else if (abs(flow) > 0.5) VERTEX.xz += rad * w;
	else VERTEX.y += w * 0.4;
	o_pos = VERTEX;
}

void fragment() {
	float s = (flow > 1.5) ? v_s : along(o_pos);
	float ndv = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 4.0);
	// threads of falling water: narrow bright lines around the curtain, each broken into dashes racing with the flow
	float threads = smoothstep(0.78, 1.0, sin(v_ang * 46.0 + sin(s * 2.3 + v_ang * 5.0)) * 0.5 + 0.5);
	float dash = smoothstep(0.25, 1.0, sin((s - TIME * speed) * 7.0 + v_ang * 9.0) * 0.5 + 0.5);
	float streak = threads * dash;
	if (abs(flow) < 0.5) streak = smoothstep(0.82, 1.0, sin((s - TIME * 0.35) * 22.0) * 0.5 + 0.5) * 0.5;   // surface rings
	float foam = (abs(flow) > 0.5) ? smoothstep(span - 0.18, span, s) * (0.6 + 0.4 * sin(v_ang * 23.0 + TIME * 7.0)) : 0.0;
	vec3 col = mix(tint.rgb * 0.75, sky_color, fres * 0.85);
	col = mix(col, vec3(0.96, 0.99, 1.0), clamp(streak * 0.85 + foam * 0.7, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = clamp(tint.a * 0.75 + fres * 0.35 + streak * 0.35 + foam * 0.3, 0.0, 0.95);
	ROUGHNESS = 0.04 + streak * 0.3;
	SPECULAR = 0.6;
	EMISSION = tint.rgb * 0.06 + sky_color * fres * 0.1;
}

shader_type spatial;
// (7A §4, w7a-water-1115, list: 7A) THE FLOATING WATER POOL / a flying water ball / the water tentacles: a translucent blob
// whose surface WOBBLES (a head turn sloshes it: `wobble` 0..1 from water_casts' spring) and RIPPLES where a hand passed
// through (up to 4 rings, local-space points + their start times).
// (lk7a look pass 11-16, Zeke 01:0x "textures so the water looks better … and the way the water should move"):
//  · MOTION: the surface FLOWS — three travelling waves in object space (not one standing sin) so the blob keeps rolling,
//    a slow "breathing" swell, and the slosh wobble on top; ripple rings also crest WHITE (foam) for a moment.
//  · LOOK: real-water optics without a screen texture — Schlick fresnel (F0 0.02: see-through face-on, mirror-bright at the
//    rim), a THICKNESS tint (view-facing centre = more water = deeper blue-green, the thin rim = pale; Beer-Lambert-ish),
//    a fake sky reflection in the rim (reads even in dark temples), surface micro-ripples as an analytic normal perturbation
//    (no UVs/tangents needed — the tentacle tube has none), and a faint caustic shimmer inside.
// COST (VR, 3060, Mobile): vertex sin waves on a 24×12 sphere / the tentacle tube, ~40 ALU in the fragment, NO textures,
// NO screen/depth texture ⇒ foveation + MSAA unaffected. Transparent ⇒ keep the count low (one pool per water player).
render_mode blend_mix, cull_back, depth_draw_opaque, specular_schlick_ggx;
uniform vec4 tint : source_color = vec4(0.25, 0.6, 1.0, 0.55);
uniform float wobble = 0.0;              // 0 still … 1 a hard slosh
uniform float t_now = 0.0;               // the game clock the ripple start times use
uniform vec4 ripple0 = vec4(0.0, 0.0, 0.0, -100.0);   // xyz = local point on/in the unit sphere, w = start time
uniform vec4 ripple1 = vec4(0.0, 0.0, 0.0, -100.0);
uniform vec4 ripple2 = vec4(0.0, 0.0, 0.0, -100.0);
uniform vec4 ripple3 = vec4(0.0, 0.0, 0.0, -100.0);
uniform vec3 deep_color : source_color = vec3(0.02, 0.22, 0.36);
uniform vec3 sky_color : source_color = vec3(0.72, 0.86, 1.0);
uniform float flow_speed = 1.0;          // the travelling waves' speed (tentacles run it faster)
uniform float amp = 1.0;                 // displacement scale: the pool mesh is a UNIT sphere (scaled by its node), the tentacle
                                         // tube is built at true size (r 1.5–3.5 cm) ⇒ it runs amp ≈ 0.2 so it never lumps

varying vec3 o_pos;
varying float v_foam;

float ring(vec3 p, vec4 r) {
	float age = t_now - r.w;
	if (age < 0.0 || age > 1.2) return 0.0;
	float d = distance(normalize(p), normalize(r.xyz + vec3(1e-4)));
	return 0.06 * exp(-age * 3.0) * sin(d * 18.0 - age * 16.0) * exp(-d * 2.5);
}

void vertex() {
	vec3 p = VERTEX;
	float t = TIME * flow_speed;
	float w = wobble * 0.09 * (sin(dot(p, vec3(9.0, 7.0, 11.0)) + TIME * 9.0) + 0.5 * sin(dot(p, vec3(-5.0, 13.0, 3.0)) + TIME * 13.0));
	// never a rigid ball, even at rest: three waves TRAVELLING over the surface + a slow breath
	float flow = 0.010 * sin(dot(p, vec3(4.0, 6.0, -5.0)) * 1.3 + t * 2.6)
		+ 0.007 * sin(dot(p, vec3(-7.0, 3.0, 8.0)) + t * 3.7)
		+ 0.005 * sin(dot(p, vec3(11.0, -9.0, 4.0)) + t * 5.3)
		+ 0.006 * sin(t * 1.4 + p.y * 2.0);
	float rp = ring(p, ripple0) + ring(p, ripple1) + ring(p, ripple2) + ring(p, ripple3);
	v_foam = clamp(abs(rp) * 18.0, 0.0, 1.0);
	VERTEX += NORMAL * (w + flow + rp) * amp;
	o_pos = VERTEX;
}

void fragment() {
	// micro-ripples: an analytic normal perturbation in object space, moving with the flow
	float t = TIME * flow_speed;
	vec3 q = o_pos * 24.0 / max(amp, 0.05);
	vec3 g = vec3(cos(q.x + t * 3.1 + sin(q.z * 0.7)), cos(q.y * 1.3 - t * 2.3), cos(q.z * 0.9 + t * 2.7 + sin(q.x * 0.6)));
	vec3 pert = (VIEW_MATRIX * (MODEL_MATRIX * vec4(g * (0.06 + 0.10 * wobble), 0.0))).xyz;
	vec3 n = normalize(NORMAL + pert);
	NORMAL = n;
	float ndv = clamp(dot(n, VIEW), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	// thickness: looking through the centre = more water
	float thick = smoothstep(0.0, 1.0, ndv);
	vec3 body = mix(tint.rgb * 0.95 + vec3(0.08), mix(tint.rgb * 0.55, deep_color, 0.55), thick);
	float caust = pow(max(0.0, sin(q.x * 0.5 + t * 1.7) * sin(q.y * 0.45 - t * 1.3) * sin(q.z * 0.55 + t)), 6.0);
	vec3 col = body + vec3(0.25, 0.4, 0.45) * caust * thick;
	col = mix(col, sky_color, clamp(fres * 0.8, 0.0, 0.8));
	col = mix(col, vec3(0.95, 0.98, 1.0), v_foam * 0.7);
	ALBEDO = col;
	ALPHA = clamp(tint.a * (0.75 + 0.25 * thick) + fres * 0.45 + v_foam * 0.3, 0.0, 0.95);
	ROUGHNESS = 0.03 + v_foam * 0.3;
	SPECULAR = 0.6;
	EMISSION = tint.rgb * 0.05 + sky_color * fres * 0.12;
}

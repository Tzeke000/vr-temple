shader_type spatial;
// FIRE CORE (fire-1112 look pass, list: VR-241): the white-hot heart of a fireball / fist / jet — a mesh (sphere or cone),
// so it is a REAL 3-D surface and both eyes see the same thing. Turbulence = 3-D value noise scrolled along the flame's
// flow (object space, so it travels with the hand); the edge fades by the view angle (a soft limb, never a hard ball).
// Brightness changes are SPATIAL (the noise moves through the shape); the whole never pulses — no flash, no strobe.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
uniform vec4 hot : source_color = vec4(1.0, 0.95, 0.75, 1.0);
uniform vec4 warm : source_color = vec4(1.0, 0.45, 0.08, 1.0);
uniform float gain = 1.0;
uniform float noise_scale = 3.0;
uniform vec3 flow = vec3(0.0, 1.2, 0.0);   // object-space scroll (m/s in unit space)
uniform float along = 0.0;                  // 1 = a cone (CylinderMesh: UV.y 0 at the TOP = the far end): the tip fades out
varying vec3 v_obj;

float h3(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float vnoise(vec3 x) {
	vec3 i = floor(x); vec3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h3(i), h3(i + vec3(1,0,0)), f.x), mix(h3(i + vec3(0,1,0)), h3(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h3(i + vec3(0,0,1)), h3(i + vec3(1,0,1)), f.x), mix(h3(i + vec3(0,1,1)), h3(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float fbm(vec3 p) { return vnoise(p) * 0.55 + vnoise(p * 2.03 + 7.1) * 0.3 + vnoise(p * 4.1 + 3.3) * 0.15; }

void vertex() { v_obj = VERTEX; }

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float n = fbm(v_obj * noise_scale - flow * TIME);
	float heat = clamp(facing * 1.15 - 0.25 + (n - 0.5) * 0.9, 0.0, 1.0);
	float tip = along > 0.5 ? smoothstep(0.0, 0.7, UV.y) : 1.0;
	vec3 col = mix(warm.rgb, hot.rgb, smoothstep(0.35, 0.9, heat));
	ALBEDO = col * gain;
	ALPHA = clamp(smoothstep(0.02, 0.45, heat) * tip, 0.0, 1.0);
}

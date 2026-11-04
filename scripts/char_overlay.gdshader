// FIRE char + ember overlay (fire_fx.gd, fire-1104): ONE shader for every burnt prop; per-prop amounts via INSTANCE uniforms
// (gate F0 11-04: instance uniforms render per-instance on the Mobile renderer; assigning it to a new mesh compiles nothing)
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
instance uniform float char_amt = 0.0;     // 0 = untouched … 1 = charred all over (fire_fx: 1 − fuel)
instance uniform float ember_amt = 0.0;    // 0 … 1 glow (burning: grows with the char; out/doused: 0)
varying vec3 lp;
float h3(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float n3(vec3 x) {
	vec3 i = floor(x); vec3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h3(i), h3(i + vec3(1,0,0)), f.x), mix(h3(i + vec3(0,1,0)), h3(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h3(i + vec3(0,0,1)), h3(i + vec3(1,0,1)), f.x), mix(h3(i + vec3(0,1,1)), h3(i + vec3(1,1,1)), f.x), f.y), f.z);
}
void vertex() { lp = VERTEX; }
void fragment() {
	// the char FRONT creeps up from the bottom (the heat side), ragged by two octaves of noise
	float n = n3(lp * 7.0) * 0.6 + n3(lp * 19.0) * 0.4;
	float h = clamp(lp.y * 1.6 + 0.5, 0.0, 1.0);             // 0 at the bottom … 1 at the top (props ≈ 0.2–0.6 m)
	float field = (1.0 - h) * 0.55 + n * 0.45;               // high = chars early
	float t = 1.0 - char_amt;
	float m = smoothstep(t - 0.04, t + 0.04, field);         // charred
	// embers: a glowing RIM just inside the front + sparse slow-pulsing spots in the char (no lines)
	float rim = smoothstep(t - 0.01, t + 0.02, field) * (1.0 - smoothstep(t + 0.02, t + 0.06, field));
	float spot = smoothstep(0.80, 0.90, n3(lp * 31.0 + 13.0)) * smoothstep(t + 0.06, t + 0.2, field);   // deep in the char only
	float pulse = 0.7 + 0.3 * sin(TIME * 1.3 + n * 9.0);
	float glow = clamp((rim * 0.8 + spot * 0.7 * pulse) * ember_amt, 0.0, 1.0);
	vec3 coal = mix(vec3(0.028, 0.024, 0.021), vec3(0.055, 0.05, 0.045), n3(lp * 11.0));   // charcoal, not flat black
	ALBEDO = mix(coal, mix(vec3(0.9, 0.12, 0.02), vec3(1.0, 0.42, 0.06), glow) * 1.3, glow);
	ALPHA = clamp(m * 0.97 + glow, 0.0, 1.0);
}

// FIRE char + ember overlay (fire_fx.gd, fire-1104): ONE shader for every burnt prop; per-prop amounts via INSTANCE uniforms
// (gate F0 11-04: instance uniforms render per-instance on the Mobile renderer; assigning it to a new mesh compiles nothing)
// (props-1105, Zeke 11-04 in VR: "the char shows SQUARES that don't line up — glitchy fire"; the easel's burn marks too).
// Two causes, both fixed here:
//  · the noise hash was fract(sin(dot(cell, k)) · 43758): the lattice corner shared by two cells is hashed from
//    i + (1,0,0) in one cell and from floor() in the next — algebraically equal, but the GPU's FMA contraction rounds the
//    dot (~1000 rad) differently, and × 43758 turns a 1e-4 difference into a different value ⇒ every cell its own flat
//    square. Now an INTEGER hash (pcg3d, Jarzynski & Olano 2020, "Hash Functions for GPU Rendering", JCGT 9(3)): exact.
//  · value noise (blocky by construction, its contours bend along the grid) → GRADIENT noise with a quintic fade, 3
//    octaves, domain-warped (Quilez, "domain warping") so the front is ragged like a real burn line, not a grid.
//  · every mesh drew the field in its OWN local frame (a part offset or scaled differently ⇒ the pattern jumps at the
//    seam): now everything is in the PROP's frame (to_prop_* = mesh → prop, set by fire_fx), heights normalised to the
//    prop's own box (box_y), so faces and parts of one prop share ONE continuous 3-D char field.
// Looks (real scorch, e.g. pyrolysis on wood: black char → dark brown → a tan scorch halo that fades into the material):
// the char core, a feathered brown SCORCH HALO ahead of the front (what stays as burn marks after a douse), a glowing rim +
// sparse embers only while it burns.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
instance uniform float char_amt = 0.0;     // 0 = untouched … 1 = charred all over (fire_fx: 1 − fuel)
instance uniform float ember_amt = 0.0;    // 0 … 1 glow (burning: grows with the char; out/doused: 0)
instance uniform vec4 to_prop_x = vec4(1.0, 0.0, 0.0, 0.0);   // mesh-local → prop frame, row 0 (xyz) + origin.x (w)
instance uniform vec4 to_prop_y = vec4(0.0, 1.0, 0.0, 0.0);
instance uniform vec4 to_prop_z = vec4(0.0, 0.0, 1.0, 0.0);
instance uniform vec4 box_y = vec4(-0.3, 0.6, 0.0, 0.0);      // the prop's box: x = bottom y, y = height (m), z = noise offset
varying vec3 pp;

uvec3 pcg3d(uvec3 v) {
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	return v;
}
vec3 grad(vec3 c) {   // a pseudo-random gradient for an integer lattice corner (exact: the same corner ⇒ the same bits)
	uvec3 h = pcg3d(uvec3(ivec3(c) + ivec3(4096)));
	return vec3(h & uvec3(65535u)) * (2.0 / 65535.0) - 1.0;
}
float gnoise(vec3 x) {   // gradient noise, −1 … 1 (≈ ±0.7 in practice)
	vec3 i = floor(x); vec3 f = x - i;
	vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float n000 = dot(grad(i), f);
	float n100 = dot(grad(i + vec3(1.0, 0.0, 0.0)), f - vec3(1.0, 0.0, 0.0));
	float n010 = dot(grad(i + vec3(0.0, 1.0, 0.0)), f - vec3(0.0, 1.0, 0.0));
	float n110 = dot(grad(i + vec3(1.0, 1.0, 0.0)), f - vec3(1.0, 1.0, 0.0));
	float n001 = dot(grad(i + vec3(0.0, 0.0, 1.0)), f - vec3(0.0, 0.0, 1.0));
	float n101 = dot(grad(i + vec3(1.0, 0.0, 1.0)), f - vec3(1.0, 0.0, 1.0));
	float n011 = dot(grad(i + vec3(0.0, 1.0, 1.0)), f - vec3(0.0, 1.0, 1.0));
	float n111 = dot(grad(i + vec3(1.0, 1.0, 1.0)), f - vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y), mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y), u.z);
}
float fbm(vec3 x) {      // 0 … 1
	return clamp(0.5 + gnoise(x) * 0.55 + gnoise(x * 2.03 + 17.1) * 0.28 + gnoise(x * 4.11 - 9.3) * 0.14, 0.0, 1.0);
}
void vertex() {
	pp = vec3(dot(to_prop_x.xyz, VERTEX) + to_prop_x.w, dot(to_prop_y.xyz, VERTEX) + to_prop_y.w, dot(to_prop_z.xyz, VERTEX) + to_prop_z.w);
}
void fragment() {
	vec3 q = pp * 6.0 + vec3(box_y.z);                              // ~17 cm features …
	vec3 w = vec3(gnoise(q * 0.7 + 3.1), gnoise(q * 0.7 - 7.7), gnoise(q * 0.7 + 11.3));
	float n = fbm(q + w * 0.9);                                     // … domain-warped: a ragged, organic front
	float h = clamp((pp.y - box_y.x) / max(box_y.y, 0.01), 0.0, 1.0); // 0 at the prop's bottom (the heat side) … 1 at its top
	float field = (1.0 - h) * 0.55 + n * 0.45;                      // high = chars early
	float t = 1.0 - char_amt;
	float core = smoothstep(t - 0.025, t + 0.035, field);           // charred
	float halo = smoothstep(t - 0.16, t - 0.01, field) * step(0.001, char_amt);   // scorched ahead of the front (feathered)
	float rim = smoothstep(t - 0.012, t + 0.015, field) * (1.0 - smoothstep(t + 0.015, t + 0.06, field));
	float fine = fbm(pp * 38.0 + 13.0);
	float spot = smoothstep(0.72, 0.84, fine) * smoothstep(t + 0.06, t + 0.2, field);   // deep in the char only
	float pulse = 0.7 + 0.3 * sin(TIME * 1.3 + n * 9.0);
	float glow = clamp((rim * 0.8 + spot * 0.7 * pulse) * ember_amt, 0.0, 1.0);
	vec3 coal = mix(vec3(0.026, 0.022, 0.019), vec3(0.06, 0.052, 0.045), fine);         // charcoal, not flat black
	vec3 scorch = mix(vec3(0.30, 0.19, 0.10), vec3(0.11, 0.07, 0.045), halo);           // tan → dark brown toward the char
	vec3 col = mix(scorch, coal, core);
	ALBEDO = mix(col, mix(vec3(0.9, 0.12, 0.02), vec3(1.0, 0.42, 0.06), glow) * 1.3, glow);
	ALPHA = clamp(max(core * 0.97, halo * 0.6) + glow, 0.0, 1.0);
}

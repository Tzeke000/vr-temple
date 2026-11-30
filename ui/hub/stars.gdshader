shader_type canvas_item;
// DEMO BACKDROP (hubglass-1128): procedural deep-space stand-in until the real hub universe (research §4.6) exists.
// Cold nebula (fbm) + three parallax star layers with temperature colours. Pixel-sized stars, no post glow.
uniform float drift = 6.0;   // px/s of the nearest layer
uniform float extras = 1.0;  // nebula + the distant spiral (the intro sets 0: stars only, its own galaxy is the hero)

// integer hash: exact at lattice points (a sin()-hash breaks at cell borders once the compiler reassociates the dot)
float h21(vec2 p) {
	uvec2 q = uvec2(ivec2(floor(p))) * uvec2(1597334673u, 3812015801u);
	return float((q.x ^ q.y) * 1597334673u) / 4294967295.0;
}
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float a = 0.5, s = 0.0;
	for (int i = 0; i < 6; i++) {   // rotated octaves: no axis-aligned blocks
		s += a * vnoise(p);
		p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p + 17.1;
		a *= 0.5;
	}
	return s;
}
vec3 stars(vec2 px, float cell, float density, float bright) {
	vec2 c = floor(px / cell);
	vec3 acc = vec3(0.0);
	for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec2 k = c + vec2(float(x), float(y));
		float r = h21(k);
		if (r > density) continue;
		vec2 pos = (k + vec2(h21(k + 31.0), h21(k + 57.0))) * cell;
		float m = pow(h21(k + 113.0), 6.0);                 // most stars faint, a few bright
		float d = length(px - pos);
		float core = exp(-d * d / (0.5 + 1.6 * m));
		vec3 col = mix(vec3(1.0, 0.82, 0.66), vec3(0.72, 0.82, 1.0), h21(k + 71.0));
		acc += col * core * bright * (0.15 + 2.2 * m);
	}
	return acc;
}

// a distant tilted spiral: warm core, cool arms (log spiral), slowly turning
vec3 galaxy(vec2 q, vec2 c, float t) {
	vec2 d = q - c;
	d = mat2(vec2(0.88, -0.47), vec2(0.47, 0.88)) * d;
	d.y *= 2.4;
	float r = length(d);
	float arms = 0.5 + 0.5 * sin(2.0 * atan(d.y, d.x) - log(r + 1e-3) * 5.5 + t);
	return vec3(0.55, 0.72, 1.0) * exp(-r * 13.0) * (0.25 + 0.9 * arms) * 0.7 + vec3(1.0, 0.86, 0.7) * exp(-r * r * 1100.0) * 1.3;
}

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 px = FRAGCOORD.xy;
	float t = TIME * drift;
	vec2 q = (px + vec2(t * 0.3, 0.0)) / res.y;
	vec3 col = vec3(0.020, 0.027, 0.043);
	if (extras > 0.0) {   // the fbm is most of this shader's cost (the intro runs with extras = 0)
		float n = fbm(q * 2.2 + vec2(0.0, 3.0));
		float wisps = smoothstep(0.45, 0.85, fbm(q * 3.4 + n * 1.3));
		float band = exp(-pow((UV.y - 0.62 + 0.25 * (UV.x - 0.5)) * 3.2, 2.0));   // a soft diagonal band
		vec3 e = vec3(0.05, 0.13, 0.24) * n * band * 1.4;
		e += vec3(0.07, 0.20, 0.27) * wisps * band * 0.9;
		e += vec3(0.20, 0.10, 0.06) * smoothstep(0.62, 0.9, fbm(q * 6.0 - 4.0)) * band * 0.35;   // faint warm dust
		col += (e + galaxy(px / res.y, vec2(0.685 * res.x / res.y, 0.36), TIME * 0.03)) * extras;
	}
	col += stars(px + vec2(t * 0.25, 0.0), 9.0, 0.10, 0.55);
	col += stars(px + vec2(t * 0.55, 0.0), 22.0, 0.22, 0.9);
	col += stars(px + vec2(t, 0.0), 61.0, 0.35, 1.4);
	col *= 1.0 - 0.45 * pow(length(UV - 0.5) * 1.25, 2.5);   // vignette
	col += (h21(FRAGCOORD.xy) - 0.5) / 255.0;   // dither: dark gradients band in 8 bit
	COLOR = vec4(col, 1.0);
}

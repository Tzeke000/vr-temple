shader_type canvas_item;
// One pass of a separable Gaussian (hubglass-1128). The output viewport is SMALLER than src along `dir`, so taps are
// spaced 2 src px apart with linear filtering: every src pixel is covered, so small bright stars don't flicker in/out.
uniform sampler2D src : filter_linear, repeat_disable;
uniform vec2 dir = vec2(1.0, 0.0);
uniform float sigma_px = 24.0;   // in src pixels

void fragment() {
	vec2 st = dir * 2.0 / vec2(textureSize(src, 0));
	int n = int(ceil(sigma_px * 1.25));   // 2.5 sigma each side at 2 px/tap
	float sum = 0.0;
	vec3 acc = vec3(0.0);
	for (int i = -n; i <= n; i++) {
		float x = float(i) * 2.0;
		float w = exp(-0.5 * x * x / (sigma_px * sigma_px));
		acc += texture(src, UV + st * float(i)).rgb * w;
		sum += w;
	}
	COLOR = vec4(acc / sum, 1.0);
}

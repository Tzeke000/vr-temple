shader_type canvas_item;
// FROSTED GLASS PANEL (hubglass-1128). Our own approximation of "liquid glass", not Apple's material.
// Draws a rounded rect of `size` px plus a `pad` px skirt for the shadow. Layers, back to front:
// tinted soft shadow · blurred backdrop (bent along the SDF normal near the edge = refraction) · tint + saturation ·
// rim light (a 1 px inner hairline, brighter facing the light) + fresnel edge glow · static grain (stops banding).
uniform sampler2D backdrop : filter_linear, repeat_disable;  // GlassBackdrop's blurred screen
uniform vec2 size = vec2(400.0, 300.0);
uniform float pad = 48.0;
uniform float radius = 28.0;
uniform vec4 tint : source_color = vec4(0.8, 0.88, 1.0, 0.07);
uniform vec4 shadow : source_color = vec4(0.0, 0.02, 0.06, 0.55);
uniform float refract_px = 18.0;
uniform float edge_band = 36.0;
uniform float saturation = 1.25;
uniform float rim = 0.55;
uniform float grain = 0.025;
uniform float hover = 0.0;       // 0..1, tweened by GlassPanel
uniform vec2 light_dir = vec2(-0.45, -0.89);

varying vec2 p;   // panel-local px

void vertex() { p = VERTEX; }

float sdf(vec2 q) {
	vec2 h = size * 0.5;
	vec2 d = abs(q - h) - h + radius;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
}

void fragment() {
	vec4 fade = COLOR;   // modulate (entrance fades)
	float d = sdf(p);
	float aa = max(fwidth(d), 0.5);
	vec2 n = normalize(vec2(sdf(p + vec2(1, 0)) - sdf(p - vec2(1, 0)), sdf(p + vec2(0, 1)) - sdf(p - vec2(0, 1))) + 1e-6);
	float inside = 1.0 - smoothstep(-aa, aa, d);
	// shadow: offset down, soft over the skirt
	float ds = sdf(p - vec2(0.0, pad * 0.25));
	float sh = shadow.a * pow(1.0 - clamp(ds / (pad * 0.75), 0.0, 1.0), 2.0);
	// glass
	float edge = 1.0 - clamp(-d / edge_band, 0.0, 1.0);     // 1 at the rim, 0 deep inside
	vec2 uv = SCREEN_UV - n * refract_px * edge * edge * SCREEN_PIXEL_SIZE;
	vec3 b = texture(backdrop, uv).rgb;
	float l = dot(b, vec3(0.2126, 0.7152, 0.0722));
	b = mix(vec3(l), b, saturation);
	vec3 c = mix(b, tint.rgb, tint.a + 0.04 * hover);
	float hair = 1.0 - smoothstep(0.0, 1.5, -d);
	float facing = 0.35 + 0.65 * max(dot(n, light_dir), 0.0);
	c += (hair * facing * rim + pow(edge, 3.0) * 0.05) * (1.0 + hover);
	c += (fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) * grain;
	COLOR = mix(vec4(shadow.rgb, sh), vec4(c, 1.0), inside) * fade;
}

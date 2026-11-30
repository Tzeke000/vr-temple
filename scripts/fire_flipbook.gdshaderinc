// FIRE-POWER FLIPBOOK PARTICLES (fire-1112 look pass, list: VR-241) — shared by fire_flipbook_add / _mix.
// Sheets: Unity Labs VFX flipbooks (CC0, Houdini sims) — assets/fx/fire_power/ASSETS.md.
// VR-SAFE BILLBOARD: every quad faces the MAIN camera (the head centre: MAIN_CAM_INV_VIEW_MATRIX is the SAME for both
// eyes), never each eye's own view — so both eyes see one quad at one place (no per-eye twist, no shimmer between eyes).
// upright = 1: turn about world UP only (tall flame tongues stay standing). Frames BLEND (no 16-fps stepping).
// near_fade: a quad thins out inside ~near_fade m of the head (your own palm flame never fills the view).
// ramp_amt: 1 = colour from a gradient by the sheet's brightness (the blue mega from the same orange sim).
uniform sampler2D sheet : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D ramp : source_color, filter_linear, repeat_disable;
uniform vec2 frames = vec2(8.0, 8.0);
uniform float upright = 0.0;
uniform float near_fade = 0.35;
uniform float ramp_amt = 0.0;
uniform float gain = 1.0;
varying float v_frame;
varying float v_fade;

void vertex() {
	vec3 cam_pos = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 right; vec3 up;
	if (upright > 0.5) {
		vec3 to_cam = cam_pos - centre; to_cam.y = 0.0;
		to_cam = length(to_cam) > 1e-4 ? normalize(to_cam) : vec3(0.0, 0.0, 1.0);
		up = vec3(0.0, 1.0, 0.0); right = normalize(cross(up, to_cam));
	} else {
		right = MAIN_CAM_INV_VIEW_MATRIX[0].xyz; up = MAIN_CAM_INV_VIEW_MATRIX[1].xyz;
	}
	float sc = length(MODEL_MATRIX[0].xyz);
	float a = upright > 0.5 ? 0.0 : INSTANCE_CUSTOM.x;
	vec2 v = VERTEX.xy * sc;
	v = vec2(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a));
	vec3 world = centre + right * v.x + up * v.y;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	float total = frames.x * frames.y;
	v_frame = clamp(INSTANCE_CUSTOM.z, 0.0, 1.0) * (total - 1.0);
	v_fade = smoothstep(0.08, near_fade, distance(world, cam_pos));
}

vec2 cell_uv(float f, vec2 uv) {
	return (vec2(mod(f, frames.x), floor(f / frames.x)) + uv) / frames;
}

vec4 sample_sheet(vec2 uv) {
	float f0 = floor(v_frame);
	float f1 = min(f0 + 1.0, frames.x * frames.y - 1.0);
	vec2 u = clamp(uv, vec2(0.004), vec2(0.996));
	vec4 c = mix(texture(sheet, cell_uv(f0, u)), texture(sheet, cell_uv(f1, u)), v_frame - f0);
	if (ramp_amt > 0.0) {
		float l = max(c.r, max(c.g, c.b));
		c.rgb = mix(c.rgb, texture(ramp, vec2(clamp(l, 0.0, 1.0), 0.5)).rgb * l, ramp_amt);
	}
	return c;
}

// RED DOT (rifle6b-1114, DK-49) — research/bonelab_bas_deep_2026-11-13.md §4.1/§4 "for LUMEN": the dot is not painted on the
// glass, it is drawn along the BORE DIRECTION: a fragment of the glass lights up when the ray from the eye through it points
// within dot_rad (radians) of the bore. So it sits on the far target wherever the eye is (parallax-free, like a real reflex
// sight focused at infinity), in BOTH eyes, with no extra render. The glass itself is a faint blue-green tint, round.
// world-anchored: no PATTERN here (fix8e-1123, DK-8E: zfight Z3 flagged the SONIC-1's DotGlass once guns8e put this glass on it) —
// w_pos only builds the EYE RAY and w_bore rides MODEL_MATRIX, so the dot is collimated along the bore and moves with the gun; the
// window is cut by UV — nothing slides across the glass (sight_reticle.gdshader's class; guard harness unit/zfight_z3_sight_unit.gd).
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform float dot_rad = 0.0015;
uniform vec4 dot_color : source_color = vec4(1.0, 0.08, 0.05, 1.0);
varying vec3 w_pos;
varying vec3 w_bore;
void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_bore = normalize((MODEL_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).xyz);   // the glass quad faces +Z: the bore is its −Z
}
void fragment() {
	vec2 c = UV - vec2(0.5);
	if (length(c) > 0.5) discard;                                       // a round window
	// (fix9cguns, Zeke VR 11-26 14:04 "no dot") THIS eye, not CAMERA_POSITION_WORLD: in stereo that is the CENTRE camera (Godot 4.7
	// forward_mobile: inv_view_matrix[3]) — the dot was drawn for an eye 3 cm off the one looking, i.e. off the small glass (scope_lens did this)
	vec3 ray = normalize(w_pos - (INV_VIEW_MATRIX * vec4(EYE_OFFSET, 1.0)).xyz);
	float a = acos(clamp(dot(ray, w_bore), -1.0, 1.0));
	float d = 1.0 - smoothstep(dot_rad * 0.6, dot_rad, a);
	ALBEDO = mix(vec3(0.55, 0.75, 0.72), dot_color.rgb * 3.0, d);
	ALPHA = mix(0.10, 1.0, d);
}

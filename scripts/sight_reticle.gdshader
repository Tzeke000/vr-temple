// GUN SIGHT RETICLE (s7b-1116, list 7B) — red_dot.gdshader's method (rifle6b-1114, research/bonelab_bas_deep_2026-11-13.md §4.1) for the
// rail sights (gun_sight.gd): the reticle is not painted on the glass, it is drawn along the AIM direction (`aim`, in the glass's model
// frame — the sight's zero, set once on mount): a fragment lights where the ray from the eye through it points within dot_rad of aim
// (or, holo, within ring_w of ring_rad off it). So it sits on the far target wherever the eye is (at infinity, parallax-free), in
// both eyes, with no extra render — and only where you look THROUGH the glass (the quad clips it). One acos + a few smoothsteps.
// world-anchored: no PATTERN here — w_pos only builds the eye ray, and the aim rides MODEL_MATRIX, so the dot is fixed to the
// sight at infinity and moves with the gun; nothing slides across the glass (zfight Z3 flagged it 11-18, a false positive).
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec3 aim = vec3(0.0, 0.0, -1.0);
uniform bool rect = false;           // a rectangular window (the holographic sight) — else round (an ellipse in the quad)
uniform bool holo = false;           // a ring + a centre dot
uniform float dot_rad = 0.0008;
uniform float ring_rad = 0.0099;
uniform float ring_w = 0.0003;
uniform vec4 dot_color : source_color = vec4(1.0, 0.08, 0.05, 1.0);
varying vec3 w_pos;
varying vec3 w_aim;
void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_aim = normalize((MODEL_MATRIX * vec4(aim, 0.0)).xyz);
}
void fragment() {
	vec2 c = UV - vec2(0.5);
	if (!rect && length(c) > 0.5) discard;
	// (fix9cguns, Zeke VR 11-26 14:04 "no dot") THIS eye, not CAMERA_POSITION_WORLD: in stereo that is the CENTRE camera (Godot 4.7
	// forward_mobile: inv_view_matrix[3]) — the dot was drawn for an eye 3 cm off the one looking, i.e. off the small glass (scope_lens did this)
	vec3 ray = normalize(w_pos - (INV_VIEW_MATRIX * vec4(EYE_OFFSET, 1.0)).xyz);
	float a = acos(clamp(dot(ray, w_aim), -1.0, 1.0));
	float d = 1.0 - smoothstep(dot_rad * 0.6, dot_rad, a);
	if (holo) d = max(d, 1.0 - smoothstep(ring_w * 0.5, ring_w, abs(a - ring_rad)));
	ALBEDO = mix(vec3(0.55, 0.72, 0.75), dot_color.rgb * 3.0, d);
	ALPHA = mix(0.08, 1.0, d);
}

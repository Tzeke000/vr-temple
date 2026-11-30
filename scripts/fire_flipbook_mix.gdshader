shader_type spatial;
// alpha-blended flipbook (a burst's fire → smoke): see fire_flipbook.gdshaderinc
render_mode skip_vertex_transform, unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://scripts/fire_flipbook.gdshaderinc"
void fragment() {
	vec4 c = sample_sheet(UV);
	ALBEDO = c.rgb * COLOR.rgb * gain;
	ALPHA = clamp(c.a * COLOR.a * v_fade, 0.0, 1.0);
}

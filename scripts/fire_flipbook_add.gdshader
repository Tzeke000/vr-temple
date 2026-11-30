shader_type spatial;
// additive flipbook (fire): see fire_flipbook.gdshaderinc
render_mode skip_vertex_transform, unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://scripts/fire_flipbook.gdshaderinc"
void fragment() {
	vec4 c = sample_sheet(UV);
	ALBEDO = c.rgb * COLOR.rgb * gain;
	ALPHA = clamp(COLOR.a * v_fade, 0.0, 1.0);
}

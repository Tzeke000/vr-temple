// (u7a-ui-1115) the relic potion flask's mesh, split by height: keep_above = false draws the GLASS (+ straps/brass) below
// cut_y, keep_above = true draws only the CORK above it (potion.gd: the same mesh twice). Back faces culled + a depth
// pre-pass: the old two-sided alpha-blended material drew its inside faces in no fixed order against the liquid.
shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back;

uniform sampler2D albedo_tex : source_color, hint_default_white;
uniform sampler2D normal_tex : hint_normal;
uniform sampler2D orm_tex : hint_default_white;
uniform float cut_y = 0.172;
uniform bool keep_above = false;

varying float model_y;

void vertex() {
	model_y = VERTEX.y;
}

void fragment() {
	if (keep_above ? model_y < cut_y : model_y > cut_y) discard;
	vec4 a = texture(albedo_tex, UV);
	ALBEDO = a.rgb;
	vec4 orm = texture(orm_tex, UV);
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	// the cork + straps are opaque texels (alpha 1), the glass 0.5 (build_potion_flask.py): keep that, never fully clear
	ALPHA = keep_above ? 1.0 : clamp(a.a, 0.35, 1.0);
}

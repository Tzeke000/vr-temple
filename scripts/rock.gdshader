shader_type spatial;
// (7A look pass, lk7a-look-1116, list: 7A) THE EARTHBENDING ROCK — Zeke 11-16 01:0x: "the earth rocks look better — they look
// more like rocks". Every earth cast (disc, ball, pillar, cube, wall, launch, surf disc, break pieces, dash chunks) uses this.
//  · REAL SCANS (CC0, Poly Haven): Rock Face 03 (albedo + GL normal + packed AO/Rough/Metal) at ~1 m, Rock 05 albedo as a
//    LARGE-SCALE (3.7 m) variation layer so a 10 m view never shows the same tile twice in a row (textures/rock_earth*/SOURCE.md).
//  · OBJECT-SPACE TRIPLANAR (box projection): the casts are procedural primitives with no good UVs — a planar UV stretched
//    on the chipped facets. Object space (not world) so the stone STICKS to a flying/rolling rock instead of swimming over it.
//    The meshes are built at true size (never scaled), so 1 object unit = 1 m. Weights ^4: sharp seams, little blur.
//  · NORMAL MAP done triplanar ("whiteout" blend) in object space, then into view space — the facets' flat normals + the scan's
//    cracks. Roughness + AO from the packed ARM map.
//  · VERTEX COLOUR (earth_casts.chipped writes it): R = how deep that point was chipped IN (cavity: darker, rougher),
//    G = a per-rock tint seed (no two rocks the same colour), B = 0..1 height in the rock (1 everywhere = no soil band;
//    vertex colours are 8-bit unorm, so no negative sentinel). Soil = the
//    damp dark earth a rock tore out of the ground with it (bottom ~22 % of pillars/walls/cubes/discs).
// COST (VR, Mobile renderer, 3060): opaque, 12 texture samples (3 maps × 3 planes + 1 map × 3 planes), all 1K BC-compressed
// with mipmaps (~2.7 MB VRAM total), no screen/depth texture, no transparency ⇒ no foveation/MSAA interaction. A few dozen
// rocks + pieces on screen at most (earth caps).
render_mode blend_mix, cull_back, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_arm : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform float tile_m = 0.9;              // one scan tile = this many metres
uniform float macro_m = 3.7;             // the variation layer's tile (an odd ratio to tile_m: no visible beat)
uniform float macro_mix = 0.35;          // how much of the second scan shows through, at most
uniform vec3 tint = vec3(0.88, 0.85, 0.80);   // a touch greyer/darker than the scan: rock, not sandstone
uniform float normal_strength = 1.25;
uniform float cavity_dark = 0.45;        // a fully chipped-in point is this much darker
uniform vec3 soil_color : source_color = vec3(0.16, 0.115, 0.08);
uniform float soil_band = 0.22;          // the bottom fraction of a grounded rock that is dirt-stained

varying vec3 o_pos;
varying vec3 o_nrm;

void vertex() {
	o_pos = VERTEX;
	o_nrm = NORMAL;
}

vec3 tri_w(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	return w / max(w.x + w.y + w.z, 1e-4);
}

// a macro, not a function: Godot refuses one sampler2D parameter fed samplers with different hints (colour vs data)
#define TRI(t, p, w) (texture(t, (p).zy) * (w).x + texture(t, (p).xz) * (w).y + texture(t, (p).xy) * (w).z)

// whiteout-blended triplanar normal (object space) — Ben Golus' "Normal Mapping for a Triplanar Shader"
vec3 tri_n(vec3 p, vec3 n, vec3 w) {
	vec3 tx = texture(rock_normal, p.zy).xyz * 2.0 - 1.0;
	vec3 ty = texture(rock_normal, p.xz).xyz * 2.0 - 1.0;
	vec3 tz = texture(rock_normal, p.xy).xyz * 2.0 - 1.0;
	tx.xy *= normal_strength; ty.xy *= normal_strength; tz.xy *= normal_strength;
	tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	return normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
}

void fragment() {
	vec3 n = normalize(o_nrm);
	vec3 w = tri_w(n);
	vec3 p = o_pos / tile_m;
	vec3 alb = TRI(rock_albedo, p, w).rgb;
	vec3 arm = TRI(rock_arm, p, w).rgb;
	vec3 mac = TRI(macro_albedo, (o_pos / macro_m + vec3(0.37, 0.11, 0.73)), w).rgb;
	// the macro layer: its own luminance decides where it shows (patchy, not a flat 35 % fade)
	float ml = dot(mac, vec3(0.333));
	float mk = macro_mix * smoothstep(0.25, 0.6, ml);
	alb = mix(alb, mac * (dot(alb, vec3(0.333)) / max(ml, 0.05)) * 0.5 + mac * 0.5, mk);
	float cav = clamp(COLOR.r, 0.0, 1.0);
	float seed = COLOR.g;
	vec3 rock_tint = tint * mix(vec3(0.92, 0.95, 1.0), vec3(1.08, 1.0, 0.9), seed);   // grey-cool … warm-brown per rock
	alb *= rock_tint * (1.0 - cavity_dark * cav * cav);
	float soil = 1.0 - smoothstep(soil_band * 0.4, soil_band, COLOR.b);
	alb = mix(alb, soil_color * (0.8 + 0.4 * dot(alb, vec3(0.333))), soil * 0.85);
	ALBEDO = alb;
	ROUGHNESS = clamp(arm.g * 1.05 + cav * 0.08 + soil * 0.1, 0.35, 1.0);
	METALLIC = 0.0;
	SPECULAR = 0.4;
	AO = arm.r * (1.0 - 0.35 * cav);
	AO_LIGHT_AFFECT = 0.6;
	vec3 nb = tri_n(p, n, w);
	NORMAL = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(nb, 0.0))).xyz);
}

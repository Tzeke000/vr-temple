shader_type spatial;
// (lk7a look pass 11-16, list: 7A) ICE — icicles (held + thrown), ice balls, ICE PILLARS. Zeke 6C: pillars "look like
// cylinders", 7A_plan §4 "look like ice"; 11-16 brief: "ice with frost + internal cracks".
//  · DEPTH TINT: looking through more ice = deeper blue-green (view-facing centre), the thin silhouette = pale + bright.
//  · FROST: the CC0 ambientCG Ice002 scan (textures/ice: its albedo luminance = where frost sits, its GL normal = the
//    surface relief), object-space triplanar so it sticks to a flying icicle; frost is white, matte and more opaque; more frost
//    toward the grazing rim (rime collects on edges).
//  · INTERNAL CRACKS: a Voronoi crack network sampled a few cm INSIDE the ice along the view ray (one parallax layer) — the
//    cracks shift against the surface as you move your head, so they read as INSIDE, not painted on. Plus tiny bubbles.
//  · Two-sided (the icicle's hand-built winding is lit outward either way): back faces = the far inner wall, dimmer.
// COST (VR, Mobile, 3060): transparent, 6 texture samples (2 maps × 3 planes, 1K) + a 3×3 Voronoi; no screen/depth texture,
// so it never breaks foveation. Ice objects are few (≤ 2 held, a handful in flight, pillars capped by ice_streams).
render_mode blend_mix, cull_disabled, depth_draw_opaque, specular_schlick_ggx;

uniform sampler2D ice_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D ice_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float tile_m = 0.45;
uniform vec3 deep_color : source_color = vec3(0.10, 0.36, 0.52);
uniform vec3 shallow_color : source_color = vec3(0.70, 0.88, 0.98);
uniform float base_alpha = 0.62;
uniform float frost_amount = 0.55;
uniform float crack_depth_m = 0.035;     // how far inside the crack layer sits
uniform float crack_cell_m = 0.09;       // crack cell size

varying vec3 o_pos;
varying vec3 o_nrm;
varying vec3 o_cam;

void vertex() {
	o_pos = VERTEX;
	o_nrm = NORMAL;
	o_cam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453);
}

// distance to the nearest Voronoi EDGE (0 on a crack)
float voronoi_edge(vec2 x) {
	vec2 n = floor(x); vec2 f = fract(x);
	vec2 mg; vec2 mr; float md = 8.0;
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		vec2 g = vec2(float(i), float(j)); vec2 o = hash2(n + g); vec2 r = g + o - f;
		float d = dot(r, r);
		if (d < md) { md = d; mr = r; mg = g; }
	}
	md = 8.0;
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		vec2 g = mg + vec2(float(i), float(j)); vec2 o = hash2(n + g); vec2 r = g + o - f;
		if (dot(mr - r, mr - r) > 1e-5) md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
	}
	return md;
}

void fragment() {
	vec3 n = normalize(o_nrm);
	vec3 w = pow(abs(n), vec3(4.0)); w /= max(w.x + w.y + w.z, 1e-4);
	vec3 p = o_pos / tile_m;
	vec3 frost_tex = texture(ice_albedo, p.zy).rgb * w.x + texture(ice_albedo, p.xz).rgb * w.y + texture(ice_albedo, p.xy).rgb * w.z;
	// whiteout triplanar normal (object space) → view space
	vec3 tx = texture(ice_normal, p.zy).xyz * 2.0 - 1.0; vec3 ty = texture(ice_normal, p.xz).xyz * 2.0 - 1.0; vec3 tz = texture(ice_normal, p.xy).xyz * 2.0 - 1.0;
	tx = vec3(tx.xy * 0.6 + n.zy, abs(tx.z) * n.x); ty = vec3(ty.xy * 0.6 + n.xz, abs(ty.z) * n.y); tz = vec3(tz.xy * 0.6 + n.xy, abs(tz.z) * n.z);
	vec3 nb = normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
	vec3 nv = normalize((VIEW_MATRIX * (MODEL_MATRIX * vec4(nb, 0.0))).xyz);
	if (!FRONT_FACING) nv = -nv;
	NORMAL = nv;
	float ndv = clamp(dot(nv, VIEW), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	// the crack layer: step INTO the ice along the view ray, project on the dominant plane
	vec3 vdir = normalize(o_pos - o_cam);
	vec3 ip = o_pos + vdir * crack_depth_m;
	vec2 cuv = (w.x > w.y && w.x > w.z) ? ip.zy : ((w.y > w.z) ? ip.xz : ip.xy);
	float edge = voronoi_edge(cuv / crack_cell_m);
	float crack = (1.0 - smoothstep(0.0, 0.06, edge)) * 0.85;
	float bub = smoothstep(0.92, 0.97, hash2(floor(cuv / 0.012)).x) * 0.5;
	float frost = clamp(smoothstep(0.42, 0.78, dot(frost_tex, vec3(0.333))) * frost_amount + fres * 0.45, 0.0, 1.0);
	float thick = smoothstep(0.1, 1.0, ndv);
	vec3 body = mix(shallow_color, deep_color, thick * 0.85);
	vec3 col = body + vec3(0.85, 0.95, 1.0) * (crack + bub) * (0.6 + 0.4 * thick);
	col = mix(col, vec3(0.93, 0.97, 1.0), frost);
	float back = FRONT_FACING ? 1.0 : 0.55;
	ALBEDO = col * back;
	ALPHA = clamp((base_alpha + frost * 0.35 + crack * 0.2 + fres * 0.3) * (FRONT_FACING ? 1.0 : 0.6), 0.0, 0.97);
	ROUGHNESS = mix(0.06, 0.65, frost);
	SPECULAR = 0.7;
	EMISSION = deep_color * 0.12 * thick + vec3(0.3, 0.45, 0.6) * crack * 0.08;
}

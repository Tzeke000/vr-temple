// SCOPE LENS (rifle6b-1114, DK-49) — research/bonelab_bas_deep_2026-11-13.md §4.2 (BONELAB ScopeManager), our own shader:
//  · `view` = the scope camera's picture (a SubViewport rendered only when someone looks through, every 2nd frame);
//  · REPROJECTION: between renders the scope keeps moving, so each lens pixel's view direction (in the scope's frame NOW) is
//    turned by `delta` (= inverse(basis at render) × basis now) into the frame the picture was taken in, and sampled there —
//    a scope-sized timewarp: a half-rate scope still tracks the hand smoothly;
//  · RETICLE drawn here (second focal plane: same size at any zoom): thin crosshair + a small centre gap.
// ── 7A (h7a-hands-1115, Zeke 22:32 "don't know what's going on with the scope"; research/7a_hands_climb_scope_rea_2026-11-15.md §4)
//  · PER EYE: each eye (EYE_OFFSET = this view's eye in view space; 0 on a flat screen) computes its OWN eye box. The old CPU
//    `shadow` came from the HEAD CENTRE (between the eyes, ~3.2 cm off a real eye) and was shared by both eyes ⇒ the right eye on
//    the axis saw a BLACK disc and only "shifting the eye left" (head centre onto the axis) cleared it.
//  · INFINITE PARALLAX (BONELAB's "Scope Infinite Parallax" idea, our maths): a lens pixel shows the world along the eye's OWN ray
//    through it (apparent angle ÷ zoom), so an off-axis eye sees the picture slide (and the reticle stays on the target) and the
//    tube's rim close in — like a real scope — instead of a black curtain.
//  · eye box: clear up to BOX_CLEAR off the axis, black by BOX_BLACK; depth window relief ± RELIEF_TOL (then fades over RELIEF_TOL).
//  · `live` false ⇒ DIM TINTED GLASS with a sky-ish fresnel sheen, never a black hole (Zeke 22:34 "a black disc").
//  · per_eye false ⇒ the old path (CPU `shadow`, lens-UV sampling) — an A/B switch for the headset.
// world-anchored: no PATTERN here (fix8e-1123, DK-8E) — v_world / the eye are re-expressed in the LENS's own frame (lc, ax/ay/az
// from MODEL_MATRIX) before use, so the picture + reticle ride the scope; nothing world-fixed slides across the glass (zfight Z3's
// text match would flag it on a moving gun; guard harness unit/zfight_z3_sight_unit.gd).
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform sampler2D view : source_color, filter_linear;
uniform mat3 delta = mat3(1.0);
uniform float fov_tan = 0.29;
uniform float shadow = 1.0;
uniform bool live = false;
uniform bool per_eye = true;
uniform float app_tan = 0.2;       // tan(half the lens's apparent angle at the design relief) = lens radius ÷ relief
uniform float relief = 0.08;       // m, eye relief (eye → eyepiece)
uniform float box_clear = 0.008;   // m off the axis: still fully clear (≈ a real 3.5× scope's exit pupil radius)
uniform float box_black = 0.020;   // m off the axis: fully dark
uniform float relief_tol = 0.04;   // m, depth forgiveness around `relief`
uniform bool dominant_only = false;// true ⇒ only the DOMINANT eye's view shows the picture (Settings ▸ Comfort ▸ Dominant eye)
uniform int dominant_view = 1;     // 0 = left eye view, 1 = right
varying vec3 v_world;
void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
// the eye box shadow (0 clear … 1 dark) for an eye at `e` in the LENS frame (x, y across, z = back toward the eye)
float eye_shadow(vec3 e) {
	if (e.z <= 0.0) return 1.0;
	float off = length(e.xy);
	float s_off = clamp((off - box_clear) / max(box_black - box_clear, 1e-4), 0.0, 1.0);
	float s_dep = clamp((abs(e.z - relief) - relief_tol) / max(relief_tol, 1e-4), 0.0, 1.0);
	return max(s_off, s_dep);
}
vec3 reticle(vec3 col, vec2 c) {
	float lw = 0.004;                                             // the reticle: crosshair with a centre gap + thicker outer posts
	float gap = 0.03;
	float cross = (abs(c.x) < lw && abs(c.y) > gap) || (abs(c.y) < lw && abs(c.x) > gap) ? 1.0 : 0.0;
	float post = (abs(c.x) < lw * 3.0 && c.y > 0.25) || (abs(c.y) < lw * 3.0 && abs(c.x) > 0.25) ? 1.0 : 0.0;
	return mix(col, vec3(0.0), max(cross, post));
}
void fragment() {
	vec2 c = UV - vec2(0.5);
	float r = length(c);
	if (r > 0.5) discard;
	// the lens frame in the world (scale-free: the gun may be scaled)
	vec3 lc = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 ax = normalize(MODEL_MATRIX[0].xyz);
	vec3 ay = normalize(MODEL_MATRIX[1].xyz);
	vec3 az = normalize(MODEL_MATRIX[2].xyz);                       // the quad faces +Z = back toward the shooter's eye
	vec3 eye_w = (INV_VIEW_MATRIX * vec4(EYE_OFFSET, 1.0)).xyz;     // THIS view's eye (multiview: per eye; flat: the camera)
	vec3 er = eye_w - lc;
	vec3 e = vec3(dot(er, ax), dot(er, ay), dot(er, az));
	bool show = live && (!dominant_only || VIEW_INDEX == dominant_view);
	if (!show) {
		// dim tinted glass: a cool dark tint + a fresnel sheen toward the rim and at grazing angles (never a black hole)
		vec3 vd = normalize(er);
		float fres = pow(1.0 - clamp(abs(dot(vd, az)), 0.0, 1.0), 3.0);
		vec3 glass = vec3(0.06, 0.09, 0.12) + vec3(0.18, 0.24, 0.30) * (fres * 0.8 + smoothstep(0.30, 0.5, r) * 0.25);
		ALBEDO = glass;
		ROUGHNESS = 0.1;
	} else if (!per_eye) {
		vec2 ndc = vec2(c.x, -c.y) * 2.0;                              // −1..1 across the lens
		vec3 d = normalize(vec3(ndc * fov_tan, -1.0));                // the lens pixel's view direction, scope frame now
		vec3 d0 = delta * d;                                          // … in the frame the picture was taken in
		vec2 uv = vec2(d0.x / -d0.z, -d0.y / -d0.z) / (2.0 * fov_tan) + vec2(0.5);
		vec3 col = (d0.z < 0.0 && uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0) ? texture(view, uv).rgb : vec3(0.0);
		col = reticle(col, c);
		float edge = mix(0.5, 0.0, clamp(shadow, 0.0, 1.0));          // eye relief: the clear disc shrinks as the eye leaves the box
		col *= 1.0 - smoothstep(edge - 0.08, edge, r);
		ALBEDO = col;
	} else {
		// the eye's ray through THIS lens pixel, in the lens frame (−z = out through the scope)
		vec3 fr = v_world - lc;
		vec3 f = vec3(dot(fr, ax), dot(fr, ay), dot(fr, az));
		vec3 ray = f - e;
		float rz = min(ray.z, -1e-4);
		vec2 ta = ray.xy / -rz;                                       // the ray's apparent tangent at the eye
		vec2 ci = ta / (2.0 * app_tan);                               // … as an image coordinate (−0.5..0.5 = the lens's field)
		vec3 d = normalize(vec3(ci * 2.0 * fov_tan, -1.0));           // the world direction it shows (apparent ÷ zoom), scope frame now
		vec3 d0 = delta * d;
		vec2 uv = vec2(d0.x / -d0.z, -d0.y / -d0.z) / (2.0 * fov_tan) + vec2(0.5);
		vec3 col = (d0.z < 0.0 && uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0) ? texture(view, uv).rgb : vec3(0.0);
		col = reticle(col, vec2(ci.x, -ci.y));                        // reticle in IMAGE space: it stays on the target as the eye moves
		col *= 1.0 - smoothstep(0.44, 0.5, length(ci));               // the field stop (the tube's rim) at the edge of the image
		float sh = eye_shadow(e);
		float edge = mix(0.5, 0.0, sh);                               // this eye's shadow closes in from the rim
		col *= 1.0 - smoothstep(edge - 0.08, edge, r);
		ALBEDO = col;
	}
}

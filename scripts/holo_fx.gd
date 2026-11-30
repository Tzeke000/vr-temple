extends RefCounted
## HOLOGRAMS v2 — THE ONE HOLOGRAM LOOK for 3-D things (holo2-1107, Zeke 11-07 13:3x): floating text, ring glyphs, the
## kiosk's panel + buttons, the waving ad person. (holo_board.gd keeps its own box shader — the same rules, see there.)
##
## The look (research/hologram_billboards_2026-11-07.md):
##   · FRESNEL RIM — the edges turned away from you glow brightest (the strongest "hologram" cue)
##   · ADDITIVE light (default) or see-through mix — light, never a solid panel; unshaded (night + tonemapper can't kill it)
##   · SCAN LINES IN OBJECT SPACE — on the mesh's own local height, never SCREEN_UV / FRAGCOORD: screen-space lines differ per
##     eye and shimmer in a headset. They're glued to the thing, so both eyes see the same line on the same spot.
##   · a RARE, SMALL GLITCH — random per object (its seed), ~once every 8–15 s for ~0.15 s: the mesh slices sideways in
##     stepped bands by ≤ GLITCH_MAX m (comfort: no big vertex jumps in stereo) + a tiny RGB split ONLY while it glitches
##   · a slight flicker; brighter by night (`city_lights`)
## Cost: one Shader for everything (materials differ only in uniforms), no textures, no shadows, no depth write.
const GLITCH_MAX := 0.02          ## m — the biggest sideways slice during a glitch (a 2 cm hop: visible, never a lurch)

static var _shader: Shader
static var _shader_mix: Shader
static var _variants := {}        ## (adfix-1107) the single-sided (cull_back) / fog-free variants, by "additive|single|nofog"
static var _cache := {}

## a hologram material. `additive` = pure light (default); false = see-through mix (reads over bright daylight sky too).
## `scan` = scan lines per metre of the object's own height; `rim` = fresnel strength; `seed` = this object's glitch timing.
## (adfix-1107) `day_body` = extra face-on glow BY DAY only (× (1 − city_lights)): a hologram that must read against the bright
## day sky gets a denser core at noon and stays a ghost at night; `single` = drawn from its front only (cull_back: flat words
## that must not show mirrored from behind — the ad draws a second, turned copy for its back); `nofog` = the depth haze
## doesn't swallow it (fog_disabled: a lit sign punches through daytime haze — the rooftop ad from 100+ m)
static func material(tint: Color, additive := true, seed := 0.0, scan := 14.0, rim := 1.6, body := 0.22, day_body := 0.0, single := false, nofog := false) -> ShaderMaterial:
	var key := "%s|%s|%.3f|%.1f|%.2f|%.2f|%.2f|%s|%s" % [tint.to_html(), additive, seed, scan, rim, body, day_body, single, nofog]
	if _cache.has(key): return _cache[key]
	var m := ShaderMaterial.new(); m.shader = shader(additive, single, nofog)
	m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	m.set_shader_parameter("seed", seed)
	m.set_shader_parameter("scan_density", scan)
	m.set_shader_parameter("rim_gain", rim)
	m.set_shader_parameter("body", body)
	m.set_shader_parameter("day_body", day_body)
	m.render_priority = 2
	_cache[key] = m
	return m

static func shader(additive := true, single := false, nofog := false) -> Shader:
	if single or nofog:
		var vk := "%s|%s|%s" % [additive, single, nofog]
		if not _variants.has(vk):
			var code := CODE.replace("BLEND_MODE", "blend_add" if additive else "blend_mix")
			if single: code = code.replace("cull_disabled", "cull_back")
			if nofog: code = code.replace("shadows_disabled;", "shadows_disabled, fog_disabled;")
			var sh := Shader.new(); sh.code = code; _variants[vk] = sh
		return _variants[vk]
	if additive:
		if _shader == null: _shader = Shader.new(); _shader.code = CODE.replace("BLEND_MODE", "blend_add")
		return _shader
	if _shader_mix == null: _shader_mix = Shader.new(); _shader_mix.code = CODE.replace("BLEND_MODE", "blend_mix")
	return _shader_mix

## the glitch the shader draws, on the CPU (tests + anything that wants to sync to it): 1 while object `seed` glitches at `t`
static func glitching(t: float, seed: float) -> bool:
	return _h21(Vector2(floor(t / 0.15), seed * 97.0 + 3.0)) > 0.988

static func _h21(p: Vector2) -> float:
	var v := sin(p.dot(Vector2(12.9898, 78.233))) * 43758.5453
	return v - floor(v)

## every MeshInstance3D under `root` drawn as a hologram (the waving ad person, the kiosk's glyphs); no shadows
static func apply(root: Node, m: Material) -> int:
	var n := 0
	for mi in root.find_children("*", "GeometryInstance3D", true, false):
		if mi is Label3D: continue
		(mi as GeometryInstance3D).material_override = m
		(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n += 1
	if root is GeometryInstance3D and not (root is Label3D):
		(root as GeometryInstance3D).material_override = m; n += 1
	return n

const CODE := """
shader_type spatial;
render_mode unshaded, BLEND_MODE, cull_disabled, depth_draw_never, shadows_disabled;
global uniform float city_lights;                 // 0 noon … 1 night (daynight.gd)
uniform vec3 tint = vec3(0.3, 0.9, 1.0);
uniform float seed = 0.0;
uniform float scan_density = 14.0;                // lines per metre of the OBJECT's own height (object space)
uniform float rim_gain = 1.6;
uniform float body = 0.22;                        // the face-on glow (the rim adds on top)
uniform float day_body = 0.0;                     // (adfix-1107) extra face-on glow by day only: reads against a bright sky
uniform float fade = 1.0;
const float GLITCH_MAX = 0.02;
varying float oy;                                 // object-space height in metres (scan lines ride on it)
varying float gl;                                 // 1 while this object glitches
varying float band;
float h21(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void vertex() {
	float sy = length(MODEL_MATRIX[1].xyz);
	oy = VERTEX.y * sy;
	gl = step(0.988, h21(vec2(floor(TIME / 0.15), seed * 97.0 + 3.0)));
	// stepped displacement: 10 cm bands slide sideways by a random ≤ GLITCH_MAX (object space, so both eyes agree)
	band = floor(oy * 10.0);
	float sx = max(length(MODEL_MATRIX[0].xyz), 0.0001);
	VERTEX.x += gl * (h21(vec2(band, floor(TIME / 0.15) + seed)) - 0.5) * 2.0 * GLITCH_MAX / sx;
}
void fragment() {
	float fres = pow(1.0 - clamp(abs(dot(normalize(NORMAL), VIEW)), 0.0, 1.0), 2.2);
	float scan = 0.7 + 0.3 * sin(oy * scan_density * 6.2831 - TIME * 2.5);
	float sweep = 1.0 - smoothstep(0.0, 0.08, abs(fract(oy * 0.25 - TIME * 0.18 + seed) - 0.5));
	float flick = 0.93 + 0.07 * sin(TIME * 29.0 + seed * 40.0) * sin(TIME * 6.0 + seed * 7.0);
	vec3 c = tint;
	// the tiny RGB split — ONLY while it glitches: alternate bands lean red / blue
	c += gl * vec3(0.25, -0.1, -0.25) * (mod(band, 2.0) * 2.0 - 1.0);
	float bright = mix(1.1, 1.8, city_lights);
	float e = (body + day_body * (1.0 - city_lights) + fres * rim_gain + sweep * 0.35) * scan * flick * bright * fade;
	ALBEDO = max(c, vec3(0.0)) * e;
	ALPHA = clamp(e * 0.85, 0.0, 1.0);
}
"""

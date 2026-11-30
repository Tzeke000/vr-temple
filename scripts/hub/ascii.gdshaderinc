// Full-colour glyph art for the hub intro (Deploy 10A step 1, hub_research_9d §1.2 + Zeke's answers 2/3: full colour,
// block/Braille-style glyphs over strict letters). Put it on any CanvasItem that draws an image/video (TextureRect,
// VideoStreamPlayer). Glyphs are DRAWN here, not read from a font: each cell is a 2x4 sub-grid (= one Braille char ⣿ or
// one Unicode-16 octant block), so there is no font or atlas to license.
// Per cell: dots/blocks on where the sub-cell is brighter than an ordered-dither threshold (tone = dot count, shape =
// local contrast, Harri's "contrast enhancement"), two tones (ink = the cell colour lifted, paper = the cell colour
// darkened), and an edge line (─ │ ╱ ╲, Acerola's edge glyphs) where neighbouring cells differ strongly.
// Body shared by ascii.gdshader (a texture) and ascii_screen.gdshader (whatever is drawn behind: video). Cell averages come from MIPMAPS: give still textures mipmaps (video textures have none: they then point-sample).

uniform float cell_px : hint_range(2.0, 32.0) = 8.0;    // cell width in screen px; height is 2x (a text cell)
uniform int glyph_set : hint_range(0, 1) = 0;           // 0 = Braille dots, 1 = octant blocks
uniform float contrast = 2.5;                           // local contrast gain inside a cell (shape vs flat tone)
uniform float edge_threshold = 0.25;                    // neighbour-cell luma step that draws an edge glyph (0 = no edges)
uniform float ink_sat = 1.3;                            // ink saturation x this
uniform float paper = 0.25;                             // cell background = cell colour x this
uniform vec2 fx_center = vec2(0.5);                     // intro: screen uv the reveal/flip waves start from
uniform float reveal = 9.0;                             // intro boot: cells within this many screen heights are on
uniform float real_mix = 0.0;                           // intro flip: 0 glyphs .. 1 every cell shows the real image

const float BAYER[8] = float[](0.0, 4.0, 6.0, 2.0, 1.0, 5.0, 7.0, 3.0);  // 2x4 dispersed order, row-major

// the uv of screen point p (needs dux/duy = uv per screen px in scope)
#define UV_AT(p) (SRC_UV + ((p).x - FRAGCOORD.x) * dux + ((p).y - FRAGCOORD.y) * duy)

float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

void fragment() {
	vec2 cell = vec2(cell_px, cell_px * 2.0);
	vec2 c0 = floor(FRAGCOORD.xy / cell) * cell;              // cell origin, screen px
	vec2 dux = dFdx(SRC_UV), duy = dFdy(SRC_UV);                       // uv per screen px (axis-aligned rects)
	float tpp = length(dux / SRC_PX);              // texels per screen px
	float lod_sub = log2(max(cell_px * 0.5 * tpp, 1.0));       // a sub-cell is (cell_px/2)^2 px
	float lod_cell = lod_sub + 1.0;                            // a half cell is cell_px^2 px

	vec2 mid = c0 + cell * 0.5;
	vec3 col = 0.5 * (SRC(UV_AT(mid - vec2(0.0, cell_px * 0.5)), lod_cell).rgb
		+ SRC(UV_AT(mid + vec2(0.0, cell_px * 0.5)), lod_cell).rgb);
	float m = luma(col);
	vec3 bg = col * paper;
	// tone-true ink: ~m*8 of the 8 sub-cells light up, each covering `area` (dot ~0.5, block ~0.88), so pick the ink that
	// makes the cell's average = the source colour (a fixed gain left Braille grey: its dots cover half the paper)
	float cov = max(m, 0.125) * (glyph_set == 0 ? 0.5 : 0.88);
	// avg = col*(paper*(1-cov) + k*cov) = col  =>  k; one gain keeps the hue, the max-channel cap keeps it when it saturates
	vec3 ink = col * (1.0 - paper * (1.0 - cov)) / cov;
	ink = mix(vec3(luma(ink)), ink, ink_sat);
	ink /= max(1.0, max(ink.r, max(ink.g, ink.b)));
	vec2 f = (FRAGCOORD.xy - c0) / cell;                       // 0..1 inside the cell
	vec2 p = (f - 0.5) * cell;                                 // px from the cell centre

	// edge glyph: luma step to the neighbour cells, line drawn ALONG the edge, snapped to 45 degrees
	float lx = luma(SRC(UV_AT(mid + vec2(cell.x, 0.0)), lod_cell).rgb)
		- luma(SRC(UV_AT(mid - vec2(cell.x, 0.0)), lod_cell).rgb);
	float ly = luma(SRC(UV_AT(mid + vec2(0.0, cell.y)), lod_cell).rgb)
		- luma(SRC(UV_AT(mid - vec2(0.0, cell.y)), lod_cell).rgb);
	if (edge_threshold > 0.0 && length(vec2(lx, ly)) > edge_threshold) {
		float a = round(atan(ly, lx) / (PI * 0.25)) * (PI * 0.25);   // gradient direction = the line's normal
		float d = abs(dot(p, vec2(cos(a), sin(a))));
		COLOR.rgb = mix(bg, ink, 1.0 - smoothstep(0.08, 0.16, d / cell_px));
	} else {
		vec2 s = min(floor(f * vec2(2.0, 4.0)), vec2(1.0, 3.0));   // this pixel's sub-cell
		vec2 sc = c0 + (s + 0.5) * cell_px * 0.5;
		float ls = luma(SRC(UV_AT(sc), lod_sub).rgb);
		bool on = m + (ls - m) * contrast > (BAYER[int(s.y * 2.0 + s.x)] + 0.5) / 8.0;
		vec2 q = (FRAGCOORD.xy - sc) / (cell_px * 0.5);             // -0.5..0.5 inside the sub-cell
		float shape = glyph_set == 0 ? 1.0 - smoothstep(0.36, 0.44, length(q))   // a Braille dot
			: 1.0 - smoothstep(0.44, 0.5, max(abs(q.x), abs(q.y)));             // an octant block (hairline gap)
		COLOR.rgb = mix(bg, ink, on ? shape : 0.0);
	}
	// intro waves, per CELL (a sparkle, never a full-frame flash): ragged boot reveal, then the flip to the real image
	vec2 r = (mid * SCREEN_PIXEL_SIZE - fx_center) / vec2(SCREEN_PIXEL_SIZE.x / SCREEN_PIXEL_SIZE.y, 1.0);
	float h = fract(sin(dot(c0, vec2(12.9898, 78.233))) * 43758.5453), d = length(r);
	COLOR = vec4(d < reveal - 0.15 * h ? COLOR.rgb : vec3(0.0), 1.0);
	if (real_mix > d * 0.6 + h * 0.4) COLOR.rgb = SRC(SRC_UV, 0.0).rgb;
}

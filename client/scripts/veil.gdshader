shader_type canvas_item;
// the Play page's centre veil (hub9d_look hub_glass.py: exp falloff, 620×300 px at 1080p, ≈59 % ink) so the title reads over the core
void fragment() {
	vec2 d = (UV - vec2(0.5, 0.5185)) * vec2(1920.0 / 620.0, 1080.0 / 300.0);
	COLOR = vec4(0.016, 0.024, 0.063, 0.59 * exp(-dot(d, d)));
}

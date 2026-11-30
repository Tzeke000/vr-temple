shader_type canvas_item;
// the LUMEN card art: darkened top + a long fade into ink at the bottom (hub_glass.py card fade)
void fragment() {
	float f = clamp(max(1.0 - UV.y / 0.45, (UV.y - 0.35) / 0.45), 0.0, 1.0);
	f = clamp(pow(f, 1.2) * 0.92 + 0.12, 0.0, 0.97);
	COLOR = vec4(mix(texture(TEXTURE, UV).rgb, vec3(0.024, 0.031, 0.07), f), 1.0);
}

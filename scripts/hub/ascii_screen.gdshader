shader_type canvas_item;
// Glyph art of whatever is drawn BEHIND this rect (hubintro-1128: the intro's eye video). Video frames have no mipmaps;
// the screen copy does (filter_linear_mipmap makes Godot build a blurred mip chain), so cell averages stay stable = the
// video pre-blur pass, with no extra viewport.
uniform sampler2D scr : hint_screen_texture, filter_linear_mipmap;
#define SRC(uv, lod) textureLod(scr, uv, lod)
#define SRC_UV SCREEN_UV
#define SRC_PX SCREEN_PIXEL_SIZE
#include "res://scripts/hub/ascii.gdshaderinc"

shader_type canvas_item;
// Glyph art of this item's own texture (stills with mipmaps). Video: ascii_screen.gdshader.
#define SRC(uv, lod) textureLod(TEXTURE, uv, lod)
#define SRC_UV UV
#define SRC_PX TEXTURE_PIXEL_SIZE
#include "res://scripts/hub/ascii.gdshaderinc"

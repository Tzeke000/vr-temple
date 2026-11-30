# The #191 Client's own mark (Zeke 11-29: "the client needs its own icon so it's not confused with" LUMEN's diamond).
# A dark-glass tile (the hub's INK) with a tilted orbit ring (ACCENT) and "191" in the hub's Unbounded face: a different
# SHAPE (filled square vs LUMEN's floating diamond) so the two never read alike, even at 16 px.
#   python3 -I brand/icons/client_icon.py      (from the project root) -> client/art/client.ico + client/art/tray.png
from PIL import Image, ImageDraw, ImageFilter, ImageFont
S = 1024
im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
tile = Image.new("L", (S, S), 0); ImageDraw.Draw(tile).rounded_rectangle((40, 40, S - 40, S - 40), 220, fill=255)
bg = Image.new("RGBA", (S, S))
for y in range(S):   # deep space: ink at the top, a faint violet-blue at the bottom
    t = y / S; ImageDraw.Draw(bg).line((0, y, S, y), fill=(int(4 + 30 * t), int(6 + 18 * t), int(15 + 60 * t), 255))
im.paste(bg, mask=tile)
ring = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(ring).ellipse((110, 330, S - 110, S - 330), outline=(150, 205, 255, 255), width=34)
ring = ring.rotate(-22, Image.BICUBIC)
glow = ring.filter(ImageFilter.GaussianBlur(28))
ring_m = Image.new("RGBA", (S, S), (0, 0, 0, 0)); ring_m.alpha_composite(glow); ring_m.alpha_composite(ring)
im.alpha_composite(Image.composite(ring_m, Image.new("RGBA", (S, S), (0, 0, 0, 0)), tile))
d = ImageDraw.Draw(im)
f = ImageFont.truetype("ui/hub/fonts/unbounded.ttf", 360); f.set_variation_by_axes([800]) if hasattr(f, "set_variation_by_axes") else None
d.text((S / 2, S / 2 + 10), "191", font=f, fill=(236, 240, 248, 255), anchor="mm", stroke_width=10, stroke_fill=(4, 6, 15, 255))
d.rounded_rectangle((40, 40, S - 40, S - 40), 220, outline=(150, 205, 255, 150), width=14)
im.resize((256, 256), Image.LANCZOS).save("client/art/tray.png")
im.resize((256, 256), Image.LANCZOS).save("client/art/client.ico", sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])

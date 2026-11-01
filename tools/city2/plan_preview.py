"""top-down plan of a city2 district JSON (osm_district.py output) → PNG: roadway dark, sidewalk blocks light, buildings
by height (blue low → red tall), lane marks white/yellow.   python3 -I plan_preview.py DISTRICT.json OUT.png [px=900]"""
import json, sys
from PIL import Image, ImageDraw
d = json.load(open(sys.argv[1])); px = int(sys.argv[3]) if len(sys.argv) > 3 else 900
S = d["size"]; k = px / (S + 20)
def P(x, z): return ((x + S / 2 + 10) * k, (z + S / 2 + 10) * k)
im = Image.new("RGB", (px, px), (40, 40, 44)); dr = ImageDraw.Draw(im)
for b in d["blocks"]:
    t = b["tris"]
    for i in range(0, len(t), 6): dr.polygon([P(t[i], t[i + 1]), P(t[i + 2], t[i + 3]), P(t[i + 4], t[i + 5])], fill=(150, 148, 140))
for m in d["marks"]:
    x, z, dx, dz, L, w, c = m
    a = P(x - dx * L / 2, z - dz * L / 2); b2 = P(x + dx * L / 2, z + dz * L / 2)
    dr.line([a, b2], fill=(240, 200, 40) if c else (235, 235, 235), width=max(1, int(w * k)))
hm = max(b["h"] for b in d["buildings"])
for b in sorted(d["buildings"], key=lambda b: b["h"]):
    f = min(1.0, b["h"] / 200.0)
    col = (int(60 + 190 * f), int(110 - 60 * f), int(200 - 170 * f))
    dr.polygon([P(*p) for p in b["p"]], fill=col, outline=(20, 20, 20))
im.save(sys.argv[2]); print(sys.argv[2], im.size)

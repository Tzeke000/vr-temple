"""subway_signs.py — (subway-1105) the Row Line's SIGN ATLAS + GRIME sheet, drawn here (ours: CC0), so every station's
mosaic name tablets, name signs, column plates, direction + exit signs are ONE texture → one draw per station cell
(they were Label3D: one draw EACH, and their text didn't read). NYC look per research/nyc_subway_realism_2026-11-05.md:
mosaic tesserae tablets with a border, black panels with white Helvetica-style lettering (Liberation Sans Bold, metric
twin of Helvetica/Arial — SIL OFL) + a thin white rule along the top, round coloured line bullets.
  python3 tools/city2/subway_signs.py      → textures/subway/signs_atlas.png + data/subway/signs_atlas.json
                                            + textures/subway/grime.png (RGBA: leak streaks | gum + dirt spots)
Grime alpha comes from ambientCG Leaking003 + ChewingGum001 (CC0) opacity maps (downloads/subway1105)."""
import json
import os
import random
import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
P = os.path.normpath(os.path.join(HERE, "..", ".."))
DL = os.environ.get("SUBWAY_DL", "/data/projects/vr_iris/downloads/subway1105")
BOLD = "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf"
DJ = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
W, ROW = 2048, 512
# per station: tablet text, sign name, bullets [(letter, colour)], plate, the two directions' heads, system colours
LINE = {"mta": [("B", "#FF6319"), ("D", "#FF6319"), ("F", "#FF6319"), ("M", "#FF6319")],
        "cta": [("Blue", "#00A1DE")], "rta": [("Red", "#E21836")], "toei": [("E", "#CE045B")]}
TABLET = {"midtown_nyc": "42 ST", "loop_chicago": "MONROE", "dubai_downtown": "BURJ KHALIFA", "shinjuku_tokyo": "TOCHŌMAE"}
NAME = {"midtown_nyc": "42 St–Bryant Park", "loop_chicago": "Monroe", "dubai_downtown": "Burj Khalifa / Dubai Mall",
        "shinjuku_tokyo": "Tochōmae"}
SHORT = {"midtown_nyc": "42 St", "loop_chicago": "Monroe", "dubai_downtown": "Burj Khalifa", "shinjuku_tokyo": "Tochōmae"}
# mosaic colours: field, letters, inner border, outer border
MOSAIC = {"mta": ("#ECE6D6", "#1E1A17", "#9A2A1E", "#4A2A1A"), "cta": ("#E8ECEF", "#0E2A4A", "#2A6FB8", "#183B66"),
          "rta": ("#EDE4D2", "#3A2A14", "#C2953F", "#6B4A1E"), "toei": ("#F2F2F2", "#1A1A1A", "#CE045B", "#6A0A34")}


def font(sz, f=BOLD): return ImageFont.truetype(f, sz)


def fit(d, text, box_w, box_h, f=BOLD):
    sz = box_h
    while sz > 8:
        ft = font(sz, f); w = d.textlength(text, font=ft)
        if w <= box_w: return ft
        sz -= 2
    return font(8, f)


def jit(hexc, rnd, a=14):
    c = Image.new("RGB", (1, 1), hexc).getpixel((0, 0))
    k = rnd.randint(-a, a)
    return tuple(max(0, min(255, v + k + rnd.randint(-4, 4))) for v in c)


def mosaic(img, x0, y0, w, h, text, style, rnd):
    """tesserae (8 px, 1 px dark grout): a 2-tessera inner border + 1 outer + a checker ring, letters in the field"""
    field, ink, b1, b2 = MOSAIC[style]
    T = 8; nx, ny = w // T, h // T
    m = Image.new("L", (nx, ny), 0); md = ImageDraw.Draw(m)
    ft = fit(md, text, nx - 12, ny - 10)
    tw = md.textlength(text, font=ft); bb = md.textbbox((0, 0), text, font=ft)
    md.text(((nx - tw) / 2, (ny - (bb[3] - bb[1])) / 2 - bb[1]), text, font=ft, fill=255)
    d = ImageDraw.Draw(img)
    d.rectangle([x0, y0, x0 + w - 1, y0 + h - 1], fill=(70, 66, 60))
    for j in range(ny):
        for i in range(nx):
            e = min(i, j, nx - 1 - i, ny - 1 - j)
            if e == 0: c = b2
            elif e <= 2: c = b1
            elif e == 3: c = b2 if (i + j) % 2 == 0 else field
            else: c = ink if m.getpixel((i, j)) > 110 else field
            d.rectangle([x0 + i * T, y0 + j * T, x0 + i * T + T - 2, y0 + j * T + T - 2], fill=jit(c, rnd))


def panel(img, x0, y0, w, h, text, bullets=(), arrow="", rule=True, sub=""):
    """MTA-style: black panel, a thin white rule along the top, white Helvetica-style text, round line bullets"""
    d = ImageDraw.Draw(img)
    d.rectangle([x0, y0, x0 + w - 1, y0 + h - 1], fill=(14, 14, 14))
    if rule: d.rectangle([x0 + 6, y0 + 7, x0 + w - 7, y0 + 9], fill=(235, 235, 235))
    x = x0 + 22; cy = y0 + h * 0.56; r = h * 0.27
    if arrow:
        ft = font(int(h * 0.62), DJ); d.text((x, cy), arrow, font=ft, fill=(240, 240, 240), anchor="lm"); x += h * 0.75
    hs = max(1, int(h * 0.42))
    ft = fit(d, text, w - (x - x0) - len(bullets) * (2.3 * r) - 30, hs)
    d.text((x, cy), text, font=ft, fill=(242, 242, 242), anchor="lm")
    x += d.textlength(text, font=ft) + r * 1.2
    if sub:
        fs = font(int(h * 0.22)); d.text((x, cy + h * 0.06), sub, font=fs, fill=(200, 200, 200), anchor="lm")
        x += d.textlength(sub, font=fs) + r
    for b, col in bullets:
        if len(b) == 1:
            d.ellipse([x, cy - r, x + 2 * r, cy + r], fill=col)
            d.text((x + r, cy + 1), b, font=font(int(r * 1.45)), fill=(255, 255, 255), anchor="mm"); x += 2.3 * r
        else:
            bw = d.textlength(b, font=font(int(r * 1.1))) + r * 1.2
            d.rounded_rectangle([x, cy - r, x + bw, cy + r], radius=r * 0.5, fill=col)
            d.text((x + bw / 2, cy + 1), b, font=font(int(r * 1.1)), fill=(255, 255, 255), anchor="mm"); x += bw + r * 0.3


def main():
    rows = json.load(open(os.path.join(P, "data/subway/row_line.json")))["stations"]
    order = sorted(rows, key=lambda s: s["x"] + {"loop_chicago": -2000, "dubai_downtown": -1000, "midtown_nyc": 0,
                                                 "shinjuku_tokyo": 1000}[s["city"]])   # west → east, as subway.gd sorts
    img = Image.new("RGB", (W, ROW * len(rows)), (20, 20, 20))
    meta = {"size": [W, ROW * len(rows)], "stations": {}}
    rnd = random.Random(42)
    for k, st in enumerate(rows):
        c = st["city"]; sty = st["style"]; y = k * ROW; bl = LINE[sty]
        i = [o["city"] for o in order].index(c)
        west = SHORT[order[0]["city"]] if i > 0 else ""; east = SHORT[order[-1]["city"]] if i < len(order) - 1 else ""
        R = {"tablet": [0, y, 1024, 256], "name": [0, y + 256, 1024, 128], "dir_w": [0, y + 384, 1024, 128],
             "plate": [1024, y, 512, 128], "exit": [1024, y + 128, 512, 128], "dir_e": [1024, y + 256, 1024, 128],
             "lift": [1536, y, 512, 128], "trains": [1536, y + 128, 512, 128]}
        mosaic(img, *R["tablet"], TABLET[c], sty, rnd)
        panel(img, *R["name"], NAME[c], bl)
        panel(img, *R["dir_w"], ("Row Line  to " + west) if west else "Last stop", arrow="↑" if west else "")
        panel(img, *R["dir_e"], ("Row Line  to " + east) if east else "Last stop", arrow="↑" if east else "")
        panel(img, *R["plate"], SHORT[c], rule=False)
        panel(img, *R["exit"], "Exit  Street", arrow="↑")
        panel(img, *R["lift"], "Elevator", arrow="↑", sub="street")
        panel(img, *R["trains"], "To Trains", arrow="↓")
        meta["stations"][c] = {kk: [v[0] / W, v[1] / (ROW * len(rows)), v[2] / W, v[3] / (ROW * len(rows))] for kk, v in R.items()}
    img.save(os.path.join(P, "textures/subway/signs_atlas.png"), optimize=True)
    json.dump(meta, open(os.path.join(P, "data/subway/signs_atlas.json"), "w"), indent=1)
    # GRIME: left half = a leak streak (Leaking003 opacity), right half = gum spots + floor dirt (ChewingGum001 opacity)
    g = Image.new("RGBA", (1024, 512), (0, 0, 0, 0))
    leak = Image.open(os.path.join(DL, "Leaking003/Leaking003_1K-JPG_Opacity.jpg")).convert("L").resize((512, 512))
    leakc = Image.open(os.path.join(DL, "Leaking003/Leaking003_1K-JPG_Color.jpg")).convert("RGB").resize((512, 512))
    leak = leak.point(lambda v: int(v * 0.85))
    lc = Image.new("RGB", (512, 512), (52, 44, 34)); lc = Image.blend(lc, leakc, 0.35)
    g.paste(Image.merge("RGBA", (*lc.split(), leak)), (0, 0))
    gum = Image.open(os.path.join(DL, "ChewingGum001/ChewingGum001_1K-JPG_Opacity.jpg")).convert("L").resize((512, 512))
    dirt = Image.effect_noise((512, 512), 60).filter(ImageFilter.GaussianBlur(18)).point(lambda v: max(0, (v - 120) * 2))
    a = Image.eval(Image.merge("RGB", (gum, dirt, dirt)).split()[0], lambda v: v)
    a = Image.fromarray(__import__("numpy").maximum(__import__("numpy").array(gum) * 0.8, __import__("numpy").array(dirt) * 0.55).astype("uint8"))
    g.paste(Image.merge("RGBA", (Image.new("L", (512, 512), 40), Image.new("L", (512, 512), 36), Image.new("L", (512, 512), 32), a)), (512, 0))
    g.save(os.path.join(P, "textures/subway/grime.png"), optimize=True)
    print("atlas", img.size, "stations", list(meta["stations"]))


if __name__ == "__main__":
    sys.exit(main())

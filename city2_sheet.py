"""contact sheet of a city2shots.sh run: every <vantage>.png (or old_*.png) → one JPEG ≤ 900 px wide, labelled.
   python3 -I city2_sheet.py DIR OUT.jpg [_old]"""
import glob, json, os, sys
from PIL import Image, ImageDraw
d, out = sys.argv[1], sys.argv[2]; old = len(sys.argv) > 3 and sys.argv[3] == "_old"
fs = sorted(f for f in glob.glob(os.path.join(d, "*.png")) if os.path.basename(f).startswith("old_") == old and not os.path.basename(f).startswith("plan"))
perf = {}
pj = os.path.join(d, "perf_old.json" if old else "perf.json")
if os.path.exists(pj): perf = json.load(open(pj))
if not fs: sys.exit("no stills")
W = 445; H = 250; cols = 2; rows = (len(fs) + cols - 1) // cols
sheet = Image.new("RGB", (cols * W + (cols - 1) * 4, rows * (H + 4)), (20, 20, 20)); dr = ImageDraw.Draw(sheet)
for i, f in enumerate(fs):
    im = Image.open(f).convert("RGB").resize((W, H), Image.LANCZOS)
    x, y = (i % cols) * (W + 4), (i // cols) * (H + 4); sheet.paste(im, (x, y))
    nm = os.path.basename(f)[:-4].replace("old_", ""); p = perf.get(nm, {})
    lab = nm + ("  %d draws  %dk tris  gpu %.1f ms" % (p["draws"], p["prims"] // 1000, p["gpu_med"]) if p else "")
    dr.rectangle([x, y, x + 8 + 6 * len(lab), y + 14], fill=(0, 0, 0)); dr.text((x + 4, y + 2), lab, fill=(255, 255, 255))
sheet.save(out, quality=88); print(out, sheet.size)

#!/usr/bin/env python3
"""eyestats.py DIR — for each iris_eye*.png: how blown-out is my eye? (the eye sits centred, ~1 m, fov 32)
   clip%  = pixels with every channel ≥ 250 (pure white) · sat% = any channel ≥ 254 (a channel blown)
   in the BALL (r ≤ 0.70 of half-height) and in the IRIS/front (r ≤ 0.30); detail = luminance std-dev in the iris
   (a flat glow ≈ low). Also writes DIR/small/*.jpg (≤ 450 px) for looking."""
import sys, os, json
import numpy as np
from PIL import Image
d = sys.argv[1]; os.makedirs(os.path.join(d, "small"), exist_ok=True)
out = {}
for f in sorted(os.listdir(d)):
    if not (f.startswith("iris_eye") and f.endswith(".png")): continue
    im = Image.open(os.path.join(d, f)).convert("RGB"); a = np.asarray(im).astype(np.int32)
    h, w, _ = a.shape; cy, cx = h / 2, w / 2
    yy, xx = np.mgrid[0:h, 0:w]; r = np.hypot(yy - cy, xx - cx) / (h / 2)
    lum = 0.2126 * a[..., 0] + 0.7152 * a[..., 1] + 0.0722 * a[..., 2]
    row = {}
    for name, m in (("ball", r <= 0.70), ("iris", r <= 0.30)):
        px = a[m]
        row[name + "_clip_pct"] = round(100.0 * np.mean(np.all(px >= 250, axis=1)), 2)
        row[name + "_sat_pct"] = round(100.0 * np.mean(np.any(px >= 254, axis=1)), 2)
        row[name + "_mean_lum"] = round(float(np.mean(lum[m])), 1)
    row["iris_detail_std"] = round(float(np.std(lum[r <= 0.30])), 1)
    out[f[:-4]] = row
    im.thumbnail((450, 450)); im.save(os.path.join(d, "small", f[:-4] + ".jpg"), quality=85)
json.dump(out, open(os.path.join(d, "eyestats.json"), "w"), indent=1)
for k, v in out.items(): print(k, v)

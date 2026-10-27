#!/usr/bin/env python3
"""How well do a model's collision pieces fit what you SEE? (Zeke 10-26: "the collider should be the exact same shape").
Only EXPOSED surface counts (a point a ray from outside can reach — a candle sealed inside a lantern's glass isn't touchable).
  coverage : exposed points with a piece within 5 mm (the thing is solid where it's drawn)
  fat      : exposed points where the AIR side 8 mm out (the side the outside ray came from) is inside a piece
  tools_venv/bin/python tools/eval_hulls.py /tmp/dec [model_dirs…]"""
import json, os, sys
import numpy as np, trimesh
from scipy.spatial import Delaunay

root = sys.argv[1]; only = set(sys.argv[2:])
proj = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
rng = np.random.default_rng(26)
dirs = np.array([[x, y, z] for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) != (0, 0, 0)], float)
dirs /= np.linalg.norm(dirs, axis=1)[:, None]
for d in sorted(os.listdir(root)):
    if only and d not in only: continue
    ix = json.load(open(os.path.join(root, d, "index.json")))
    hj = json.load(open(os.path.join(proj, ix["glb"].replace("res://", "")) + ".hulls.json"))
    for fn, mpath in ix["meshes"].items():
        m = trimesh.load(os.path.join(root, d, fn), force="mesh", process=True)
        hulls = [np.array(h).reshape(-1, 3) for h in hj["meshes"].get(mpath, {}).get("hulls", [])]
        tri = [Delaunay(h) for h in hulls if len(h) >= 4]
        def inside(p, tol=0.0):
            return any(t.find_simplex(p) >= 0 for t in tri)
        pts, fi = trimesh.sample.sample_surface(m, 600, seed=26)
        R = max(m.extents) * 2 + 0.5
        cov = fat = exp = 0
        for p in pts:
            # exposed: a ray from outside along some direction reaches p first
            o = p[None, :] - dirs * R
            loc, ri, _ = m.ray.intersects_location(o, dirs, multiple_hits=False)
            air = None
            for k in range(len(ri)):
                if np.linalg.norm(loc[k] - p) < 0.002: air = -dirs[ri[k]]; break
            if air is None: continue
            exp += 1
            near = any(t.find_simplex(p + off) >= 0 for t in tri for off in (np.zeros(3), air * -0.004, air * 0.004))
            cov += near
            fat += inside(p + air * 0.008)
        print("[eval] %-16s %-22s pieces %3d  exposed %3d/600  coverage %.3f  fat %.3f" % (d, mpath[:22], len(hulls), exp, cov / max(exp, 1), fat / max(exp, 1)), flush=True)

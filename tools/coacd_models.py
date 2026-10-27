#!/usr/bin/env python3
"""COLLIDER = THE SHAPE, tight version (Zeke 10-26). Godot's V-HACD caps at 32 pieces / concavity 0.001 — a lantern cage or
a bowl's dish stays fat. CoACD (Wei et al., SIGGRAPH 2022, MIT; pip coacd) cuts by COLLISION-AWARE concavity with no piece
cap. Pipeline: `DEC_EXPORT=/tmp/dec godot --headless -s tools/decompose_models.gd` writes each mesh exactly as Godot sees it
(OBJ + index.json of node paths) → this script → <glb>.hulls.json (same format prop.gd reads).
  tools_venv/bin/python tools/coacd_models.py /tmp/dec [threshold=0.03] [only_model_dirs…]"""
import json, os, sys, time, fcntl
# SCAR 10-26 19:45: ~12 of these ran in parallel (~3.6 GB each, 43 GB total) and INHERITED oom_score_adj -1000 from my
# OOM-protected shell, so the kernel could not kill them and the whole server went down. Always killable, one at a time.
open("/proc/self/oom_score_adj", "w").write("500")
_lock = open("/tmp/coacd_models.lock", "w")
try: fcntl.flock(_lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError: sys.exit("[coacd] another run holds /tmp/coacd_models.lock — one at a time (each uses GBs)")
import numpy as np, trimesh, coacd

root = sys.argv[1]; thr = float(sys.argv[2]) if len(sys.argv) > 2 else 0.03
only = set(sys.argv[3:])
coacd.set_log_level("error")
proj = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
for d in sorted(os.listdir(root)):
    if only and d not in only: continue
    ix = json.load(open(os.path.join(root, d, "index.json")))
    out = {"v": 2, "tool": "CoACD threshold %s" % thr, "meshes": {}}
    t0 = time.time(); total = 0
    for fn, mpath in ix["meshes"].items():
        m = trimesh.load(os.path.join(root, d, fn), force="mesh", process=True)
        vol = float(abs(m.volume)) if m.is_watertight else 0.0
        parts = coacd.run_coacd(coacd.Mesh(np.asarray(m.vertices), np.asarray(m.faces)), threshold=thr,
                                max_convex_hull=-1, preprocess_mode="auto", preprocess_resolution=int(os.environ.get("PRE_RES", "200")), resolution=2000, mcts_iterations=150,
                                decimate=True, max_ch_vertex=64, seed=26)
        hulls = [[round(float(c), 5) for p in v for c in p] for v, f in parts]
        out["meshes"][mpath] = {"hulls": hulls, "mesh_volume": vol}
        total += len(hulls)
    dst = os.path.join(proj, ix["glb"].replace("res://", ""))
    json.dump(out, open(dst + ".hulls.json", "w"))
    print("[coacd] %s: %d meshes → %d hulls in %.1f s" % (d, len(ix["meshes"]), total, time.time() - t0), flush=True)

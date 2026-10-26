#!/usr/bin/env python3
"""xr_shots.py OUTDIR [tag] — stills of MY avatar (outside camera) in a few arm poses, in VR against the sim.
Run once per IK variant (IRIS_ARM_IK=old for the previous chain), then contact-sheet them (xr_sheet.py)."""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR  # noqa: E402
import xr_ik  # noqa: E402  (pose helpers)

out = os.path.abspath(sys.argv[1])
tag = sys.argv[2] if len(sys.argv) > 2 else "new"
os.makedirs(out, exist_ok=True)
POSES = {   # name: (right pos, right ops, left pos, left ops) — positions relative to the shoulder grid in xr_ik
    "relaxed": ("chest", [], "chest", []),
    "palm_up_down": ("reach_fwd", [((0, 0, 1), -80)], "chest", [((0, 0, 1), 80)]),
    "overhead_across": ("overhead", [], "across", []),
    "low_holster": ("holster", [((1, 0, 0), 45)], "low_side", [((0, 0, 1), 80)]),
}
xr = XR(ctrl="touch", no_palm=True, secs=200)
R = xr.r
xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0 and s["left"].get("joints"), 60)
AV = os.environ.get("XR_AVATAR", "")
if AV:
    xr.cmd(cmd="set", section="profile", key="avatar", value=AV)
    time.sleep(4)
    xr.wait(lambda s: s["left"].get("joints"), 30)
VIEWS = [("front", [0.9, 1.45, -1.7], [0, 1.2, 0], 45), ("side", [-1.9, 1.35, -0.3], [0, 1.2, 0], 45)]
if os.environ.get("XR_CLOSE"):
    VIEWS = [("closeR", [0.85, 1.45, -0.85], [0.18, 1.25, -0.3], 42), ("closeL", [-0.85, 1.45, -0.85], [-0.18, 1.25, -0.3], 42)]
time.sleep(2.5)
for name, (rp, rops, lp, lops) in POSES.items():
    pr = xr_ik.POS[rp]
    pl = xr_ik.POS[lp]
    pr = (pr[0] + 0.01, pr[1], pr[2]); pl = (-pl[0], pl[1], pl[2])
    with R.edit():
        R.ctrl[1].pos = list(pr); R.ctrl[0].pos = list(pl)
        R.ctrl[1].rot = xr_ik.quat_for(1, rops, pr); R.ctrl[0].rot = xr_ik.quat_for(0, lops, pl)
    time.sleep(1.2)
    for view, at, look, fov in VIEWS:
        path = os.path.join(out, "%s_%s_%s.png" % (tag, name, view))
        n = len(xr.marks)
        xr.cmd(cmd="shot", path=path, at=at, look=look, fov=fov, size=[480, 600])
        xr.wait(lambda s: len(xr.marks) > n, 20)
        print("shot", path, os.path.exists(path), flush=True)
xr.close()

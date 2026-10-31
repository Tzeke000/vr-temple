#!/usr/bin/env python3
"""xr_ripplestill.py — STILLS of a hard splash by the WILL-IT-FLOAT tub's wall (10-31, Zeke 10-29 "the ripple rings go
THROUGH the container walls"; "drops stay balls and sink"). Informational (a human looks): /tmp/iris_ripple_[0-2].png at
0.15 / 0.45 / 0.9 s after the splash, from above the tub. The clip maths itself is unit/ripple_clip_unit.gd.
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402


def mark(xr, name, timeout=10, **kw):
    n = len(xr.marks)
    xr.cmd(**kw)
    t0 = time.time()
    while time.time() - t0 < timeout:
        xr.poll()
        ms = [x for x in xr.marks[n:] if x.get("name") == name]
        if ms:
            return ms[0]
        time.sleep(0.05)
    return None


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=120)
    if not check("Q0 rig up", xr.wait(lambda s: s["right"]["aim"] and s["t"] > 5.0, 60) is not None):
        xr.close(); return
    st = mark(xr, "node_pt", cmd="node_pt", node="WaterBar/Tub", local=[0.0, 0.05, 1.6])
    ctr = mark(xr, "node_pt", cmd="node_pt", node="WaterBar/Tub", local=[0.0, 0.05, 0.0])
    d = [ctr["at"][0] - st["at"][0], 0.0, ctr["at"][2] - st["at"][2]]
    xr.cmd(cmd="origin", pos=st["at"], yaw=math.atan2(-d[0], -d[2])); time.sleep(1.5)
    sp = mark(xr, "splash", cmd="splash", node="WaterBar/Tub", local=[0.47, 0.32, 0.0], speed=10.0, size=0.12)
    t0 = time.time()
    for i, at_s in enumerate((0.15, 0.45, 0.9)):
        time.sleep(max(0.0, at_s - (time.time() - t0)))
        mark(xr, "shot", timeout=15, cmd="shot", path="/tmp/iris_ripple_%d.png" % i, at=[0.0, 2.3, -0.4], look=[0.0, 0.3, -1.6], size=[640, 480])
    check("Q1 splash + 3 stills taken (/tmp/iris_ripple_[0-2].png — LOOK at them)", sp is not None and sp.get("ok"), str(sp))
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

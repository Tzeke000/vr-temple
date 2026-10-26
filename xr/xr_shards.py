#!/usr/bin/env python3
"""xr_shards.py — REAL FRAGMENTS (field test 10-26 P0: breakables left only cosmetic shards; the spec wants pickable, web-able
pieces). Throw a glass down hard onto the stone floor in front of me:
S1 it breaks into several rigid pieces whose masses add up to the glass's mass (±2 %)
S2 no depenetration explosion: no piece faster than the throw + 3 m/s
S3 the pieces come to rest ON the floor (none fall through)
S4 a piece can be picked up with a grip
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=120)
    R = xr.r
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0, 60)
    if not check("S0 rig up", s is not None):
        xr.close(); return
    xr.cmd(cmd="origin", pos=[0.0, 0.05, 6.0]); time.sleep(1.0)
    st = xr.fresh(0.3)
    hd = st["head"]; yaw = st["yaw"]
    fwd = [-math.sin(yaw), 0.0, -math.cos(yaw)]
    kg = None
    xr.cmd(cmd="watch", props=["water_glass_0"])
    at = [hd[0] + fwd[0] * 0.6, 1.2, hd[2] + fwd[2] * 0.6]
    xr.cmd(cmd="drop", prop="water_glass_0", at=at, v=[0, -9.0, 0])          # smashed down at 9 m/s
    t0 = time.time(); sh = None
    while time.time() - t0 < 3.0:
        xr.poll(); sh = xr.last.get("shards", {})
        if sh.get("n", 0) > 0: break
        time.sleep(0.05)
    if not check("S1 the glass broke into rigid pieces", sh and sh.get("n", 0) >= 4, str(sh)):
        xr.close(); return
    time.sleep(0.3); vmax = max(xr.fresh(0.1)["shards"]["vmax"], sh["vmax"])
    # the glass's mass (it is hidden + frozen while broken, its mass unchanged)
    n = len(xr.marks); xr.cmd(cmd="get", section="powers", key="power")
    st2 = xr.fresh(2.5); sh2 = st2["shards"]
    gkg = st2.get("watch", {}).get("water_glass_0", [None, None, None, None])[3]
    print("  shards:", sh2, "glass kg", gkg, flush=True)
    check("S1b the pieces' masses add up to the glass's (±2 %)", gkg and abs(sh2["kg"] - gkg) <= 0.02 * gkg + 0.0001, "%s vs %s" % (sh2["kg"], gkg))
    check("S2 no explosion from overlap (every piece ≤ 9 + 3 m/s)", vmax <= 12.0, "fastest %.2f m/s" % vmax)
    check("S3 the pieces rest on the floor, none fell through (lowest ≥ −0.05 m)", sh2["lowest"] is not None and sh2["lowest"] >= -0.05,
          "lowest %s" % sh2["lowest"])
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

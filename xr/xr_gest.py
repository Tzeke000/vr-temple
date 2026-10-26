#!/usr/bin/env python3
"""xr_gest.py — HAND GESTURES + MOCAP (Zeke 10-26).
G1 each Touch input combination shows the right VRChat gesture on the RIGHT hand (after the dwell) and rides the pose packet
G2 a quick flicker (thumb lifted for 40 ms) does NOT change the gesture
R1 mocap: start → frames accumulate at the physics rate → stop → the take file has a header + one line per frame
"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402

NAMES = ["Neutral", "Fist", "HandOpen", "FingerPoint", "Victory", "RockNRoll", "HandGun", "ThumbsUp"]
# (squeeze, trigger, trigger_touch, thumb on the A button's touch) → expected
CASES = [((1.0, 1.0, True, True), 1), ((0.0, 0.0, False, False), 2), ((1.0, 0.0, False, True), 3), ((0.0, 0.0, False, True), 4),
         ((0.0, 1.0, True, True), 5), ((1.0, 0.0, False, False), 6), ((1.0, 0.3, True, False), 7)]


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=120)
    R = xr.r
    s = xr.wait(lambda s: s["right"]["aim"] and s["t"] > 5.0, 60)
    if not check("G0 rig up", s is not None):
        xr.close(); return

    def setr(sq, tr, tt, th):
        with R.edit():
            R.ctrl[1].squeeze = sq; R.ctrl[1].trigger = tr
            R.ctrl[1].b["trigger_touch"] = tt; R.ctrl[1].b["a_touch"] = th
    bad = []
    for (sq, tr, tt, th), want in CASES:
        setr(sq, tr, tt, th)
        st = xr.fresh(0.45)
        got = st["gest"][1] if st.get("gest") else None
        rt = st.get("gest_rt", [None, None])
        if got != want or rt[1] != want: bad.append("%s→%s (packet %s)" % (NAMES[want], NAMES[got] if got is not None else None, rt))
    check("G1 all 7 gestures read right on the right hand + travel in the pose packet", not bad, "; ".join(bad) or "ok")
    # G2 flicker: ThumbsUp held; the thumb brushes a button for 40 ms
    setr(1.0, 0.3, True, False); xr.fresh(0.5)
    with R.edit(): R.ctrl[1].b["a_touch"] = True
    time.sleep(0.04)
    with R.edit(): R.ctrl[1].b["a_touch"] = False
    g = [xr.fresh(0.03)["gest"][1] for _ in range(6)]
    check("G2 a 40 ms thumb flicker never changes the shown gesture", all(x == 7 for x in g), str(g))
    setr(0.0, 0.0, False, False)
    # R1 mocap
    xr.cmd(cmd="mocap", on=True); time.sleep(2.0)
    st = xr.fresh(0.1); f1 = st["mocap"]["frames"]
    xr.cmd(cmd="mocap", on=False); time.sleep(0.5)
    st = xr.fresh(0.1); path = st["mocap"]["path"]
    lines = open(path).read().strip().split("\n") if path and os.path.exists(path) else []
    hdr = json.loads(lines[0]) if lines else {}
    fr = json.loads(lines[-1]) if len(lines) > 1 else {}
    check("R1 mocap: ~2 s recorded at the physics rate, a header + frames with head/hands/origin",
          f1 >= 100 and hdr.get("v") == 1 and all(k in fr for k in ("head", "l", "r", "origin", "curl")) and len(lines) - 1 >= f1,
          "frames %d, lines %d, header %s" % (f1, len(lines), list(hdr.keys())[:6]))
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

#!/usr/bin/env python3
"""xr_quiver.py — AN ARROW FROM THE QUIVER COMES OUT BY ITS NOCK (Zeke 10-29 at the range: "why did it make me grab the MIDDLE?"
"nocking is nearly impossible"; spec §7 P0 bow / P2 quivers; B&S puts a quiver arrow in the hand by its nock grip).

Q0 rig up
Q1 a grip just behind the right shoulder (the quiver mouth) takes an arrow
Q2 it's held by the NOCK end: the pinch point (3.5 cm in from the nock) is in the palm (≤ 2 cm) — the old draw held the centre
Q3 the shaft runs out along the fingers (tip direction · palm's finger axis ≥ 0.9) — the hand at the string = the nock at the string
Q4 carried 30 cm forward it stays put in the hand (pinch point ≤ 2 cm from the palm)
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402


def to_stage(v, yaw):
    c, s = math.cos(-yaw), math.sin(-yaw)
    return [c * v[0] + s * v[2], v[1], -s * v[0] + c * v[2]]


def mark(xr, name, timeout=8, **kw):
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


def palm_to(xr, R, world):
    for _ in range(4):
        st = xr.fresh(0.2)
        d = to_stage([world[i] - st["palm_r_pos"][i] for i in range(3)], st["yaw"])
        with R.edit():
            R.ctrl[1].pos = [R.ctrl[1].pos[k] + d[k] for k in range(3)]
    return xr.fresh(0.3)


def held_arrow(xr, st):
    hid = (st.get("held") or ["", ""])[1]
    if not hid:
        return None, None
    p = mark(xr, "pose", cmd="pose", prop=hid)
    return hid, p


def pinch_and_tip(p):
    at, b = p["at"], p["basis"]                   # basis columns x, y, z
    y = b[1]
    pinch = [at[k] + y[k] * (0.39 - 0.035) for k in range(3)]
    tip = [-y[k] for k in range(3)]
    return pinch, tip


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=120)
    R = xr.r
    if not check("Q0 rig up", xr.wait(lambda s: s["right"]["aim"] and s["t"] > 5.0, 60) is not None):
        xr.close(); return
    xr.cmd(cmd="origin", pos=[0.0, 0.05, -150.0], yaw=0.0); time.sleep(1.5)
    st = xr.fresh(0.3); h = st["head"]; f = st["head_fwd"]
    fl = math.hypot(f[0], f[2]); fwd = [f[0] / fl, 0.0, f[2] / fl]; right = [-fwd[2], 0.0, fwd[0]]
    spot = [h[k] + right[k] * 0.12 - fwd[k] * 0.2 for k in range(3)]; spot[1] = h[1] - 0.12   # rig_xr: head * (0.12, −0.12, 0.2)
    palm_to(xr, R, spot)
    with R.edit():
        R.ctrl[1].squeeze = 1.0
    time.sleep(0.6)
    st = xr.fresh(0.3)
    hid, p = held_arrow(xr, st)
    check("Q1 a grip at the right shoulder's quiver takes an arrow", hid is not None and p is not None and "arrow" in hid, str(st.get("held")))
    if p is None:
        xr.close(); return
    pinch, tip = pinch_and_tip(p)
    pz = st["palm_r_z"]; fingers = [-pz[k] for k in range(3)]
    gap = math.dist(pinch, st["palm_r_pos"]); centre_gap = math.dist(p["at"], st["palm_r_pos"])
    al = sum(tip[k] * fingers[k] for k in range(3))
    print("quiver draw: %s pinch point %.3f m from the palm, centre %.3f m; tip·fingers %.2f" % (hid, gap, centre_gap, al), flush=True)
    check("Q2 held by the NOCK end: its pinch point (3.5 cm in from the nock) is in the palm (%.3f m; the centre is %.3f m off)" % (gap, centre_gap), gap <= 0.02)
    check("Q3 the shaft runs out along the fingers (tip · fingers %.2f ≥ 0.9)" % al, al >= 0.9)
    with R.edit():
        R.ctrl[1].pos = [R.ctrl[1].pos[0], R.ctrl[1].pos[1] + 0.1, R.ctrl[1].pos[2] - 0.3]
    time.sleep(0.8)
    st = xr.fresh(0.3)
    hid2, p2 = held_arrow(xr, st)
    g2 = math.dist(pinch_and_tip(p2)[0], st["palm_r_pos"]) if p2 else 9.0
    check("Q4 carried 30 cm forward it stays in the hand by its nock (%.3f m)" % g2, hid2 == hid and g2 <= 0.02)
    with R.edit():
        R.ctrl[1].squeeze = 0.0
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

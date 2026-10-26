#!/usr/bin/env python3
"""xr_mantle.py — MANTLE (field test P0 10-26: climbing had "no mantle").
Grip the top hold of the playground climbing wall from its foot, pull down (climb up) and keep pushing down: I go up and
over onto the wall's top ledge and stand there (body on the ledge, holds released).
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402


def to_stage(v, yaw):
    c, s = math.cos(-yaw), math.sin(-yaw)
    return [c * v[0] + s * v[2], v[1], -s * v[0] + c * v[2]]


def mark(xr, name, n, secs=5):
    t0 = time.time()
    while time.time() - t0 < secs:
        xr.poll(); mm = [m for m in xr.marks[n:] if m.get("name") == name]
        if mm: return mm[0]
        time.sleep(0.05)
    return None


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=150)
    R = xr.r
    s = xr.wait(lambda s: s["right"]["aim"] and s["t"] > 5.0, 60)
    if not check("M0 rig up", s is not None):
        xr.close(); return
    n = len(xr.marks); xr.cmd(cmd="hold", near=[15.4, 4.4, 3.4]); mk = mark(xr, "hold", n)
    if not check("M1 a high hold", mk is not None and "at" in mk, str(mk)):
        xr.close(); return
    h = mk["at"]; r = mk["r"]
    d = [0.0 - h[0], 0.0, 6.0 - h[2]]; L = math.hypot(d[0], d[2]); nrm = [d[0] / L, 0.0, d[2] / L]
    # stand at the wall's foot under the top hold, then (the sim lets an arm be any length) put the palm ON that hold
    # the way xr_climb does — iterate the controller until the palm is just off the hold's surface — and grip
    # FACING the wall (the mantle looks for a ledge straight ahead of my eyes): forward −Z turned by yaw = −nrm
    xr.cmd(cmd="origin", pos=[h[0] + nrm[0] * 0.55, 0.05, h[2] + nrm[2] * 0.55]); time.sleep(1.0)
    for _ in range(6):
        st = xr.fresh(0.3)
        target = [h[i] + nrm[i] * (r + 0.03) for i in range(3)]
        dd = to_stage([target[i] - st["palm_r_pos"][i] for i in range(3)], st["yaw"])
        with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[k] + dd[k] for k in range(3)]
    st = xr.fresh(0.3)
    print("  palm %s hold %s gap %.3f" % (st["palm_r_pos"], h, math.dist(st["palm_r_pos"], h) - r), flush=True)
    with R.edit(): R.ctrl[1].squeeze = 1.0
    st = xr.fresh(0.5)
    # (gripped) now LOOK at the wall — the mantle looks for a ledge straight ahead of my eyes; the head turns in stage space
    a = math.atan2(nrm[0], nrm[2]) - st["yaw"]
    with R.edit(): R.head_rot = (0.0, math.sin(a / 2), 0.0, math.cos(a / 2))
    st = xr.fresh(0.5)
    print("  facing", st["head_fwd"], "wall dir", [-nrm[0], 0, -nrm[2]], flush=True)
    if not check("M2 hanging on the hold (climbing)", st["climbing"], "climbing %s, head y %.2f, hold y %.2f, mantle %s, held %s" % (st["climbing"], st["head"][1], h[1], st.get("mantle"), st.get("held"))):
        xr.close(); return
    top_y = None
    for k in range(400):                               # pull the hand down (climb up the wall) until I go over the top
        with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[0], R.ctrl[1].pos[1] - 0.01, R.ctrl[1].pos[2]]
        time.sleep(0.025)
        xr.poll()
        if xr.last.get("mantle", {}).get("active"): break
    st = xr.fresh(1.2)
    m = st.get("mantle", {}).get("last", {})
    lip = m.get("lip")
    if isinstance(lip, str): lip = [float(x) for x in lip.strip("()").split(",")]   # (Vector3 → str in the probe JSON)
    print("  mantle:", m, "body", st["body"]["pos"], "climbing", st["climbing"], flush=True)
    check("M3 I went up and over: standing on the ledge top, holds released",
          lip is not None and abs(st["body"]["pos"][1] - lip[1]) < 0.15 and not st["climbing"],
          "body y %.2f, ledge %.2f" % (st["body"]["pos"][1], lip[1] if lip else -1))
    with R.edit(): R.ctrl[1].squeeze = 0.0
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

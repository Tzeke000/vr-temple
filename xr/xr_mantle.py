#!/usr/bin/env python3
"""xr_mantle.py — MANTLE (field test P0 10-26: climbing had "no mantle").
Hang from a hold near the top of the playground climbing wall, pull down (climb up) and keep pushing down: I go up and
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
    # the hand where the hold will be once I'm hung there (head 0.25 m below it, 0.55 m out): head→hold in stage coords
    st0 = xr.fresh(0.2)
    w = [-nrm[0] * 0.55, 0.25, -nrm[2] * 0.55]
    sv = to_stage(w, st0["yaw"])
    with R.edit():
        R.ctrl[1].pos = [R.head_pos[0] + sv[0], R.head_pos[1] + sv[1] - 0.02, R.head_pos[2] + sv[2] + 0.06]
        R.ctrl[1].squeeze = 1.0                            # (gripping, as you'd be while hanging)
    time.sleep(0.3)
    stb = xr.fresh(0.1); print("  before hang: ctrl1", R.ctrl[1].pos, "right aim", stb["right"]["aim"], "palm", stb["palm_r_pos"], "head", stb["head"], flush=True)
    n = len(xr.marks); xr.cmd(cmd="hang", near=h); mark(xr, "hang", n)
    for k in range(6):
        st = xr.fresh(0.08); print("  after hang: climbing %s head %s palm %s held %s" % (st["climbing"], st["head"], st["palm_r_pos"], st["held"]), flush=True)
    st = xr.fresh(0.5)
    if not check("M2 hanging on the hold (climbing)", st["climbing"], "climbing %s, head y %.2f, hold y %.2f" % (st["climbing"], st["head"][1], h[1])):
        xr.close(); return
    top_y = None
    for k in range(70):                                # pull the hand down 70 cm, slowly (climb up + press)
        with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[0], R.ctrl[1].pos[1] - 0.01, R.ctrl[1].pos[2]]
        time.sleep(0.025)
        xr.poll()
        if xr.last.get("mantle", {}).get("active"): break
    st = xr.fresh(1.2)
    m = st.get("mantle", {}).get("last", {})
    lip = m.get("lip")
    print("  mantle:", m, "body", st["body"]["pos"], "climbing", st["climbing"], flush=True)
    check("M3 I went up and over: standing on the ledge top, holds released",
          lip is not None and abs(st["body"]["pos"][1] - lip[1]) < 0.15 and not st["climbing"],
          "body y %.2f, ledge %.2f" % (st["body"]["pos"][1], lip[1] if lip else -1))
    with R.edit(): R.ctrl[1].squeeze = 0.0
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

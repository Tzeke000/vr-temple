#!/usr/bin/env python3
"""xr_climb.py — CLIMBING HOLDS (field test P0 10-26: "holds anchor 4–5 in below the hand").
Stand at the climbing wall, reach the right palm to a hold, grip: while climbing, the PALM must sit ON the hold's surface
(|palm→centre| − r within ±2.5 cm). Then pull the hand down 25 cm: I rise ~25 cm and the palm stays on the hold.
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402


def to_stage(v, yaw):
    c, s = math.cos(-yaw), math.sin(-yaw)
    return [c * v[0] + s * v[2], v[1], -s * v[0] + c * v[2]]


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=120)
    R = xr.r
    s = xr.wait(lambda s: s["right"]["aim"] and s["t"] > 4.0, 60)
    if not check("C0 rig up", s is not None):
        xr.close(); return
    n = len(xr.marks); xr.cmd(cmd="hold", near=[11.0, 1.4, 4.0])
    t0 = time.time(); mk = None
    while time.time() - t0 < 5 and mk is None:
        xr.poll(); mm = [m for m in xr.marks[n:] if m.get("name") == "hold"]; mk = mm[0] if mm else None; time.sleep(0.05)
    if not check("C1 a climbing hold", mk is not None and "at" in mk, str(mk)):
        xr.close(); return
    h = mk["at"]; r = mk["r"]
    # the wall faces the spawn: stand 0.55 m out from the hold toward the spawn, on the floor
    d = [0.0 - h[0], 0.0, 6.0 - h[2]]; L = math.hypot(d[0], d[2]); n_ = [d[0] / L, 0.0, d[2] / L]
    xr.cmd(cmd="origin", pos=[h[0] + n_[0] * 0.55, 0.05, h[2] + n_[2] * 0.55]); time.sleep(1.0)
    # bring the right PALM to 3 cm off the hold's front
    for _ in range(5):
        st = xr.fresh(0.3)
        target = [h[i] + n_[i] * (r + 0.03) for i in range(3)]
        dd = to_stage([target[i] - st["palm_r_pos"][i] for i in range(3)], st["yaw"])
        with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[k] + dd[k] for k in range(3)]
    st = xr.fresh(0.3)
    gap0 = math.dist(st["palm_r_pos"], h) - r
    with R.edit(): R.ctrl[1].squeeze = 1.0
    st = xr.fresh(0.8)
    gap = math.dist(st["palm_r_pos"], h) - r
    check("C2 gripping: climbing, and the PALM sits on the hold (−2.5 … +2.5 cm off its surface)",
          st["climbing"] and -0.025 <= gap <= 0.025, "climbing %s, palm %.3f m off the surface (before grip %.3f)" % (st["climbing"], gap, gap0))
    y0 = st["origin"][1]
    for k in range(25):                                 # pull down 25 cm
        with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[0], R.ctrl[1].pos[1] - 0.01, R.ctrl[1].pos[2]]
        time.sleep(0.02)
    st = xr.fresh(0.6)
    gap2 = math.dist(st["palm_r_pos"], h) - r
    check("C3 pulling down 25 cm lifts me ~25 cm and the palm stays on the hold", abs((st["origin"][1] - y0) - 0.25) < 0.06 and abs(gap2) <= 0.03,
          "rose %.3f m, palm %.3f m off" % (st["origin"][1] - y0, gap2))
    with R.edit(): R.ctrl[1].squeeze = 0.0
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

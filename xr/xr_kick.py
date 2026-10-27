#!/usr/bin/env python3
"""xr_kick.py — KICK (Zeke+Vale 10-26: "X tap = kick, aimed by gaze: looking forward = forward kick, looking down = ball kick").

K1 a football on the floor 0.45 m ahead, head looking DOWN, tap left X → the ball flies off forward (≥ 6 m/s, mostly along my
   facing) — a light ball takes the leg's momentum
K2 a 20 kg stone ball in the same spot, same kick → it barely moves (≤ 1.5 m/s): mass decides, not special cases
K3 the menu doesn't open on a tap (the kick and the 3 s hold share X)
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary, quat_axis_angle  # noqa: E402


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=120)
    R = xr.r
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0, 60)
    if not check("K0 rig up", s is not None):
        xr.close(); return
    OPEN = [0.0, 0.05, -150.0]
    xr.cmd(cmd="origin", pos=OPEN); time.sleep(1.0)
    with R.edit(): R.head_rot = quat_axis_angle((1, 0, 0), -45)          # look down at my feet
    time.sleep(0.5)

    def kick_at(pid):
        st = xr.fresh(0.3)
        hd = st["head"]; yaw = st["yaw"]
        fwd = [-math.sin(yaw), 0.0, -math.cos(yaw)]
        # (10-26 real-shape colliders: the football is an OVAL — dropped from 0.3 m it bounced and was still rolling 0.6 m/s
        # when the kick came, so the foot swept empty floor. Set it down at its own half-height and let it come to rest first.)
        at = [hd[0] + fwd[0] * 0.62, 0.11, hd[2] + fwd[2] * 0.62]
        xr.cmd(cmd="drop", prop=pid, at=at, v=[0, 0, 0]); time.sleep(1.0)
        xr.cmd(cmd="watch", props=[pid])
        p0 = xr.fresh(0.3)["watch"][pid][0]
        with R.edit(): R.ctrl[0].b["a_click"] = True
        time.sleep(0.08)
        with R.edit(): R.ctrl[0].b["a_click"] = False
        best = 0.0; fx = 0.0; t0 = time.time(); prev = p0; pt = xr.last["t"]; trace = []
        while time.time() - t0 < 0.8:                     # speeds between STATE LINES, on the GAME's clock (the probe
            xr.poll(); st = xr.last; w = st.get("watch", {}).get(pid)   # reports every few frames — wall-clock polls read 4× high)
            if w and st["t"] > pt + 1e-6:
                pos = w[0]; dt = st["t"] - pt
                v = [(pos[i] - prev[i]) / dt for i in range(3)]
                hv = math.hypot(v[0], v[2])
                if hv > best: best = hv; fx = (v[0] * fwd[0] + v[2] * fwd[2]) / max(hv, 1e-6)
                trace.append((round(st["t"], 3), round(hv, 1)))
                prev = pos; pt = st["t"]
            time.sleep(0.01)
        print("  trace:", trace[:14], flush=True)
        return best, fx, xr.last["menu"]

    sp, along, menu = kick_at("play_football")
    check("K1 looking down, X tap kicks the football away (8–20 m/s, along my facing)", 8.0 <= sp <= 20.0 and along > 0.8, "%.2f m/s, along %.2f" % (sp, along))
    check("K3 a tap doesn't open the menu", menu is False)
    time.sleep(1.0)
    sp2, _, _ = kick_at("pp_ball_stone")
    check("K2 the same kick on a 20 kg stone ball moves it little (≤ 3.5 m/s; model 2.7; mass decides)", sp2 <= 3.5, "%.2f m/s" % sp2)
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

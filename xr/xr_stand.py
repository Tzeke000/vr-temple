#!/usr/bin/env python3
"""xr_stand.py — STANDING ON PROPS (field test P0: "walking or standing on a rolling ball / seesaw / props flings or shifts
the player; standing atop items produces random sideways impulses; a heavy avatar should not be launched by a small ball").

For each prop: put it under the VR player's feet spinning hard, hands off the sticks, and measure for 2 s:
  S1 horizontal drift of the player (≤ 0.35 m: you may slide off / it may roll out — you must not be CARRIED away)
  S2 no launch: the player's upward speed never exceeds 1.0 m/s and the head never rises > 0.25 m
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402

CASES = [("pp_ball_stone", [0, 0, 25]), ("play_football", [0, 0, 30]), ("pp_ball_metal", [25, 0, 0]), ("play_beachball", [0, 30, 30])]


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=150)
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0, 60)
    if not check("S0 rig up", s is not None):
        xr.close(); return
    for pid, spin in CASES:
        s0 = xr.fresh(0.8)
        n = len(xr.marks)
        xr.cmd(cmd="under", prop=pid, spin=spin)
        t0 = time.time(); mk = None
        while time.time() - t0 < 5 and mk is None:
            xr.poll(); mm = [m for m in xr.marks[n:] if m.get("name") == "under"]; mk = mm[0] if mm else None; time.sleep(0.05)
        s1 = xr.fresh(0.15)
        o0, h0 = s1["origin"], s1["head"]
        vup = 0.0; hmax = h0[1]; drift = 0.0
        t0 = time.time()
        while time.time() - t0 < 2.0:
            xr.poll(); st = xr.last
            vup = max(vup, st["body"]["vel"][1]); hmax = max(hmax, st["head"][1])
            drift = max(drift, math.hypot(st["origin"][0] - o0[0], st["origin"][2] - o0[2]))
            time.sleep(0.03)
        check("S1 %s (%s kg, spin %s): not carried away (drift ≤ 0.35 m)" % (pid, mk and mk.get("mass"), spin), drift <= 0.35, "drift %.2f m" % drift)
        check("S2 %s: not launched (v_up ≤ 1.0 m/s, head rise ≤ 0.25 m)" % pid, vup <= 1.0 and hmax - h0[1] <= 0.25,
              "v_up %.2f m/s, rise %.2f m" % (vup, hmax - h0[1]))
        xr.cmd(cmd="origin", pos=[s0["origin"][0] + 3.0, s0["origin"][1], s0["origin"][2]])   # step to fresh floor
        xr.fresh(1.0)
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

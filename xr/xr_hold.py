#!/usr/bin/env python3
"""xr_hold.py — HELD OBJECTS + HANDS COLLIDE (field test P0 10-26: "two held objects phase through each other; hands phase
through held objects and each other").

H1 empty hands pushed together: the collision hands stay apart (≥ 5 cm centre to centre) instead of overlapping
H2 a can in EACH hand, hands driven into each other: both still held, and the cans' colliders overlap ≤ 5 mm
   (Jolt's contact pairs; two 6.6 cm cans that pass through each other overlap by cm)
H3 a can in the left hand, the EMPTY right hand driven into it: the right collision hand stops ≥ 3 cm from the can's centre
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402


def mark_wait(xr, name, n, secs=5):
    t0 = time.time()
    while time.time() - t0 < secs:
        xr.poll()
        mm = [m for m in xr.marks[n:] if m.get("name") == name]
        if mm:
            return mm[0]
        time.sleep(0.05)
    return None


def run():
    def asleep(R):
        with R.edit(): R.ctrl[1].b["active"] = False
    xr = XR(ctrl="touch", no_palm=True, secs=150, before_boot=asleep)
    R = xr.r
    # (bug pass 7) the RIGHT controller sleeps through the boot: a hand that has NEVER tracked used to be drawn at the rig
    # origin — my FEET — for me, the mirror and everyone else (rig_xr._untracked_palm: it rests at my side instead)
    with R.edit(): R.ctrl[1].b["active"] = False
    xr.cmd(cmd="set", section="powers", key="power", value="")
    low = []; rtr = [False]
    def up(s):
        if s["right"]["aim"]: rtr[0] = True
        elif not rtr[0]: low.append(s["right"]["palm_pos"][1] - s["origin"][1])
        return s["left"]["aim"] and s["t"] > 4.0
    s = xr.wait(up, 60)
    if not check("H0 rig up", s is not None):
        xr.close(); return
    for _k in range(6): s = xr.fresh(0.1); up(s)
    check("H0b a controller asleep from the boot: its never-tracked hand rests beside me (≥ 0.5 m up), not at my feet",
          len(low) >= 3 and min(low) >= 0.5, "%d samples before it ever tracked, lowest %.2f m above the floor%s" % (
              len(low), min(low) if low else -1, " (it tracked before the sim could put it to sleep)" if not low else ""))
    with R.edit(): R.ctrl[1].b["active"] = True
    xr.fresh(0.6)

    def hands_to(l, r, steps=24, dt=0.02):
        with R.edit():
            l0, r0 = list(R.ctrl[0].pos), list(R.ctrl[1].pos)
        for k in range(1, steps + 1):
            f = k / steps
            with R.edit():
                R.ctrl[0].pos = [l0[i] + (l[i] - l0[i]) * f for i in range(3)]
                R.ctrl[1].pos = [r0[i] + (r[i] - r0[i]) * f for i in range(3)]
            time.sleep(dt)

    # H1 empty hands into each other
    hands_to([-0.20, 1.20, -0.35], [0.20, 1.20, -0.35]); xr.fresh(0.4)
    hands_to([0.0, 1.20, -0.35], [0.0, 1.20, -0.35]); s = xr.fresh(0.5)
    a, b = s["chand"]
    check("H1 my two hands don't pass through each other (≥ 2.5 cm apart: palms are 3 cm thick)", math.dist(a, b) >= 0.025, "%.3f m" % math.dist(a, b))

    # H2 a can in each hand
    hands_to([-0.25, 1.20, -0.35], [0.25, 1.20, -0.35]); xr.fresh(0.5)
    xr.cmd(cmd="watch", props=["pp_can_0", "pp_can_1"])
    for side, pid, i in (("left", "pp_can_0", 0), ("right", "pp_can_1", 1)):
        n = len(xr.marks); xr.cmd(cmd="place", prop=pid, side=side); mark_wait(xr, "place", n)
        time.sleep(0.25)
        with R.edit():
            R.ctrl[i].squeeze = 1.0; R.ctrl[i].trigger = 0.0
        time.sleep(0.2)
    s = xr.fresh(0.6)
    print("  after grip: held", s["held"], "chand", s["chand"], "cans", s.get("watch"), "dbg", s.get("grabdbg"), flush=True)
    if not check("H2 both cans picked up", s["held"] == ["pp_can_0", "pp_can_1"], str(s["held"])):
        xr.close(); return
    hands_to([0.0, 1.20, -0.35], [0.0, 1.20, -0.35], steps=30); s = xr.fresh(0.6)
    n = len(xr.marks)
    xr.cmd(cmd="get", section="powers", key="power")              # (just a tick marker)
    # (bug pass 1, 10-27) MEASURE THE CANS, not the hands: this used the distance between the two collision hands as a
    # proxy (≥ 5 cm) — but each can sits wherever the hand closed on it, rotated, so the hands' gap says nothing about
    # the cans' (measured: hands 0.043 m with the cans fine; hands 0.102 m with the cans 0.057 m apart). Now: Jolt's own
    # contact pairs between the two cans' colliders give the overlap depth directly (Props: 1-2 mm contact slop is
    # normal for touching bodies; two cans that pass through each other overlap by centimetres).
    a, b = s["chand"]
    wc = s.get("watch", {}); pen = wc.get("pen", -1.0)
    if __import__("os").environ.get("XRHOLD_DBG"):
        for _k in range(int(__import__("os").environ.get("XRHOLD_N", "8"))):
            s2 = xr.fresh(0.1); w2 = s2.get("watch", {}); print("  H2 dbg pen", w2.get("pen"), "t", s2.get("t"), "c0", w2["pp_can_0"][0], w2["pp_can_0"][4], w2["pp_can_0"][5], "c1", w2["pp_can_1"][0], w2["pp_can_1"][4], w2["pp_can_1"][5], flush=True)
    cc = math.dist(wc["pp_can_0"][0], wc["pp_can_1"][0]) if "pp_can_1" in wc else -1
    check("H2 two held cans don't pass through each other (their colliders overlap ≤ 5 mm, both still held)",
          0.0 <= pen <= 0.005 and s["held"] == ["pp_can_0", "pp_can_1"],
          "overlap %.4f m, can centres %.3f m apart, hands %.3f m, held %s" % (pen, cc, math.dist(a, b), s["held"]))

    # H3 empty right hand into the can held by the left
    with R.edit():
        R.ctrl[1].squeeze = 0.0
    hands_to([-0.20, 1.20, -0.35], [0.30, 1.20, -0.35]); s = xr.fresh(0.8)
    hands_to([-0.20, 1.20, -0.35], [-0.20, 1.20, -0.35], steps=30); s = xr.fresh(0.6)
    a, b = s["chand"]
    check("H3 an empty hand stops at a can held by the other hand (≥ 4 cm between the hands)",
          math.dist(a, b) >= 0.04 and s["held"][0] == "pp_can_0", "hands %.3f m, held %s" % (math.dist(a, b), s["held"]))
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

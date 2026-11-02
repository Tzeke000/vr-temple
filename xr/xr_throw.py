#!/usr/bin/env python3
"""xr_throw.py — HOLD → SWING → THROW with real Touch input (handjoint-1102: the hold became a solver joint; these pin down
what it must keep). Every speed is on the SIMULATION clock (Δphysics-frame ÷ hz over every probe line, xr.trace).

T1 a light can (94 g) swung at ~3.5 m/s and released mid-swing leaves at 0.4–1.25 × the hand's own speed at release
   (a band from what the SIM gives: the throw estimator samples render frames, 13–20 fps here — main measured 0.51–0.94 ×;
   below 0.4 = the throw lost its speed, e.g. a still controller's idle frames in the estimator's window: 0.13 ×)
   (the can's hold gap during the swing is printed, not judged: the sim headset renders 13–20 fps, so the hand pose itself
   is up to a frame — ~20 cm of the swing — old; at 5 m/s even main's can left at 0.45–0.71 × from that aliasing)
T3 a crate (≈ 9 kg, past one hand's quick strength) LAGS the same swing: its gap ≥ 2 cm and ≥ 2 × the can's
   (printed, not judged: its release speed ÷ the hand's — a held thing that lags catches up at your full strength and can
   leave a little FASTER than the hand; main's explicit hold 1.09 ×, the hand joint 0.86–1.36 × in 6 runs, handjoint-1102)
T5 a held can driven 0.3 m INTO the floor at ~3 m/s never passes through it (lowest point ≥ floor − 1 cm on every line,
   and still above the floor 1 s later)
T6 TWO hands on the crate, both raised 0.25 m: it rises ≥ 0.15 m and both hands still hold it
T7 HAND-OFF: the right hand takes the can the left holds, the left lets go — the right still holds it and it never jumps
   (≤ 4 cm between probe lines)
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402

CAN_H = 0.119


def mark_wait(xr, name, n, secs=5):
    t0 = time.time()
    while time.time() - t0 < secs:
        xr.poll()
        if [m for m in xr.marks[n:] if m.get("name") == name]:
            return True
        time.sleep(0.05)
    return False


def collect(xr, secs):
    t0 = time.time()
    while time.time() - t0 < secs:
        xr.poll(); time.sleep(0.01)
    tr = [d for d in (xr.trace or []) if d.get("ev") == "state"]; xr.trace = None
    return tr


def simt(d):
    return d["frame"] / float(d["hz"])


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=170)
    R = xr.r
    xr.cmd(cmd="set", section="powers", key="power", value="")
    s = xr.wait(lambda s: s["left"]["aim"] and s["right"]["aim"] and s["t"] > 4.0, 60)
    if not check("T0 rig up", s is not None):
        xr.close(); return
    floor = s["origin"][1]

    def hands_to(l, r, steps=24, dt=0.02):
        with R.edit():
            l0, r0 = list(R.ctrl[0].pos), list(R.ctrl[1].pos)
        for k in range(1, steps + 1):
            f = k / steps
            with R.edit():
                if l is not None: R.ctrl[0].pos = [l0[i] + (l[i] - l0[i]) * f for i in range(3)]
                if r is not None: R.ctrl[1].pos = [r0[i] + (r[i] - r0[i]) * f for i in range(3)]
            time.sleep(dt)

    def grip(i, on):
        with R.edit():
            R.ctrl[i].squeeze = 1.0 if on else 0.0; R.ctrl[i].trigger = 0.0

    def take(pid, side, dist=None):
        i = 0 if side == "left" else 1
        n = len(xr.marks); kw = dict(cmd="place", prop=pid, side=side)
        if dist: kw["dist"] = dist
        xr.cmd(**kw); mark_wait(xr, "place", n); time.sleep(0.25)
        grip(i, True); time.sleep(0.3)
        return xr.fresh(0.5)

    def swing(pid, speed=3.5, length=1.2, release_at=0.45):
        """right hand from its rest straight forward (−z) at `speed` (wall clock); grip opens at `release_at` of the way —
        early enough that the hand is still moving when the game sees the grip open (released 80 ms before the hand
        stopped, the hand had braked by then and a light can that follows the hand left at 0.5 m/s, main and branch alike).
        → (hand speed at release, prop's horizontal speed in flight, max hold gap during the swing, the trace)"""
        xr.cmd(cmd="watch", props=[pid]); xr.fresh(0.3)
        # a 0.15 m BACKSWING first (0.3 s): a sim controller held dead still is something no real tracker does — the throw
        # estimator folds motionless frames into the next sample, so its 7-sample window spanned ~2 s of rest and a 3.8 m/s
        # throw left at 0.5 m/s (main and branch alike)
        p0 = list(R.ctrl[1].pos); T = length / speed; released = False; B = 0.3
        t0 = time.monotonic()
        while True:
            e = min(time.monotonic() - t0, B)
            with R.edit(): R.ctrl[1].pos = [p0[0], p0[1], p0[2] + 0.15 * math.sin(0.5 * math.pi * e / B)]
            if e >= B: break
            time.sleep(0.002)
        p0 = list(R.ctrl[1].pos)
        xr.trace = []; t0 = time.monotonic()
        while True:
            e = min(time.monotonic() - t0, T)
            with R.edit():
                R.ctrl[1].pos = [p0[0], p0[1], p0[2] - speed * e]
                if not released and e >= release_at * T:
                    R.ctrl[1].squeeze = 0.0; released = True
            if e >= T: break
            time.sleep(0.002)
        tr = collect(xr, 0.6)
        tr = [d for d in tr if pid in d.get("watch", {})]
        rel = next((k for k, d in enumerate(tr) if d["held"][1] != pid), None)
        if os.environ.get("THROW_DUMP") or rel is None or rel < 2:
            for d in tr:
                w = d["watch"][pid]
                print("    f%d held %s prop %s gap %s hand %s" % (d["frame"], d["held"][1], w[0], w[5], d["chand"][1] if d.get("chand") else None), flush=True)
        if rel is None or rel < 2:
            return None, None, None, tr
        # the hand's speed over the last two lines it held (sim clock), the prop's horizontal speed over its free flight
        a, b = tr[rel - 2], tr[rel - 1]
        vh = math.dist(a["chand"][1], b["chand"][1]) / max(simt(b) - simt(a), 1e-6) if a.get("chand") and b.get("chand") else -1
        fl = [d for d in tr[rel + 1:] if d["watch"][pid][0][1] > floor + 0.08][:4]           # in the air, the first lines
        vp = -1.0
        if len(fl) >= 2:
            pa, pb = fl[0]["watch"][pid][0], fl[-1]["watch"][pid][0]
            vp = math.hypot(pb[0] - pa[0], pb[2] - pa[2]) / max(simt(fl[-1]) - simt(fl[0]), 1e-6)
        gaps = [d["watch"][pid][5] for d in tr[:rel] if d["watch"][pid][5] >= 0]
        return vh, vp, max(gaps) if gaps else -1, tr

    rest_r = [0.25, 1.25, -0.25]; rest_l = [-0.25, 1.25, -0.25]
    hands_to(rest_l, rest_r); xr.fresh(0.5)

    # T1/T2 the light can
    s = take("pp_can_0", "right")
    if not check("T1a can picked up", s["held"][1] == "pp_can_0", str(s["held"])):
        xr.close(); return
    vh, vp, gap_can, _ = swing("pp_can_0")
    print("  can: hand %.2f m/s at release, can %.2f m/s, max gap %s m" % (vh or -1, vp or -1, gap_can), flush=True)
    check("T1 a light can swung at ~3.5 m/s leaves at 0.4–1.25 × the hand's speed", vh and vh > 1.0 and vp and 0.4 <= vp / vh <= 1.25,
          "hand %.2f m/s, can %.2f m/s (×%.2f)" % (vh or -1, vp or -1, (vp or 0) / max(vh or 1e-6, 1e-6)))
    time.sleep(1.0); hands_to(rest_l, rest_r); xr.fresh(0.5)

    # T3/T4 the crate, same swing
    s = take("pp_crate_0", "right", dist=0.24)
    kg = s.get("watch", {}).get("pp_crate_0", [0, 0, 0, -1])[3] if s.get("watch", {}).get("pp_crate_0") else -1
    if check("T3a crate picked up", s["held"][1] == "pp_crate_0", "%s (%.1f kg)" % (s["held"], kg)):
        vh2, vp2, gap_cr, _ = swing("pp_crate_0")
        kg = _[0]["watch"]["pp_crate_0"][3] if _ else kg
        print("  crate %.1f kg: hand %.2f m/s, crate %.2f m/s, max gap %s m" % (kg, vh2 or -1, vp2 or -1, gap_cr), flush=True)
        check("T3 a %.1f kg crate LAGS the same swing (gap ≥ 2 cm and ≥ 2 × the can's)" % kg,
              gap_cr is not None and gap_cr >= 0.02 and gap_cr >= 2 * max(gap_can or 0, 0.001), "crate %s m vs can %s m" % (gap_cr, gap_can))
    time.sleep(1.0); hands_to(rest_l, rest_r); xr.fresh(0.5)

    # T5 a held can driven into the floor
    s = take("pp_can_1", "right")
    if check("T5a can picked up", s["held"][1] == "pp_can_1", str(s["held"])):
        xr.cmd(cmd="watch", props=["pp_can_1"]); xr.fresh(0.3)
        p0 = list(R.ctrl[1].pos); down = p0[1] - floor + 0.3; T = down / 3.0
        xr.trace = []; t0 = time.monotonic()
        while True:
            e = min(time.monotonic() - t0, T)
            with R.edit(): R.ctrl[1].pos = [p0[0], p0[1] - 3.0 * e, p0[2]]
            if e >= T: break
            time.sleep(0.002)
        tr = collect(xr, 1.0)
        low = min((d["watch"]["pp_can_1"][0][1] for d in tr if "pp_can_1" in d.get("watch", {})), default=-9) - CAN_H / 2
        s = xr.fresh(0.2); last = s["watch"]["pp_can_1"][0][1] - CAN_H / 2
        check("T5 a held can driven 0.3 m into the floor at ~3 m/s never passes through (lowest point ≥ floor − 1 cm)",
              low >= floor - 0.01 and last >= floor - 0.01, "lowest %.3f m, 1 s later %.3f m (floor %.3f; still held: %s)" % (low, last, floor, s["held"][1] == "pp_can_1"))
        grip(1, False); xr.fresh(0.5)
    hands_to(rest_l, rest_r); xr.fresh(0.8)

    # T6 two hands lift the crate (put it back between the hands first)
    xr.cmd(cmd="watch", props=["pp_crate_1"])
    s = take("pp_crate_1", "right", dist=0.24)
    if s["held"][1] == "pp_crate_1":
        # the left hand onto the crate's left face: the crate's centre is 0.24 m in front of the right palm (place dist) ⇒
        # the mirror image of the right hand about it, 0.48 m to the left in controller space
        with R.edit(): r = list(R.ctrl[1].pos)
        hands_to([r[0] - 0.48, r[1], r[2]], None)
        grip(0, True); s = xr.fresh(0.6)
        y0 = s["watch"]["pp_crate_1"][0][1]
        with R.edit(): l, r = list(R.ctrl[0].pos), list(R.ctrl[1].pos)
        hands_to([l[0], l[1] + 0.25, l[2]], [r[0], r[1] + 0.25, r[2]], steps=40); s = xr.fresh(0.8)
        y1 = s["watch"]["pp_crate_1"][0][1]
        check("T6 TWO hands raise the crate 0.25 m: it rises ≥ 0.15 m and both hands still hold it",
              y1 - y0 >= 0.15 and s["held"] == ["pp_crate_1", "pp_crate_1"], "rose %.3f m, held %s" % (y1 - y0, s["held"]))
    else:
        check("T6a crate picked up", False, str(s["held"]))
    grip(0, False); grip(1, False); xr.fresh(0.8)
    hands_to(rest_l, rest_r); xr.fresh(0.8)

    # T7 hand-off: left holds a can, the right closes on it, the left lets go
    s = take("pp_can_2", "left")
    if s["held"][0] == "pp_can_2":
        xr.cmd(cmd="watch", props=["pp_can_2"]); s = xr.fresh(0.3)
        # the can sits 6.5 cm in front of the left palm (+x) ⇒ the right palm closes on its other side: 13 cm right of the left
        with R.edit(): l = list(R.ctrl[0].pos)
        hands_to(None, [l[0] + 0.13, l[1], l[2]]); xr.fresh(0.3)
        xr.trace = []
        grip(1, True); time.sleep(0.4); grip(0, False)
        tr = collect(xr, 1.2)
        tr = [d for d in tr if "pp_can_2" in d.get("watch", {})]
        jump = max((math.dist(a["watch"]["pp_can_2"][0], b["watch"]["pp_can_2"][0]) for a, b in zip(tr, tr[1:])), default=-1)
        s = xr.fresh(0.2)
        check("T7 HAND-OFF left → right: the right still holds the can and it never jumps (≤ 4 cm between probe lines)",
              s["held"][1] == "pp_can_2" and s["held"][0] != "pp_can_2" and 0 <= jump <= 0.04, "held %s, largest step %.3f m" % (s["held"], jump))
    else:
        check("T7a can picked up (left)", False, str(s["held"]))
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

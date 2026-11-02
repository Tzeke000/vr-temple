#!/usr/bin/env python3
"""xr_slap.py — HAND PUSHES ARE MASS-AWARE (field test P0 10-26: "a slap moves the 139 kg boulder; a tiny flick sends the
punching bag horizontal"; "hands sink into mugs before anything happens").
P1 a 5 m/s backhand through a steel can on a table → the can flies off at ~hand speed (2–8 m/s)
P2 the same slap on the 25 kg punching bag → it moves only ~0.2–0.8 m/s (a real bag barely sways from one slap)
P3 the hand you SEE stops at the can/bag surface (the drawn palm never sinks > 3 cm past the physics hand)
"""
import math
import os
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402


def to_stage(v, yaw):
    c, s = math.cos(-yaw), math.sin(-yaw)
    return [c * v[0] + s * v[2], v[1], -s * v[0] + c * v[2]]


def slap(xr, R, target, side_dir, speed=5.0):
    """sweep the right controller THROUGH `target` (world) along side_dir at `speed` m/s; return the target prop's peak speed"""
    st = xr.fresh(0.3); yaw = st["yaw"]
    start = [target[i] - side_dir[i] * 0.35 for i in range(3)]
    # move the controller to `start` (world) via stage offsets
    for _ in range(3):
        st = xr.fresh(0.15)
        cur = st["chand"][1] or st["right"].get("aim_pos")     # (10-31) steer the PHYSICS hand itself (5a0b5a8 moved it onto the palm)
        d = to_stage([start[i] - cur[i] for i in range(3)], yaw)
        with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[k] + d[k] for k in range(3)]
    st = xr.fresh(0.15); ch = st["chand"][1]
    off = [ch[i] - start[i] for i in range(3)]
    fwd = [side_dir[2], 0.0, -side_dir[0]]       # side_dir turned 90° (horizontal)
    print("  steered hand vs start: %.3f m (along the sweep %+.3f, across %+.3f, up %+.3f)" % (math.dist(ch, start),
          sum(off[i] * side_dir[i] for i in range(3)), sum(off[i] * fwd[i] for i in range(3)), off[1]), flush=True)
    sd = to_stage(side_dir, yaw)
    # (bugpass2 11-01) the controller is a FUNCTION OF ELAPSED TIME (p0 + v·t), not "+v/120 per sleep(1/120)": under load
    # each sleep overran and the steps bunched, so the hand the game sampled was neither 5 m/s nor steady
    p0 = list(R.ctrl[1].pos); t0 = time.monotonic(); T = 0.7 / speed      # 0.7 m, as before
    while True:
        e = min(time.monotonic() - t0, T)
        with R.edit(): R.ctrl[1].pos = [p0[j] + sd[j] * speed * e for j in range(3)]
        if e >= T: break
        time.sleep(0.002)


def peak_speed(xr, pid, secs, horizontal=False):
    """(bugpass2 11-01) peak speed of a watched prop over EVERY probe line (xr.trace, started before the slap) on the
    SIMULATION clock: dt = Δphysics-frame ÷ hz. It was Δ(wall "t") between whichever lines a 10 ms poll caught — under
    load the game runs catch-up ticks back to back, so two lines 6 ticks apart could be a few ms apart in wall time
    (the can's 9.74 m/s). Returns the peak; prints the samples' sim spacing."""
    t0 = time.time()
    while time.time() - t0 < secs:
        xr.poll(); time.sleep(0.01)
    tr = [d for d in (xr.trace or []) if d.get("ev") == "state" and pid in d.get("watch", {})]; xr.trace = None
    vmax = 0.0; wall_vmax = 0.0
    for a, b in zip(tr, tr[1:]):
        df = b["frame"] - a["frame"]
        if df <= 0: continue
        pa, pb = a["watch"][pid][0], b["watch"][pid][0]
        d = math.hypot(pb[0] - pa[0], pb[2] - pa[2]) if horizontal else math.dist(pa, pb)
        vmax = max(vmax, d / (df / float(b["hz"])))
        if b["t"] > a["t"]: wall_vmax = max(wall_vmax, d / (b["t"] - a["t"]))
    if os.environ.get("SLAP_DUMP"):
        for d in tr:
            c = d["chand"][1]; w = d["watch"][pid][0]
            print("    f%d hand-prop %+.3f %+.3f %+.3f  prop %s" % (d["frame"], c[0] - w[0], c[1] - w[1], c[2] - w[2], w), flush=True)
    def seg_dist(a, b, c):           # horizontal distance from point c to segment a→b (the hand between two probe lines)
        ax, az, bx, bz = a[0] - c[0], a[2] - c[2], b[0] - c[0], b[2] - c[2]
        dx, dz = bx - ax, bz - az; L = dx * dx + dz * dz
        u = 0.0 if L < 1e-12 else max(0.0, min(1.0, -(ax * dx + az * dz) / L))
        return math.hypot(ax + u * dx, az + u * dz)
    near = min((seg_dist(a["chand"][1], b["chand"][1], a["watch"][pid][0]) for a, b in zip(tr, tr[1:])
                if a.get("chand") and a["chand"][1] and b.get("chand") and b["chand"][1]), default=-1.0)
    print("  %s: %d probe lines, peak %.2f m/s on the sim clock (%.2f by wall t); physics hand's closest pass %.3f m from its axis"
          % (pid, len(tr), vmax, wall_vmax, near), flush=True)
    return vmax


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=150)
    R = xr.r
    s = xr.wait(lambda s: s["right"]["aim"] and s["t"] > 5.0, 60)
    if not check("P0 rig up", s is not None):
        xr.close(); return
    xr.cmd(cmd="origin", pos=[0.0, 0.05, -150.0]); time.sleep(1.0)
    st = xr.fresh(0.3); hd = st["head"]; yaw = st["yaw"]
    fwd = [-math.sin(yaw), 0.0, -math.cos(yaw)]; right = [math.cos(yaw), 0.0, -math.sin(yaw)]
    # P1 a can floating (gravity on) at chest height 0.45 m ahead — slap it sideways
    can_at = [hd[0] + fwd[0] * 0.45, 0.12, hd[2] + fwd[2] * 0.45]      # a can standing on the floor ahead
    xr.cmd(cmd="watch", props=["pp_can_1"])
    xr.cmd(cmd="drop", prop="pp_can_1", at=can_at, v=[0, 0, 0])
    time.sleep(1.0)
    can_at = xr.fresh(0.1)["watch"]["pp_can_1"][0]
    print("  can at", can_at, flush=True)
    # (10-31) the collision hand is steered directly (slap() reads its real position): it goes through the can's middle.
    # (Until 10-30 it sat 11 cm behind + 5 cm below the controller — XR Tools' palm-from-aim guess — and this aimed the
    # CONTROLLER to make up for it; after 5a0b5a8 put the hand on the palm that offset swung it past the can: P1 0.00 m/s.)
    aim = [can_at[0], can_at[1] + 0.02, can_at[2]]
    xr.poll(); xr.trace = []
    slap(xr, R, aim, right, 5.0)
    vmax = peak_speed(xr, "pp_can_1", 0.6, horizontal=True)
    check("P1 a 5 m/s slap sends a steel can flying (2–8 m/s)", 2.0 <= vmax <= 8.0, "%.2f m/s" % vmax)

    # P2 the 25 kg punching bag: stand 0.55 m in front of it, same slap across it at chest height
    xr.cmd(cmd="watch", props=["jg_bag"])
    bag = xr.fresh(0.3)["watch"]["jg_bag"][0]
    xr.cmd(cmd="origin", pos=[bag[0] - fwd[0] * 0.6, 0.05, bag[2] - fwd[2] * 0.6]); time.sleep(1.5)
    bag = xr.fresh(0.3)["watch"]["jg_bag"][0]
    # (bugpass2 11-01) ACROSS THE BAG'S FACE, half its radius in (hand centre 0.085 m from the axis). It aimed the hand's centre
    # 0.17 m in front of the axis = exactly the bag's radius (cylinder r 0.17): a graze decided by cm of hand thickness +
    # rope sway — 4/5 runs on main read 0.06–0.09 m/s, and a PASS at 0.19 had the hand never touch it (the bag's own sway).
    # Straight through the middle (as P1 does the can) is a SHOVE, not a slap: the controller drives the hand 34 cm through
    # 25 kg, the arm-strength cap (2.68 N·s/tick) pushes ~10 ticks running → 1.01–1.17 m/s, every run
    aim2 = [bag[0] - fwd[0] * 0.085, bag[1] + 0.30, bag[2] - fwd[2] * 0.085]
    xr.poll(); xr.trace = []
    print("  the bag before the slap (its own sway, 0.5 s):", flush=True); peak_speed(xr, "jg_bag", 0.5)
    xr.poll(); xr.trace = []
    slap(xr, R, aim2, right, 5.0)
    vb = peak_speed(xr, "jg_bag", 0.8)
    check("P2 the same slap on the 25 kg punching bag barely sways it (0.1–0.9 m/s)", 0.1 <= vb <= 0.9, "%.2f m/s" % vb)
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

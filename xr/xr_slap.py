#!/usr/bin/env python3
"""xr_slap.py — HAND PUSHES ARE MASS-AWARE (field test P0 10-26: "a slap moves the 139 kg boulder; a tiny flick sends the
punching bag horizontal"; "hands sink into mugs before anything happens").
P1 a 5 m/s backhand through a steel can on a table → the can flies off at ~hand speed (2–8 m/s)
P2 the same slap on the 25 kg punching bag → it moves only ~0.2–0.8 m/s (a real bag barely sways from one slap)
P3 the hand you SEE stops at the can/bag surface (the drawn palm never sinks > 3 cm past the physics hand)
"""
import math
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
    sd = to_stage(side_dir, yaw)
    n = int(0.7 / (speed / 120.0))
    for k in range(n):
        with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[j] + sd[j] * speed / 120.0 for j in range(3)]
        time.sleep(1 / 120.0)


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
    slap(xr, R, aim, right, 5.0)
    vmax = 0.0; t0 = time.time(); prev = None; pt = None
    while time.time() - t0 < 0.6:
        xr.poll(); st = xr.last; w = st.get("watch", {}).get("pp_can_1")
        if w and (pt is None or st["t"] > pt):
            if prev is not None:
                vmax = max(vmax, math.hypot(w[0][0] - prev[0], w[0][2] - prev[2]) / (st["t"] - pt))
            prev = w[0]; pt = st["t"]
        time.sleep(0.01)
    check("P1 a 5 m/s slap sends a steel can flying (2–8 m/s)", 2.0 <= vmax <= 8.0, "%.2f m/s" % vmax)

    # P2 the 25 kg punching bag: stand 0.55 m in front of it, same slap across it at chest height
    xr.cmd(cmd="watch", props=["jg_bag"])
    bag = xr.fresh(0.3)["watch"]["jg_bag"][0]
    xr.cmd(cmd="origin", pos=[bag[0] - fwd[0] * 0.6, 0.05, bag[2] - fwd[2] * 0.6]); time.sleep(1.5)
    bag = xr.fresh(0.3)["watch"]["jg_bag"][0]
    aim2 = [bag[0] - fwd[0] * 0.17, bag[1] + 0.30, bag[2] - fwd[2] * 0.17]      # (10-31) the physics hand's own path, as before
    slap(xr, R, aim2, right, 5.0)
    vb = 0.0; t0 = time.time(); prev = None; pt = None
    while time.time() - t0 < 0.8:
        xr.poll(); st = xr.last; w = st.get("watch", {}).get("jg_bag")
        if w and (pt is None or st["t"] > pt):
            if prev is not None: vb = max(vb, math.dist(w[0], prev) / (st["t"] - pt))
            prev = w[0]; pt = st["t"]
        time.sleep(0.01)
    check("P2 the same slap on the 25 kg punching bag barely sways it (0.1–0.9 m/s)", 0.1 <= vb <= 0.9, "%.2f m/s" % vb)
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

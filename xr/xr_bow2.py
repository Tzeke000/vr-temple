#!/usr/bin/env python3
"""xr_bow2.py — THE BOW HELD IN BOTH HANDS (bugpass4 11-02, Zeke's eyewitness: on the boat, grabbing the bow with BOTH hands ON
the bow — not grip + string — glitches). Real Touch input against the sim; the probe's `track` reads every physics tick.

B1 one hand on the riser, standing still: the bow sits still in the hand (baseline for the jitter numbers)
B2 the OTHER hand closes on the lower limb: it HOLDS the bow (two hands on the driver), not just a free hand on it
B3 two hands, standing still: no free collision hand inside the bow (≤ 2 mm), it stays still in the hands
   (jitter p95 ≤ 1 mm/tick², pose wander p95 ≤ 5 mm, angle error to the hands' target p95 ≤ 3°)
B4 two hands on a MOVING RAFT (surge 0.4 m/s, heave ±5 cm, yaw ±4°, roll ±3° — a boat): same bands
B5 the limb hand lets go: the bow stays in the riser hand, no jump (wander p95 ≤ 1 cm over the next second)
B6 an arrow on the string: the free hand at the NOCK ⇒ it DRAWS (drawing, not a second grab on the body)
B7 pull back 0.35 m ⇒ draw ≥ 0.25 m; let go ⇒ an arrow flies ≥ 30 m/s
B8 loaded again, the free hand on the LOWER LIMB ⇒ a two-hand HOLD (not a draw) and steady; then it lets go and grips the
   string ⇒ a draw (switching both ways)
B9 two hands on the raft while it moves: the bow is still held by both at the end (no slip / drop)
Numbers are printed for every phase (main → branch comparisons in the bugpass4 report).
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402

BOW = "range_bow_0"


def mark_wait(xr, name, n, secs=8):
    t0 = time.time()
    while time.time() - t0 < secs:
        xr.poll()
        mm = [m for m in xr.marks[n:] if m.get("name") == name]
        if mm:
            return mm[-1]
        time.sleep(0.05)
    return None


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=200)
    R = xr.r
    s = xr.wait(lambda s: s["left"]["aim"] and s["right"]["aim"] and s["t"] > 4.0, 60)
    if not check("B0 rig up", s is not None):
        xr.close(); return
    xr.cmd(cmd="set", section="powers", key="power", value="")
    for _k in range(20):
        a = xr.fresh(0.2)["origin"]; time.sleep(1.0); b = xr.fresh(0.2)["origin"]
        if math.dist(a, b) < 0.01: break

    def bow(**kw):
        n = len(xr.marks); xr.cmd(cmd="bow", prop=BOW, **kw); return mark_wait(xr, "bow", n)

    def track(tag, secs):
        n = len(xr.marks); xr.cmd(cmd="track", prop=BOW, secs=secs, tag=tag)
        m = mark_wait(xr, "track", n, secs + 8)
        if m:
            print("  [%s] hands2 %.2f  gap p50/p95/max %s  ang° %s  wander %s  jitter m %s  jitter° %s  free-hand ticks %d (deepest %.4f)  lost %d  hand jit(w) %s  prop jit(w) %s" % (
                tag, m["two_hand_frac"], m["gap"], m["ang"], m["dev"], m["jit"], m["jit_deg"], m["hand_contact_ticks"], m["hand_depth_max"], m["lost"], m.get("hand_jit_w"), m.get("prop_jit_w")) + "  rig stale %s" % m.get("rig_stale"), flush=True)
        return m

    def to_local(s, w):
        o = s["origin"]; yaw = s["yaw"]; d = [w[i] - o[i] for i in range(3)]
        c, sn = math.cos(-yaw), math.sin(-yaw)
        return [d[0] * c + d[2] * sn, d[1], -d[0] * sn + d[2] * c]

    def hand_to(i, world, steps=20, dt=0.03, iters=3):
        """move controller i so its PALM lands on a world point (palm ≠ controller pose: corrected from the probe)"""
        for _it in range(iters):
            s = xr.fresh(0.15)
            palm = s["left" if i == 0 else "right"]["palm_pos"]
            err = to_local(s, [world[k] - palm[k] + s["origin"][k] for k in range(3)])
            with R.edit(): p0 = list(R.ctrl[i].pos)
            p1 = [p0[k] + err[k] for k in range(3)]
            for k in range(1, steps + 1):
                f = k / steps
                with R.edit(): R.ctrl[i].pos = [p0[j] + (p1[j] - p0[j]) * f for j in range(3)]
                time.sleep(dt)
            steps = 6
        s = xr.fresh(0.3)
        return math.dist(s["left" if i == 0 else "right"]["palm_pos"], world)

    with R.edit(): R.ctrl[0].pos = [-0.30, 1.0, -0.25]; R.ctrl[1].pos = [0.20, 1.1, -0.35]
    xr.fresh(0.8)
    n = len(xr.marks); xr.cmd(cmd="place", prop=BOW, side="right"); mark_wait(xr, "place", n)
    time.sleep(0.25)
    with R.edit(): R.ctrl[1].squeeze = 1.0
    s = xr.fresh(0.8)
    if not check("B1a the right hand takes the bow", s["held"][1] == BOW, str(s["held"])):
        xr.close(); return
    time.sleep(1.0)
    m1 = track("one hand, still", 2.0)
    check("B1 one hand, standing still: the bow is still in the hand (jitter p95 ≤ 1 mm, wander p95 ≤ 5 mm)",
          m1 and m1["jit"][1] <= 0.001 and m1["dev"][1] <= 0.005, str(m1 and (m1["jit"], m1["dev"])))

    # the LEFT palm onto the lower limb: 0.30 m from the grip along the bow's long axis, whichever end is lower
    b = bow()
    y = b["basis"][1]; sg = -1.0 if y[1] > 0 else 1.0
    limb = [b["at"][k] + sg * 0.30 * y[k] for k in range(3)]
    off = hand_to(0, limb)
    print("  left palm %.3f m from the lower-limb point %s" % (off, limb), flush=True)
    time.sleep(0.5)
    m_touch = track("left hand ON the limb, not gripping", 1.5)
    with R.edit(): R.ctrl[0].squeeze = 1.0
    s = xr.fresh(0.8); b = bow()
    check("B2 the left hand closing on the lower limb HOLDS the bow too (two hands on it)", s["held"][0] == BOW and b["hands"] == 2,
          "held %s, hands on the driver %s" % (s["held"], b["hands"]))
    time.sleep(0.5)
    m3 = track("two hands, still", 3.0)

    def steady(m, jit=0.001, dev=0.005, ang=3.0, gap=0.01):
        return bool(m) and m["jit"][1] <= jit and m["dev"][1] <= dev and m["ang"][1] <= ang and m["gap"][1] <= gap and m["hand_depth_max"] <= 0.002 and m["lost"] == 0
    check("B3 two hands, standing still: no free hand inside it, still in the hands (jitter p95 ≤ 1 mm, wander p95 ≤ 5 mm, angle p95 ≤ 3°, off the hands' target p95 ≤ 1 cm)",
          steady(m3), str(m3 and {k: m3[k] for k in ("gap", "jit", "dev", "ang", "hand_depth_max", "two_hand_frac")}))

    # B5 the limb hand lets go
    bb = bow()
    with R.edit(): R.ctrl[0].squeeze = 0.0
    m5 = track("left let go", 1.0)
    ba = bow()
    print("  B5 pose before/after: basis %s -> %s; target %s -> %s; g1 %s -> %s; g2 %s; w after %s" % (
        bb["basis"], ba["basis"], bb["target"], ba["target"], bb["g1"], ba["g1"], bb["g2"], ba["w"]), flush=True)
    s = xr.fresh(0.2)
    check("B5 the limb hand lets go: still in the riser hand, no jump (wander p95 ≤ 1 cm)",
          s["held"][1] == BOW and m5 and m5["dev"][1] <= 0.01 and m5["lost"] == 0, "held %s, %s" % (s["held"], m5 and m5["dev"]))
    with R.edit(): R.ctrl[0].pos = [-0.35, 1.0, -0.15]
    xr.fresh(0.6)

    # B6/B7 an arrow on the string, the free hand at the nock ⇒ draw, pull, loose
    b = bow(load=True)
    zb = b["basis"][2]
    nk = b["nock"]
    off = hand_to(0, [nk[k] + 0.02 * zb[k] for k in range(3)])
    time.sleep(0.3)
    with R.edit(): R.ctrl[0].squeeze = 1.0
    s = xr.fresh(0.5); b = bow()
    check("B6 loaded, the free hand at the NOCK ⇒ it DRAWS (not a second grab on the body)",
          b["drawing"] and b["drawing_side"] == "left" and s["held"][0] != BOW and b["hands"] == 1,
          "palm %.3f m off the nock; drawing %s (%s), held %s, hands %s" % (off, b["drawing"], b["drawing_side"], s["held"], b["hands"]))
    a0 = b["arrow"][0] if b["arrow"] else None
    with R.edit(): p0 = list(R.ctrl[0].pos)
    zl = to_local(s, [s["origin"][k] + zb[k] for k in range(3)])
    for k in range(1, 26):
        with R.edit(): R.ctrl[0].pos = [p0[j] + zl[j] * 0.35 * k / 25 for j in range(3)]
        time.sleep(0.03)
    s = xr.fresh(0.5); b = bow(); d = b["draw"]
    with R.edit(): R.ctrl[0].squeeze = 0.0
    xr.fresh(0.3); b2 = bow()
    arr = b2["arrow"]; sp = b2.get("v0", -1.0) if arr and arr[0] != a0 else 0.0
    # (its LAUNCH speed from the first two flight-track ticks: 0.3 s later it has often hit something at the range — main 2/5
    # read 9.5–10 m/s that way, the branch 1/5)
    check("B7 pull back 0.35 m ⇒ draw ≥ 0.25 m; let go ⇒ an arrow leaves ≥ 30 m/s", d >= 0.25 and sp >= 30.0,
          "draw %.3f m, arrow launched at %.1f m/s (now %.1f), still loaded %s" % (d, sp, math.hypot(*arr[2]) if arr else -1, b2["loaded"]))

    # B8 loaded again: the free hand on the LOWER LIMB = a hold; let go, grip the string = a draw
    with R.edit(): R.ctrl[0].pos = [-0.35, 1.0, -0.15]
    xr.fresh(0.6)
    b = bow(load=True); y = b["basis"][1]; sg = -1.0 if y[1] > 0 else 1.0
    limb = [b["at"][k] + sg * 0.30 * y[k] for k in range(3)]
    hand_to(0, limb); time.sleep(0.3)
    with R.edit(): R.ctrl[0].squeeze = 1.0
    s = xr.fresh(0.6); b = bow()
    hold_ok = s["held"][0] == BOW and b["hands"] == 2 and not b["drawing"]
    m8 = track("loaded, two hands, still", 2.0)
    with R.edit(): R.ctrl[0].squeeze = 0.0
    xr.fresh(0.4); b = bow(); nk = b["nock"]; zb = b["basis"][2]
    hand_to(0, [nk[k] + 0.02 * zb[k] for k in range(3)]); time.sleep(0.3)
    with R.edit(): R.ctrl[0].squeeze = 1.0
    s = xr.fresh(0.5); b = bow()
    draw_ok = b["drawing"] and b["hands"] == 1
    check("B8 loaded: a hand on the LIMB holds (two hands, steady), the same hand on the STRING draws",
          hold_ok and steady(m8) and draw_ok, "limb: hold %s; %s; string: drawing %s hands %s" % (
              hold_ok, m8 and {k: m8[k] for k in ("gap", "jit", "dev", "ang", "hand_depth_max")}, b["drawing"], b["hands"]))
    with R.edit(): R.ctrl[0].squeeze = 0.0          # a draw < MIN_DRAW: the arrow stays on, nothing flies
    xr.fresh(0.4)

    # B4/B9 the raft: two hands on the bow while it sails
    b = bow(); y = b["basis"][1]; sg = -1.0 if y[1] > 0 else 1.0
    limb = [b["at"][k] + sg * 0.30 * y[k] for k in range(3)]
    hand_to(0, limb); time.sleep(0.3)
    with R.edit(): R.ctrl[0].squeeze = 1.0
    xr.fresh(0.5)
    n = len(xr.marks); xr.cmd(cmd="ride", v=[0.4, 0, 0], heave=[0.05, 0.4], yaw=[4.0, 0.15], roll=[3.0, 0.3], secs=14.0)
    rd = mark_wait(xr, "ride", n)
    time.sleep(2.0)
    s0 = xr.fresh(0.1)
    m4 = track("two hands, ON THE RAFT", 5.0)
    s1 = xr.fresh(0.1)
    print("  raft: deck %s, origin moved %.2f m during the track, on_ground %s gnode %s" % (
        rd and rd.get("deck"), math.dist(s0["origin"], s1["origin"]), s1["body"]["on_ground"], s1["body"]["gnode"]), flush=True)
    check("B4 two hands on a MOVING RAFT (boat-like): no free hand inside it, still in the hands (same bands as B3)",
          steady(m4) and math.dist(s0["origin"], s1["origin"]) > 0.5, str(m4 and {k: m4[k] for k in ("gap", "jit", "dev", "ang", "hand_depth_max", "two_hand_frac")}))
    b = bow()
    check("B9 still held by both hands after the ride", s1["held"] == [BOW, BOW] and b["hands"] == 2, "held %s hands %s" % (s1["held"], b["hands"]))
    with R.edit(): R.ctrl[0].squeeze = 0.0; R.ctrl[1].squeeze = 0.0
    time.sleep(0.4)
    xr.close()


if __name__ == "__main__":
    run(); sys.exit(1 if summary() else 0)

#!/usr/bin/env python3
"""xr_palmgrab.py — PHYSICS HAND ON THE VISIBLE PALM (Zeke 10-29 in the headset: "I grab ~4 INCHES away from the cube and it
FLOATS in my hand at that gap", "the ball's grab zone is NOT WHERE THE BALL IS — grabbing the actual ball grabs NOTHING").

Root cause (10-30): the collision hand + its grab sphere rode the controller's AIM pose; every hand anyone sees is drawn at
the PALM pose. On real Quest Touch controllers the aim point is ~11 cm ahead of the palm — but the simulated controllers
reported aim == grip, so no suite could see it. This suite runs Monado with REMOTE_AIM_OFS = Quest Touch's aim-from-grip
(xrlib.TOUCH_AIM, XR Tools' measured table) and SteamVR-like no-palm-pose, i.e. the geometry of Zeke's headset.

Two boots, two aim-pose models (the fix must not depend on which one Zeke's runtime has — we can't measure his yet):
  A = aim on the grip (the stock sim)   B = XR Tools' Quest Touch table (REMOTE_AIM_OFS = xrlib.TOUCH_AIM)
x1 the grab sphere's centre is ON the visible palm (< 2 cm), both hands
x2 the collision hand rides the visible palm: its origin < 2 cm from the palm, its palm collider centred 1.5 cm behind it
A3 a ball where the OLD grab sphere sat (XR Tools' aim-based palm guess, ~11 cm = 4.5 in from the hand you see) is NOT grabbed
x4 a ball touching the visible palm IS grabbed
x5 …and it's held FLUSH in that palm (palm → ball surface < 2 cm), also after the hand moves 25 cm
BEFORE the fix (10-30, old rig_xr): A1 11+ cm, A3 grabbed from 4.5 in, A4 the ball on the palm NOT grabbed; B1 2.0 cm,
B2 collision hand 11.9 cm off, B5 the held ball floats 5.5 cm off the palm.
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, TOUCH_AIM, check, summary  # noqa: E402
from remote import quat_axis_angle  # noqa: E402

BALL = "pp_throw_0"
BALL_R = 0.037


def mark_wait(xr, name, n, secs=5):
    t0 = time.time()
    while time.time() - t0 < secs:
        xr.poll()
        mm = [m for m in xr.marks[n:] if m.get("name") == name]
        if mm:
            return mm[0]
        time.sleep(0.05)
    return None


def pg(xr, prop=BALL):
    n = len(xr.marks)
    xr.cmd(cmd="palmgrab", prop=prop)
    return mark_wait(xr, "palmgrab", n)


def put(xr, at, float_s=3.0):
    n = len(xr.marks)
    xr.cmd(cmd="put", prop=BALL, at=list(at), float_s=float_s)
    return mark_wait(xr, "put", n)


def add(a, b, k=1.0):
    return [a[i] + b[i] * k for i in range(3)]


def phase(tag, aim_ofs, far_test):
    """one boot of the sim with one aim-pose model; checks are prefixed with `tag`"""
    xr = XR(ctrl="touch", no_palm=True, secs=120, aim_ofs=aim_ofs)
    R = xr.r
    xr.cmd(cmd="set", section="powers", key="power", value="")
    s = xr.wait(lambda s: s["left"]["aim"] and s["right"]["aim"] and s["t"] > 4.0, 60)
    if not check("%s0 rig up (aim = grip × %s)" % (tag, aim_ofs or "identity"), s is not None):
        xr.close(); return
    # a natural hold: the handle tilted up 60° ⇒ the straightened fingers (palm −Z) point level, forward
    q = quat_axis_angle((1, 0, 0), 60)
    with R.edit():
        R.ctrl[0].rot = q; R.ctrl[1].rot = q
        R.ctrl[0].pos = [-0.25, 1.15, -0.30]; R.ctrl[1].pos = [0.15, 1.20, -0.35]
        R.ctrl[0].squeeze = R.ctrl[1].squeeze = 0.0
    xr.fresh(1.0)
    m = pg(xr)
    if not check("%s0b palmgrab probe answers" % tag, m is not None):
        xr.close(); return
    for k in ("L", "R"):
        r = m[k]
        print("  %s palm %s  grab %s  ch %s  aim %s  | grab↔palm %.3f  aim↔palm %.3f  ch↔palm %.3f" % (
            k, r["palm"], r["grab"], r["ch"], r["aim"], math.dist(r["grab"], r["palm"]), math.dist(r["aim"], r["palm"]),
            math.dist(r["ch"], r["palm"])), flush=True)
    dl, dr = math.dist(m["L"]["grab"], m["L"]["palm"]), math.dist(m["R"]["grab"], m["R"]["palm"])
    check("%s1 the grab point is ON the palm you see (< 2 cm, both hands)" % tag, dl < 0.02 and dr < 0.02,
          "grab↔palm L %.1f cm, R %.1f cm (aim point %.1f cm from the palm)" % (
              dl * 100, dr * 100, math.dist(m["R"]["aim"], m["R"]["palm"]) * 100))
    worst_ch = max(math.dist(m[k]["ch"], m[k]["palm"]) for k in ("L", "R"))
    worst_box = max(math.dist(m[k]["palm_box"], add(m[k]["palm"], m[k]["out"], -0.015)) for k in ("L", "R"))
    check("%s2 the collision hand rides the palm you see (origin < 2 cm; palm collider 1.5 cm behind the surface, < 2 cm)" % tag,
          worst_ch < 0.02 and worst_box < 0.02, "collision hand ↔ palm %.1f cm, palm collider off by %.1f cm" % (
              worst_ch * 100, worst_box * 100))

    if far_test:
        # P3 a ball where XR Tools' aim-based palm guess puts the grab sphere (aim × (±2, −5, +10) cm) — on a runtime whose
        # aim point sits on the grip that is ~11 cm (4.5 in) from the hand you see: Zeke's "grab from 4 inches away"
        r = m["R"]
        far = math.dist(r["aim_guess"], r["palm"])
        put(xr, r["aim_guess"]); xr.fresh(0.4)
        m3 = pg(xr)
        with R.edit(): R.ctrl[1].squeeze = 1.0
        s = xr.fresh(0.5)
        check("%s3 a ball %.1f cm (%.1f in) away from the hand you see is NOT grabbed" % (tag, far * 100, far / 0.0254),
              s["held"][1] != BALL, "palm → ball surface %.1f cm, held %s" % (m3["R"]["surf"] * 100, s["held"]))
        with R.edit(): R.ctrl[1].squeeze = 0.0
        xr.fresh(0.6)

    # P4 a ball touching the visible palm (its surface 8 mm off the palm, on the palm side)
    m = pg(xr); r = m["R"]
    put(xr, add(r["palm"], r["out"], BALL_R + 0.008)); xr.fresh(0.4)
    m4 = pg(xr)
    with R.edit(): R.ctrl[1].squeeze = 1.0
    s = xr.fresh(0.6)
    check("%s4 a ball touching the palm you see IS grabbed" % tag, s["held"][1] == BALL,
          "palm → ball surface %.1f cm before the grip, held %s" % (m4["R"]["surf"] * 100, s["held"]))
    m5 = pg(xr)
    d0 = m5["R"]["surf"]
    # carry it 25 cm (up + out) over 0.5 s, settle
    with R.edit(): p0 = list(R.ctrl[1].pos)
    for k in range(1, 26):
        with R.edit(): R.ctrl[1].pos = [p0[0] + 0.15 * k / 25, p0[1] + 0.20 * k / 25, p0[2]]
        time.sleep(0.02)
    s = xr.fresh(0.6)
    m6 = pg(xr)
    d1 = m6["R"]["surf"]
    check("%s5 the ball sits FLUSH in the palm you see (palm → surface < 2 cm), before and after a 25 cm carry" % tag,
          s["held"][1] == BALL and d0 < 0.02 and d1 < 0.02,
          "held %s; palm → ball surface %.1f cm, after the carry %.1f cm" % (s["held"], d0 * 100, d1 * 100))
    with R.edit(): R.ctrl[1].squeeze = 0.0
    xr.fresh(0.3)
    xr.close()


def run():
    # A: a runtime whose aim point sits ON the grip (the stock sim) — XR Tools' aim-based guess then lands ~11 cm off
    phase("A", "", True)
    # B: XR Tools' own Quest Touch table (aim ≈ 11 cm ahead of the palm) — the guess is right there; holds must still be flush
    phase("B", TOUCH_AIM, False)


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

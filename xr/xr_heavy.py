#!/usr/bin/env python3
"""xr_heavy.py — TOO HEAVY TO LIFT ≠ CAN'T GRAB (Zeke 10-29 RULE: "you can still GRAB a too-heavy object; it just DOESN'T
MOVE — the hand holds on, it stays put, never refuse the grab"). The 139 kg boulder vs a VR hand:

K1 grip the boulder (past BOTH hands' strength): still held a second later (main: dropped the same frame, "too heavy")
K2 lowered to the floor + gravity back: still held, it rests on the floor (gravity wins; the hold is force-limited)
K3 pull the hand UP 0.35 m: the boulder doesn't lift (< 3 cm) and the grip holds on
K3b and it doesn't rock while you hold it there (the hold's gravity torque was uncapped: ±0.4 m/s)
K4 let go: released, the boulder stays where it is
K5 Strength ×4 (one hand can't lift it, two can): ONE hand on it 2 s later is still holding (main: dropped after 0.8 s,
   "use both hands") and it doesn't lift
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
            return mm[-1]
        time.sleep(0.05)
    return None


def pose(xr, pid):
    n = len(xr.marks); xr.cmd(cmd="pose", prop=pid); return mark_wait(xr, "pose", n)


def move_ctrl(R, i, to, secs=1.0, steps=30):
    with R.edit(): p0 = list(R.ctrl[i].pos)
    for k in range(1, steps + 1):
        f = k / steps
        with R.edit(): R.ctrl[i].pos = [p0[j] + (to[j] - p0[j]) * f for j in range(3)]
        time.sleep(secs / steps)


def grab_boulder(xr, R):
    """the boulder in front of my right palm (its centre 0.28 m out: the surface 4 cm off the palm), floating 2.5 s; grip"""
    with R.edit():
        R.ctrl[1].pos = [0.25, 1.10, -0.35]; R.ctrl[1].squeeze = 0.0
    xr.fresh(0.6)
    n = len(xr.marks); xr.cmd(cmd="place", prop="pp_boulder", side="right", dist=0.28); mark_wait(xr, "place", n)
    time.sleep(0.15)
    with R.edit(): R.ctrl[1].squeeze = 1.0
    t0 = time.time()
    s = xr.fresh(0.3)
    return s, t0


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=150)
    R = xr.r
    s = xr.wait(lambda s: s["left"]["aim"] and s["right"]["aim"] and s["t"] > 4.0, 60)
    if not check("K0 rig up", s is not None):
        xr.close(); return
    xr.cmd(cmd="set", section="powers", key="power", value="")
    xr.cmd(cmd="set", section="profile", key="weight_kg", value=80.0)      # strength factor 1.0 (80 kg body, Strength 1)
    xr.cmd(cmd="set", section="profile", key="strength", value=1.0)
    with R.edit(): R.ctrl[0].pos = [-0.25, 1.0, -0.2]
    xr.fresh(0.5)
    b0 = pose(xr, "pp_boulder")
    print("  boulder before", b0, flush=True)

    s, t0 = grab_boulder(xr, R)
    time.sleep(max(0.0, 1.0 - (time.time() - t0))); s = xr.fresh(0.1)
    check("K1 a grip on the 139 kg boulder (past both hands) still holds it a second later", s["held"][1] == "pp_boulder", str(s["held"]))
    floor_y = s["origin"][1]
    move_ctrl(R, 1, [0.25, 0.32, -0.35], secs=1.2)                     # bring it down with me; the float ends at 2.5 s
    time.sleep(2.0)
    s = xr.fresh(0.3); b1 = pose(xr, "pp_boulder")
    by = b1["at"][1] - floor_y if b1 else -9
    check("K2 lowered to the floor + gravity back: still held, resting on the floor (centre ≈ 0.24 m up)", s["held"][1] == "pp_boulder" and abs(by - 0.24) < 0.05,
          "held %s, boulder centre %.3f m above the floor" % (s["held"], by))
    move_ctrl(R, 1, [0.25, 0.67, -0.35], secs=1.0)
    time.sleep(1.0)
    s = xr.fresh(0.3); b2 = pose(xr, "pp_boulder")
    lift = (b2["at"][1] - b1["at"][1]) if (b1 and b2) else 9
    check("K3 pulling the hand up 0.35 m: the boulder doesn't lift (< 3 cm) and the grip holds on", s["held"][1] == "pp_boulder" and lift < 0.03,
          "held %s, lifted %.3f m" % (s["held"], lift))
    vmax = 0.0
    for k in range(6):                                                   # (10-31 vrleft) the hold ROCKED it ±0.4 m/s: the
        bk = pose(xr, "pp_boulder"); vmax = max(vmax, math.hypot(*bk["v"]) if bk else 9); time.sleep(0.08)   # release just let it roll on
    check("K3b held on the floor it doesn't rock (|v| < 0.05 m/s over 0.5 s)", vmax < 0.05, "max %.3f m/s" % vmax)
    print("  before release: boulder", b2 and b2["at"], "v", b2 and b2["v"], "w", b2 and b2["w"], flush=True)
    with R.edit(): R.ctrl[1].squeeze = 0.0
    time.sleep(0.25); bm = pose(xr, "pp_boulder"); print("  0.25 s after release: at", bm and bm["at"], "v", bm and bm["v"], flush=True)
    time.sleep(0.75)
    s = xr.fresh(0.3); b3 = pose(xr, "pp_boulder")
    moved = math.dist(b3["at"], b2["at"]) if (b2 and b3) else 9
    check("K4 let go: released, the boulder stays put (< 3 cm)", s["held"][1] == "" and moved < 0.03, "held %s, moved %.3f m" % (s["held"], moved))

    # K5 one hand can't, two hands can (Strength ×4 ⇒ one hand ≈ 83 kg·g·1.3 … the boulder needs both)
    xr.cmd(cmd="set", section="profile", key="strength", value=4.0); xr.fresh(0.3)
    s, t0 = grab_boulder(xr, R)
    move_ctrl(R, 1, [0.25, 0.32, -0.35], secs=1.0)
    time.sleep(max(0.0, 2.0 - (time.time() - t0))); s = xr.fresh(0.2)
    held2 = s["held"][1] == "pp_boulder"
    time.sleep(1.5); bb = pose(xr, "pp_boulder")
    move_ctrl(R, 1, [0.25, 0.62, -0.35], secs=1.0); time.sleep(0.8)
    s = xr.fresh(0.3); bc = pose(xr, "pp_boulder")
    lift2 = (bc["at"][1] - bb["at"][1]) if (bb and bc) else 9
    check("K5 Strength ×4 (needs both hands): ONE hand still holds it 2 s on, and can't lift it (< 3 cm)", held2 and s["held"][1] == "pp_boulder" and lift2 < 0.03,
          "held at 2 s %s, now %s, lifted %.3f m" % (held2, s["held"], lift2))
    with R.edit(): R.ctrl[1].squeeze = 0.0
    xr.cmd(cmd="set", section="profile", key="strength", value=1.0); xr.cmd(cmd="set", section="profile", key="weight_kg", value=0.0)
    time.sleep(1.0)
    xr.close()


if __name__ == "__main__":
    run(); sys.exit(1 if summary() else 0)

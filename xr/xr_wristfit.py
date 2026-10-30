#!/usr/bin/env python3
"""xr_wristfit.py — the WRIST (watch) MENU's buttons press exactly where they're DRAWN (Zeke 10-29: "the watch-menu buttons are
still off a bit … those buttons can't be off").

    python3 xr_wristfit.py          (two controller models: Quest Touch with its real aim≠grip offset, and aim == grip)

WF1 the poke point the menu uses = the fingertip I SEE (my avatar's right index tip / the palm pose 9.5 cm out) — ≤ 1 cm
WF2 putting the VISIBLE fingertip on each of the 9 buttons, 1/4 of the way in from each edge + the centre, and pushing it
    1.5 cm through: exactly that button presses (45 presses / model), and nothing presses when it's 1/4 OUTSIDE an edge
WF3 the laser: a wrist button is DRAWN lit while the right hand's ray is on it (it used to be repainted every frame)
Before 10-30 the poke used aim × (0, −0.01, −0.10): on a real Touch that point is ~10 cm out from the visible fingertip.
Presses are recorded dry (IRIS_WRIST_DRY=1: no menu / calib / sit). Reads the GAME's state (xr_probe.gd).
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary, quat_axis_angle, TOUCH_AIM  # noqa: E402
from xr_menu import to_stage, quat_look  # noqa: E402

os.environ["IRIS_WRIST_DRY"] = "1"


def sub(a, b): return [a[i] - b[i] for i in range(3)]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))


def panel_local(st, p):
    """world point → the wrist panel's frame (x right, y up, z out of the face)"""
    o, X, Y, Z = st["wrist"]["panel_xf"]
    d = sub(p, o)
    return [dot(d, X), dot(d, Y), dot(d, Z)]


def panel_world(st, lp):
    o, X, Y, Z = st["wrist"]["panel_xf"]
    return [o[i] + X[i] * lp[0] + Y[i] * lp[1] + Z[i] * lp[2] for i in range(3)]


def run(name, aim):
    print("=== %s" % name, flush=True)
    xr = XR(ctrl="touch", no_palm=True, secs=420, aim_ofs=aim)
    R = xr.r
    s = xr.wait(lambda s: s["left"]["aim"] and s["right"]["aim"] and s["t"] > 4.0, 60)
    if not check(name + " WF0 controllers tracked", s is not None):
        xr.close(); return
    with R.edit():
        R.ctrl[0].pos = [-0.12, 1.25, -0.32]
        R.ctrl[0].rot = quat_axis_angle((0, 1, 0), -90)            # the inside of the left wrist to the face
        R.ctrl[1].pos = [0.10, 1.10, -0.25]
        R.ctrl[1].rot = quat_axis_angle((0, 1, 0), 60)             # right hand turned in toward the left wrist
    sh = xr.wait(lambda s: s["wrist"].get("shown") is True, 3.0)
    if not check(name + " WF0 the wrist menu shows", sh is not None):
        xr.close(); return

    def put_tip(target, rot=None):
        """move the right controller so the VISIBLE fingertip lands on a world point (a few iterations: the hand trails)"""
        for _ in range(5):
            st = xr.fresh(0.25)
            d = to_stage(sub(target, st["wrist"]["tip_seen"]), st["yaw"])
            with R.edit():
                R.ctrl[1].pos = [R.ctrl[1].pos[k] + d[k] for k in range(3)]
                if rot is not None: R.ctrl[1].rot = rot
            if math.sqrt(dot(d, d)) < 0.002: break
        return xr.fresh(0.2)

    # open the panel: the square, poked with the visible fingertip (falls back to a direct toggle if this model can't)
    st = xr.fresh(0.3)
    sq, sn = st["wrist"]["buttons"]["square"], st["wrist"]["square_n"]
    put_tip([sq[k] + sn[k] * 0.03 for k in range(3)])
    n = to_stage(sn, st["yaw"])
    for k in range(9):
        with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[j] - n[j] * 0.005 for j in range(3)]
        time.sleep(0.02)
    if xr.wait(lambda s: s["wrist"].get("expanded") is True, 1.0) is None:
        xr.cmd(cmd="wrist_toggle")
    ex = xr.wait(lambda s: s["wrist"].get("expanded") is True, 1.5)
    with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[j] + n[j] * 0.06 for j in range(3)]
    if not check(name + " WF0 the panel is open", ex is not None):
        xr.close(); return
    st = xr.fresh(0.4)
    w = st["wrist"]
    off = panel_local(st, w["tip"]); seen = panel_local(st, w["tip_seen"]); palm = panel_local(st, w["tip_palm"])
    dv = [round(off[i] - seen[i], 4) for i in range(3)]
    dp = [round(palm[i] - seen[i], 4) for i in range(3)]
    print("  poke point vs the fingertip I see (panel frame x right, y up, z out): %s m (|d| %.3f) · palm-model tip vs seen %s (|d| %.3f)"
          % (dv, math.sqrt(dot(dv, dv)), dp, math.sqrt(dot(dp, dp))), flush=True)
    check(name + " WF1 the menu's poke point IS the fingertip I see (≤ 1 cm)", math.sqrt(dot(dv, dv)) <= 0.01, "Δ %s m" % dv)

    BTN = w["btn"]; POS = w["pos"]
    wrong = []; missed = []; ghost = []; n_ok = 0
    for bid, p in POS.items():
        for fx, fy in [(0, 0), (-0.25, 0), (0.25, 0), (0, -0.25), (0, 0.25), (-0.75, 0), (0.75, 0), (0, -0.75), (0, 0.75)]:
            inside = abs(fx) < 0.5 and abs(fy) < 0.5
            at = [p[0] + fx * BTN[0], p[1] + fy * BTN[1]]
            st = xr.fresh(0.05)
            nn = st["wrist"]["normal"]
            before = len(st["wrist"]["presses"]); before_list = list(st["wrist"]["presses"])
            put_tip(panel_world(st, [at[0], at[1], 0.035]))
            nst = to_stage(nn, st["yaw"])
            for k in range(10):                                   # 5 cm in: 3.5 cm to the face + 1.5 cm through
                with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[j] - nst[j] * 0.005 for j in range(3)]
                time.sleep(0.015)
            got = xr.fresh(0.25)["wrist"]["presses"]
            new = got[len(before_list):] if got[:len(before_list)] == before_list else got[-1:] if got != before_list else []
            with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[j] + nst[j] * 0.08 for j in range(3)]
            xr.fresh(0.4)                                         # out + the 0.35 s cooldown
            if inside:
                if new == [bid]: n_ok += 1
                elif not new: missed.append("%s@%+.2f,%+.2f" % (bid, fx, fy))
                else: wrong.append("%s@%+.2f,%+.2f→%s" % (bid, fx, fy, new))
            elif bid in new:
                ghost.append("%s@%+.2f,%+.2f" % (bid, fx, fy))
    tot = len(POS) * 5
    print("  presses on target %d/%d · missed %s · wrong %s · outside-the-edge presses %s" % (n_ok, tot, missed[:6], wrong[:6], ghost[:6]), flush=True)
    check(name + " WF2 the visible fingertip on each button (centre + ¼ in from every edge) presses exactly that button",
          n_ok == tot, "%d/%d · missed %d %s · wrong %d %s" % (n_ok, tot, len(missed), missed[:4], len(wrong), wrong[:4]))
    check(name + " WF2b …and ¼ OUTSIDE an edge it does not (the hit area ends where the drawn button ends)", not ghost, str(ghost[:6]))

    # WF3 laser hover lights the button (from 30 cm, the right hand aimed down the button's normal) — aim == grip model only:
    # aiming the sim's controller so its rotated real-Touch AIM ray lands on a 4.6 cm button isn't what this checks
    if aim:
        xr.close(); return
    st = xr.fresh(0.3)
    w = st["wrist"]; b = w["buttons"]["power:web"]; nn = w["normal"]
    tgt = [b[k] + nn[k] * 0.30 for k in range(3)]
    for _ in range(4):
        st = xr.fresh(0.3)
        d = to_stage(sub(tgt, st["right"]["aim_pos"]), st["yaw"])
        with R.edit():
            R.ctrl[1].pos = [R.ctrl[1].pos[k] + d[k] for k in range(3)]
            R.ctrl[1].rot = quat_look(to_stage([-x for x in nn], st["yaw"]))
    hv = xr.wait(lambda s: bool(s["wrist"].get("hover")), 2.0) or xr.last
    lt = xr.fresh(0.3)
    check(name + " WF3 a wrist button is DRAWN lit while the laser is on it (the beam is hidden this close)",
          bool(hv["wrist"].get("hover")) and lt["wrist"].get("lit") == hv["wrist"].get("hover"),
          "laser on %s, drawn lit %s" % (hv["wrist"].get("hover"), lt["wrist"].get("lit")))
    xr.close()


if __name__ == "__main__":
    run("touch(real aim)", TOUCH_AIM)
    run("touch(aim=grip)", "")
    summary()

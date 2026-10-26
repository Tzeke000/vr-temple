#!/usr/bin/env python3
"""xr_fbt.py — FULL-BODY TRACKING (Zeke 10-26: SlimeTora/HaritoraX → SteamVR trackers) against the simulated headset.

Monado can't fake vive_tracker_htcx devices, so the trackers are injected at the fbt.gd seam (`test_poses`, the same
code path after the XRController3D read). Everything else is the real rig + avatar + PosePack.

F1 no trackers ⇒ no live roles, no FBT block (old 56-byte packets)
F2 waist + feet + knees on (standing) ⇒ all live; calibration; avatar feet land on the foot trackers (≤ 6 cm)
F3 step the left foot 35 cm forward + lift 20 cm ⇒ the avatar's left foot follows (≤ 6 cm), the right foot stays
F4 waist moves 25 cm sideways (a lean/step) ⇒ the avatar's hips follow (≤ 8 cm horizontally)
F5 PosePack round trip carries every target to everyone else (≤ 2 mm)
F6 trackers off again ⇒ legs fall back to the guessed stance
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402


def d2(a, b): return math.hypot(a[0] - b[0], a[2] - b[2])
def d3(a, b): return math.dist(a, b)


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=150)
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0 and s["fbt"].get("Hips"), 60)
    if not check("F0 rig + avatar up", s is not None):
        xr.close(); return
    f = s["fbt"]
    check("F1 no trackers: nothing live, no FBT in the packet", f["live"] == [] and len(f["roundtrip"]) == 1, str(f["live"]))

    # standing trackers (origin-local): waist 1.0 m, feet on the floor 8 cm up (tracker on top of the foot), knees 0.5 m
    poses = {"waist": [0.0, 1.0, 0.0], "left_foot": [-0.12, 0.10, 0.02], "right_foot": [0.12, 0.10, 0.02],
             "left_knee": [-0.11, 0.50, -0.05], "right_knee": [0.11, 0.50, -0.05]}
    xr.cmd(cmd="fbt", poses=poses, calibrate=True)
    s = xr.wait(lambda s: len(s["fbt"]["live"]) == 5, 5)
    xr.cmd(cmd="fbt", poses=poses, calibrate=True)        # (calibrate once the roles are live)
    s = xr.fresh(1.0)
    f = s["fbt"]; o = s["origin"]
    check("F2 all five roles live", sorted(f["live"]) == sorted(poses), str(f["live"]))
    lf, rf = f["targets"]["l_foot"], f["targets"]["r_foot"]
    el = d2(f["LeftFoot"], lf); er = d2(f["RightFoot"], rf)
    check("F2 avatar feet on the foot trackers (horizontal ≤ 6 cm)", el < 0.06 and er < 0.06, "L %.3f R %.3f m" % (el, er))

    # F3 step + lift the left foot
    p2 = dict(poses); p2["left_foot"] = [-0.12, 0.30, -0.35]; p2["left_knee"] = [-0.11, 0.62, -0.30]
    rf0 = f["RightFoot"]
    xr.cmd(cmd="fbt", poses=p2)
    s = xr.fresh(1.0); f = s["fbt"]
    el = d2(f["LeftFoot"], f["targets"]["l_foot"]); stay = d3(f["RightFoot"], rf0)
    lift = f["LeftFoot"][1] - f["RightFoot"][1]
    check("F3 stepped left foot followed (horizontal ≤ 6 cm) and LIFTED 20 cm (±4), right foot stayed (≤ 3 cm)",
          el < 0.06 and abs(lift - 0.20) < 0.04 and stay < 0.03, "L off %.3f m, lift %.3f m, R moved %.3f m" % (el, lift, stay))

    # F4 waist sideways 25 cm
    hips0 = f["Hips"]
    p3 = dict(poses); p3["waist"] = [0.25, 1.0, 0.0]
    xr.cmd(cmd="fbt", poses=p3)
    s = xr.fresh(1.0); f = s["fbt"]
    wt = f["targets"]["waist"]
    check("F4 hips follow the waist tracker (horizontal ≤ 8 cm)", d2(f["Hips"], wt) < 0.08,
          "hips %s waist %s (was %s)" % (f["Hips"], wt, hips0))

    # F5 network round trip
    rt = f["roundtrip"]; worst = 0.0
    for k in ("waist", "l_foot", "r_foot", "l_knee", "r_knee"):
        worst = max(worst, d3(rt[k], f["targets"][k]) if k in rt else 9.0)
    check("F5 PosePack carries every tracker target (≤ 2 mm)", rt["ok"] and worst < 0.002, "worst %.4f m" % worst)

    # F7 (10-26) the waist tracker turns my BODY on its own: calibrated facing ahead, then the tracker turns 50° (head still)
    xr.cmd(cmd="fbt", poses=poses, calibrate=True); time.sleep(0.6)
    y0 = xr.fresh(0.6)["fbt"]["body_yaw"]
    p4 = dict(poses); p4["waist"] = [0.0, 1.0, 0.0, 50.0]
    xr.cmd(cmd="fbt", poses=p4)
    y1 = xr.fresh(1.2)["fbt"]["body_yaw"]
    turn = ((y1 - y0 + 180) % 360) - 180
    check("F7 turning the waist tracker 50° turns my avatar's body ~50° (head unmoved)", abs(abs(turn) - 50) < 8, "body %.1f → %.1f (%.1f°)" % (y0, y1, turn))

    # F8 (10-26) CHEST tracker on the sternum (10 cm in front of the spine): calibrated standing ⇒ my spine upright; lean the
    # waist→chest line 30° forward ⇒ my spine leans the same way, ~30°
    def ang(u, v):
        n = math.sqrt(sum(x * x for x in u)) * math.sqrt(sum(x * x for x in v))
        return math.degrees(math.acos(max(-1.0, min(1.0, sum(a * b for a, b in zip(u, v)) / n))))
    def sub(a, b): return [a[i] - b[i] for i in range(3)]
    pc = dict(poses); pc["chest"] = [0.0, 1.42, -0.10]
    xr.cmd(cmd="fbt", poses=pc); xr.wait(lambda s: "chest" in s["fbt"]["live"], 5)
    xr.cmd(cmd="fbt", poses=pc, calibrate=True); s = xr.fresh(1.0); f = s["fbt"]
    up0 = ang(sub(f["UpperChest"], f["Hips"]), [0, 1, 0])
    L = math.hypot(0.42, 0.10); a0 = math.atan2(0.10, 0.42); a1 = a0 + math.radians(30)
    pl = dict(pc); pl["chest"] = [0.0, 1.0 + L * math.cos(a1), -L * math.sin(a1)]
    xr.cmd(cmd="fbt", poses=pl); s = xr.fresh(1.0); f = s["fbt"]
    sp = sub(f["UpperChest"], f["Hips"]); lean = ang(sp, [0, 1, 0])
    tl = sub(f["targets"]["chest"], f["targets"]["waist"])
    check("F8 chest tracker: upright when calibrated (≤ 8°), a 30° lean leans my spine 30° (±8) toward the tracker (≤ 10°)",
          up0 <= 8 and abs(lean - 30) <= 8 and ang(sp, tl) <= 10, "rest %.1f°, lean %.1f°, vs tracker line %.1f°" % (up0, lean, ang(sp, tl)))

    # F6 off
    xr.cmd(cmd="fbt", poses={})
    s = xr.fresh(1.0); f = s["fbt"]
    check("F6 trackers off ⇒ nothing live, legs back to the guessed stance", f["live"] == [] and len(f["roundtrip"]) == 1)
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

#!/usr/bin/env python3
"""xr_calib.py — BODY CALIBRATION (Zeke 10-29: T-pose wingspan + touch the real floor so VR ground = real ground) vs a
simulated headset. C1 height from a 1.68 m tracked eye over a floor 12 cm above tracking zero (→ 1.67 m), C2 a T-pose 1.62 m palm-to-palm → arm_scale ≠ 1 + wingspan,
C3 a controller touching the floor 12 cm "above" tracking zero → floor offset −0.07 m, live on the PlayerBody,
C4 the avatar rebuilds with the new arm length (its _arm_len changes)."""
import sys, time, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402

def cal_mark(xr, timeout=4.0):
    n0 = len(xr.marks); xr.cmd(cmd="calib_state")
    t0 = time.time()
    while time.time() - t0 < timeout:
        xr.fresh(0.2)
        m = [x for x in xr.marks[n0:] if x.get("name") == "calib"]
        if m: return m[-1]
    return None

def run():
    xr = XR(ctrl="touch", no_palm=True, secs=120)
    R = xr.r
    s = xr.wait(lambda s: s["left"]["aim"] and s["right"]["aim"] and s["t"] > 4.0, 60)
    if not check("C0 controllers tracked", s is not None): xr.close(); return
    xr.cmd(cmd="set", section="profile", key="arm_scale", value=1.0); xr.cmd(cmd="set", section="profile", key="height_m", value=1.74)
    xr.cmd(cmd="set", section="comfort", key="floor_offset_m", value=0.0); time.sleep(2.0)
    before = cal_mark(xr)
    with R.edit():
        R.head_pos = [0.0, 1.68, 0.0]
        R.ctrl[0].pos = [-0.22, 1.05, -0.25]; R.ctrl[1].pos = [0.22, 1.05, -0.25]
    xr.cmd(cmd="calib")
    t0 = time.time()
    while time.time() - t0 < 6.0:                                # wait for it to start (the probe polls its command file)
        xr.fresh(0.2); mm = cal_mark(xr, 1.0)
        if mm and mm.get("busy"): break
    with R.edit():                                               # step 2: T-pose, 1.62 m palm to palm — held through step 2
        R.ctrl[0].pos = [-0.81, 1.45, 0.0]; R.ctrl[1].pos = [0.81, 1.45, 0.0]
    time.sleep(7.5)                                              # step 1 (3 s) + step 2 (4 s)
    with R.edit():                                               # step 3: touch the floor — tracked 0.17 m (floor really 0.12 lower)
        R.ctrl[1].pos = [0.3, 0.17, -0.3]; R.ctrl[0].pos = [-0.22, 1.05, -0.25]
    time.sleep(9.0)
    m = cal_mark(xr)
    print("before", before, "\nafter", m, flush=True)
    if not m: check("C1 calibration reported", False); xr.close(); return
    # (10-30) the height is the eyes above the REAL floor: tracked 1.68 with the floor found 12 cm above tracking zero ⇒
    # 1.56 m eyes ⇒ 1.67 m (it was 1.68/0.935 = 1.80 — the floor error baked into "your height")
    check("C1 height from the eyes above the real floor: (1.68 − 0.12) / 0.935 ≈ 1.67 m", abs(float(m["height"]) - 1.668) < 0.02, str(m["height"]))
    check("C2 T-pose span → wingspan ≈ 1.80 m and an arm scale (0.85–1.15, ≠ 1)", abs(float(m["wingspan"]) - 1.80) < 0.06 and 0.85 <= float(m["arm_scale"]) <= 1.15 and abs(float(m["arm_scale"]) - 1.0) > 0.005, "wingspan %s arm ×%s" % (m["wingspan"], m["arm_scale"]))
    check("C3 floor touched 12 cm above tracking zero → offset −0.12 m, live on the body", abs(float(m["floor"]) + 0.12) < 0.02 and abs(float(m["offset_live"]) + 0.12) < 0.02, "floor %s live %s" % (m["floor"], m["offset_live"]))
    al0 = (before or {}).get("arm_len", {}); al1 = m.get("arm_len", {})
    check("C4 my avatar rebuilt with the new arm length", bool(al0) and bool(al1) and abs(float(al1.get("L", 0)) - float(al0.get("L", 0))) > 0.005, "%s → %s" % (al0, al1))
    xr.cmd(cmd="set", section="comfort", key="floor_offset_m", value=0.0); xr.cmd(cmd="set", section="profile", key="arm_scale", value=1.0)
    xr.cmd(cmd="set", section="profile", key="height_m", value=1.74)
    time.sleep(1.5)        # (10-30) let the game READ these before it's killed: xr/data persists, and a calib run left the floor
    xr.close()             # −0.12 m / arms ×1.15 / height 1.67 saved for every later xr suite (xr/web W11 tied to my torso)

if __name__ == "__main__":
    run(); sys.exit(1 if summary() else 0)

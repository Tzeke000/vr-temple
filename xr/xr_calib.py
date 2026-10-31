#!/usr/bin/env python3
"""xr_calib.py — BODY CALIBRATION (Zeke 10-29: T-pose wingspan + touch the real floor so VR ground = real ground) vs a
simulated headset. C1 height from a 1.68 m tracked eye over a floor 12 cm above tracking zero (→ 1.67 m), C2 a T-pose 1.62 m palm-to-palm → arm_scale ≠ 1 + wingspan,
C3 a controller touching the floor 12 cm "above" tracking zero → floor offset −0.07 m, live on the PlayerBody,
C4 the avatar rebuilds with the new arm length (its _arm_len changes).
(10-31, Zeke 10-29 "done properly it works — I just didn't T-pose in time; make each step 10 s with countdown beeps on the
last 3 s before it measures; Calib is too easy to hit by accident") the poses now follow the PROMPTS at his pace: each pose is
taken LATE_S after its prompt appears (he was ~6 s late), and C5 counts the beeps, C6 = one press only ARMS it, a second
starts it, a press while running cancels it."""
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
    xr = XR(ctrl="touch", no_palm=True, secs=200)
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
    # follow the prompts like a person who's a little slow (Zeke 10-29): each pose LATE_S after its prompt shows
    LATE_S = float(os.environ.get("CALIB_LATE_S", "6.0"))
    t0 = time.time(); seen = {}; posed = set()
    while time.time() - t0 < 45.0:
        mm = cal_mark(xr, 1.0)
        if not mm: continue
        nt = mm.get("notice", "") or ""
        for k in ("2/3", "3/3"):
            if k in nt and k not in seen: seen[k] = time.time(); print("  prompt %s at +%.1f s" % (k, seen[k] - t0), flush=True)
        if "2/3" in seen and "2/3" not in posed and time.time() - seen["2/3"] >= LATE_S:
            posed.add("2/3")
            with R.edit():                                       # step 2: T-pose, 1.62 m palm to palm — held until the next prompt
                R.ctrl[0].pos = [-0.81, 1.45, 0.0]; R.ctrl[1].pos = [0.81, 1.45, 0.0]
        if "3/3" in seen and "3/3" not in posed and time.time() - seen["3/3"] >= LATE_S:
            posed.add("3/3")
            with R.edit():                                       # step 3: touch the floor — tracked 0.17 m (floor really 0.12 lower)
                R.ctrl[1].pos = [0.3, 0.17, -0.3]; R.ctrl[0].pos = [-0.22, 1.05, -0.25]
        elif "3/3" in seen and "3/3" not in posed and "2/3" in posed:
            with R.edit():                                       # between the poses: arms back down at my sides
                R.ctrl[0].pos = [-0.22, 1.05, -0.25]; R.ctrl[1].pos = [0.22, 1.05, -0.25]
        if seen and not mm.get("busy") and time.time() - t0 > 3.0: break
    print("  calibration ran %.1f s, posed %s" % (time.time() - t0, sorted(posed)), flush=True)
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
    check("C5 countdown: 3 beeps before each of the 3 measurements (9)", m.get("beeps") == 9, "beeps %s" % m.get("beeps"))
    # C6 Calib is hard to hit by accident: one press only ARMS it; a second press (within 4 s) starts it; a press while
    # it's running cancels it — and a cancelled run changes nothing
    snap = {k: m.get(k) for k in ("height", "arm_scale", "wingspan", "floor")}
    with R.edit():
        R.ctrl[0].pos = [-0.22, 1.05, -0.25]; R.ctrl[1].pos = [0.22, 1.05, -0.25]
    n = len(xr.marks); xr.cmd(cmd="calib_press"); time.sleep(2.0); a1 = cal_mark(xr)
    one_press_idle = bool(a1) and not a1.get("busy")
    xr.cmd(cmd="calib_press"); time.sleep(1.0); a2 = cal_mark(xr)
    started = bool(a2) and bool(a2.get("busy"))
    with R.edit(): R.ctrl[0].pos = [-0.9, 1.45, 0.0]; R.ctrl[1].pos = [0.9, 1.45, 0.0]   # (a different span: must NOT be saved)
    xr.cmd(cmd="calib_press"); time.sleep(1.0); a3 = cal_mark(xr)
    time.sleep(10.0); a4 = cal_mark(xr)
    kept = bool(a4) and all(a4.get(k) == snap[k] for k in snap)
    check("C6 one Calib press only arms it; a 2nd press starts it; a press while running cancels it, nothing saved",
          one_press_idle and started and bool(a3) and not a3.get("busy") and kept,
          "1 press busy=%s · 2nd busy=%s · cancel busy=%s · kept %s (%s → %s)" % ((a1 or {}).get("busy"), (a2 or {}).get("busy"),
                                                                              (a3 or {}).get("busy"), kept, snap, {k: (a4 or {}).get(k) for k in snap}))
    xr.cmd(cmd="set", section="comfort", key="floor_offset_m", value=0.0); xr.cmd(cmd="set", section="profile", key="arm_scale", value=1.0)
    xr.cmd(cmd="set", section="profile", key="height_m", value=1.74)
    time.sleep(1.5)        # (10-30) let the game READ these before it's killed: xr/data persists, and a calib run left the floor
    xr.close()             # −0.12 m / arms ×1.15 / height 1.67 saved for every later xr suite (xr/web W11 tied to my torso)

if __name__ == "__main__":
    run(); sys.exit(1 if summary() else 0)

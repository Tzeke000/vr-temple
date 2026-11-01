#!/usr/bin/env python3
"""xr_button.py — BUTTONS FIRE WHEN THE FINGER IS THERE (field test P1 10-26: "buttons trigger ~3 in before the fingertip
reaches"). Point the right index finger straight down above the nearest push-button, lower it slowly; when the button fires,
the real fingertip (palm pose + 9.5 cm along the fingers) must be AT the cap (between 3 cm into it and 1 cm above its top).
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary, quat_axis_angle  # noqa: E402


def to_stage(v, yaw):
    c, s = math.cos(-yaw), math.sin(-yaw)
    return [c * v[0] + s * v[2], v[1], -s * v[0] + c * v[2]]


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=120)
    R = xr.r
    s = xr.wait(lambda s: s["right"]["aim"] and s["t"] > 4.0, 60)
    if not check("B0 rig up", s is not None):
        xr.close(); return
    n = len(xr.marks); xr.cmd(cmd="btn")
    t0 = time.time(); mk = None
    while time.time() - t0 < 5 and mk is None:
        xr.poll(); mm = [m for m in xr.marks[n:] if m.get("name") == "btn"]; mk = mm[0] if mm else None; time.sleep(0.05)
    if not check("B1 a push-button nearby", mk is not None and "top" in mk, str(mk)):
        xr.close(); return
    top = mk["top"]
    # fingers straight down: find the controller pitch that points the palm's −Z most downward
    best = None
    for a in range(-150, 31, 10):
        with R.edit(): R.ctrl[1].rot = quat_axis_angle((1, 0, 0), a)
        st = xr.fresh(0.25)
        down = st["palm_r_z"][1]                      # palm +Z · up; fingers (−Z) point down when this is max
        if best is None or down > best[1]: best = (a, down)
    with R.edit(): R.ctrl[1].rot = quat_axis_angle((1, 0, 0), best[0])
    fired = press(xr, R, top)
    check("B2 the button fires when the fingertip is AT the cap (−3 cm … +1 cm of its top)",
          fired is not None and -0.03 <= fired["tip_above_top"] <= 0.01, "pitch %d°, fired %s" % (best[0], fired))
    # (pedcap 11-01) the water bar's FLUSH REFILL cap (top level with the stone, 1.2 cm travel): the same fingertip press
    n = len(xr.marks); xr.cmd(cmd="btn", flush=True)
    t0 = time.time(); mk = None
    while time.time() - t0 < 5 and mk is None:
        xr.poll(); mm = [m for m in xr.marks[n:] if m.get("name") == "btn"]; mk = mm[0] if mm else None; time.sleep(0.05)
    if mk is not None and "top" in mk:
        fired = press(xr, R, mk["top"])
        check("B3 the FLUSH REFILL cap fires when the fingertip is AT it (−3 cm … +1 cm of its top)",
              fired is not None and -0.03 <= fired["tip_above_top"] <= 0.01, "%s, fired %s" % (mk, fired))
    else:
        check("B3 the FLUSH REFILL cap fires when the fingertip is AT it", False, "no flush button: %s" % mk)
    xr.close()


def press(xr, R, top):
    """fingertip 6 cm over the cap's centre, then lowered 2 mm a step → the btn_fired mark (or None)"""
    st = xr.fresh(0.3)
    # put the fingertip 6 cm above the cap's centre
    for _ in range(4):
        st = xr.fresh(0.25)
        tip = st["palm_r_tip"]
        d = to_stage([top[0] - tip[0], top[1] + 0.06 - tip[1], top[2] - tip[2]], st["yaw"])
        with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[k] + d[k] for k in range(3)]
    n = len(xr.marks)
    fired = None
    for k in range(60):                                # lower 2 mm per step (~6 cm/s)
        with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[0], R.ctrl[1].pos[1] - 0.002, R.ctrl[1].pos[2]]
        time.sleep(0.035)
        xr.poll()
        mm = [m for m in xr.marks[n:] if m.get("name") == "btn_fired"]
        if mm: fired = mm[0]; break
    return fired


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

#!/usr/bin/env python3
"""xr_remount.py — HEADSET OFF + BACK ON (Zeke 10-29 01:45 on Quest 3 via SteamVR: "after taking the headset off and
putting it back on the game thinks I'm CROUCHED forever, and turned away, though I'm standing").

Stage: a standing 1.74 m player (eyes 1.62 m), then the headset comes off — lowered, set on the FLOOR face-down for a few
seconds — and goes back on. Checks (eye height = head y − the floor under the body):
  R1 baseline: standing eye height ≈ 1.62 m
  R2 plain off/on (tracking honest): the eyes come back to standing height (the body capsule re-grows)
  R3 off/on where the runtime brings tracking back with the FLOOR 30 cm off (what Quest/SteamVR re-mounts do) AND fires a
     recentre while the headset is still in his hands, turned away: within a few seconds of the re-mount the game
     re-baselines — standing eye height again, not crouched forever
  R4 …and "turned away" is undone: the view's forward (the yaw the game sees) matches the forward he had before removal
     (no recentre latched on the off-head pose)
  R5 a REAL crouch while wearing it stays a crouch (the re-baseline must not fire on a normal squat)
  R6 the manual path: Settings ▸ Comfort "I'm standing" puts a view that drifted 25 cm low (no event to detect) back
  R7 a tracking JUMP with no off/on event at all (floor 25 cm + 90° of yaw + 0.5 m in one tick): re-anchored too
  R8 putting it back on SITTING (eyes at 70 % of standing) is left alone — no standing-height boost
Measured on the pre-10-30 code: R1 1.687 (XR Tools' first-frame calibration), R3 1.307 = crouched forever, R4 turned 60°
away, R6 'I'm standing' did nothing, R7 not re-anchored.
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary, quat_axis_angle  # noqa: E402

EYE = 1.62


def eye_h(s):
    return s["head"][1] - s["body"]["pos"][1]


def fwd_yaw(s):
    f = s["head_fwd"]
    return math.degrees(math.atan2(-f[0], -f[2]))


def settle(xr, secs):
    t0 = time.time()
    while time.time() - t0 < secs:
        xr.poll(); time.sleep(0.05)
    return xr.fresh(0.1)


def take_off(xr, R, recenter=False, floor_shift=0.0, back_yaw=0.0):
    """lift it off, lower it to the floor face-down, leave it, pick it up, put it on (floor_shift: the runtime's floor
    comes back that much higher — tracked eye height drops by it; back_yaw: tracking yaw comes back rotated)"""
    with R.edit():
        R.head_pos = [0.0, 1.45, -0.15]; R.head_rot = quat_axis_angle((1, 0, 0), -50)
    time.sleep(0.4)
    with R.edit():
        R.head_pos = [0.25, 0.9, -0.35]; R.head_rot = quat_axis_angle((0, 1, 0), 140)
    time.sleep(0.4)
    xr.cmd(cmd="headset", worn=False)                 # the runtime's presence / session drop (Quest proximity sensor)
    with R.edit():
        R.head_pos = [0.3, 0.06, -0.5]; R.head_rot = quat_axis_angle((1, 0, 0), 90)     # on the floor, face down
    time.sleep(3.0)
    with R.edit():
        R.head_pos = [0.1, 1.2, -0.2]; R.head_rot = quat_axis_angle((0, 1, 0), 120)
    time.sleep(0.3)
    if recenter:
        xr.cmd(cmd="headset", recenter=True)          # a recentre fired while it's still in his hands, turned away
        time.sleep(0.5)
    with R.edit():
        R.head_pos = [0.0, EYE - floor_shift, 0.0]; R.head_rot = quat_axis_angle((0, 1, 0), back_yaw)
    xr.cmd(cmd="headset", worn=True)


def ramp(xr, R, dy, secs=1.2):
    """move the head vertically like a person does (≤ 2 cm per sim packet), not in one teleport"""
    n = max(1, int(secs / 0.03))
    for _ in range(n):
        with R.edit():
            R.head_pos = [R.head_pos[0], R.head_pos[1] + dy / n, R.head_pos[2]]
        time.sleep(0.03)


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=200)
    R = xr.r
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0, 60)
    if not check("R0 rig up", s is not None):
        xr.close(); return
    xr.cmd(cmd="set", section="profile", key="height_m", value=1.74)
    xr.cmd(cmd="set", section="comfort", key="floor_offset_m", value=0.0)
    xr.cmd(cmd="headset", jump_detect=True)
    s = settle(xr, 2.5)
    e0, y0 = eye_h(s), fwd_yaw(s)
    check("R1 standing eye height ≈ 1.62 m (no first-frame XR Tools 'calibration' over the floor offset)", abs(e0 - EYE) < 0.03, "%.3f" % e0)

    take_off(xr, R)
    s = settle(xr, 3.0)
    check("R2 plain off/on: eyes back at standing height", abs(eye_h(s) - e0) < 0.06, "%.3f (was %.3f)" % (eye_h(s), e0))

    take_off(xr, R, recenter=True, floor_shift=0.30, back_yaw=60.0)
    s = settle(xr, 4.0)
    check("R3 re-mount with the runtime floor 30 cm off + a recentre mid-air: standing again (not crouched forever)",
          abs(eye_h(s) - e0) < 0.06, "%.3f (was %.3f)" % (eye_h(s), e0))
    dy = (fwd_yaw(s) - y0 + 180) % 360 - 180
    check("R4 not turned away: forward back where it was (≤ 15°)", abs(dy) <= 15, "yaw %.1f° vs %.1f° (Δ %.1f°)" % (fwd_yaw(s), y0, dy))

    ramp(xr, R, -0.6)                                 # a real squat with the headset on
    s = settle(xr, 3.0)
    ramp(xr, R, +0.6)
    s2 = settle(xr, 2.0)
    check("R5 a real squat stays a squat, standing back up = standing", eye_h(s) < e0 - 0.45 and abs(eye_h(s2) - e0) < 0.06,
          "squat %.3f, up %.3f" % (eye_h(s), eye_h(s2)))

    # R6: the manual path — tracking floor wrong with NO headset event at all (nothing to detect): 'stand' recalibrates
    ramp(xr, R, -0.25, 2.0)
    s = settle(xr, 1.5)
    latched = eye_h(s)
    xr.cmd(cmd="headset", stand=True)
    s = settle(xr, 2.5)
    check("R6 manual 'I'm standing' recalibrate: a 25 cm-low view back to standing", latched < e0 - 0.15 and abs(eye_h(s) - e0) < 0.06,
          "before %.3f after %.3f" % (latched, eye_h(s)))

    # R7: a pure tracking jump — no presence/session/recentre event at all
    s = settle(xr, 2.0); e0, y0 = eye_h(s), fwd_yaw(s)
    with R.edit():
        R.head_pos = [R.head_pos[0] + 0.5, R.head_pos[1] - 0.25, R.head_pos[2]]
        R.head_rot = quat_axis_angle((0, 1, 0), 90)
    s = settle(xr, 3.0)
    dy = (fwd_yaw(s) - y0 + 180) % 360 - 180
    check("R7 a tracking jump (no event): height + view re-anchored", abs(eye_h(s) - e0) < 0.06 and abs(dy) <= 15,
          "eye %.3f (was %.3f), yaw Δ %.1f°" % (eye_h(s), e0, dy))

    # R8: back on while SITTING (tracking honest): no boost
    s = settle(xr, 1.0); e0 = eye_h(s)
    xr.cmd(cmd="headset", worn=False)
    time.sleep(1.0)
    with R.edit():
        R.head_pos = [R.head_pos[0], R.head_pos[1] - 0.30 * EYE, R.head_pos[2]]
    xr.cmd(cmd="headset", worn=True)
    s = settle(xr, 3.0)
    check("R8 back on sitting (eyes 70 %): left alone", abs(eye_h(s) - (e0 - 0.30 * EYE)) < 0.06,
          "%.3f (sitting would be %.3f)" % (eye_h(s), e0 - 0.30 * EYE))
    n = len(xr.marks); xr.cmd(cmd="headset"); xr.fresh(0.5)
    print("last re-anchor:", [m for m in xr.marks[n:] if m.get("name") == "headset"], flush=True)
    xr.cmd(cmd="set", section="comfort", key="floor_offset_m", value=0.0); time.sleep(1.0)
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

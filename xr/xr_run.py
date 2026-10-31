#!/usr/bin/env python3
"""xr_run.py — RUNNING (Zeke 10-26: arm-swing sprint + joystick sprint; Settings: arm-swing / joystick / BOTH).

R1 BOTH (default), no stick: pump both arms (anti-phase, ±0.22 m at 1.6 Hz ≈ 2.2 m/s peak hand speed) → I run ≥ 4 m/s
R2 a single jab / a two-hand clap / one arm waving → I don't move (< 0.3 m/s)
R3 stick forward = walk (≈ move_speed 3.0); stick forward + left stick CLICK = sprint (≥ 5.5 m/s)
R4 stick forward + pumping → the faster of the two (≥ 4 m/s), never added (≤ sprint_speed + 0.3)
R5 mode "joystick": pumping arms with no stick → no movement
R6 stop pumping → back to standing within ~1 s
R1b (10-31, Zeke 10-28 "must be walking before you can run"): pumping with the stick IDLE → no movement (setting
    run_needs_stick, default on); R1 = the same pump with the setting off still runs (the old arm-swing-only mode)
R7 (10-31, Zeke 10-28 "a quick turn reads as arm-pumping and shoves me"): walking on the stick, quick BODY TWISTS
   (head + both hands swing round together, ±45° at 2.5 Hz for 1.6 s) → no boost above walking pace
R8 (10-31, "even a WAVE moved me" / "raising a hand above my head triggered the run"): walking, one hand waving ABOVE the head
   while the other swings a little at the side → no boost
"""
import math
import sys
import threading
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402
from remote import quat_axis_angle  # noqa: E402


def hspeed(s): v = s["body"]["vel"]; return math.hypot(v[0], v[2])


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=200)
    R = xr.r
    xr.cmd(cmd="set", section="powers", key="power", value="")
    xr.cmd(cmd="set", section="comfort", key="run_mode", value="both")
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0, 60)
    if not check("R0 rig up", s is not None):
        xr.close(); return
    base = [[-0.22, 1.05, -0.25], [0.22, 1.05, -0.25]]
    OPEN = [0.0, 0.05, -150.0]                       # the city avenue (CITY_POS z −190 + 40): open ground ahead along −Z

    def to_open():
        with R.edit(): R.ctrl[0].stick = [0.0, 0.0]
        xr.cmd(cmd="origin", pos=OPEN); time.sleep(0.9)
    stop = threading.Event()

    def pump(amp=0.22, hz=1.6, both=True, secs=4.0):
        stop.clear()
        t0 = time.time()
        while time.time() - t0 < secs and not stop.is_set():
            t = time.time() - t0
            ph = math.sin(2 * math.pi * hz * t)
            with R.edit():
                R.ctrl[0].pos = [base[0][0], base[0][1] + 0.08 * ph, base[0][2] - amp * ph]
                if both:
                    R.ctrl[1].pos = [base[1][0], base[1][1] - 0.08 * ph, base[1][2] + amp * ph]
            time.sleep(1 / 120.0)
        with R.edit():
            R.ctrl[0].pos = list(base[0]); R.ctrl[1].pos = list(base[1])

    def peak_speed(fn, secs, mid=(0.45, 0.9)):
        """peak, and the mean over the MIDDLE of the run (fractions of secs) — not the wind-down after it stops"""
        th = threading.Thread(target=fn); th.start()
        pk = 0.0; t0 = time.time(); mids = []
        while time.time() - t0 < secs:
            xr.poll(); v = hspeed(xr.last); pk = max(pk, v)
            if mid[0] * secs <= time.time() - t0 <= mid[1] * secs: mids.append(v)
            time.sleep(0.03)
        th.join()
        return pk, (sum(mids) / max(1, len(mids)))

    # R1b (default: arms are the throttle only while the stick walks)
    to_open()
    pk, _ = peak_speed(lambda: pump(secs=3.0), 3.2)
    check("R1b pumping with the stick IDLE → no movement (must be walking before you can run; default)", pk < 0.3, "peak %.2f m/s" % pk)
    # R1 (the setting off: the old arm-swing-only running)
    xr.cmd(cmd="set", section="comfort", key="run_needs_stick", value=False); time.sleep(0.3)
    to_open()
    pk, steady = peak_speed(lambda: pump(secs=4.0), 4.2)
    print("  run state:", xr.last.get("run"), flush=True)
    check("R1 arm-swing pumping (no stick, run_needs_stick off) → running ≥ 4 m/s", steady >= 4.0, "peak %.2f, steady %.2f m/s" % (pk, steady))
    # R6
    time.sleep(1.2); v6 = hspeed(xr.fresh(0.1))
    check("R6 stop pumping → stopped within ~1 s (< 0.3 m/s)", v6 < 0.3, "%.2f m/s" % v6)

    # R2 jab, clap, one-arm wave
    def jab():
        for k in range(12):
            with R.edit(): R.ctrl[1].pos = [base[1][0], base[1][1] + 0.2, base[1][2] - 0.04 * k]
            time.sleep(1 / 90.0)
        time.sleep(0.4)
    def clap():
        for rep in range(3):
            for k in range(10):
                f = k / 9.0
                with R.edit():
                    R.ctrl[0].pos = [base[0][0] + 0.2 * f, base[0][1] + 0.2, base[0][2] - 0.1]
                    R.ctrl[1].pos = [base[1][0] - 0.2 * f, base[1][1] + 0.2, base[1][2] - 0.1]
                time.sleep(1 / 90.0)
            time.sleep(0.1)
    for name, fn in (("jab", jab), ("clap", clap), ("one-arm wave", lambda: pump(both=False, secs=2.5))):
        pk, _ = peak_speed(fn, 2.8)
        with R.edit(): R.ctrl[0].pos = list(base[0]); R.ctrl[1].pos = list(base[1])
        check("R2 %s → no movement (< 0.3 m/s)" % name, pk < 0.3, "peak %.2f m/s" % pk)
        time.sleep(0.6)

    xr.cmd(cmd="set", section="comfort", key="run_needs_stick", value=True); time.sleep(0.3)
    # R3 stick walk / stick sprint
    to_open()
    with R.edit(): R.ctrl[0].stick = [0.0, 1.0]
    time.sleep(1.2); vw = hspeed(xr.fresh(0.1))
    with R.edit(): R.ctrl[0].b["thumbstick_click"] = True
    time.sleep(1.3); vs = hspeed(xr.fresh(0.1))
    print("  run state (sprint):", xr.last.get("run"), flush=True)
    with R.edit(): R.ctrl[0].b["thumbstick_click"] = False
    check("R3 stick = walk (~3 m/s), stick + left-stick click = sprint (≥ 5.5 m/s)", 2.5 < vw < 3.5 and vs >= 5.5, "walk %.2f, sprint %.2f" % (vw, vs))
    # R4 stick + pumping (from a fresh spot: the sprint above may have run me into a wall)
    to_open()
    with R.edit(): R.ctrl[0].stick = [0.0, 1.0]
    pk, steady = peak_speed(lambda: pump(secs=1.6), 1.7, mid=(0.5, 0.95))
    check("R4 stick + pumping → the faster (≥ 4 m/s), never added (≤ 6.3)", 4.0 <= steady and pk <= 6.3, "peak %.2f, steady %.2f" % (pk, steady))
    with R.edit(): R.ctrl[0].stick = [0.0, 0.0]
    time.sleep(1.2)

    # R7 a quick body turn while walking
    def rot_y(p, a):                                   # rotate an origin-local point about the head's vertical axis
        c, sn = math.cos(a), math.sin(a)
        return [c * p[0] + sn * p[2], p[1], -sn * p[0] + c * p[2]]
    def turn():
        t0 = time.time()
        while time.time() - t0 < 1.6:                    # twisting round to look about: ±45° back and forth, 0.2 s per half
            a = math.radians(45.0) * math.sin(2 * math.pi * 2.5 * (time.time() - t0))
            with R.edit():
                R.head_rot = quat_axis_angle((0, 1, 0), math.degrees(a))
                R.ctrl[0].pos = rot_y(base[0], a); R.ctrl[1].pos = rot_y(base[1], a)
            time.sleep(1 / 120.0)
        with R.edit():
            R.head_rot = (0.0, 0.0, 0.0, 1.0); R.ctrl[0].pos = list(base[0]); R.ctrl[1].pos = list(base[1])
    def wave_up():
        t0 = time.time()
        while time.time() - t0 < 2.4:
            t = time.time() - t0; ph = math.sin(2 * math.pi * 2.0 * t)
            with R.edit():
                R.ctrl[1].pos = [0.25 + 0.18 * ph, 1.75, -0.15 + 0.08 * ph]                # right hand waving above my head
                R.ctrl[0].pos = [base[0][0], base[0][1] - 0.03 * ph, base[0][2] + 0.06 * ph]   # left hand loose at my side
            time.sleep(1 / 120.0)
        with R.edit(): R.ctrl[0].pos = list(base[0]); R.ctrl[1].pos = list(base[1])
    for name, fn, secs in (("R7 quick body twists (±45°, 2.5 Hz, 1.6 s)", turn, 1.8), ("R8 one hand waving above my head", wave_up, 2.6)):
        to_open()
        with R.edit(): R.ctrl[0].stick = [0.0, 1.0]
        time.sleep(1.0)
        pk, _ = peak_speed(fn, secs, mid=(0.0, 1.0))
        with R.edit(): R.ctrl[0].stick = [0.0, 0.0]
        check("%s while walking on the stick → no boost (peak ≤ 3.3 m/s, walking ≈ 3)" % name, pk <= 3.3, "peak %.2f m/s" % pk)
        time.sleep(1.0)
    # R5 joystick-only mode
    to_open()
    xr.cmd(cmd="set", section="comfort", key="run_mode", value="joystick")
    time.sleep(0.3)
    pk, _ = peak_speed(lambda: pump(secs=3.0), 3.2)
    check("R5 mode joystick: pumping arms alone → no movement", pk < 0.3, "peak %.2f m/s" % pk)
    xr.cmd(cmd="set", section="comfort", key="run_mode", value="both")
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

#!/usr/bin/env python3
"""xr_mirror.py — the MIRROR in stereo (Zeke+Vale P0 10-26: "zooms with distance, a moving 3-D picture, wrong angle").

R1 each eye's reflected camera draws a point's mirror image exactly where the line eye → image crosses the glass
   (plane-mirror optics) — at 0.8, 2.0 and 4.0 m from the glass (≤ 2 mm on the glass)
R2 the two eyes see DIFFERENT images (stereo disparity > 0 for points in front of the glass), and the right-eye view renders
R3 both eye images saved to /tmp/iris_mirror_<dist>_[LR].png (look at them)
R4 (10-31, Zeke 10-28/29 "at a specific angle the mirror FREEZES into a still picture") standing 0.3 m and 1.0 m from the glass,
   head swept over yaw −70…70° × pitch −50…30°: wherever ANY of the glass is inside either eye's real view, the mirror is
   rendering live — never a stopped viewport showing its last frame; and when it isn't rendering, the glass is plain dark
   glass (no stale picture)
R4b the OLD test (5 points vs the camera's nominal frustum) misses some of those views — the freeze reproduced
R5 looking away from it, it stops rendering (the per-player render budget is kept; ≤ 20 % conservative edge views up close)
"""
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402
from remote import quat_axis_angle, quat_mul  # noqa: E402


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=120)
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0, 60)
    if not check("R0 rig up", s is not None):
        xr.close(); return
    for dist in (0.8, 2.0, 4.0):
        n = len(xr.marks)
        xr.cmd(cmd="mirror", stand=dist, path="/tmp/iris_mirror_%s" % str(dist).replace(".", "_"))
        t0 = time.time(); m = None
        while time.time() - t0 < 15 and m is None:
            xr.poll()
            ms = [x for x in xr.marks[n:] if x.get("name") == "mirror"]
            m = ms[0] if ms else None
            time.sleep(0.2)
        if not check("R1 %.1f m: optics exact per eye (≤ 2 mm on the glass)" % dist, m is not None and m.get("worst_m", 9) < 0.002, str(m)):
            continue
        check("R2 %.1f m: stereo — eyes differ (disparity > 0), right eye renders, IPD sane" % dist,
              min(m["disparity_m"]) > 0.001 and m["right_on"] and 0.045 < m["ipd"] < 0.085,
              "disparity %s m, ipd %.4f, right_on %s" % (m["disparity_m"], m["ipd"], m["right_on"]))
    vis_sweep(xr)
    xr.close()


def mark(xr, name, timeout=10, **kw):
    n = len(xr.marks)
    xr.cmd(**kw)
    t0 = time.time()
    while time.time() - t0 < timeout:
        xr.poll()
        ms = [x for x in xr.marks[n:] if x.get("name") == name]
        if ms:
            return ms[0]
        time.sleep(0.05)
    return None


def vis_sweep(xr):
    seen = frozen = stale = old_miss = away = away_on = 0
    bad = []
    for stand in (0.3, 1.0):
        with xr.r.edit():
            xr.r.head_pos = [0.0, 1.62, 0.0]; xr.r.head_rot = (0.0, 0.0, 0.0, 1.0)
        mark(xr, "mirror_vis", cmd="mirror_vis", stand=stand)
        for pitch in (-50, -25, 0, 30):
            for yaw in list(range(-70, 71, 10)) + [130, 180]:
                with xr.r.edit():
                    xr.r.head_rot = quat_mul(quat_axis_angle((0, 1, 0), yaw), quat_axis_angle((1, 0, 0), pitch))
                time.sleep(0.15)
                m = mark(xr, "mirror_vis", cmd="mirror_vis")
                if m is None:
                    bad.append("no reply"); continue
                if m["truth"]:
                    seen += 1
                    if not (m["active"] and m["updating"] and m["live_mat"]):
                        frozen += 1; bad.append((stand, yaw, pitch, m))
                    if not m["old5"]:
                        old_miss += 1
                else:
                    away += 1
                    away_on += 1 if m["updating"] else 0
                if not m["updating"] and m["live_mat"]:
                    stale += 1; bad.append(("stale", stand, yaw, pitch))
    print("mirror_vis: %d views see glass, %d of them not rendering live; old 5-point test missed %d; %d views away (%d rendering); "
          "%d stale pictures" % (seen, frozen, old_miss, away, away_on, stale))
    check("R4 every view that sees any of the glass (0.3 m + 1.0 m, yaw ±70°, pitch −50…30°) renders it LIVE, and no "
          "stopped mirror shows a stale picture", seen > 20 and frozen == 0 and stale == 0, str(bad[:4]))
    check("R4b the old 5-point test would have frozen some of those views (%d) — the bug reproduced" % old_miss, old_miss > 0)
    # the test is CONSERVATIVE (a frustum plane must have all 4 corners outside it): 0.3 m from a 1.6 m-wide glass, looking up
    # and sideways past it, it can't prove it hidden and renders a frame it didn't need (measured 10-31: 2 of 6 such views at
    # 0.3 m, 0 of 8 at 1.0 m) — the safe direction; everything else away must stop
    check("R5 looking away it stops rendering (%d of %d away views rendered; ≤ 20 %% allowed: conservative edge views up close)"
          % (away_on, away), away >= 8 and away_on <= 0.2 * away)


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

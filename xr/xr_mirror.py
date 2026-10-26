#!/usr/bin/env python3
"""xr_mirror.py — the MIRROR in stereo (Zeke+Vale P0 10-26: "zooms with distance, a moving 3-D picture, wrong angle").

R1 each eye's reflected camera draws a point's mirror image exactly where the line eye → image crosses the glass
   (plane-mirror optics) — at 0.8, 2.0 and 4.0 m from the glass (≤ 2 mm on the glass)
R2 the two eyes see DIFFERENT images (stereo disparity > 0 for points in front of the glass), and the right-eye view renders
R3 both eye images saved to /tmp/iris_mirror_<dist>_[LR].png (look at them)
"""
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402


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
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

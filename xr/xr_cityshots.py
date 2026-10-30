#!/usr/bin/env python3
"""xr_cityshots.py — stills of the big city (10-29) from an outside camera (xr_probe `shot`) → /tmp/cityshots/*.png
   python3 xr_cityshots.py [phase=0.3]      (informational; look at them DOWNSCALED)"""
import os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR  # noqa: E402

CITY = (0.0, 0.0, -190.0)
def city(x, y, z): return [x + CITY[0], y + CITY[1], z + CITY[2]]
SHOTS = [   # name, rig origin (world), camera at (rel), look at (rel)
    ("overview", city(0, 0, -100), [0, 170, 140], [0, 30, -170]),
    ("donut", city(0, 0, -150), [0, 92, 0], [0, 98, -57]),
    ("kowloon", city(-250, 0, -256.5), [0, 1.7, 0], [60, 10, 0]),
    ("alley_run", city(-198, 0, -60), [0, 12, 0], [0, 14, -60]),
    ("site", city(231, 0, -20), [0, 50, 0], [-26, 75, -100]),
    ("interstate", city(-150, 9.1, -335), [0, 1.7, 0], [60, 5, 0]),
    ("wheel", city(-20, 0, -360), [0, 15, 0], [-100, 45, -25]),
    ("precinct", city(185, 0, 48), [0, 2.5, 0], [40, 1.5, -3]),
    ("bridge", city(75, 19.1, -372), [0, 2.0, 0], [0, 28, -80]),
    ("north_street", city(30, 0, -170), [0, 1.7, 0], [0, 40, -60]),
]
def run():
    phase = float(sys.argv[1]) if len(sys.argv) > 1 else 0.3
    os.makedirs("/tmp/cityshots", exist_ok=True)
    xr = XR(ctrl="touch", no_palm=True, secs=300)
    xr.wait(lambda s: s["left"]["aim"] and s["t"] > 6.0, 90)
    xr.cmd(cmd="phase", value=phase); time.sleep(1.0)
    for name, at, cam, look in SHOTS:
        xr.cmd(cmd="origin", pos=at, yaw=0.0); time.sleep(2.5)
        n = len(xr.marks)
        xr.cmd(cmd="shot", path="/tmp/cityshots/%s.png" % name, at=cam, look=look, size=[800, 450], fov=60)
        t0 = time.time()
        while time.time() - t0 < 20:
            xr.poll()
            if any(m.get("name") == "shot" for m in xr.marks[n:]): break
            time.sleep(0.2)
        print("shot", name, os.path.exists("/tmp/cityshots/%s.png" % name), flush=True)
    xr.close()
if __name__ == "__main__":
    run()

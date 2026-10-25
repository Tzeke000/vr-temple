#!/usr/bin/env python3
"""xr_eyeshots.py OUTDIR — MY EYE through the VR renderer: the game in VR against the simulated headset (Monado, 72 Hz,
Vulkan on the V100; xr_session turns glow off like on Zeke's Quest), a copy of me 1 m in front of the player, stills
from the probe's outside camera at the player's eye height — day and night. Then eyestats.py on them."""
import os, sys, time, subprocess
sys.path.insert(0, "/data/projects/vr_iris/harness/xr")
from xrlib import XR
out = os.path.abspath(sys.argv[1]); os.makedirs(out, exist_ok=True)
xr = XR(ctrl="touch", no_palm=True, secs=200)
xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0, 90)
for phase, ph in (("day", 0.2), ("night", 0.74)):
    xr.cmd(cmd="phase", value=ph)
    xr.cmd(cmd="iris", at=[0.0, 1.55, -1.0], face=[0.0, 1.57, 0.0])
    time.sleep(2.0)
    for view, at in (("front", [0.0, 1.57, 0.0]), ("34", [0.55, 1.6, -0.15])):
        path = os.path.join(out, "iris_eye_xr_%s_%s.png" % (phase, view))
        n = len(xr.marks)
        xr.cmd(cmd="shot", path=path, at=at, look=[0.0, 1.55, -1.0], fov=32, size=[900, 900])
        xr.wait(lambda s: len(xr.marks) > n, 30)
        print("shot", path, os.path.exists(path), flush=True)
xr.close()
subprocess.run([sys.executable, "/data/projects/vr_iris/harness/eye/eyestats.py", out])

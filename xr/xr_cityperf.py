#!/usr/bin/env python3
"""xr_cityperf.py — RENDER COST of the city in VR (10-29, Zeke's 8x city: "performance is a hard constraint").

The game in VR against the simulated headset (Monado null compositor, 72 Hz, the V100 rendering both eyes). At each
VANTAGE the probe holds me there and measures 240 frames (xr_probe.gd `perf`): GPU + CPU render ms (mean/p95/max),
process + physics step ms, and what the frame drew (draw calls / objects / primitives — the GPU-independent numbers;
the tower renders the real headset view at Quest resolution, the V100 only stands in).

    python3 xr_cityperf.py [out.json]      (~3 min)   →  a table + run/cityperf_last.json
    CITYPERF_BASE=run/cityperf_base.json python3 xr_cityperf.py   → also the checks against a saved baseline:
  CP1 every vantage: GPU mean ≤ 1.5 × the baseline's WORST vantage (never halves the headroom)
  CP2 every vantage: draw calls ≤ 2 × the baseline's worst vantage
  CP3 every vantage: process step p95 ≤ baseline worst p95 + 2 ms (no new per-frame script cost)
"""
import json
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402

CITY = (0.0, 0.0, -190.0)          # world.gd CITY_POS


def city(x, y, z): return [x + CITY[0], y + CITY[1], z + CITY[2]]


# tag, world pos (feet), yaw (rad; 0 = facing −Z = north, +π/2 = facing −X = west)
VANTAGE = [
    ("temple_spawn", [0.0, 0.0, 10.0], 0.0),
    ("avenue_street", city(0, 0.05, 70), 0.0),
    ("avenue_high", city(0, 110, 95), 0.0),
    ("high_west", city(0, 110, 95), math.pi / 2),
    ("high_east", city(0, 110, 95), -math.pi / 2),
    ("downtown_alley", city(90.5, 0.05, 30), 0.0),
    ("north_street", city(0, 0.05, -150), 0.0),           # the big city's middle (empty ground before it)
    ("north_high", city(0, 140, -150), 0.0),
    ("north_high_back", city(0, 140, -300), math.pi),     # far north looking back south over everything
    ("kowloon_street", city(-250, 0.05, -256.5), -math.pi / 2),
    ("kowloon_alley", city(-198, 0.05, -100), 0.0),
    ("interstate", city(-150, 9.1, -335), -math.pi / 2),
    ("site_high", city(231, 100, -60), 0.0),
    ("precinct", city(200, 0.05, 48), -math.pi / 2),
    ("wheel", city(-120, 2.0, -360), 0.0),
    ("bridge", city(75, 19.1, -380), 0.0),
]


def run():
    out_path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "run", "cityperf_last.json")
    xr = XR(ctrl="touch", no_palm=True, secs=420)
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 6.0, 90)
    if not check("CP0 rig up", s is not None):
        xr.close(); return
    time.sleep(4.0)
    res = {}
    for tag, pos, yaw in VANTAGE:
        n = len(xr.marks)
        xr.cmd(cmd="perf", tag=tag, pos=pos, yaw=yaw, frames=240, warm=90)
        t0 = time.time(); m = None
        while time.time() - t0 < 60 and m is None:
            xr.poll()
            ms = [x for x in xr.marks[n:] if x.get("name") == "perf"]
            m = ms[0] if ms else None
            time.sleep(0.25)
        if m is None:
            print("info %s: no perf line" % tag, flush=True); continue
        res[tag] = m
        print("info %-16s fps %5.1f  gpu %5.2f/%5.2f ms  cpu %5.2f  proc %5.2f/%5.2f  phys %5.2f  draws %5d  objs %5d  prims %8d" % (
            tag, m["fps"], m["gpu"][0], m["gpu"][1], m["cpu"][0], m["proc"][0], m["proc"][1], m["phys"][0],
            m["draws"][0], m["objs"][0], m["prims"][0]), flush=True)
    xr.close()
    with open(out_path, "w") as f:
        json.dump(res, f, indent=1)
    base = os.environ.get("CITYPERF_BASE")
    if base and os.path.exists(base) and res:
        b = json.load(open(base))
        bg = max(v["gpu"][0] for v in b.values()); bd = max(v["draws"][0] for v in b.values()); bp = max(v["proc"][1] for v in b.values())
        wg = max(res, key=lambda k: res[k]["gpu"][0]); wd = max(res, key=lambda k: res[k]["draws"][0]); wp = max(res, key=lambda k: res[k]["proc"][1])
        check("CP1 every vantage: GPU mean ≤ 1.5× the baseline's worst (%.2f ms)" % bg, res[wg]["gpu"][0] <= 1.5 * bg,
              "worst now %s %.2f ms" % (wg, res[wg]["gpu"][0]))
        check("CP2 every vantage: draw calls ≤ 2× the baseline's worst (%d)" % bd, res[wd]["draws"][0] <= 2 * bd,
              "worst now %s %d" % (wd, res[wd]["draws"][0]))
        check("CP3 every vantage: process p95 ≤ baseline worst + 2 ms (%.2f)" % bp, res[wp]["proc"][1] <= bp + 2.0,
              "worst now %s %.2f ms" % (wp, res[wp]["proc"][1]))
    else:
        check("CP0 every vantage measured", len(res) == len(VANTAGE), "%d/%d" % (len(res), len(VANTAGE)))


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

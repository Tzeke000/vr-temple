#!/usr/bin/env python3
"""xr_cityperf.py — RENDER COST of the city in VR (10-29, Zeke's 8x city: "performance is a hard constraint").

The game in VR against the simulated headset (Monado null compositor, 72 Hz, the V100 rendering both eyes). At each
VANTAGE the probe holds me there and measures 240 frames (xr_probe.gd `perf`): GPU + CPU render ms (mean/p95/max),
process + physics step ms, and what the frame drew (draw calls / objects / primitives — the GPU-independent numbers;
the tower renders the real headset view at Quest resolution, the V100 only stands in).

    python3 xr_cityperf.py [out.json]      (~3 min)   →  a table + run/cityperf_last.json
    CITYPERF_SET=midtown[,chicago,lumen]   the REAL CITIES (destinations.gd slots; run with IRIS_CITY2=<id> so the district
                                           is built before the first vantage — else it builds on arrival, inside the warm-up)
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


def district_vantages(name, centre):
    """A real city (destinations.gd slot `centre`, world x/z): the same kinds of view as the City v2 desktop probe —
    street level on its widest + narrowest long roads, 30/60 m swinging height, a rooftop, 200 m over it, and the
    overview looking back south toward Lumen (everything in view)."""
    proj = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project")
    d = json.load(open(os.path.join(proj, "data", "city2", name + ".json")))
    S = d["size"] * 0.5
    W = lambda x, y, z: [centre[0] + x, y, centre[1] + z]
    yaw = lambda dx, dz: math.atan2(-dx, -dz)

    def along(pts, f):
        segs = [math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1)]
        t = sum(segs) * f
        for i, L in enumerate(segs):
            if t <= L or i == len(segs) - 1:
                k = t / L if L else 0
                return [pts[i][0] + (pts[i + 1][0] - pts[i][0]) * k, pts[i][1] + (pts[i + 1][1] - pts[i][1]) * k], i
            t -= L
    info = []
    for r in d["roads"]:
        if r["cls"] == "service" or len(r["pts"]) < 2: continue
        L = sum(math.dist(r["pts"][i], r["pts"][i + 1]) for i in range(len(r["pts"]) - 1))
        m, _ = along(r["pts"], 0.5)
        if abs(m[0]) < S * 0.6 and abs(m[1]) < S * 0.6: info.append((r, L))
    info = [x for x in info if x[1] > 0.4 * max(L for _, L in info)]       # (OSM splits streets per block: the long ones)
    wide = max(info, key=lambda x: x[0]["w"])[0]
    narrow = min([x for x in info if x[0] is not wide] or info, key=lambda x: x[0]["w"])[0]
    out = [("%s_pad" % name[:3], W(0, 0.2, 0), 0.0)]
    for tag, r in (("avenue", wide), ("side", narrow)):
        p, _ = along(r["pts"], 0.38); q, _ = along(r["pts"], 0.62)
        dx, dz = q[0] - p[0], q[1] - p[1]; n = math.hypot(dx, dz); dx, dz = dx / n, dz / n
        wx, wz = p[0] - dz * (r["w"] * 0.5 + 2.0), p[1] + dx * (r["w"] * 0.5 + 2.0)
        out.append(("%s_street_%s" % (name[:3], tag), W(wx, 0.2, wz), yaw(dx, dz)))
        out.append(("%s_swing_%s" % (name[:3], "30m" if tag == "avenue" else "60m"), W(p[0], 30 if tag == "avenue" else 60, p[1]), yaw(dx, dz)))
    bs = [b for b in d["buildings"] if 60 <= b["h"] <= 140 and b.get("min_h", 0) < 0.5]
    if bs:
        b = min(bs, key=lambda b: math.hypot(*[sum(c) / len(b["p"]) for c in zip(*b["p"])]))
        cx, cz = [sum(c) / len(b["p"]) for c in zip(*b["p"])]
        out.append(("%s_rooftop" % name[:3], W(cx, b["h"] + 0.3, cz), yaw(-cx, -cz)))
    out.append(("%s_high_200" % name[:3], W(0, 200, S * 0.5), 0.0))
    out.append(("%s_overview_back" % name[:3], W(0, 300, -S * 0.9), math.pi))   # looking south over all of it toward Lumen
    return out


SETS = {"lumen": lambda: VANTAGE,
        "midtown": lambda: district_vantages("midtown_nyc", (0.0, -2000.0)),
        "chicago": lambda: district_vantages("loop_chicago", (-2000.0, -2000.0)),
        "dubai": lambda: district_vantages("dubai_downtown", (-1000.0, -2000.0)),
        "tokyo": lambda: district_vantages("shinjuku_tokyo", (1000.0, -2000.0)),
        # (cities4 11-01) the interstate interchange (slot x +2000: highway.gd) + the Row Line subway (subway.gd)
        "interstate": lambda: [("int_pad", [2040.0, 0.2, -1905.0], 0.40), ("int_ramp_deck", [1900.0, 18.9, -1939.9], math.pi / 2),
                               ("int_high_150", [2000.0, 150.0, -1700.0], 0.0), ("int_overview_back", [2000.0, 300.0, -2360.0], math.pi)],
        "subway_v1": lambda: [("sub_mid_platform", [-111.4, -8.0, -2066.3], -0.507), ("sub_mid_across", [-111.4, -8.0, -2066.3], 1.064),
                              ("sub_tunnel", [88.95, -8.0, -2276.3], -1.234), ("sub_dub_platform", [-1293.9, -8.0, -2155.9], -0.714)],
        # (subway2 11-01: twin tracks, island platform at 42 St, real materials + model trains, the street stair + passage;
        #  the cities4 vantages above = "subway_v1", for main)
        "subway": lambda: [("sub_mid_platform", [-108.83, -8.0, -2078.63], 2.635), ("sub_mid_across", [-108.83, -8.0, -2078.63], -2.077),
                           ("sub_tunnel", [88.95, -8.0, -2276.3], -1.234), ("sub_dub_platform", [-1293.9, -8.0, -2155.9], -0.714),
                           ("sub_stairs_street", [-163.04, 0.15, -2005.82], -0.5), ("sub_passage", [-148.43, -3.5, -2009.34], -0.507)]}


def run():
    vantages = []
    for k in os.environ.get("CITYPERF_SET", "lumen").split(","):
        vantages += SETS[k]()
    out_path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "run", "cityperf_last.json")
    xr = XR(ctrl="touch", no_palm=True, secs=max(420, 120 + 20 * len(vantages)))   # (the sim runs ~22 fps: ~15 s a vantage)
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 6.0, 90)
    if not check("CP0 rig up", s is not None):
        xr.close(); return
    time.sleep(4.0)
    res = {}
    for tag, pos, yaw in vantages:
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
        check("CP0 every vantage measured", len(res) == len(vantages), "%d/%d" % (len(res), len(vantages)))


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

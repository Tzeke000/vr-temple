#!/usr/bin/env python3
"""xr_tablecling.py — A GRAB THAT MISSES A THING ON A TABLE NEVER CLIMBS THE TABLE (Zeke 10-29 in VR: "reaching to grab the
small beaker on my table grabbed the TABLE and MANTLED me — it's trying to mantle me"; spec §7 P0 climbing/mantle).

With the web power on, a grip whose palm is within 13 cm of any static surface became a WALL CLING (a temporary climbing
hold); the floor was excluded, a tabletop wasn't. A cling = climbing ⇒ the mantle saw a walkable top right in front, a
gripping hand well below the eyes (= "pushing down on a ledge") and lifted him onto the table.

T0 rig up at the water bar, web power on, standing on the floor
T1 a grip on the bare front corner of the bar (nearest prop ~34 cm off — out of every grab reach), its palm just over the tabletop → NOT a cling: not climbing
T2 …and no mantle: never active, I'm still on the floor (body y within 5 cm, on the ground) 2 s later
(grab-wins on a prop: xr/mech P3; a real wall still clings: xr/web W8)
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402
from remote import quat_axis_angle  # noqa: E402


def to_stage(v, yaw):
    c, s = math.cos(-yaw), math.sin(-yaw)
    return [c * v[0] + s * v[2], v[1], -s * v[0] + c * v[2]]


def mark(xr, name, timeout=8, **kw):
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


def palm_to(xr, R, world):
    """move the right controller so the right PALM sits at `world`"""
    for _ in range(4):
        st = xr.fresh(0.2)
        d = to_stage([world[i] - st["palm_r_pos"][i] for i in range(3)], st["yaw"])
        with R.edit():
            R.ctrl[1].pos = [R.ctrl[1].pos[k] + d[k] for k in range(3)]
    return xr.fresh(0.3)


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=150)
    R = xr.r
    if not check("T0 rig up", xr.wait(lambda s: s["right"]["aim"] and s["t"] > 5.0, 60) is not None):
        xr.close(); return
    TOP = 0.76
    stand = mark(xr, "node_pt", cmd="node_pt", node="WaterBar", local=[-0.55, 0.05, 0.75])
    fwd_pt = mark(xr, "node_pt", cmd="node_pt", node="WaterBar", local=[-0.55, 0.05, 0.0])
    if stand is None or "at" not in stand:
        check("T0 water bar found", False, str(stand)); xr.close(); return
    d = [fwd_pt["at"][0] - stand["at"][0], 0.0, fwd_pt["at"][2] - stand["at"][2]]
    yaw = math.atan2(-d[0], -d[2])
    xr.cmd(cmd="origin", pos=stand["at"], yaw=yaw); time.sleep(1.5)
    xr.cmd(cmd="set", section="powers", key="power", value="web"); time.sleep(2.0)
    s0 = xr.fresh(0.5)
    miss = mark(xr, "node_pt", cmd="node_pt", node="WaterBar", local=[-0.62, TOP + 0.02, 0.30])["at"]   # a hand closing at a beaker's base
    with R.edit():                     # the hand reaching DOWN at the table (nothing lined up in XR Tools' 3 m pointing cone —
        R.ctrl[1].rot = quat_axis_angle((1, 0, 0), -80)   # pointing AT a prop makes the grip a grab instead)
    s1 = palm_to(xr, R, miss)
    y0 = s1["body"]["pos"][1]
    print("standing at %s (on ground %s), palm %s → target %s" % (s1["body"]["pos"], s1["body"]["on_ground"], s1["palm_r_pos"], miss), flush=True)
    check("T0 standing on the floor by the water bar, web power on", s1["body"]["on_ground"] and s0.get("power", "web") in ("web", None),
          str(s1["body"]))
    webf = __import__("os").path.join(__import__("os").path.dirname(__import__("os").path.abspath(__file__)), "run", "probe_touch.jsonl.web")
    try: wsz = __import__("os").path.getsize(webf)
    except OSError: wsz = 0
    with R.edit():
        R.ctrl[1].squeeze = 1.0
    climbed = False; mant = False; ymax = y0; t0 = time.time()
    while time.time() - t0 < 2.0:
        xr.poll(); st = xr.last
        climbed = climbed or bool(st.get("climbing"))
        mant = mant or bool((st.get("mantle") or {}).get("active"))
        ymax = max(ymax, st["body"]["pos"][1])
        time.sleep(0.03)
    s2 = xr.fresh(0.3)
    try:
        with open(webf) as fh: fh.seek(wsz); clings = fh.read().count('"ev":"cling"')
    except OSError: clings = -1
    climbed = climbed or clings > 0
    print("grip on the bare tabletop corner: clings %d, climbing %s, mantle %s, body y %.3f → max %.3f → %.3f, held %s" % (
        clings, climbed, mant, y0, ymax, s2["body"]["pos"][1], s2.get("held")), flush=True)
    check("T1 a grip that misses the pitcher, just over the tabletop, is NOT a cling (not climbing)", not climbed, "climbing %s" % climbed)
    check("T2 …and no mantle: still on the floor 2 s later (rose ≤ 5 cm, on the ground)",
          not mant and ymax - y0 <= 0.05 and s2["body"]["on_ground"], "mantle %s rise %.3f ground %s" % (mant, ymax - y0, s2["body"]["on_ground"]))
    with R.edit():
        R.ctrl[1].squeeze = 0.0
    time.sleep(0.6)
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

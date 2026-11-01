#!/usr/bin/env python3
"""xr_quiver.py — AN ARROW FROM THE QUIVER COMES OUT BY ITS NOCK (Zeke 10-29 00:27: "drawing an arrow from behind your back
should put the arrow in your hand by its END — nock end at the fingers, ready to nock — today it SNAPS TO THE MIDDLE").
Real Touch input against the sim: the right palm goes behind the right shoulder (rig_xr's quiver mouth), grip.

Q1 the grip behind the shoulder takes an arrow (held)
Q2 it's held by the NOCK END: the nock within 6 cm of the palm (main: the shaft's middle at the palm, nock 39 cm off)
Q3 the shaft hangs DOWN into the quiver on my back (tip ≥ 0.5 m below the nock, not in front of it) — as it stood in it
Q4 it stays put in the hand a second later (still nock-first, < 1 cm drift of the nock off the palm)
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402

LEN = 0.78


def mark_wait(xr, name, n, secs=5):
    t0 = time.time()
    while time.time() - t0 < secs:
        xr.poll()
        mm = [m for m in xr.marks[n:] if m.get("name") == name]
        if mm:
            return mm[-1]
        time.sleep(0.05)
    return None


def pose(xr, pid):
    n = len(xr.marks); xr.cmd(cmd="pose", prop=pid); return mark_wait(xr, "pose", n)


def ends(p):
    y = p["basis"][1]; c = p["at"]
    nock = [c[i] + y[i] * LEN * 0.5 for i in range(3)]; tip = [c[i] - y[i] * LEN * 0.5 for i in range(3)]
    return nock, tip


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=120)
    R = xr.r
    s = xr.wait(lambda s: s["left"]["aim"] and s["right"]["aim"] and s["t"] > 4.0, 60)
    if not check("Q0 rig up", s is not None):
        xr.close(); return
    xr.cmd(cmd="set", section="powers", key="power", value="")
    # (a run spawned elsewhere was MOVED ~6 m mid-test — spawn spread / landing — and dropped the arrow): start only once
    # the rig has stood still for a second
    for k in range(20):
        a = xr.fresh(0.2)["origin"]; time.sleep(1.0); b = xr.fresh(0.2)["origin"]
        if math.dist(a, b) < 0.01: break
    with R.edit(): R.ctrl[0].pos = [-0.25, 1.0, -0.2]; R.ctrl[1].pos = [0.25, 1.0, -0.2]
    xr.fresh(0.8)
    # the right palm into the quiver mouth: just behind the right shoulder (rig_xr: head × (0.12, −0.12, 0.2), ≤ 0.25 m)
    with R.edit(): R.ctrl[1].pos = [0.14, 1.50, 0.12]
    s = xr.fresh(0.8)
    with R.edit(): R.ctrl[1].squeeze = 1.0
    s = xr.fresh(0.5)
    held = s["held"][1]
    check("Q1 a grip behind the right shoulder takes an arrow", held.startswith("range_arrow"), str(s["held"]))
    if not held.startswith("range_arrow"):
        xr.close(); return
    p = pose(xr, held); nock, tip = ends(p); palm = s["right"]["palm_pos"]; head = s["head"]; fw = s["head_fwd"]
    dn = math.dist(nock, palm); dm = math.dist(p["at"], palm)
    print("  palm %s  arrow centre %s (%.3f m off)  nock %.3f m off  tip %.3f m off" % (palm, p["at"], dm, dn, math.dist(tip, palm)), flush=True)
    check("Q2 held by the NOCK END: the nock within 6 cm of the palm", dn < 0.06, "nock %.3f m, centre %.3f m from the palm" % (dn, dm))
    back = lambda q: -sum((q[i] - head[i]) * fw[i] for i in (0, 2))           # how far behind my eyes (horizontal)
    check("Q3 the shaft hangs DOWN into the quiver on my back (tip ≥ 0.5 m below the nock, not in front of it)",
          nock[1] - tip[1] >= 0.5 and back(tip) >= back(nock) - 0.01,
          "tip %.2f m below the nock; tip %.2f m / nock %.2f m behind the eyes" % (nock[1] - tip[1], back(tip), back(nock)))
    time.sleep(1.0); s = xr.fresh(0.3); p2 = pose(xr, held); nock2, _ = ends(p2)
    dn2 = math.dist(nock2, s["right"]["palm_pos"])
    check("Q4 a second later it's still in the hand nock-first (nock < 6 cm from the palm, drift < 1 cm)", s["held"][1] == held and dn2 < 0.06 and abs(dn2 - dn) < 0.01,
          "held %s, nock %.3f m (was %.3f)" % (s["held"], dn2, dn))
    with R.edit(): R.ctrl[1].squeeze = 0.0
    time.sleep(0.5)
    xr.close()


if __name__ == "__main__":
    run(); sys.exit(1 if summary() else 0)

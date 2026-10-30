#!/usr/bin/env python3
"""xr_webground.py — WEB ON THE GROUND (Zeke 10-29 01:46 in the headset: "shooting it at the floor it goes THROUGH the
ground, and peeling it off it's ALL STICKY"), on the temple floor, the old city street and the big city's asphalt:
  G1 a shot at the floor sticks ON it                 G2 hand AT the floor aimed down (muzzle inside the slab): still sticks
  G3 hand UNDER the game floor (a floor that came back wrong after a re-mount): still sticks to the floor's surface
  G4 a slack floor strand is DRAWN lying on the floor, never sagging through it
  G5 let go of a floor strand = it dissolves; G5b a grip at the floor where it lay catches nothing (it used to lie there
     10 s as a grabbable loose strand, and a grip on the floor CLUNG to it like a wall: every reach down to peel it
     caught the hand)
  G6 control: a wall strand let go still hangs (spec §4)
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary, quat_mul  # noqa: E402
from xr_web import Web, city, sub, add, norm, dist, ang, quat_conj, quat_rot, quat_look  # noqa: E402


def main():
    for ext in (".web", ".web.cmd"):
        try: os.remove(os.path.join(os.path.dirname(os.path.abspath(__file__)), "run", "probe_touch.jsonl" + ext))
        except OSError: pass
    xr = XR(ctrl="touch", no_palm=True, secs=400)
    R = xr.r
    W = Web(xr)
    with R.edit():
        R.ctrl[0].pos = [-0.21, 1.12, -0.30]
        R.ctrl[1].pos = [0.23, 1.13, -0.29]
    if not check("G0 game up", xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0, 60) is not None):
        xr.close(); return
    xr.cmd(cmd="set", section="powers", key="power", value="web")
    time.sleep(2.5)
    s = W.fresh(0.5)

    def yaw_q():
        y = W.s["yaw"]
        return (0.0, math.sin(y / 2), 0.0, math.cos(y / 2))

    def to_stage(v): return quat_rot(quat_conj(yaw_q()), v)
    with R.edit():
        R.ctrl[1].rot = (0.0, 0.0, 0.0, 1.0); R.ctrl[0].rot = (0.0, 0.0, 0.0, 1.0)
    s = W.fresh(0.5)
    q_off = quat_look(to_stage(s["hands"][1]["fwd"]))

    def aim(i, world_target):
        st = W.fresh(0.15)
        d = sub(world_target, st["hands"][i]["hand"])
        with R.edit():
            R.ctrl[i].rot = quat_mul(quat_look(to_stage(d)), quat_conj(q_off))
        st = W.fresh(0.25)
        return ang(st["hands"][i]["fwd"], d)

    def body(pos, yaw=0.0):
        W.cmd(cmd="body", pos=pos, yaw=yaw, vel=[0, 0, 0]); time.sleep(0.6); return W.fresh(0.3)

    def trig(i, v):
        with R.edit():
            R.ctrl[i].trigger = v; R.ctrl[i].b["trigger_touch"] = v > 0.02; R.ctrl[i].b["trigger_click"] = v >= 0.9

    def stick(i, y):
        with R.edit():
            R.ctrl[i].stick = [0.0, y]; R.ctrl[i].b["thumbstick_touch"] = abs(y) > 0.01

    def grip(i, v):
        with R.edit():
            R.ctrl[i].squeeze = v

    def hand(i, pos):
        with R.edit():
            R.ctrl[i].pos = list(pos)

    def shoot_at(tgt, secs=2.0):
        trig(1, 0.0); time.sleep(0.35)
        aim(1, tgt)
        n = W.mark(); trig(1, 1.0)
        att = W.wait_ev(n, "attach", 1, secs)
        return n, att, W.fresh(0.3)

    s0 = W.fresh(0.3)
    spots = [("temple floor", s0["body"]["pos"]), ("old city street", city(0, 0.05, 40)), ("big city asphalt", city(-200, 0.05, -300))]
    for name, at in spots:
        hand(1, [0.23, 1.13, -0.29])
        s = body(at)
        gy = s["body"]["pos"][1]
        # G1 an ordinary shot at the floor 1.5 m ahead (hand at the hip)
        h = s["hands"][1]["hand"]
        n, att, st = shoot_at([h[0], gy, h[2] - 1.5])
        a = att and att.get("at")
        check("G1 %s: a shot at the floor sticks ON it" % name, a is not None and abs(a[1] - gy) < 0.13,   # (curbs: ≤ 10 cm steps)
              "ground %.3f anchor %s ev %s" % (gy, a, [e["ev"] for e in W.since(n)]))
        # G4 walk toward it (slack): the strand as drawn never dips under the floor
        lows = []
        stick(0, 1.0); t0 = time.time()
        while time.time() - t0 < 0.5:
            st = W.fresh(0.05)
            if st["hands"][1]["on"] and st["hands"][1].get("low") is not None: lows.append(st["hands"][1]["low"])
        stick(0, 0.0); time.sleep(0.3)
        st = W.fresh(0.1)
        if st["hands"][1]["on"] and st["hands"][1].get("low") is not None: lows.append(st["hands"][1]["low"])
        fy = a[1] if a else gy                                       # the floor where it stuck
        check("G4 %s: a slack floor strand lies ON the floor, never through it" % name, bool(lows) and min(lows) >= fy - 0.02,
              "lowest drawn %s vs floor %.3f (%d samples, slack len %s)" % (min(lows) if lows else None, fy, len(lows), st["hands"][1]["len"]))
        # G5 let go: no loose strand left lying on the ground; reaching down + grip there catches nothing
        anchor = st["hands"][1]["anchor"] or a
        n = W.mark(); trig(1, 0.0); st = W.fresh(0.6)
        loose = st["strands"].get("loose", {})
        check("G5 %s: let go of a FLOOR strand = it dissolves (nothing left hanging/lying)" % name, not loose,
              "loose %s, ground_dissolved %s, ev %s" % (loose, st.get("ground_dissolved"), [e["ev"] for e in W.since(n)]))
        if anchor:
            st = W.fresh(0.1); hw = st["hands"][1]["hand"]; ox = anchor[0] - hw[0]; oz = anchor[2] - hw[2]
            hand(1, [0.23 + 0.5 * ox, 0.08, -0.29 + 0.5 * oz])        # reach down halfway along where it lay, at the floor
            time.sleep(0.4)
            n = W.mark(); grip(1, 1.0); time.sleep(0.5); grip(1, 0.0); time.sleep(0.3)
            ev = [e["ev"] for e in W.since(n)]
            check("G5b %s: a grip at the floor where it lay catches nothing — no strand, no cling to the floor (not 'all sticky')" % name,
                  "strand_grab" not in ev and "cling" not in ev, str(ev))
        hand(1, [0.23, 1.13, -0.29]); time.sleep(0.3)
        # G2 the hand AT the floor, aimed 45° down: the muzzle is inside the floor slab
        s = body(add(at, [1.5, 0, 0])); gy = s["body"]["pos"][1]
        hand(1, [0.23, 0.04, -0.29]); time.sleep(0.4)
        st = W.fresh(0.2); h = st["hands"][1]["hand"]
        n, att, st = shoot_at([h[0], h[1] - 0.4, h[2] - 0.4])
        a = att and att.get("at")
        check("G2 %s: hand AT the floor, aimed down — the web sticks to the floor (doesn't go through)" % name,
              a is not None and abs(a[1] - gy) < 0.06 and math.hypot(a[0] - h[0], a[2] - h[2]) < 0.6,
              "hand %s ground %.3f anchor %s ev %s" % (h, gy, a, [e["ev"] for e in W.since(n)]))
        trig(1, 0.0); time.sleep(0.4)
        # G3 the hand UNDER the floor (the game's floor above the real one — a re-mount that came back wrong)
        hand(1, [0.23, -0.15, -0.29]); time.sleep(0.4)
        st = W.fresh(0.2); h = st["hands"][1]["hand"]
        n, att, st = shoot_at([h[0], h[1] - 0.4, h[2] - 0.4])
        a = att and att.get("at")
        check("G3 %s: hand UNDER the game floor — the web still sticks to the floor surface" % name,
              a is not None and abs(a[1] - gy) < 0.06, "hand %s ground %.3f anchor %s ev %s" % (h, gy, a, [e["ev"] for e in W.since(n)]))
        trig(1, 0.0); hand(1, [0.23, 1.13, -0.29]); time.sleep(0.5)
    # G6 control: a strand on a WALL still hangs when let go (spec §4 unchanged) — the tower wall the web suite uses
    wall_x = 7.369
    s = body([wall_x - 0.45, 0.05, -180.0], yaw=-math.pi / 2)
    hand(1, [0.12, 1.3, -0.26]); s = W.fresh(0.6)
    n, att, st = shoot_at([wall_x + 0.05, 20.0, s["hands"][1]["hand"][2]])
    trig(1, 0.0); st = W.fresh(0.6)
    check("G6 control: a WALL strand let go still HANGS (a loose strand)", att is not None and len(st["strands"].get("loose", {})) >= 1,
          "attach %s loose %s" % (att and att.get("at"), list(st["strands"].get("loose", {}).keys())))
    xr.close()


if __name__ == "__main__":
    main()
    sys.exit(1 if summary() else 0)

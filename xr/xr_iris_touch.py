#!/usr/bin/env python3
"""xr_iris_touch.py — MY BODY vs A REAL VR HAND/HEAD (10-25, Zeke in a Quest 3: "the hit box for your avatar is too big
— my hand looks ~6 inches away … you react like I'm touching you … my head about a foot away … my hand passes through
your arms … I can't push your hands away or grab your hands and shake them").

A local MP world (mp/up.sh: server :7801, me :7795, Tester :7796 parked far away) + the GAME IN VR against the simulated
headset (Monado, scripted Touch controllers) JOINED to it as "Watcher". Everything visual is read from the VR client's
own probe (scripts/xr_probe.gd: its copy of my eye/hands/cables, its avatar hand bones, its palm pose); everything I
feel is read from my bot (events + position).
  E  eye:   the right palm comes straight at my eye at 2 cm/s → visual gap (nearest hand point ↔ my eye mesh) when I
            FEEL it (first "touch: eye") and when I first MOVE (≥ 1 cm)
  H  head:  the headset comes straight at my eye at 2 cm/s → eyes-to-my-surface gap when I first move
  A  arm:   the left hand sweeps through my right cable halfway along → max node deflection (VR client's copy)
  P  push:  the right palm presses 3 cm into my right clamp → does my hand give way, does it spring back
  C  cable: grip my right cable halfway along, pull it 16 cm, let go → the node rides the palm, I feel it, my clamp stays,
            the cable swings back (bug pass 2 #2)
  G  grab:  grip on my right clamp, shake 3× (±6 cm), let go → my hand follows (≤ N cm), events, spring back
  env XRTOUCH_TAG=before|after (file names), XRTOUCH_STRICT=1 → assert the targets (after the fix)
"""
import json
import math
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from xrlib import XR, check, summary, quat_axis_angle  # noqa: E402

MP = "/data/projects/vr_iris/harness/mp"
IV = MP + "/xs/godot/app_userdata/VR Iris/invites"
TAG = os.environ.get("XRTOUCH_TAG", "run")
STRICT = os.environ.get("XRTOUCH_STRICT", "0") == "1"
_SZ = float(re.search(r"const EYE_SIZE := ([0-9.]+)", open("/data/projects/vr_iris/project/scripts/iris_body.gd").read()).group(1))
EYE_MESH_R = 0.207 * _SZ / 0.42   # measured at 0.42 → ±0.207 (the glb is scaled to EYE_SIZE, so it follows the body's size)
FINGER_R = 0.009            # a bone joint sits inside the finger: its surface is ~9 mm out
HAND_PTS = ["Hand", "IndexProximal", "IndexDistal", "ThumbProximal", "ThumbDistal", "MiddleDistal", "LittleDistal"]


def sub(a, b): return [a[i] - b[i] for i in range(3)]
def add(a, b): return [a[i] + b[i] for i in range(3)]
def mul(a, k): return [x * k for x in a]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
def dist(a, b): return math.sqrt(dot(sub(a, b), sub(a, b)))
def norm(a):
    n = math.sqrt(dot(a, a)) or 1.0
    return [x / n for x in a]


class Bot:
    def __init__(s, port):
        import socket
        s.s = socket.create_connection(("127.0.0.1", port), timeout=10); s.f = s.s.makefile()
        s.c({"cmd": "omniscient", "on": True})

    def c(s, d):
        s.s.sendall((json.dumps(d) + "\n").encode()); return json.loads(s.f.readline())

    def st(s): return s.c({"cmd": "state"})
    def ev(s): return s.c({"cmd": "events"})["events"]


def hand_gaps(side_state, eye):
    """(palm surface, avatar finger/hand joints) → my eye mesh surface"""
    gp = dist(side_state["palm_pos"], eye) - EYE_MESH_R
    gb = 9.0
    for bn in HAND_PTS:
        b = side_state.get("bones", {}).get(bn)
        if b: gb = min(gb, dist(b["pos"], eye) - EYE_MESH_R - FINGER_R)
    return gp, gb


def hand_gap(side_state, eye):
    """nearest point of the VR client's own avatar hand (palm surface + finger joints) to my eye surface"""
    return min(hand_gaps(side_state, eye))


def main():
    R = {}
    out = {"tag": TAG}
    subprocess.run(["bash", MP + "/up.sh", "900"], capture_output=True)
    me = Bot(7795); tb = Bot(7796)
    tb.c({"cmd": "move", "to": [12.0, 1.6, 12.0]})                     # Tester out of the way (its bubble/hands)
    code = open(IV + "/watcher/invite.txt").read().strip()
    xr = XR(ctrl="touch", no_palm=True, secs=900, args="--join=127.0.0.1:7801 --code=" + code, boot_timeout=150)
    rm = xr.r
    xr.cmd(cmd="set", section="powers", key="power", value="")
    with rm.edit():
        rm.ctrl[0].pos = [-0.21, 1.12, -0.30]; rm.ctrl[1].pos = [0.23, 1.13, -0.29]
    s = xr.wait(lambda s: s["right"]["aim"] and s.get("iris") and s["right"].get("bones"), 120)
    if not check("X0 VR client joined, sees me, has avatar hands", s is not None):
        os.system("tail -5 %s/run/game.log" % HERE); xr.close(); return
    time.sleep(2.5)
    s = xr.fresh()
    O, yaw, H = s["origin"], s["yaw"], s["head"]
    cy, sy = math.cos(yaw), math.sin(yaw)
    def w2s(v):              # a world DIRECTION → stage (rig yaw only)
        return [cy * v[0] - sy * v[2], v[1], sy * v[0] + cy * v[2]]
    fwd = s["head_fwd"]; fwd = norm([fwd[0], 0.0, fwd[2]])
    # put me 0.75 m in front of the player at chest height, looking at them
    P = add(add(H, mul(fwd, 0.62)), [0.0, -0.30, 0.0])
    me.c({"cmd": "move", "to": P}); me.c({"cmd": "look", "at": H})
    t0 = time.time()
    while time.time() - t0 < 12:
        if dist(me.st()["me"], P) < 0.01: break
        time.sleep(0.3)
    time.sleep(2.0)
    s = xr.fresh(0.5); eye = s["iris"]["eye"]; mb = me.st()["me"]
    print("me (bot)", mb, "me (VR client's copy)", eye, "head", s["head"], flush=True)
    me.ev()

    def palm_to(i, world, s_ref, c_ref):
        """drive controller i so its palm lands on `world` (linear in the controller's stage position, fixed rotation)"""
        side = "left" if i == 0 else "right"
        d = w2s(sub(world, s_ref[side]["palm_pos"]))
        with rm.edit():
            rm.ctrl[i].pos = add(c_ref, d)

    # ---------- E: palm straight at my eye ----------
    with rm.edit():
        rm.ctrl[1].rot = quat_axis_angle((0, 1, 0), -90)           # right palm faces forward (−X of the palm → −Z)
    toward = fwd; start = sub(eye, mul(toward, 0.45))          # level with my eye: the palm face is the nearest part
    s_ref = xr.fresh(0.6); c_ref = list(rm.ctrl[1].pos)
    palm_to(1, start, s_ref, c_ref); time.sleep(1.5)
    s_ref = xr.fresh(0.6); c_ref = list(rm.ctrl[1].pos)
    me.ev(); m0 = me.st()["me"]
    rows = []; touch_gap = moved_gap = None
    speed = 0.02; t0 = time.time()
    while True:
        tt = time.time() - t0
        k = speed * tt
        if k > 0.42: break
        palm_to(1, add(start, mul(toward, k)), s_ref, c_ref)
        time.sleep(0.05)
        xr.poll(); st = xr.last; ev = me.ev(); mm = me.st()["me"]
        g = hand_gap(st["right"], st["iris"]["eye"])
        gp, gb = hand_gaps(st["right"], st["iris"]["eye"])
        rows.append({"k": k, "gap": g, "palm_gap": gp, "bones_gap": gb, "moved": dist(mm, m0), "ev": [e["type"] + ":" + e.get("part", "") for e in ev]})
        if touch_gap is None and any(e["type"] == "touch" and e.get("part") == "eye" for e in ev): touch_gap = g
        if moved_gap is None and dist(mm, m0) >= 0.01: moved_gap = g
        if touch_gap is not None and moved_gap is not None and k > 0.30: break
    near = [r for r in rows if abs(r["gap"] - (touch_gap if touch_gap is not None else 0.0)) < 0.03]
    out["E"] = {"touch_gap": touch_gap, "moved_gap": moved_gap, "rows": rows[::2],
                "palm_minus_bones_at_contact": (sum(r["palm_gap"] - r["bones_gap"] for r in near) / len(near)) if near else None}
    print("E eye: touch felt at visual gap %s m, first moved (>=1 cm) at gap %s m" % (
        None if touch_gap is None else round(touch_gap, 3), None if moved_gap is None else round(moved_gap, 3)), flush=True)
    if STRICT:
        R["E1 I feel a hand on my eye only at contact (visual gap <= 2 cm)"] = touch_gap is not None and touch_gap <= 0.02
        R["E2 a hand doesn't move me before it touches (first move at gap <= 1 cm)"] = moved_gap is not None and moved_gap <= 0.01
    # hand back
    palm_to(1, start, xr.fresh(0.2), list(rm.ctrl[1].pos)); time.sleep(2.0)
    # put me back where I was
    me.c({"cmd": "move", "to": P}); time.sleep(3.0)

    # ---------- H: headset straight at my eye ----------
    s = xr.fresh(0.5); eye = s["iris"]["eye"]; me.ev(); m0 = me.st()["me"]
    h0 = list(rm.head_pos); toward = norm(sub(eye, s["head"]))
    with rm.edit():           # hands down out of the way
        rm.ctrl[0].pos = [-0.25, 0.9, -0.05]; rm.ctrl[1].pos = [0.25, 0.9, -0.05]; rm.ctrl[1].rot = (0, 0, 0, 1)
    time.sleep(1.0)
    hrows = []; head_moved = None; t0 = time.time()
    while True:
        tt = time.time() - t0; k = 0.02 * tt
        with rm.edit():
            rm.head_pos = add(h0, w2s(mul(toward, k)))
        time.sleep(0.05)
        xr.poll(); st = xr.last; mst = me.st(); mm = mst["me"]
        g = dist(st["head"], st["iris"]["eye"]) - EYE_MESH_R
        hev = [e["type"] + ":" + e.get("part", "") for e in me.ev()]          # (bugpass3) what I FELT this step
        wh = next((p["head"] for p in mst.get("people", []) if p.get("name") == "Watcher"), None)   # his head as I (the bot) draw it
        hrows.append({"k": k, "eyes_gap": g, "moved": dist(mm, m0), "ev": hev, "me": mm, "t": round(tt, 2), "his_head_mine": wh,
                      "his_head": st["head"], "eye_seen": st["iris"]["eye"]})
        if head_moved is None and dist(mm, m0) >= 0.01:
            # (bugpass3 11-02) how close the face got BEFORE I'd been moved 1 cm — not the gap at the sample that crossed it: a
            # face pressing into me makes the VR client's own body push its head back out (XR Tools), and on 11-02 that 7.3 cm
            # jump landed on the crossing sample → "0.103 m" while I'd been nudged from 0.038 → 0.033 like every passing run
            head_moved = min(r["eyes_gap"] for r in hrows)
            print("  H first move: t %.2f s, eyes gap %.3f, moved %.3f %s→%s, felt so far %s" % (tt, g, dist(mm, m0), m0, mm,
                  [x for r in hrows for x in r["ev"]]), flush=True)
            for r in hrows[-6:]:      # the steps before it: his head (his own · as I draw it), my eye (as he draws it · mine)
                print("    t %.2f gap %.3f moved %.3f his head %s · mine %s (Δ %s) eye seen %s · me %s" % (r["t"], r["eyes_gap"], r["moved"],
                      r["his_head"], r["his_head_mine"], round(dist(r["his_head"], r["his_head_mine"]), 3) if r["his_head_mine"] else "?",
                      r["eye_seen"], r["me"]), flush=True)
        if g < 0.0 or k > 0.75: break                          # (contact ≈ eyes 3 cm from my surface: the face is ahead of them)
    out["H"] = {"head_moved_eyes_gap": head_moved, "min_eyes_gap": min(r["eyes_gap"] for r in hrows), "rows": hrows[::4]}
    print("H head: I first moved when the player's eyes were %s m from my surface (closest reached %.3f)" % (
        None if head_moved is None else round(head_moved, 3), out["H"]["min_eyes_gap"]), flush=True)
    if STRICT:
        R["H1 a face can come close enough to look me in the eye (eyes 6 cm from my surface) without shoving me"] = head_moved is None or head_moved <= 0.06
        R["H2 …but a head is solid: it does move me once it's really on me (eyes ≤ 3 cm + a frame)"] = head_moved is not None
    with rm.edit():
        rm.head_pos = h0
    time.sleep(2.0); me.c({"cmd": "move", "to": P}); me.c({"cmd": "look", "at": H}); time.sleep(3.0)

    # ---------- A: left hand sweeps through my right cable ----------
    s = xr.fresh(0.8)
    cab = s["iris"]["cabR"]
    if cab:
        mid = cab[len(cab) // 2]
        e0 = s["iris"]["eye"]
        base = [sub(p, e0) for p in cab]                                  # in my eye's frame (I may drift a mm)
        with rm.edit():
            rm.ctrl[0].rot = quat_axis_angle((0, 1, 0), 90)              # left palm faces forward
        s_ref = xr.fresh(0.6); c_ref = list(rm.ctrl[0].pos)
        a = sub(mid, mul(fwd, 0.25)); b = add(mid, mul(fwd, 0.25))   # straight through the cable, toward me
        palm_to(0, a, s_ref, c_ref); time.sleep(1.2)
        s_ref = xr.fresh(0.5); c_ref = list(rm.ctrl[0].pos)
        maxdef = 0.0; t0 = time.time()
        while time.time() - t0 < 2.5:
            f = min(1.0, (time.time() - t0) / 2.0)
            palm_to(0, add(a, mul(sub(b, a), f)), s_ref, c_ref); time.sleep(0.04)
            xr.poll(); st = xr.last
            cc = st["iris"]["cabR"]; ee = st["iris"]["eye"]
            if cc and len(cc) == len(base):
                maxdef = max(maxdef, max(dist(sub(cc[j], ee), base[j]) for j in range(len(cc))))
        palm_to(0, sub(mid, mul(fwd, 0.45)), xr.fresh(0.1), list(rm.ctrl[0].pos))      # the hand goes away again
        time.sleep(1.5); st = xr.fresh(0.3); ee = st["iris"]["eye"]
        settle = max(dist(sub(st["iris"]["cabR"][j], ee), base[j]) for j in range(len(base))) if st["iris"]["cabR"] else -1
        out["A"] = {"max_cable_deflection": maxdef, "after_settle": settle}
        print("A arm: my right cable deflected max %.3f m by a hand sweeping through it; %.3f m off 1.5 s later" % (maxdef, settle), flush=True)
        if STRICT:
            R["A1 a hand sweeping through my cable pushes it aside (> 3 cm)"] = maxdef > 0.03
            R["A2 the cable settles back (< 1.5 cm off 1.5 s later)"] = settle < 0.015

    # ---------- C: grab my right cable halfway along (bug pass 2 #2) ----------
    me.ev(); s = xr.fresh(0.6); cab = s["iris"]["cabR"]
    if cab:
        e0 = s["iris"]["eye"]; base = [sub(p, e0) for p in cab]; hb0 = me.st()["body"]["hands"]["R"]
        mid = cab[len(cab) // 2]
        s_ref = s; c_ref = list(rm.ctrl[0].pos)
        palm_to(0, sub(mid, mul(fwd, 0.20)), s_ref, c_ref); time.sleep(1.0)          # approach from the player's side
        s_ref = xr.fresh(0.4); c_ref = list(rm.ctrl[0].pos)
        palm_to(0, mid, s_ref, c_ref); time.sleep(0.8)
        with rm.edit():
            rm.ctrl[0].squeeze = 1.0
        time.sleep(0.8)
        s_ref = xr.fresh(0.3); c_ref = list(rm.ctrl[0].pos); p0 = s_ref["left"]["palm_pos"]
        goal = add(add(p0, [0.0, 0.12, 0.0]), mul(fwd, -0.10))                         # up 12 cm, 10 cm toward the player
        t0 = time.time()
        while time.time() - t0 < 1.5:
            f = min(1.0, (time.time() - t0) / 1.0)
            palm_to(0, add(p0, mul(sub(goal, p0), f)), s_ref, c_ref); time.sleep(0.04)
        time.sleep(0.6); st = xr.fresh(0.3)
        cc = st["iris"]["cabR"]; palm = st["left"]["palm_pos"]
        near = min(dist(q, palm) for q in cc) if cc else 9.9
        hb = me.st()["body"]["hands"]["R"]
        cev = me.ev()
        with rm.edit():
            rm.ctrl[0].squeeze = 0.0
        time.sleep(0.3)
        palm_to(0, sub(palm, mul(fwd, 0.35)), xr.fresh(0.1), list(rm.ctrl[0].pos)); time.sleep(2.5)
        cev += me.ev(); st = xr.fresh(0.3); ee = st["iris"]["eye"]
        settle = max(dist(sub(st["iris"]["cabR"][j], ee), base[j]) for j in range(len(base))) if st["iris"]["cabR"] else -1
        segl = sum(dist(cab[j], cab[j + 1]) for j in range(len(cab) - 1)) / (len(cab) - 1)
        nn = min(range(len(cc)), key=lambda j: dist(cc[j], palm)) if cc else -1
        out["C"] = {"node_to_palm": near, "clamp_moved": dist(hb, hb0), "after_release": settle, "events": [e["type"] for e in cev],
                    "seg": segl, "nearest_node": nn, "root_palm": dist(cc[0], palm) if cc else -1, "tip_palm": dist(cc[-1], palm) if cc else -1,
                    "grab_palm_to_cable": min(dist(q, p0) for q in cab), "palm_moved": dist(palm, p0)}
        print("   C detail", {k: (round(v, 3) if isinstance(v, float) else v) for k, v in out["C"].items()}, flush=True)
        print("C cable: held cable node %.3f m from the palm after a 16 cm pull; my clamp moved %.3f m; %.3f m off 2.5 s after; events %s" % (
            near, dist(hb, hb0), settle, out["C"]["events"]), flush=True)
        if STRICT:
            R["C1 grabbing my cable halfway along: it follows the hand (a node ≤ 3 cm from the palm after a 16 cm pull)"] = near <= 0.03
            R["C2 …and I feel it (cable_grabbed / cable_released by Watcher)"] = "cable_grabbed" in out["C"]["events"] and "cable_released" in out["C"]["events"]
            R["C3 my clamp stays mine (a cable tug doesn't drag my hand > 3 cm)"] = dist(hb, hb0) <= 0.03
            R["C4 let go → the cable swings back (< 2 cm off 2.5 s later)"] = 0 <= settle < 0.02
        me.c({"cmd": "move", "to": P}); time.sleep(1.5)

    # ---------- P: press into my right clamp ----------
    me.ev(); s = xr.fresh(0.5)
    tipR = s["iris"]["R"]; hb0 = me.st()["body"]["hands"]["R"]
    with rm.edit():
        rm.ctrl[1].rot = quat_axis_angle((0, 1, 0), -90)
    s_ref = xr.fresh(0.6); c_ref = list(rm.ctrl[1].pos)
    toward = norm(sub(tipR, s["head"])); a = sub(tipR, mul(toward, 0.20))
    palm_to(1, a, s_ref, c_ref); time.sleep(1.2)
    s_ref = xr.fresh(0.5); c_ref = list(rm.ctrl[1].pos)
    maxp = 0.0; t0 = time.time(); pev = []
    while time.time() - t0 < 3.0:
        f = min(1.0, (time.time() - t0) / 2.0)
        palm_to(1, add(a, mul(toward, 0.20 + 0.04 * f)), s_ref, c_ref); time.sleep(0.05)   # 4 cm past the clamp centre
        hb = me.st()["body"]["hands"]["R"]; maxp = max(maxp, dist(hb, hb0))
        pev += me.ev()
    palm_to(1, a, xr.fresh(0.2), list(rm.ctrl[1].pos)); time.sleep(2.0)
    back = dist(me.st()["body"]["hands"]["R"], hb0)
    out["P"] = {"max_hand_displaced": maxp, "after_release": back, "events": [e["type"] + ":" + e.get("part", "") for e in pev]}
    print("P push: my right hand gave way %.3f m, %.3f m off 2 s after; events %s" % (maxp, back, out["P"]["events"]), flush=True)
    if STRICT:
        R["P1 a palm pressing my clamp pushes my hand (> 1.5 cm)"] = maxp > 0.015
        R["P2 it springs back (< 2 cm off after 2 s)"] = back < 0.02

    # ---------- N (10-31): near my clamp but NOT touching it — no touch (Zeke 10-28 23:16 "at ~4 in it says TOUCHING") ----------
    s = xr.fresh(0.4); tipR = s["iris"]["R"]
    away = norm(sub(s["right"]["palm_pos"], tipR))
    palm_to(1, add(tipR, mul(away, 0.12)), s, list(rm.ctrl[1].pos)); time.sleep(0.6)
    sN = xr.fresh(0.3); n0 = sN.get("touch_n", -1); time.sleep(1.0); sN2 = xr.fresh(0.3)
    gapN = dist(sN2["right"]["palm_pos"], sN2["iris"]["R"])
    newN = [t for t in sN2.get("touch", [])][-(sN2.get("touch_n", 0) - n0):] if sN2.get("touch_n", 0) > n0 else []
    print("N near: palm centre %.3f m from my clamp centre; touches played %d %s" % (gapN, sN2.get("touch_n", 0) - n0, newN), flush=True)
    if STRICT:
        R["N1 a palm 12 cm from my clamp (a visible ~7 cm gap) is NOT a touch (was: hands centre-to-centre ≤ 14 cm)"] = n0 >= 0 and gapN >= 0.10 and sN2.get("touch_n", 0) == n0

    # ---------- G: grab my right hand + shake ----------
    me.ev(); s = xr.fresh(0.4); tipR = s["iris"]["R"]; hb0 = me.st()["body"]["hands"]["R"]
    s_ref = s; c_ref = list(rm.ctrl[1].pos)
    palm_to(1, tipR, s_ref, c_ref); time.sleep(1.0)
    with rm.edit():
        rm.ctrl[1].squeeze = 1.0
    time.sleep(0.8)
    s_ref = xr.fresh(0.3); c_ref = list(rm.ctrl[1].pos); p0 = s_ref["right"]["palm_pos"]
    g0 = dist(s_ref["iris"]["R"], p0)                                 # where her clamp sits in my palm when I close it
    tn0 = s_ref.get("touch_n", -1)                                   # (10-31) graded touches from here on, while I HOLD her hand
    # (10-31) a PLAIN hold drifts (±1.5 cm at 0.3 Hz, 3.4 s) — not a handshake (Zeke 10-28: a plain hold counted 4 shakes)
    pre_ev = me.ev(); t0 = time.time()
    while time.time() - t0 < 3.4:
        palm_to(1, add(p0, [0.0, 0.015 * math.sin((time.time() - t0) * 2 * math.pi * 0.3), 0.0]), s_ref, c_ref); time.sleep(0.05)
    drift_ev = me.ev()
    palm_to(1, p0, s_ref, c_ref); time.sleep(0.3)
    follow = []; t0 = time.time()
    while time.time() - t0 < 3.6:
        tt = time.time() - t0
        off = [0.0, 0.06 * math.sin(tt * 2 * math.pi * 1.25), 0.0]          # 1.25 Hz shake, ±6 cm
        palm_to(1, add(p0, off), s_ref, c_ref); time.sleep(0.05)
        xr.poll(); st = xr.last
        follow.append(abs(dist(st["iris"]["R"], st["right"]["palm_pos"]) - g0))
    gev = pre_ev + me.ev()                     # (the drift's own events are judged by G7, not G2)
    sH = xr.fresh(0.2); held_touches = [t for t in sH.get("touch", [])][-(sH.get("touch_n", 0) - tn0):] if sH.get("touch_n", 0) > tn0 else []
    print("G held: touch sounds while holding + shaking: %d %s" % (sH.get("touch_n", 0) - tn0, [t.get("grade") for t in held_touches]), flush=True)
    tip_span = None
    with rm.edit():
        rm.ctrl[1].squeeze = 0.0
    time.sleep(0.4)
    palm_to(1, sub(p0, mul(norm(sub(p0, xr.fresh(0.1)["head"])), 0.25)), xr.last, list(rm.ctrl[1].pos)); time.sleep(2.5)
    gev += me.ev()
    back = dist(me.st()["body"]["hands"]["R"], hb0)
    follow.sort()
    out["G"] = {"follow_p50": follow[len(follow) // 2] if follow else None, "follow_p90": follow[int(len(follow) * 0.9)] if follow else None,
                "events": [{k: e[k] for k in e if k != "t"} for e in gev], "after_release": back}
    print("G grab: VR client sees my clamp p50 %.3f / p90 %.3f m from the grabbing palm while shaking; events %s; back %.3f m" % (
        out["G"]["follow_p50"] or -1, out["G"]["follow_p90"] or -1, [e["type"] for e in gev], back), flush=True)
    if STRICT:
        R["G1 grabbing my hand → I feel it (hand_grabbed by Watcher)"] = any(e["type"] == "hand_grabbed" and e.get("by") == "Watcher" for e in gev)
        R["G2 shaking it → handshake"] = any(e["type"] == "handshake" for e in gev)
        R["G3 my hand stays in the shaker's (VR client's view, p90 ≤ 8 cm)"] = R["G1 grabbing my hand → I feel it (hand_grabbed by Watcher)"] and out["G"]["follow_p90"] is not None and out["G"]["follow_p90"] <= 0.08
        R["G4 let go → released + my hand back home (< 3 cm)"] = any(e["type"] == "hand_released" for e in gev) and back < 0.03
        R["G5 a handshake doesn't carry me (not picked_up)"] = not any(e["type"] == "picked_up" for e in gev)
        R["G6 HOLDING + shaking my hand plays no touch sounds — no rubs, no taps (Zeke 10-28 23:16)"] = tn0 >= 0 and sH.get("touch_n", 0) == tn0
        R["G7 a plain hold that drifts ±1.5 cm is NOT a handshake (only real pumping is)"] = not any(e["type"] == "handshake" for e in drift_ev)
    # ---------- W: walk (left stick) straight into my eye at chest height (Zeke 10-28 22:51 "your CHEST walks right through
    # my eye — his HANDS collide — it should be solid") ----------
    with rm.edit():
        rm.ctrl[0].pos = [-0.25, 0.9, -0.05]; rm.ctrl[1].pos = [0.25, 0.9, -0.05]; rm.ctrl[0].rot = (0, 0, 0, 1); rm.ctrl[1].rot = (0, 0, 0, 1)
    s = xr.fresh(0.8); Hw = s["head"]; fw = s["head_fwd"]; fw = norm([fw[0], 0.0, fw[2]])
    Pw = add(add(Hw, mul(fw, 0.9)), [0.0, -0.30, 0.0])
    me.c({"cmd": "move", "to": Pw}); me.c({"cmd": "look", "at": Hw})
    t0 = time.time()
    while time.time() - t0 < 10 and dist(me.st()["me"], Pw) > 0.01: time.sleep(0.3)
    time.sleep(1.5); m0 = me.st()["me"]
    wrows = []; t0 = time.time()
    with rm.edit(): rm.ctrl[0].stick = [0.0, 1.0]
    while time.time() - t0 < 2.5:
        time.sleep(0.05); xr.poll(); st = xr.last
        e = st["iris"]["eye"]; h = st["head"]
        wrows.append({"ahead": dot(sub([h[0], 0, h[2]], [e[0], 0, e[2]]), fw), "moved": dist(me.st()["me"], m0)})
    with rm.edit(): rm.ctrl[0].stick = [0.0, 0.0]
    time.sleep(0.5)
    wmax = max(r["ahead"] for r in wrows); wmv = max(r["moved"] for r in wrows)
    out["W"] = {"head_ahead_of_my_centre_max": wmax, "i_moved_max": wmv, "rows": wrows[::4]}
    print("W walk-in: the walker's eyes got %+.3f m past my centre (− = stopped short); I was moved %.3f m" % (wmax, wmv), flush=True)
    if STRICT:
        R["W1 walking into my eye at chest height: the body STOPS at me (eyes stay ≥ 15 cm short of my centre), I'm not bulldozed (< 30 cm)"] = wmax <= -0.15 and wmv < 0.30
    json.dump(out, open("/tmp/xr_iris_touch_%s.json" % TAG, "w"), indent=1)
    xr.close()
    for pid in subprocess.run(["pgrep", "-x", "godot"], capture_output=True, text=True).stdout.split():
        try:
            if "7801" in open("/proc/%s/cmdline" % pid).read().replace("\0", " "): os.kill(int(pid), 15)
        except OSError:
            pass
    print("\nRESULTS")
    for k, v in R.items(): check(k, v)
    summary()


if __name__ == "__main__":
    main()

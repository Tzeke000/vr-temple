#!/usr/bin/env python3
"""xr_web.py — SUPERPOWER CONTROLS against a simulated headset (Monado + scripted Quest Touch controllers, SteamVR-like:
no palm pose). Proves Zeke's 10-25 web + flight spec with REAL controller input (trigger/grip values, poses, hand motion)
— every assertion reads the GAME's own state (power_web_vr.gd writes <probe>.web: state lines + events).

    python3 xr_web.py            (~4 min)

  W1 grab wins: a crate at the hand — full trigger grabs it, NO web; trigger up drops it; grip double-tap = grab, no ball
  W2 a half-pressed trigger fires nothing; FULL trigger = a strand leaves + a short haptic pulse
  W3 held when it lands = stuck (+ a firmer pulse)        W4 trigger up = let go, the strand dissolves (fading)
  W5 let go before it lands = it never sticks
  W6 pull-back speed → launch speed (measured table)
  W7 grip twice quickly = a web ball → a blob that glues a crate to the ground, then a 2nd crate to the 1st
  W8 grip on a wall = cling; pull the hand down = climb up 1:1; hand over hand
  W9 flight: A, A in the air; triggers do nothing; a fist punched out = fly that way; open = hover; grab still grabs
"""
import json
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary, quat_mul  # noqa: E402

CITY = (0.0, 0.0, -190.0)          # world.gd CITY_POS (no rotation)


def city(x, y, z): return [x + CITY[0], y + CITY[1], z + CITY[2]]
def sub(a, b): return [a[i] - b[i] for i in range(3)]
def add(a, b): return [a[i] + b[i] for i in range(3)]
def mul(a, k): return [x * k for x in a]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
def norm(a):
    n = math.sqrt(dot(a, a)) or 1.0
    return [x / n for x in a]
def dist(a, b): return math.sqrt(dot(sub(a, b), sub(a, b)))
def ang(a, b): return math.degrees(math.acos(max(-1.0, min(1.0, dot(norm(a), norm(b))))))


def quat_conj(q): return (-q[0], -q[1], -q[2], q[3])
def quat_rot(q, v):
    p = (v[0], v[1], v[2], 0.0)
    r = quat_mul(quat_mul(q, p), quat_conj(q))
    return [r[0], r[1], r[2]]
def quat_look(d):
    """rotation taking (0,0,-1) to d (stage space), no roll"""
    d = norm(d)
    yaw = math.atan2(-d[0], -d[2]); pitch = math.asin(max(-1.0, min(1.0, d[1])))
    qy = (0.0, math.sin(yaw / 2), 0.0, math.cos(yaw / 2))
    qp = (math.sin(pitch / 2), 0.0, 0.0, math.cos(pitch / 2))
    return quat_mul(qy, qp)


class Web:
    """the web probe (<probe>.web) + its command file"""
    def __init__(self, xr):
        self.xr = xr
        self.path = xr.probe + ".web"
        self.ofs = 0
        self.s = None
        self.ev = []
        if not os.path.exists(self.path + ".cmd"): open(self.path + ".cmd", "w").close()

    def poll(self):
        if not os.path.exists(self.path):
            return
        with open(self.path) as f:
            f.seek(self.ofs); data = f.read()
        nl = data.rfind("\n")
        if nl < 0:
            return
        self.ofs += nl + 1
        for ln in data[:nl].split("\n"):
            try:
                d = json.loads(ln)
            except ValueError:
                continue
            if d.get("ev") == "web":
                self.s = d
            elif d.get("ev") == "wev":
                self.ev.append(d["e"])

    def fresh(self, secs=0.3):
        time.sleep(secs)
        self.poll()
        t = self.s["t"] if self.s else 0
        t0 = time.time()
        while time.time() - t0 < 5:
            self.poll()
            if self.s and self.s["t"] > t:
                return self.s
            time.sleep(0.02)
        return self.s

    def cmd(self, **kw):
        with open(self.path + ".cmd", "a") as f:
            f.write(json.dumps(kw) + "\n")

    def mark(self):
        self.poll(); return len(self.ev)

    def since(self, n, ev=None, hand=None):
        self.poll()
        return [e for e in self.ev[n:] if (ev is None or e["ev"] == ev) and (hand is None or e["hand"] == hand)]

    def wait_ev(self, n, ev, hand=None, secs=3.0):
        t0 = time.time()
        while time.time() - t0 < secs:
            got = self.since(n, ev, hand)
            if got:
                return got[0]
            time.sleep(0.02)
        return None


def main():
    for ext in (".web", ".web.cmd"):                              # never let the game replay an old run's commands
        try: os.remove(os.path.join(os.path.dirname(os.path.abspath(__file__)), "run", "probe_touch.jsonl" + ext))
        except OSError: pass
    xr = XR(ctrl="touch", no_palm=True, secs=420)
    R = xr.r
    W = Web(xr)
    with R.edit():
        R.ctrl[0].pos = [-0.21, 1.12, -0.30]
        R.ctrl[1].pos = [0.23, 1.13, -0.29]
    if not check("X0 game up in VR against the simulated headset", xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0, 60) is not None):
        xr.close(); return
    xr.cmd(cmd="set", section="powers", key="power", value="web")
    time.sleep(2.5)
    s = W.fresh(0.5)
    check("X0 the web probe reports (power web)", s is not None and s["power"] == "web", str(s and s["power"]))

    def yaw_q():
        y = W.s["yaw"]
        return (0.0, math.sin(y / 2), 0.0, math.cos(y / 2))

    def to_stage(v):            # a world DIRECTION → stage
        return quat_rot(quat_conj(yaw_q()), v)

    # aim calibration: the aim pose's forward for an identity controller rotation (Touch aim may tilt vs the device)
    with R.edit():
        R.ctrl[1].rot = (0.0, 0.0, 0.0, 1.0); R.ctrl[0].rot = (0.0, 0.0, 0.0, 1.0)
    s = W.fresh(0.5)
    f0 = to_stage(s["hands"][1]["fwd"])
    # q_off: rotation taking (0,0,-1) to f0 (so a target dir d needs rot = look(d) · q_off⁻¹)
    q_off = quat_look(f0)
    print("aim forward at identity (stage):", [round(x, 3) for x in f0], flush=True)

    def aim(i, world_target=None, world_dir=None):
        st = W.fresh(0.15)
        d = world_dir if world_dir is not None else sub(world_target, st["hands"][i]["hand"])
        q = quat_mul(quat_look(to_stage(d)), quat_conj(q_off))
        with R.edit():
            R.ctrl[i].rot = q
        st = W.fresh(0.25)
        return ang(st["hands"][i]["fwd"], d)

    def body(pos, yaw=0.0, vel=(0, 0, 0)):
        W.cmd(cmd="body", pos=pos, yaw=yaw, vel=list(vel))
        time.sleep(0.5)
        return W.fresh(0.3)

    def trig(i, v):
        with R.edit():
            R.ctrl[i].trigger = v
            R.ctrl[i].b["trigger_touch"] = v > 0.02
            R.ctrl[i].b["trigger_click"] = v >= 0.9

    def grip(i, v):
        with R.edit():
            R.ctrl[i].squeeze = v

    # ================================================================ W1 GRAB WINS
    body(city(0, 0.05, 40))
    with R.edit():                                                # reach down to a crate on the street (crouch-height hand)
        R.ctrl[1].pos = [0.23, 0.22, -0.40]
    s = W.fresh(0.6)
    palm = s["hands"][1]["palm"]
    W.cmd(cmd="prop", id="xt_crate", at=[palm[0], 0.1, palm[2]], size=[0.18, 0.18, 0.18], mat="wood")
    time.sleep(1.2)
    n = W.mark()
    trig(1, 1.0)
    W.fresh(0.4)
    s = W.fresh(0.2)
    fired = W.since(n, "fire", 1)
    check("W1 grab wins: full trigger with a crate at the hand grabs it — NO web",
          not fired and s["hands"][1]["holding"] and s["hands"][1]["held"] == "xt_crate",
          "fire events %d, holding %s (%s), events %s" % (len(fired), s["hands"][1]["holding"], s["hands"][1]["held"], [e["ev"] for e in W.since(n)][:6]))
    trig(1, 0.0)
    s = W.fresh(0.5)
    check("W1b trigger up lets go of it", not s["hands"][1]["holding"])
    W.cmd(cmd="prop_to", id="xt_crate", at=[palm[0], 0.1, palm[2]])
    time.sleep(1.0)
    n = W.mark()
    for k in range(2):
        grip(1, 1.0); W.fresh(0.12); grip(1, 0.0); W.fresh(0.12)
    s = W.fresh(0.3)
    check("W1c grip twice with the crate in reach = a grab, never a web ball", not W.since(n, "ball"),
          "events %s" % [e["ev"] for e in W.since(n)][:8])
    W.cmd(cmd="prop_to", id="xt_crate", at=city(-5, 0.3, 30))
    with R.edit():
        R.ctrl[1].pos = [0.23, 1.13, -0.29]
    time.sleep(0.5)

    # ================================================================ W2–W5 SHOOT, STICK, LET GO
    bridge = city(0, 32.8, 28)
    body(city(0, 0.05, 40))
    with R.edit():
        R.ctrl[1].pos = [0.25, 1.45, -0.35]
    err = aim(1, world_target=bridge)
    print("aimed at the bridge: %.1f° off" % err, flush=True)
    n = W.mark()
    trig(1, 0.8)                                                      # half way: nothing
    W.fresh(0.4)
    check("W2 a trigger at 0.8 (not fully pressed) shoots nothing", not W.since(n, "fire"))
    n = W.mark()
    trig(1, 1.0)
    fe = W.wait_ev(n, "fire", 1, 1.0)
    bz = [e for e in W.since(n, "buzz", 1) if e["kind"] == "fire"]
    check("W2b FULL trigger = a strand leaves that hand + a SHORT haptic pulse",
          fe is not None and bool(bz) and bz[0]["secs"] <= 0.05, "fire %s, buzz %s" % (fe, bz[:1]))
    at = W.wait_ev(n, "attach", 1, 1.5)
    s = W.fresh(0.2)
    lat = (at["t"] - fe["t"]) if at and fe else -1
    bz2 = [e for e in W.since(n, "buzz", 1) if e["kind"] == "attach"]
    check("W3 still held when it lands = STUCK (+ a firmer pulse)", at is not None and s["hands"][1]["on"] and bool(bz2) and bool(bz) and bz2[0]["amp"] > bz[0]["amp"],
          "landed after %.3f s (%.1f m away → %.0f m/s), anchor %s" % (lat, dist(fe["to"], W.s["hands"][1]["hand"]) if fe else -1,
                                                               dist(fe["to"], s["hands"][1]["hand"]) / lat if lat > 0 else -1, s["hands"][1]["anchor"]))
    time.sleep(1.0)
    n = W.mark()
    trig(1, 0.0)
    de = W.wait_ev(n, "detach", 1, 1.0)
    s = W.fresh(0.1)
    check("W4 trigger up = let go; the strand dissolves (fades, then gone)", de is not None and not s["hands"][1]["on"] and s["fades"] >= 1,
          "fading strands %d" % s["fades"])
    s = W.fresh(1.2)
    check("W4b …and it's gone", s["fades"] == 0 and not s["hands"][1]["on"])
    body(city(0, 0.05, 40))
    aim(1, world_target=bridge)
    n = W.mark()
    trig(1, 1.0); time.sleep(0.05); trig(1, 0.0)
    time.sleep(1.0)
    s = W.fresh(0.2)
    check("W5 let go before it lands = it never sticks", bool(W.since(n, "fire", 1)) and not W.since(n, "attach", 1) and not s["hands"][1]["on"],
          "events %s" % [e["ev"] for e in W.since(n)])

    # ================================================================ W6 PULL-BACK SPEED → LAUNCH SPEED
    table = []
    for spd in [0.5, 1.5, 2.5, 3.5, 5.0]:
        trig(1, 0.0)
        with R.edit():
            R.ctrl[1].pos = [0.2, 1.75, -0.25]                     # hand up toward the anchor
        body(city(0, 8.0, 28))
        aim(1, world_target=bridge)
        n = W.mark()
        trig(1, 1.0)
        if not W.wait_ev(n, "attach", 1, 1.5):
            table.append([spd, None]); continue
        t0 = time.time()                                          # hang until still (the attach tug bounces a little)
        while time.time() - t0 < 6.0:
            s = W.fresh(0.1)
            if math.sqrt(dot(s["body"]["vel"], s["body"]["vel"])) < 0.06: break
        s = W.fresh(0.3)
        chest = add(s["body"]["pos"], [0, 1.2, 0])
        u = norm(sub(s["hands"][1]["anchor"], chest))
        c0 = dot(s["body"]["vel"], u)
        back = to_stage(mul(u, -1.0))
        p0 = list(R.ctrl[1].pos)
        steps = 18                                                 # a 0.15 s stroke at 120 Hz
        n2 = W.mark()
        for k in range(steps):
            with R.edit():
                R.ctrl[1].pos = add(p0, mul(back, spd * (k + 1) / 120.0))
            time.sleep(1 / 120.0)
        best = c0
        t0 = time.time()
        while time.time() - t0 < 0.5:
            s = W.fresh(0.0)
            best = max(best, dot(s["body"]["vel"], u))
        fl = W.since(n2, "fling", 1)
        table.append([spd, round(best - c0, 2), fl[0]["speed"] if fl else 0.0])
        trig(1, 0.0)
        time.sleep(0.3)
        with R.edit():
            R.ctrl[1].pos = [0.25, 1.45, -0.35]
    print("PULL → LAUNCH (hand m/s back along the strand, measured launch m/s along it, the game's fling speed):", table, flush=True)
    ok = all(r[1] is not None for r in table)
    mono = ok and all(table[k][1] >= table[k - 1][1] - 0.3 for k in range(1, len(table)))
    check("W6 a harder pull = a faster fling (monotonic; a slow pull ≈ just the arm; ≥ 15 m/s at 3.5 m/s; capped ≤ 23)",
          mono and table[0][1] < 1.5 and table[3][1] >= 15.0 and table[4][1] <= 23.5, str(table))

    # ================================================================ W7 WEB BALLS + GLUE
    body(city(-3, 0.05, 66))
    s = W.fresh(0.5)
    hd = s["head"]
    fwd = [-math.sin(s["yaw"]), 0.0, -math.cos(s["yaw"])]
    ca = add([hd[0], 0.0, hd[2]], add(mul(fwd, 5.0), [0, 0.105, 0]))   # (past XR Tools' 3 m ranged grab — pointing at it within 3 m GRABS it)
    W.cmd(cmd="prop", id="xt_g", at=ca, size=[0.2, 0.2, 0.2], mat="wood")
    time.sleep(1.5)
    with R.edit():
        R.ctrl[1].pos = [0.25, 1.2, -0.35]
    seam = add(ca, add([0, -0.085, 0], mul(fwd, -0.11)))           # the crate's front bottom edge (where it meets the street)
    s = W.fresh(0.2)
    hand = s["hands"][1]["hand"]
    # a ball flies 26 m/s + 1.5 up, falls: aim a touch low so it lands on the seam (solve the drop)
    d = sub(seam, hand); flat = math.sqrt(d[0] ** 2 + d[2] ** 2); tfl = flat / 26.0
    aim_pt = add(seam, [0, 0.5 * 9.81 * tfl * tfl - 1.5 * tfl, 0])
    aim(1, world_target=aim_pt)
    n = W.mark()
    grip(1, 1.0); W.fresh(0.1); grip(1, 0.0); W.fresh(0.1); grip(1, 1.0); W.fresh(0.1); grip(1, 0.0)
    be = W.wait_ev(n, "ball", 1, 1.0)
    bb = [e for e in W.since(n, "buzz", 1) if e["kind"] == "ball"]
    time.sleep(1.0)
    s = W.fresh(0.2)
    bl = [b for b in s["blobs"] if b["a"] == "p:xt_g" or b["b"] == "p:xt_g"]
    check("W7 grip twice quickly (nothing in reach) = a web ball (+ a pulse)", be is not None and bool(bb), "%s; events %s" % (be, [e["ev"] for e in W.since(n)]))
    check("W7b the ball lands on the seam and GLUES the crate to the ground", any(b["b"] != "" for b in bl), str(bl))
    # a second crate on top, a ball at the seam between them
    cb = add(ca, [0, 0.205, 0])
    W.cmd(cmd="prop", id="xt_h", at=cb, size=[0.2, 0.2, 0.2], mat="wood")
    time.sleep(1.5)
    seam2 = add(ca, add([0, 0.1, 0], mul(fwd, -0.11)))
    s = W.fresh(0.2)
    d = sub(seam2, s["hands"][1]["hand"]); flat = math.sqrt(d[0] ** 2 + d[2] ** 2); tfl = flat / 26.0
    aim(1, world_target=add(seam2, [0, 0.5 * 9.81 * tfl * tfl - 1.5 * tfl, 0]))
    n = W.mark()
    grip(1, 1.0); W.fresh(0.1); grip(1, 0.0); W.fresh(0.1); grip(1, 1.0); W.fresh(0.1); grip(1, 0.0)
    time.sleep(1.2)
    s = W.fresh(0.2)
    pair = [b for b in s["blobs"] if {b["a"], b["b"]} == {"p:xt_g", "p:xt_h"}]
    check("W7c …and a second ball glues the crate on top TO the first (two objects together)", bool(pair), str(s["blobs"]))
    left = [b["left"] for b in s["blobs"]]
    check("W7d each blob lives ~2 minutes (time left 110–120 s now)", bool(left) and all(110.0 <= x <= 120.0 for x in left), str(left))

    # ================================================================ W8 WALL CLING + CLIMB
    trig(1, 0.0)
    wall_x = 7.369                                                # (city.gd: the east canyon tower's face — printed by the offline suite)
    body([wall_x - 0.42, 0.05, -180.0], yaw=-math.pi / 2)
    with R.edit():
        R.ctrl[1].pos = [0.12, 1.55, -0.40]; R.ctrl[1].rot = (0.0, 0.0, 0.0, 1.0)
        R.ctrl[0].pos = [-0.12, 1.25, -0.40]; R.ctrl[0].rot = (0.0, 0.0, 0.0, 1.0)
    s = W.fresh(1.0)
    y0 = s["head"][1]                                             # (the HEAD: XR Tools shrinks the body capsule while climbing)
    print("at the wall: right palm %s (wall x %.3f), body %s" % (s["hands"][1]["palm"], wall_x, s["body"]["pos"]), flush=True)
    n = W.mark()
    grip(1, 1.0)
    ce = W.wait_ev(n, "cling", 1, 1.0)
    s = W.fresh(0.3)
    y1 = s["head"][1]
    p0 = list(R.ctrl[1].pos)
    for k in range(60):                                          # pull the right hand 0.5 m down over 0.5 s
        with R.edit():
            R.ctrl[1].pos = add(p0, [0, -0.5 * (k + 1) / 60.0, 0])
        time.sleep(1 / 120.0)
    s = W.fresh(0.5)
    y2 = s["head"][1]
    check("W8 grip on a wall = CLING (+ a pulse)", ce is not None and s["climbing"], str(ce))
    check("W8b grabbing doesn't move me; pulling the hand 0.5 m down = I climb 0.5 m up (1:1)", abs(y1 - y0) < 0.05 and abs((y2 - y1) - 0.5) < 0.08, "head y %.3f → (grip) %.3f → (pull) %.3f" % (y0, y1, y2))
    # hand over hand: left grabs higher, right lets go, pull the left down
    with R.edit():
        R.ctrl[0].pos = [-0.12, 1.55, -0.40]
    W.fresh(0.3)
    n = W.mark()
    grip(0, 1.0)
    W.wait_ev(n, "cling", 0, 1.0)
    grip(1, 0.0)
    W.fresh(0.2)
    with R.edit():
        R.ctrl[1].pos = p0
    q0 = list(R.ctrl[0].pos)
    for k in range(60):
        with R.edit():
            R.ctrl[0].pos = add(q0, [0, -0.5 * (k + 1) / 60.0, 0])
        time.sleep(1 / 120.0)
    s = W.fresh(0.5)
    y3 = s["head"][1]
    check("W8c hand over hand: up the wall ≥ 0.9 m", y3 - y0 >= 0.9 and s["climbing"], "head y %.2f → %.2f" % (y0, y3))
    n = W.mark()
    grip(0, 0.0)
    s = W.fresh(1.5)
    check("W8d let go = off the wall (I drop)", not s["climbing"] and s["head"][1] < y3 - 0.3, "head y %.2f" % s["head"][1])
    with R.edit():
        R.ctrl[0].pos = [-0.21, 1.12, -0.30]; R.ctrl[1].pos = [0.23, 1.13, -0.29]

    # ================================================================ W9 FLIGHT
    xr.cmd(cmd="set", section="powers", key="power", value="flight")
    body(city(0, 0.05, 50))
    time.sleep(0.8)
    def press_a():
        with R.edit():
            R.ctrl[1].b["a_click"] = True
        time.sleep(0.08)
        with R.edit():
            R.ctrl[1].b["a_click"] = False
    n = W.mark()
    press_a(); time.sleep(0.15); press_a()
    s = W.fresh(0.5)
    fe = W.since(n, "flight")
    check("W9 A, then A again in the air = flying", s["flying"], str(fe))
    with R.edit():                                                # punch UP first: climb clear of the street
        R.ctrl[1].pos = [0.17, 2.0, -0.2]; R.ctrl[1].rot = (0.0, 0.0, 0.0, 1.0)
    grip(1, 1.0); time.sleep(1.0); grip(1, 0.0)
    time.sleep(3.0)
    s0 = W.fresh(0.3)
    print("climbed to y %.2f (flying %s)" % (s0["body"]["pos"][1], s0["flying"]), flush=True)
    n = W.mark()
    trig(0, 1.0); trig(1, 1.0)
    s1 = W.fresh(1.2)
    v = s1["body"]["vel"]
    check("W9b triggers do NOTHING in flight (free for grabbing / menus) — no motion, no web",
          math.sqrt(dot(v, v)) < 0.3 and not W.since(n, "fire"), "vel %s" % v)
    trig(0, 0.0); trig(1, 0.0)
    # one fist punched straight out in front (stage −Z, at shoulder height)
    with R.edit():
        R.ctrl[1].pos = [0.17, 1.38, -0.62]; R.ctrl[1].rot = (0.0, 0.0, 0.0, 1.0)
    n = W.mark()
    grip(1, 1.0)
    time.sleep(1.6)
    s = W.fresh(0.1)
    v = s["body"]["vel"]
    fwd = [-math.sin(s["yaw"]), 0.0, -math.cos(s["yaw"])]
    spd = math.sqrt(dot(v, v))
    check("W9c a FIST punched out = fly that way at cruise (≈9 m/s) + a pulse",
          abs(spd - 9.0) < 1.2 and ang(v, fwd) < 12.0 and bool(W.since(n, "thrust", 1)), "%.1f m/s, %.0f° off forward" % (spd, ang(v, fwd)))
    with R.edit():
        R.ctrl[0].pos = [-0.17, 1.38, -0.62]; R.ctrl[0].rot = (0.0, 0.0, 0.0, 1.0)
    grip(0, 1.0)
    time.sleep(1.5)
    s = W.fresh(0.1)
    vb = math.sqrt(dot(s["body"]["vel"], s["body"]["vel"]))
    check("W9d both fists out = boost (≈22 m/s)", abs(vb - 22.0) < 2.0, "%.1f m/s" % vb)
    grip(0, 0.0); grip(1, 0.0)
    time.sleep(4.5)
    s = W.fresh(0.2)
    vh = math.sqrt(dot(s["body"]["vel"], s["body"]["vel"]))
    check("W9e open hands = hover (stopped, still flying)", vh < 0.3 and s["flying"], "%.2f m/s" % vh)
    # grab still grabs in flight: a crate at the hand + grip = held, no thrust
    with R.edit():
        R.ctrl[1].pos = [0.23, 1.13, -0.29]; R.ctrl[0].pos = [-0.21, 1.12, -0.30]
    s = W.fresh(0.5)
    W.cmd(cmd="prop", id="xt_f", at=s["hands"][1]["palm"], size=[0.18, 0.18, 0.18], mat="wood")
    time.sleep(0.1)
    W.cmd(cmd="prop_to", id="xt_f", at=W.fresh(0.05)["hands"][1]["palm"])
    grip(1, 1.0)
    s = W.fresh(0.6)
    with R.edit():
        R.ctrl[1].pos = [0.17, 1.38, -0.62]                     # …even punched out while holding it
    s = W.fresh(1.0)
    vg = math.sqrt(dot(s["body"]["vel"], s["body"]["vel"]))
    check("W9f in flight a grip near a crate GRABS it (no thrust)", s["hands"][1]["holding"] and vg < 0.5, "holding %s, %.2f m/s" % (s["hands"][1]["holding"], vg))
    grip(1, 0.0)
    n = W.mark()
    press_a(); time.sleep(0.15); press_a()
    s = W.fresh(0.5)
    check("W9g A twice = stop flying", not s["flying"])
    # web power: the same A-A does NOT start flight
    xr.cmd(cmd="set", section="powers", key="power", value="web")
    body(city(0, 0.05, 50))
    time.sleep(0.6)
    press_a(); time.sleep(0.15); press_a()
    s = W.fresh(0.8)
    check("W9h with the WEB power A-A is just a jump (no flight)", not s["flying"])
    xr.close()


if __name__ == "__main__":
    try:
        main()
    finally:
        os.system("bash %s/xr_down.sh" % os.path.dirname(os.path.abspath(__file__)))
    sys.exit(1 if summary() else 0)

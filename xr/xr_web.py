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
    xr = XR(ctrl="touch", no_palm=True, secs=1000)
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
    lo = W.wait_ev(n, "loose", 1, 1.0)
    s = W.fresh(0.3)
    loose = s["strands"]["loose"]
    check("W4 trigger up = the hand lets go; the strand stays HANGING from its anchor (10 s)", de is not None and lo is not None and not s["hands"][1]["on"]
          and len(loose) == 1 and 9.0 < list(loose.values())[0]["t_left"] <= 10.0, str(loose))
    lid = lo["id"] if lo else ""
    # walk up to it and grab it at ~9 s: the clock pauses; let go: a fresh 10 s
    time.sleep(max(0.0, 8.0 - (W.fresh(0.0)["t"] - lo["t"]))) if lo else None
    s = W.fresh(0.1)
    L = s["strands"]["loose"].get(lid, {})
    end = L.get("end", bridge); anc = bridge
    tgt = [anc[0] + (end[0] - anc[0]) * 0.95, 1.3, anc[2] + (end[2] - anc[2]) * 0.95]      # (low on the strand — it hangs straight down)
    tgt[1] = s["body"]["pos"][1] + 1.3
    off = sub(s["hands"][1]["palm"], s["body"]["pos"])
    W.cmd(cmd="body", pos=[tgt[0] - off[0], s["body"]["pos"][1] + 0.05, tgt[2] - off[2]], yaw=s["yaw"])
    time.sleep(0.6)
    s = W.fresh(0.1)
    print("at the hanging strand: palm %s strand %s → %s, t_left %s" % (s["hands"][1]["palm"], anc, s["strands"]["loose"].get(lid, {}).get("end"), s["strands"]["loose"].get(lid, {}).get("t_left")), flush=True)
    n = W.mark()
    grip(1, 1.0)
    ge = W.wait_ev(n, "strand_grab", 1, 1.0)
    s = W.fresh(0.2)
    t_at_grab = s["strands"]["loose"].get(lid, {}).get("t_left", -1)
    time.sleep(3.0)
    s = W.fresh(0.1)
    L2 = s["strands"]["loose"].get(lid)
    check("W4b grabbed at ~9 s (grip): it's mine again (swing on it) and its clock PAUSES", ge is not None and s["hands"][1]["on"] and L2 is not None and L2["held"] >= 1
          and abs(L2["t_left"] - t_at_grab) < 0.05, "grab %s, t_left at grab %.2f → 3 s later %s" % (bool(ge), t_at_grab, L2 and L2["t_left"]))
    n = W.mark()
    grip(1, 0.0)
    W.wait_ev(n, "loose_release", 1, 1.0)
    s = W.fresh(0.2)
    L3 = s["strands"]["loose"].get(lid)
    check("W4c let go again: a FRESH 10 s", L3 is not None and L3["t_left"] > 9.5, str(L3))
    time.sleep(10.6)
    s = W.fresh(0.1)
    check("W4d …then it dissolves", lid not in s["strands"]["loose"], str(s["strands"]["loose"]))
    body(city(0, 0.05, 40))
    with R.edit():
        R.ctrl[1].pos = [0.25, 1.45, -0.35]
    aim(1, world_target=bridge)
    n = W.mark()
    trig(1, 1.0); time.sleep(0.05); trig(1, 0.0)
    time.sleep(1.0)
    s = W.fresh(0.2)
    check("W5 let go before it lands = not in my hand — it hangs loose from where it landed", bool(W.since(n, "fire", 1)) and not W.since(n, "attach", 1)
          and not s["hands"][1]["on"] and any(e.get("landed") for e in W.since(n, "loose", 1)), "events %s" % [e["ev"] for e in W.since(n)])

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
    aim(1, world_target=seam)                                     # (balls fly straight: no drop to allow for)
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
    aim(1, world_target=seam2)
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

    # ================================================================ W10 ANALOG REEL (spec §4: 20 % gentle, 100 % fast, down pays out)
    def stick(i, y):
        with R.edit():
            R.ctrl[i].stick = [0.0, y]; R.ctrl[i].b["thumbstick_touch"] = abs(y) > 0.01
    def click(i):
        with R.edit():
            R.ctrl[i].b["thumbstick_click"] = True
        W.fresh(0.15)
        with R.edit():
            R.ctrl[i].b["thumbstick_click"] = False
        W.fresh(0.15)
    def hang_under_bridge(height=8.0):
        trig(1, 0.0); W.fresh(0.2)
        with R.edit():
            R.ctrl[1].pos = [0.2, 1.75, -0.25]
        body(city(0, height, 28))
        aim(1, world_target=bridge)
        n = W.mark()
        trig(1, 1.0)
        ok = W.wait_ev(n, "attach", 1, 1.5) is not None
        t0 = time.time()
        while ok and time.time() - t0 < 6.0:
            s = W.fresh(0.1)
            if math.sqrt(dot(s["body"]["vel"], s["body"]["vel"])) < 0.06: break
        return ok
    ok = hang_under_bridge()
    s = W.fresh(0.3); L0 = s["hands"][1]["len"]; h0 = s["head"][1]
    stick(1, 0.2); time.sleep(2.0); s = W.fresh(0.0); L1 = s["hands"][1]["len"]
    stick(1, 1.0); time.sleep(1.0); s = W.fresh(0.0); L2 = s["hands"][1]["len"]; v_up = s["body"]["vel"][1]
    stick(1, -0.6); time.sleep(1.0); s = W.fresh(0.0); L3 = s["hands"][1]["len"]
    stick(1, 0.0); time.sleep(1.0); s = W.fresh(0.0); L4 = s["hands"][1]["len"]
    r20 = (L0 - L1) / 2.0; r100 = (L1 - L2) / 1.0
    print("REEL: rope %.2f → (20%% 2 s) %.2f → (100%% 1 s) %.2f → (-60%% 1 s) %.2f → (centred 1 s) %.2f m; rising %.1f m/s at full" % (L0, L1, L2, L3, L4, v_up), flush=True)
    check("W10 thumbstick 20 % reels in GENTLY (0.05–0.6 m/s)", ok and 0.05 < r20 < 0.6, "%.2f m/s" % r20)
    check("W10b thumbstick 100 % reels in FAST (≥ 6 m/s)", ok and r100 >= 6.0, "%.2f m/s" % r100)
    check("W10c thumbstick down pays out (I go down); centred holds the length (near-fixed)", ok and L3 > L2 + 1.0 and abs(L4 - L3) < 0.2, "out +%.2f m, centred drift %.3f m" % (L3 - L2, L4 - L3))
    stick(1, 1.0); time.sleep(0.6); s = W.fresh(0.0); vb = s["body"]["vel"]
    n = W.mark(); trig(1, 0.0); s = W.fresh(0.05); va = s["body"]["vel"]
    stick(1, 0.0)
    check("W10d letting go keeps the velocity I had", dot(va, va) >= dot(vb, vb) * 0.9, "before %s after %s" % (vb, va))
    time.sleep(2.0)

    # ================================================================ W10e/f SLACK WEB ON THE GROUND: the LEFT stick still WALKS, A still JUMPS
    # (Zeke 10-29: with a slack pendulum web he could only walk in real life, never with the joystick — and no jump)
    trig(1, 0.0)
    body([7.369 - 0.45, 0.05, -180.0], yaw=-math.pi / 2)
    with R.edit():
        R.ctrl[1].pos = [0.12, 1.3, -0.26]
    s = W.fresh(0.6)
    aim(1, world_target=[7.369 + 0.05, 20.0, s["hands"][1]["hand"][2]])
    n = W.mark(); trig(1, 1.0); att = W.wait_ev(n, "attach", 1, 1.5)
    stick(1, -1.0); time.sleep(0.8); stick(1, 0.0)               # slack: I stand
    s = W.fresh(0.6); p0 = s["body"]["pos"]
    stick(0, -1.0); time.sleep(1.5)                              # left stick BACK = walk away from the wall
    s = W.fresh(0.0); p1 = s["body"]["pos"]; on_w = s["hands"][1]["on"]
    stick(0, 0.0)
    walked = math.hypot(p1[0] - p0[0], p1[2] - p0[2])
    check("W10e slack web on the ground: the LEFT STICK still WALKS me (≥ 1 m in 1.5 s), web still in my hand",
          att is not None and walked >= 1.0 and on_w, "walked %.2f m, web on %s" % (walked, on_w))
    s = W.fresh(0.4); y0 = s["body"]["pos"][1]
    with R.edit():
        R.ctrl[1].b["a_click"] = True
    time.sleep(0.08)
    with R.edit():
        R.ctrl[1].b["a_click"] = False
    peak = y0; t0 = time.time()
    while time.time() - t0 < 1.0:
        peak = max(peak, W.fresh(0.0)["body"]["pos"][1])
    check("W10f slack web on the ground: A still JUMPS (≥ 0.2 m)", peak - y0 >= 0.2, "rose %.2f m" % (peak - y0))
    trig(1, 0.0); time.sleep(0.5)

    # ================================================================ W11 TIE-OFF (thumbstick click) + climb a tied strand + click dissolves it
    # stand at the tower wall, web the wall high above, then tie the strand to the wall right where my hand is
    trig(1, 0.0)
    wall_x = 7.369
    body([wall_x - 0.45, 0.05, -180.0], yaw=-math.pi / 2)
    with R.edit():
        R.ctrl[1].pos = [0.12, 1.3, -0.26]                       # 15 cm off the wall (a hand INSIDE the wall would shoot out of it)
    s = W.fresh(0.6)
    aim(1, world_target=[wall_x + 0.05, 20.0, s["hands"][1]["hand"][2]])
    n = W.mark(); trig(1, 1.0); W.wait_ev(n, "attach", 1, 1.5)
    stick(1, -1.0); time.sleep(0.5); stick(1, 0.0)               # a little slack (so I stand, not hang)
    with R.edit():
        R.ctrl[1].rot = (0.0, 0.0, 0.0, 1.0)
    s = W.fresh(0.8)
    tie_hand = s["hands"][1]["palm"]
    n = W.mark(); click(1)
    te = W.wait_ev(n, "tie", 1, 1.0)
    s = W.fresh(0.3)
    built = s["strands"]["built"]
    check("W11 thumbstick click ties the held strand to the wall at my hand (+ confirm buzz); my hand is free", te is not None and len(built) == 1 and not s["hands"][1]["on"]
          and any(e["kind"] == "tie" for e in W.since(n, "buzz", 1)), "%s %s (palm %s)" % (te, built, tie_hand))
    trig(1, 0.0)
    grip(1, 0.0)
    with R.edit():
        R.ctrl[1].pos = [0.12, 1.45, -0.26]                      # a little higher up the tied strand
    s = W.fresh(0.6); h0 = s["head"][1]
    n = W.mark(); grip(1, 1.0)
    bg = W.wait_ev(n, "built_grab", 1, 1.0)
    s = W.fresh(0.3); h1 = s["head"][1]
    p0 = list(R.ctrl[1].pos)
    for k in range(48):
        with R.edit():
            R.ctrl[1].pos = add(p0, [0, -0.4 * (k + 1) / 48.0, 0])
        time.sleep(1 / 120.0)
    s = W.fresh(0.5); h2 = s["head"][1]
    check("W11b grip a tied strand = hold it; pull down = climb it", bg is not None and s["hands"][1]["state"] == "GRIPPING_WEB" and abs((h2 - h1) - 0.4) < 0.1,
          "grab %s, head %.2f → %.2f → %.2f" % (bool(bg), h0, h1, h2))
    n = W.mark(); click(1)
    de = W.wait_ev(n, "dissolve", 1, 1.0)
    s = W.fresh(0.4)
    check("W11c gripping it + thumbstick click dissolves just that strand", de is not None and len(s["strands"]["built"]) == 0 and s["hands"][1]["state"] == "FREE", str(s["strands"]["built"]))
    grip(1, 0.0); time.sleep(1.5)

    # ================================================================ W12 TIE TO MY OWN TORSO (hands-free) + untie
    with R.edit():
        R.ctrl[1].pos = [0.2, 1.75, -0.25]
    body(city(0, 0.05, 28.6))
    aim(1, world_target=bridge)
    n = W.mark(); trig(1, 1.0); W.wait_ev(n, "attach", 1, 1.5)
    with R.edit():
        R.ctrl[1].pos = [0.06, 1.18, -0.12]                       # the hand at my chest
    W.fresh(0.4)
    n = W.mark(); click(1); trig(1, 0.0)
    s = W.fresh(0.5)
    check("W12 click with the hand at my chest ties the strand to my TORSO — the trigger can let go, I'm still on it",
          any(e.get("to") == "torso" for e in W.since(n, "tie", 1)) and s["torso"] and not s["hands"][1]["on"] and s["hands"][1]["state"] == "FREE", "torso %s" % s["torso"])
    with R.edit():
        R.ctrl[0].pos = [-0.06, 1.18, -0.12]
    W.fresh(0.3)
    n = W.mark(); click(0)
    s = W.fresh(0.4)
    check("W12b an empty hand at my chest + click unties it (it hangs loose)", bool(W.since(n, "untie", 0)) and not s["torso"] and len(s["strands"]["loose"]) >= 1,
          str(s["strands"]["loose"]))
    with R.edit():
        R.ctrl[0].pos = [-0.21, 1.12, -0.30]; R.ctrl[1].pos = [0.23, 1.13, -0.29]

    # ================================================================ W13 BALL SIZE: double grip + HOLD cycles (1/2/3 pulses), release only SELECTS
    body(city(-3, 0.05, 66))
    with R.edit():
        R.ctrl[1].pos = [0.25, 1.3, -0.35]; R.ctrl[1].rot = (0.0, 0.0, 0.0, 1.0)
    W.fresh(0.5)
    n = W.mark()
    grip(1, 1.0); W.fresh(0.08); grip(1, 0.0); W.fresh(0.08); grip(1, 1.0)
    time.sleep(1.85)                                              # two steps (size_cycle_s 0.8, 10-30): large, then extra-large
    grip(1, 0.0)
    s = W.fresh(0.7)
    sz = W.since(n, "size", 1); pul = [e for e in W.since(n, "buzz", 1) if e["kind"] == "size"]
    check("W13 double grip + hold cycles normal → large → XL with 1/2/3 pulses; letting go SELECTS (no ball)",
          [e["size"] for e in sz] == ["large", "extra-large"] and len(pul) == 5 and bool(W.since(n, "size_selected", 1)) and not W.since(n, "ball", 1) and s["hands"][1]["size"] == 2,
          "sizes %s, pulses %d, balls %d" % ([e["size"] for e in sz], len(pul), len(W.since(n, "ball", 1))))
    # W13c (Zeke 10-29: the size buzzes were "too quick to tell apart" — 30 ms buzzes 60 ms apart): each pulse ≥ 50 ms, the
    # gaps inside a train ≥ 100 ms of silence, ≥ 2× that between one size's train and the next, and each size stronger
    tr = {}
    for e in pul: tr.setdefault(e.get("of"), []).append(e)
    gaps = [round(b["t"] - a["t"] - a["secs"], 3) for k in tr for a, b in zip(tr[k], tr[k][1:])]
    between = round(tr[3][0]["t"] - tr[2][-1]["t"] - tr[2][-1]["secs"], 3) if 2 in tr and 3 in tr else -1
    check("W13c the size buzzes are DISTINCT: 2 then 3 pulses ≥ 50 ms, gaps ≥ 100 ms, ≥ 2× the gap between sizes, XL stronger",
          sorted(tr) == [2, 3] and len(tr[2]) == 2 and len(tr[3]) == 3 and all(e["secs"] >= 0.05 for e in pul) and gaps and min(gaps) >= 0.1
          and between >= 2 * max(gaps) and tr[3][0]["amp"] > tr[2][0]["amp"],
          "pulse s %s · gaps %s · between sizes %.3f s · amps %s" % (sorted({e["secs"] for e in pul}), gaps, between, [tr[k][0]["amp"] for k in sorted(tr)]))
    n = W.mark()
    grip(1, 1.0); W.fresh(0.08); grip(1, 0.0); W.fresh(0.08); grip(1, 1.0); W.fresh(0.08); grip(1, 0.0)
    be = W.wait_ev(n, "ball", 1, 1.0)
    check("W13b a quick double click then fires a ball of the SELECTED size", be is not None and be["size"] == "extra-large", str(be))
    time.sleep(1.0)

    # ================================================================ W14 MATERIAL: B twice = sticky ↔ elastic for that hand
    def press_b():
        with R.edit():
            R.ctrl[1].b["b_click"] = True
        time.sleep(0.07)
        with R.edit():
            R.ctrl[1].b["b_click"] = False
        time.sleep(0.07)
    n = W.mark(); press_b(); press_b()
    s = W.fresh(0.7)                                             # (10-26: acted on once the taps STOP — double_tap_s 0.4)
    me = W.since(n, "material", 1)
    check("W14 right B twice: that hand's balls become ELASTIC (+ its own buzz)", bool(me) and me[0]["mat"] == "elastic" and s["hands"][1]["mat"] == "elastic"
          and s["hands"][0]["mat"] == "sticky" and any(e["kind"] == "elastic" for e in W.since(n, "buzz", 1)), str(me))
    n = W.mark(); press_b(); press_b(); s = W.fresh(0.7)
    check("W14b …twice again: back to STICKY", s["hands"][1]["mat"] == "sticky")
    n = W.mark(); press_b(); time.sleep(0.6); s = W.fresh(0.1)
    check("W14c a single B is NOT a material change (it keeps its old meaning)", not W.since(n, "material") and s["hands"][1]["mat"] == "sticky")
    # W14d (Zeke 10-26) TRIPLE-tap B with the web power = mic off — and the balls do NOT flip; again = mic back on
    mic0 = xr.fresh(0.1)["mic_on"]
    n = W.mark(); press_b(); press_b(); press_b(); W.fresh(0.8)
    mic1 = xr.fresh(0.1)["mic_on"]; s = W.fresh(0.05); mat1 = s["hands"][1]["mat"]
    press_b(); press_b(); press_b(); W.fresh(0.8)
    mic2 = xr.fresh(0.1)["mic_on"]
    check("W14d web power: triple-tap B toggles the MIC and never the ball material", mic0 is True and mic1 is False and mic2 is True
          and mat1 == "sticky" and not W.since(n, "material"), "mic %s→%s→%s, mat %s, flips %d" % (mic0, mic1, mic2, mat1, len(W.since(n, "material"))))

    # W14e (Zeke 10-26, option 2) a single B tap SHOOTS a web ball from the right hand, a single Y from the left — after the
    # tap window (so a double/triple never throws one); the double/triple taps above threw none
    def press_y():
        with R.edit():
            R.ctrl[0].b["b_click"] = True
        time.sleep(0.07)
        with R.edit():
            R.ctrl[0].b["b_click"] = False
    n = W.mark(); press_b(); W.fresh(0.8); br = W.since(n, "ball", 1)
    n2 = W.mark(); press_y(); W.fresh(0.8); bl = W.since(n2, "ball", 0)
    check("W14e single B = a web ball from the RIGHT hand, single Y = from the LEFT (one each)", len(br) == 1 and len(bl) == 1,
          "right %d, left %d" % (len(br), len(bl)))
    time.sleep(1.0)

    # ================================================================ W15 THE LASER PISTOL: its trigger fires IT; the other hand still webs
    s = W.fresh(0.2)
    if s.get("gun"):
        with R.edit():
            R.ctrl[1].pos = [0.23, 1.0, -0.35]
        s = W.fresh(0.4)
        off = sub(s["hands"][1]["palm"], s["body"]["pos"]); g = s["gun"]["at"]
        W.cmd(cmd="body", pos=[g[0] - off[0], g[1] - off[1] - 0.0, g[2] - off[2]], yaw=s["yaw"])   # (the pistol sits in its socket: go to it)
        time.sleep(0.8)
        s = W.fresh(0.2)
        print("at the pistol: palm %s gun %s" % (s["hands"][1]["palm"], s["gun"]["at"]), flush=True)
        n = W.mark(); grip(1, 1.0)
        s = W.fresh(0.6)
        held = s["gun"]["held"] and s["hands"][1]["held"] == "train_laser"
        shots0 = s["gun"]["shots"]
        n = W.mark(); trig(1, 1.0); W.fresh(0.3); trig(1, 0.0); s = W.fresh(0.4)
        check("W15 holding the laser pistol: its trigger FIRES THE PISTOL, never a web", held and s["gun"]["shots"] == shots0 + 1 and not W.since(n, "fire", 1),
              "held %s, shots %d → %d, web fires %d" % (held, shots0, s["gun"]["shots"], len(W.since(n, "fire", 1))))
        with R.edit():
            R.ctrl[1].pos = [0.23, 1.45, -0.35]                  # lift it clear of its rack (let go by the socket = it docks back)
        W.fresh(0.5)
        n = W.mark(); grip(1, 0.0); W.fresh(0.06); grip(1, 1.0); W.fresh(0.08); grip(1, 0.0); W.fresh(0.06); grip(1, 1.0); s = W.fresh(0.5)
        check("W15c grip double-tap while handling the pistol never shoots a ball (it re-grabs the gun)", not W.since(n, "ball") and s["hands"][1]["held"] == "train_laser",
              "events %s" % [e["ev"] for e in W.since(n)][:8])
        with R.edit():
            R.ctrl[0].pos = [-0.25, 1.45, -0.35]
        aim(0, world_dir=[0.0, 0.3, -1.0])                        # anything over there (the temple)
        n = W.mark(); trig(0, 1.0); fe0 = W.wait_ev(n, "fire", 0, 1.0); trig(0, 0.0)
        check("W15b …the EMPTY other hand still shoots a web", fe0 is not None)
        grip(1, 0.0); W.fresh(0.3)
    else:
        check("W15 the laser pistol prop exists", False, "no train_laser")
    with R.edit():
        R.ctrl[0].pos = [-0.21, 1.12, -0.30]; R.ctrl[1].pos = [0.23, 1.13, -0.29]

    # ================================================================ W16 WITHOUT the power: a hand sticks in sticky web (peel it); power on frees it; can still swing
    xr.cmd(cmd="set", section="powers", key="power", value="")
    body([wall_x - 0.42, 0.05, -180.0], yaw=-math.pi / 2)
    with R.edit():
        R.ctrl[1].pos = [0.12, 1.35, -0.25]; R.ctrl[1].rot = (0.0, 0.0, 0.0, 1.0)
    s = W.fresh(0.8)
    blob_pt = [wall_x, s["hands"][1]["palm"][1], s["hands"][1]["palm"][2]]
    n = W.mark()
    W.cmd(cmd="blob_at", at=blob_pt, n=[-1, 0, 0], mat="sticky")
    time.sleep(0.3)
    with R.edit():
        R.ctrl[1].pos = [0.12, 1.35, -0.40]                      # touch it
    se = W.wait_ev(n, "stuck", 1, 3.0)
    s = W.fresh(0.3)
    print("W16 DEBUG events:", [(e.get("ev"), e.get("hand"), e.get("why")) for e in W.since(n)][:12], "state", s["hands"][1]["state"], flush=True)
    check("W16 unpowered: a hand that touches sticky web STICKS (+ buzz)", se is not None and s["hands"][1]["state"] == "STUCK", str(se))
    grip(1, 1.0); W.fresh(0.2); grip(1, 0.0); s = W.fresh(0.4)
    check("W16b opening the hand doesn't free it (glue doesn't care)", s["hands"][1]["state"] == "STUCK")
    n = W.mark()
    p0 = list(R.ctrl[1].pos)
    for k in range(20):                                          # yank it back (~2.5 m/s)
        with R.edit():
            R.ctrl[1].pos = add(p0, [0, 0, 0.45 * (k + 1) / 20.0])
        time.sleep(1 / 120.0)
    pe = W.wait_ev(n, "unstuck", 1, 3.0)
    check("W16c pulling the hand away hard PEELS it free", pe is not None and pe.get("why") == "peel", str(pe))
    with R.edit():
        R.ctrl[1].pos = [0.12, 1.35, -0.25]
    n = W.mark()
    time.sleep(0.8)
    body([wall_x - 0.42, 0.05, -180.0], yaw=-math.pi / 2)        # back where I was, the hand on the blob again
    with R.edit():
        R.ctrl[1].pos = [0.12, 1.35, -0.31]
    rs = W.wait_ev(n, "stuck", 1, 3.0)
    print("re-stuck:", rs, flush=True)
    n = W.mark()
    xr.cmd(cmd="set", section="powers", key="power", value="web")
    pe2 = W.wait_ev(n, "unstuck", 1, 1.5)
    check("W16d turning the power ON while stuck frees the hand", pe2 is not None and pe2.get("why") == "power", str(pe2))
    with R.edit():
        R.ctrl[1].pos = [0.23, 1.13, -0.29]
    # unpowered players can still swing: make a hanging strand, power off, grab it
    trig(1, 0.0)
    with R.edit():
        R.ctrl[1].pos = [0.2, 1.75, -0.25]
    body(city(0, 0.05, 28.6))
    aim(1, world_target=bridge)
    n = W.mark(); trig(1, 1.0); W.wait_ev(n, "attach", 1, 1.5); trig(1, 0.0)
    lo = W.wait_ev(n, "loose", 1, 1.0)
    xr.cmd(cmd="set", section="powers", key="power", value="")
    time.sleep(3.0)
    s = W.fresh(0.1)
    L = s["strands"]["loose"].get(lo["id"] if lo else "", {})
    off = sub(s["hands"][1]["palm"], s["body"]["pos"])
    with R.edit():
        R.ctrl[1].pos = [0.2, 1.3, -0.25]
    s = W.fresh(0.3); off = sub(s["hands"][1]["palm"], s["body"]["pos"])
    endp = L.get("end", bridge)
    W.cmd(cmd="body", pos=[endp[0] - off[0], s["body"]["pos"][1] + 0.05, endp[2] - off[2]], yaw=s["yaw"])
    time.sleep(0.6)
    n = W.mark(); grip(1, 1.0)
    ug = W.wait_ev(n, "strand_grab", 1, 1.0)
    s = W.fresh(0.3)
    check("W16e WITHOUT the power anyone can still grab a hanging strand (and swing on it)", ug is not None and s["hands"][1]["on"], "power %s, grab %s" % (s["power"], ug))
    grip(1, 0.0)
    xr.cmd(cmd="set", section="powers", key="power", value="web")
    with R.edit():
        R.ctrl[0].pos = [-0.21, 1.12, -0.30]; R.ctrl[1].pos = [0.23, 1.13, -0.29]
    time.sleep(0.5)

    # ================================================================ W20–W23 CHARGED JUMPS + WALL RUNNING (spec §8)
    # (10-30) a jump TAP = 0.11 s (was 0.08): the sim game runs ~15 fps on a loaded server (66 ms frames) and an 80 ms press
    # can fall between two OpenXR action syncs — W23 lost one wall jump of four ([2.9, 2.9, None, 2.9]). Still a tap:
    # power_web_vr counts < web_tuning.jump_tap_s (0.15 s of game time) as one.
    TAP = 0.11
    def a_press(secs):                               # (the JUMP button: right A)
        with R.edit():
            R.ctrl[1].b["a_click"] = True
        time.sleep(secs)
        with R.edit():
            R.ctrl[1].b["a_click"] = False
    def peak_rise(window=2.5, y0=None):
        if y0 is None: y0 = W.fresh(0.05)["body"]["pos"][1]
        pk = y0; t0 = time.time()
        while time.time() - t0 < window:
            s1 = W.fresh(0.0); pk = max(pk, s1["body"]["pos"][1])
        return pk - y0
    xr.cmd(cmd="set", section="powers", key="power", value="web")
    body(city(-3, 0.05, 60)); time.sleep(0.8)
    y_g = W.fresh(0.3)["body"]["pos"][1]
    n = W.mark(); a_press(TAP); tap_rise = peak_rise(1.5, y_g)
    time.sleep(0.5); y_g = W.fresh(0.3)["body"]["pos"][1]
    n2 = W.mark(); a_press(1.0); full_rise = peak_rise(2.5, y_g)
    charges = W.since(n2, "jump_charge", 1)
    js = W.since(n, "jump", 1)
    print("JUMPS: tap rose %.2f m, held 1 s rose %.2f m; jump events %s; charge buzzes %d" % (tap_rise, full_rise, [(e["v"], e["held"]) for e in js], len(charges)), flush=True)
    check("W20 A tap = a small jump (~0.45 m); HOLD = charge (buzzes) then a much bigger jump on release (powered, ≥ 3 m)",
          0.25 < tap_rise < 0.7 and full_rise >= 3.0 and len(charges) >= 3, "tap %.2f m, held %.2f m, %d charge buzzes" % (tap_rise, full_rise, len(charges)))
    # head-on at a wall: no wall run
    n = W.mark()
    W.cmd(cmd="body", pos=[wall_x - 1.6, 3.0, -172.0], vel=[7.0, 0.0, 0.0], yaw=-math.pi / 2)
    time.sleep(1.0)
    check("W21 flying HEAD-ON into a wall never starts a wall run", not W.since(n, "wallrun"), "events %s" % [e["ev"] for e in W.since(n)][:6])
    # parallel at speed: a wall run, sagging as it slows, then off
    n = W.mark()
    W.cmd(cmd="body", pos=[wall_x - 0.55, 3.0, -165.0], vel=[0.0, 0.5, -8.0], yaw=math.pi)
    wr = W.wait_ev(n, "wallrun", -1, 1.0)
    s1 = W.fresh(0.4); vy1 = s1["body"]["vel"][1]; on1 = s1["wallrun"]
    s2 = W.fresh(1.2); vy2 = s2["body"]["vel"][1]; on2 = s2["wallrun"]
    we = W.wait_ev(n, "wallrun_end", -1, 4.0)
    print("WALL RUN: entry %s; at 0.4 s on %s vy %.2f; at 1.6 s on %s vy %.2f; end %s" % (wr, on1, vy1, on2, vy2, we), flush=True)
    check("W21b along a wall at speed (parallel, close) = WALL RUN", wr is not None and on1, str(wr))
    check("W21c it SAGS as it goes on (sliding down), then drops off", wr is not None and vy2 < vy1 and we is not None, "vy %.2f → %.2f, end %s" % (vy1, vy2, we))
    time.sleep(1.5)
    # wall jump: away + up, keeping the speed along the wall
    n = W.mark()
    W.cmd(cmd="body", pos=[wall_x - 0.55, 3.0, -165.0], vel=[0.0, 0.5, -8.0], yaw=math.pi)
    W.wait_ev(n, "wallrun", -1, 1.0); time.sleep(0.3)
    sb = W.fresh(0.0)
    a_press(TAP)
    wj = W.wait_ev(n, "wall_jump", 1, 1.0)
    sa = W.fresh(0.15)
    va = sa["body"]["vel"]
    check("W22 jump during a wall run = a WALL JUMP: away from the wall + up, keeping the speed along it",
          wj is not None and va[0] < -2.5 and wj["up"] >= 2.5 and va[1] > -1.0 and va[2] < -5.0, "before %s after %s, up kick %s" % (sb["body"]["vel"], va, wj and wj["up"]))
    time.sleep(2.0)
    # chains: 4 wall jumps without touching the ground — powered keeps full strength, a human fades after 2
    def chain(power):
        xr.cmd(cmd="set", section="powers", key="power", value=power)
        body(city(-3, 0.05, 60)); time.sleep(1.0)              # (touch the ground: the count resets)
        ups = []
        for k in range(4):
            n = W.mark()
            W.cmd(cmd="body", pos=[wall_x - 0.55, 4.0, -165.0], vel=[0.0, 0.5, -8.0], yaw=math.pi)
            W.wait_ev(n, "wallrun", -1, 1.0); time.sleep(0.2)
            a_press(TAP)
            e = W.wait_ev(n, "wall_jump", 1, 1.0)
            ups.append(e["up"] if e else None)
            time.sleep(0.3)
        return ups
    pw_ups = chain("web"); hu_ups = chain("")
    print("WALL-JUMP CHAINS (up m/s per jump): powered %s, human %s" % (pw_ups, hu_ups), flush=True)
    check("W23 powered: wall jump after wall jump at full strength (no fatigue)", None not in pw_ups and min(pw_ups) > 0.95 * max(pw_ups), str(pw_ups))
    check("W23b human: ~2 good wall jumps, then they weaken", None not in hu_ups and hu_ups[2] < 0.6 * hu_ups[0] and hu_ups[1] > 0.95 * hu_ups[0], str(hu_ups))
    xr.cmd(cmd="set", section="powers", key="power", value="web")
    time.sleep(0.5)

    # ================================================================ W9 FLIGHT
    xr.cmd(cmd="set", section="powers", key="power", value="flight")
    body(city(0, 0.05, 50))
    time.sleep(0.8)
    def press_a():                                   # (the JUMP button: right A)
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
    xr.cmd(cmd="set", section="powers", key="power", value="")   # leave the sim's settings as we found them (no power)
    time.sleep(0.5)
    xr.close()


if __name__ == "__main__":
    try:
        main()
    finally:
        os.system("bash %s/xr_down.sh" % os.path.dirname(os.path.abspath(__file__)))
    sys.exit(1 if summary() else 0)

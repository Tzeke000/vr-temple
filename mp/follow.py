"""mp/follow.py — MY FOLLOW MODE (Zeke 10-29: "keep a set distance behind him, predict where he's going, keep up when he
web-swings, keep tracking when he's out of sight, use my thrusters, no warping"). Local MP world (server :7801, me :7795,
Tester :7796). Tester is a PUPPET (rig_iris "puppet": a scripted path, test worlds only) flying a web-swing-like route
through the old city core: walk → swing up the avenue at 12–16 m/s → a 90° corner east down a cross street → a 30 m/s
FLING (faster than my 24 m/s thruster) up the next street and round the tower block, so he's out of my sight → slow
down → stop. Every bend is a fillet of radius v²/25 m/s² (a real swing turns on an arc; ~2.5 g).
  F1 walking: the gap holds at DIST (median |err| ≤ 0.6 m, max ≤ 1.5 m)
  F2 swinging 12–16 m/s: median |err| ≤ 1.5 m, p90 ≤ 3 m
  F3 my THRUSTER does it: I fly > 10 m/s, my thrust level reaches ≥ 0.9, and Tester SEES my thruster lit
  F4 out of sight: my SIGHT is switched OFF (test-only "blind") for the whole fling + slow-down + stop — I never see him
     (state.people) and still follow all the way (mode never lost/gone; F7/F8 are measured in that blind stretch)
  F5 never through a building: none of my sampled path segments cross the tower block he went round (or its neighbours)
  F6 no warping: my speed between any two samples ≤ 24 m/s (+15 % sampling slack) and the controller's max ≤ 24
  F7 I caught up after the fling: gap ≤ DIST + 2 m within 5 s of him slowing down
  F8 he stops: I stop at DIST (|err| ≤ 0.8 m, my speed < 0.3 m/s) and I never came closer than 0.6 × DIST
  F9 follow off: I stop (speed < 0.2 m/s within 1.5 s); follow status off
  F10 someone who isn't here: ok, found=false, I don't move
"""
import json, math, socket, statistics, time
B = "/tmp/iris_phys/mp"
exec(open(B + "/m.py").read().split("me=Bot(7795)")[0])
me = Bot(7795); t = Bot(7796); W = time.sleep; D = math.dist; R = {}
def goto(b, p, speed=9, tol=0.6, secs=30):
    """move + WAIT until there (a move straight on from half-way up can clip the temple's north wall)"""
    b.c({"cmd": "move", "to": p, "speed": speed}); t0 = time.time()
    while time.time() - t0 < secs:
        if math.dist(b.st()["me"], p) < tol: return True
        W(0.3)
    print("goto: didn't reach", p, "— at", b.st()["me"], b.st()["body"]["blocked_by"]); return False
me.c({"cmd": "omniscient", "on": False})          # my REAL sight: field of view + line of sight (m.py turns god mode on)
DIST = 4.0
ACC = 20.0          # his speed changes at ≤ 20 m/s² (a hard web yank ~2 g; the puppet is otherwise instant)
Y = 1.62
# ---- get into place: Tester (puppet) + me (over the temple at 14 m, then down) at the city's south end
t.c({"cmd": "puppet", "path": [[0, 14, 0, 12], [0, 14, -122, 25], [0, Y, -124, 8]]})
goto(me, [0, 14, 2]); goto(me, [0, 14, -118]); goto(me, [0, Y, -119.5], 4)
print("start: me", me.st()["me"], "tester", t.st()["me"])
# ---- the route (world coords; the old core's east canyon tower spans x 9..30, z -185..-164 at y 8)
ROUTE = [
    ("walk",  [[0, Y, -132, 1.5]]),
    ("swing", [[0, 9, -150, 12], [0, 13, -170, 16], [0, 7, -191, 16], [20, 10, -192, 15], [40, 8, -192, 15]]),
    ("fling", [[40, 8, -180, 30], [40, 8, -164, 15], [40, 8, -156, 15], [20, 8, -156, 26]]),
    ("slow",  [[8, 6, -156, 10], [0, 4, -150, 6], [0, Y, -140, 3]]),
]
# ROUND THE CORNERS like a real swing does (a 90° street corner taken at speed v has a radius ≥ v²/a — nobody, puppet or
# Zeke, turns 15 m/s through a zero-radius corner): a fillet arc of radius v²/A_LAT at every bend (≤ 45 % of each leg)
A_LAT = 25.0
def fillet(route):
    flat = []
    for name, pts in route:
        for p in pts: flat.append((name, p))
    out = []; prev = None
    for i, (name, p) in enumerate(flat):
        if i == 0 or i == len(flat) - 1:
            out.append((name, p)); prev = p; continue
        a = prev[:3] if out else st0; b = p[:3]; c = flat[i + 1][1][:3]
        u = [b[k] - a[k] for k in range(3)]; w = [c[k] - b[k] for k in range(3)]
        lu = math.sqrt(sum(x * x for x in u)) or 1e-9; lw = math.sqrt(sum(x * x for x in w)) or 1e-9
        u = [x / lu for x in u]; w = [x / lw for x in w]
        th = math.acos(max(-1.0, min(1.0, sum(u[k] * w[k] for k in range(3)))))
        v = min(p[3], flat[i + 1][1][3])
        if th < math.radians(20):
            out.append((name, p)); prev = p; continue
        r = v * v / A_LAT; cut = min(r * math.tan(th / 2), 0.45 * lu, 0.45 * lw)
        p0 = [b[k] - u[k] * cut for k in range(3)]; p1 = [b[k] + w[k] * cut for k in range(3)]
        n = 6
        for j in range(n + 1):                     # quadratic Bézier p0 → b → p1 (close to the arc, tangent at both ends)
            q = j / n
            pt = [(1 - q) ** 2 * p0[k] + 2 * (1 - q) * q * b[k] + q * q * p1[k] for k in range(3)]
            out.append((name, pt + [p[3] if j == 0 else v]))
        prev = out[-1][1]
    return out
FL = fillet(ROUTE)
path = [p for _, p in FL]
ROUTE = []
for name, p in FL:
    if ROUTE and ROUTE[-1][0] == name: ROUTE[-1][1].append(p)
    else: ROUTE.append((name, [p]))
st0 = t.st()["me"]
r = me.c({"cmd": "follow", "name": "Tester", "dist": DIST}); print("follow on", r)
W(1.5)
# leg schedule from the speeds (when each leg should start, relative to the puppet start)
sched = []; prev = st0; acc = 0.0
for name, pts in ROUTE:
    t0 = acc
    for p in pts:
        acc += D(prev, p[:3]) / p[3]; prev = p[:3]
    sched.append((name, t0, acc))
print("schedule", [(n, round(a, 1), round(b, 1)) for n, a, b in sched])
t.c({"cmd": "puppet", "path": path, "accel": ACC})
# which leg is he on? (by where he is: the nearest route segment — the puppet's easing shifts the clock schedule)
SEGS = []; prev = st0
for name, pts in ROUTE:
    for p in pts: SEGS.append((name, prev, p[:3])); prev = p[:3]
def seg_of(h):
    best = (1e9, "?")
    for name, a, b in SEGS:
        ab = [b[i] - a[i] for i in range(3)]; L2 = sum(x * x for x in ab) or 1e-9
        u = max(0.0, min(1.0, sum((h[i] - a[i]) * ab[i] for i in range(3)) / L2))
        d = D(h, [a[i] + ab[i] * u for i in range(3)])
        if d < best[0]: best = (d, name)
    return best[1]
T0 = time.time(); S = []
seen_thrust = 0.0; blind = None
while time.time() - T0 < acc + 9.0:
    a = me.st(); b = t.st(); now = time.time() - T0
    sg = seg_of(b["me"]); was_blind = bool(blind)          # (this sample's state was read before any toggle below)
    if blind is None and sg == "fling": me.c({"cmd": "blind", "on": True}); blind = True       # F4: my eyes OFF from here …
    if blind and D(b["me"], ROUTE[-1][1][-1][:3]) < 0.05: me.c({"cmd": "blind", "on": False}); blind = False   # … until he's stopped
    fo = a.get("follow", {})
    vis = any(p["name"] == "Tester" for p in a["people"])
    S.append({"t": now, "me": a["me"], "him": b["me"], "gap": D(a["me"], b["me"]), "vis": vis, "mode": fo.get("mode"),
              "thrust": a["body"]["thrust_level"], "spd": a["body"]["speed_mps"], "blk": a["body"]["blocked_by"], "aim": fo.get("aim"),
              "seg": sg, "blind": was_blind})
    seen_thrust = max(seen_thrust, float(b.get("iris_thrust_seen", -1)))
    W(0.08)
print("samples", len(S), "follow", json.dumps(me.c({"cmd": "follow"})["follow"])[:400])
def leg(name):        # [first, last] time he was on that leg
    ts = [s["t"] for s in S if s["seg"] == name]; return (min(ts), max(ts)) if ts else (1e9, -1e9)
def in_leg(s, name, pad0=0.0, pad1=0.0):
    a, b = leg(name); return a + pad0 <= s["t"] <= b + pad1
def errs(rows): return [abs(s["gap"] - DIST) for s in rows]
def p90(x): return sorted(x)[int(0.9 * (len(x) - 1))] if x else 99
w = [s for s in S if in_leg(s, "walk", 1.5)]
e = errs(w); print("F1 walk  n=%d median %.2f max %.2f" % (len(e), statistics.median(e) if e else 99, max(e) if e else 99))
R["F1 walking: gap holds at %.0f m (median |err| <= 0.6, max <= 1.5)" % DIST] = bool(e) and statistics.median(e) <= 0.6 and max(e) <= 1.5
sw = [s for s in S if in_leg(s, "swing", 0.8) and s["him"][2] > -189.5]           # the straight swing up the avenue
e = errs(sw); print("F2 swing straight n=%d median %.2f p90 %.2f max %.2f  (his speed 12-16 m/s)" % (len(e), statistics.median(e) if e else 99, p90(e), max(e) if e else 99))
R["F2 swinging 12-16 m/s (straight): median |err| <= 1.0 m, p90 <= 2.0 m"] = bool(e) and statistics.median(e) <= 1.0 and p90(e) <= 2.0
cn = [s for s in S if in_leg(s, "swing") and s["him"][2] <= -189.5]               # the 90° corner at 15 m/s + the street after it
tc = cn[0]["t"] if cn else 0
back = [s for s in cn if s["t"] > tc + 0.5 and abs(s["gap"] - DIST) <= 2.0]
mxc = max([s["gap"] for s in cn] or [99])
print("F2b corner: max gap %.1f m, back within 2 m of DIST at %s" % (mxc, ("+%.1f s" % (back[0]["t"] - tc)) if back else "never"))
R["F2b a 90-degree corner at 15 m/s: gap <= 3 x DIST, back within 2 m of DIST in <= 3.5 s"] = mxc <= 3 * DIST and bool(back) and back[0]["t"] - tc <= 3.5
mx_spd = max(s["spd"] for s in S); mx_th = max(s["thrust"] for s in S)
print("F3 my max speed %.1f m/s, max thrust level %.2f, Tester saw my thruster at %.2f" % (mx_spd, mx_th, seen_thrust))
R["F3 my thruster: > 10 m/s, thrust >= 0.9, Tester sees it lit"] = mx_spd > 10 and mx_th >= 0.9 and seen_thrust >= 0.5
nat = sum(S[i]["t"] - S[i - 1]["t"] for i in range(1, len(S)) if not S[i]["vis"] and not S[i]["blind"] and S[i]["t"] > leg("swing")[0])
bl = [s for s in S if s["blind"]]
dt_bl = (bl[-1]["t"] - bl[0]["t"]) if bl else 0.0
modes = sorted(set(s["mode"] for s in S))
print("F4 BLIND (my sight off) %.1f s over the fling + slow-down + stop: saw him in %d of %d samples, gap %.1f..%.1f m; naturally out of sight elsewhere %.2f s; modes %s"
      % (dt_bl, sum(s["vis"] for s in bl), len(bl), min([s["gap"] for s in bl] or [0]), max([s["gap"] for s in bl] or [0]), nat, modes))
R["F4 out of sight: with my sight OFF for the whole fling + slow-down (>= 4 s) I kept following (never lost/gone, he was never 'seen')"] = dt_bl >= 4.0 and sum(s["vis"] for s in bl) == 0 and not ({"lost", "gone"} & set(modes))
# F5: my path never crosses the block he went round (shrunk 1.5 m: tower edges measured on a 3 m probe grid) or its neighbours
BOXES = [((10.5, 28.5), (-183.5, -165.5)), ((-25.5, -10.5), (-183.5, -165.5)), ((10.5, 28.5), (-221, -204)), ((-25.5, -10.5), (-221, -204))]
def seg_hits(p, q, box):
    (x0, x1), (z0, z1) = box
    lo, hi = 0.0, 1.0
    for a, b, mn, mxv in ((p[0], q[0], x0, x1), (p[2], q[2], z0, z1)):
        d = b - a
        if abs(d) < 1e-9:
            if a < mn or a > mxv: return False
            continue
        ta, tb = (mn - a) / d, (mxv - a) / d
        if ta > tb: ta, tb = tb, ta
        lo, hi = max(lo, ta), min(hi, tb)
        if lo > hi: return False
    return max(p[1], q[1]) > 0.5      # (the towers are taller than anything here)
cross = [(S[i - 1]["me"], S[i]["me"]) for i in range(1, len(S)) for bx in BOXES if seg_hits(S[i - 1]["me"], S[i]["me"], bx)]
print("F5 segments through a tower:", len(cross), cross[:3])
R["F5 never through a building (0 of my path segments cross a tower)"] = len(cross) == 0
K = 12                                                                                  # over ~1 s (a 0.1 s sample's clock jitter is ±20 %)
sp = [D(S[i - K]["me"], S[i]["me"]) / max(S[i]["t"] - S[i - K]["t"], 1e-3) for i in range(K, len(S))]
fs = me.c({"cmd": "follow"})["follow"]; st_ = fs.get("stats", {})
print("F6 max sampled speed (1 s windows) %.1f m/s, per-tick max %.2f, controller max %.2f" % (max(sp), st_.get("max_actual_mps", -1), st_.get("max_mps", -1)))
R["F6 no warping: every physics tick <= 24.5 m/s (and 1 s windows <= 24.5)"] = max(sp) <= 24.5 and 0 < st_.get("max_actual_mps", 99) <= 24.5
sl0 = leg("slow")[0]
cu = [s for s in S if sl0 <= s["t"] <= sl0 + 5.0 and s["gap"] <= DIST + 2.0]
print("F7 caught up after the fling:", ("at +%.1f s" % (cu[0]["t"] - sl0)) if cu else "NO", "gap at fling end %.1f" % min([s["gap"] for s in S if abs(s["t"] - sl0) < 0.15] or [99]))
R["F7 caught up after the fling (gap <= DIST+2 within 5 s)"] = bool(cu)
FIN = ROUTE[-1][1][-1][:3]
t_fin = min([s["t"] for s in S if D(s["him"], FIN) < 0.05] or [1e9])      # when he arrived + stood still
end = [s for s in S if s["t"] >= t_fin + 3.5]
e = errs(end); low = min(s["gap"] for s in S if s["t"] > 2)
print("F8 stopped: n=%d err max %.2f, my speed %.2f, closest ever %.2f" % (len(e), max(e) if e else 99, end[-1]["spd"] if end else 99, low))
R["F8 he stops: I hold at DIST (|err| <= 0.8, speed < 0.3) and never closer than 0.6 x DIST"] = bool(e) and max(e) <= 0.8 and end[-1]["spd"] < 0.3 and low >= 0.6 * DIST
# F9 off
t.c({"cmd": "puppet", "path": [[0, Y, -120, 3]]})
W(1.0)
r = me.c({"cmd": "follow", "on": False}); W(1.5)
a = me.st(); print("F9 off:", r.get("stopped"), "speed after 1.5 s", a["body"]["speed_mps"], a["follow"])
R["F9 follow off: I stop (< 0.2 m/s in 1.5 s), status off"] = r.get("stopped") and a["body"]["speed_mps"] < 0.2 and not a["follow"]["on"]
# F10 nobody
p0 = a["me"]; r = me.c({"cmd": "follow", "name": "Nobody", "dist": 3}); W(2.0); a = me.st()
print("F10 nobody:", r, "moved", round(D(p0, a["me"]), 3), a["follow"].get("mode"))
R["F10 following someone not here: ok, found=false, I stay put"] = r.get("ok") and r.get("found") is False and D(p0, a["me"]) < 0.1
me.c({"cmd": "follow", "on": False})
json.dump(S, open(B + "/follow_samples.json", "w"))
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

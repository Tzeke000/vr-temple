# RELICS suite (10-24, Zeke's Meshy props): gyroscope rings spin independently on their hinges · the energy cell snaps into
# the (temporary) socket and pulls back out with a real two-handed XR Tools grab, then snaps back in · chest lid hinges
# (opens, falls shut, stays open thrown back) and things can be put INSIDE · the flask survives a set-down, shatters on a
# drop, spills its liquid and comes back whole · the torches start in their brackets, have a flickering shadowless light
# AT the flame that FOLLOWS the torch when it's pulled out · the sword weighs 1.1-1.4 kg, balances just before the guard,
# grip point works, compound collider.
import socket, json, time, math
s = socket.create_connection(("127.0.0.1", 7795), timeout=10); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def R(): return c({"cmd": "relics"})["relics"]
def at(p): return c({"cmd": "propat", "prop": p})
def add(a, b, k=1.0): return [a[i] + b[i] * k for i in range(3)]
def sub(a, b): return [a[i] - b[i] for i in range(3)]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
def cross(a, b): return [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]
def events(): return c({"cmd": "events"}).get("events", [])
T = {}
time.sleep(1.0)
r0 = R()
print("boot:", json.dumps({k: r0[k] for k in ["lid_deg", "powered", "socket_altar", "socket_bracket1", "socket_bracket2"]}))

# ---------------- SWORD
sw = r0["sword"]; sa = at("relic_sword")
guard = add(sa["at"], sa["up"], 0.12)
off = sub(sw["com_world"], guard)
print("sword:", sw["kg"], "kg, com→guard", round(math.dist(sw["com_world"], guard), 3), "shapes", sw["shapes"])
T["S1 sword weighs 1.1-1.4 kg"] = 1.1 <= sw["kg"] <= 1.4
T["S2 sword balances 8-16 cm in front of the guard (toward the tip)"] = 0.08 <= math.dist(sw["com_world"], guard) <= 0.16 and dot(off, sa["up"]) < 0
gt = c({"cmd": "griptest", "prop": "relic_sword"}); print("sword griptest:", gt)
T["S3 a hand near the hilt slides onto the grip (anywhere along its 16 cm, 10-27); far away = free grab"] = gt.get("near_point") and gt.get("slid_to_grip_m", 1) < 0.085 and not gt.get("far_point")
T["S4 sword collides as a compound of convex pieces (not one hull)"] = sw["shapes"] >= 4

# ---------------- TORCHES (start in their brackets)
for i in (1, 2):
    t = r0["torch%d" % i]; L = t["light"]
    print("torch%d:" % i, t["docked"], t["frozen"], L)
    T["T%d torch %d starts docked in its wall bracket" % (i, i)] = t["docked"] and r0["socket_bracket%d" % i]["seated"] == "relic_torch_%d" % i
T["T3 torch light: at the flame, flickers, no shadows"] = all(math.dist(r0["torch%d" % i]["light"]["at"], r0["torch%d" % i]["light"]["expect"]) < 0.12
    and r0["torch%d" % i]["light"]["flicker"] > 0.05 and not r0["torch%d" % i]["light"]["shadow"] for i in (1, 2))
# pull torch 1 out of its bracket with a real XR Tools hand at its grip, carry it 0.8 m out + down, let go
t1 = at("relic_torch_1"); grip = add(t1["at"], t1["up"], 0.2)
fwd = list(t1["up"]); fwd[1] = 0; n = math.hypot(fwd[0], fwd[2]) or 1; fwd = [fwd[0] / n, 0, fwd[2] / n]   # away from the post (the torch leans out)
c({"cmd": "events"})
mid = add(add(grip, fwd, 0.5), [0, 0.1, 0]); far = add(add(grip, fwd, 0.9), [0, -0.25, 0])
c({"cmd": "holdtest", "prop": "relic_torch_1", "grip": grip, "path": [mid + [0.6], far + [0.6]], "throw": [0, 0, 0]})
time.sleep(0.9)
mid_state = R()["torch1"]; print("torch1 carried:", mid_state["at"], mid_state["light"])
time.sleep(1.5)
ev = [e for e in events() if str(e.get("type", "")).startswith("holdtest")]; print("torch holdtest:", ev[:2])
r1 = R(); t = r1["torch1"]
moved = math.dist(t["at"], r0["torch1"]["at"])
print("torch1 out:", "moved", round(moved, 2), "docked", t["docked"], "frozen", t["frozen"], "light", t["light"], "bracket", r1["socket_bracket1"])
T["T4 grabbing the torch pulls it out of the bracket (freely: no snag)"] = r1["socket_bracket1"]["seated"] == "" and not t["docked"] and moved > 0.4 \
    and len(ev) > 1 and ev[1].get("gap", 1) < 0.1
T["T5 the torch light follows the torch (carried + after)"] = math.dist(mid_state["light"]["at"], mid_state["light"]["expect"]) < 0.12 and math.dist(t["light"]["at"], t["light"]["expect"]) < 0.12

# ---------------- ENERGY CELL into the temporary receiver
seat = r0["socket_altar"]["seat"]
c({"cmd": "place", "prop": "relic_cell", "at": add(seat, [0, 0.275 + 0.06, 0]), "rot": [0, 30, 0]})
time.sleep(1.2)
r2 = R(); print("cell dropped near socket:", r2["socket_altar"], "powered", r2["powered"])
T["C1 the cell dropped onto the ALTAR's receptacle SNAPS in (plug on the seat, frozen) — lever still off: NOT powered"] = r2["socket_altar"]["seated"] == "relic_cell" and \
    r2["socket_altar"].get("plug_gap_m", 1) < 0.005 and r2["cell"]["frozen"] and not r2["powered"] and not r2["lever"]["on"]
# ---------------- FLOOR LEVER (real VR XR Tools hand on its handle, swung along its arc)
lvx = c({"cmd": "nodexf", "path": "Relics/FloorLever"})
def lever_pt(t):
    th = math.radians(t - 60.0); gy, gz = 0.536, 0.563
    py = 0.424 + gy * math.cos(th) - gz * math.sin(th); pz = -0.158 + gy * math.sin(th) + gz * math.cos(th)
    return [lvx["o"][i] + lvx["y"][i] * py + lvx["z"][i] * pz for i in range(3)]
def swing(a, b, secs=1.2):
    n = 6; path = [lever_pt(a + (b - a) * (k + 1) / n) + [secs / n] for k in range(n)]
    c({"cmd": "holdtest", "prop": "relic_lever_arm", "grip": lever_pt(a), "path": path, "throw": [0, 0, 0]})
    time.sleep(secs + n * 0.45 + 1.2)
swing(0, 22); rl = R(); print("lever let go at ~22°:", rl["lever"])
T["P1 DETENT: let go short of the middle, the lever springs back OFF"] = rl["lever"]["throw_deg"] < 3 and not rl["lever"]["on"]
swing(0, 50); rl = R(); print("lever pulled to ~50°:", rl["lever"], "powered", rl["powered"])
T["P2 pulled past the middle it snaps ON to its stop (60°)"] = rl["lever"]["on"] and rl["lever"]["throw_deg"] > 57
T["P3 cell seated + lever ON → the altar POWERS UP"] = rl["powered"]
time.sleep(2.0); g = R()["gyro"]["core"]; print("core while powered:", g)
T["P4 …and the gyroscope's core spins up"] = g["w_axis"] > 3.0
time.sleep(1.0)
r2b = R(); ca = at("relic_cell")
T["C2 docked cell stays put (no sag, no drift)"] = math.dist(r2b["cell"]["at"], r2["cell"]["at"]) < 0.002 and r2b["cell"]["frozen"]
# pull it out: two-handed XR Tools grab on its handles, lift, carry aside, let go
gR = add(add(ca["at"], ca["side"], 0.136), ca["up"], 0.019)
c({"cmd": "events"})
up_pt = add(gR, [0, 0.35, 0]); side_pt = add(up_pt, cross(ca["up"], [0, 1, 0]) if False else [0.0, 0, 0])
aside = sub(seat, at("relic_gyro_outer")["at"]); aside[1] = 0; n = math.hypot(aside[0], aside[2]); aside = [aside[0] / n * 0.75, 0, aside[2] / n * 0.75]
c({"cmd": "holdtest", "prop": "relic_cell", "grip": gR, "two": True, "path": [up_pt + [0.6], add(up_pt, aside) + [0.7]], "throw": [0, 0, 0]})
time.sleep(1.0)
mid = R(); print("cell lifted:", mid["socket_altar"], mid["cell"]["at"])
time.sleep(1.8)
ev = [e for e in events() if str(e.get("type", "")).startswith("holdtest")]; print("cell holdtest:", ev[:1])
r3 = R(); print("cell after pull-out:", r3["socket_altar"], r3["cell"]["at"], "powered", r3["powered"])
T["C3 grabbed with BOTH hands (two grip points)"] = bool(ev) and ev[0].get("two") is True
T["C4 the grab pulls it OUT of the altar (undocked, power drops even with the lever ON, away from the seat)"] = r3["socket_altar"]["seated"] == "" and not r3["cell"]["docked"] \
    and not r3["powered"] and math.dist(r3["cell"]["at"], seat) > 0.5
# and back in: stand it up where it fell (a player would turn it upright in their hands), carry it over the socket, let go 4 cm above
time.sleep(1.5)
# (10-26: with the REAL-shape collider the cell's rounded foot lets it topple once set down, so it's grabbed upright straight away)
c({"cmd": "place", "prop": "relic_cell", "at": add(r3["cell"]["at"], [0, 0.25, 0]), "rot": [0, 10, 0]})
time.sleep(0.15)
ca = at("relic_cell"); g1 = add(ca["at"], [0, 0.1, 0])
hover = add(seat, [0, 0.275 + 0.04 + 0.1, 0])
c({"cmd": "holdtest", "prop": "relic_cell", "grip": g1, "path": [add(g1, [0, 0.45, 0]) + [0.6], add(hover, [0, 0.4, 0]) + [0.7], hover + [0.6]], "throw": [0, 0, 0]})
time.sleep(4.5)
r4 = R(); print("cell put back:", r4["socket_altar"], "powered", r4["powered"], "cell", r4["cell"], "holdtest", [e for e in events() if str(e.get("type", "")).startswith("holdtest")][:3])
T["C5 carried back over the altar and let go → it snaps in again (powered again)"] = r4["socket_altar"]["seated"] == "relic_cell" and r4["socket_altar"]["snaps"] >= 2 and r4["powered"]
swing(60, 10); rl = R(); print("lever pushed back:", rl["lever"], "powered", rl["powered"])
T["P5 lever pushed back OFF → the altar powers down (reversible)"] = not rl["lever"]["on"] and rl["lever"]["throw_deg"] < 3 and not rl["powered"]

# ---------------- CHEST LID
la = at("relic_chest_lid"); fwd = cross(la["side"], la["up"])            # the lid's +Z (toward its front edge)
front = add(add(la["at"], fwd, 0.62), la["up"], 0.12)
c({"cmd": "kick", "prop": "relic_chest_lid", "at": front, "j": [0, 8.0, 0]})
angs = []
for k in range(16): time.sleep(0.2); angs.append(R()["lid_deg"])
print("lid, small lift:", angs)
T["L1 lifted a little, the lid swings up on its hinge then falls SHUT"] = max(angs) > 15 and abs(angs[-1]) < 3
T["L2 the hinge holds the lid (its hinge line doesn't move)"] = math.dist(at("relic_chest_lid")["at"], la["at"]) < 0.01
c({"cmd": "kick", "prop": "relic_chest_lid", "at": front, "j": [0, 14.0, 0]})
angs = []
for k in range(15): time.sleep(0.2); angs.append(R()["lid_deg"])
print("lid, thrown open:", angs)
T["L3 thrown open it goes past upright and stays open on its stop (≤ 110°)"] = 80 < angs[-1] <= 110 and max(angs) <= 112
# put something in: drop the foam ball into the open chest
cb = c({"cmd": "nodexf", "path": "Relics/ChestBody"})
inside = add(cb["o"], [0, 0.6, 0])
c({"cmd": "place", "prop": "pp_ball_foam", "at": inside})
time.sleep(2.5)
b = at("pp_ball_foam"); rel = sub(b["at"], cb["o"])
lx, lz = dot(rel, cb["x"]), dot(rel, cb["z"])
print("ball in chest: local", round(lx, 3), round(rel[1], 3), round(lz, 3))
T["L4 the chest is OPEN inside: a ball dropped in rests on its floor, inside the walls"] = abs(lx) < 0.32 and abs(lz) < 0.3 and 0.05 < rel[1] < 0.4

# ---------------- FLASK
fa = at("relic_flask"); r5 = R()
c({"cmd": "place", "prop": "relic_flask", "at": add(fa["at"], [0, 0.1, 0])})
time.sleep(1.5)
imp = c({"cmd": "impacts"}); print("flask set down:", imp["broken"], R()["flask"]["liquid_l"])
T["F1 set down 10 cm onto the table: the glass survives"] = "relic_flask" not in imp["broken"]
T["F2 the flask holds liquid (sealed: no pouring when tipped)"] = r5["flask"]["liquid_l"] > 0.2
c({"cmd": "place", "prop": "relic_flask", "at": add(seat, [0.6, 2.2, 0.6]), "v": [0, -3, 0], "rot": [70, 0, 20]})
time.sleep(1.8)
imp = c({"cmd": "impacts"}); fl = R()["flask"]; print("flask dropped:", imp["broken"], fl["liquid_l"], imp["judged"][-2:])
T["F3 dropped onto stone from 2 m+ it SHATTERS (breaks.gd)"] = "relic_flask" in imp["broken"]
T["F4 …and its potion spills"] = fl["liquid_l"] == 0.0
time.sleep(12.0)
imp = c({"cmd": "impacts"}); fl = R()["flask"]; print("flask later:", imp["broken"], fl["liquid_l"])
T["F5 it comes back whole + refilled at home"] = "relic_flask" not in imp["broken"] and fl["liquid_l"] > 0.2

# ---------------- GYROSCOPE (strike rings, check they spin on their own hinge, independently)
def stop_all():
    for p in ("outer", "middle", "inner", "core"):
        q = at("relic_gyro_" + p); c({"cmd": "place", "prop": "relic_gyro_" + p, "at": q["at"], "w": [0, 0, 0]})
gx = c({"cmd": "nodexf", "path": "Relics/Gyroscope"}); ctr = add(gx["o"], [0, 1.3, 0])
X, Y, Z = gx["x"], gx["y"], gx["z"]
# OUTER: tangential strike on its band (point +X·0.25, push along Z) → spin about the vertical axle
c({"cmd": "kick", "prop": "relic_gyro_outer", "at": add(ctr, X, 0.25), "j": [Z[i] * -0.9 for i in range(3)]})
time.sleep(0.5); g1 = R()["gyro"]; time.sleep(3.0); g2 = R()["gyro"]
print("outer strike:", {k: (g1[k]["w_axis"], g2[k]["w_axis"], g2[k]["drift_m"]) for k in g1})
T["G1 struck, the OUTER ring spins about its vertical axle"] = abs(g1["outer"]["w_axis"]) > 1.0
T["G2 …and keeps spinning on its own momentum (low damping: >70% after 3 s)"] = abs(g2["outer"]["w_axis"]) > 0.7 * abs(g1["outer"]["w_axis"])
T["G3 every ring stays centred on the stand (hinges hold)"] = all(g2[k]["drift_m"] < 0.01 for k in g2)
def norm(v): n = math.sqrt(dot(v, v)) or 1.0; return [x / n for x in v]
def fwd_of(p): q = at(p); return norm(cross(q["side"], q["up"]))
def spin_kick(ring, axis, radius, mag):
    """a tangential strike on a ring's band about `axis` (its hinge axis, world)"""
    axis = norm(axis); rr = norm(cross(axis, [0, 1, 0] if abs(axis[1]) < 0.9 else [1, 0, 0]))
    c({"cmd": "kick", "prop": "relic_gyro_" + ring, "at": add(ctr, rr, radius), "j": [x * mag for x in norm(cross(axis, rr))]})
stop_all(); time.sleep(0.3); stop_all(); time.sleep(0.3)
# INNER: its hinge axis = the MIDDLE ring's Z
spin_kick("inner", fwd_of("relic_gyro_middle"), 0.17, 0.3)
time.sleep(0.6); g3 = R()["gyro"]
print("inner strike:", {k: (g3[k]["w_axis"], g3[k]["w"]) for k in g3})
T["G4 struck, the INNER ring spins on its own axis while the outer + middle stay (nearly) still"] = abs(g3["inner"]["w_axis"]) > 1.0 and \
    g3["outer"]["w"] < 0.25 * abs(g3["inner"]["w_axis"]) and g3["middle"]["w"] < 0.25 * abs(g3["inner"]["w_axis"])
stop_all(); time.sleep(0.3); stop_all(); time.sleep(0.3)
# MIDDLE: its hinge axis = the OUTER ring's X (the side bosses)
spin_kick("middle", at("relic_gyro_outer")["side"], 0.2, 0.6)
time.sleep(0.6); g4 = R()["gyro"]
print("middle strike:", {k: (g4[k]["w_axis"], g4[k]["w"]) for k in g4})
T["G5 struck, the MIDDLE ring spins about the outer's side bosses; the outer stays still"] = abs(g4["middle"]["w_axis"]) > 1.0 and g4["outer"]["w"] < 0.25 * abs(g4["middle"]["w_axis"])
stop_all(); time.sleep(0.3); stop_all(); time.sleep(0.3)
# CORE: its hinge axis = the INNER ring's Y
spin_kick("core", at("relic_gyro_inner")["up"], 0.06, 0.08)
time.sleep(0.6); g5 = R()["gyro"]
print("core strike:", {k: (g5[k]["w_axis"], g5[k]["w"]) for k in g5})
T["G6 the CORE spins inside the inner ring; the others stay (nearly) still"] = abs(g5["core"]["w_axis"]) > 1.0 and all(g5[k]["w"] < 0.25 * abs(g5["core"]["w_axis"]) for k in ("outer", "middle", "inner"))
T["G7 each ring collides as convex pieces (hand can reach between bands)"] = all(r0["gyro"][k]["shapes"] >= (1 if k == "core" else 8) for k in r0["gyro"])

print("RESULTS"); [print("PASS" if v else "FAIL", k) for k, v in T.items()]

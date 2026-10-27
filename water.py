# WATER, VESSELS + BUOYANCY (10-27, Zeke+Vale spec §5): beaker fills by IMMERSION (mouth-up floods, mouth-down traps air),
# a 3-D POUR whose rate follows tilt + fill (weir) and lands in another vessel, PUDDLES (film thickness, edge run-off,
# 10 s idle then shrink, addition resets), COLOUR mixing (dye amount conserved, Beer–Lambert look: small adds show),
# the toy BOAT (floats on its air, rights itself, floods + still floats) and the YELLOW foam ball (water is not a
# springboard: slamming stops it near the surface, bounded rebound). Offline bot (vr.sh test water).
import socket, json, time, math
s = socket.create_connection(("127.0.0.1", 7795), timeout=8); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def L(): return {x["id"]: x for x in c({"cmd": "liquids"})["liquids"]}
def PA(i): return c({"cmd": "propat", "prop": i})
TABLE_C = None
def PU(all_=False):        # puddles by the water bar (other vessels in the world may drip elsewhere)
    pu = c({"cmd": "puddles"})["puddles"]
    if all_ or TABLE_C is None: return pu
    return [p for p in pu if math.hypot(p["at"][0] - TABLE_C[0], p["at"][2] - TABLE_C[2]) < 2.5]
R = {}
CX, CZ, SURF = -9.77, 8.82, 0.32          # the tub beside the water bar (float2.py)
CLEAR = (0.55, 0.78, 0.95); JUICE = (1.0, 0.6, 0.12)
def dist(a, b): return math.sqrt(sum((x - y) ** 2 for x, y in zip(a, b)))
c({"cmd": "omniscient", "on": True}); c({"cmd": "warp", "to": [-8.0, 1.5, 11.5]}); time.sleep(0.6)
l0 = L(); cap1 = l0["water_glass_1"]["cap"]
TABLE_C = PA("water_glass_0")["at"]
print("capacities:", {k: v["cap"] for k, v in l0.items()})
print("where:", {i: PA(i)["at"] for i in ["water_pitcher", "water_glass_0", "water_glass_1", "water_juice", "water_bowl", "float_boat"]})

# ---------------- 4. COLOUR MIXING (deterministic transfers first) ----------------
c({"cmd": "liquid_set", "id": "water_glass_1", "litres": 0.2, "color": "#8cc7f280"})
c({"cmd": "liquid_set", "id": "water_juice", "litres": 0.2, "color": "#ff991fd9"})
c({"cmd": "liquid_transfer", "src": "water_juice", "dst": "water_glass_1", "litres": 0.01}); time.sleep(0.1)
l = L(); g = l["water_glass_1"]; j = l["water_juice"]
lin = 0.01 / 0.21 * dist(CLEAR, JUICE)
print("5 %% juice in water: conc %.4f rgb %s (moved %.3f from clear; a linear RGB blend would move %.3f)" % (g["conc"], g["rgb"], dist(g["rgb"], CLEAR), lin))
R["C1 a 5 % splash of juice tints the water visibly (≥ 0.08 RGB, ≥ 3× a linear blend), concentration volume-weighted (0.0476)"] = \
    dist(g["rgb"], CLEAR) >= 0.08 and dist(g["rgb"], CLEAR) >= 3 * lin and abs(g["conc"] - 0.01 / 0.21) < 0.002
R["C2 volume is conserved (juice −10 mL, glass +10 mL)"] = abs(j["litres"] - 0.19) < 0.0005 and abs(g["litres"] - 0.21) < 0.0005
c({"cmd": "liquid_set", "id": "water_glass_0", "litres": 0.01, "color": "#ff991fd9"})
c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 1.0, "color": "#8cc7f280"})
for k in range(20): c({"cmd": "liquid_transfer", "src": "water_pitcher", "dst": "water_glass_0", "litres": 0.01})
time.sleep(0.1); g0 = L()["water_glass_0"]
print("…the other way round (10 mL juice + 20 × 10 mL water): conc %.4f rgb %s" % (g0["conc"], g0["rgb"]))
R["C3 mixing is order- and step-independent (juice into water once = water into juice in 20 pours)"] = abs(g0["conc"] - g["conc"]) < 0.001 and dist(g0["rgb"], g["rgb"]) < 0.01
c({"cmd": "liquid_set", "id": "water_glass_0", "litres": 0.15, "color": "#ff991fd9"})
c({"cmd": "liquid_transfer", "src": "water_pitcher", "dst": "water_glass_0", "litres": 0.15}); time.sleep(0.1)
g5 = L()["water_glass_0"]
print("half juice half water: conc %.3f rgb %s" % (g5["conc"], g5["rgb"]))
R["C4 half-and-half is between the two but nearer the dye (Beer–Lambert saturates): conc 0.5"] = abs(g5["conc"] - 0.5) < 0.002 and dist(g5["rgb"], JUICE) < dist(g5["rgb"], CLEAR)

# ---------------- 1. IMMERSION FILL ----------------
def hold_under(i, at, rot, secs):         # a hand holding it there (re-placed at rest every 0.1 s)
    for k in range(int(secs * 10)): c({"cmd": "place", "prop": i, "at": at, "rot": rot}); time.sleep(0.1)
c({"cmd": "liquid_set", "id": "water_glass_1", "litres": 0.0})
hold_under("water_glass_1", [CX, SURF - 0.04 - 0.06, CZ], [0, 0, 0], 1.2)
held = L()["water_glass_1"]["litres"]; time.sleep(2.0); pa = PA("water_glass_1")
print("mouth-UP held with its rim 4 cm under for 1.2 s: %.3f / %.3f L; let go → y %.3f" % (held, cap1, pa["at"][1]))
R["I1 an open glass held under mouth-UP floods (≥ 95 %) and, let go, SINKS to the floor (no sealed-ball buoyancy)"] = held >= 0.95 * cap1 and pa["at"][1] < 0.1
c({"cmd": "liquid_set", "id": "water_glass_1", "litres": 0.0})
hold_under("water_glass_1", [CX, 0.18, CZ], [180, 0, 0], 1.5)
held = L()["water_glass_1"]["litres"]
ys = []
for k in range(25): time.sleep(0.1); ys.append(PA("water_glass_1")["at"][1])
lq = L()["water_glass_1"]; up = PA("water_glass_1")["up"]
print("mouth-DOWN held under 1.5 s: %.3f L; let go: y → %.3f (peak %.3f), up %s, %.3f L" % (held, ys[-1], max(ys), up, lq["litres"]))
R["I2 mouth-DOWN it TRAPS its air (< 10 % water while held under)"] = held < 0.1 * cap1
R["I3 …let go, that air floats it up mouth-down like a diving bell (stays inverted, not sunk, peak ≤ surface + 0.1)"] = up[1] < -0.8 and ys[-1] > 0.2 and max(ys) < SURF + 0.1
c({"cmd": "liquid_set", "id": "water_glass_1", "litres": 0.0})
hold_under("water_glass_1", [CX, 0.15, CZ], [90, 0, 0], 1.5)
held = L()["water_glass_1"]["litres"]
print("on its SIDE held under 1.5 s: %.3f L" % held)
R["I4 on its side under water the air escapes and it fills (≥ 90 %)"] = held >= 0.9 * cap1
# I5 the real path: a hand picks an empty glass up off the floor beside the tub, dunks it, lifts it out
c({"cmd": "liquid_set", "id": "water_glass_0", "litres": 0.0})
GX, GZ = CX + 0.55, CZ                     # outside the tub's long wall (its short axis runs along world x)
c({"cmd": "place", "prop": "water_glass_0", "at": [GX, 0.065, GZ]}); time.sleep(0.5)
c({"cmd": "warp", "to": [CX + 0.5, 0.75, GZ + 0.2]}); time.sleep(0.8)       # (reach: past 1 m from its socket my hand lets go)
gr = c({"cmd": "grab", "side": "R", "prop": "water_glass_0"}); time.sleep(2.5)
ev = [e["type"] for e in c({"cmd": "events"})["events"]]
c({"cmd": "tilt", "side": "R", "deg": 0})                                   # held upright, like a hand would
for to, w in [([GX, 0.65, GZ], 1.2), ([CX + 0.15, 0.65, GZ], 1.5), ("over", 2.5), ([CX + 0.15, SURF - 0.11, GZ], 2.5)]:
    if to == "over": c({"cmd": "move", "to": [CX + 0.15, 0.9, GZ + 0.25]}); time.sleep(w); continue   # (my cable can't reach
    c({"cmd": "hand", "side": "R", "to": to}); time.sleep(w)                                         # through the tub wall)
mid = L()["water_glass_0"]; pmid = PA("water_glass_0")["at"]
c({"cmd": "hand", "side": "R", "to": [CX + 0.15, SURF + 0.3, GZ]})
trl = []
for k in range(20): time.sleep(0.1); q = PA("water_glass_0"); trl.append((round(q["at"][1], 3), q["up"][1], L()["water_glass_0"]["litres"]))
print("  lift-out trace (y, up.y, L):", trl[::2])
out = L()["water_glass_0"]; pa = PA("water_glass_0")
print("hand dunk (grab %s, events %s): glass at %s under: %.3f L (immersed %s); lifted out to y %.2f: %.3f L, up %s" % (gr.get("ok"), ev, pmid, mid["litres"], mid["immersed"], pa["at"][1], out["litres"], pa["up"]))
R["I5 dunked by a HAND, an empty glass fills, and lifted out upright it keeps its water (≥ 70 %)"] = mid["litres"] >= 0.7 * cap1 and out["litres"] >= 0.7 * cap1 and pa["at"][1] > SURF + 0.1
# I6 dunked again and lifted out TILTED 25°: the inside level follows the pool's until the low lip clears it, so it comes
# out holding exactly what a 25° glass holds (max_hold) — no more, and not drained to nothing
c({"cmd": "hand", "side": "R", "to": [CX + 0.15, SURF - 0.11, GZ]}); time.sleep(1.5)
c({"cmd": "tilt", "side": "R", "deg": 25, "toward": [CX + 2.0, SURF, GZ]}); time.sleep(1.5)
c({"cmd": "hand", "side": "R", "to": [CX + 0.15, SURF + 0.3, GZ]}); time.sleep(2.5)
o6 = L()["water_glass_0"]; u6 = PA("water_glass_0")["up"]
print("lifted out at %.0f°: %.3f L (a glass at that tilt holds %.3f)" % (math.degrees(math.acos(max(-1, min(1, u6[1])))), o6["litres"], o6["holds_now"]))
R["I6 lifted out tilted 25° it keeps what a tilted glass holds (within 10 mL of max_hold, ≥ 70 % full)"] = abs(o6["litres"] - o6["holds_now"]) < 0.01 and o6["litres"] >= 0.7 * cap1
c({"cmd": "tilt", "side": "R", "deg": 0}); time.sleep(0.5)
c({"cmd": "release", "side": "R"}); time.sleep(0.3)

# ---------------- 2. POUR: rate from tilt + fill, lands in another vessel ----------------
c({"cmd": "puddles_clear"})
pp = PA("water_pitcher")["at"]
c({"cmd": "warp", "to": [pp[0] + 0.2, 1.45, pp[2] + 0.15]}); time.sleep(0.6)
c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 1.8, "color": "#8cc7f280"})
c({"cmd": "grab", "side": "R", "prop": "water_pitcher"}); time.sleep(2.5)
HOLD = [pp[0], pp[1] + 0.45, pp[2]]
AIM = [pp[0], 0.0, pp[2] - 1.0]
c({"cmd": "hand", "side": "R", "to": HOLD}); time.sleep(1.5)
def rate_at(deg, litres):                 # the weir law at a FIXED tilt: tilt it empty, then fill it to `litres` there
    # (poured from upright, the pour starts as soon as the rim dips below the level and the head stays tiny — the rate
    # then follows how fast you tilt, which is also real; this isolates rate-from-tilt / rate-from-fill)
    c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 0.0})
    c({"cmd": "tilt", "side": "R", "deg": deg, "toward": AIM}); time.sleep(1.2)
    c({"cmd": "liquid_set", "id": "water_pitcher", "litres": litres})
    rs = []
    for k in range(12): rs.append(L()["water_pitcher"]["pouring_lps"]); time.sleep(0.03)
    c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 0.0}); c({"cmd": "tilt", "side": "R", "deg": 0}); time.sleep(0.5)
    return max(rs)
r60 = rate_at(60, 1.4); r85 = rate_at(85, 1.4); r70f = rate_at(70, 1.6); r70h = rate_at(70, 1.0)
print("pour rate (peak): 1.4 L at 60° %.3f L/s vs at 85° %.3f L/s · at 70°: 1.6 L %.3f L/s vs 1.0 L %.3f L/s" % (r60, r85, r70f, r70h))
R["P1 tilting further pours faster (1.4 L: 85° > 1.3 × 60°; both really pour)"] = r60 > 0.1 and r85 > 1.3 * r60
R["P2 a fuller vessel pours faster at the same tilt (70°: 1.6 L > 1.3 × 1.0 L — the head over the lip)"] = r70h > 0.1 and r70f > 1.3 * r70h
# P3 aim it into the bowl: find where the stream lands, put the bowl there, pour juice into its water
for k, i in enumerate(["water_glass_0", "water_glass_1", "water_juice"]):      # (clear the pour zone)
    c({"cmd": "place", "prop": i, "at": [pp[0] + 1.2 + 0.15 * k, 0.065, pp[2] + 1.2]})
c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 1.2, "color": "#ff991fd9"}); c({"cmd": "puddles_clear"})
c({"cmd": "tilt", "side": "R", "deg": 75, "toward": AIM}); time.sleep(0.5)
lp = L()["water_pitcher"]; land = lp["lands"]
c({"cmd": "tilt", "side": "R", "deg": 0}); time.sleep(0.5)
c({"cmd": "liquid_set", "id": "water_bowl", "litres": 0.3, "color": "#8cc7f280"})
c({"cmd": "place", "prop": "water_bowl", "at": [land[0], 0.76 + 0.036, land[2]]}); time.sleep(0.8)
c({"cmd": "puddles_clear"})
b0 = L()["water_bowl"]["litres"]; p0 = L()["water_pitcher"]["litres"]
c({"cmd": "tilt", "side": "R", "deg": 75, "toward": AIM})
intos = []
for k in range(5): time.sleep(0.1); intos.append(L()["water_pitcher"]["into"])
c({"cmd": "tilt", "side": "R", "deg": 0}); time.sleep(0.8)
l = L(); bw = l["water_bowl"]; p1 = l["water_pitcher"]["litres"]
spilt = sum(p["litres"] for p in PU())
print("aimed pour (stream landed at %s, %s): pitcher −%.3f L, bowl +%.3f L, puddles %.3f L; stream into %s; bowl conc %.3f rgb %s" % (land, lp["land"], p0 - p1, bw["litres"] - b0, spilt, intos, bw["conc"], bw["rgb"]))
R["P3 the stream lands IN the bowl under it: the bowl gains what the pitcher loses (≥ 90 %, the rest puddles)"] = "water_bowl" in intos and (bw["litres"] - b0) >= 0.9 * (p0 - p1) - 0.005 and abs((p0 - p1) - (bw["litres"] - b0) - spilt) < 0.01
added = bw["litres"] - b0
R["P4 …and the juice tints the bowl's water by its share (conc = added / total ± 0.02, visibly orange-ward)"] = abs(bw["conc"] - added / bw["litres"]) < 0.02 and dist(bw["rgb"], CLEAR) > 0.08
R["P5 the stream is a tube sized by continuity (lip radius 1.5–14 mm, from Q = π r² v)"] = 1.5 <= lp["lip_r_mm"] <= 14.0 and lp["pouring_lps"] > 0

# ---------------- 3. PUDDLES ----------------
c({"cmd": "place", "prop": "water_bowl", "at": [land[0] + 0.35, 0.76 + 0.036, land[2]]}); time.sleep(0.4)
c({"cmd": "puddles_clear"}); c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 0.85, "color": "#8cc7f280"})
c({"cmd": "tilt", "side": "R", "deg": 70, "toward": AIM})
t0 = time.time(); prev = None
while time.time() - t0 < 3.0:
    lp = L()["water_pitcher"]
    if lp["pouring_lps"] == 0 and time.time() - t0 > 0.6: break
    time.sleep(0.1)
poured = 0.85 - L()["water_pitcher"]["litres"]
c({"cmd": "tilt", "side": "R", "deg": 0}); t_stop = time.time(); time.sleep(0.5)
pu = PU(); tot = sum(p["litres"] for p in pu)
print("poured %.3f L on the table → puddles %s" % (poured, pu))
big = max(pu, key=lambda p: p["litres"]) if pu else None
R["U1 a pour onto the table makes a puddle holding what was poured (± 10 %)"] = big is not None and abs(tot - poured) <= 0.1 * poured + 0.005
if big:
    r_film = math.sqrt(big["litres"] / 1000.0 / (math.pi * 0.003))
    R["U2 its size is a ~3 mm film: r = √(V/πh) (± 15 %) unless it reached the table's edge"] = abs(big["r"] - r_film) <= 0.15 * r_film or (big["edge"] > 0 and big["r"] <= big["edge"] + 0.005)
time.sleep(max(0.0, 7.0 - (time.time() - t_stop)))
p7 = PU(); b7 = max(p7, key=lambda p: p["litres"]) if p7 else None
print("7 s later:", p7)
R["U3 undisturbed it sits there ~10 s (at 7 s: ≥ 95 % left, not fading)"] = b7 is not None and b7["litres"] >= 0.95 * big["litres"] and not b7["fading"]
# addition resets the timer: a splash more onto it
c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 0.85})
c({"cmd": "tilt", "side": "R", "deg": 70, "toward": AIM}); time.sleep(0.7); c({"cmd": "tilt", "side": "R", "deg": 0}); time.sleep(0.4)
c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 0.0})
pr = PU(); br = max(pr, key=lambda p: p["litres"]) if pr else None
print("after a splash more:", pr)
R["U4 an addition RESETS its clock (idle < 1 s)"] = br is not None and br["idle"] < 1.0
t_add = time.time()
time.sleep(13.0)
p13 = PU(); b13 = max(p13, key=lambda p: p["litres"]) if p13 else None
print("13 s after the last addition:", p13)
R["U5 after 10 s undisturbed it SHRINKS away (13 s: fading, < 70 %)"] = b13 is not None and b13["fading"] and b13["litres"] < 0.7 * br["litres"]
time.sleep(5.0)
p18 = PU()
print("18 s:", p18)
R["U6 …and is GONE by ~16 s (its mesh freed)"] = len(p18) == 0
# U7 more than the table can hold: 2 L (a 3 mm film would be Ø0.9 m) on the 0.7 m-deep bar runs off its edge
c({"cmd": "puddles_clear"})
pa7 = c({"cmd": "puddle_add", "at": [TABLE_C[0], 1.0, TABLE_C[2]], "litres": 2.0}); time.sleep(2.5)
pb = PU()
print("2 L poured onto the bar (surface y %s):" % pa7.get("y"), pb)
tbl = [p for p in pb if p["at"][1] > 0.5]; flr = [p for p in pb if p["at"][1] < 0.2]
R["U7 more than the table can hold stops at its EDGE and runs off onto the floor below (volume conserved ± 5 %)"] = \
    bool(tbl) and bool(flr) and max(p["edge"] for p in tbl) > 0.1 and abs(sum(p["litres"] for p in pb) - 2.0) < 0.1
# U8 (bug pass 1 #8) water on a SLOPE runs down it: 0.2 L on the dais ramp (an 11° stone cone) flows to its foot and pools
# on the floor there, volume kept (it used to sit where it landed)
c({"cmd": "puddles_clear"})
c({"cmd": "puddle_add", "at": [3.3, 1.5, 0.0], "litres": 0.2}); time.sleep(0.4)
u8a = c({"cmd": "puddles"})["puddles"]; time.sleep(1.6)
u8b = c({"cmd": "puddles"})["puddles"]; time.sleep(5.0)
u8c = c({"cmd": "puddles"})["puddles"]
print("U8 ramp puddle:", u8a, "→", u8b, "→", u8c)
R["U8 a puddle on a slope runs DOWN it (≥ 30 cm in 1.6 s, downhill) and pools at the foot (on the floor, ≥ 95 % of its volume)"] = \
    len(u8a) == 1 and len(u8b) == 1 and u8b[0]["at"][0] - u8a[0]["at"][0] >= 0.3 and u8b[0]["at"][1] < u8a[0]["at"][1] \
    and len(u8c) == 1 and u8c[0]["at"][1] < 0.03 and u8c[0]["litres"] >= 0.19
c({"cmd": "puddles_clear"})
c({"cmd": "release", "side": "R"}); time.sleep(0.3)

# ---------------- 5. THE BOAT ----------------
def boat_at(at, rot, secs):
    c({"cmd": "liquid_set", "id": "float_boat", "litres": 0.0})
    c({"cmd": "place", "prop": "float_boat", "at": at, "rot": rot}); time.sleep(secs)
    return PA("float_boat"), L()["float_boat"]
capb = L()["float_boat"]["cap"]
pa, lb = boat_at([CX, SURF + 0.01, CZ], [0, 0, 0], 3.0)
fb = pa["at"][1] + 0.06 - SURF
print("boat (%.2f kg) on the water: y %.3f, up %s, freeboard %.3f m, hull water %.3f L (cap %.3f)" % (pa["kg"], pa["at"][1], pa["up"], fb, lb["litres"], capb))
R["B1 the boat floats level on its air (up.y > 0.99) with ≥ 2.5 cm freeboard, dry inside"] = pa["up"][1] > 0.99 and fb >= 0.025 and lb["litres"] < 0.02
pa, lb = boat_at([CX, SURF + 0.01, CZ], [28, 0, 0], 3.5)
print("heeled 28° and let go: up %s, hull water %.3f L" % (pa["up"], lb["litres"]))
R["B2 heeled 28° it RIGHTS itself (centre of buoyancy outboard of the centre of mass) without shipping water"] = pa["up"][1] > 0.99 and lb["litres"] < 0.05
# B3 pushed down (like a hand would: 1 s from floating to 9 cm under, held there 1 s), then let go
c({"cmd": "liquid_set", "id": "float_boat", "litres": 0.0})
y0 = SURF - 0.02
for k in range(20):
    y = y0 - 0.09 * min(1.0, k / 10.0)
    c({"cmd": "place", "prop": "float_boat", "at": [CX, y, CZ], "rot": [0, 0, 0]}); time.sleep(0.1)
held = L()["float_boat"]["litres"]
time.sleep(4.0); pa = PA("float_boat"); lb = L()["float_boat"]
print("pushed under (%.3f L in while held) and let go: y %.3f, up %s, hull water %.3f / %.3f L, kg %.2f" % (held, pa["at"][1], pa["up"], lb["litres"], capb, pa["kg"]))
R["B3 pushed under it FLOODS (≥ 95 % while held)"] = held >= 0.95 * capb
R["B4 …let go, pine still floats it — swamped, low in the water (freeboard < 3 cm, ≥ 50 % water aboard) but not sunk"] = \
    lb["litres"] >= 0.5 * capb and pa["at"][1] > SURF - 0.07 and pa["at"][1] + 0.06 - SURF < 0.03

# ---------------- 6. THE YELLOW FOAM BALL ----------------
def ball(at, v, secs=3.0):
    c({"cmd": "place", "prop": "pp_ball_foam", "at": at, "v": v}); t0 = time.time(); tr = []
    while time.time() - t0 < secs:
        r = PA("pp_ball_foam"); tr.append((time.time() - t0, r["at"][1])); time.sleep(0.01)
    rad = 0.12
    i0 = next((i for i, (t, y) in enumerate(tr) if y - rad < SURF), 0)
    after = tr[i0:]; ymin = min(y for t, y in after); imin = [y for t, y in after].index(ymin)
    ymax = max(y for t, y in after[imin:])
    return SURF - (ymin - rad), (ymax - rad) - SURF, tr[-1][1]
fc = PA("pp_ball_foam")
print("foam ball %.3f kg" % fc["kg"])
pen1, reb1, fin1 = ball([CX, 1.5, CZ], [0, 0, 0])
pen2, reb2, fin2 = ball([CX, 0.8, CZ], [0, -10, 0])
print("dropped from 1.5 m: in %.3f m, rebound %.3f m above, floats at %.3f · thrown down 10 m/s: in %.3f m, rebound %.3f m, floats %.3f" % (pen1, reb1, fin1, pen2, reb2, fin2))
R["Y1 the yellow foam ball ENTERS the water (bottom ≥ 3 cm under) but a hard throw doesn't drive it to the floor (< 1 Ø)"] = pen1 >= 0.03 and pen2 >= 0.03 and pen2 < 0.24
R["Y2 water is not a springboard: rebound ≤ 6 cm above the surface, even from a 10 m/s throw (was 15 cm)"] = reb1 <= 0.06 and reb2 <= 0.06
R["Y3 …and it ends floating at its waterline (centre 0.41 ± 0.03)"] = abs(fin1 - 0.414) < 0.03 and abs(fin2 - 0.414) < 0.03
print("RESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

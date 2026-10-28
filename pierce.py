# SHARP THINGS GO IN suite (Zeke 10-26: "a knife could go in deep, but it doesn't go past the hilt … a dagger could go through
# wood with enough force, a sword easier because it's heavier, a spear even more — check the math"). scripts/pierce.gd;
# model + sources: /data/projects/vr_iris/research/blade_penetration_2026-10-26.md. Uses the training corner's 8 cm wood board.
import socket, json, time, math
s = socket.create_connection(("127.0.0.1", 7795), timeout=10); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def at(p): return c({"cmd": "propat", "prop": p})
def add(a, b, k=1.0): return [a[i] + b[i] * k for i in range(3)]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
def cross(a, b): return [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]
def norm(a): n = math.sqrt(dot(a, a)); return [x / n for x in a]
T = {}
time.sleep(1.0)
F = c({"cmd": "nodexf", "path": "TrainingCorner"}); O, X, Y, Z = F["o"], F["x"], F["y"], F["z"]
def L(x, y, z): return [O[i] + X[i] * x + Y[i] * y + Z[i] * z for i in range(3)]
def euler_yxz(bx, by, bz):   # Godot Basis.get_euler(YXZ) from basis columns
    m12 = bz[1]                                  # rows[1][2]
    if abs(m12) < 0.9999:
        return [math.degrees(math.asin(-m12)), math.degrees(math.atan2(bz[0], bz[2])), math.degrees(math.atan2(bx[1], by[1]))]
    if m12 <= -0.9999: return [90.0, math.degrees(math.atan2(by[0], bx[0])), 0.0]     # gimbal lock (Godot's own branches)
    return [-90.0, -math.degrees(math.atan2(by[0], bx[0])), 0.0]
def rot_pointing(d, side=None):
    """a rotation whose local −Y (the blade, guard → tip) points along world d"""
    by = [-x for x in norm(d)]
    side = side or (X if abs(dot(X, by)) < 0.9 else Y)
    bx = norm(add(side, by, -dot(side, by))); bz = cross(bx, by)
    return euler_yxz(bx, by, bz)
INTO = [-z for z in Z]                       # into the board (its front face at corner-local z −1.06)
def shot(prop, v, from_xyz, d=INTO, hands=0, wait=1.0):
    # (a display prop starts frozen: unfreeze it at rest first — a velocity set in the same frame as the unfreeze is dropped)
    c({"cmd": "place", "prop": prop, "at": L(*from_xyz), "rot": rot_pointing(d), "v": [0, 0, 0], "hands": hands, "unfreeze": True}); time.sleep(0.05)
    c({"cmd": "place", "prop": prop, "at": L(*from_xyz), "rot": rot_pointing(d), "v": [x * v for x in norm(d)], "hands": hands, "unfreeze": True})
    time.sleep(wait)
    return at(prop)
def P(prop): return at(prop).get("pierce", {})

# P1/P2 a thrown dagger, point-first, rising speeds: nothing at a soft throw, then deeper with speed, never past the guard
depths = {}; mats = {}
for v in [2, 8, 12, 20]:
    r = shot("train_dagger", v, (0.3, 1.2, -0.6)); p = r.get("pierce", {})
    depths[v] = p.get("depth", 0.0) if p.get("stuck") else 0.0; mats[v] = p.get("mat", "")
    print("thrown dagger %2d m/s →" % v, p)
T["P1 a thrown dagger at 12 m/s point-first STICKS in the wood board (mat wood)"] = depths[12] > 0.003 and "wood" in mats[12]
T["P2 depth climbs with speed (2 m/s bounces off; 8 < 12 < 20 m/s) and never passes the guard (≤ 0.205 m)"] = \
    depths[2] == 0.0 and 0 < depths[8] < depths[12] < depths[20] <= 0.21
# P3 the same 8 m/s thrust HELD (the arm's mass behind it) goes much deeper than thrown
held = shot("train_dagger", 8, (0.0, 1.2, -0.6), hands=1).get("pierce", {}); print("held dagger 8 m/s →", held)
T["P3 a HELD thrust at 8 m/s goes ≥ 3× deeper than the same dagger thrown at 8 m/s"] = held.get("stuck") and held.get("depth", 0) >= 3 * max(depths[8], 0.001)
# P4 a sword thrown at the same speed goes deeper than the dagger (heavier)
sw = shot("relic_sword", 8, (0.5, 1.3, 0.0)).get("pierce", {}); print("thrown sword 8 m/s →", sw)   # (clear of the shield on its peg at x −0.9)
T["P4 a thrown SWORD at 8 m/s sinks deeper than a thrown dagger at 8 m/s (heavier)"] = sw.get("stuck") and sw.get("depth", 0) > depths[8]
# P5 angle: travelling 50° off the blade's line → glances, doesn't stick
d50 = norm(add([x * math.cos(math.radians(50)) for x in INTO], [x * math.sin(math.radians(50)) for x in X]))
c({"cmd": "place", "prop": "train_dagger", "at": L(0.3, 1.2, -0.6), "rot": rot_pointing(INTO), "v": [x * 14 for x in d50], "hands": 0}); time.sleep(1.0)
pa = P("train_dagger"); print("dagger 50° off its line →", pa)
T["P5 thrown 50° off its own line it GLANCES (not stuck)"] = not pa.get("stuck")
# P6 the guard: a huge held thrust stops with the guard ON the surface
big = shot("train_dagger", 30, (0.3, 1.2, -0.1), hands=2).get("pierce", {}); print("huge held thrust →", big.get("stuck"), big.get("depth"), [(e.get("type"), e.get("mat"), e.get("E"), e.get("depth"), e.get("why"), e.get("travel"), e.get("square")) for e in big.get("events", [])])   # (start > one physics step away: a test teleport mid-frame skips the sweep check)
T["P6 a huge thrust stops AT THE GUARD (depth = blade length 0.205 ± 1 cm)"] = big.get("stuck") and abs(big.get("depth", 0) - 0.205) < 0.01
# P7 it HOLDS: stuck for 2 s under its own weight, depth unchanged
d1 = P("train_dagger").get("depth", 0); time.sleep(2.0); p7 = P("train_dagger")
T["P7 a stuck dagger stays stuck under its own weight (2 s, depth drift < 5 mm)"] = p7.get("stuck") and abs(p7.get("depth", 0) - d1) < 0.005
# P8 a light tug doesn't pull it; a real yank does
mid = shot("train_dagger", 12, (0.3, 1.2, -0.6)); p8a = mid.get("pierce", {})
tipw = L(0.3, 1.2, -1.06)
c({"cmd": "kick", "prop": "train_dagger", "at": mid["at"], "j": [x * 0.5 for x in Z]}); time.sleep(0.5); p8b = P("train_dagger")
c({"cmd": "kick", "prop": "train_dagger", "at": mid["at"], "j": [x * 40 for x in Z]}); time.sleep(0.8); p8c = P("train_dagger")
print("pull: stuck", p8a.get("depth"), "→ light tug", p8b.get("stuck"), p8b.get("depth"), "→ yank", p8c.get("stuck"), p8c.get("events", [])[-1:])
T["P8 a light tug (0.5 N·s) leaves it in; a yank (40 N·s) pulls it OUT"] = p8a.get("stuck") and p8b.get("stuck") and not p8c.get("stuck")
# P9 stone never: a hard throw point-down into the stone floor
c({"cmd": "place", "prop": "train_dagger", "at": L(1.5, 1.0, 0.5), "rot": rot_pointing([-y for y in Y]), "v": [-y * 20 for y in Y], "hands": 0}); time.sleep(1.0)
p9 = P("train_dagger"); print("into the stone floor at 20 m/s →", p9)
T["P9 STONE: a 20 m/s point-first throw into the stone floor never sticks"] = not p9.get("stuck")

# ---------------- EDGES (Zeke 10-26: "the point of a dagger is different from its slicing edge") ----------------
# (geometry note: the crossguard sticks out PAST the edge — swung edge-first at a FLAT wall the guard hits first, like a real
#  sword. So the cuts here meet a target narrower than the blade: the board's top edge with the guard above it, and the round bag
#  with the blade across it.)
def rot_blade(blade_dir, edge_dir):
    """local −Y (guard → tip) along blade_dir, local +X (the right edge) along edge_dir"""
    by = [-x for x in norm(blade_dir)]
    e = norm(edge_dir); bx = norm(add(e, by, -dot(e, by))); bz = cross(bx, by)
    return euler_yxz(bx, by, bz)
def edge_state(prop):
    pr = P(prop); return {k: pr.get(k, {}) for k in ("EdgeL", "EdgeR")}
def swing(prop, at_xyz, rot, vel, hands):
    c({"cmd": "place", "prop": prop, "at": at_xyz, "rot": rot, "v": [0, 0, 0], "hands": hands, "unfreeze": True}); time.sleep(0.05)
    c({"cmd": "place", "prop": prop, "at": at_xyz, "rot": rot, "v": vel, "hands": hands, "unfreeze": True}); time.sleep(0.8)
    return edge_state(prop), P(prop)
def show(tag, es, pt): print(tag, [(k, v.get("stuck"), v.get("depth"), v.get("cap"), [(e.get("type"), e.get("mat"), e.get("E")) for e in v.get("events", [])[-1:]]) for k, v in es.items()], "point stuck", pt.get("stuck"))
DOWN = [-y for y in Y]
# E1: blade hanging down over the board's TOP edge (y 2.0), guard above it, right edge facing the board; a held swing into it
TOP = 2.0
e1, p1 = swing("relic_sword", L(0.5, TOP + 0.05, -0.45), rot_blade(DOWN, INTO), [x * 6 for x in INTO], 1)
show("held sword edge-first 6 m/s into the board's top edge →", e1, p1)
bite = [x for x in e1.values() if x.get("stuck")]
T["E1 a held sword swung EDGE-first into wood BITES — shallow (≤ 2 cm, its edge's limit), not a stab"] = len(bite) == 1 and 0.0 < bite[0].get("depth", 0) <= 0.021 and not p1.get("stuck")
fl, pf = swing("relic_sword", L(0.5, TOP + 0.05, -0.45), rot_blade(DOWN, X), [x * 6 for x in INTO], 1)
show("flat of the blade 6 m/s →", fl, pf)
T["E2 the FLAT of the blade at the same speed doesn't cut or stick (it just thumps)"] = not any(v.get("stuck") for v in fl.values()) and not pf.get("stuck")
# E3: the round punching bag: blade horizontal ACROSS it (guard off to the side, past its radius), edge into it
bag = at("play_bag")["at"]; toward = [1.0, 0.0, 0.0]; across = [0.0, 0.0, 1.0]
start = [bag[0] - 0.40, bag[1] - 0.6, bag[2] - 0.22]                 # (the bag hangs 1.22 m BELOW its hook = its origin)                 # edge midpoint (0.22 down the blade) lands on the bag's line
e3, p3 = swing("relic_sword", start, rot_blade(across, toward), [6.0, 0.0, 0.0], 1)
show("sword edge into the bag →", e3, p3)
bb = [x for x in e3.values() if x.get("stuck")]
cut = [e for v in e3.values() for e in v.get("events", [])[-1:] if e.get("type") == "pierce"]    # (this swing's bite only)
T["E3 an edge into the soft bag cuts only skin-deep (≤ 3 mm cap) — a slash isn't a stab"] = bool(cut) and all(e.get("mat") != "wood" and e.get("cap", 1) <= 0.0031 for e in cut)

# ---------------- SOUNDS + FEEL PER MATERIAL (bug pass 3, Zeke 10-28) — scripts/blade_sfx.gd ----------------
def sfx(clear=False): return c({"cmd": "blade_sfx", "n": 12, "clear": clear})
def cats_since(n0): h = sfx()["heard"]; cnt = sfx()["count"]; return [e["cat"] for e in h[-(cnt - n0):]] if cnt > n0 else []
# the edge cuts above (E1 wood board, E3 rubber bag) must have made that material's SLICE sound
hs = [e["cat"] for e in sfx()["heard"]]
T["S0 the edge cuts above sounded as SLICES of their material (wood board → wood_slice, rubber bag → rubber_slice)"] = "wood_slice" in hs and "rubber_slice" in hs
print("edge-cut sounds:", hs)
YAW = math.degrees(math.atan2(-X[2], X[0]))
SLAB = (0.0, 6.0, 2.0)                                   # 6 m up over the training corner: clear air (probed: nothing 4–9 m)
def slab(mat, rot=(0, 0, 0)):
    return c({"cmd": "test_slab", "name": "bp3", "mat": mat, "at": L(*SLAB), "size": [0.8, 0.8, 0.1], "rot": [rot[0], YAW + rot[1], rot[2]]})
FRONT = (SLAB[0], SLAB[1], SLAB[2] + 0.05 + 0.55)         # dagger origin 0.55 m off the slab face (face at z +0.05)
def stab_at(mat, v=8.0, hands=1):
    slab(mat); time.sleep(0.15)
    n0 = sfx()["count"]; i0 = c({"cmd": "impacts"})["count"]
    r = shot("train_dagger", v, FRONT, hands=hands, wait=0.6); p = r.get("pierce", {})
    i1 = c({"cmd": "impacts"})["count"]
    h = sfx(); new = h["heard"][-(h["count"] - n0):] if h["count"] > n0 else []
    return p, new, i1 - i0
ok_stab = True; ok_pull = True; ok_feel = True; ok_quiet = True; rows = []
for mat in ["wood", "leather", "flesh", "rubber", "cloth"]:
    p, new, imp = stab_at(mat)
    cats = [e["cat"] for e in new]
    stab_ok = p.get("stuck") and p.get("mat") == mat and cats[:1] == [mat + "_stab"]
    feel = [e.get("haptic", 0) for e in new if e["cat"] == mat + "_stab"]
    # pull it out: a hard yank straight back out of the slab
    n1 = sfx()["count"]
    c({"cmd": "kick", "prop": "train_dagger", "at": at("train_dagger")["at"], "j": [x * 40 for x in Z]}); time.sleep(0.6)
    out = cats_since(n1)
    rows.append((mat, p.get("stuck"), p.get("depth"), cats, out, feel, imp))
    ok_stab &= bool(stab_ok); ok_pull &= (mat + "_pull") in out; ok_feel &= bool(feel) and feel[0] > 0.3; ok_quiet &= imp == 0
for r_ in rows: print("stab %-8s stuck %s depth %s sounds %s | pull %s | haptic %s | generic impacts %s" % r_)
T["S1 a held stab into wood / leather / flesh / rubber / cloth sticks AND sounds as THAT material's stab (wood_stab, leather_stab …)"] = ok_stab
T["S2 yanking it back out sounds as that material's pull-out (wood_pull, leather_pull, flesh_pull, rubber_pull, cloth_pull)"] = ok_pull
T["S3 the stab is FELT in the holding hand (haptic pulse > 0.3)"] = ok_feel
T["S4 a bite is the blade sound only — no generic 'metal hit' from the impact system on top"] = ok_quiet
# loudness + pitch by speed (B&S: intensity over 1–12 m/s)
_, slow, _ = stab_at("wood", v=3.0); c({"cmd": "kick", "prop": "train_dagger", "at": at("train_dagger")["at"], "j": [x * 40 for x in Z]}); time.sleep(0.5)
_, fast, _ = stab_at("wood", v=11.0); c({"cmd": "kick", "prop": "train_dagger", "at": at("train_dagger")["at"], "j": [x * 40 for x in Z]}); time.sleep(0.5)
s1 = [e for e in slow if e["cat"] == "wood_stab"]; s2 = [e for e in fast if e["cat"] == "wood_stab"]
print("wood stab 3 m/s →", s1[:1], "| 11 m/s →", s2[:1])
T["S5 a faster stab is LOUDER (3 → 11 m/s: higher intensity and ≥ 6 dB louder)"] = bool(s1 and s2) and s2[0]["I"] > s1[0]["I"] and s2[0]["db"] >= s1[0]["db"] + 6
# STONE + METAL: never in, CLANG square-on, SCRAPE glancing, and the blade DEFLECTS (skids on along the face)
never = []; hard = {}
for mat in ["stone", "metal"]:
    for v, hands in [(6, 0), (12, 1), (20, 2), (30, 2)]:
        p, new, _ = stab_at(mat, v=v, hands=hands)
        never.append((mat, v, hands, p.get("stuck"), [e["cat"] for e in new]))
        if v == 12: hard[mat] = [e["cat"] for e in new]
for n_ in never: print("hard", n_)
T["S6 STONE and METAL never let a blade in (dagger point-first 6–30 m/s, thrown and held two-handed: 8 tries)"] = not any(n_[3] for n_ in never)
T["S7 a square hit on stone CLANGS (stone_clang), on metal rings (metal_clang)"] = "stone_clang" in hard.get("stone", []) and "metal_clang" in hard.get("metal", [])
def glance(mat, ang=60.0, v=10.0):
    slab(mat); time.sleep(0.15)
    d = norm(add([x * math.cos(math.radians(ang)) for x in INTO], [x * math.sin(math.radians(ang)) for x in X]))
    st = L(SLAB[0] - 0.55 * math.tan(math.radians(ang)), SLAB[1], FRONT[2])       # aimed to meet the face near its middle
    n0 = sfx()["count"]
    c({"cmd": "place", "prop": "train_dagger", "at": st, "rot": rot_pointing(d), "v": [0, 0, 0], "hands": 1, "unfreeze": True}); time.sleep(0.05)
    c({"cmd": "place", "prop": "train_dagger", "at": st, "rot": rot_pointing(d), "v": [x * v for x in d], "hands": 1, "unfreeze": True})
    track = []
    for _ in range(14): track.append(at("train_dagger")["at"]); time.sleep(0.025)
    p = P("train_dagger")
    h = sfx(); new = h["heard"][-(h["count"] - n0):] if h["count"] > n0 else []
    face_z = [dot([q[i] - O[i] for i in range(3)], Z) for q in track]; side_x = [dot([q[i] - O[i] for i in range(3)], X) for q in track]
    k = min(range(len(face_z)), key=lambda i: face_z[i])                            # closest approach to the face
    back = face_z[-1] - face_z[k]; skid = side_x[-1] - side_x[k]
    defl = [e.get("deflect") for e in p.get("events", []) if e.get("type") == "glance"]
    return {"stuck": p.get("stuck"), "cats": [e["cat"] for e in new], "back_m": round(back, 3), "skid_m": round(skid, 3), "t_after": round((len(track) - 1 - k) * 0.025, 3), "deflect": defl[-1:]}
gs = glance("stone"); gm = glance("metal")
print("glance 60° off square at 10 m/s: stone", gs, "| metal", gm)
T["S8 a GLANCING hit (60° off square) SCRAPES (stone_scrape / metal_scrape), never sticks"] = "stone_scrape" in gs["cats"] and "metal_scrape" in gm["cats"] and not gs["stuck"] and not gm["stuck"]
T["S9 …and the blade DEFLECTS: after the touch it moves back off the face (> 2 cm) while skidding on along it (> 5 cm)"] = all(g["back_m"] > 0.02 and g["skid_m"] > 0.05 for g in (gs, gm))
c({"cmd": "test_slab", "name": "bp3", "remove": True})
print("RESULTS")
for k, v in T.items(): print("PASS" if v else "FAIL", k)

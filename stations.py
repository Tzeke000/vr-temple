# STATIONS suite (10-27, Zeke+Vale spec §7 "interactive stations" + §4 easel/chess, Iris's group G5):
#   SCALE   props count by their footprint resting on the plate; the 30.7-style sum is preserved; off = 0     (P1)
#   CANS    a 10-can 4-3-2-1 pyramid of real #2½ cans; RESET brings back the cans AND the six balls          (P2)
#   DICE    acrylic (PMMA) dice tumble (face changes per throw) and still settle flat on a face             (P2)
#   WEAPONS sword/dagger real mass distribution (inertia), any grab on the dagger goes to the hilt; the HATCHET bites
#           deeper than a sword's edge and doesn't slide along its edge                                        (P1)
#   MIC     carried rigidly in its clip while the stand is dragged (no lag); docked = off; undocked, MY voice comes
#           out of the speaker to me too (PA monitoring), with a short buffer                                    (P1)
#   CHESS   a small piece must be under your fingers to be taken; the nearest SURFACE wins                       (P2)
#   EASEL   the canvas is its own prop resting on the ledge, leaning back against the A-frame                   (P2)
#   POTION  the liquid fills the bulb (centred on it, ellipsoid look)                                            (P1)
#   LANTERN 2.5 kg on its pin: a 1 N·s tap swings it as a 2.5 kg pendulum should (≈ 13–17°)                    (P1)
# The ragdoll dummy is dummy.py (+ mp/dummymp.py); scale-player / grips / laser sound / quivers are unit/*.gd.
import socket, json, time, math, random, struct, wave, os
s = socket.create_connection(("127.0.0.1", 7795), timeout=12); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def at(p): return c({"cmd": "propat", "prop": p})
def call(path, m, *a): return c({"cmd": "call", "path": path, "method": m, "args": list(a)}).get("ret")
def pcall(prop, m, *a): return c({"cmd": "call", "prop": prop, "method": m, "args": list(a)}).get("ret")
def frame(path):
    F = c({"cmd": "nodexf", "path": path}); return F["o"], F["x"], F["y"], F["z"]
def L(fr, x, y, z): O, X, Y, Z = fr; return [O[i] + X[i] * x + Y[i] * y + Z[i] * z for i in range(3)]
T = {}
time.sleep(2.0)

# ---------------- SCALE: props by footprint, the sum preserved
SC = frame("PhysicsPlayground/Scale")
crate = "pp_crate_0"; ball = "pp_ball_stone"
kc = at(crate)["kg"]; kb = at(ball)["kg"]
c({"cmd": "place", "prop": crate, "at": L(SC, -0.17, 0.06 + 0.215, -0.17), "unfreeze": True})
c({"cmd": "place", "prop": ball, "at": L(SC, 0.2, 0.06 + 0.125, 0.2), "unfreeze": True}); time.sleep(2.0)
r1 = call("PhysicsPlayground/Scale", "reading"); print("scale with crate %.1f + stone ball %.1f kg:" % (kc, kb), r1)
T["SC1 crate + stone ball read their summed mass (the 30.7-kg-style sum is preserved)"] = abs(r1["kg"] - (kc + kb)) < 0.05
T["SC2 the display is in pounds by default, kilograms underneath"] = r1["text"].endswith(" lb") and r1["sub"].endswith(" kg")
c({"cmd": "place", "prop": ball, "at": L(SC, 0.0, 0.5, 1.4), "unfreeze": True})
c({"cmd": "place", "prop": crate, "at": L(SC, 0.40, 0.06 + 0.215, 0.0), "unfreeze": True}); time.sleep(2.0)   # centre ON the edge
r2 = call("PhysicsPlayground/Scale", "reading"); a2 = at(crate)["at"]; print("crate at the right edge:", r2, "crate at", a2)
T["SC3 a crate resting with its centre right at the plate's edge still weighs (footprint, not centre)"] = abs(r2["kg"] - kc) < 0.05
c({"cmd": "place", "prop": crate, "at": L(SC, 0.0, 0.5, -1.2), "unfreeze": True}); time.sleep(1.5)
r3 = call("PhysicsPlayground/Scale", "reading"); print("empty:", r3)
T["SC4 empty plate reads 0"] = r3["kg"] < 0.01

# ---------------- CANS
rs = call("PhysicsPlayground", "range_state"); print("can range:", rs)
T["CN1 a 10-can pyramid (4-3-2-1) of real #2½ cans (103 × 119 mm, ~0.09 kg) + 6 throwing balls"] = rs["cans"] == 10 and abs(rs["can_r"] - 0.0515) < 1e-4 \
    and abs(rs["can_h"] - 0.119) < 1e-4 and 0.07 < rs["can_kg"] < 0.12 and rs["balls"] == 6
T["CN2 it stands at boot (all 10 cans home)"] = rs["cans_home"] == 10 and rs["balls_home"] == 6
RS = frame("PhysicsPlayground")
c({"cmd": "place", "prop": "pp_can_9", "at": L(RS, 4.0, 0.3, -2.0), "unfreeze": True})
for i in range(3): c({"cmd": "place", "prop": "pp_throw_%d" % i, "at": L(RS, 4.4 + i * 0.3, 0.2, -2.6), "unfreeze": True})
time.sleep(1.5); mid = call("PhysicsPlayground", "range_state")
c({"cmd": "action", "name": "reset_cans"}); time.sleep(1.5); rs2 = call("PhysicsPlayground", "range_state")
print("knocked:", mid["cans_home"], "cans", mid["balls_home"], "balls home → after RESET:", rs2["cans_home"], rs2["balls_home"])
T["CN3 RESET puts the cans AND the throwing balls back (spec: 'the balls can't reset')"] = mid["cans_home"] < 10 and mid["balls_home"] < 6 \
    and rs2["cans_home"] == 10 and rs2["balls_home"] == 6

# ---------------- DICE
PC = frame("PlayCorner"); O, X, Y, Z = PC
def up_face(q):
    u = q["up"]; sd = q["side"]; fw = [u[1]*sd[2]-u[2]*sd[1], u[2]*sd[0]-u[0]*sd[2], u[0]*sd[1]-u[1]*sd[0]]
    ax = [u, [-x for x in u], sd, [-x for x in sd], fw, [-x for x in fw]]
    return max(range(6), key=lambda i: ax[i][1])
def throws(n=6, seed=4):
    random.seed(seed); F = 0; flat = []
    for k in range(n):
        rot = [random.uniform(0, 360) for _ in range(3)]
        v = [X[i] * 1.6 for i in range(3)]; v[1] = -0.4
        w = [random.uniform(-8, 8) for _ in range(3)]
        c({"cmd": "place", "prop": "play_die_1", "at": L(PC, -2.0, 0.14, 1.6), "rot": rot, "v": v, "w": w})
        faces = 0; uf = None; t0 = time.time()
        while time.time() - t0 < 2.5:
            q = at("play_die_1"); u = up_face(q)
            if uf is not None and u != uf: faces += 1
            uf = u; time.sleep(0.015)
        F += faces; time.sleep(0.5); flat.append(c({"cmd": "relics"})["play"]["die1"]["face"]["flat_deg"])
    return F / n, flat
dk = at("play_die_1")["kg"]
call("PlayCorner", "tune_dice", 0.003, 0.45, 0.35); old_f, _ = throws()                       # the old generic ABS contact
# restore the real material (PMMA from materials.json: μ 0.65, bounce e − 0.34 = 0.36) on all three dice
call("PlayCorner", "tune_dice", 0.003, 0.65, 0.36); new_f, flats = throws()
print("dice: %.3f kg; face changes per throw — old ABS contact %.1f, acrylic %.1f; resting flat° %s" % (dk, old_f, new_f, flats))
T["DI1 an acrylic die TUMBLES: ≥ 5 face changes per throw on average (A/B vs the old ABS contact printed above)"] = new_f >= 5.0
T["DI2 …and still comes to rest flat on a face (≤ 6°)"] = all(x <= 6.0 for x in flats)
T["DI3 32 g = a 30 mm acrylic cube (1.18 g/cm³)"] = abs(dk - 0.032) < 0.002

# ---------------- WEAPONS: inertia, dagger to the hilt, hatchet vs sword edge
def I_about(prop):
    Ii = pcall(prop, "get_inverse_inertia_tensor"); up = at(prop)["up"]
    import re
    nums = [float(x) for x in re.findall(r"-?\d+\.?\d*(?:e-?\d+)?", Ii)]
    M = [nums[0:3], nums[3:6], nums[6:9]]
    # invert 3×3
    a, b, cc = M[0]; d, e, f_ = M[1]; g, h, i_ = M[2]
    det = a*(e*i_-f_*h) - b*(d*i_-f_*g) + cc*(d*h-e*g)
    inv = [[(e*i_-f_*h)/det, (cc*h-b*i_)/det, (b*f_-cc*e)/det], [(f_*g-d*i_)/det, (a*i_-cc*g)/det, (cc*d-a*f_)/det], [(d*h-e*g)/det, (b*g-a*h)/det, (a*e-b*d)/det]]
    # a direction perpendicular to the blade
    p = [up[1], -up[0], 0.0] if abs(up[2]) > 0.5 else [-up[2], 0.0, up[0]]
    n = math.sqrt(sum(x*x for x in p)); p = [x / n for x in p]
    return sum(p[r] * sum(inv[r][k] * p[k] for k in range(3)) for r in range(3))
Isw = I_about("relic_sword"); Idg = I_about("train_dagger")
print("sword I (swing, about its centre) %.4f kg·m², dagger %.5f" % (Isw, Idg))
T["W1 the sword swings with a real sword's inertia (0.075–0.10 kg·m² about its centre; uniform-hull density gave 0.053)"] = 0.075 <= Isw <= 0.10
da = at("train_dagger"); tip = [da["at"][i] - da["up"][i] * 0.19 for i in range(3)]
gp = pcall("train_dagger", "grip_probe", tip); print("dagger grabbed at its blade tip:", gp)
T["W2 a hand closing on the dagger's BLADE TIP takes it by the hilt"] = gp.get("point") and gp.get("at_grip_m", 1) <= 0.036
TC = frame("TrainingCorner"); O, X, Y, Z = TC
INTO = [-z for z in Z]
def nrm(a): n = math.sqrt(sum(x * x for x in a)); return [x / n for x in a]
def euler_yxz(bx, by, bz):   # Godot Basis.get_euler(YXZ) from basis columns (pierce.py)
    bx, by, bz = nrm(bx), nrm(by), nrm(bz)
    m12 = bz[1]
    if abs(m12) < 0.9999:
        return [math.degrees(math.asin(-m12)), math.degrees(math.atan2(bz[0], bz[2])), math.degrees(math.atan2(bx[1], by[1]))]
    if m12 <= -0.9999: return [90.0, math.degrees(math.atan2(by[0], bx[0])), 0.0]
    return [-90.0, -math.degrees(math.atan2(by[0], bx[0])), 0.0]
def cross(a, b): return [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]
def chop(prop, local_y_dir, local_x_dir, origin, v, hands=1, wait=0.8):
    by = local_y_dir; bx = local_x_dir; bz = cross(bx, by); rot = euler_yxz(bx, by, bz)
    c({"cmd": "place", "prop": prop, "at": origin, "rot": rot, "v": [0, 0, 0], "hands": hands, "unfreeze": True}); time.sleep(0.05)
    c({"cmd": "place", "prop": prop, "at": origin, "rot": rot, "v": [x * v for x in INTO], "hands": hands, "unfreeze": True}); time.sleep(wait)
    return at(prop).get("pierce", {})
hk = at("train_hatchet")["kg"]
# the hatchet: handle (local +Y) along the board (corner X), the bit (local +X) INTO the board's front face; 10 m/s held
ax = chop("train_hatchet", X, INTO, L(TC, -0.2, 1.55, -1.06 + 0.33 + 0.105), 10.0)
bit = ax.get("EdgeBit", {}); print("hatchet (%.2f kg) chop 10 m/s →" % hk, {k: bit.get(k) for k in ("stuck", "depth", "cap", "mat", "slid")})
# the sword, same speed, edge-first over the board's top edge (pierce.py E1 geometry)
DOWN = [-y for y in Y]
sw = chop("relic_sword", [-d for d in DOWN], INTO, L(TC, 0.5, 2.05, -0.45), 10.0)
swd = max([sw.get(k, {}).get("depth", 0) if sw.get(k, {}).get("stuck") else 0 for k in ("EdgeL", "EdgeR")] + [0])
print("sword edge 10 m/s → bite %.3f m" % swd)
T["W3 the hatchet (≈0.8 kg) bites into the wood: deeper than a sword's edge can (> 2 cm), never past 8 cm"] = bit.get("stuck") and 0.02 < bit.get("depth", 0) <= 0.081 and bit.get("depth", 0) > swd
d0 = bit.get("depth", 0); pa0 = at("train_hatchet")["at"]
c({"cmd": "kick", "prop": "train_hatchet", "j": [x * 0.6 for x in X]}); time.sleep(0.6)
b2 = at("train_hatchet").get("pierce", {}).get("EdgeBit", {}); pa1 = at("train_hatchet")["at"]
print("pushed along its edge: still stuck", b2.get("stuck"), "slid", b2.get("slid"), "moved %.3f m" % math.dist(pa0, pa1))
T["W4 …and stays where it bit: a push along the edge doesn't drag it (an axe doesn't slide; a sword cut does)"] = b2.get("stuck") and b2.get("slid", 1) < 0.005
T["W5 hatchet mass ≈ 0.8 kg (1¼ lb head on a 14\" handle)"] = 0.7 <= hk <= 0.95

# ---------------- MIC: rigid in its clip while dragged; docked = off; my voice through the PA
os.makedirs("/tmp/iris_vr_voice", exist_ok=True)
wp = "/tmp/iris_vr_voice/pa_test_g5.wav"
w = wave.open(wp, "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(48000)
w.writeframes(b"".join(struct.pack("<h", int(32000 * (0.5 + 0.5 * math.sin(2 * math.pi * 4 * t / 48000)) * (0.35 * math.sin(2 * math.pi * 180 * t / 48000) + 0.2 * math.sin(2 * math.pi * 360 * t / 48000)))) for t in range(int(48000 * 1.6)))); w.close()
ds = call("PASystem", "dock_state"); print("mic dock at boot:", ds)
T["MC1 the mic starts docked in the stand's clip (plug on the seat)"] = ds.get("seated") == "pa_mic" and ds.get("plug_gap_m", 1) < 0.003
st = at("pa_mic_stand")["at"]; grip = [st[0], st[1] + 1.0, st[2]]
c({"cmd": "holdtest", "prop": "pa_mic_stand", "grip": grip, "path": [[grip[0] + 0.5, grip[1], grip[2], 0.25], [grip[0], grip[1], grip[2], 0.25]], "throw": [0, 0, 0]})
gmax = 0.0; t0 = time.time(); moved = 0.0
while time.time() - t0 < 2.2:
    d = call("PASystem", "dock_state"); gmax = max(gmax, d.get("plug_gap_m", 0)); moved = max(moved, math.dist(at("pa_mic_stand")["at"], st)); time.sleep(0.008)
ds2 = call("PASystem", "dock_state"); print("stand dragged %.2f m at ~2 m/s: mic plug off its seat at most %.4f m; after:" % (moved, gmax), ds2)
T["MC2 dragging the stand fast (~2 m/s), the mic rides its clip RIGIDLY (≤ 3 mm off the seat — one physics tick behind at 2 m/s would be ~2 cm)"] = moved > 0.2 and gmax <= 0.003 and ds2.get("seated") == "pa_mic"
pa = c({"cmd": "pa"})["pa"]; mh = pa["mic_head"]
c({"cmd": "move", "to": [mh[0], mh[1] + 0.05, mh[2] + 0.25]}); time.sleep(3.0)
c({"cmd": "voice", "path": wp}); time.sleep(1.6); pd = c({"cmd": "pa"})["pa"]; print("docked + I speak at it:", pd)
T["MC3 DOCKED = OFF: speaking into the mic in its clip puts nothing on the PA"] = pd["mic_docked"] and not pd["self"] and not pd["taps"]
PS = frame("PASystem")
m0 = at("pa_mic"); bx = m0["side"]; by = m0["up"]; bz = cross(bx, by); dock_rot = euler_yxz(bx, by, bz)
# take it off its stand with a real XR Tools hand, carry it to the table, let go
c({"cmd": "holdtest", "prop": "pa_mic", "grip": m0["at"], "path": [L(PS, -0.3, 1.25, 0.25) + [0.5], L(PS, 0.0, 1.06, 0.16) + [0.5]], "throw": [0, 0, 0]})
time.sleep(3.0)
pa = c({"cmd": "pa"})["pa"]; mh = pa["mic_head"]
c({"cmd": "move", "to": [mh[0], mh[1] + 0.12, mh[2] + 0.08]}); time.sleep(3.0)
c({"cmd": "voice", "path": wp}); time.sleep(1.2); pu = c({"cmd": "pa"})["pa"]; print("undocked + I speak at it:", pu)
me = pu.get("self", {})
T["MC4 off its stand the mic is LIVE: my own voice is decoded at the speaker on MY machine (PA monitoring)"] = (not pu["mic_docked"]) and me.get("packets", 0) > 10 and me.get("pa_db", -99) > -60
T["MC5 …with a short monitor buffer (≤ 0.1 s, not the 0.2–0.6 s network jitter buffer)"] = 0 < me.get("lag_target_s", 1) <= 0.1
time.sleep(1.0)
c({"cmd": "place", "prop": "pa_mic", "at": m0["at"], "rot": dock_rot, "unfreeze": True}); time.sleep(2.0)
c({"cmd": "voice", "path": wp}); time.sleep(1.2); pb = c({"cmd": "pa"})["pa"]; print("back in its clip:", pb, call("PASystem", "dock_state"))
T["MC6 put back in its clip: it docks again and goes quiet (PA level ≤ −79 dB)"] = pb["mic_docked"] and (not pb["self"] or pb["self"].get("pa_db", 0) <= -79)

# ---------------- CHESS: precise small-piece grabs
CS = "ChessSet"
def sq_world(sq):
    CF = frame(CS); f_ = ord(sq[0]) - ord("a"); r = int(sq[1:]) - 1
    return L(CF, (f_ - 3.5) * 0.065, 0.72 + 0.03, (3.5 - r) * 0.065)
e2 = sq_world("e2"); d1 = sq_world("d1"); e1 = sq_world("e1")
p1 = call(CS, "pick_probe", [e2[0], e2[1] + 0.06, e2[2]])             # just above the pawn's head (its ball top ≈ 6 cm)
p2 = call(CS, "pick_probe", [e2[0], e2[1] + 0.16, e2[2] + 0.0])       # 10 cm above the pawn: over the board, near nothing
mid = [(d1[i] + e1[i]) / 2 for i in range(3)]
q_side = [d1[i] + (e1[i] - d1[i]) * 0.32 for i in range(3)]; q_side[1] = d1[1] + 0.05   # beside the queen's body, toward the king
p3 = call(CS, "pick_probe", q_side)
print("chess picks: on the e2 pawn's head →", p1, "| 10 cm over it →", repr(p2), "| beside the queen toward the king →", p3)
T["CH1 fingers on a pawn's head take THAT pawn"] = p1 == "chess_e2"
T["CH2 a hand 10 cm above the pieces takes nothing (a small piece must be under your fingers, ≤ 4.5 cm)"] = p2 == ""
T["CH3 between two pieces the nearer SURFACE wins (beside the queen → the queen)"] = p3 == "chess_d1"

# ---------------- EASEL: the canvas is its own prop, leaning on the A-frame
cv = at("easel_canvas"); print("canvas:", cv)
ups = cv["up"]; lean = math.degrees(math.acos(max(-1, min(1, ups[1]))))
T["EA1 the canvas is a separate prop (≈ 1.3 kg) resting on the ledge, leaning back ~5–9° against the A-frame"] = 1.0 < cv["kg"] < 1.6 and cv["v"] < 0.02 and 4.0 <= lean <= 10.0 \
    and 1.0 < cv["at"][1] < 1.3
gp = pcall("easel_canvas", "grip_probe", cv["at"]); T["EA2 it can be picked up (a free grab — no fused geometry)"] = gp is not None

# ---------------- POTION
fl = c({"cmd": "relics"})["relics"]["flask"]; print("flask:", {k: fl.get(k) for k in ("liquid_l", "liquid_look", "liquid_at_local", "liquid_cap_l")})
la = fl.get("liquid_at_local", [0, 0, 0])
T["PO1 the potion fills the BULB: centred on it (−9.6, 65.7, −6.5 mm), drawn as its ellipsoid, 450 ml of a 697 ml bulb"] = fl.get("liquid_look") == "ellipsoid" \
    and math.dist(la, [-0.0096, 0.0657, -0.0065]) < 0.001 and abs(fl.get("liquid_l", 0) - 0.45) < 0.01 and abs(fl.get("liquid_cap_l", 0) - 0.697) < 0.015

# ---------------- LANTERN weight
def lan(): return c({"cmd": "relics"})["decor"]["lanterns"][0]
la0 = at("lantern_0"); hit_at = [la0["at"][0], la0["at"][1] - 0.35, la0["at"][2]]
c({"cmd": "kick", "prop": "lantern_0", "j": [1.0, 0, 0], "at": hit_at}); t0 = time.time(); pk = 0
while time.time() - t0 < 2.0: pk = max(pk, lan()["swing_deg"]); time.sleep(0.02)
print("lantern %.2f kg: a 1 N·s tap 35 cm below its pin swings it %.1f° (2.5 kg pendulum, COM 0.32 m: ≈ 14.6°)" % (la0["kg"], pk))
T["LA1 the lantern carries its real 2.5 kg: a 1 N·s tap swings it 11–18° (a weightless one would fly round its pin)"] = abs(la0["kg"] - 2.5) < 0.01 and 11.0 <= pk <= 18.0

print("RESULTS")
for k, v in T.items(): print("PASS" if v else "FAIL", k)

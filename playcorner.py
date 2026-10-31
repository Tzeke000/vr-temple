# PLAY CORNER suite (10-24 round 2, Zeke's Meshy toys — his notes: world_objects/incoming/LIHP/notes.txt): heavy bag (45 kg,
# hangs on its hook, swings on X/Z, damped, the hook holds) · beach ball (0.05 kg sphere, bounce 0.8, floats on real drag) ·
# football (one hull, bounce 0.5, a spiral holds while its wobble dies) · dice (32 g boxes: thrown, they settle flat on a face).
import socket, json, time, math, random
s = socket.create_connection(("127.0.0.1", 7795), timeout=10); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def PC(): return c({"cmd": "relics"})["play"]
def at(p): return c({"cmd": "propat", "prop": p})
def add(a, b, k=1.0): return [a[i] + b[i] * k for i in range(3)]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
T = {}
time.sleep(1.0)
p0 = PC(); F = c({"cmd": "nodexf", "path": "PlayCorner"}); O, X, Y, Z = F["o"], F["x"], F["y"], F["z"]
def L(x, y, z): return [O[i] + X[i] * x + Y[i] * y + Z[i] * z for i in range(3)]
print("boot:", json.dumps(p0)[:1200])

# BAG
b = p0["bag"]
T["B1 bag: 45 kg, ONE body collider, hanging still on its hook"] = abs(b["kg"] - 45) < 0.1 and b["shapes"] == 1 and p0["bag_swing_deg"] < 1 and p0["bag_hook_drift_m"] < 0.005
c({"cmd": "kick", "prop": "play_bag", "at": add(at("play_bag")["at"], [0, -0.75, 0]), "j": [-Z[i] * 40 for i in range(3)]})
sw = []
for k in range(70):
    time.sleep(0.1); u = at("play_bag")["up"]; sw.append(round(math.degrees(math.asin(max(-1, min(1, dot(u, Z))))), 1))
pc = PC()
print("bag swing along the punch (deg, 0.1 s):", sw[::3], "hook drift", pc["bag_hook_drift_m"])
mx = max(abs(x) for x in sw[:15])
T["B2 a punch swings it (> 4°) — the 45 kg resists (< 25°)"] = 4 < mx < 25
T["B3 it swings BACK through the middle (a pendulum on the hook)"] = max(sw) > 2 and min(sw) < -2
T["B4 damped: 6 s later the swing is under half"] = max(abs(x) for x in sw[-10:]) < 0.5 * mx
T["B5 the hook holds (hanging point fixed)"] = pc["bag_hook_drift_m"] < 0.01

# BEACH BALL
bb = p0["beachball"]
T["BB1 beach ball: 0.10 kg SPHERE (a real 51 cm vinyl one: 102 g), bounce 0.8"] = abs(bb["kg"] - 0.10) < 0.004 and bb["shape"] == "sphere" and bb["bounce"] == 0.8 and bb["shapes"] == 1
c({"cmd": "place", "prop": "play_beachball", "at": L(1.8, 5.0, 1.5)})
time.sleep(1.4); vfall = at("play_beachball")["v"]
print("beach ball falling from 5 m: speed after 1.4 s", vfall, "(a stone would be at 13.7)")
T["BB2 it FLOATS: falls at ~4 m/s (its terminal speed), not 9.8 m/s per second"] = vfall < 4.6
rebs = []
for trial in range(2):
    c({"cmd": "place", "prop": "play_beachball", "at": L(1.8, 1.6, 1.5)})
    t0 = time.time(); ys = []
    while time.time() - t0 < 1.6: ys.append(at("play_beachball")["at"][1]); time.sleep(0.01)
    i = ys.index(min(ys)); rebs.append(max(ys[i:]) - ys[i])
print("beach ball dropped 1.35 m: rebounds", [round(r, 3) for r in rebs], "(measured ~0.10: its own drag eats most of it;")
print("   a bare-Jolt probe confirms bounce 0.8 vs a 0-bounce floor gives e = 0.8 — Jolt combines restitution by MAX)")
T["BB3 it bounces visibly despite its huge drag (> 7 cm from 1.35 m)"] = max(rebs) > 0.07
c({"cmd": "place", "prop": "play_beachball", "at": L(1.8, 1.5, 1.5), "v": [Z[i] * 8 for i in range(3)]})
time.sleep(0.6); vb = at("play_beachball")["v"]
print("beach ball batted at 8 m/s: 0.6 s later", vb)
T["BB4 batted at 8 m/s it slows down in the air (< 5 m/s after 0.6 s)"] = vb < 5.0

# (10-31, Zeke 10-29 "kicking the beach ball: way too much air resistance — it dies in the air") a kick's launch (the kick's
# Δv = (1+e)·m_foot/(m_foot+m)·9 m/s ≈ 15 m/s) at 15° up: how far does it get in 1 s? A real one flies a few metres.
c({"cmd": "place", "prop": "play_beachball", "at": L(1.8, 1.0, -1.0), "v": [Z[i] * 14.5 + Y[i] * 3.9 for i in range(3)]})
p_k0 = at("play_beachball")["at"]; time.sleep(1.0); p_k1 = at("play_beachball")["at"]
dk = abs(dot([p_k1[i] - p_k0[i] for i in range(3)], Z))
print("beach ball kicked at 15 m/s: %.2f m along the kick after 1 s" % dk)
T["BB5 kicked (15 m/s), it flies a few metres in the first second (≥ 4 m) — not a football (< 9 m)"] = 4.0 <= dk < 9.0

# FOOTBALL
fb = p0["football"]
T["FB1 football: 0.41 kg, ONE convex hull, bounce 0.5"] = abs(fb["kg"] - 0.41) < 0.01 and fb["shapes"] == 1 and fb["bounce"] == 0.5
c({"cmd": "place", "prop": "play_football", "at": L(-1.5, 3.0, 3.0), "rot": [0, 0, 0], "v": [0, 0, 0], "w": [0, 0, 0]})
time.sleep(0.1)
q = at("play_football"); ax = q["side"]
w0 = [ax[i] * 30 + q["up"][i] * 4 for i in range(3)]                  # a spiral about the long axis + a wobble
c({"cmd": "place", "prop": "play_football", "at": q["at"], "v": [Z[i] * 3 for i in range(3)], "w": w0})
time.sleep(0.6)
q = at("play_football"); w = q["w"]; spin = dot(w, q["side"]); wob = math.sqrt(sum((w[i] - spin * q["side"][i]) ** 2 for i in range(3)))
print("football after 0.6 s: spin", round(spin, 2), "wobble", round(wob, 2), "(start 30 / 4)")
T["FB2 a SPIRAL holds (spin about the long axis > 80%)"] = abs(spin) > 24
T["FB3 …while the wobble dies (< 65%)"] = wob < 2.6

# DICE
random.seed(7)
for i in (1, 2, 3):
    c({"cmd": "place", "prop": "play_die_%d" % i, "at": L(-1.4 + 0.25 * i, 1.4, 1.6), "rot": [random.uniform(0, 360) for _ in range(3)],
       "v": [random.uniform(-1.5, 1.5), 0.5, random.uniform(-1.5, 1.5)], "w": [random.uniform(-25, 25) for _ in range(3)]})
time.sleep(4.0)
pc = PC(); faces = {k: (pc[k]["face"], pc[k]["v"], pc[k]["w"]) for k in ("die1", "die2", "die3")}
print("dice after a throw:", faces)
T["DI1 dice: 32 g BOX colliders"] = all(abs(p0[k]["kg"] - 0.032) < 0.001 and p0[k]["shape"] == "box" for k in ("die1", "die2", "die3"))
T["DI2 thrown, every die comes to rest FLAT on a face (< 3°)"] = all(pc[k]["face"]["flat_deg"] < 3 and pc[k]["v"] < 0.02 for k in ("die1", "die2", "die3"))

print("RESULTS"); [print("PASS" if v else "FAIL", k) for k, v in T.items()]

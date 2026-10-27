# TRAINING CORNER suite (10-24 round 2, Zeke's Meshy weapons — his notes: world_objects/incoming/WTWC/notes.txt):
# dagger (one grip, compound colliders, CCD: a 25 m/s stab never tunnels the 8 cm board) · two-handed mace (2 grips, COM toward
# the head, a real two-handed XR Tools grab) · shield (thin hull, 5.5 kg, ZERO bounce, hangs on its peg, stays in the hand
# under a mace-sized hit) · wing-chun dummy (feet fixed, post on a spring joint: struck it whips back, snaps forward, settles).
import socket, json, time, math
s = socket.create_connection(("127.0.0.1", 7795), timeout=10); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def TR(): return c({"cmd": "relics"})["training"]
def at(p): return c({"cmd": "propat", "prop": p})
def add(a, b, k=1.0): return [a[i] + b[i] * k for i in range(3)]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
T = {}
time.sleep(1.0)
t0 = TR(); F = c({"cmd": "nodexf", "path": "TrainingCorner"}); O, X, Y, Z = F["o"], F["x"], F["y"], F["z"]
def L(x, y, z): return [O[i] + X[i] * x + Y[i] * y + Z[i] * z for i in range(3)]   # training-corner local → world
print("boot:", json.dumps({k: t0[k] for k in t0 if k not in ("socket_peg",)})[:900])

# DAGGER
d = t0["dagger"]
T["D1 dagger: 0.3 kg, CCD on, a hilt grip, compound colliders"] = abs(d["kg"] - 0.3) < 0.01 and d["ccd"] and d["grips"] == 1 and d["shapes"] >= 4
g = c({"cmd": "griptest", "prop": "train_dagger"}); print("dagger griptest", g)
T["D2 a hand near the hilt slides onto the grip (anywhere along its 7 cm, 10-27)"] = g.get("near_point") and g.get("slid_to_grip_m", 1) < 0.04
# CCD: stab it point-first at 25 m/s into the weapon board from 0.6 m away
c({"cmd": "place", "prop": "train_dagger", "at": L(0.3, 1.2, -0.5), "rot": [0, 0, 0], "v": [-Z[i] * 25 for i in range(3)]})
time.sleep(1.2)
da = at("train_dagger"); lz = dot([da["at"][i] - O[i] for i in range(3)], Z)
print("dagger after a 25 m/s stab at the board: local z", round(lz, 3), "(board front face at -1.06)")
T["D3 CCD: a 25 m/s stab never passes THROUGH the 8 cm board"] = lz > -1.1

# MACE
m = t0["mace"]; ma = at("train_mace")
com_d = math.dist(m["com_world"], ma["at"])
print("mace", m["kg"], "kg; COM", round(com_d, 3), "m from the butt")
T["M1 mace: 3 kg, TWO grips, COM 0.8 m up (toward the head)"] = abs(m["kg"] - 3.0) < 0.01 and m["grips"] == 2 and 0.75 < com_d < 0.85
c({"cmd": "events"})
ma = at("train_mace"); butt_grip = add(ma["at"], ma["up"], 0.12)
c({"cmd": "holdtest", "prop": "train_mace", "grip": butt_grip, "two": True, "path": [add(butt_grip, [0, 0.5, 0]) + [0.8]], "throw": [0, 0, 0]})
time.sleep(3.0)
ev = [e for e in c({"cmd": "events"})["events"] if str(e.get("type", "")).startswith("holdtest")]
print("mace holdtest:", ev[:2])
T["M2 picked up with BOTH hands (two-handed grab)"] = bool(ev) and ev[0].get("two") is True

# SHIELD
sh = t0["shield"]
print("shield", sh, "peg", t0["socket_peg"])
T["S1 shield: 5.5 kg, real-shape hulls (collider = the shape, 10-26), ZERO bounce, a back grip"] = abs(sh["kg"] - 5.5) < 0.01 and 1 <= sh["shapes"] <= 32 and sh["bounce"] == 0.0 and sh["grips"] == 1
T["S2 it starts hanging on its wall peg (docked)"] = sh["docked"] and t0["socket_peg"]["seated"] == "train_shield"
# take it off the peg (real XR Tools hand on its grip), hold it out in front, a mace-sized hit on its face (24 N·s), keep holding
sa = at("train_shield"); fwd = [sa["side"][1] * sa["up"][2] - sa["side"][2] * sa["up"][1], sa["side"][2] * sa["up"][0] - sa["side"][0] * sa["up"][2], sa["side"][0] * sa["up"][1] - sa["side"][1] * sa["up"][0]]
grip = add(add(sa["at"], fwd, -0.09), sa["up"], 0.008)
hold_at = add(grip, Z, 0.7)
c({"cmd": "events"})
c({"cmd": "holdtest", "prop": "train_shield", "grip": grip, "path": [hold_at + [0.8], hold_at + [1.5], add(hold_at, [0, -0.3, 0]) + [0.5]], "throw": [0, 0, 0]})
time.sleep(1.6)
p0 = TR()["socket_peg"]
face = add(at("train_shield")["at"], Z, 0.12)
c({"cmd": "kick", "prop": "train_shield", "at": face, "j": [-Z[i] * 24 for i in range(3)]})
time.sleep(2.2)
ev = [e for e in c({"cmd": "events"})["events"] if str(e.get("type", "")).startswith("holdtest")]
print("shield holdtest:", [(e["type"], e.get("held"), e.get("gap")) for e in ev])
T["S3 grabbing it takes it off the peg"] = p0["seated"] == ""
T["S4 a mace-sized hit on the face: the shield STAYS in the hand"] = len(ev) >= 3 and all(e.get("held") for e in ev if e["type"] == "holdtest_at") and ev[2].get("gap", 1) < 0.1
time.sleep(1.5)
# zero bounce: drop it flat from 0.6 m onto the floor
c({"cmd": "place", "prop": "train_shield", "at": L(0.5, 0.7, 1.4), "rot": [90, 0, 0]})
ys = []
for k in range(30): time.sleep(0.05); ys.append(at("train_shield")["at"][1])
low = min(ys); after = max(ys[ys.index(low):])
print("shield drop heights:", [round(y, 3) for y in ys[::3]], "rebound", round(after - low, 4))
T["S5 ZERO bounce: dropped flat it lands dead (rebound < 1 cm)"] = after - low < 0.01

# DUMMY
print("dummy at boot: tilt", t0["dummy_tilt_deg"], "drift", t0["dummy_drift_m"], "shapes", t0["dummy"]["shapes"])
T["U1 dummy stands upright at boot, its post on the pivot"] = t0["dummy_tilt_deg"] < 1.0 and t0["dummy_drift_m"] < 0.005
pa = at("train_dummy_post"); top = add(pa["at"], pa["up"], 0.95)
c({"cmd": "kick", "prop": "train_dummy_post", "at": top, "j": [-Z[i] * 70 for i in range(3)]})
sig = []
for k in range(40):
    time.sleep(0.05); u = at("train_dummy_post")["up"]; sig.append(round(math.degrees(math.asin(max(-1, min(1, -dot(u, Z))))), 1))
time.sleep(1.0); t1 = TR()
print("dummy lean along the strike (deg, 50 ms):", sig[::2], "→ 3 s later", t1["dummy_tilt_deg"], "drift", t1["dummy_drift_m"])
T["U2 struck, the post WHIPS BACK (> 6°)"] = max(sig) > 6
T["U3 …and SNAPS FORWARD past upright (a spring, not a hinge flop)"] = min(sig[sig.index(max(sig)):]) < -1.5
T["U4 …then rings down to upright within ~3 s; the feet never move"] = t1["dummy_tilt_deg"] < 1.5 and t1["dummy_drift_m"] < 0.01

print("RESULTS"); [print("PASS" if v else "FAIL", k) for k, v in T.items()]

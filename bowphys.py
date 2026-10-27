# REAL BOW PHYSICS suite (Zeke 10-26: "look up real-world physics for a bow and arrow … studies and tests"). The game's bow vs
# research/bow_real_physics_2026-10-26.md (Meyer arXiv 1511.02250; Klopsteg virtual mass; chronograph drag; Easton KE classes).
# 40 lb recurve, 30 g arrow: launch ≈ 52 m/s at full draw (≈ 30 at half), drag κ = K/m = 2.0e-3 /m (≈ 5 fps lost per 10 yd),
# sticks in wood a few cm (energy model shared with the blades), bounces off stone.
import socket, json, time, math
s = socket.create_connection(("127.0.0.1", 7795), timeout=15); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
T = {}
time.sleep(1.0)
G = 9.80665; M = 0.03; K = 6.0e-5
def v_model(x): return math.sqrt(2 * 0.95 * 51.5 * x ** 1.6 / (M + 0.006))
full = c({"cmd": "call", "prop": "range_bow_0", "method": "speed_for", "args": [0.55]}).get("ret")
half = c({"cmd": "call", "prop": "range_bow_0", "method": "speed_for", "args": [0.275]}).get("ret")
print("launch: full draw", full, "half draw", half, "| model", round(v_model(1), 2), round(v_model(0.5), 2))
T["B1 launch speed from the bow's stored energy: full draw 51–53 m/s (40 lb recurve, 30 g), half draw 29–31 m/s"] = \
    full is not None and 51.0 <= full <= 53.0 and half is not None and 29.0 <= half <= 31.0
# level shot from 6 m up along the range: drop + speed at 30 m vs the same physics integrated here
R = c({"cmd": "nodexf", "path": "ShootingRange"}); O, Zr = R["o"], R["z"]
down = [-x for x in Zr]; down[1] = 0.0; n = math.hypot(down[0], down[2]); down = [down[0] / n, 0.0, down[2] / n]
v0 = full or 52.0
start = [O[0], 6.0, O[2]]
c({"cmd": "arrowshot", "from": start, "v": [down[0] * v0, 0.0, down[2] * v0]}); time.sleep(2.0)
la = c({"cmd": "call", "path": "ShootingRange", "method": "last_arrow"}).get("ret", {})
tr = la.get("track", []); dt = la.get("dt", 1 / 60); print("track", len(tr), tr[:1], tr[-1:], "stuck", la.get("stuck"), "hit", la.get("hit"))
def at_dist(track, x):
    for i in range(1, len(track)):
        d0 = math.hypot(track[i - 1][0] - start[0], track[i - 1][2] - start[2]); d1 = math.hypot(track[i][0] - start[0], track[i][2] - start[2])
        if d1 >= x > d0:
            k = (x - d0) / (d1 - d0); y = track[i - 1][1] + (track[i][1] - track[i - 1][1]) * k
            return start[1] - y, (i - 1 + k) * dt, (d1 - d0) / dt
    return None, None, None
drop, t30, vx30 = at_dist(tr, 20.0)          # (the range is < 30 m long: the back stop is closer)
# the model, same integration as arrow.gd
px, py, vx, vy, t = 0.0, 0.0, v0, 0.0, 0.0
while px < 20.0:
    sp = math.hypot(vx, vy); vx += -(K / M) * sp * vx * dt; vy += (-G - (K / M) * sp * vy) * dt; px += vx * dt; py += vy * dt; t += dt
print("level shot @ %.1f m/s: at 20 m drop %s m, t %s s, v_horiz %s | model drop %.2f t %.3f | track points %d" % (v0, drop and round(drop, 3), t30 and round(t30, 3), vx30 and round(vx30, 1), -py, t, len(tr)))
T["B2 20 m level shot: drop 0.6–0.95 m and matches the drag model ±4 cm (research: ~0.64 m at 56 m/s; we launch 52)"] = drop is not None and 0.6 <= drop <= 0.95 and abs(drop + py) < 0.04
T["B3 it loses speed like a real arrow: 20 m out it's 1.2–3.5 m/s slower than launch (~5 fps per 10 yd)"] = vx30 is not None and 1.2 <= v0 - vx30 <= 3.5
# into the training corner's wood board, into the stone floor, into the soft bag
F = c({"cmd": "nodexf", "path": "TrainingCorner"}); Oc, Xc, Yc, Zc = F["o"], F["x"], F["y"], F["z"]
def L(x, y, z): return [Oc[i] + Xc[i] * x + Yc[i] * y + Zc[i] * z for i in range(3)]
into = [-z for z in Zc]
c({"cmd": "arrowshot", "from": L(0.3, 1.3, 3.0), "v": [x * v0 for x in into]}); time.sleep(1.2)
wb = c({"cmd": "call", "path": "ShootingRange", "method": "last_arrow"}).get("ret", {}); print("into the wood board:", wb.get("stuck"), wb.get("hit"), "track0", wb.get("track", [None])[:1], "at", wb.get("at"))
T["B4 a full-draw arrow STICKS in the wood board 3–10 cm (≈ 40 J vs pine: research ~6–9 cm)"] = wb.get("stuck") and "wood" in str(wb.get("hit", {}).get("mat", "")) and 0.03 <= wb["hit"].get("depth", 0) <= 0.10
c({"cmd": "arrowshot", "from": L(1.5, 2.0, 2.0), "v": [0.0, -v0, 0.0]}); time.sleep(1.2)
st = c({"cmd": "call", "path": "ShootingRange", "method": "last_arrow"}).get("ret", {}); print("into the stone floor:", st.get("stuck"), st.get("hit"))
T["B5 STONE: straight down into the stone floor it never sticks"] = not st.get("stuck")
bag = c({"cmd": "propat", "prop": "play_bag"})["at"]
c({"cmd": "arrowshot", "from": [bag[0] - 4.0, bag[1] - 0.6, bag[2]], "v": [v0, 0.0, 0.0]}); time.sleep(1.0)
bg = c({"cmd": "call", "path": "ShootingRange", "method": "last_arrow"}).get("ret", {}); print("into the bag:", bg.get("stuck"), bg.get("hit"))
T["B6 the soft bag takes it deeper than wood"] = bg.get("stuck") and wb.get("stuck") and bg["hit"].get("depth", 0) > wb["hit"].get("depth", 1)
print("RESULTS")
for k, v in T.items(): print("PASS" if v else "FAIL", k)

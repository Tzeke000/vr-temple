# (10-29, Zeke: "a solid stone ball shouldn't bounce when you drop it, especially like three times bounce")
import socket, json, time
s = socket.create_connection(("127.0.0.1", 7795), timeout=8); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
R = {}
a = c({"cmd": "propat", "prop": "pp_ball_stone"})["at"]
spot = [a[0] + 0.6, 1.2, a[2] + 1.2]
c({"cmd": "place", "prop": "pp_ball_stone", "at": spot, "v": [0, 0, 0]}); t0 = time.time(); tr = []
while time.time() - t0 < 2.5: tr.append(c({"cmd": "propat", "prop": "pp_ball_stone"})["at"][1]); time.sleep(0.005)
low = min(tr); i0 = tr.index(low)
after = tr[i0:]; peaks = 0; rise = 0.0
for k in range(1, len(after) - 1):
    if after[k] > after[k - 1] and after[k] >= after[k + 1] and after[k] - low > 0.03: peaks += 1; rise = max(rise, after[k] - low)
print("drop from %.2f: floor %.3f, max rebound %.3f m, rebounds > 3 cm: %d" % (spot[1], low, rise, peaks))
R["S1 a stone ball dropped 1 m on stone barely rebounds (< 4 cm, e ≈ 0.15) and doesn't keep bouncing (≤ 1 hop)"] = rise < 0.04 and peaks <= 1
print("RESULTS")
for k, v in R.items(): print(("PASS " if v else "FAIL ") + k)

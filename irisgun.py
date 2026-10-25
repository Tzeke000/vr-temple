# IRIS'S LASER PISTOL (10-25, Zeke: "it deploys out of the top of your head … you should know how to angle for the laser").
# Offline bot (:7795). I stand ~10 m from range target 1, deploy the gun, look straight at the plate (naive) and fire:
# the beam leaves from the muzzle ABOVE my eye ⇒ it should land HIGH and the reply must say so (+ the angle to fix it).
# Then I fire again with exactly the correction the reply gave → the plate goes down, error ≈ 0. Then a compensated
# shot at target 2. Also: can't fire stowed, cooldown, targets list, status, stow.
import socket, json, time, math
s = socket.create_connection(("127.0.0.1", 7795), timeout=10); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
W = time.sleep; R = {}
c({"cmd": "omniscient", "on": True})
r = c({"cmd": "warp", "to": [-7.0, 1.75, -2.0]}); W(1.5)
tg = c({"cmd": "gun", "op": "targets"}); print("targets", tg)
t1 = [t for t in tg["targets"] if t["id"] == "range:1"][0]
R["G1 the range's plates are listed as targets (ids, up, distance)"] = len(tg["targets"]) >= 6 and t1["up"]
print("target 1 at", t1["at"], "dist", t1["dist_m"])
r = c({"cmd": "gun", "op": "fire", "target": "range:1"}); print("fire stowed:", r)
R["G2 can't fire while it's stowed"] = not r["ok"]
r = c({"cmd": "gun", "op": "deploy"}); print("deploy:", r); W(0.8)
st = c({"cmd": "gun", "op": "status"}); print("status:", st)
R["G3 deployed out of the top of my eye (muzzle above my centre), ready"] = st["deployed"] and st["ready"] and st["muzzle"][1] > 1.75 + 0.2
# naive: look straight at the plate centre and fire
r1 = c({"cmd": "gun", "op": "fire", "target": "range:1"}); print("naive shot:", json.dumps(r1))
e1 = r1.get("error", {})
R["G4 looking straight at it, the beam lands HIGH (the muzzle sits above my eye) and the reply says by how much"] = r1["ok"] and e1.get("high_m", 0) > 0.2 and "to_hit" in e1
R["G5 the naive shot misses the plate"] = r1["ok"] and r1["hit"] != "range:1"
W(0.4)
# learn: apply the correction the reply gave me
r2 = c({"cmd": "gun", "op": "fire", "target": "range:1", "adjust": e1.get("to_hit", {})}); print("corrected shot:", json.dumps(r2))
R["G6 angling by the reported correction hits it (aim error < 5 cm)"] = r2["ok"] and r2["hit"] == "range:1" and r2["error"]["miss_by_m"] < 0.05
R["G7 …and knocks it down"] = r2.get("knocked_down") is True
W(0.6)
tg2 = c({"cmd": "gun", "op": "targets"}); d1 = [t for t in tg2["targets"] if t["id"] == "range:1"][0]
R["G8 the plate is down afterwards"] = d1["up"] is False
r3 = c({"cmd": "gun", "op": "fire", "target": "range:2", "compensate": True}); print("compensated shot at 2:", json.dumps(r3))
R["G9 compensate:true angles for me — hits target 2 (error < 5 cm)"] = r3["ok"] and r3["hit"] == "range:2" and r3["error"]["miss_by_m"] < 0.05
r4 = c({"cmd": "gun", "op": "fire", "target": "range:3", "compensate": True}); print("too soon:", r4)
R["G10 semi-auto: a second pull inside 0.2 s is refused"] = not r4["ok"] and "semi-auto" in r4.get("error", "")
R["G13 a hit reports the beam's energy left at that distance (E = e^-0.02 d)"] = r3["ok"] and abs(r3.get("energy_at_hit", 0) - math.exp(-0.02 * r3["dist_m"])) < 0.02 and "heat" in r3
W(0.3)
r5 = c({"cmd": "gun", "op": "aim", "at": [-20.0, 30.0, -60.0]}); print("aim at the sky:", r5)
R["G11 aim predicts what a shot would hit"] = r5["ok"] and "would_hit" in r5
# ═══ HEAT (10-25, Zeke: semi-auto, ~18 shots spamming → overheat, ~10 s to cool, a sustainable rate) ═══
W(3.0)
SKY = [-7.0, 40.0, -70.0]                      # open air, nobody there
c({"cmd": "gun", "op": "aim", "at": SKY}); W(0.3)
st = c({"cmd": "gun", "op": "status"}); print("status heat:", st["heat"], st["gun"])
R["H1 status: semi-auto, 5/s max, 5.714 %/shot, overheats on 18 spammed, sustainable 2.53/s, no drop, ~69 m range"] = st["gun"]["mode"] == "semi-auto" and st["gun"]["max_rate_per_s"] == 5 and abs(st["gun"]["heat_per_shot_pct"] - 5.714) < 0.01 and st["gun"]["drop_m"] == 0.0 and 65 < st["gun"]["range_m"] < 75
sky = c({"cmd": "gun", "op": "fire", "at": SKY}); print("open air:", sky.get("hit"), sky.get("dist_m"), sky.get("heat"))
R["H2 into open air the beam dissipates (no hit, ends at ~69 m)"] = sky["ok"] and "dissipates" in sky["hit"] and 68.0 < sky["dist_m"] < 70.5
W(8.0)                                         # let that shot's heat go
st = c({"cmd": "gun", "op": "status"}); print("cold?", st["heat"])
# SPAM: pull the trigger as fast as it lets me (semi-auto refusals retried at once) until it overheats
shots = []; t0 = time.time(); over_at = None; refused_semi = 0
while time.time() - t0 < 12.0:
    r = c({"cmd": "gun", "op": "fire", "at": SKY})
    if r["ok"]:
        shots.append((time.time() - t0, r["heat"]["heat_pct"]))
        if "overheated_now" in r: over_at = len(shots); t_over = time.time(); break
    elif "semi-auto" in r.get("error", ""): refused_semi += 1; W(0.005)
    else: print("spam stopped:", r); break
gaps = [shots[i + 1][0] - shots[i][0] for i in range(len(shots) - 1)]
print("spam: %d shots, overheated on %s, mean gap %.3f s (%.2f/s), heat %s" % (len(shots), over_at, sum(gaps) / max(1, len(gaps)), 1.0 / max(1e-6, sum(gaps) / max(1, len(gaps))), [h for _, h in shots]))
R["H3 spamming at the max rate overheats on the 18th shot"] = over_at == 18
R["H4 each shot adds 5.7 % (no cooling between spammed shots)"] = len(shots) >= 2 and all(abs((shots[i + 1][1] - shots[i][1]) - 100 / 17.5) < 0.15 for i in range(len(shots) - 2))
R["H5 never faster than 5 shots/s (semi-auto)"] = len(gaps) > 0 and min(gaps) >= 0.195
r = c({"cmd": "gun", "op": "fire", "at": SKY}); print("while overheated:", r)
R["H6 overheated: refused, venting ~10 s left"] = not r["ok"] and "overheated" in r["error"] and 9.0 < r["heat"]["vent_s_left"] <= 10.0
# measure the cool-down: poll until it's ready again
lv = []
while time.time() - t_over < 14.0:
    st = c({"cmd": "gun", "op": "status"}); lv.append((time.time() - t_over, st["heat"]["heat_pct"], st["heat"]["overheated"]))
    if not st["heat"]["overheated"]: break
    W(0.05)
print("vented in %.2f s; heat at 5 s ≈ %s" % (lv[-1][0], [round(h, 1) for t, h, o in lv if 4.9 < t < 5.15][:1]))
R["H7 it takes ~10 s to cool after an overheat (measured 9.8–10.3 s), heat 0 after"] = 9.8 <= lv[-1][0] <= 10.3 and lv[-1][1] < 0.5
R["H8 the vent drains steadily (≈50 % at 5 s)"] = any(4.9 < t < 5.15 and 45 < h < 55 for t, h, o in lv)
# NEWTON COOLING: 10 quick shots (57.1 %), then 2 s idle → 57.1·e^(−0.6204·(2 − 0.3)) ≈ 19.9 %
for i in range(10):
    while True:
        r = c({"cmd": "gun", "op": "fire", "at": SKY})
        if r["ok"]: break
        W(0.01)
h10 = r["heat"]["heat_pct"]; t10 = time.time(); W(2.0)
st = c({"cmd": "gun", "op": "status"}); dt = time.time() - t10
want = h10 * math.exp(-0.6204 * (dt - 0.3)); print("10 shots → %.1f %%; %.2f s later %.1f %% (Newton says %.1f)" % (h10, dt, st["heat"]["heat_pct"], want))
R["H9 cools by Newton's law (within 1.5 %)"] = abs(st["heat"]["heat_pct"] - want) < 1.5
W(6.0)
# SUSTAINABLE: 2.4 shots/s for 12 s never overheats
mx = 0.0; over = False; n = 0; t0 = time.time()
while time.time() - t0 < 12.0:
    tn = time.time(); r = c({"cmd": "gun", "op": "fire", "at": SKY})
    if r["ok"]: n += 1; mx = max(mx, r["heat"]["heat_pct"]); over = over or "overheated_now" in r
    W(max(0.0, 1.0 / 2.4 - (time.time() - tn)))
print("2.4/s for 12 s: %d shots, peak heat %.1f %%, overheated %s" % (n, mx, over))
R["H10 at 2.4 shots/s it never overheats (the sustainable rate is 2.53/s)"] = n >= 26 and not over and mx < 100
r6 = c({"cmd": "gun", "op": "stow"}); W(0.6); st = c({"cmd": "gun", "op": "status"}); print("stow:", r6, st["deployed"])
R["G12 stows"] = not st["deployed"]
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

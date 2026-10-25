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
R["G10 cooldown between shots"] = not r4["ok"] and "cool" in r4.get("error", "")
W(0.3)
r5 = c({"cmd": "gun", "op": "aim", "at": [-20.0, 30.0, -60.0]}); print("aim at the sky:", r5)
R["G11 aim predicts what a shot would hit"] = r5["ok"] and "would_hit" in r5
r6 = c({"cmd": "gun", "op": "stow"}); W(0.6); st = c({"cmd": "gun", "op": "status"}); print("stow:", r6, st["deployed"])
R["G12 stows"] = not st["deployed"]
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

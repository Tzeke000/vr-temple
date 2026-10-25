# IRIS'S LASER PISTOL in multiplayer (10-25): local server :7801, me (Iris :7795), Tester (:7796).
#   P1 Tester sees my gun come out of my eye (server relays; their copy of me raises it)
#   P2 I fire at range target 1 (compensated) → it goes down for Tester too (server decides, everyone animates)
#   P3 SAFETY: Tester steps into the line of fire → my shot is REFUSED and names them; nothing goes down
#   P4 Tester steps clear → the same shot fires
#   P5 I stow → Tester sees it stowed
import socket, json, time, math
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
R = {}
def tgt(b, i): return [x for x in b.c({"cmd": "gun", "op": "targets"})["targets"] if x["id"] == "range:%d" % i][0]
def iris_row(b):
    for p in b.st()["people"]:
        if p["name"] == "Iris": return p
    return {}
me.c({"cmd": "move", "to": [-7.0, 1.75, -2.0]}); t.c({"cmd": "move", "to": [-6.0, 1.6, 1.5]}); W(8)
r = me.c({"cmd": "gun", "op": "deploy"}); W(1.5)
R["P1 Tester sees my gun out"] = iris_row(t).get("gun_out") is True
print("deploy", r, "tester sees", iris_row(t))
r = me.c({"cmd": "gun", "op": "fire", "target": "range:1", "compensate": True}); print("fire 1:", r); W(1.2)
R["P2 my shot knocks target 1 down for Tester too"] = r.get("hit") == "range:1" and tgt(t, 1)["up"] is False
# Tester steps into the line of fire toward target 2
a = tgt(me, 2)["at"]; m0 = me.st()["me"]
mid = [m0[i] + (a[i] - m0[i]) * 0.5 for i in range(3)]
t.c({"cmd": "move", "to": [mid[0], 1.6, mid[2]], "speed": 5}); W(5)
print("tester now", t.st()["me"], "mid", mid)
r = me.c({"cmd": "gun", "op": "fire", "target": "range:2", "compensate": True}); print("fire 2 (Tester in the way):", r); W(1.0)
R["P3 refused while Tester is in the line of fire (names them)"] = (not r["ok"]) and "Tester" in r.get("refused", "") and tgt(t, 2)["up"] is True
t.c({"cmd": "move", "to": [-6.0, 1.6, 2.5], "speed": 5}); W(5)
r = me.c({"cmd": "gun", "op": "fire", "target": "range:2", "compensate": True}); print("fire 2 (clear):", r); W(1.2)
R["P4 fires once they're clear"] = r.get("hit") == "range:2" and tgt(t, 2)["up"] is False
me.c({"cmd": "gun", "op": "stow"}); W(1.5)
R["P5 Tester sees it stowed"] = iris_row(t).get("gun_out") is None
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

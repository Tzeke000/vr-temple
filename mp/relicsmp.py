# RELICS in multiplayer (10-24): the torches sit docked in their brackets for EVERYONE; I (bot) pick up the energy cell,
# put it on the temporary receiver → it snaps in for me, and the Tester sees it seated + the receiver powered; after it
# settles (handed back to the server) it STAYS docked; I pull it out again → the Tester sees it come out. A gyroscope
# ring I spin is seen spinning by the Tester.
import socket, json, time, math
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
def rel(b): return b.c({"cmd": "relics"})["relics"]
r = rel(t); seat = r["socket_receiver"]["seat"]; cell0 = r["cell"]["at"]
print("tester boot:", r["socket_bracket1"]["seated"], r["socket_bracket2"]["seated"], r["torch1"]["frozen"], "seat", seat, "cell", cell0)
R["RM1 both torches docked in their brackets for the Tester"] = r["socket_bracket1"]["seated"] == "relic_torch_1" and r["socket_bracket2"]["seated"] == "relic_torch_2" and r["torch1"]["frozen"]
stand = [(seat[0] + cell0[0]) / 2 + 0.1, 1.4, (seat[2] + cell0[2]) / 2 + 0.55]
for k in range(8):
    me.c({"cmd": "move", "to": stand}); W(3)
    if D(me.st()["me"][::2], stand[::2]) < 0.4: break
print("me at", me.st()["me"]); me.ev()
g = me.c({"cmd": "grab", "side": "R", "prop": "relic_cell"}); ge = []
for k in range(12):
    W(0.5); ge += [e for e in me.ev() if "grab" in e["type"]]
    if ge: break
print("grab cell", g, ge)
me.c({"cmd": "hand", "side": "R", "to": [cell0[0], cell0[1] + 0.35, cell0[2]]}); W(1.5)
me.c({"cmd": "hand", "side": "R", "to": [seat[0], seat[1] + 0.275 + 0.35, seat[2]]}); W(2.0)
me.c({"cmd": "hand", "side": "R", "to": [seat[0], seat[1] + 0.275 + 0.05, seat[2]]}); W(1.5)
print("release", me.c({"cmd": "release", "side": "R"})); W(1.5)
a = rel(me); b = rel(t)
print("me sees:", a["socket_receiver"], a["powered"], "| tester sees:", b["socket_receiver"], b["powered"], b["cell"]["at"])
R["RM2 I let go over the receiver → it snaps in (mine)"] = a["socket_receiver"]["seated"] == "relic_cell" and a["powered"]
R["RM3 …and the Tester sees it seated + the receiver powered"] = b["socket_receiver"]["seated"] == "relic_cell" and b["powered"] and \
    D(b["cell"]["at"], a["cell"]["at"]) < 0.01
me.c({"cmd": "move", "to": [stand[0] + 1.5, 1.4, stand[2] + 1.0]})
W(4.0)
a = rel(me); b = rel(t)
print("after settle: me", a["socket_receiver"], a["cell"]["at"], a["cell"]["frozen"], "| tester", b["socket_receiver"], b["cell"]["at"])
R["RM4 settled + handed back: still docked, not sagging, for both"] = a["socket_receiver"]["seated"] == "relic_cell" and b["socket_receiver"]["seated"] == "relic_cell" \
    and D(a["cell"]["at"], b["cell"]["at"]) < 0.01 and a["cell"]["frozen"]
# the Tester pulls it out (standing in front of the receiver)
rx = me.c({"cmd": "nodexf", "path": "Relics"})
stand2 = [seat[0] + rx["z"][0] * 0.55, 1.4, seat[2] + rx["z"][2] * 0.55]
for k in range(8):
    t.c({"cmd": "move", "to": stand2}); W(3)
    if D(t.st()["me"][::2], stand2[::2]) < 0.3: break
print("tester at", t.st()["me"])
t.ev(); g = t.c({"cmd": "grab", "side": "L", "prop": "relic_cell"}); ge = []
for k in range(12):
    W(0.5); ge += [e for e in t.ev() if "grab" in e["type"]]
    if ge: break
print("tester grab", g, ge)
cn = b["cell"]["at"]
t.c({"cmd": "hand", "side": "L", "to": [cn[0], cn[1] + 0.5, cn[2]]}); W(2.0)
a = rel(me); b = rel(t)
print("tester lifted it: me sees", a["socket_receiver"], a["powered"], a["cell"]["at"], "| tester", b["socket_receiver"], b["cell"]["at"])
R["RM5 the Tester pulls it out → out for the Tester AND for me (unpowered)"] = b["socket_receiver"]["seated"] == "" and a["socket_receiver"]["seated"] == "" \
    and not a["powered"] and a["cell"]["at"][1] > cn[1] + 0.2
t.c({"cmd": "release", "side": "L"}); W(1.0)
# a gyroscope ring: my hand sweeps through the outer band → the Tester sees it turn
o0 = t.c({"cmd": "propat", "prop": "relic_gyro_outer"})["side"]
gx = me.c({"cmd": "nodexf", "path": "Relics/Gyroscope"}); ctr = [gx["o"][0], gx["o"][1] + 1.3, gx["o"][2]]
X, Z = gx["x"], gx["z"]
me.c({"cmd": "move", "to": [ctr[0] + Z[0] * 0.9, 1.4, ctr[2] + Z[2] * 0.9]}); W(5)
me.ev(); g = me.c({"cmd": "grab", "side": "R", "prop": "relic_gyro_outer"}); W(2.0); print("grab ring", g, [e for e in me.ev() if "grab" in e["type"]])
hp = me.st()["body"]["hands"]["R"]
me.c({"cmd": "hand", "side": "R", "to": [hp[i] + X[i] * 0.3 for i in range(3)]}); W(0.5)
print("release ring", me.c({"cmd": "release", "side": "R", "throw": [X[i] * 2.0 for i in range(3)]}))
W(1.5)
o1 = t.c({"cmd": "propat", "prop": "relic_gyro_outer"})["side"]; m1 = me.c({"cmd": "propat", "prop": "relic_gyro_outer"})["side"]
turn = math.degrees(math.acos(max(-1, min(1, sum(o0[i] * o1[i] for i in range(3))))))
print("outer ring turned (as the Tester sees it):", round(turn, 1), "deg; me vs tester side", m1, o1, "drift", rel(t)["gyro"]["outer"]["drift_m"])
R["RM6 a ring I turned by hand is seen turned by the Tester (same pose, still on its axle)"] = turn > 10 and D(m1, o1) < 0.05 and rel(t)["gyro"]["outer"]["drift_m"] < 0.01
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k, v in R.items()]

# ROUND 3 in multiplayer (10-24): I (bot) put the DJ headphones on (let go at my head) → the Tester sees them on my head and
# following me when I move; I pose the ROBOT ARM by hand → the Tester sees the same pose, held.
import socket, json, time, math
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
def rel(b): return b.c({"cmd": "relics"})
def pat(b, p): return b.c({"cmd": "propat", "prop": p})
h0 = pat(t, "pa_headphones")["at"]
stand = [h0[0] + 0.5, 1.4, h0[2] + 0.5]
for k in range(8):
    me.c({"cmd": "move", "to": stand}); W(3)
    if D(me.st()["me"][::2], stand[::2]) < 0.3: break
me.ev(); g = me.c({"cmd": "grab", "side": "R", "prop": "pa_headphones"}); ge = []
for k in range(10):
    W(0.5); ge += [e for e in me.ev() if "grab" in e["type"]]
    if ge: break
print("grab phones", g, ge)
eye = me.st()["me"]
me.c({"cmd": "hand", "side": "R", "to": [eye[0] + 0.1, eye[1] - 0.05, eye[2] + 0.12]}); W(1.5)
print("release", me.c({"cmd": "release", "side": "R"})); W(1.5)
eye = me.st()["me"]; hp = pat(t, "pa_headphones")["at"]
print("me", eye, "| Tester sees the phones at", hp, "gap", round(D(eye, hp), 3))
R["R1 I let go of the headphones at my head → the Tester sees them ON my head"] = D(eye, hp) < 0.15
me.c({"cmd": "move", "to": [stand[0] + 1.2, 1.4, stand[2] + 0.8]}); W(4)
eye2 = me.st()["me"]; hp2 = pat(t, "pa_headphones")["at"]
print("I moved to", eye2, "| Tester sees the phones at", hp2, "gap", round(D(eye2, hp2), 3))
R["R2 …and following my head when I move (they stay mine, not handed back)"] = D(eye2, hp2) < 0.15 and D(eye2, eye) > 0.8
# the robot arm: grab the upper arm, pull it, let go
F = me.c({"cmd": "nodexf", "path": "RobotArm"}); O, X, Y, Z = F["o"], F["x"], F["y"], F["z"]
def L(x, y, z): return [O[i] + X[i] * x + Y[i] * y + Z[i] * z for i in range(3)]
ast = [L(0.6, 1.2, 0.0)[i] + Z[i] * 0.75 for i in range(3)]; ast[1] = 1.3
for wp in ([0.0, 1.6, 5.5], [-9.0, 1.6, 3.0], [-14.0, 1.6, -4.0], [-21.0, 1.6, -5.0], [-23.5, 1.6, -9.0], ast):   # round the dais, the range, the training wall
    for k in range(8):
        mv = me.c({"cmd": "move", "to": wp, "speed": 5}); W(2)
        if D(me.st()["me"][::2], wp[::2]) < 0.4: break
print("move to the arm:", mv, me.st()["me"], ast, me.st()["body"]["blocked_by"])
me.c({"cmd": "hand", "side": "R", "to": L(0.66, 1.25, 0.0)}); W(1.5); me.ev()
g = me.c({"cmd": "grab", "side": "R", "prop": "robo_upper"}); W(1.0); print("grab upper", g)
for p in (L(0.70, 1.15, 0.0), L(0.73, 1.05, 0.0), L(0.75, 0.97, 0.0)):
    me.c({"cmd": "hand", "side": "R", "to": p}); W(0.6)
me.c({"cmd": "release", "side": "R"}); W(2.5)
a = rel(me)["arm"]; b = rel(t)["arm"]
print("upper: me", a["arm_upper"], "| tester", b["arm_upper"])
R["R3 I pose the robot arm by hand → the Tester sees the same pose, held"] = abs(a["arm_upper"]["deg"]) > 5 and abs(a["arm_upper"]["deg"] - b["arm_upper"]["deg"]) < 1.5
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k, v in R.items()]

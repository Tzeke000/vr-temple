# ROUND 3a (10-24, Zeke's Meshy RTCA): the bow + arrows wear the new models (mechanics unchanged — bowtest/nocktest/arrows
# cover those) · the LASER GUN sits on its mount (socket "mount"), fires a beam that hits + pushes a prop, comes off the mount
# with a real XR Tools grab and snaps back on · the ROBOT ARM: a segment pulled by a real hand turns on its hinge and HOLDS the
# pose after you let go (friction, no sag), the turret yaws, the claw button closes the claw on a small prop and carries it.
import socket, json, time, math
s = socket.create_connection(("127.0.0.1", 7795), timeout=10); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def RL(): return c({"cmd": "relics"})
def at(p): return c({"cmd": "propat", "prop": p})
def add(a, b, k=1.0): return [a[i] + b[i] * k for i in range(3)]
def cross(a, b): return [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]
def ev(): return [e for e in c({"cmd": "events"})["events"] if str(e.get("type", "")).startswith("holdtest")]
T = {}
time.sleep(1.0)
# ---- BOW + ARROWS: the new look is loaded (model colliders, real masses)
b = at("range_bow_0"); a = at("range_arrow_0") if c({"cmd": "propat", "prop": "range_arrow_0"}).get("ok") else {}
print("bow", b.get("kg"), "arrow", a.get("kg"))
T["B1 the range bow is Zeke's recurve (1.0 kg model prop)"] = abs(b.get("kg", 0) - 1.0) < 0.01
T["B2 rack arrows are Zeke's target arrow (30 g model prop)"] = abs(a.get("kg", 0) - 0.03) < 0.005
# ---- LASER GUN
r = RL()["training"]; print("laser", r["laser"], r["socket_mount"])
T["L1 the laser gun starts on its mount (docked by its rail)"] = r["laser"]["docked"] and r["socket_mount"]["seated"] == "train_laser"
g = at("train_laser"); fwd = [-x for x in cross(g["side"], g["up"])]
muz = add(g["at"], fwd, 0.21)
target = add(muz, fwd, 2.0)
c({"cmd": "place", "prop": "pp_ball_foam", "at": target})
t0 = target
res = c({"cmd": "call", "prop": "train_laser", "method": "use"})
c({"cmd": "call", "prop": "train_laser", "method": "use"}); n1 = c({"cmd": "call", "prop": "train_laser", "method": "get", "args": ["shots"]})["ret"]
time.sleep(0.4)
shot = c({"cmd": "call", "prop": "train_laser", "method": "get", "args": ["last_shot"]})["ret"]
t1 = at("pp_ball_foam")
print("laser shot:", shot, "ball moved", round(math.dist(t0, t1["at"]), 3))
T["L2 the trigger fires a beam that STOPS at the prop in front (≈2 m)"] = 1.6 < float(shot.get("dist_m", 0)) < 2.1
T["L3 …and the hit pushes it (sideways, not just falling)"] = math.dist([t0[0], t0[2]], [t1["at"][0], t1["at"][2]]) > 0.01
T["L4 cooldown: a second pull at once doesn't fire"] = n1 == 1
# off the mount with a real hand, carry it aside, put it back
grip = add(add(g["at"], g["up"], -0.077), [0, 0, 0])
c({"cmd": "events"})
up = add(grip, [0, 0.3, 0]); side = add(up, [0.5, 0, 0])
c({"cmd": "holdtest", "prop": "train_laser", "grip": grip, "path": [up + [0.5], side + [0.5]], "throw": [0, 0, 0]})
time.sleep(1.4)
r = RL()["training"]; print("laser lifted:", r["socket_mount"]["seated"], r["laser"]["docked"])
T["L5 grabbed, it comes OFF the mount"] = r["socket_mount"]["seated"] == "" and not r["laser"]["docked"]
time.sleep(1.5)
seat = r["socket_mount"]["seat"]
c({"cmd": "place", "prop": "train_laser", "at": add(seat, [0, 0.16, 0]), "rot": [0, 90, 0]}); time.sleep(1.2)
r = RL()["training"]; print("laser back:", r["socket_mount"])
T["L6 set back on the mount it snaps on again"] = r["socket_mount"]["seated"] == "train_laser"
# ---- ROBOT ARM
A0 = RL()["arm"]; print("arm at boot:", json.dumps(A0)[:600])
T["A1 the arm stands in its rest pose, every joint still"] = all(abs(A0[k]["deg"]) < 1 and A0[k]["w"] < 0.05 for k in ("arm_turret", "arm_lower", "arm_upper", "arm_claw"))
F = c({"cmd": "nodexf", "path": "RobotArm"}); O, X, Y, Z = F["o"], F["x"], F["y"], F["z"]
def L(x, y, z): return [O[i] + X[i] * x + Y[i] * y + Z[i] * z for i in range(3)]
# pull the UPPER arm's forearm end down + out with a real XR Tools hand
gr = L(0.66, 1.25, 0.0)
c({"cmd": "events"})
c({"cmd": "holdtest", "prop": "robo_upper", "grip": gr, "path": [L(0.72, 1.05, 0.0) + [0.8], L(0.75, 0.95, 0.0) + [0.6]], "throw": [0, 0, 0]})
time.sleep(2.6)
A1 = RL()["arm"]; time.sleep(2.0); A2 = RL()["arm"]
print("upper after the pull:", A1["arm_upper"], "→ 2 s later", A2["arm_upper"], "| lower", A2["arm_lower"])
T["A2 pulled by a hand, the upper arm turns on its elbow hinge"] = abs(A1["arm_upper"]["deg"]) > 5
T["A3 let go, it HOLDS the pose (friction: < 1° drift in 2 s, no sag)"] = abs(A2["arm_upper"]["deg"] - A1["arm_upper"]["deg"]) < 1.0 and A2["arm_upper"]["w"] < 0.05
T["A4 the hinges hold the chain together (turret + hip pivots fixed)"] = A2["arm_turret"]["drift_m"] < 0.01 and A2["arm_lower"]["drift_m"] < 0.01
# the turret yaws when pushed sideways at the lower arm
c({"cmd": "kick", "prop": "robo_turret", "at": L(0.3, 0.45, 0.0), "j": [Z[i] * 25 for i in range(3)]}); time.sleep(1.5)
A3 = RL()["arm"]; print("turret after a shove:", A3["arm_turret"])
T["A5 shoved, the turret yaws and stops (friction)"] = abs(A3["arm_turret"]["deg"]) > 3 and A3["arm_turret"]["w"] < 0.1
# the CLAW: a die at the grip point, press the button → closes, grips it; move the arm → it carries it; open → it drops
gp = RL()["arm"]["grip_point"]
c({"cmd": "place", "prop": "play_die_1", "at": gp}); time.sleep(0.05)
c({"cmd": "call", "path": "RobotArm/ClawButton", "method": "desktop_press"}); time.sleep(0.8)
A4 = RL()["arm"]; print("claw:", A4["claw_closed"], A4["gripped"], A4["finger_deg"])
T["A6 the CLAW button closes the claw (fingers shut)"] = A4["claw_closed"] and A4["finger_deg"] < 0
T["A7 closing on a small prop GRIPS it"] = A4["gripped"] == "play_die_1"
d0 = at("play_die_1")["at"]
c({"cmd": "kick", "prop": "robo_turret", "at": L(0.3, 0.45, 0.0), "j": [-Z[i] * 30 for i in range(3)]}); time.sleep(1.5)
d1 = at("play_die_1")["at"]; gp1 = RL()["arm"]["grip_point"]
print("die moved", round(math.dist(d0, d1), 3), "stays at the claw", round(math.dist(d1, gp1), 3))
T["A8 the gripped prop rides the claw as the arm turns"] = math.dist(d0, d1) > 0.1 and math.dist(d1, gp1) < 0.12
time.sleep(1.2)
c({"cmd": "call", "path": "RobotArm/ClawButton", "method": "desktop_press"}); time.sleep(1.5)
A5 = RL()["arm"]; d2 = at("play_die_1")
print("claw opened:", A5["claw_closed"], A5["gripped"], "die at", d2["at"])
T["A9 the button opens it again: the prop drops out"] = not A5["claw_closed"] and A5["gripped"] == "" and d2["at"][1] < d1[1] - 0.1
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k, v in T.items()]

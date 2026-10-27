# MECHANISMS (10-27, Zeke+Vale spec §6): the DOOR — "swings freely but a slam decelerates unnaturally, like slow motion".
# A real door loses almost nothing to viscous damping: hinge friction is a small constant torque, air drag is quadratic,
# so a slammed door keeps its speed until the STOP on the jamb stops it dead. Offline bot (vr.sh test mech).
import socket, json, time, math
s = socket.create_connection(("127.0.0.1", 7795), timeout=8); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def J(): return c({"cmd": "joints"})["joints"]
R = {}
time.sleep(2)
j = J(); yaw = j["garden_yaw_deg"]; hinge = c({"cmd": "propat", "prop": "jg_door"})["at"]
print("door at rest:", j["door_deg"], "deg, garden yaw", yaw, "hinge", hinge)
R["D1 the door rests SHUT against its stop (|angle| < 2°)"] = abs(j["door_deg"]) < 2.0
def door_to(deg, w):        # deg open, w rad/s (+ = opening). The door opens about −Y (joint_garden.door_deg)
    # its centre of mass (0.45 m out from the hinge) must move at ω × r too — a spin about the COM alone is cut to ¼ by
    # the hinge (angular momentum about the hinge: I_cm/I_hinge = (1/12)/(1/3))
    th = math.radians(yaw - deg); r = [0.45 * math.cos(th), 0.0, -0.45 * math.sin(th)]; wy = -w
    c({"cmd": "place", "prop": "jg_door", "at": hinge, "rot": [0, yaw - deg, 0], "w": [0, wy, 0], "v": [wy * r[2], 0, -wy * r[0]]})
def trace(secs, dt=0.02):
    out = []; t0 = time.time()
    while time.time() - t0 < secs:
        jj = J(); out.append((time.time() - t0, jj["door_deg"], jj["door_w"])); time.sleep(dt)
    return out
# D2 SLAM: from 85° open, swung shut at 4 rad/s
n0 = len(J()["door_slams"]); door_to(85.0, -4.0)
tr = trace(1.2)
before = [w for (t, a, w) in tr if a > 8.0]
w_last = -before[-1] if before else 0.0
t_hit = next((t for (t, a, w) in tr if a < 2.0), None)
sl = J()["door_slams"][n0:]
print("slam trace (t, deg, w):", [(round(t, 2), a, w) for (t, a, w) in tr[:30:2]])
print("speed just before the jamb %.2f rad/s (of 4.0), reached the stop at %s s, slams %s" % (w_last, t_hit, sl))
R["D2 a slam keeps its speed to the jamb (>= 3.2 of 4 rad/s; the old viscous damp left 2.4 — slow motion)"] = w_last >= 3.2
R["D3 …reaches the stop in ~the free-swing time (1.48 rad / 4 rad/s = 0.37 s; < 0.6 s)"] = t_hit is not None and t_hit < 0.6
rb = max(w for (t, a, w) in tr if t > (t_hit or 9))
print("rebound off the stop %.3f rad/s (%.0f %% of the impact)" % (rb, 100 * rb / max(w_last, 1e-3)))
R["D4 …and STOPS DEAD there: a slam is heard, never swings through closed (> -2°), rebounds < 10 %, rests near shut (< 6°)"] = bool(sl) and min(a for (_, a, _) in tr) > -2.0 and rb < 0.1 * w_last and abs(J()["door_deg"]) < 6.0
# D5 a gentle push glides then stops on hinge friction (it doesn't drift forever, doesn't stop instantly)
door_to(5.0, 0.6); tr = trace(3.5, 0.05)
a_end = tr[-1][1]; w_end = tr[-1][2]; a_1s = next(a for (t, a, w) in tr if t >= 1.0)
print("gentle push 0.6 rad/s from 5°: at 1 s %.1f°, at 3.5 s %.1f° (w %.3f)" % (a_1s, a_end, w_end))
R["D5 a gentle push (0.6 rad/s) glides 15–60° then comes to rest on hinge friction"] = 20.0 <= a_end <= 65.0 and abs(w_end) < 0.02
time.sleep(1.0); a2 = J()["door_deg"]
R["D6 …and stays where it stopped (static friction: drifts < 1° in 1 s)"] = abs(a2 - a_end) < 1.0
print("RESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

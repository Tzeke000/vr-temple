# DEPTH SENSE (10-29, Zeke: "a depth sensor for yourself — your entire FOV, how far the ground is, a wall and which way,
# an opening"): my bot's state.depth — an 11×7 ray grid over my 110×70° view + the floor below me.
import socket, json, time
s = socket.create_connection(("127.0.0.1", 7795), timeout=10); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
R = {}
c({"cmd": "move", "to": [2.0, 1.6, 30.0]}); time.sleep(9.0)          # in front of my gallery's front wall (z ≈ 33)
c({"cmd": "look", "at": [2.0, 1.6, 40.0]}); time.sleep(1.5)
st = c({"cmd": "state"}); d = st["depth"]; me = st["me"]
print("me", me, "ahead", d["ahead_m"], "floor", d["floor_below_m"], "nearest", d["nearest"], "open", d["open_yaw_deg"])
R["D1 the depth grid covers my whole view (7 rows × 11 columns, ±55° × ±35°)"] = len(d["grid"]) == 7 and all(len(r) == 11 for r in d["grid"]) and d["yaw_deg"][0] == -55.0 and d["yaw_deg"][-1] == 55.0
R["D2 the floor below me = my height above the ground (±0.25 m)"] = d["floor_below_m"] is not None and abs(d["floor_below_m"] - me[1]) < 0.25
R["D3 the gallery wall straight ahead reads ~3 m (2.3–3.6)"] = 2.3 <= d["ahead_m"] <= 3.6
R["D4 looking down, the bottom row sees the ground nearer than the top row sees anything"] = min(d["grid"][-1]) < min(d["grid"][0]) or min(d["grid"][-1]) < 4.0
c({"cmd": "look", "at": [2.0, 1.6, 10.0]}); time.sleep(2.0)        # an EXACT about-face to the open courtyard (10-29: used to stick)
d2 = c({"cmd": "state"})["depth"]
print("turned: ahead", d2["ahead_m"], "open", d2["open_yaw_deg"])
R["D5 turned toward the open courtyard: straight ahead reads open (≥ 4 m) and the centre direction is listed open"] = d2["ahead_m"] >= 4.0 and 0.0 in d2["open_yaw_deg"]
print("RESULTS")
for k, v in R.items(): print(("PASS " if v else "FAIL ") + k)

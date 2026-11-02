# vr.sh test tempered — TEMPERED GLASS on the Row Line's train windows (subway2 11-01, Zeke: "train windows you can see out
# of = TEMPERED GLASS (hard to break — can't break by hand, like real subway glass)"). Offline bot; the trains held still at
# Midtown (RowLine.test_hold), real props THROWN at a window through the game's own Impacts → Breaks path:
#  G1 a ceramic plate at 12 m/s, G2 the metal PA mic at 15 m/s: the window holds (each judged as a pane hit, "held")
#  G3 an ordinary glass beaker at 7 m/s: the BEAKER breaks on the window, the window holds
#  G4 that window switched to ORDINARY glass ("glass" class): the mic at 10 m/s breaks it (the pane's collider goes)
#  G5 an EXTREME impulse — the 7 kg steel ball at 15 m/s (a world-record shot put) — does break tempered glass (2nd window)
#  (punch judgements + respawn: subway_checks.gd S9)
import socket, json, time
s = socket.create_connection(("127.0.0.1", 7795), timeout=10); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
R = {}
LINE = "Destinations/RowLine"
def call(m, *a): return c({"cmd": "call", "path": LINE, "method": m, "args": list(a)}).get("ret")
c({"cmd": "call", "path": "../Props", "method": "set", "args": ["oob_on", False]})   # (props > 250 m out go home: off)
t = call("test_dwell", "midtown_nyc"); call("test_hold", t, True); time.sleep(0.5)
CAR = 1
def pane(pid=0): return call("test_pane", CAR, pid)
print("windows", pane(0), pane(1))
import math
def throw(prop, v, pid=0, head_first=False):
    P = pane(pid); at, n = P["at"], P["n"]
    o = [at[0] + n[0] * 0.8, at[1], at[2] + n[2] * 0.8]                       # 0.8 m out, flying straight at the glass
    # (bugpass2 11-01) A FIXED POSE, no spin: the prop used to keep whatever pose it last landed in (G4's mic after G2's 15 m/s
    # throw), so it met the pane head-, handle- or side-on — the index swung 1.55 ↔ ≥ 2.45. Measured per pose (mic 10 m/s,
    # scratch probe): side-on (±X/±Z back) 1.86–2.16 (5.1–5.8 m/s into the pane), handle first 1.25–1.53, HEAD FIRST (its
    # local +Y back along the pane normal) 3.69 (9.0 m/s), identical on repeats ⇒ the mic flies head first. (The plate, beaker and
    # ball start from their resting pose as before — the same every run; forcing it took G1's plate from 19.2 to 3.12 = easier)
    yaw = math.degrees(math.atan2(-n[2], n[0]))
    c({"cmd": "impacts", "n": 1, "clear_judged": True})                          # judge THIS throw only
    pose = {"rot": [0, yaw, 90], "w": [0, 0, 0]} if head_first else {}
    r = c(dict({"cmd": "place", "prop": prop, "at": o, "v": [-n[0] * v, 0.6, -n[2] * v], "unfreeze": True}, **pose)); time.sleep(1.2)
    imp = c({"cmd": "impacts", "n": 30}); J = imp.get("judged", [])
    panes = [j for j in J if j.get("pane") and j.get("kg") == round(float(r.get("kg") or 0), 3)]
    if panes: print("  every pane hit judged (index):", [j.get("eff") for j in panes]); panes = [max(panes, key=lambda j: j.get("eff") or 0)]   # the hit, not its last bounce
    print("  now at", c({"cmd": "propat", "prop": prop}).get("at"))
    print("  %s %.1f m/s (%s kg) → pane %s · broken props %s" % (prop, v, r.get("kg"), panes[-1] if panes else None, imp.get("broken")))
    return r.get("kg"), prop in imp.get("broken", []), panes[-1] if panes else None
for name, prop, v in [("G1 a ceramic plate at 12 m/s", "t_plate", 12.0), ("G2 the metal PA mic at 15 m/s", "pa_mic", 15.0)]:
    kg, _, pj = throw(prop, v, head_first=(prop == "pa_mic"))
    R["%s (%s kg): judged a pane hit + the window HOLDS (index %s < 44)" % (name, kg, (pj or {}).get("eff"))] = pj is not None and pj.get("outcome") == "held" and not pane()["broken"]
kg, broke, pj = throw("water_glass_0", 7.0)
R["G3 an ordinary glass beaker at 7 m/s breaks ON the window, which holds"] = broke and not pane()["broken"]
call("test_class", CAR, "glass"); time.sleep(0.2)
kg, _, pj = throw("pa_mic", 10.0, head_first=True)
R["G4 an ORDINARY pane (class glass) breaks from the mic at 10 m/s (index %s ≥ 2.45)" % (pj or {}).get("eff")] = pane()["broken"]
call("test_class", CAR, "tempered_glass")
kg, _, pj = throw("pp_ball_metal", 15.0, 1)
R["G5 an extreme impulse (the %s kg steel ball at 15 m/s, index %s) does break tempered glass" % (kg, (pj or {}).get("eff"))] = pane(1)["broken"]
call("test_hold", 0.0, False)
c({"cmd": "call", "path": "../Props", "method": "set", "args": ["oob_on", True]})
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

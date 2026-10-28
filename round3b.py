# ROUND 3b (10-24, Zeke's Meshy TTTT + SDFS): 8 cyan wall braziers (flickering, shadowless) · hanging lanterns swing when
# bumped and settle, the hook holds, their glow swings with them · the fountain's basin is real water (wood floats at its
# surface, steel sinks) · a stone bench holds what's put on it at seat height · HEADPHONES: let go at your head → worn,
# they ride your head as you move, grab → off · MIC STAND: the PA mic sits in its clip, lifts off with a real hand, re-docks,
# and rides the stand when the stand is shoved · the DJ CONTROLLER is the decks' look: every button sits on its face, and a
# real button press (PLAY) still plays the deck.
import socket, json, time, math
s = socket.create_connection(("127.0.0.1", 7795), timeout=10); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def RL(): return c({"cmd": "relics"})
def at(p): return c({"cmd": "propat", "prop": p})
def add(a, b, k=1.0): return [a[i] + b[i] * k for i in range(3)]
T = {}
time.sleep(1.0)
D = RL()["decor"]; print("decor:", json.dumps(D)[:700])
T["T1 8 cyan wall braziers, flickering, no shadows"] = D["braziers"] == 8 and D["brazier0"]["light"].startswith("59d") and D["brazier0"]["flicker"] > 0.05 and not D["brazier0"]["shadow"]
T["T2 4 lanterns hang still on their hooks at boot"] = len(D["lanterns"]) == 4 and all(l["hook_drift_m"] < 0.005 and l["swing_deg"] < 2 for l in D["lanterns"])
l0 = at("lantern_0"); c({"cmd": "kick", "prop": "lantern_0", "at": add(l0["at"], [0, -0.45, 0]), "j": [1.5, 0, 0.8]})
sw = []; lights = []
for k in range(30):
    time.sleep(0.1); d = RL()["decor"]["lanterns"][0]; sw.append(d["swing_deg"]); lights.append(d["light_at"])
# (bug pass 3) T5 judges swing AMPLITUDE: the old check compared ONE instantaneous tilt 6 s on with 0.6× the early max — a
# pendulum's tilt sweeps 0 → amplitude every half period, so it passed or failed on phase (BASELINE ratios 0.52–0.70). Measured
# decay: amplitude 30.7° → 22.8° (6 s) → 15.6° (15 s), an e-fold in ~22 s. Settling = the amplitude falls, and keeps falling.
time.sleep(3.0)
def amp(secs):
    t0 = time.time(); a = 0.0
    while time.time() - t0 < secs: a = max(a, RL()["decor"]["lanterns"][0]["swing_deg"]); time.sleep(0.03)
    return a
a1 = amp(2.5); a2 = amp(2.5); d6 = RL()["decor"]["lanterns"][0]
print("lantern swing (deg, 0.1 s):", sw[::3], "→ amplitude 6–8.5 s", round(a1, 1), "8.5–11 s", round(a2, 1), "hook drift", d6["hook_drift_m"])
T["T3 bumped, a lantern SWINGS (> 8°) on its pin"] = max(sw) > 8
T["T4 …its glow swings with it"] = math.dist(lights[0], lights[max(range(len(sw)), key=lambda i: sw[i])]) > 0.05
T["T5 …the hook holds, and it settles (swing AMPLITUDE 6–8.5 s < 0.85× the first 3 s, and still falling after)"] = d6["hook_drift_m"] < 0.01 and a1 < max(sw) * 0.85 and a2 < a1
# fountain basin: wood floats, steel sinks
F = c({"cmd": "nodexf", "path": "TempleDecor/Fountain"}); fo = F["o"]; wy = D["fountain"]["water_y"]
c({"cmd": "place", "prop": "float_wood_block", "at": [fo[0] + 0.75, wy + 0.4, fo[2]]})
c({"cmd": "place", "prop": "float_steel_ball", "at": [fo[0] - 0.75, wy + 0.4, fo[2]]})
time.sleep(4.0)
wb = at("float_wood_block"); st = at("float_steel_ball")
print("fountain water y", wy, "| wood block y", wb["at"][1], "| steel ball y", st["at"][1])
T["T6 the fountain basin is WATER: a wood block floats at its surface"] = abs(wb["at"][1] - wy) < 0.08
T["T7 …a steel ball sinks to the basin floor"] = st["at"][1] < wy - 0.15
# bench: something set on it rests at seat height
B = c({"cmd": "nodexf", "path": "TempleDecor/Bench0"})
c({"cmd": "place", "prop": "pp_ball_foam", "at": add(B["o"], [0, 0.9, 0])}); time.sleep(2.0)
fb = at("pp_ball_foam"); print("ball on the bench at y", fb["at"][1], "(seat 0.46 + r 0.15)")
T["T8 a stone bench is solid at seat height (0.46 m)"] = abs(fb["at"][1] - (B["o"][1] + 0.46 + 0.15)) < 0.05
# HEADPHONES — wear them (let go at my head), walk, take them off
me = c({"cmd": "state"})["me"]
c({"cmd": "place", "prop": "pa_headphones", "at": add(me, [0.05, 0, 0.05])})
c({"cmd": "call", "prop": "pa_headphones", "method": "_maybe_wear"}); time.sleep(0.3)
w1 = c({"cmd": "call", "prop": "pa_headphones", "method": "get", "args": ["worn"]})["ret"]
c({"cmd": "warp", "to": add(me, [1.5, 0, 1.0])}); time.sleep(0.6)
me2 = c({"cmd": "state"})["me"]; h2 = at("pa_headphones")["at"]
print("headphones worn", w1, "| head", me2, "phones", h2, "gap", round(math.dist(me2, h2), 3))
T["H1 headphones let go at my head → WORN"] = w1 is True
T["H2 …and they ride my head when I move"] = math.dist(me2, h2) < 0.12
c({"cmd": "grab", "side": "R", "prop": "pa_headphones"}); time.sleep(1.5)
w2 = c({"cmd": "call", "prop": "pa_headphones", "method": "get", "args": ["worn"]})["ret"]
c({"cmd": "release", "side": "R"}); time.sleep(0.5)
T["H3 grab them → off my head"] = w2 is False
# MIC STAND
m0 = at("pa_mic"); s0 = at("pa_mic_stand"); time.sleep(1.0); m1 = at("pa_mic"); s1 = at("pa_mic_stand")
dk = c({"cmd": "call", "prop": "pa_mic", "method": "get", "args": ["docked"]})["ret"]
print("mic", m1["at"], "docked", dk, "| stand up", s1["up"], "moving", s1["v"])
T["M1 the PA mic sits in the stand's clip (docked), the stand stands still"] = dk is True and s1["up"][1] > 0.99 and s1["v"] < 0.02 and math.dist(m0["at"], m1["at"]) < 0.005
c({"cmd": "events"})
c({"cmd": "holdtest", "prop": "pa_mic", "grip": m1["at"], "path": [add(m1["at"], [0.0, 0.25, 0.3]) + [0.6]], "throw": [0, 0, 0]})
time.sleep(1.0)
dk2 = c({"cmd": "call", "prop": "pa_mic", "method": "get", "args": ["docked"]})["ret"]; s2 = at("pa_mic_stand")
T["M2 a real hand lifts the mic off the stand (the stand stays up)"] = dk2 is False and s2["up"][1] > 0.98
time.sleep(1.5)
yaw = math.degrees(math.atan2(-m1["side"][2], m1["side"][0]))           # held the way it sat in the clip
c({"cmd": "place", "prop": "pa_mic", "at": add(m1["at"], [0, 0.05, 0]), "rot": [0, yaw, 0]}); time.sleep(1.0)
dk3 = c({"cmd": "call", "prop": "pa_mic", "method": "get", "args": ["docked"]})["ret"]; m3 = at("pa_mic")
print("mic put back: docked", dk3, "at", m3["at"])
T["M3 put back at the clip it re-docks"] = dk3 is True and math.dist(m3["at"], m1["at"]) < 0.02
c({"cmd": "kick", "prop": "pa_mic_stand", "at": add(s1["at"], [0, 0.05, 0]), "j": [0, 0, 8]}); time.sleep(2.0)
s4 = at("pa_mic_stand"); m4 = at("pa_mic")
moved = math.dist(s4["at"], s1["at"]); rel = math.dist([m4["at"][i] - s4["at"][i] for i in range(3)], [m1["at"][i] - s1["at"][i] for i in range(3)])
print("stand shoved", round(moved, 3), "mic kept its place on it (offset change)", round(rel, 3))
T["M4 shove the heavy stand: it slides, the mic rides along in its clip"] = moved > 0.05 and rel < 0.03
# DJ CONTROLLER (the stage)
print(c({"cmd": "action", "name": "stage_on"})); time.sleep(2.0)
lay = c({"cmd": "dj", "op": "decks", "layout": True})
print("decks layout:", lay)
ly = lay.get("layout", {})
T["D1 the decks wear Zeke's controller: all 18 buttons sit ON its face"] = ly.get("buttons") == 18 and ly.get("buttons_over_controller") == 18 and all(-0.005 < p < 0.03 for p in ly.get("cap_proud_m", [1]))
pr = c({"cmd": "dj", "op": "decks", "press": "▶|", "n": 0}); time.sleep(0.6)
pr = c({"cmd": "dj", "op": "decks", "press": "PLAY", "n": 0}); time.sleep(1.0)
st = c({"cmd": "dj", "op": "decks", "deck": 0, "do": ""})
print("after pressing ▶| then PLAY on deck A:", st["decks"]["decks"][0])
T["D2 pressing the controller's PLAY button plays deck A"] = st["decks"]["decks"][0]["playing"]
c({"cmd": "dj", "op": "decks", "press": "PLAY", "n": 0}); time.sleep(0.5)
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k, v in T.items()]

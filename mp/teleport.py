"""mp/teleport.py — THE TELEPORT HUB + REAL CITIES (10-31, Zeke: "a room near the temple → teleport to the middle of each
city and back"; destinations.gd). Local MP world (server :7801, me :7795, Tester :7796). The server decides every hop.
  TP1 off a pad: asking to go to Midtown from the spawn is REFUSED — I don't move (the server's copy of me isn't on a pad)
  TP2 on the hub's Midtown pad: I land in Midtown's slot (x 0 ± 500, z −2000 ± 500), standing on the ground (eye 0.4–3 m)
      ≤ 6 m from the city's own return pad; the server logged "ok"
  TP3 Tester sees me there (their copy of me is in the slot too — the long hop snaps, no 2 km glide)
  TP4 Tester follows: lands ≥ 1.2 m from me (an arrival spot nobody stands on — never on top of someone)
  TP5 cooldown: a second hop within 3 s is refused (I stay in Midtown)
  TP6 the wrong pad: standing on Midtown's return pad but asking for Chicago is refused
  TP7 home: from Midtown's pad back to the hub (≤ 6 m from the hub, near the temple)
  TP8 the server built Midtown once at start (ok, < 5 s) and the clients only on the hop (me + Tester logs)
  TP9 (cities4) THE ROW LINE: Tester steps into Midtown's street LIFT kiosk (subway.gd, at the real 42 St–Bryant Park
      entrance) → lands DOWN on the platform (eye 0.4–3 m over the platform top at −8.0, ≤ 25 m from its arrival spot)
  TP10 from the platform's hub pad → back at the hub (≤ 6 m from its arrival pad)
"""
import json, math, re, time
B = "/tmp/iris_phys/mp"
exec(open(B + "/m.py").read().split("me=Bot(7795)")[0])
me = Bot(7795); t = Bot(7796); W = time.sleep; D = math.dist; R = {}
HUB = (-36.0, 0.0, -34.0); FACE = math.atan2(36.0, 34.0)
def hub_pad(i, n=6):        # (destinations.gd hub_dests: Lumen, Midtown, Dubai, Tokyo, Chicago, the NJ interstate)
    a = FACE + math.pi + ((i / (n - 1)) - 0.5) * math.pi * 0.9
    return [HUB[0] + math.sin(a) * 4.6, 1.5, HUB[2] + math.cos(a) * 4.6]
HUB_ARRIVE = [HUB[0] + math.sin(FACE) * 4.0, 0, HUB[2] + math.cos(FACE) * 4.0]
def goto(b, p, speed=9, tol=0.5, secs=40):
    b.c({"cmd": "move", "to": p, "speed": speed}); t0 = time.time()
    while time.time() - t0 < secs:
        if D(b.st()["me"], p) < tol: W(0.6); return True
        W(0.3)
    print("goto: didn't reach", p, "at", b.st()["me"]); return False
def in_midtown(p): return abs(p[0]) < 500 and abs(p[2] + 2000) < 500
def log(name): return open(B + "/" + name).read()
def city_pad(name):
    m = re.findall(r"\[dest\] built midtown_nyc in (\d+) ms .* pad (\[[^\]]*\])", log(name))
    return (int(m[-1][0]), json.loads(m[-1][1])) if m else (None, None)

# TP1
p0 = me.st()["me"]; me.c({"cmd": "action", "name": "tp:midtown_nyc"}); W(3); p1 = me.st()["me"]
R["TP1 off a pad: refused, I didn't move (%.2f m)" % D(p0, p1)] = D(p0, p1) < 1.0 and re.search(r"-> midtown_nyc: step onto", log("srv.log")) is not None
# TP2
goto(me, hub_pad(1)); me.c({"cmd": "action", "name": "tp:midtown_nyc"}); W(4); a = me.st()["me"]
ms, pad = city_pad("me.log"); print("me at", a, "midtown pad", pad, "client build", ms, "ms")
R["TP2 on the Midtown pad → in Midtown's slot, on the ground, ≤ 6 m from its pad (%s)" % a] = in_midtown(a) and 0.4 < a[1] < 3.0 and pad is not None and D([a[0], 0, a[2]], [pad[0], 0, pad[2]]) < 6.0 \
    and re.search(r"teleport \d+ -> midtown_nyc: ok", log("srv.log")) is not None
W(1.5)
seen = [p for p in t.st()["people"] if "Iris" in str(p.get("name", ""))]
print("tester sees", seen)
R["TP3 Tester sees me in Midtown"] = bool(seen) and in_midtown(seen[0].get("at", seen[0].get("head", [0, 0, 0])))
# TP4
goto(t, hub_pad(1)); t.c({"cmd": "action", "name": "tp:midtown_nyc"}); W(4); b = t.st()["me"]; a = me.st()["me"]
R["TP4 Tester follows: lands in Midtown ≥ 1.2 m from me (%.2f m)" % D(a, b)] = in_midtown(b) and D([a[0], 0, a[2]], [b[0], 0, b[2]]) >= 1.2
# TP5 (my last hop was ≥ 3 s ago by now: hop Tester-style — ask twice)
goto(me, [pad[0], 1.5, pad[2]], 4); me.c({"cmd": "action", "name": "tp:hub"}); W(0.4)
me.c({"cmd": "action", "name": "tp:hub"}); W(3); h = me.st()["me"]
cool = len(re.findall(r"teleport \d+ -> hub: teleport is cooling down", log("srv.log")))
# (the first went: I'm at the hub; the second was refused by the cooldown)
R["TP5 a second hop inside 3 s is refused (cooldown lines %d)" % cool] = cool >= 1
R["TP7 home: back at the hub (%.2f m from its arrival pad)" % D([h[0], 0, h[2]], HUB_ARRIVE)] = D([h[0], 0, h[2]], HUB_ARRIVE) < 6.0
# TP6 Tester on Midtown's pad asks for Chicago
goto(t, [pad[0], 1.5, pad[2]], 4); W(3.5); b0 = t.st()["me"]; t.c({"cmd": "action", "name": "tp:loop_chicago"}); W(3); b1 = t.st()["me"]
R["TP6 the wrong pad (Midtown's) for Chicago: refused (moved %.2f m)" % D(b0, b1)] = D(b0, b1) < 1.0 and re.search(r"-> loop_chicago: step onto", log("srv.log")) is not None
# TP8
sm = re.findall(r"\[dest\] built midtown_nyc in (\d+) ms", log("srv.log")); tm, _ = city_pad("tester.log")
print("server build", sm, "me", ms, "tester", tm)
R["TP8 server built Midtown once at start (%s ms); clients on the hop (me %s, Tester %s ms)" % (sm, ms, tm)] = len(sm) == 1 and int(sm[0]) < 5000 and ms is not None and tm is not None
# TP9 / TP10 (cities4): the subway — Midtown's street lift down to the platform, the platform's hub pad home
LIFT = [-54.98, 1.66, -2107.94]; ARRIVE = [-108.83, -8.0, -2078.63]; PLAT_HUB = [-92.33, -6.5, -2108.36]   # (subway2: spots + pads on the half away from the stair)
W(3.5); goto(t, LIFT, speed=12, secs=60); t.c({"cmd": "action", "name": "tp:sub_midtown_nyc"}); W(5); s9 = t.st()["me"]
R["TP9 Midtown's street lift → down on the platform (%s)" % s9] = -7.6 < s9[1] < -5.0 and D([s9[0], 0, s9[2]], [ARRIVE[0], 0, ARRIVE[2]]) < 25.0
W(3.5); goto(t, PLAT_HUB, speed=6, secs=40); t.c({"cmd": "action", "name": "tp:hub"}); W(5); s10 = t.st()["me"]
R["TP10 the platform's hub pad → home at the hub (%.2f m)" % D([s10[0], 0, s10[2]], HUB_ARRIVE)] = D([s10[0], 0, s10[2]], HUB_ARRIVE) < 6.0
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

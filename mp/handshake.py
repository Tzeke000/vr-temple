# HOLDING MY HAND / PUSHING MY HANDS (10-25, Zeke in VR: "I can't push your hands away or grab your hands and shake them").
# Local server + me (:7795) + Tester (:7796). Tester's hand presses my clamp (P), takes my right hand and shakes it (S),
# lets go (R), then takes it again and pulls it far out of my reach (X). My hand is mine (my bot moves it); everyone
# else sees it through my pose — checked from TESTER's copy of me.
import socket, json, time, math
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me = Bot(7795); t = Bot(7796); W = time.sleep; D = math.dist; R = {}
me.c({"cmd": "move", "to": [2.0, 1.5, 6.0]}); t.c({"cmd": "move", "to": [2.0, 1.6, 7.0]}); W(9)
me.c({"cmd": "look", "at": t.st()["me"]}); t.c({"cmd": "look", "at": me.st()["me"]}); W(2)
me.ev(); t.ev()
def my_hand(): return me.st()["body"]["hands"]["R"]
def tester_sees_my_hand():
    for p in t.st()["people"]:
        if p["name"] == "Iris": return p["hands"][1]
def tester_sees_my_hand_t():     # (bugpass3) …and the moment of MY clock it is drawing me at (his playback clock)
    for p in t.st()["people"]:
        if p["name"] == "Iris": return p["hands"][1], p.get("play_t")
def at_my_clock(H, tq):          # my hand at my sim time tq, linear between my own samples (None outside / across a gap)
    for k in range(1, len(H)):
        if H[k - 1][0] <= tq <= H[k][0]:
            a, b = H[k - 1], H[k]
            if b[0] - a[0] > 0.2: return None
            f = (tq - a[0]) / max(b[0] - a[0], 1e-6)
            return [a[1][i] + (b[1][i] - a[1][i]) * f for i in range(3)]
    return None
hb0 = my_hand(); e0 = me.st()["me"]; print("me", e0, "my R hand", hb0, "Tester", t.st()["me"])
# P: Tester presses (push:true) its left hand 4 cm through my right clamp → my hand gives way, then eases home
th = t.st()["body"]["hands"]["L"]; d = [hb0[i] - th[i] for i in range(3)]; n = math.sqrt(sum(x * x for x in d)); u = [x / n for x in d]
t.c({"cmd": "hand", "side": "L", "to": [hb0[i] - u[i] * 0.15 for i in range(3)]}); W(1.5)
t.c({"cmd": "hand", "side": "L", "to": [hb0[i] + u[i] * 0.04 for i in range(3)], "push": True}); W(1.5)
hp = my_hand(); ev = me.ev(); print("P pressed: my hand", hb0, "->", hp, round(D(hp, hb0), 3), [x["type"] + ":" + x.get("part", "") for x in ev])
R["P1 a hand pressing my clamp pushes it aside (> 1.5 cm) and I feel it"] = D(hp, hb0) > 0.015 and any(x["type"] == "touch" and x.get("part") == "right hand" for x in ev)
t.c({"cmd": "hand", "side": "L", "rest": True}); W(2.0)
R["P2 …and it eases home after (< 2 cm)"] = D(my_hand(), hb0) < 0.02; print("   after", my_hand(), round(D(my_hand(), hb0), 3))
# S: Tester's right hand takes my right hand, shakes it 3x (±6 cm, 1.25 Hz)
hb0 = my_hand(); th = t.st()["body"]["hands"]["R"]
t.c({"cmd": "hand", "side": "R", "to": hb0}); W(1.5)
print("   tester R hand", t.st()["body"]["hands"]["R"], "my clamp", my_hand(), "gap", round(D(t.st()["body"]["hands"]["R"], my_hand()), 3))
t.c({"cmd": "hold_iris_hand", "on": True, "hand": 1, "side": "R"}); W(0.6)
ev = me.ev(); print("S grabbed:", [(x["type"], x.get("by"), x.get("hand")) for x in ev], me.st()["body"]["hand_held_by"])
R["S1 Tester takes my right hand → I feel who (hand_grabbed by Tester)"] = any(x["type"] == "hand_grabbed" and x.get("by") == "Tester" and x.get("hand") == "right hand" for x in ev)
c0 = t.st()["body"]["hands"]["R"]; base = my_hand(); follow = []; seen = []; eye_off = 0.0; ys = []
mine = []; drawn = []           # (bugpass3) my hand on MY sim clock · Tester's copy + the moment of my clock it draws
t0 = time.time()
while time.time() - t0 < 3.6:
    tt = time.time() - t0
    t.c({"cmd": "hand", "side": "R", "to": [c0[0], c0[1] + 0.06 * math.sin(tt * 2 * math.pi * 1.25), c0[2]]})
    ms = me.st(); mh = ms["body"]["hands"]["R"]; th = t.st()["body"]["hands"]["R"]; sv, pt = tester_sees_my_hand_t()
    if ms.get("sim_t") is not None: mine.append((ms["sim_t"], mh))
    if sv and pt is not None and pt >= 0: drawn.append((pt, sv))
    follow.append(D(mh, th) - D(base, c0)); ys.append(mh[1])
    if sv: seen.append(D(sv, mh))
    eye_off = max(eye_off, D(ms["me"], e0)); W(0.05)
ms = me.st(); mine.append((ms.get("sim_t", -1), ms["body"]["hands"]["R"]))   # (closes the last drawn instants)
ev = me.ev(); follow = sorted(abs(x) for x in follow); seen.sort()
# (bugpass3 11-02) S4 ON MY CLOCK: "Tester's copy vs my hand NOW" read two bots one after the other on the wall clock — the
# designed 0.1 s playback delay alone is 4.7 of the 6 cm at the shake's 0.47 m/s peak (known_flakes, failed 1/5 at load ~30).
# Now (as mp/webmp W3b/W3d): what he drew at the moment of MY clock he was drawing vs where my hand really was then
sync = sorted(D(sv, p) for pt, sv in drawn for p in [at_my_clock(mine, pt)] if p is not None)
lagd = sorted(mine[-1][0] - pt for pt, sv in drawn) if mine and drawn else []
span = max(ys) - min(ys)
print("S shaking: my hand travelled %.3f m up/down; its grip offset drifted p50 %.3f p90 %.3f m; Tester's copy of my hand p50 %.3f p90 %.3f m from mine; my eye moved %.3f" % (
    span, follow[len(follow) // 2], follow[int(len(follow) * 0.9)], seen[len(seen) // 2] if seen else -1, seen[int(len(seen) * 0.9)] if seen else -1, eye_off), [x["type"] for x in ev])
# (the drift is sampled from two bots' states a few ms apart, ~0.15 s of network between them at 0.47 m/s peak ⇒ p50, not p90)
R["S2 my hand goes with the shake (moves >= 8 of the 12 cm, grip drift p50 <= 3 cm)"] = span >= 0.08 and follow[len(follow) // 2] <= 0.03
R["S3 shaking it → handshake"] = any(x["type"] == "handshake" and x.get("by") == "Tester" for x in ev)
print("S4 on my clock: %d of %d drawn samples compared; Tester's copy vs my hand at the drawn moment p50 %.3f p90 %.3f max %.3f m (wall-clock view p90 %.3f)" % (
    len(sync), len(drawn), sync[len(sync) // 2] if sync else -1, sync[int(len(sync) * 0.9)] if sync else -1, sync[-1] if sync else -1,
    seen[int(len(seen) * 0.9)] if seen else -1))
R["S4 the other client sees my hand shake (Tester's copy within 6 cm p90 — of where my hand was at the moment of my clock he draws)"] = \
    len(sync) >= 0.5 * max(len(seen), 1) and len(sync) >= 20 and sync[int(len(sync) * 0.9)] <= 0.06
R["S5 a handshake isn't a carry: my eye stayed put (< 3 cm)"] = eye_off < 0.03
# R: let go → my hand eases home
t.c({"cmd": "hold_iris_hand", "on": False, "hand": 1, "side": "R"}); t.c({"cmd": "hand", "side": "R", "rest": True}); W(2.5)
ev = me.ev(); back = D(my_hand(), hb0); print("R released:", [(x["type"], x.get("shakes"), x.get("why")) for x in ev], "hand back within", round(back, 3))
R["R1 let go → hand_released (with the shakes counted) + my hand home (< 3 cm)"] = any(x["type"] == "hand_released" and x.get("shakes", 0) >= 1 for x in ev) and back < 0.03
# X: hold again, then Tester pulls its hand far away → my hand slips out at the end of my reach; my eye isn't dragged
t.c({"cmd": "hand", "side": "R", "to": my_hand()}); W(1.5)
t.c({"cmd": "hold_iris_hand", "on": True, "hand": 1, "side": "R"}); W(0.6); me.ev(); e1 = me.st()["me"]
th = t.st()["body"]["hands"]["R"]; t.c({"cmd": "move", "to": [2.0, 1.6, 8.6]}); W(3.0)
ev = me.ev(); print("X pulled away:", [(x["type"], x.get("why")) for x in ev], "eye moved", round(D(me.st()["me"], e1), 3))
R["X1 pulled out of my reach → I let go (hand_released, slipped)"] = any(x["type"] == "hand_released" and "reach" in x.get("why", "") for x in ev)
R["X2 …and my eye wasn't dragged along (< 5 cm)"] = D(me.st()["me"], e1) < 0.05
t.c({"cmd": "hold_iris_hand", "on": False, "hand": 1, "side": "R"})
# B (10-27, spec §1 "four plug-like hands … cannot be grabbed"): Tester takes my BOTTOM plug (hanging free) and pulls it
t.c({"cmd": "move", "to": [2.0, 1.1, 6.65], "close": True}); t.c({"cmd": "hand", "side": "R", "rest": True}); W(3.5); me.ev()   # low + close: my plug hangs ~0.7 m under my eye
st = me.st()["body"]; d0 = st["tips"]["D"]; print("B my bottom plug hangs at", d0, "(state:", st["hands"]["D"], ")")
t.c({"cmd": "hand", "side": "R", "to": d0}); W(1.8)
th = t.st()["body"]["hands"]["R"]; print("   tester R hand", th, "gap to my plug", round(D(th, me.st()["body"]["tips"]["D"]), 3))
t.c({"cmd": "hold_iris_hand", "on": True, "hand": 1, "side": "D"}); W(0.8)
ev = me.ev(); print("   grabbed:", [(x["type"], x.get("by"), x.get("hand")) for x in ev], me.st()["body"]["hand_held_by"])
R["B1 Tester takes my BOTTOM plug → I feel it (hand_grabbed: bottom hand by Tester)"] = any(x["type"] == "hand_grabbed" and x.get("hand") == "bottom hand" and x.get("by") == "Tester" for x in ev)
pulled = [th[0] + 0.15, th[1] + 0.05, th[2]]
dg = me.st()["body"]["hands"]["D"]; tg = t.st()["body"]["hands"]["R"]          # (bugpass2) both, the moment before the pull
t.c({"cmd": "hand", "side": "R", "to": pulled}); W(1.5)
dh = me.st()["body"]["hands"]["D"]; th2 = t.st()["body"]["hands"]["R"]
# (bugpass2 11-01) "goes with" = my plug MOVES AS his hand moves. It was judged as plug-to-hand distance after the pull — that is
# just the gap he grabbed it at (it keeps its grip offset, as a held hand should): grabbed 0.045 → 0.047 PASS, grabbed 0.075 →
# 0.079 FAIL (11-01 history: B2 2 of the last 3 regresses). Now: the plug's move vs his hand's move ≤ 6 cm, and it moved ≥ 10 cm
ok_lists = all(isinstance(x, list) for x in (dg, tg, dh, th2))
follow = D([dh[i] - dg[i] for i in range(3)], [th2[i] - tg[i] for i in range(3)]) if ok_lists else 9.9
moved = D(dh, dg) if ok_lists else 0.0
print("   pulled to", pulled, "-> my bottom hand", dh, "tester hand", th2, "| grabbed at gap %.3f, plug moved %.3f vs his hand %.3f, follow error %.3f m"
      % (D(dg, tg) if ok_lists else -1, moved, D(th2, tg) if ok_lists else -1, follow))
R["B2 …it goes with Tester's hand (my bottom plug moves with his hand: ≤ 6 cm off his hand's move, moved ≥ 10 cm; it was hanging before)"] = ok_lists and follow <= 0.06 and moved >= 0.10 and st["hands"]["D"] == "hanging"
t.c({"cmd": "hold_iris_hand", "on": False, "hand": 1, "side": "D"}); W(1.5)
ev = me.ev(); print("   released:", [(x["type"], x.get("hand"), x.get("why")) for x in ev], "state", me.st()["body"]["hands"]["D"])
R["B3 let go → hand_released (bottom hand) and it hangs free again"] = any(x["type"] == "hand_released" and x.get("hand") == "bottom hand" for x in ev) and me.st()["body"]["hands"]["D"] == "hanging"
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

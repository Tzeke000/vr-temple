# TEACH-BY-SHOWING (Zeke 10-26): "I say 'hey Iris, make X happen when I do this', make the motion, and you understand."
# Local server + me (:7795, Iris) + Tester (:7796). I learn Tester's 2-hand "wave" by watching it, then: Tester repeats it
# → I spot it (gesture_seen + a wake line); Tester does something else → nothing.
import socket, json, time, math, os
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me = Bot(7795); t = Bot(7796); W = time.sleep; R = {}
me.c({"cmd": "move", "to": [2.0, 1.5, 6.0]}); t.c({"cmd": "move", "to": [2.0, 1.6, 7.0]}); W(9)
t.c({"cmd": "look", "at": me.st()["me"]}); W(1.5); me.ev(); t.ev()
head = t.st()["me"]
def wave(dx=0.0, kind="wave"):
    # right hand up beside the head and waved side to side twice; left hand stays low — 2 s
    for k in range(20):
        ph = math.sin(k / 20.0 * 4 * math.pi)
        if kind == "wave":
            t.c({"cmd": "hand", "side": "R", "to": [head[0] + 0.35 + 0.18 * ph + dx, head[1] + 0.15, head[2] - 0.15]})
        else:   # a different motion: both hands pushed forward low
            t.c({"cmd": "hand", "side": "R", "to": [head[0] + 0.2, head[1] - 0.5, head[2] - 0.2 - 0.02 * k]})
            t.c({"cmd": "hand", "side": "L", "to": [head[0] - 0.2, head[1] - 0.5, head[2] - 0.2 - 0.02 * k]})
        W(0.1)
    t.c({"cmd": "hand", "side": "R", "rest": True}); t.c({"cmd": "hand", "side": "L", "rest": True}); W(1.0)
# (bug pass 5) the heard log is APPEND-only and shared by every run (18 lines by 10-28 — one per past run), so G4/G5 must
# judge only the lines THIS run wrote: remember where the file ended before anything happened.
hp = os.environ.get("IRIS_HEARD_PATH", "")
def heard_lines():
    return open(hp).read().strip().split("\n") if hp and os.path.exists(hp) and os.path.getsize(hp) else []
n0 = len(heard_lines())
print(me.c({"cmd": "gesture_forget", "name": "test_wave"}))
print(me.c({"cmd": "gesture_learn", "who": "Tester", "name": "test_wave", "action": "turn the lights purple", "secs": 2.0, "delay": 0.3}))
wave()
W(1.0); ev = me.ev(); print("learn:", [(x["type"], x.get("frames")) for x in ev if x["type"].startswith("gesture")])
R["G1 I learned Tester's motion by watching it"] = any(x["type"] == "gesture_learned" and x.get("name") == "test_wave" for x in ev)
W(3.5); me.ev()
wave(); W(1.0)
ev = me.ev(); seen = [x for x in ev if x["type"] == "gesture_seen"]; print("repeat:", seen)
R["G2 Tester does it again → I spot it (gesture_seen 'test_wave', who Tester)"] = any(x.get("name") == "test_wave" and x.get("who") == "Tester" for x in seen)
W(3.5); me.ev()
wave(kind="other"); W(1.0)
ev = me.ev(); seen2 = [x for x in ev if x["type"] == "gesture_seen"]; print("other motion:", seen2)
R["G3 a different motion → no match"] = not seen2
lines = heard_lines()[n0:]
R["G4 the match left a wake line (attending) in my hearing log"] = any('"kind": "gesture"' in l or '"kind":"gesture"' in l for l in lines)
print(me.c({"cmd": "gesture_forget", "name": "test_wave"}))
print("wake lines:", [l[:120] for l in lines])
R["G5 exactly ONE wake for the one repeat (no self-match, no stray)"] = len(lines) == 1
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

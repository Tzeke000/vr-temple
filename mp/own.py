# (audit L1, 10-31) GRIEF GUARDS. Local server + me (Iris, admin) + Tester (guest). Build pieces belong to whoever made
# them (a guest can't edit/delete/glue someone else's, can copy it; a host can do anything); a host taking the decks
# takes them over (a guest can't); the server refuses a prop grab from across the temple (> 6 m), allows it up close.
import socket, json, time, math, re
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me = Bot(7795); t = Bot(7796); W = time.sleep; R = {}
SRV = "/tmp/iris_phys/mp/srv.log"
def srv(): return open(SRV, errors="replace").read()
def ids():
    return {m.group(2): int(m.group(1)) for m in re.finditer(r"welcome (\d+) = (\w+) ", srv())}
def builds(b=me): return {x["id"]: x for x in b.st()["builds_near"]}
me.c({"cmd": "move", "to": [-6.9, 1.4, 6.6]}); t.c({"cmd": "move", "to": [2.0, 1.6, 7.0]}); W(9)
# ---- props: far grab refused, near grab allowed
p1 = next(p for p in me.st()["props_near"] if p["id"] == "p1")
dist = math.dist(t.st()["me"], p1["at"]); s0 = len(srv())
print("P Tester is %.1f m from p1 (owner %s)" % (dist, p1["held_by_peer"]))
t.c({"cmd": "raw_own", "prop": "p1"}); W(1.5)
o_far = next(p for p in me.st()["props_near"] if p["id"] == "p1")["held_by_peer"]
R["P1 a grab from %.0f m away is refused by the server (p1 stays the server's)" % dist] = dist > 6.5 and o_far == 1 and "refused p1" in srv()[s0:]
t.c({"cmd": "move", "to": [-6.45, 1.3, 6.95]}); W(7)
print("   Tester now %.1f m from p1" % math.dist(t.st()["me"], p1["at"]))
t.c({"cmd": "raw_own", "prop": "p1"}); W(1.5)
o_near = next(p for p in me.st()["props_near"] if p["id"] == "p1")["held_by_peer"]
R["P2 …the same grab from arm's length is allowed (p1 now Tester's)"] = o_near == ids().get("Tester") and srv()[s0:].count("refused p1") == 1
print("   owner far %s, near %s (Tester = %s)" % (o_far, o_near, ids().get("Tester")))
t.c({"cmd": "raw_own", "prop": "p1", "drop": True})
# ---- builds
b0 = set(builds()); me.c({"cmd": "build", "op": "spawn", "data": {"kind": "box", "at": [-6.2, 1.2, 5.9]}}); W(1.5)
mine = [i for i in builds() if i not in b0][0]; s1 = len(srv())
print("B Iris made", mine, builds()[mine]["by"])
t.c({"cmd": "build", "op": "edit", "data": {"id": mine, "fixed": True}}); W(0.8)
t.c({"cmd": "build", "op": "delete", "data": {"id": mine}}); W(1.2)
bb = builds(t)
R["B1 a guest can't edit (fix) or delete someone else's piece (it's still there, unfixed)"] = mine in bb and not bb[mine]["fixed"] and srv()[s1:].count("[build] refused") >= 2
b1 = set(bb); t.c({"cmd": "build", "op": "copy", "data": {"id": mine}}); W(1.2)
cp = [i for i in builds(t) if i not in b1]
R["B2 …but can copy it (the copy is the guest's)"] = len(cp) == 1 and builds(t)[cp[0]]["by"] == "Tester"
n0 = len(builds(t)); t.c({"cmd": "build", "op": "glue", "data": {"a": cp[0], "b": mine}}); W(1.2)
R["B3 …and can't glue someone else's piece onto theirs"] = mine in builds(t) and len(builds(t)) == n0
t.c({"cmd": "build", "op": "edit", "data": {"id": cp[0], "fixed": True}}); W(1.0)
R["B4 a guest CAN change their own piece"] = builds(t)[cp[0]]["fixed"] is True
me.c({"cmd": "build", "op": "delete", "data": {"id": cp[0]}}); W(1.2)
R["B5 a host can delete anyone's piece"] = cp[0] not in builds(me)
me.c({"cmd": "build", "op": "delete", "data": {"id": mine}}); W(1.0)
# ---- DJ: a host takes over a guest's decks; a guest can't take over a host's
s2 = len(srv())
t.c({"cmd": "dj", "op": "play", "path": "/tmp/iris_vr_music/kick128.wav"}); W(3)
heard_t = [x["from"] for x in me.c({"cmd": "dj", "op": "status"})["status"]["listening"]]
me.c({"cmd": "dj", "op": "play", "path": "/tmp/iris_vr_music/kick128.wav"}); W(3)
heard_me = [x["from"] for x in t.c({"cmd": "dj", "op": "status"})["status"]["listening"]]
print("D Iris hears %s (Tester on air); Tester then hears %s; ids %s" % (heard_t, heard_me, ids()))
R["D1 a host taking the decks takes them over from a guest"] = "host Iris took the decks from Tester" in srv()[s2:] and ids().get("Iris") in heard_me
t.c({"cmd": "dj", "op": "stop"}); W(1); t.c({"cmd": "dj", "op": "play", "path": "/tmp/iris_vr_music/kick128.wav"}); W(3)
R["D2 …and a guest can't take them back (no takeover logged for Tester)"] = "took the decks from Iris" not in srv()[s2:]
me.c({"cmd": "dj", "op": "stop"}); t.c({"cmd": "dj", "op": "stop"})
for k, v in R.items(): print(("PASS " if v else "FAIL ") + k)

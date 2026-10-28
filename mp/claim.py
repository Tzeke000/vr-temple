import socket,json,time
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
me.c({"cmd":"move","to":[-6.95,1.4,6.75]}); t.c({"cmd":"move","to":[-6.3,1.3,6.5]}); W(12); me.c({"cmd":"hand","side":"R","rest":True}); me.c({"cmd":"hand","side":"L","rest":True}); W(1.5); me.ev()
a=props(t)["p1"]; print("p1 before (tester)", a)
r=me.c({"cmd":"grab","side":"R","prop":"p0"}); W(2.5); print("grab", r, [e for e in me.ev() if "grab" in e["type"]])
me.c({"cmd":"hand","side":"R","to":[-7.1,0.86,7.35]}); W(1.5)
print("p0 held at", props()["p0"]["at"])
me.c({"cmd":"hand","side":"R","to":[-6.55,0.86,7.35],"push":True}); W(0.6)
print("mid: p1 me", props()["p1"], " tester", props(t)["p1"])
W(1.5)
b=props(t)["p1"]; print("p1 after (tester)", b)
me.c({"cmd":"release","side":"R"})
TL=[]                                                       # (bug pass 5) p1's timeline after the release — printed if C2 fails
for k in range(14):
    W(0.25); q=me.c({"cmd":"propat","prop":"p1"}); pr=props()
    TL.append((0.25*(k+1), q.get("v"), q.get("w"), q.get("sleeping"), pr["p1"]["held_by_peer"], pr["p0"]["at"], pr["p0"]["held_by_peer"]))
c=props(t)["p1"]; s=props()["p1"]; print("p1 settled: tester", c, " me", s)
import math
moved=math.dist(a["at"],b["at"])
print("RESULTS\nPASS" if moved>0.05 else "RESULTS\nFAIL","C1 held cup pushes a server-owned cup (seen by Tester), moved", round(moved,3))
print("PASS" if c["held_by_peer"]==1 else "FAIL","C2 claimed cup handed back to the server")
if c["held_by_peer"]!=1: [print("   TL t=%.2f p1 v=%s w=%s sleep=%s owner=%s | p0 %s owner=%s" % x) for x in TL]
print("PASS" if math.dist(c["at"],s["at"])<0.03 else "FAIL","C3 Tester and me agree where it ended", round(math.dist(c["at"],s["at"]),3))

# C4 (bug pass 5) THE GIVE-BACK / RE-CLAIM RACE behind C2: a cup handed back and knocked again before the server's echo of
# that give-back reaches me. With a 400 ms downlink for ownership news (test hook), the stale echo used to drop the cup's
# settle timer and the server's yes to my claim then left it MINE forever (8 s+, every run). Now: home again once still.
me.c({"cmd":"owner_rx_delay","s":0.4}); W(0.5)
# (from ABOVE: a sideways approach sometimes never got within the 25 cm claim range of wherever C1–C3 left the cup — 2 of 6)
c0=props()["p1"]["at"]; near=[c0[0],c0[1]+0.14,c0[2]]; far=[c0[0],c0[1]+0.40,c0[2]]
def own(b=me): return props(b)["p1"]["held_by_peer"]
me.c({"cmd":"hand","side":"R","to":[c0[0],c0[1]+0.55,c0[2]]}); W(1.5)
me.c({"cmd":"hand","side":"R","to":near}); W(0.8); cl=own()!=1; hnear=me.st()["body"]["hands"]["R"]
me.c({"cmd":"hand","side":"R","to":far}); t0=time.time()
while own()!=1 and time.time()-t0<6: W(0.02)
gb=round(time.time()-t0,2)
me.c({"cmd":"hand","side":"R","to":near}); W(0.3); rc=own()!=1
me.c({"cmd":"hand","side":"R","to":far}); t0=time.time(); home=None
while time.time()-t0<8:
    if own()==1 and own(t)==1: home=round(time.time()-t0,2); break
    W(0.25)
me.c({"cmd":"owner_rx_delay","s":0.0})
print("C4 race: cup at %s, hand reached %s; claimed %s, my give-back after %s s, re-claimed %s, home again after %s s" % (c0, hnear, cl, gb, rc, home))
print("PASS" if cl and rc and home is not None else "FAIL","C4 a cup re-claimed right after its give-back (400 ms ownership downlink) still goes home to the server")

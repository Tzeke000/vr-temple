import socket,json,time,sys,math
s=socket.create_connection(("127.0.0.1",7795),timeout=6); f=s.makefile()
def c(d):
    s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def st(): return c({"cmd":"state"})
def wait(t): time.sleep(t)
def dist(a,b): return math.dist(a,b)
def props(): return {p["id"]:p for p in st()["props_near"]}
R={}
c({"cmd":"omniscient","on":True})
# T1 column at (28,0,0) r~0.7
c({"cmd":"warp","to":[25,1.75,0]}); c({"cmd":"look","at":[30,1.75,0]})
print("T1 move", c({"cmd":"move","to":[31,1.75,0]})); wait(4)
me=st()["me"]; ev=c({"cmd":"events"})["events"]
print("T1 stopped at", me, "blocked events:", [e for e in ev if e["type"]=="blocked"][:2])
R["T1 column stops me"]= me[0] < 27.2
# T3 inside
r=c({"cmd":"move","to":[28,1.5,0]}); print("T3", r); R["T3 refuse inside"]= not r["ok"]
# T5 hand into the column
c({"cmd":"warp","to":[26.3,1.75,0]}); wait(0.3)
r=c({"cmd":"hand","side":"R","to":[28,1.5,0]}); wait(1.2)
h=st()["body"]["hands"]["R"]; print("T5 hand", r, h, "from axis", round(math.hypot(h[0]-28,h[2]),3))
R["T5 hand stops at column"]= math.hypot(h[0]-28,h[2]) > 0.72
# T4 reach
r=c({"cmd":"hand","side":"R","to":[20,1.5,0]}); wait(3.5)
b=st(); h=b["body"]["hands"]["R"]; me=b["me"]
print("T4", r, "hand-eye", round(dist(h,me),2)); R["T4 reach clamp"]= dist(h,me) <= 1.0+0.21+0.05
c({"cmd":"hand","side":"R","rest":True})
# T2 hover over floor & dais
c({"cmd":"warp","to":[0,1.75,6]}); r=c({"cmd":"move","to":[0,0.1,6]}); wait(2); y=st()["me"][1]; print("T2 floor", r, y); R["T2 any height: down to the floor, not through it"]= 0.2<=y<=0.3
print("dais probe", c({"cmd":"probe","at":[0,1.26,0]}))
r=c({"cmd":"move","to":[0,0.1,0]}); wait(5); y=st()["me"][1]; print("T2 dais", r, y); R["T2 dais target floats up out of the dais"]= y>=0.75
sys.stdout.flush()
# T6 table props
c({"cmd":"warp","to":[-6.9,1.4,7.1]}); wait(0.5)
P=props(); mug=P["p0"]; print("mug", mug)
c({"cmd":"look","at":mug["at"]})
r=c({"cmd":"hand","side":"R","to":mug["at"]}); wait(1.5)
P2=props(); moved=dist(P2["p0"]["at"],mug["at"]); h=st()["body"]["hands"]["R"]
print("T6 touch mug: moved", round(moved,3), "hand-mug", round(dist(h,mug["at"]),3), r)
R["T6 touching doesn't knock it"]= moved < 0.02
r=c({"cmd":"grab","side":"R","prop":"p0"}); print("T6 grab", r); R["T6 grab when hand on it"]= r["ok"]
c({"cmd":"hand","side":"R","to":[-6.9,1.6,6.7]}); wait(1.5)
P3=props(); print("T6 lifted mug to", P3["p0"]["at"]); R["T6 lift"]= P3["p0"]["at"][1] > 1.2
r=c({"cmd":"release","side":"R","throw":[0,3,-25]}); print("T6 throw", r); R["T6 throw capped"]= r.get("thrown_mps",99) <= 16.01
wait(2)
# T7 push: wood block p4 with push vs without
P=props(); blk=P["p4"]; print("block", blk)
c({"cmd":"warp","to":[blk["at"][0]-0.25,1.25,blk["at"][2]-0.3]}); c({"cmd":"look","at":blk["at"]}); wait(0.6)
c({"cmd":"hand","side":"R","to":[blk["at"][0],blk["at"][1]+0.02,blk["at"][2]]}); wait(1.5)
W0={k:v["at"] for k,v in props().items() if v["material"]=="wood" and v["kg"]<1}
m0=max(dist(props()[k]["at"],W0[k]) for k in W0); print("T7 no-push moved", round(m0,3))
c({"cmd":"hand","side":"R","to":[blk["at"][0]+0.3,blk["at"][1]+0.04,blk["at"][2]+0.3],"push":True}); wait(1.5)
P=props(); m1=max(dist(P[k]["at"],W0[k]) for k in W0 if k in P); print("T7 push moved (max of the wood blocks)", round(m1,3))
R["T7 no push = no move"]= m0<0.02; R["T7 push moves light"]= m1>0.05
c({"cmd":"hand","side":"R","rest":True})
print(json.dumps(c({"cmd":"events"})["events"][-6:]))
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]
# T8 boulder with push: must not move, must report "too heavy"
c({"cmd":"warp","to":[11.1,1.0,8.84]}); wait(0.5)
b=props()["pp_boulder"]; print("boulder", b); c({"cmd":"look","at":b["at"]})
c({"cmd":"hand","side":"R","to":[b["at"][0]+0.3,b["at"][1]+0.05,b["at"][2]],"push":True}); wait(2)
mb=dist(props()["pp_boulder"]["at"],b["at"]); ev=c({"cmd":"events"})["events"]
print("T8 boulder moved", round(mb,3), "hand", st()["body"]["hands"]["R"], [e["by"] for e in ev if e["type"]=="blocked"][:3])
R["T8 boulder doesn't budge"]= mb<0.01 and any("too heavy" in e["by"] for e in ev if e["type"]=="blocked")
c({"cmd":"hand","side":"R","rest":True}); c({"cmd":"warp","to":[b["at"][0]-1.0,0.6,b["at"][2]]}); c({"cmd":"move","to":[b["at"][0]+1.0,0.6,b["at"][2]],"push":True}); wait(3)
mb2=dist(props()["pp_boulder"]["at"],b["at"]); print("T8b eye vs boulder moved", round(mb2,3), st()["me"]); R["T8b eye can't shove boulder"]= mb2<0.02
# T10 too heavy crate (13 kg) -> grab refused
c({"cmd":"warp","to":[-7.9,1.6,7.4]}); wait(0.4)
P=props(); cr=[p for p in P.values() if 10<p["kg"]<20]; print("crates", [(p["id"],p["kg"],p["at"]) for p in cr][:3])
if cr:
    x=cr[-1]; c({"cmd":"look","at":x["at"]}); c({"cmd":"hand","side":"R","to":x["at"]}); wait(1.2)
    r=c({"cmd":"grab","side":"R","prop":x["id"]}); print("T10", r, st()["body"]["hands"]["R"], c({"cmd":"events"})["events"][-3:]); R["T10 heavy refused"]= (not r["ok"]) and "heavy" in r.get("error","")
    c({"cmd":"hand","side":"R","rest":True})
# T9 self-hit: grab rubber ball, throw it at my own eye -> hit event + knock
c({"cmd":"warp","to":[-5.6,0.75,6.25]}); wait(0.4)
P=props(); ball=[p for p in P.values() if p["material"]=="rubber"]; print("ball", ball[:1])
if ball:
    bl=ball[0]; c({"cmd":"look","at":bl["at"]}); c({"cmd":"hand","side":"R","to":bl["at"]}); wait(1.5)
    r=c({"cmd":"grab","side":"R","prop":bl["id"]}); print("T9 grab", r)
    me=st()["me"]; c({"cmd":"hand","side":"R","to":[me[0]+0.9,me[1],me[2]-0.3]}); wait(1.2)
    me=st()["me"]; h=st()["body"]["hands"]["R"]; v=[(me[i]-h[i])*12 for i in range(3)]
    r=c({"cmd":"release","side":"R","throw":v}); print("T9 throw at me", r); wait(0.15)
    k=st()["body"]; wait(1.0)
    ev=c({"cmd":"events"})["events"]; hits=[e for e in ev if e["type"]=="hit"]
    print("T9 hits", hits, "knocked", k["knocked"], "me after", st()["me"], "before", me)
    R["T9 felt the hit"]= len(hits)>0

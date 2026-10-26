import socket,json,time,math
class Bot:
    def __init__(s,port):
        s.s=socket.create_connection(("127.0.0.1",port),timeout=8); s.f=s.s.makefile(); s.c({"cmd":"omniscient","on":True})
    def c(s,d): s.s.sendall((json.dumps(d)+"\n").encode()); return json.loads(s.f.readline())
    def st(s): return s.c({"cmd":"state"})
    def ev(s): return s.c({"cmd":"events"})["events"]
me=Bot(7795); t=Bot(7796); W=time.sleep; D=math.dist; R={}
def props(b=me): return {p["id"]:p for p in b.st()["props_near"]}
# place: me left of the table, Tester right
me.c({"cmd":"move","to":[-6.9,1.4,6.6]}); t.c({"cmd":"move","to":[-6.45,1.3,6.95]}); W(15)
print("me", me.st()["me"], "tester", t.st()["me"]); me.ev(); t.ev()
# M3 Tester holds the mug -> I may not take it
t.c({"cmd":"look","at":[-7.0,0.81,7.35]}); r=t.c({"cmd":"grab","side":"L","prop":"p1"}); W(2.5); print("tester grab p1", r, [e for e in t.ev() if "grab" in e["type"]])
t.c({"cmd":"hand","side":"L","to":[-6.2,1.4,6.9]}); W(1.5)
mp=props()["p1"]; print("   p1 seen by me", mp)
me.c({"cmd":"look","at":mp["at"]})
r=me.c({"cmd":"grab","side":"R","prop":"p1"}); print("M3 my grab of Tester's mug", r)
R["M3 can't take from hands"]= (not r["ok"]) and "Tester" in r.get("error","")
# M4 I throw at Tester -> lob cap 5
r=me.c({"cmd":"grab","side":"R","prop":"p0"}); W(2.5); print("   me grab p0", r, [e for e in me.ev() if "grab" in e["type"]])
me.c({"cmd":"hand","side":"R","to":[-6.6,1.5,6.6]}); W(1.2)
th=t.st()["me"]; hp=me.st()["body"]["hands"]["R"]; v=[(th[i]-hp[i]) for i in range(3)]; n=math.sqrt(sum(x*x for x in v)); v=[x/n*12 for x in v]
r=me.c({"cmd":"release","side":"R","throw":v}); print("M4 throw at Tester", r); R["M4 lob at people"]= r.get("thrown_mps",99)<=5.01 and "Tester" in r.get("note","")
W(1.5); print("   tester felt", [e for e in t.ev() if e["type"] in ("hit","touch")])
# M1 bubble: Tester comes close to me (close mode) -> I give way, keep >= 0.6
m0=me.st()["me"]
t.c({"cmd":"hand","side":"L","rest":True}); r=t.c({"cmd":"release","side":"L"})
t.c({"cmd":"move","to":[m0[0]+0.35,m0[1],m0[2]],"close":True}); W(4)
a=me.st()["me"]; b=t.st()["me"]; print("M1 me", a, "tester", b, "gap", round(D(a,b),2), "I moved", round(D(a,m0),2), "blocked_by", me.st()["body"]["blocked_by"], "carried", me.st()["body"]["carried"], "close", me.st()["body"]["close"], "people", me.st()["people"], "ev", [x for x in me.ev() if x["type"] in ("blocked","picked_up","hit")][-4:])
# (10-25 contact, not a bubble: someone coming close never shoves me — their manners stop THEM; heads are solid only on contact)
R["M1 someone coming close (close:true) doesn't shove me (moved < 2 cm) and never overlaps me (centres >= 0.41)"]= D(a,m0)<0.02 and D(a,b)>=0.41
# M1b MY manners: I glide straight at Tester's face — I stop short of it on my own (POLITE_GAP), not in it
b=t.st()["me"]; away=[a[i]-b[i] for i in range(3)]; na=math.sqrt(sum(x*x for x in away))
me.c({"cmd":"move","to":[b[i]+away[i]/na*1.3 for i in range(3)]}); W(4.5); a0=me.st()["me"]
me.c({"cmd":"move","to":b}); W(4); a1=me.st()["me"]; print("M1b I flew at Tester's face: me", a0, "->", a1, "gap", round(D(a1,t.st()["me"]),3))
R["M1b I stop short of a face when I move (started >= 1 m off, came in, stopped with centres 0.45-0.6)"]= D(a0,b)>=1.0 and 0.45<=D(a1,t.st()["me"])<=0.6
me.c({"cmd":"move","to":a}); W(3)
# M2 Tester's hand pushes my eye (deliberately, 1 m/s): I give way; its hand never stays inside me; I stay where put
m0=me.st()["me"]; me.ev(); t.c({"cmd":"look","at":m0}); sk=t.st()["body"]["hands"]["L"]; dv=[m0[i]-sk[i] for i in range(3)]; n=math.sqrt(sum(x*x for x in dv))
t.c({"cmd":"hand","side":"L","to":[m0[i]+dv[i]/n*0.35 for i in range(3)],"push":True}); W(2.5)
a=me.st()["me"]; hl=t.st()["body"]["hands"]["L"]; e=me.ev(); print("M2 pushed: me", m0, "->", a, "moved", round(D(a,m0),2), "hand-eye", round(D(hl,a),2), hl, [x["type"]+":"+x["part"] for x in e], "TESTER EV", [x for x in t.ev() if x["type"]=="blocked"])
t.c({"cmd":"hand","side":"L","rest":True}); W(2.0); a2=me.st()["me"]; print("   after hand withdrawn", a2)
R["M2 felt + gave way"]= any(x["type"]=="touch" and x["part"]=="eye" for x in e) and D(a,m0)>0.05 and D(hl,a)>=0.19   # (palm ON my 0.21 surface, not in me)
R["M2 I stay where put"]= D(a2,a)<0.15
# M7 my eye vs the crate stack (served by the SERVER): no push = untouched; push = it moves for everyone
P=props(); cr=P["p9"]["at"]; print("crate p9", cr)
me.c({"cmd":"move","to":[cr[0],0.6,cr[2]-1.0]}); W(4); me.ev(); me.c({"cmd":"move","to":[cr[0],0.6,cr[2]+0.6]}); W(3)
c1=props()["p9"]["at"]; print("M7 no push: crate", c1, "me", me.st()["me"], [x["by"] for x in me.ev() if x["type"]=="blocked"][:2])
me.c({"cmd":"move","to":[cr[0],0.6,cr[2]-1.0]}); W(4); me.c({"cmd":"move","to":[cr[0],0.6,cr[2]+0.6],"push":True}); W(4)
c2=props()["p9"]["at"] if "p9" in props() else [99,99,99]; print("M7 push: crate (seen by Tester)", c2, "me", me.st()["me"])
R["M7 eye doesn't shove by accident"]= D(c1,cr)<0.02; R["M7 eye push moves it for everyone"]= D(c2,cr)>0.05
# M6 slow near people
t.c({"cmd":"move","to":[-6.0,1.75,4.6]}); W(4); me.c({"cmd":"move","to":[-6.0,1.75,5.3]})
for _k in range(25):                       # (wait until I'm actually near: M7 leaves me ~4 m away — 1.2 s wasn't enough)
    W(0.2)
    if D(me.st()["me"], t.st()["me"]) < 1.2: break
sp=me.st()["body"]["speed_mps"]; print("M6 my speed near Tester (expected ~", round(0.6+1.0*min(1,max(0,(D(me.st()["me"],t.st()["me"])-0.6)/1.4)),2), ")", sp, "dist", round(D(me.st()["me"], t.st()["me"]),2)); R["M6 slow near people"]= sp<=1.6*0.85
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

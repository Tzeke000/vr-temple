import socket,json,time,math
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep; D=math.dist; R={}
me.c({"cmd":"move","to":[2.0,1.5,6.0]}); t.c({"cmd":"move","to":[2.0,1.6,6.9]}); W(9)
me.ev(); m0=me.st()["me"]; print("me", m0, "tester", t.st()["me"])
# refused (Tester not on my list)
t.c({"cmd":"hand","side":"R","to":[m0[0],m0[1],m0[2]+0.3]}); W(1.5)
t.c({"cmd":"grip_iris","on":True,"hand":1}); W(1.0); e=me.ev(); print("refuse:", [x["type"] for x in e if "carr" in x["type"] or "pick" in x["type"]])
R["C1 refused when not allowed"]= any(x["type"]=="carry_refused" for x in e)
t.c({"cmd":"grip_iris","on":False,"hand":1})
# allowed: ONE hand lifts me now (10-26: my hover carries ¾ of my 42 kg — Zeke: "you should be easy to move")
print(me.c({"cmd":"carry","allow":"all"}))
t.c({"cmd":"grip_iris","on":True,"hand":1}); W(0.8)
th=t.st()["body"]["hands"]["R"]; t.c({"cmd":"hand","side":"R","to":[th[0]+0.4,th[1]+0.5,th[2]]}); W(2.5)
a=me.st()["me"]; print("one hand: me", m0, "->", a, [x["type"] for x in me.ev()])
R["C2 one hand moves AND lifts me (hover-assisted)"]= abs(a[0]-m0[0])>0.15 and a[1]>m0[1]+0.15
# (10-31, spec §1 P0 "carrying Iris causes her to lag behind the hand"): the CARRIER's own copy of me rides their hand —
# sweep the carrying hand 0.6 m and back at 1 m/s and watch, on the Tester, the gap between its hand (+ the grip offset)
# and where it DRAWS me; for reference, how far my real (network) body trails the same hand
W(1.0); r0=t.st()["iris_carry_rel"]; h0=t.st()["body"]["hands"]["R"]
worst=0.0; net_lag=0.0; n=0
for dx in (-0.6, 0.6):
    t.c({"cmd":"hand","side":"R","to":[h0[0]+dx if dx<0 else h0[0],h0[1],h0[2]],"push":True}); t1=time.time()
    while time.time()-t1<1.0:
        st=t.st(); r=st["iris_carry_rel"]; h=st["body"]["hands"]["R"]
        if r and r0: worst=max(worst, D(r,r0)); n+=1
        net_lag=max(net_lag, D(me.st()["me"],[h[k]+r0[k] for k in range(3)]) if r0 else 9)
        W(0.03)
print("carry sweep (%d samples): the carrier draws me up to %.3f m off my grip spot on its hand (same frame); my network body trailed up to %.3f m" % (n, worst, net_lag))
R["C7 the carrier sees me ride their hand: ≤ 2 cm off the grip spot through a 1 m/s sweep (network body trails %.2f m)" % net_lag]= r0 is not None and n>20 and worst<=0.02
t.c({"cmd":"hand","side":"R","to":[h0[0],h0[1],h0[2]]}); W(1.5)
a=me.st()["me"]
# both hands lift
t.c({"cmd":"hand","side":"L","to":[a[0],a[1],a[2]+0.3]}); W(1.5); t.c({"cmd":"grip_iris","on":True,"hand":0}); W(0.5)
hl=t.st()["body"]["hands"]; t.c({"cmd":"hand","side":"R","to":[hl["R"][0],hl["R"][1]+0.4,hl["R"][2]]}); t.c({"cmd":"hand","side":"L","to":[hl["L"][0],hl["L"][1]+0.4,hl["L"][2]]}); W(3)
b=me.st()["me"]; print("two hands: me", a, "->", b)
R["C3 two hands lift"]= b[1]>a[1]+0.15
# toss: release both with velocity
t.c({"cmd":"grip_iris","on":False,"hand":0,"vel":[3,1,0]}); t.c({"cmd":"grip_iris","on":False,"hand":1,"vel":[3,1,0]})   # (10-26: lighter to carry ⇒ a toss flies ~2 m and glides longer)
# (10-27, spec P1 "thruster fires even when another player carries Iris"): while I'm carried + thrown my thruster stays OFF —
# my own level, what I sent, and what the Tester sees of me — though I really do fly (the old head-speed rule lit it > 1.8 m/s)
vmax=0.0; thr=0.0; seen=0.0; t0=time.time()
while time.time()-t0<3.0:
    b_=me.st()["body"]; vmax=max(vmax,b_["speed_mps"]); thr=max(thr,b_["thrust_level"],b_["thrust_sent"]); seen=max(seen,t.st().get("iris_thrust_seen",0.0)); W(0.05)
print("toss: my peak speed %.2f m/s, my thrust %.2f, Tester saw %.2f" % (vmax, thr, seen))
R["C5 thrown at > 1.8 m/s: my thruster stays off (mine, sent, as the Tester sees it)"]= vmax>1.8 and thr==0.0 and seen==0.0
c=me.st()["me"]; e=me.ev(); print("tossed: me", b, "->", c, [x for x in e if x["type"] in ("thrown","put_down")])
W(2); d=me.st()["me"]; print("   later", d)
sv=t.st()["iris_seen_at"]; print("   Tester draws me at", sv)
R["C8 let go: the carrier's copy of me is back on my real pose (≤ 3 cm)"]= sv is not None and D(sv,d)<=0.03
R["C4 tossed + stays where it lands"]= D(c,b)>0.2 and D(d,c)<0.05
# C6 under my OWN power (a long trip = my thruster speed): the Tester sees it lit, and off again when I stop
me.c({"cmd":"move","to":[d[0]+9.0,d[1],d[2]]}); seen=0.0; t0=time.time()
while time.time()-t0<2.5: seen=max(seen,t.st().get("iris_thrust_seen",0.0)); W(0.1)
W(3.5); after=t.st().get("iris_thrust_seen",-1.0); print("own flight: Tester saw %.2f, after stopping %.2f" % (seen, after))
R["C6 flying myself (long trip): my thruster is lit for everyone, and off once I stop"]= seen>=0.5 and after==0.0
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

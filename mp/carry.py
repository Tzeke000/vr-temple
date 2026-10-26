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
# both hands lift
t.c({"cmd":"hand","side":"L","to":[a[0],a[1],a[2]+0.3]}); W(1.5); t.c({"cmd":"grip_iris","on":True,"hand":0}); W(0.5)
hl=t.st()["body"]["hands"]; t.c({"cmd":"hand","side":"R","to":[hl["R"][0],hl["R"][1]+0.4,hl["R"][2]]}); t.c({"cmd":"hand","side":"L","to":[hl["L"][0],hl["L"][1]+0.4,hl["L"][2]]}); W(3)
b=me.st()["me"]; print("two hands: me", a, "->", b)
R["C3 two hands lift"]= b[1]>a[1]+0.15
# toss: release both with velocity
t.c({"cmd":"grip_iris","on":False,"hand":0,"vel":[3,1,0]}); t.c({"cmd":"grip_iris","on":False,"hand":1,"vel":[3,1,0]}); W(3.0)   # (10-26: lighter to carry ⇒ a toss flies ~2 m and glides longer)
c=me.st()["me"]; e=me.ev(); print("tossed: me", b, "->", c, [x for x in e if x["type"] in ("thrown","put_down")])
W(2); d=me.st()["me"]; print("   later", d)
R["C4 tossed + stays where it lands"]= D(c,b)>0.2 and D(d,c)<0.05
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

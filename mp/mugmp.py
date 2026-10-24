import socket,json,time,math
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
me.c({"cmd":"move","to":[-6.9,1.4,6.6]}); t.c({"cmd":"move","to":[-6.45,1.3,6.95]}); W(15)
P=props(t); a0=P["p0"]["at"]; a1=P["p1"]["at"]; print("mugs", a0, a1)
stand=[a1[0]+0.1, 1.4, a1[2]+0.55]
for k in range(10):
    me.c({"cmd":"move","to":stand}); W(3)
    if math.dist(me.st()["me"][::2], [a1[0],a1[2]]) < 0.9: break
me.c({"cmd":"hand","side":"R","rest":True}); W(1); me.ev()
r=me.c({"cmd":"grab","side":"R","prop":"p1"}); ge=[]
for k in range(16):
    W(0.5); ge+= [e for e in me.ev() if "grab" in e["type"]]
    if ge: break
print("grab", r, ge)
hand=[a0[0]+0.05, a0[1]+0.45, a0[2]+0.05]
me.c({"cmd":"hand","side":"R","to":hand}); W(1.5)
d=[a0[i]-hand[i] for i in range(3)]; n=math.sqrt(sum(x*x for x in d)); v=[x/n*12.0 for x in d]
print("throw", me.c({"cmd":"release","side":"R","throw":v})); W(1.2)
A=me.c({"cmd":"impacts","n":6}); B=t.c({"cmd":"impacts"}); print("me broken", A["broken"], "judged", [(x["id"],x["dv"],x["eff"],x["kg_other"]) for x in A["judged"]], "| tester broken", B["broken"])
R={"MM1 a mug thrown at a mug: BOTH shatter, for the Tester too": all(x in B["broken"] for x in ("p0","p1"))}
W(13); B=t.c({"cmd":"impacts"}); print("tester after 13 s", B["broken"])
R["MM2 both back whole"]= "p0" not in B["broken"] and "p1" not in B["broken"]
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

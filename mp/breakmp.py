import socket,json,time
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
me.c({"cmd":"move","to":[-9.42,1.4,10.05]}); t.c({"cmd":"move","to":[-8.2,1.4,9.0]}); W(12)
import math
for k in range(10):                      # walk until the glass is in reach (navigation takes its time)
    if math.dist(me.st()["me"], [-9.42,0.82,10.58]) < 1.0: break
    me.c({"cmd":"move","to":[-9.42,1.4,10.05]}); W(3)
me.c({"cmd":"hand","side":"R","rest":True}); W(1); me.ev()
r=me.c({"cmd":"grab","side":"R","prop":"water_juice"}); ge=[]
for k in range(16):
    W(0.5); ge+= [e for e in me.ev() if "grab" in e["type"]]
    if ge: break
print("grab", r, ge)
me.c({"cmd":"hand","side":"R","to":[-9.42,1.6,10.45]}); W(1.5)
print("throw", me.c({"cmd":"release","side":"R","throw":[0,-12,0.5]})); W(1.0)
a=me.c({"cmd":"impacts"}); b=t.c({"cmd":"impacts"}); print("me broken", a["broken"], "tester broken", b["broken"])
R={"MB1 my smash shatters it for the Tester too": "water_juice" in b["broken"] and "water_juice" in a["broken"]}
W(13); b=t.c({"cmd":"impacts"}); pt=props(t).get("water_juice"); print("tester after 13 s", b["broken"], pt)
R["MB2 back whole for everyone"]= "water_juice" not in b["broken"] and pt is not None
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

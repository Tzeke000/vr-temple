import socket,json,time,math
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
me.c({"cmd":"move","to":[2.0,1.5,6.0]}); t.c({"cmd":"move","to":[2.0,1.5,7.5]}); W(8)
print("start me", me.st()["me"], "t", t.st()["me"]); me.ev()
t.c({"cmd":"move","to":[2.0,1.5,6.3],"close":True})
for i in range(10):
    W(0.4); a=me.st(); b=t.st(); print(round(i*.4,1), "me", a["me"], a["body"]["blocked_by"], "| t", b["me"], "gap", round(math.dist(a["me"],b["me"]),2), "| my view of t", [p["head"] for p in a["people"]])
print(me.ev()[-5:])

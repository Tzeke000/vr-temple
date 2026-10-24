import socket,json,time,math
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
t.c({"cmd":"move","to":[3.0,1.65,4.0],"close":True}); me.c({"cmd":"move","to":[3.0,1.6,5.2]}); W(6)
me.c({"cmd":"pat","name":"Tester"})
for i in range(24):
    W(0.25); a=me.st(); ph=[p["head"] for p in a["people"] if p["name"]=="Tester"]
    print(round(i*.25,2), "me", a["me"], "R", a["body"]["hands"]["R"], "tester(seen)", ph, "tester(own)", t.st()["me"])

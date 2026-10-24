import socket,json,time,math
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
print("start me", me.st()["me"], "t", t.st()["me"])
me.c({"cmd":"move","to":[2.0,1.5,6.0]}); t.c({"cmd":"move","to":[2.0,1.6,6.9]})
for i in range(14):
    W(0.7); a=me.st(); b=t.st(); print(round(i*0.7,1), "me", a["me"], a["body"]["speed_mps"], a["body"]["blocked_by"], "| t", b["me"])
print(me.ev()[:6])

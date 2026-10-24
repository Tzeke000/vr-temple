import socket,json,time,math
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep; D=math.dist
me.c({"cmd":"move","to":[-6.9,1.4,6.6]}); t.c({"cmd":"move","to":[-6.2,1.45,6.6]}); W(14)
print("me", me.st()["me"], "tester", t.st()["me"]); me.ev(); t.ev()
m0=me.st()["me"]; t.c({"cmd":"look","at":m0}); r=t.c({"cmd":"hand","side":"L","to":[m0[0]-0.4,m0[1],m0[2]],"push":True}); print(r)
for i in range(10):
    W(0.3); a=me.st(); b=t.st(); print(a["me"], "tester hand L", b["body"]["hands"]["L"], b["body"]["blocked_by"])
print("me ev", me.ev()[-4:]); print("t ev", t.ev()[-4:])

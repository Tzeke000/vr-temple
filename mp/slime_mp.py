import socket,json,time
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
def S(b): return {x["id"]:x for x in b.c({"cmd":"slimes"})["slimes"]}
a=S(me)["slime_putty"]["at"]
me.c({"cmd":"move","to":[a[0],a[1]+0.55,a[2]-0.45]}); W(10)
me.c({"cmd":"hand","side":"R","to":[a[0]+0.03,a[1],a[2]]}); me.c({"cmd":"hand","side":"L","to":[a[0]-0.03,a[1],a[2]]}); W(1.2)
print(me.c({"cmd":"slime","op":"grab","side":"R"}), me.c({"cmd":"slime","op":"grab","side":"L"}))
for k in range(12):
    d=0.03+k*0.035
    me.c({"cmd":"hand","side":"R","to":[a[0]+d,a[1]+0.2,a[2]]}); me.c({"cmd":"hand","side":"L","to":[a[0]-d,a[1]+0.2,a[2]]}); W(0.35)
W(1); print("me    ", {k:(v["particles"],v["at"]) for k,v in S(me).items()})
print("tester", {k:(v["particles"],v["at"]) for k,v in S(t).items()})

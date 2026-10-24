import socket,json,time
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); W=time.sleep
me.c({"cmd":"move","to":[-6.9,1.4,6.9]}); W(8)
print(me.c({"cmd":"grab","side":"R","prop":"p0"})); W(2.5)
m=me.st()["me"]
for i in range(80):
    me.c({"cmd":"hand","side":"R","to":[m[0]+0.3*((i%2)*2-1),m[1],m[2]-0.3]}); W(0.5)
print("still online:", me.st()["online"], "held", me.st()["body"]["held"]["R"])

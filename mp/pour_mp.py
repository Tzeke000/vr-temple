import socket,json,time
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
def L(b): return {x["id"]:x["litres"] for x in b.c({"cmd":"liquids"})["liquids"]}
me.c({"cmd":"move","to":[-9.2,1.45,11.3]}); W(9)
g=[p for p in me.st()["props_near"] if p["id"]=="water_glass_0"][0]["at"]
me.c({"cmd":"grab","side":"R","prop":"water_pitcher"}); W(2.5)
me.c({"cmd":"hand","side":"R","to":[g[0],g[1]+0.36,g[2]+0.2]}); W(2)
me.c({"cmd":"tilt","side":"R","deg":80,"toward":g}); W(4)
me.c({"cmd":"tilt","side":"R","deg":0}); W(1.5)
print("me    ", L(me)); print("tester", L(t))

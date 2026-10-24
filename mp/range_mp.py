import socket,json,time,re
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
me.c({"cmd":"move","to":[-8.6,1.6,-2.0]}); W(7)
print(me.c({"cmd":"laser","at":[-14.0,1.2,-1.4]})); W(1.0)
for name in ("srv","me","tester"):
    print(name, re.findall(r"\[range\] target \d+ down \(\w+\)", open(f"/tmp/iris_phys/mp/{name}.log").read()))

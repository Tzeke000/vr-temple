import socket,json,time,subprocess
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
me.c({"cmd":"move","to":[0,1.6,-3.0],"speed":5}); W(5); me.c({"cmd":"look","at":[0,1.6,-20]}); W(1)
me.c({"cmd":"action","name":"stage_on"}); W(2)
me.c({"cmd":"show","artnet":True})
subprocess.Popen(["python3","/tmp/iris_phys/artnet_send.py","150"]); W(2)
print("ME    ", me.c({"cmd":"show"})["show"]["artnet"])
print("TESTER", t.c({"cmd":"show"})["show"]["artnet"])

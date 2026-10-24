import socket,json,time,math
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
t.c({"cmd":"move","to":[3.0,1.65,4.0],"close":True}); me.c({"cmd":"move","to":[3.0,1.6,5.2]}); W(6)
print(me.c({"cmd":"pat","name":"Tester"}))
low=9
for i in range(30):
    W(0.25); hr=me.st()["body"]["hands"]["R"]; th=t.st()["me"]; low=min(low, hr[1]-th[1]) if abs(hr[0]-th[0])<0.1 and abs(hr[2]-th[2])<0.1 else low
e=me.ev(); print([x for x in e if x["type"]=="blocked"][:5]); print("lowest hand above Tester's head centre", round(low,3), [x for x in e if x["type"]=="patted"])
print("PASS" if 0.12<=low<=0.2 and any(x["type"]=="patted" for x in e) else "FAIL", "P1 head pat lands on the head")

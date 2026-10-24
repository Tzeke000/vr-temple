import socket,json,time,math,random
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
random.seed(4)
me.c({"cmd":"move","to":[-9.42,1.4,10.05]}); t.c({"cmd":"move","to":[-8.2,1.4,9.0]}); W(10)
objs0=me.c({"cmd":"perf"})["objects"]; print("objects at start", objs0)
errs=0
for cyc in range(8):
    me.c({"cmd":"action","name":"prop_storm"}); W(2.5)
    me.c({"cmd":"action","name":["reset_cans","drop_test","chess_reset"][cyc%3]}); W(1.5)
    # grab + smash the juice glass if whole
    r=me.c({"cmd":"grab","side":"R","prop":"water_juice"}); W(2.5)
    me.c({"cmd":"hand","side":"R","to":[-9.42,1.6,10.45]}); W(0.8)
    me.c({"cmd":"release","side":"R","throw":[random.uniform(-3,3),-10,random.uniform(-3,3)]}); W(1.5)
    me.c({"cmd":"hand","side":"R","rest":True})
    W(4)
    p=me.c({"cmd":"perf"}); print("cycle",cyc,"objects",p["objects"],"awake",p["awake"],"sys",{k:round(v) for k,v in p["systems_us"].items()})
W(14)
# after everything settles, do the Tester and I agree on where every prop is?
a={x["id"]:x["at"] for x in me.st()["props_near"]}; b={x["id"]:x["at"] for x in t.st()["props_near"]}
common=[k for k in a if k in b]; diffs=[(k,round(math.dist(a[k],b[k]),3)) for k in common if math.dist(a[k],b[k])>0.03]
print("common props", len(common), "disagree >3cm:", diffs)
objs1=me.c({"cmd":"perf"})["objects"]; print("objects at end", objs1, "growth", objs1-objs0)
print("RESULTS")
print("PASS" if not diffs else "FAIL", "S1 after the chaos everyone agrees where things are")
print("PASS" if objs1-objs0 < 200 else "FAIL", "S2 no object leak (shards/arrows/sounds freed)")

import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
R={}
# range at (-9,0,-2), down range = -X. Long target 0 at local (-0.6, 0, -5) => world x = -9-5 = -14, z = -2 + 0.6?? (rotation +90: local x -> world -z)
c({"cmd":"warp","to":[-8.6,1.6,-2.0]}); time.sleep(0.6)
for tgt in ([-14.0,1.2,-1.4],[-14.0,1.2,-2.6],[-17.0,1.2,-2.7],[-20.0,1.2,-1.6],[-23.0,1.2,-2.5]):
    r=c({"cmd":"laser","at":tgt}); print("laser", tgt, r); time.sleep(0.3)
time.sleep(0.5)
import re
log=open("/tmp/iris_phys/boot.log").read(); downs=re.findall(r"\[range\] target (\d+) down", log); print("downs", downs)
R["L1 laser knocks targets down"]= len(set(downs))>=3
time.sleep(4.5); r=c({"cmd":"laser","at":[-14.0,1.2,-1.4]}); time.sleep(0.5); print("after reset", r)
log=open("/tmp/iris_phys/boot.log").read(); downs2=re.findall(r"\[range\] target (\d+) down", log); print("downs2", downs2)
R["L2 target pops back up (hittable again)"]= len(downs2)>len(downs)
# thrown ball: grab range ball, throw at a close target
c({"cmd":"omniscient","on":True}); c({"cmd":"warp","to":[-8.9,1.35,-0.9]}); time.sleep(0.6)
balls=[{"id":"range_ball_3"}]
b=balls[0]; r=c({"cmd":"grab","side":"R","prop":b["id"]}); time.sleep(2); print("grab", r, [e["type"] for e in c({"cmd":"events"})["events"] if "grab" in e["type"]])
c({"cmd":"hand","side":"R","to":[-9.4,1.4,-1.0]}); time.sleep(1.2)
# close target 4 at local (-0.9,0,-3) -> world (-12, ., -2+0.9= -1.1)?
hp=c({"cmd":"state"})["body"]["hands"]["R"]; tgt=[-12.0,0.75,-1.1]
d=[tgt[i]-hp[i] for i in range(3)]; n=math.sqrt(sum(x*x for x in d)); v=[x/n*11 for x in d]; v[1]+=1.2
print("throw", c({"cmd":"release","side":"R","throw":v}), "from", hp)
for k in range(10):
    time.sleep(0.07); P={p["id"]:p["at"] for p in c({"cmd":"state"})["props_near"]}; print("  ball", P.get(b["id"]))
time.sleep(0.8)
log=open("/tmp/iris_phys/boot.log").read(); downs3=re.findall(r"\[range\] target (\d+) down", log); print("downs3", downs3)
R["T1 thrown ball knocks a close target"]= len(downs3)>len(downs2)
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

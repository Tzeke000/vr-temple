import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def S(): return {x["id"]:x for x in c({"cmd":"slimes"})["slimes"]}
c({"cmd":"omniscient","on":True})
sl=S(); print("slimes", sl); R={}
time.sleep(2); sl2=S(); print("after 2 s settle", {k:(v["at"],v["particles"]) for k,v in sl2.items()})
for kind in ("putty","runny"):
    a=sl2["slime_"+kind]["at"]
    c({"cmd":"warp","to":[a[0],a[1]+0.55,a[2]-0.45]}); time.sleep(0.6)
    c({"cmd":"hand","side":"R","to":[a[0]+0.03,a[1],a[2]]}); c({"cmd":"hand","side":"L","to":[a[0]-0.03,a[1],a[2]]}); time.sleep(1.2)
    print(kind, "grab R", c({"cmd":"slime","op":"grab","side":"R"}), "grab L", c({"cmd":"slime","op":"grab","side":"L"}))
    # lift + pull apart slowly
    for k in range(10):
        d=0.03+k*0.035
        c({"cmd":"hand","side":"R","to":[a[0]+d,a[1]+0.2,a[2]]}); c({"cmd":"hand","side":"L","to":[a[0]-d,a[1]+0.2,a[2]]}); time.sleep(0.35)
        n=S(); 
        if len(n)>len(sl2): print("   TORE at hand gap", round(2*d,2), "->", {k2:v["particles"] for k2,v in n.items()}); break
    else: print("   no tear", {k2:v["particles"] for k2,v in S().items()})
    R["S tear "+kind]= len(S())>len(sl2)
    c({"cmd":"slime","op":"release","side":"R"}); c({"cmd":"slime","op":"release","side":"L"}); c({"cmd":"hand","side":"R","rest":True}); c({"cmd":"hand","side":"L","rest":True})
    time.sleep(2.0); sl2=S(); print("   after release", {k2:(v["at"],v["particles"]) for k2,v in sl2.items()})
    # DRIFT (Zeke+Vale P0 10-26: torn putty "crawls in circles" / creeps back toward the hand): every piece must come to
    # rest — from 2 s after release, its centre may move < 5 mm over the next 4 s (before the 10-26 fix: putty crept 6–18 mm while runny sat at 0)
    p0={k2:v["at"] for k2,v in sl2.items()}; time.sleep(4.0); p1={k2:v["at"] for k2,v in S().items()}
    drift={k2:round(math.dist(p0[k2],p1[k2]),3) for k2 in p0 if k2 in p1}
    print("   drift over 4 s", drift)
    R["S rests after tear "+kind]= bool(drift) and max(drift.values())<0.005
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

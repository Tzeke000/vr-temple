# DUMMY suite: the crash-test ragdoll on its stand. D1-D5 (10-23): stands, light shove ≠ knocked off, big hit = down, STAND UP.
# D6-D9 (10-27, Zeke+Vale spec §7 P1 "arms flail too freely; legs oscillate much longer than arms" + "arms/hands/face/neck
# cannot be grabbed"): passive joint damping (A/B vs off) — arms and legs ring down together, inside ~1.5 s; a hand grabs the
# forearm and LEADS it (the part follows within a few cm, the dummy stays on its post), the head can be pulled (neck holds),
# let go = it hangs back down. The MP lag half (a nearby hand claims the dummy before the punch) is mp/dummymp.py.
import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
DP="PhysicsPlayground/Dummy"
def call(m,*a): return c({"cmd":"call","path":DP,"method":m,"args":list(a)}).get("ret")
R={}
time.sleep(2); d=c({"cmd":"dummy"})["dummy"]; print("at boot:", d)
R["D1 it stands on its post"]= d["mounted"] and d["standing"]
time.sleep(3); d2=c({"cmd":"dummy"})["dummy"]; R["D2 it stays up (settled, not collapsing)"]= d2["standing"] and d2["awake"] <= 11
c({"cmd":"dummy","part":"chest","kick":[0,0,6]}); time.sleep(0.3); d=c({"cmd":"dummy"})["dummy"]; print("light shove:", d)
R["D3 a light shove doesn't knock it off"]= d["mounted"]

def settle(part, j, limb):
    """kick one part, return seconds until every part of `limb` turns slower than 0.2 rad/s (and stays so 0.3 s)"""
    time.sleep(2.5)
    c({"cmd":"dummy","part":part,"kick":j}); t0=time.time(); quiet=None; peak=0.0
    while time.time()-t0<6.0:
        m=call("motion"); w=max(m[p] for p in limb); peak=max(peak,w)
        if w<0.2:
            if quiet is None: quiet=time.time()
            elif time.time()-quiet>0.3: return round(quiet-t0,2), round(peak,2)
        else: quiet=None
        time.sleep(0.05)
    return 6.0, round(peak,2)
X=c({"cmd":"nodexf","path":DP}); FW=X["z"]; SD=X["x"]
def off(p,fw,up,sd=0.0): return [p[i]+FW[i]*fw+SD[i]*sd+(up if i==1 else 0.0) for i in range(3)]
def calm(secs=6.0):
    t0=time.time()
    while time.time()-t0<secs:
        if max(call("motion").values())<0.05: return round(time.time()-t0,2)
        time.sleep(0.1)
    return None
res={}
for on in (False, True):
    call("set_damping", on)
    arm=settle("fore_l",[FW[0]*1.5,0,FW[2]*1.5],["arm_l","fore_l"]); leg=settle("shin_l",[FW[0]*4.0,0,FW[2]*4.0],["thigh_l","shin_l"])   # forward (a sideways kick bangs the other leg)
    res[on]=(arm,leg); print("damping %s: arm settles %.2f s (peak %.2f rad/s), leg %.2f s (peak %.2f)" % ("ON " if on else "off", arm[0], arm[1], leg[0], leg[1]))
(a1,_),(l1,_)=res[True][0],res[True][1]
(a0,_),(l0,_)=res[False][0],res[False][1]
R["D6 with joint damping arms + legs both ring down inside 1.8 s"]= a1<=1.8 and l1<=1.8
R["D7 legs settle no slower than 1.5x the arms (they rang far longer before)"]= l1<=max(1.5*a1,0.6) and l1<l0
R["D8 damping still lets it swing (peak > 1 rad/s after the kick: articulated, not stiff)"]= res[True][0][1]>1.0 and res[True][1][1]>1.0

# GRAB the left forearm and lead it 20 cm forward (the dummy's own +Z, toward the visitors) + 10 cm up
print("calm before the grab after %s s" % calm())
P=call("parts_at"); fa=P["fore_l"]; tgt=off(fa,0.20,0.10)
ok=call("grab","t:0","fore_l",fa,200.0); call("move_handle","t:0",tgt); time.sleep(1.2)
P2=call("parts_at"); err=math.dist(P2["fore_l"],tgt); d=c({"cmd":"dummy"})["dummy"]
print("forearm grab:", ok, "from", fa, "->", P2["fore_l"], "target", tgt, "err %.3f" % err, "mounted", d["mounted"], d["handles"])
R["D9 grab the forearm: it follows the hand (within 6 cm), the dummy stays on its post"]= bool(ok) and err<0.06 and d["mounted"]
call("release","t:0"); time.sleep(2.0); P3=call("parts_at"); calm()
print("released: forearm at", P3["fore_l"])
R["D10 let go: the arm hangs back down (falls back over half of the lift)"]= P3["fore_l"][1] < P2["fore_l"][1]-0.5*(P2["fore_l"][1]-fa[1])
hd=P3["head"]; face=off(hd,0.11,0.0)
call("grab","t:1","head",face,200.0); call("move_handle","t:1",off(face,0.0,0.0,0.12)); time.sleep(1.0)
P4=call("parts_at"); call("release","t:1")
neck=math.dist(P4["head"],P4["chest"]); moved=sum((P4["head"][i]-hd[i])*SD[i] for i in range(3))
print("head pulled sideways: %.3f m, neck (head↔chest) %.3f m" % (moved, neck))
R["D11 grab the face and pull sideways: the head goes with the hand, the neck holds (head stays ~0.3 m from the chest)"]= moved>0.05 and 0.27<neck<0.38
P5=call("parts_at"); pn=[call("part_near",off(P5["fore_l"],0.0,0.0,-0.06)), call("part_near",off(P5["fore_l"],0.5,0.0))]; print("part_near (palm 2 cm off the forearm skin, empty air):", pn)
R["D12 a palm on the forearm skin picks the forearm; empty air picks nothing"]= pn==["fore_l",""]

# D13 anatomy: hold the upper segment, lift the lower one's centre 90° forward / back — elbows fold FORWARD, knees BACK
# (bug pass 5) judged by the HINGE ANGLE (ragdoll.bend: + = far end swung to the front), not by how close the part got to the
# wrong-way target: with the elbow pinned at its −2° stop (3/3 runs) the whole straight arm swings back at the shoulder and
# the forearm still got within 5.6–6.5 cm of it — the old "> 6 cm short" band failed on a joint that held. The REACHING side
# keeps its position check (it can only get there by folding).
bend={}; ang={}
for part,upper in [("fore_l","arm_l"),("shin_l","thigh_l")]:
    for sgn in (1,-1):
        calm(); P=call("parts_at"); call("grab","u",upper,P[upper],400.0)
        tgt=off(P[part],sgn*0.13,0.13); call("grab","l",part,P[part],200.0); call("move_handle","l",tgt); time.sleep(1.2)
        bend[(part,sgn)]=round(math.dist(call("parts_at")[part],tgt),3); ang[(part,sgn)]=call("bend",part)
        call("release","l"); call("release","u"); time.sleep(1.0)
print("bend errors (forward, back):", {k: (bend[(k,1)], bend[(k,-1)]) for k in ("fore_l","shin_l")}, " hinge angles ° (forward, back):", {k: (ang[(k,1)], ang[(k,-1)]) for k in ("fore_l","shin_l")})
R["D13 the elbow folds FORWARD (not back), the knee folds BACK (not forward)"]= (bend[("fore_l",1)]<0.04 and ang[("fore_l",1)]>45 and ang[("fore_l",-1)]>=-5
    and bend[("shin_l",-1)]<0.04 and ang[("shin_l",-1)]<-45 and ang[("shin_l",1)]<=5)

c({"cmd":"dummy","part":"chest","kick":[0,5,60]}); time.sleep(2.5); d=c({"cmd":"dummy"})["dummy"]; print("big hit:", d)
R["D4 a big hit knocks it down"]= (not d["mounted"]) and (not d["standing"])
c({"cmd":"action","name":"ragdoll_reset"}); time.sleep(1.5); d=c({"cmd":"dummy"})["dummy"]; print("stand up:", d)
R["D5 STAND UP re-mounts it"]= d["mounted"] and d["standing"]
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

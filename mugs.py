import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=10); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def at(p): return c({"cmd":"propat","prop":p})
R={}
print("mug kg", at("p0")["kg"], " bottle kg", at("p%d" % 0)["kg"])
# find the plastic bottle: last table prop -> search allprops for a light cylinder near the table? use known order: count props p*
ids=[k for k in c({"cmd":"allprops"})["props"].keys() if k.startswith("p") and k[1:].isdigit()]
bottle="p%d" % max(int(k[1:]) for k in ids)
print("bottle", bottle, at(bottle)["kg"])
L0=at("pp_lane_ball_0")["at"]; L3=at("pp_lane_ball_3")["at"]
X=c({"cmd":"nodexf","path":"PhysicsPlayground"})
def W(lx,ly,lz): return [X["o"][i]+X["x"][i]*lx+X["y"][i]*ly+X["z"][i]*lz for i in range(3)]   # playground-local -> world
Z=X["z"]; XX=X["x"]
def spot(dz): return W(0.8, 0.06, 2.6+dz)
# ---- M1: a mug on its side rolls to a stop (handle), a can rolls on
import math as _m
yaw=_m.degrees(_m.atan2(Z[0],Z[2]))           # world yaw of the playground's +z
def roll(pid, h, lx):
    p0=W(lx, h, 0.6); v=1.0
    # lying on its side: its axis (local y) along the playground's x; rolling along the playground's +z: w = (v/r)·x̂
    c({"cmd":"place","prop":pid,"at":p0,"rot":[0,yaw,90],"v":[Z[i]*v for i in range(3)],"w":[XX[i]*v/h for i in range(3)]})
    time.sleep(4.0); a=at(pid)
    d=_m.dist(a["at"][::2],[p0[0],p0[2]])
    return d, a
md,ma=roll("p0",0.043,0.3); cd,ca=roll("pp_can_0",0.0515,1.3)   # (10-27: the cans are #2½ size now, r 51.5 mm)
print("M1 at 1 m/s on its side: mug rolled", round(md,2), "m, still moving", ma["v"], "| can rolled", round(cd,2), "m, moving", ca["v"])
R["M1 a mug knocked on its side stops short (the handle) - a handle-less can rolls much further"]= md < 0.6 and ma["v"] < 0.05 and cd > md*2
# ---- collisions on the stone floor
def reset(pid, where, rot=[0,0,0]): c({"cmd":"place","prop":pid,"at":where,"rot":rot,"v":[0,0,0],"w":[0,0,0]})
def throw(a, b, speed):
    B=W(0.8, 0.051, 3.0); reset(b, B); time.sleep(1.2)
    A=W(0.8, 0.08, 2.1)
    c({"cmd":"place","prop":a,"at":A,"rot":[0,0,0],"v":[Z[0]*speed,0.25,Z[2]*speed],"w":[0,0,0]}); time.sleep(1.5)
    br=c({"cmd":"impacts","n":6}); 
    return br["broken"], br["judged"][-4:], at(b)["at"], B
def heal():
    # wait out a respawn if anything broke (12 s)
    if c({"cmd":"impacts"})["broken"]: time.sleep(13)
for spd in (9.0, 12.0):
    broken,j,bpos,B=throw("p1","p0",spd); print("M2 %.0f m/s mug->mug broken:" % spd, broken, [ (x["id"],x["dv"],x["eff"]) for x in j if x["kg_other"]>0])
    if spd==12.0: R["M2 a ceramic mug THROWN (12 m/s) at another: BOTH break"]= "p0" in broken and "p1" in broken
    heal()
heal()
broken,j,bpos,B=throw("p1","p0",5.0); print("M3 5 m/s mug->mug broken:", broken, j)
R["M3 at 5 m/s neither breaks"]= "p0" not in broken and "p1" not in broken
heal()
broken,j,bpos,B=throw(bottle,"p0",12.0); moved=math.dist(bpos[::2],[B[0],B[2]]); print("M4 12 m/s bottle->mug broken:", broken, j, " mug moved", round(moved,2))
R["M4 a plastic bottle at 12 m/s: neither breaks, the mug barely moves"]= "p0" not in broken and moved < 0.4
heal()
# ---- drops: carpet vs stone (2.2 m -> 6.6 m/s)
reset("p0",W(-5.2-0.8*3, 2.2, 1.5)); time.sleep(2.0); b1=c({"cmd":"impacts"})["broken"]
print("M5 carpet drop broken:", b1, c({"cmd":"impacts","n":3})["judged"][-2:])
R["M5 dropped 2.2 m onto CARPET: survives"]= "p0" not in b1
reset("p0",W(-5.2, 2.2, 1.5)); time.sleep(2.0); b2=c({"cmd":"impacts"})["broken"]
print("M6 stone drop broken:", b2, c({"cmd":"impacts","n":3})["judged"][-2:])
R["M6 dropped 2.2 m onto STONE: breaks"]= "p0" in b2
# ---- M7 (bug pass 1, 10-27): a mug knocked onto its SIDE comes to rest (it used to chatter ~7 Hz on its handle forever,
# so a claimed cup was never handed back — mp/claim C2). Handle-down-ish drops were the ones that rocked.
heal(); rocked=[]
for a,yaw in [(-132,125),(-146,-170),(-98,160),(-171,15),(-102,-28),(122,20)]:
    c({"cmd":"place","prop":"p1","at":[-6.7,0.82,7.35],"rot":[a,yaw,90],"w":[1.0,0,-1.0]}); t0=time.time(); still=False; run=0
    while time.time()-t0<7.0:                     # still = 1 s of consecutive quiet samples (a rock passes through ω≈0 at each turn)
        q=at("p1"); time.sleep(0.08)
        run = run+1 if (math.sqrt(sum(x*x for x in q["w"]))<0.1 and q["v"]<0.05) else 0
        if run>=12: still=True; break
    if not still: rocked.append((a,yaw))
print("M7 side-drops still rocking after 7 s:", rocked)
R["M7 a mug dropped on its side settles (6 drops, quiet for 1 s within 7 s)"]= not rocked
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

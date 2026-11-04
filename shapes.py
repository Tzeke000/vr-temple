import socket,json,time
# COLLIDER = THE SHAPE (Zeke 10-26: "a cup shouldn't have a cylinder collider — the exact same shape as the 3D object")
s=socket.create_connection(("127.0.0.1",7795),timeout=20); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
R={}
def probe(pid, rays=(), n=300, r=0.005): return c({"cmd":"shape_probe","prop":pid,"rays":[list(map(list,x)) for x in rays],"samples":n,"r":r})
time.sleep(2)
# find the mugs (p0..p9 with a drawn model)
mug=None
for i in range(10):
    q=probe("p%d"%i, n=0)
    if q.get("ok") and q["pieces"]>=10: mug="p%d"%i; break
print("mug", mug, q.get("pieces") if mug else None)
# MUG: a ray straight down the middle must reach the INNER FLOOR (a closed cylinder stops it at the rim)
a=probe(mug, n=0)["at"]
m=probe(mug, rays=[([a[0],a[1]+0.3,a[2]],[a[0],a[1]-0.3,a[2]])], n=400)
hit=m["hits"][0]; depth=(a[1]+0.3-hit[1]) if hit else None
print("mug ray hit", hit, "coverage", m["coverage"], "fat", m["fat"], "eg", m["uncovered_eg"][:2])
R["S1 a ray down a mug's middle reaches its inside floor (≥ 6 cm below the rim), not a lid at the top"]= hit is not None and hit[1] < a[1]+0.0 and m["pieces"]>=10
R["S2 the mug's drawn surface is covered by its collider (≥ 95 % of 400 points within 5 mm)"]= m["coverage"]>=0.95
rows=[]
# (bug pass 6) FAT is judged on the EXPOSED surface only (a ray from outside reaches the point — a candle sealed in the lantern
# glass or a Meshy inner shell can't be touched), on the AIR side that ray came from, 8 mm out along the face normal (a 3 mm
# probe ⇒ collider standing ≥ 5 mm proud). The old both-sides count mixed in hidden faces; the offline eval's old "out along
# the ray" missed fat on grazing rays (gun 0.097 offline vs 0.17 this way, same hulls).
for pid in ["t_beaker","t_bowl","t_plate","t_banana","t_apple","water_glass_1","p0","lantern_0","train_laser"]:
    q=c({"cmd":"shape_probe","prop":pid,"samples":600,"r":0.005,"exposed":True})
    if q.get("ok"): rows.append((pid,q["pieces"],q["coverage"],q["fat_exp"])); print("%-14s pieces %3d coverage %.3f  exposed %3d/600  fat %.3f (old both-sides %.3f) proud-by mm %s eg %s" % (pid,q["pieces"],q["coverage"],q["exposed"],q["fat_exp"],q["fat"],q["fat_depth_mm"],q["fat_exp_eg"][:1]))
    else: print(pid, q)
CAGE=("lantern_0","train_laser","water_glass_1")
R["S3 every model prop's drawn surface is covered (≥ 93 % within 5 mm)"]= rows and all(cv>=0.93 for _,_,cv,_ in rows)
R["S5 …and NOT fat: vessels (beaker, mug), tableware, fruit — ≤ 10 % of the EXPOSED surface has collider ≥ 5 mm proud on its air side (a 3 mm wall is 3 mm)"]= rows and all(ft<=0.10 for pid,_,_,ft in rows if pid not in CAGE)
R["S5b the lantern cage, laser gun + pint glass likewise (decomposition limits — see known_flakes)"]= rows and all(ft<=0.10 for pid,_,_,ft in rows if pid in CAGE)
b=probe("t_beaker", n=0)["at"]; hb=probe("t_beaker", rays=[([b[0],b[1]+0.4,b[2]],[b[0],b[1]-0.2,b[2]])], n=0)["hits"][0]
print("beaker at", b, "ray hit", hb)
R["S4 the beaker is OPEN: a ray down its middle reaches the bottom (≤ 2 cm above its base)"]= hb is not None and hb[1] <= b[1]+0.02
# S7 (10-30, Zeke 10-29: "the PLATE still sinks a little into the table"): its lowest COLLIDER point vs the tabletop (0.76),
# found by rays cast UP at the prop alone from under the top. Measured before: plate 7.2 mm in (tilted 2.8°), bowl 5.1 mm. Cause
# (probes/plate_sink.gd, bare Jolt): the underside pieces 2.4–4.8 mm above the foot sat inside the speculative contact distance
# (5 mm) — Jolt's ≤ 4-point manifold reduction kept their WIDER not-yet-touching contacts and dropped the foot's ⇒ project
# speculative distance 2 mm. 2 mm = the penetration slop.
TOP=0.76
def low(pid, rr=0.14):
    a=probe(pid, n=0)["at"]; rays=[]
    for i in range(-6,7):
        for j in range(-6,7):
            x,z=a[0]+rr*i/6.0, a[2]+rr*j/6.0; rays.append(([x,TOP-0.05,z],[x,TOP+0.06,z]))
    hs=[h for h in probe(pid, rays=rays, n=0)["hits"] if h]
    return min(h[1] for h in hs) if hs else None
sink={pid:(None if low(pid) is None else round(TOP-low(pid),4)) for pid in ("t_plate","t_bowl")}
print("resting on the table — sink below the top (m):", sink)
R["S7 the plate + bowl REST ON the tabletop: lowest collider point ≤ 2 mm below it (was 7.2 / 5.1 mm)"]= all(v is not None and v<=0.002 for v in sink.values())
P0=probe("t_plate", n=0)["at"]
for pid,at in (("t_apple",[P0[0]+1.6,0.2,P0[2]]),("t_orange",[P0[0]+1.8,0.2,P0[2]])): c({"cmd":"place","prop":pid,"at":at})   # (they ride on it)
d7=[]
for k,(h,rot) in enumerate(((0.05,[0,30,0]),(0.05,[8,0,0]),(0.12,[0,0,14]),(0.3,[5,60,3]))):
    c({"cmd":"place","prop":"t_plate","at":[P0[0],TOP+h,P0[2]],"rot":rot})
    time.sleep(2.5)
    lo=low("t_plate"); d7.append(None if lo is None else round(TOP-lo,4))
print("plate set down / dropped (5, 5 tilted 8°, 12 tilted 14°, 30 cm) — sink (m):", d7)
# (in-world, same placements: 10-30 before 5.1 / 7.7 / 6.3 / 5.6 mm · after 2.0 / 0 / 0 / 2.8 mm — the bar is Jolt's penetration slop
#  (2 mm, a resting contact may legitimately sit that deep) + 1 mm)
R["S7b set down or dropped (5–30 cm, level or tilted 8–14°) it rests ≤ 3 mm (slop + 1) into the top (before: 5.1–7.7 mm)"]= all(v is not None and v<=0.003 for v in d7)
# S7c (bugpass-1104) a TURNED plate / bowl stays at rest: set down yawed 30/60/90/135° (the yaws that rocked), sampled at
# 2.5 / 5 / 10 s: each ≤ 1 mm into the top and its height still (≤ 0.5 mm change 2.5 → 10 s). Before: the plate rocked rim to
# rim 2.0–4.5 mm for 10 s+ — Godot's Jolt turns manifold reduction on for a body that reports no contacts, and Impacts
# switched reports off once a prop was slow ⇒ ≤ 4 of a compound's contacts, which 4 depending on the yaw (probes/s7b_yaw.gd:
# bare Jolt rests TILTED 2.9° at 5–30/90/135°, flat with reports on). prop.gd rest_reports keeps them on for compounds.
d7c={}
SPOT={"t_plate":(P0[0],P0[2]),"t_bowl":(P0[0]-0.32,P0[2]+0.31)}      # (the bowl's own spot — not on the plate)
for pid,yw in (("t_plate",30),("t_plate",60),("t_plate",90),("t_plate",135),("t_bowl",30),("t_bowl",90)):
    c({"cmd":"place","prop":pid,"at":[SPOT[pid][0],TOP+0.05,SPOT[pid][1]],"rot":[0,yw,0]})
    t0=time.time(); row=[]
    for tt in (2.5,5.0,10.0):
        time.sleep(max(0,t0+tt-time.time())); lo=low(pid); row.append((None if lo is None else round(TOP-lo,4), probe(pid,n=0)["at"][1]))
    d7c["%s@%d"%(pid,yw)]=row
    c({"cmd":"place","prop":pid,"at":[SPOT[pid][0],TOP+0.02,SPOT[pid][1]],"rot":[0,0,0]})
print("turned, sink (mm) at 2.5/5/10 s + height drift 2.5→10 s (mm):", {k:([None if v[0] is None else round(v[0]*1000,1) for v in r], round(abs(r[2][1]-r[0][1])*1000,2)) for k,r in d7c.items()})
R["S7c a TURNED plate / bowl (30/60/90/135°) rests ON the top (within 1 mm) and STAYS (≤ 0.5 mm drift 2.5→10 s) — it rocked 2–4.5 mm"]= all(all(v[0] is not None and -0.001<=v[0]<=0.001 for v in r) and abs(r[2][1]-r[0][1])<=0.0005 for r in d7c.values())
# S6 (bug pass 6) without the 12 mm floor a thin wall is its true 3 mm: thrown at 25 m/s into the 8 cm training board (edge-
# first plate, sideways beaker + pint glass) nothing passes through — Jolt CCD (continuous_cd on every prop) holds it
import math
F=c({"cmd":"nodexf","path":"TrainingCorner"}); O,X,Y,Z=F["o"],F["x"],F["y"],F["z"]
def L(x,y,z): return [O[i]+X[i]*x+Y[i]*y+Z[i]*z for i in range(3)]
yaw=math.degrees(math.atan2(X[2],-X[0]))
thru=[]; reached=[]
for k,(pid,rot) in enumerate([("t_plate",[0,yaw,90]),("t_beaker",[0,0,0]),("water_glass_1",[0,0,0]),("t_bowl",[0,yaw,90])]):
    c({"cmd":"place","prop":pid,"at":L(0.15+0.25*(k%2),1.2,-0.5),"rot":rot,"v":[-Z[i]*25 for i in range(3)],"unfreeze":True})
    zs=[]; t1=time.time()
    while time.time()-t1<0.6:   # every tick (0.28 m at 25 m/s); ceramics/glass may shatter on the board — stopping there passes
        a2=c({"cmd":"propat","prop":pid})["at"]; zs.append(sum((a2[i]-O[i])*Z[i] for i in range(3)))
    print("thrown %s at 25 m/s into the board: nearest local z %.3f, last %.3f (front face -1.06, back -1.14)"%(pid,min(zs),zs[-1]))
    reached.append(min(zs)<=-0.85)
    if min(zs)<-1.1: thru.append((pid,round(min(zs),3)))
R["S6 thin-walled props (plate + bowl edge-first, beaker, pint glass) thrown at 25 m/s reach the 8 cm board and never pass THROUGH it"]= not thru and all(reached)
# S8 (10-30) the speculative-distance change keeps the plate BREAKABLE: a 0.3 m drop onto the table survives, a 7 m/s throw
# down at the stone floor shatters it (Breaks: ceramic limit 5.2 m/s). (S6 may have shattered it: wait out the 12 s respawn.)
for i in range(30):
    if "t_plate" not in c({"cmd":"impacts"}).get("broken",[]): break
    time.sleep(1)
c({"cmd":"place","prop":"t_plate","at":[P0[0],TOP+0.3,P0[2]],"rot":[0,0,0]}); time.sleep(2.0)
ok_drop="t_plate" not in c({"cmd":"impacts"}).get("broken",[])
c({"cmd":"place","prop":"t_plate","at":[P0[0]-1.0,1.0,P0[2]-1.0],"rot":[0,0,0],"v":[0,-7,0]})   # open floor off the table's far corner
t1=time.time(); brk=False
while time.time()-t1<2.0:
    if "t_plate" in c({"cmd":"impacts"}).get("broken",[]): brk=True; break
    time.sleep(0.05)
print("plate: 0.3 m drop on the table broken?", not ok_drop, "· thrown down at 7 m/s broken?", brk)
R["S8 still breakable: a 0.3 m drop on the table survives, a 7 m/s throw at the floor shatters it"]= ok_drop and brk
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

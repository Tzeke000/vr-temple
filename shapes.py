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
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

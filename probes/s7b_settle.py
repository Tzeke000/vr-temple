# S7b look (bugpass-1101): the plate after each S7b placement, read over time (is 3.1 mm at 2.5 s a settle or a rest?)
import socket,json,time,sys
s=socket.create_connection(("127.0.0.1",7795),timeout=20); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def probe(pid, rays=(), n=0): return c({"cmd":"shape_probe","prop":pid,"rays":[list(map(list,x)) for x in rays],"samples":n,"r":0.005})
TOP=0.76
def low(pid, rr=0.14, k=6):
    a=probe(pid)["at"]; rays=[]
    for i in range(-k,k+1):
        for j in range(-k,k+1):
            x,z=a[0]+rr*i/k, a[2]+rr*j/k; rays.append(([x,TOP-0.05,z],[x,TOP+0.06,z]))
    hs=[h for h in probe(pid, rays=rays)["hits"] if h]
    if not hs: return None
    lo=min(hs,key=lambda h:h[1]); hi=max(h[1] for h in hs)
    return round(TOP-lo[1],4), round(hi-lo[1],4), [round(v-w,3) for v,w in zip(lo,a)]
time.sleep(2)
P0=probe("t_plate")["at"]
for pid,at in (("t_apple",[P0[0]+1.6,0.2,P0[2]]),("t_orange",[P0[0]+1.8,0.2,P0[2]])): c({"cmd":"place","prop":pid,"at":at})
for h,rot in ((0.05,[0,30,0]),(0.05,[8,0,0]),(0.12,[0,0,14]),(0.3,[5,60,3]),(0.3,[5,60,3]),(0.3,[0,0,0]),(0.3,[5,0,3]),(0.2,[5,60,3])):
    c({"cmd":"place","prop":"t_plate","at":[P0[0],TOP+h,P0[2]],"rot":rot})
    out=[]
    t0=time.time()
    for tt in (1.0,2.5,5.0,10.0):
        time.sleep(max(0,t0+tt-time.time())); out.append((tt,low("t_plate"),round(probe("t_plate")["at"][1]-TOP,4)))
    print(h,rot,out,flush=True)
# fine grid at the end (is the 2.3 cm grid missing a deeper point?)
print("fine k=20:", low("t_plate", k=20))

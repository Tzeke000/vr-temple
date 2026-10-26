import socket,json,time,math
# MATERIALS (Zeke 10-26: "the physics engine does the work; real material data"): a ball dropped 1 m onto the stone floor must
# rebound to ~e² of the drop, e = the material's measured coefficient of restitution (materials.json)
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def Y(i):
    r=c({"cmd":"call","prop":i,"method":"get","args":["global_position"]})["ret"]
    return float(r.strip("()").split(",")[1])
c({"cmd":"omniscient","on":True}); c({"cmd":"warp","to":[-8.0,1.5,11.5]}); time.sleep(0.5)
R={}
cases=[("pp_ball_bouncy",0.80),("pp_ball_metal",0.45),("pp_ball_stone",0.75),("range_ball_0",0.80)]
import sys
x0,z0=(float(sys.argv[1]),float(sys.argv[2])) if len(sys.argv)>2 else (0.0,6.0)   # open stone floor (measured clear)
for k,(pid,e) in enumerate(cases):
    kg=float(c({"cmd":"call","prop":pid,"method":"get","args":["mass"]})["ret"])
    floor=0.0
    c({"cmd":"place","prop":pid,"at":[x0,1.5,z0]}); time.sleep(0.02)
    ys=[]; t0=time.time()
    while time.time()-t0<2.2:
        ys.append(Y(pid)); time.sleep(0.01)
    i=0                                               # the FIRST contact: first sample after which it rises
    while i < len(ys)-2 and not (ys[i+1] > ys[i] + 0.002): i += 1
    low=ys[i]; j=i
    while j < len(ys)-1 and ys[j+1] >= ys[j] - 0.002: j += 1      # climb to the first apex
    after=max(ys[i:j+1])
    drop=1.5-low; reb=after-low                      # heights measured from the contact (lowest centre) height
    ratio=reb/max(drop,1e-3)
    print("%-16s kg %.2f  drop %.2f m  rebound %.2f m  ratio %.2f  (e²=%.2f)" % (pid,kg,drop,reb,ratio,e*e))
    R["MB %s rebounds ~e² (%.2f ±0.15)" % (pid,e*e)] = abs(ratio-e*e) <= 0.15
    c({"cmd":"place","prop":pid,"at":[x0+3.0+k*0.6,0.5,z0+2.0]}); time.sleep(0.3)   # out of the way
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

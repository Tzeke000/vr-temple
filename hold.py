import socket,json,time,sys
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def ev(): return [e for e in c({"cmd":"events"})["events"] if e["type"].startswith("holdtest")]
def run(pid, mk, throw=(0,0,0), wait=None):
    c({"cmd":"holdtest","prop":pid,"path":[],"throw":[0,0,0]}); time.sleep(0.5)
    g=[e for e in ev() if e["type"]=="holdtest_grab"][-1]; at=g["at"]
    if isinstance(at,str): at=[float(x) for x in at.strip("()").split(",")]
    path=mk(at)
    c({"cmd":"holdtest","prop":pid,"path":path,"throw":list(throw)})
    time.sleep(wait or (sum(max(p[3],0.05)+0.5 for p in path)+1.5))
    out=ev(); i=max(k for k,e in enumerate(out) if e["type"]=="holdtest_grab")
    print("==",pid); [print("  ",e) for e in out[i:]]
pid=sys.argv[1] if len(sys.argv)>1 else "all"
# 1. glass: lift 25 cm, then push the hand 15 cm BELOW where it sat (into the table) -> glass must stay on the table
run("water_glass_0", lambda a:[[a[0],a[1]+0.29,a[2],0.5],[a[0],a[1]-0.11,a[2],0.6],[a[0],a[1]+0.29,a[2],0.4]])
# 2. stone ball + boulder: lift 40 cm and hold -> sag / slip
run("pp_ball_stone", lambda a:[[a[0],a[1]+0.44,a[2],0.6]])
run("pp_boulder", lambda a:[[a[0],a[1]+0.44,a[2],0.8]])
# 3. crate: lift, teleport the rig 3 m, then throw 14 m/s
run("pp_crate_0", lambda a:[[a[0],a[1]+0.5,a[2],0.5],[3,0,0,0]], throw=(0,3,14))
run("pp_throw_0", lambda a:[[a[0],a[1]+0.5,a[2],0.5]], throw=(0,3,14))

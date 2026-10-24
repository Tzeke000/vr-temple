import socket,json,time,re,sys
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
c({"cmd":"warp","to":[-8.4,1.6,-2.0]}); time.sleep(0.6)
n0=len(re.findall(r"\[range\] target", open("/tmp/iris_phys/boot.log").read()))
for tgt,draw in (([-17.0,1.15,-2.7],0.55),([-14.0,1.3,-1.4],0.05)):
    print(c({"cmd":"nocktest","at":tgt,"draw":draw})); time.sleep(2.5)
    print("  events", [e for e in c({"cmd":"events"})["events"] if e["type"].startswith("nocktest")])
print("targets", re.findall(r"\[range\] target \d+ down \(\w+\)|SCRIPT ERROR.*", open("/tmp/iris_phys/boot.log").read())[n0:])

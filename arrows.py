import socket,json,time,re
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
c({"cmd":"warp","to":[-8.6,1.6,-2.0]}); time.sleep(0.6)
n0=len(re.findall(r"\[range\] target", open("/tmp/iris_phys/boot.log").read()))
for tgt in ([-14.0,1.3,-1.4],[-17.0,1.4,-2.7],[-20.0,1.6,-1.6],[-23.0,1.85,-2.5]):
    print(c({"cmd":"arrow","at":tgt})); time.sleep(0.8)
time.sleep(1)
print(re.findall(r"\[range\] target \d+ down \(\w+\)", open("/tmp/iris_phys/boot.log").read())[n0:])

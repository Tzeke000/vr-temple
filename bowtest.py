import socket,json,time,re
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
c({"cmd":"warp","to":[-8.6,1.6,-2.0]}); time.sleep(0.5)
print(c({"cmd":"bowtest","at":[-14.0,1.3,-1.4]})); time.sleep(3)
print(re.findall(r"\[range\] target \d+ down \(\w+\)|SCRIPT ERROR.*", open("/tmp/iris_phys/boot.log").read()))

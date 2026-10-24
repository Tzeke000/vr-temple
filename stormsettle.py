import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
c({"cmd":"action","name":"prop_storm"})
for t in (15,30):
    time.sleep(15); aw=[k for k,v in c({"cmd":"allprops"})["props"].items() if not v[3]]; print("%d s after a storm, awake:"%t, len(aw), aw[:10])

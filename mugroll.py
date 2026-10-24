import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
a=c({"cmd":"propat","prop":"p1"})["at"]
c({"cmd":"kick","prop":"p1","at":[a[0],a[1]+0.05,a[2]],"j":[0.25,0,0.05]}); time.sleep(1.0)
ws=[]
for k in range(4):
    b=c({"cmd":"propat","prop":"p1"}); ws.append(round((b["w"][0]**2+b["w"][2]**2)**0.5,2)); time.sleep(0.4)
print("roll w over 1.6 s:", ws)

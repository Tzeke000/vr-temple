import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def bad():
    return [p for p in c({"cmd":"chess","op":"pieces"})["pieces"] if abs(p[2])>0.01 or p[3]<0.99 or p[4]>0.05]
print("at start, off/odd:", bad())
time.sleep(3); print("after 3 s idle:", bad())
c({"cmd":"warp","to":[5.0,1.5,11.4]}); time.sleep(3); print("after warp near:", bad())
c({"cmd":"chess","op":"move","from":"e2","to":"e4"})
for i in range(12):
    time.sleep(0.7); b=bad(); print(round(i*0.7,1), len(b), b[:4])
print(c({"cmd":"events"})["events"][-3:])

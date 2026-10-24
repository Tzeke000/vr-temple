import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def wait():
    t=time.time()
    while time.time()-t<20:
        time.sleep(0.4); e=[x for x in c({"cmd":"events"})["events"] if x["type"].startswith("chess")]
        if e: return e
c({"cmd":"warp","to":[5.0,1.5,11.4]}); time.sleep(0.5)
c({"cmd":"chess","op":"move","from":"e2","to":"e4"}); print(wait())
c({"cmd":"chess","op":"move","from":"d7","to":"d5"}); print(wait())
c({"cmd":"chess","op":"move","from":"e4","to":"d5"})
for i in range(45):
    time.sleep(0.2)
    P={p[0]:p for p in c({"cmd":"chess","op":"pieces"})["pieces"]}; st=c({"cmd":"state"})["body"]
    w=P["chess_e2"]; b=P["chess_d7"]
    print(round(i*0.2,1), "wP", w[1], w[2], w[3], "| bP", b[1], b[2], b[3], "| L", st["hands"]["L"], st["held"]["L"], "R", st["hands"]["R"], st["held"]["R"])
print(c({"cmd":"events"})["events"][-4:])

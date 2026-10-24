import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
b=c({"cmd":"chess","op":"board"}); print("board pieces", len(b["board"]), b["board"].get("e2"), b["board"].get("e7"), b["turn"])
c({"cmd":"warp","to":[5.0,1.5,11.4]}); time.sleep(0.5)
def mv(a,z):
    r=c({"cmd":"chess","op":"move","from":a,"to":z}); print("move",a,z,r)
    t=time.time()
    while time.time()-t<30:
        time.sleep(0.5)
        e=[x for x in c({"cmd":"events"})["events"] if x["type"].startswith("chess") or x["type"] in ("grab_failed",)]
        if e: print("   ", e, round(time.time()-t,1),"s"); return e
    print("   timeout")
mv("e2","e4"); mv("d7","d5"); mv("e4","d5")
b=c({"cmd":"chess","op":"board"}); print("moves", b["moves"], "turn", b["turn"], "count", len(b["board"]), "d5", b["board"].get("d5"), "e4", b["board"].get("e4"))

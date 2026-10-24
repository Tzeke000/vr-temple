import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
c({"cmd":"omniscient","on":True})
c({"cmd":"warp","to":[5.0,1.5,11.4]}); time.sleep(0.8)
b0=c({"cmd":"chess","op":"board"}); print("pieces", len(b0["board"]))
st=c({"cmd":"state"}); P={p["id"]:p["at"] for p in st["props_near"]}; print("e2 pawn", P.get("chess_e2"), "e1 king", P.get("chess_e1"), "me", st["me"])
r=c({"cmd":"chess","op":"move","from":"e2","to":"e4"})
for i in range(28):
    time.sleep(0.3); st=c({"cmd":"state"}); b=st["body"]; P={p["id"]:p["at"] for p in st["props_near"]}
    print(round(i*0.3,1), "me", st["me"], "R", b["hands"]["R"], "held", b["held"]["R"], "pawn", P.get("chess_e2"), "n_board", len(c({"cmd":"chess","op":"board"})["board"]))
print(c({"cmd":"events"}))

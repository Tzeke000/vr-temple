import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=6); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
c({"cmd":"omniscient","on":True})
c({"cmd":"warp","to":[-6.45,1.25,7.35]}); time.sleep(0.8)
P={p["id"]:p for p in c({"cmd":"state"})["props_near"]}; b=P["p4"]["at"]; print("block",b)
c({"cmd":"look","at":b})
print(c({"cmd":"hand","side":"R","to":[b[0]+0.3,0.84,b[2]+0.3],"push":True}))
for i in range(8):
    time.sleep(0.25); st=c({"cmd":"state"}); P={p["id"]:p for p in st["props_near"]}
    print(st["body"]["hands"]["R"], P["p4"]["at"], st["body"]["blocked_by"])
print(c({"cmd":"events"}))
# crate
c({"cmd":"warp","to":[-7.9,1.6,7.4]}); time.sleep(0.5)
P={p["id"]:p for p in c({"cmd":"state"})["props_near"]}; x=P["p10"]["at"]; c({"cmd":"look","at":x})
c({"cmd":"hand","side":"R","to":x}); time.sleep(1.5); st=c({"cmd":"state"})
print("crate", x, "hand", st["body"]["hands"]["R"], c({"cmd":"events"}))

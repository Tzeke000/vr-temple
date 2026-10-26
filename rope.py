import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def at(p): return c({"cmd":"propat","prop":p})
time.sleep(2)
b0=at("jg_bag"); print("bag at rest:", b0)
time.sleep(1.0); b0b=at("jg_bag")
# (10-26 real rope: the constraint cancels each tick's gravity, so the reported speed isn't 0 — but the bag doesn't MOVE)
R={"R1 bag hangs still after boot (moves < 5 mm in 1 s)": math.dist(b0["at"], b0b["at"]) < 0.005}
J=c({"cmd":"joints"})["joints"]
X=[0.7071,0,0.7071]; Z=[-0.7071,0,0.7071]
c({"cmd":"kick","prop":"jg_bag","j":[Z[0]*60,0,Z[2]*60]})
ds=[]; xs=[]
for k in range(16):
    time.sleep(0.25); a=at("jg_bag")["at"]; ds.append(round(math.dist(a,b0["at"]),2)); xs.append(round((a[0]-b0["at"][0])*Z[0]+(a[2]-b0["at"][2])*Z[2],2))
print("swing offset along the punch:", xs)
R["R2 a punch swings it (and it comes back)"]= max(xs) > 0.3 and min(xs) < 0.05
time.sleep(6); a=at("jg_bag"); print("later:", a)
R["R3 rope holds it (no stretch / no fall)"]= abs(a["at"][1]-b0["at"][1]) < 0.15
# R4 (10-26, field test "rigid rods"): a ROPE only pulls — punch the bag straight UP (3 m/s) and it rises ~v²/2g = 0.46 m
# and drops back onto the rope (a rigid rod would not let it rise at all)
time.sleep(2); b1=at("jg_bag")["at"]
c({"cmd":"kick","prop":"jg_bag","j":[0,75,0]})
ys=[]
for k in range(30): time.sleep(0.05); ys.append(at("jg_bag")["at"][1]-b1[1])
print("rise after an upward punch:", [round(y,2) for y in ys[:16]])
time.sleep(2); a2=at("jg_bag")["at"]
R["R4 punched UP it rises (rope goes slack, 0.25-0.6 m) and settles back on the rope"]= 0.25 <= max(ys) <= 0.6 and abs(a2[1]-b1[1]) < 0.06
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

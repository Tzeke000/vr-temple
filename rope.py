import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def at(p): return c({"cmd":"propat","prop":p})
time.sleep(2)
b0=at("jg_bag"); print("bag at rest:", b0)
R={"R1 bag hangs still after boot": b0["v"] < 0.02}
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
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

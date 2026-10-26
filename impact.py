import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def at(p): return c({"cmd":"propat","prop":p})
R={}
def drop(pid, h=0.5, v=(0,0,0)):
    a=at(pid)["at"]; n0=c({"cmd":"impacts"})["count"]
    c({"cmd":"place","prop":pid,"at":[a[0],a[1]+h,a[2]],"v":list(v)}); time.sleep(1.6)
    r=c({"cmd":"impacts","n":6}); return [x for x in r["heard"]][-(r["count"]-n0):] if r["count"]>n0 else []
for pid,mat in [("water_glass_0","glass"),("pp_ball_metal","metal"),("pp_ball_foam","foam"),("pp_crate_5","wood"),("p0","ceramic")]:
    h=drop(pid); print(pid, h)
    # (10-26 real materials: the glass dropped before still bounces — real e 0.85 — so match THIS prop's sounds by mass)
    kg=c({"cmd":"call","prop":pid,"method":"get","args":["mass"]}).get("ret")
    mine=[x for x in h if kg is None or abs(float(x.get("kg",0))-float(kg))<0.01]
    R[f"I {pid} drop -> {mat} sound"]= len(mine)>0 and mine[0]["mat"]==mat
# a ball resting on the floor makes no sound
time.sleep(2); n0=c({"cmd":"impacts"})["count"]; time.sleep(2); R["I quiet at rest"]= c({"cmd":"impacts"})["count"]==n0
# rolling: same push, rubber vs metal ball on the floor
def roll(pid):
    a=at(pid)["at"]; base=[a[0],0.0,a[2]]
    c({"cmd":"place","prop":pid,"at":[a[0],a[1]+0.02,a[2]],"v":[2.0,0,0]}); time.sleep(0.3)
    a0=at(pid)["at"]; time.sleep(6); a1=at(pid); return round(math.dist(a0[::2],a1["at"][::2]),2), a1["v"]
rr=roll("pp_ball_bouncy"); rm=roll("pp_ball_metal"); rf=roll("pp_ball_foam"); print("rolled 6 s: bouncy",rr,"metal",rm,"foam",rf)
R["R metal rolls farther than foam"]= rm[0]>rf[0]
R["R foam has stopped"]= rf[1]<0.05
# spin: a crate spun on the floor slows down
a=at("pp_ball_stone")["at"]; c({"cmd":"place","prop":"pp_ball_stone","at":[a[0],a[1]+0.01,a[2]],"w":[0,10,0]}); time.sleep(0.2); w0=at("pp_ball_stone")["w"][1]; time.sleep(3); w1=at("pp_ball_stone")["w"][1]
print("ball spin", w0, "->", w1); R["S spun ball slows"]= abs(w1)<abs(w0)*0.5
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

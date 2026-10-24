import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
res={}
for pid,spot in [("pp_ball_stone",[2.0,0.13,-8.0]),("pp_ball_plastic",[2.0,0.12,-9.5])]:
    c({"cmd":"place","prop":pid,"at":spot}); time.sleep(1.0)
    a=c({"cmd":"propat","prop":pid})["at"]
    c({"cmd":"place","prop":pid,"at":a,"v":[3.0,0,0]}); time.sleep(0.7)
    res[pid]=c({"cmd":"propat","prop":pid})["v"]/3.0
r=res["pp_ball_plastic"]/res["pp_ball_stone"]; print("solid",round(res["pp_ball_stone"],3),"hollow",round(res["pp_ball_plastic"],3),"ratio",round(r,3),"theory 0.840 (3/5 ÷ 5/7)")
ok=abs(res["pp_ball_stone"]/0.714-1)<0.1 and abs(res["pp_ball_plastic"]/0.6-1)<0.1 and res["pp_ball_stone"]-res["pp_ball_plastic"]>0.08
print("RESULTS\n"+("PASS" if ok else "FAIL"),"H1 hollow ball keeps ~3/5, solid ~5/7 of a slide when it starts rolling (within 10%: real air drag takes a bit, more from the light one)")

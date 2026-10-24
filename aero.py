import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def throw(pid, v, w=(0,0,0), z=-20.0):
    start=[0.0,1.6,z]
    c({"cmd":"place","prop":pid,"at":start,"v":list(v),"w":list(w)})
    pts=[]
    for k in range(40):
        time.sleep(0.05); a=c({"cmd":"propat","prop":pid})["at"]; pts.append(a)
        if a[1] < 0.35 and k>3: break
    end=pts[-1]; return round(end[0]-start[0],2), round(end[2]-start[2],2)
R={}
xs,_=throw("pp_ball_stone",(12,2,0),z=-20); xp,_=throw("pp_ball_plastic",(12,2,0),z=-23)
print("12 m/s throw, landing distance: stone",xs,"plastic (light, hollow)",xp)
R["A1 air drag: the light hollow ball lands shorter than the stone ball"]= xp < xs - 0.3
xn,zn=throw("pp_ball_plastic",(12,2,0),(0,0,0),z=-26); xb,zb=throw("pp_ball_plastic",(12,2,0),(0,0,40),z=-29)
print("plastic ball no spin",xn,zn,"| backspin (lift)",xb,zb)
R["A2 Magnus: backspin carries it farther (lift)"]= xb > xn + 0.3
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def at(p): return c({"cmd":"propat","prop":p})["at"]
st=[at("pp_lane_ball_%d"%i) for i in range(4)]
c({"cmd":"action","name":"lanes_test"}); time.sleep(0.3)
st=[at("pp_lane_ball_%d"%i) for i in range(4)]
time.sleep(4)
d=[round(math.dist(st[i][::2], at("pp_lane_ball_%d"%i)[::2]),2) for i in range(4)]
print("4 s after the same push — stone, ice, grass, carpet:", d)
R={"L1 grass stops it soonest": d[2] < d[3] < d[0], "L2 carpet stops it well short of stone": d[3] < d[0]*0.5, "L3 on ice it slides far (no grip)": d[1] > d[3]*2}
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

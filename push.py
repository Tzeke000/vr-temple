import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
R={}; out={}
# floor-level props: put a cup / ball on the floor in open space first
spots={"p0":[2.0,0.1,-6.0],"pp_crate_5":[4.0,0.25,-6.0],"pp_boulder":[6.5,0.6,-6.0],"pp_ball_foam":[9.0,0.2,-6.0]}
for pid,at in spots.items(): c({"cmd":"place","prop":pid,"at":at})
time.sleep(2.5)
for pid in spots:
    c({"cmd":"pushtest","prop":pid,"speed":1.4,"secs":1.5}); time.sleep(2.6)
    e=[x for x in c({"cmd":"events"})["events"] if x["type"]=="pushtest"][-1]; out[pid]=e; print(e)
R["P1 cup nudged along at ~walking pace (not launched)"]= 0.6 < out["p0"]["vmax"] < 3.0
R["P2 13 kg crate gets pushed"]= out["pp_crate_5"]["moved"] > 0.3
R["P3 139 kg boulder (a ball: rolls easily) is never launched past the walker"]= out["pp_boulder"]["vmax"] < 1.4 * 1.25
R["P4 foam ball not launched"]= out["pp_ball_foam"]["vmax"] < 3.5
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

import socket,json
s=socket.create_connection(("127.0.0.1",7795),timeout=20); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
R={}
for pid in ["jg_door","jg_lever","range_bow_0","pp_lane_ball_0","pp_can_0","pp_crate_0","range_arrow_0"]:
    r=c({"cmd":"griptest","prop":pid}); print(pid, r)
    if pid in ("jg_door","jg_lever","range_bow_0"):
        R[f"G1 {pid}: a hand near the grip slides onto it, wrist angle kept"]= r.get("near_point") and r.get("slid_to_grip_m",1)<0.005 and r.get("wrist_kept")
        R[f"G2 {pid}: a hand far away grabs where it is"]= r.get("far_point") is False
def v2(t): return [float(x) for x in t.strip("()").split(",")]
door=c({"cmd":"griptest","prop":"jg_door"}); ball=c({"cmd":"griptest","prop":"pp_lane_ball_0"}); crate=c({"cmd":"griptest","prop":"pp_crate_0"}); can=c({"cmd":"griptest","prop":"pp_can_0"})
# (10-27: the range cans are #2½ food cans now, 103 mm across — a hand can't wrap that like a 66 mm soda can; it's held open,
#  the prop.gd rule: a cylinder > 5 cm radius = a jar-sized open hold)
R["G3 fingers: ball rounded, a 10 cm can held open (jar-sized), crate open"]= v2(ball["curl_free"])[0]<0.7 and v2(can["curl_free"])[0]<0.5 and v2(crate["curl_free"])[0]<0.5
R["G4 a grip's own finger shape applies on it"]= abs(v2(door["curl_on_grip"])[0]-0.8)<1e-3
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

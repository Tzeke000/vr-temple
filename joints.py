import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def J(): return c({"cmd":"joints"})["joints"]
def at(p): return c({"cmd":"propat","prop":p})
R={}
j0=J(); print("rest:", json.dumps(j0))
R["J0 all at rest after boot"]= all(j0[k]["w"]<0.05 for k in ["jg_door","jg_seesaw","jg_swing"])
# DOOR: spin it hard about vertical
d0=at("jg_door"); c({"cmd":"place","prop":"jg_door","at":d0["at"],"w":[0,-6,0]}); time.sleep(2.5)   # (10-27: the door opens ONE way, about −Y; +Y is into its jamb stop)
j=J(); d1=at("jg_door"); print("door:", j["jg_door"], "origin moved", round(math.dist(d0["at"],d1["at"]),3))
R["J1 door swings about its hinge (origin stays put)"]= math.dist(d0["at"],d1["at"])<0.03 and abs(j["jg_door"]["rot_deg"][1]-j0["jg_door"]["rot_deg"][1])>20
R["J2 door stays within its 100° limit"]= abs(((j["jg_door"]["rot_deg"][1]-j0["jg_door"]["rot_deg"][1]+180)%360)-180) <= 106
# SEESAW: drop the crate on one end
ss=at("jg_seesaw")["at"]; print("seesaw at", ss)
X=[0.7071,0,0.7071]   # the garden's local X axis in the world (it's turned -45°)
def spin(p,k): a=at(p)["at"]; c({"cmd":"place","prop":p,"at":a,"w":[k*X[0],0,k*X[2]]})
spin("jg_seesaw",4); time.sleep(1.5); j=J(); print("seesaw:", j["jg_seesaw"])
R["J3 seesaw tips to its ~16° stop"]= 12 <= abs(j["jg_seesaw"]["rot_deg"][0]) <= 18
Z=[-0.7071,0,0.7071]   # the garden's local Z (toward the visitors)
s0=at("jg_swing")["at"]
c({"cmd":"kick","prop":"jg_swing","at":[s0[0],s0[1]-1.85,s0[2]],"j":[Z[0]*12,0,Z[2]*12]}); xs=[]
for k in range(14): time.sleep(0.25); xs.append(J()["jg_swing"]["rot_deg"][0])
print("swing angle over 3.5 s:", xs)
R["J4 swing swings back and forth (pendulum)"]= max(xs)>15 and min(xs)<-15
time.sleep(4); sr=J()["swing_ropes"] if "swing_ropes" in J() else c({"cmd":"joints"})["joints"].get("swing_ropes")
print("swing ropes after the swing:", sr)
R["J5 swing hangs from its bar on 2 real ropes (10-26): never stretched > 3 cm, seat back below the bar"]= sr is not None and sr["n"]==2 and sr["max_over"] < 0.03 and sr["seat_y"] < sr["bar_y"] - 1.5
L0=at("jg_lever")["at"]; knob=[L0[0],L0[1]+0.57,L0[2]]
c({"cmd":"kick","prop":"jg_lever","at":knob,"j":[Z[0]*4,0,Z[2]*4]}); time.sleep(1.0); j=J(); print("lever:", j["lever_deg"], "lamp", j["lamp_on"])
R["J6 lever pulled -> lamp on"]= j["lamp_on"] and j["lever_deg"]>25
c({"cmd":"kick","prop":"jg_lever","at":knob,"j":[-Z[0]*10,0,-Z[2]*10]}); time.sleep(1.0); j=J(); print("lever back:", j["lever_deg"], "lamp", j["lamp_on"])
R["J7 lever pushed back -> lamp off"]= (not j["lamp_on"]) and j["lever_deg"]<-25
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

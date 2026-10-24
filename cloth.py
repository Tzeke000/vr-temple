import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=10); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def v(t): return [float(x) for x in str(t).strip("()").split(",")]
def at(p): return c({"cmd":"propat","prop":p})["at"]
time.sleep(3)
C=c({"cmd":"cloth"})["cloth"]; print({k:(v["points"], [round(a,2) for a in v3], round(v["lowest"],2)) for k,v in C.items() for v3 in [v["centre"] if isinstance(v["centre"],list) else [float(x) for x in str(v["centre"]).strip("()").split(",")]]})
R={}
R["C1 4 cloths exist and hang (no NaN, nothing fell to the floor)"]= len(C)>=4 and all(not math.isnan(x["lowest"]) and x["lowest"]>0.05 for x in C.values())
# fan: flag centre with fan off vs on
F=c({"cmd":"fields"})["fields"]
flag0=v(C["Flag"]["centre"])
z=F["z"]; L=F["lever"]; knob=[L[0],L[1]+0.5,L[2]]
c({"cmd":"kick","prop":"ff_fan_lever","at":knob,"j":[z[0]*4,0,z[2]*4]}); time.sleep(2.5)
F2=c({"cmd":"fields"})["fields"]
flag1=v(c({"cmd":"cloth"})["cloth"]["Flag"]["centre"]); d=F["fan_d"]
moved=[flag1[i]-flag0[i] for i in range(3)]; along=sum(moved[i]*d[i] for i in range(3))
print("fan on:", F2["fan_on"], " flag centre moved", [round(a,2) for a in moved], "along jet", round(along,2))
R["C2 fan on -> the flag streams out along the jet"]= F2["fan_on"] and along > 0.08
# curtain: a ball rolled through it pushes cloth points, keeps most of its speed (one-way)
cu=v(C["Curtain"]["centre"])
b0=[cu[0], 1.0, cu[2]+1.2]
# direction: toward the curtain along its normal; find normal by trying z then x
c({"cmd":"place","prop":"pp_throw_0","at":b0,"v":[0,0,0]}); time.sleep(0.2)
c({"cmd":"place","prop":"pp_throw_0","at":b0,"v":[0,0.6,-3.0]}); 
lo=[]
for k in range(8):
    time.sleep(0.1); cc=v(c({"cmd":"cloth"})["cloth"]["Curtain"]["centre"]); lo.append(cc[2])
b1=at("pp_throw_0"); print("ball", [round(a,2) for a in b0], "->", [round(a,2) for a in b1], " curtain centre z over time", [round(a,3) for a in lo])
R["C3 the ball went THROUGH the curtain (not stopped)"]= b1[2] < cu[2]-0.3
R["C4 the curtain got pushed (its centre moved)"]= max(abs(a-cu[2]) for a in lo) > 0.01
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

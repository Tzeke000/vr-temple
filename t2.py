import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=6); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def st(): return c({"cmd":"state"})
def props(): return {p["id"]:p for p in st()["props_near"]}
def ev(): return c({"cmd":"events"})["events"]
W=time.sleep; D=math.dist; R={}
c({"cmd":"omniscient","on":True})
# T6 reach-grab the mug, lift, throw (cap)
c({"cmd":"warp","to":[-6.9,1.4,7.0]}); W(0.6); ev()
mug=props()["p0"]; c({"cmd":"look","at":mug["at"]})
r=c({"cmd":"grab","side":"R","prop":"p0"}); print("T6 grab", r); W(2)
e=ev(); g=[x for x in e if x["type"] in ("grabbed","grab_failed")]; print("   ", g, "mug moved before grab?")
R["T6 reach-grab"]= any(x["type"]=="grabbed" for x in g)
c({"cmd":"hand","side":"R","to":[-6.7,1.7,6.8]}); W(1.2); m=props()["p0"]["at"]; print("T6 lifted", m); R["T6 lift"]=m[1]>1.3
r=c({"cmd":"release","side":"R","throw":[0,2,-30]}); print("T6 throw", r); R["T6 throw capped (16 m/s shared cap)"]= 15<r.get("thrown_mps",0)<=16.01
# T7 push: hand beside block at its height, then push through it
W(1.5); c({"cmd":"warp","to":[-6.55,1.25,7.35]}); W(0.6)
P=props(); B={k:v["at"] for k,v in P.items() if v["material"]=="wood" and v["kg"]<1}; print("blocks", B)
b=P["p4"]["at"]; c({"cmd":"look","at":b})
c({"cmd":"hand","side":"R","to":[b[0]-0.25,0.87,b[2]]}); W(1.2); print("   hand beside", st()["body"]["hands"]["R"])
P=props(); m0=max(D(P[k]["at"],B[k]) for k in B); print("T7 reaching beside moved", round(m0,3))
c({"cmd":"hand","side":"R","to":[b[0]+0.15,0.87,b[2]]}); W(1.2); P=props(); m1=max(D(P[k]["at"],B[k]) for k in B); print("T7 no-push into it moved", round(m1,3), st()["body"]["hands"]["R"])
c({"cmd":"hand","side":"R","to":[b[0]-0.25,0.87,b[2]]}); W(1.2); print("   back beside", st()["body"]["hands"]["R"])
c({"cmd":"hand","side":"R","to":[b[0]+0.2,0.87,b[2]],"push":True}); W(1.2); P=props(); m2=max((D(P[k]["at"],B[k]) if k in P else 9.0) for k in B); print("T7 push moved", round(m2,3), st()["body"]["hands"]["R"], {k:P[k]["at"] for k in B if k in P})
R["T7 no push = no move"]= m1<0.01; R["T7 push moves light, gently"]= 0.05<m2<1.6
c({"cmd":"hand","side":"R","rest":True})
# T10 heavy crate refused; T11 out of reach refused
c({"cmd":"warp","to":[-7.9,1.6,7.3]}); W(0.5)
r=c({"cmd":"grab","side":"R","prop":"p10"}); print("T10 crate 13 kg now liftable", r); R["T10 13 kg crate ok (stronger)"]= r["ok"]
c({"cmd":"hand","side":"R","rest":True}); W(1)
# T12 two-handed: a 33 kg stone block — one hand only drags, both hands lift
c({"cmd":"warp","to":[-3.0,0.75,5.95]}); W(0.5)
c({"cmd":"build","op":"spawn","data":{"kind":"box","material":"stone","at":[-3.0,0.2,5.4]}}); W(1.0)
bl=[b for b in st()["builds_near"]][0]; c({"cmd":"build","op":"edit","data":{"id":bl["id"],"scale":[0.8,0.8,0.8]}}); W(1.5)
bl=[b for b in st()["builds_near"]][0]; print("block", bl)
r=c({"cmd":"grab","side":"R","prop":bl["id"]}); W(2.5); print("T12 one hand", r, [e["type"] for e in c({"cmd":"events"})["events"] if "grab" in e["type"]])
me=st()["me"]; c({"cmd":"hand","side":"R","to":[me[0]+0.1,me[1]+0.05,me[2]-0.45]}); W(2); y1=[b for b in st()["builds_near"] if b["id"]==bl["id"]][0]["at"][1]; print("   one-hand height", y1)
r=c({"cmd":"grab","side":"L","prop":bl["id"]}); W(2.5); print("   second hand", r)
c({"cmd":"hand","side":"R","to":[me[0]+0.1,me[1]+0.05,me[2]-0.45]}); c({"cmd":"hand","side":"L","to":[me[0]-0.1,me[1]+0.05,me[2]-0.45]}); W(2.5)
y2=[b for b in st()["builds_near"] if b["id"]==bl["id"]][0]["at"][1]; print("   two-hand height", y2)
R["T12 one hand drags, both lift"]= y1<0.2 and y2>y1+0.15
c({"cmd":"release","side":"R"}); c({"cmd":"release","side":"L"})
# T13 boulder too heavy for both hands
c({"cmd":"warp","to":[11.1,1.0,8.84]}); W(0.4); r=c({"cmd":"grab","side":"R","prop":"pp_boulder"}); print("T13", r); R["T13 139 kg refused"]= not r["ok"] and "heavy" in r["error"]
r=c({"cmd":"grab","side":"R","prop":"p0"}); print("T11", r); R["T11 out of reach refused"]= not r["ok"] and "reach" in r["error"]
# T12 grab while blocked: ball under the table? use the stone sphere sitting near the table leg (just verify failure event path by timing)
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

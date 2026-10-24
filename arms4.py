import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def P(): return {p["id"]:p for p in c({"cmd":"state"})["props_near"]}
R={}
c({"cmd":"omniscient","on":True}); c({"cmd":"warp","to":[-6.1,0.95,7.1]}); time.sleep(0.6)
pp=P(); print("hands", c({"cmd":"state"})["body"]["hands"])
# bottom arm grabs the red rubber ball on the floor; top arm grabs a mug from above-ish
ball={"id":"p29"}
print("D grab", ball["id"], c({"cmd":"grab","side":"D","prop":ball["id"]}))
print("U grab", "p0", c({"cmd":"grab","side":"U","prop":"p0"}))
time.sleep(3); ev=[e for e in c({"cmd":"events"})["events"] if "grab" in e["type"]]; print(ev)
R["U + D grab"]= sum(1 for e in ev if e["type"]=="grabbed")==2
me=c({"cmd":"state"})["me"]
c({"cmd":"hand","side":"U","to":[me[0],me[1]+0.7,me[2]]}); c({"cmd":"hand","side":"D","to":[me[0]+0.3,me[1]-0.3,me[2]+0.3]}); time.sleep(2)
pp=P(); st=c({"cmd":"state"})["body"]; print("hands", st["hands"], "held", st["held"]); print("mug at", pp["p0"]["at"], "ball at", pp[ball["id"]]["at"])
R["U lifts the mug overhead"]= pp["p0"]["at"][1] > me[1]+0.4
R["D carries the ball"]= pp[ball["id"]]["at"][1] > 0.3
c({"cmd":"release","side":"U"}); c({"cmd":"release","side":"D"}); c({"cmd":"hand","side":"U","rest":True}); c({"cmd":"hand","side":"D","rest":True}); time.sleep(1)
print("after rest", c({"cmd":"state"})["body"]["hands"])
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

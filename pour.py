import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def L(): return {x["id"]:x for x in c({"cmd":"liquids"})["liquids"]}
def P(): return {p["id"]:p for p in c({"cmd":"state"})["props_near"]}
c({"cmd":"omniscient","on":True}); c({"cmd":"warp","to":[-9.2,1.45,11.3]}); time.sleep(0.6)
pp=P(); g=pp["water_glass_0"]["at"]
print("grab", c({"cmd":"grab","side":"R","prop":"water_pitcher"})); time.sleep(2.5)
print([e["type"] for e in c({"cmd":"events"})["events"]])
c({"cmd":"hand","side":"R","to":[g[0],g[1]+0.36,g[2]+0.2]}); time.sleep(2.0)
print("pitcher at", P()["water_pitcher"]["at"], "glass", g)
print("tilt", c({"cmd":"tilt","side":"R","deg":80,"toward":g}))
for i in range(12):
    time.sleep(0.4); l=L(); print(round(i*0.4,1), "pitcher", l["water_pitcher"]["litres"], "holds", l["water_pitcher"]["holds_now"], "pour", l["water_pitcher"]["pouring_lps"], "into", l["water_pitcher"]["into"], "lands", l["water_pitcher"]["lands"], "| glass", l["water_glass_0"]["litres"])
c({"cmd":"tilt","side":"R","deg":0}); time.sleep(1)
l=L(); print("END pitcher", l["water_pitcher"]["litres"], "glass0", l["water_glass_0"]["litres"])

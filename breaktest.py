import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
R={}
def liq(i): return [x for x in c({"cmd":"liquids"})["liquids"] if x["id"]==i][0]
a=c({"cmd":"propat","prop":"water_juice"})["at"]; v0=liq("water_juice")["litres"]
a1=c({"cmd":"propat","prop":"water_glass_1"})["at"]; c({"cmd":"place","prop":"water_glass_1","at":[a1[0],a1[1]+0.4,a1[2]]}); time.sleep(1.5)
R["B1 a gentle 40 cm drop survives"]= "water_glass_1" not in c({"cmd":"impacts"})["broken"]
c({"cmd":"place","prop":"water_juice","at":[a[0],a[1]+0.3,a[2]],"v":[0,-6,0]}); time.sleep(0.6)
r=c({"cmd":"impacts"}); print("after slam:", r["broken"], r["breaks"], r["heard"][-3:])
R["B2 slammed glass shatters"]= "water_juice" in r["broken"]
R["B3 its drink spilled"]= liq("water_juice")["litres"] < 0.001; print("litres before", v0, "now", liq("water_juice")["litres"])
time.sleep(13)
r=c({"cmd":"impacts"}); b=c({"cmd":"propat","prop":"water_juice"}); print("after 13 s:", r["broken"], b["at"], liq("water_juice")["litres"])
R["B4 respawns whole at home"]= "water_juice" not in r["broken"] and abs(b["at"][1]-a[1])<0.05
R["B5 refilled"]= abs(liq("water_juice")["litres"]-v0)<0.002
# a wooden crate never breaks
cr=c({"cmd":"propat","prop":"pp_crate_5"})["at"]; c({"cmd":"place","prop":"pp_crate_5","at":[cr[0],cr[1]+0.3,cr[2]],"v":[0,-8,0]}); time.sleep(1)
R["B6 wood doesn't break"]= "pp_crate_5" not in c({"cmd":"impacts"})["broken"]
# (10-29) GLASS HAS LOW HEALTH: a glass dropped from ~0.9 m onto stone may survive once (it cracks) but is broken by the
# 3rd drop at the latest (damage accumulates; Zeke: "if it doesn't break from the first bounce it definitely does the second")
g2 = "water_glass_0"; a2 = c({"cmd":"propat","prop":g2})["at"]; drops = 0
for k in range(3):
    if g2 in c({"cmd":"impacts"})["broken"]: break
    c({"cmd":"place","prop":g2,"at":[a2[0],a2[1]+0.9,a2[2]],"v":[0,0,0]}); time.sleep(1.6); drops += 1
print("glass broken after", drops, "drop(s)")
R["B7 a glass dropped ~0.9 m repeatedly breaks by the 3rd drop (cracks accumulate)"]= g2 in c({"cmd":"impacts"})["broken"]
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

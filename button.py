import socket,json,time,math
# THINGS ON A BUTTON (10-31, Zeke+Vale spec §3 P1: "buttons trigger ~3 in early" (done 10-26, xr/button) + "the beaker passes
# THROUGH the refill button" → "physical prop contact where applicable"). The water bar's REFILL pedestal.
# K1 a glass set down on the REFILL cap RESTS ON it — not through (main: it sinks through the cap onto the stone)
# K3 …and a light thing (an empty 0.17 kg glass, 1.6 N < 2.5 N) does NOT press it
# K4 (pedcap 11-01) the REFILL cap's desktop press (look + E) still refills
# K2 the pitcher (water_pitcher, Zeke's "beaker", ~1 kg) set on it: its weight presses the button — the bar refills
#    (a 1 kg pitcher balanced on a 7 cm cap may then topple off it, as it would)
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
R={}
def L(i): return [x for x in c({"cmd":"liquids"})["liquids"] if x["id"]==i][0]
p0=c({"cmd":"propat","prop":"water_pitcher"})["at"]; g0=c({"cmd":"propat","prop":"water_glass_0"})["at"]; j0=c({"cmd":"propat","prop":"water_juice"})["at"]
ax=[j0[0]-g0[0],0.0,j0[2]-g0[2]]; n=(ax[0]**2+ax[2]**2)**0.5; ax=[ax[0]/n,0.0,ax[2]/n]; az=[-ax[2],0.0,ax[0]]
org=[g0[0]+0.1*ax[0]-0.12*az[0], 0.0, g0[2]+0.1*ax[2]-0.12*az[2]]                 # the bar's origin (glass_0 sits at local −0.1, 0.12)
def bar(x,y,z): return [org[0]+x*ax[0]+z*az[0], y, org[2]+x*ax[2]+z*az[2]]
FLUSH=c({"cmd":"call","path":"WaterBar/RefillPedestal","method":"get","args":["flush_cap"]}).get("ret") is True   # (pedcap 11-01)
CAP_TOP=1.0+(0.0 if FLUSH else 0.045+0.02)                                           # pedestal 1.0 m + the cap (press_button.gd; flush: level)
REST_ON=CAP_TOP+(0.025 if FLUSH else 0.0)        # flush: the glass (half-height 3.3 cm) sits level with one on the stone — through = in the hole (≤ 1.0)
def drop_at(pid, x, z):
    c({"cmd":"place","prop":pid,"at":bar(x, CAP_TOP+0.2, z),"v":[0,0,0],"rot":[0,0,0]}); time.sleep(2.0)
    return c({"cmd":"propat","prop":pid})["at"][1]
# the glass set down on the button's cap
c({"cmd":"liquid_set","id":"water_juice","litres":0.0})
h_cap=drop_at("water_glass_0", 0.95, 0.3); full3=L("water_juice")["litres"]
print("empty glass dropped on the cap: centre %.3f (cap top %.3f), juice %.3f L" % (h_cap, CAP_TOP, full3))
R["K1 a glass set on the REFILL cap rests ON it (centre %.3f ≥ %.3f), not through it (main: 1.034, through the cap onto the stone)" % (h_cap, REST_ON)]= h_cap >= REST_ON
R["K3 …and a light empty glass (1.6 N) doesn't press it (no refill)"]= full3 < 0.01
c({"cmd":"place","prop":"water_glass_0","at":bar(-0.1,0.9,0.12),"v":[0,0,0],"rot":[0,0,0]}); time.sleep(0.8)
drop_at("water_pitcher", 0.95, 0.3); full1=L("water_juice")["litres"]
print("pitcher (%.2f kg) set on the cap: juice %.3f L" % (c({"cmd":"propat","prop":"water_pitcher"})["kg"], full1))
R["K2 the pitcher's weight presses it: the bar refills (the emptied juice glass is full again)"]= full1 > 0.05
c({"cmd":"place","prop":"water_pitcher","at":[p0[0],p0[1]+0.01,p0[2]],"v":[0,0,0],"rot":[0,0,0]}); time.sleep(1.5)   # home, off the cap
c({"cmd":"liquid_set","id":"water_juice","litres":0.0}); time.sleep(1.0); empty4=L("water_juice")["litres"]
r=c({"cmd":"call","path":"WaterBar/RefillPedestal/Button","method":"desktop_press"}); time.sleep(1.0); full4=L("water_juice")["litres"]
print("desktop press:", r, "juice %.3f → %.3f L" % (empty4, full4))
R["K4 the REFILL cap's desktop press refills the bar (juice %.3f → %.3f L)" % (empty4, full4)]= r.get("ok") is True and empty4 < 0.01 and full4 > 0.05
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

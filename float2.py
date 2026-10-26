import socket,json,time,math
# WATER IS NOT A SPRINGBOARD (field test 10-26 P0): research water_fracture_cutting §1 — linear drag + no added mass made a
# light thing pop out at ~24 m/s terminal; real water: ~2 m/s, and a dropped ball sinks in and settles, it doesn't bounce off.
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def Y(i): return {p["id"]:p for p in c({"cmd":"state"})["props_near"]}[i]["at"][1]
c({"cmd":"omniscient","on":True}); c({"cmd":"warp","to":[-8.0,1.5,11.5]}); time.sleep(0.5)
cx,cz=-9.77,8.82; SURF=0.32
R={}
def track(i, secs):
    pk=-9; t0=time.time(); last=None
    while time.time()-t0<secs:
        y=Y(i); pk=max(pk,y); last=y; time.sleep(0.05)
    return pk,last
# 1) wood block held at the bottom, let go: it should rise and settle, not leap out
c({"cmd":"place","prop":"float_wood_block","at":[cx,0.06,cz]})
time.sleep(0.05); pk,last=track("float_wood_block",4.0)
print("wood from the bottom: peak y %.2f, settled %.2f" % (pk,last))
R["W1 wood released at the bottom pops up gently (peak ≤ surface + 0.20 m) and floats"]= pk<=SURF+0.20 and abs(last-SURF)<0.12
# 2) a hollow shell ball dropped from 1.2 m into the water: enters + settles, no springboard rebound
c({"cmd":"place","prop":"float_shell_ball","at":[cx+0.3,1.2,cz]})
time.sleep(0.45); pk2,last2=track("float_shell_ball",3.5)
print("shell ball dropped from 1.2 m: highest after entry %.2f, settled %.2f" % (pk2,last2))
R["W2 dropped floating ball doesn't bounce back out (after entry ≤ surface + 0.30 m)"]= pk2<=SURF+0.30
# 3) density still decides: steel sinks, wood floats
c({"cmd":"place","prop":"float_steel_ball","at":[cx-0.3,0.6,cz]}); time.sleep(3.0)
ys=Y("float_steel_ball"); print("steel ball after 3 s: y %.2f" % ys)
R["W3 steel ball sinks to the bottom"]= ys<0.15
# 4) the light beach ball (the field test's "yellow ball"): pushed under, let go — real water lets it pop ~0.3 m, not launch
c({"cmd":"place","prop":"play_beachball","at":[cx,0.16,cz]})
time.sleep(0.05); pk4,last4=track("play_beachball",3.0)
print("beach ball released under water: peak y %.2f, settled %.2f" % (pk4,last4))
R["W4 beach ball held under then released: pops ≤ 0.6 m above the surface, no launch"]= pk4<=SURF+0.6
c({"cmd":"place","prop":"play_beachball","at":[cx,2.0,cz]})
time.sleep(0.6); pk5,last5=track("play_beachball",3.0)
print("beach ball dropped from 2 m: highest after entry %.2f" % pk5)
R["W5 beach ball dropped from 2 m: no springboard (after entry ≤ surface + 0.6 m)"]= pk5<=SURF+0.6
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

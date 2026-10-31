# SLIME / PUTTY TELEPORT-BACK (Zeke 10-28 23:55 in VR: "it TELEPORTS BACK to a random earlier spot where I'd held it … this blob
# had LANDED ON THE GROUND once and now KEEPS SNAPPING BACK to that ground spot"; spec §6 P0 putty "pieces … move toward old
# held position"). Local server + me (:7795) + Tester (:7796). The Tester carries each blob ~0.7 m away and lets go; the blob
# lands, settles, and its simulation is handed back to the server. Watch the Tester's own copy all the while.
# B1 (each blob) after the hand-back the Tester's copy stays where it landed (never drifts > 10 cm back toward where it was)
# B2 (each blob) …the hand-back really happened (owner back to the server) — so B1 tested it
# B3 (each blob) everyone ends up seeing it in the same place (Tester vs me ≤ 5 cm)
import socket,json,time,math
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep; D=math.dist; R={}
def S(b): return {x["id"]:x for x in b.c({"cmd":"slimes"})["slimes"]}
s0=S(t); print("blobs", {k:(v["at"],v["owner"]) for k,v in s0.items()})
for bid in ("slime_runny","slime_putty"):
    if bid not in s0: R["B1 %s exists"%bid]=False; continue
    a=S(t)[bid]["at"]
    t.c({"cmd":"move","to":[a[0],a[1]+0.55,a[2]-0.45]}); W(8)
    a=S(t)[bid]["at"]
    t.c({"cmd":"hand","side":"R","to":[a[0],a[1]+0.01,a[2]]}); W(1.2)
    g=t.c({"cmd":"slime","op":"grab","side":"R"}); print(bid, "grab", g)
    start=S(t)[bid]["at"]
    for k in range(10):                                         # carry it 0.7 m sideways, 0.25 m up, over ~2 s
        f=(k+1)/10.0
        t.c({"cmd":"hand","side":"R","to":[a[0]+0.7*f,a[1]+0.25*f,a[2]]}); W(0.2)
    W(0.4); t.c({"cmd":"slime","op":"release","side":"R"})
    t.c({"cmd":"hand","side":"R","rest":True})
    W(2.5); land=S(t)[bid]["at"]; print(bid, "start", start, "landed", land, "owner", S(t)[bid]["owner"])
    worst=0.0; back=0.0; owners=set(); t0=time.time()
    while time.time()-t0<9.0:
        v=S(t)[bid]; owners.add(v["owner"])
        worst=max(worst, D(v["at"],land)); back=max(back, D(land,start)-D(v["at"],start)); W(0.15)
    fin_t=S(t)[bid]; fin_m=S(me)[bid]
    print(bid, "after hand-back: Tester's copy moved up to %.3f m from where it landed (%.3f m back toward the start); owners seen %s; Tester %s vs me %s"
          % (worst, back, sorted(owners), fin_t["at"], fin_m["at"]))
    R["B1 %s: after the hand-back the Tester's copy stays where it landed (≤ 10 cm, never back toward the start)"%bid]= D(land,start)>0.3 and worst<=0.10
    R["B2 %s: the hand-back happened (owner back to the server)"%bid]= 1 in owners and fin_t["owner"]==1
    R["B3 %s: everyone sees it in the same place (Tester vs me ≤ 5 cm)"%bid]= D(fin_t["at"],fin_m["at"])<=0.05
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

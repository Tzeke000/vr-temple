# STATIONS in multiplayer (Iris's group G5, 10-27). DUMMY + BAG LAG (10-27, Zeke+Vale spec §7 P1 "the second hanging punching bag and the humanoid dummy LAG on
# punches"). Root cause: the server simulated both and a puncher's bare hand only reached the SERVER's copy — on the puncher's
# own machine the dummy/bag was a frozen copy (a wall), and the answer came back a round trip + the stream + the playback later.
# Now a hand coming near claims it first: the Tester's hand approaches → the Tester simulates the dummy (and the play-corner
# bag) HERE, before contact; the punch moves it on the Tester's screen at once, I (another player) see the same motion
# relayed, and once the hand has gone and it's still, it goes back to the server.
import socket,json,time,math
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep; D=math.dist; R={}
def dm(b): return b.c({"cmd":"dummy"})["dummy"]
X=me.c({"cmd":"nodexf","path":"PhysicsPlayground/Dummy"}); FW=X["z"]; SD=X["x"]
def go(b,to,secs=30):
    b.c({"cmd":"move","to":to}); t0=time.time()
    while time.time()-t0<secs:
        if D(b.st()["me"],to)<0.25: return True
        W(0.5)
    print("   (didn't arrive: at", b.st()["me"], "wanted", to, ")"); return False
def off(p,fw,up=0.0,sd=0.0): return [p[i]+FW[i]*fw+SD[i]*sd+(up if i==1 else 0.0) for i in range(3)]
d0=dm(me); fa=d0["parts"]["fore_l"]; tid=dm(t)["me"]
print("dummy: sim_peer", d0["sim_peer"], "forearm", fa, "tester id", tid)
R["M0 at rest the server simulates it (everyone else follows)"]= d0["sim_peer"]==1 and not d0["sim_here"]
me.c({"cmd":"move","to":off(fa,1.4,0.5,1.2)}); go(t,off(fa,0.75,0.45)); W(1)
# the Tester's hand comes within ~25 cm of the forearm (not touching yet)
print("tester at", t.st()["me"], "hand cmd:", t.c({"cmd":"hand","side":"R","to":off(fa,0.25)})); W(1.2)
print("tester hand now", t.st()["body"]["hands"]["R"], "→ forearm", D(t.st()["body"]["hands"]["R"], fa))
dt_=dm(t); dme=dm(me)
print("hand near: tester sees sim_peer", dt_["sim_peer"], "sim_here", dt_["sim_here"], "claims", dt_["claims"], "| I see sim_peer", dme["sim_peer"])
R["M1 a hand coming near: the Tester simulates the dummy on its own machine, before contact"]= dt_["sim_here"] and dt_["sim_peer"]==tid
R["M2 the server agrees (I see the Tester as its simulator)"]= dme["sim_peer"]==tid
# the punch: the hand drives through the forearm and 10 cm past it
f_t0=dt_["parts"]["fore_l"]; f_m0=dme["parts"]["fore_l"]
t.c({"cmd":"hand","side":"R","to":off(fa,-0.12),"push":True}); t0=time.time(); tl=None; ml=None
while time.time()-t0<2.5:
    a=dm(t)["parts"]["fore_l"]; b=dm(me)["parts"]["fore_l"]
    if tl is None and D(a,f_t0)>0.03: tl=round(time.time()-t0,2)
    if ml is None and D(b,f_m0)>0.03: ml=round(time.time()-t0,2)
    if tl is not None and ml is not None: break
    W(0.02)
print("punch: forearm moved 3 cm on the Tester's machine after %s s, on mine after %s s" % (tl, ml))
R["M3 the punch moves it on the puncher's own machine (no waiting for the server)"]= tl is not None and tl<0.6
R["M4 other players see the same motion (relayed through the server)"]= ml is not None and (tl is None or ml>=tl-0.05)
W(0.8); pa=dm(t)["parts"]; pb=dm(me)["parts"]; gap=max(D(pa[k],pb[k]) for k in pa)
print("poses Tester vs me (largest part gap) %.3f m" % gap)
R["M5 everyone ends up seeing the same dummy (largest part gap < 8 cm)"]= gap<0.08
# hand away → after it's still, the server takes it back
t.c({"cmd":"hand","side":"R","rest":True}); go(t,off(fa,2.2,0.45),12); back=None; t0=time.time()
while time.time()-t0<10:
    if dm(me)["sim_peer"]==1 and not dm(t)["sim_here"]: back=round(time.time()-t0,1); break
    W(0.25)
print("handed back to the server after %s s" % back)
R["M6 hand gone + dummy still: it goes back to the server"]= back is not None
W(1.0); pa=dm(t)["parts"]; pb=dm(me)["parts"]; gap=max(D(pa[k],pb[k]) for k in pa)
R["M7 after the hand-back everyone still agrees on its pose (< 3 cm)"]= gap<0.03
print("after hand-back gap %.3f" % gap)
# ---- the play-corner heavy bag (a jointed prop): a hand coming near claims it the same way (props.gd hand claims)
bag=[p for p in t.st()["props_near"] if p["id"]=="play_bag"]
pb_=me.c({"cmd":"propat","prop":"play_bag"}); bat=pb_["at"]
print("bag at", bat)
go(t,[bat[0],bat[1]-0.3,bat[2]+0.8]); W(3)
own0=[p for p in t.st()["props_near"] if p["id"]=="play_bag"]
t.c({"cmd":"hand","side":"R","to":[bat[0],bat[1]-0.5,bat[2]+0.45]}); W(0.6)
t.c({"cmd":"hand","side":"R","to":[bat[0],bat[1]-0.5,bat[2]+0.22]}); W(0.8)
own1=[p for p in t.st()["props_near"] if p["id"]=="play_bag"]
print("bag owner before", own0[0]["held_by_peer"] if own0 else "?", "after the hand came near", own1[0]["held_by_peer"] if own1 else "?")
R["M8 a hand moving toward the heavy bag claims it before the punch (props hand claims)"]= bool(own1) and own1[0]["held_by_peer"]==tid
# ---- the MIC rides its stand with no lag on the machine of the player dragging the stand (spec §7 "when the stand is
# moved the mic lags"): before, the server-owned mic only followed the server's stream — a round trip + 150 ms behind
def pnear(b, pid):
    for p in b.st()["props_near"]:
        if p["id"] == pid: return p["at"]
    return None
def pboth(b):   # stand + mic from ONE state snapshot (10-27: two separate st() calls straddled a physics tick while the
               # stand moved, so the "gap" included the stand's travel between the two reads, not the mic leaving its clip)
    ps = {p["id"]: p["at"] for p in b.st()["props_near"]}
    return ps.get("pa_mic_stand"), ps.get("pa_mic")
sa = me.c({"cmd": "propat", "prop": "pa_mic_stand"})["at"]
go(t, [sa[0] + 0.55, sa[1] + 1.15, sa[2] + 0.35]); go(me, [sa[0] - 1.2, sa[1] + 1.4, sa[2] + 1.2]); W(2)
t.c({"cmd": "hand", "side": "R", "to": [sa[0], sa[1] + 0.85, sa[2]]}); W(1.5)          # hand ON the pole (it stops at its surface)
t.ev(); g = t.c({"cmd": "grab", "side": "R", "prop": "pa_mic_stand"}); got = []
for _ in range(30):
    got += [e for e in t.ev() if e.get("type") in ("grabbed", "grab_failed")]
    if got: break
    W(0.25)
print("Tester grabs the stand:", g.get("ok"), got[:1]); W(1.0)
s0, m0 = pboth(t); rest = D(s0, m0) if s0 and m0 else None
hand = t.st()["body"]["hands"]["R"]
t.c({"cmd": "hand", "side": "R", "to": [hand[0] + 0.45, hand[1], hand[2] - 0.3]})
# (bug pass 5) what each player SEES: the clip's worst plug gap at FRAME time (socket.gd watch_gap). The ctl reads below land
# INSIDE a physics tick — between the followed stand's playback move and the RemoteTransform's push of the mic — so on the
# watcher they showed the mic up to 1.9 cm out of its clip (distance change 3–5 mm, > 1 cm under load: M10's flake) while
# at frame time it never moved off its resting 1.3 mm (3/3). Kept as information only.
g_rest = [b.c({"cmd": "pa", "gap_watch": True})["pa"]["dock"].get("plug_gap_m", -1) for b in (t, me)]
worst = 0.0; worst_me = 0.0; t0 = time.time()
while time.time() - t0 < 2.0:
    a, b = pboth(t)
    if a and b and rest: worst = max(worst, abs(D(a, b) - rest))
    a2, b2 = pboth(me)
    if a2 and b2 and rest: worst_me = max(worst_me, abs(D(a2, b2) - rest))
    W(0.02)
s1 = pnear(t, "pa_mic_stand"); print("stand moved %.2f m; mic↔stand distance change (mid-tick ctl reads, info): Tester (dragging) %.4f m, me (watching) %.4f m" % (D(s0, s1) if s0 and s1 else -1, worst, worst_me))
gt, gm = [b.c({"cmd": "pa", "gap_watch": False})["pa"]["dock"].get("seen_gap_max", 9) for b in (t, me)]
print("frame-time plug gap max: Tester (dragging) %.4f m, me (watching) %.4f m (at rest %s)" % (gt, gm, g_rest))
R["M9 the player dragging the stand sees the mic stay in its clip (plug within 1 cm of the clip every frame)"] = s0 and s1 and D(s0, s1) > 0.15 and gt < 0.01
R["M10 …and so does everyone watching (every frame, within 1 cm)"] = s0 and s1 and D(s0, s1) > 0.15 and gm < 0.01 and pnear(me, "pa_mic") is not None
t.c({"cmd": "release", "side": "R"})
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

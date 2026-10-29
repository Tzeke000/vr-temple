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
# ---------- BUG PASS 4 (research cloth_flag_physics_2026-10-28 §4.3) on the REAL fan flag + every world cloth ----------
import numpy as np
def lab(**k): k["cmd"]="cloth_lab"; return c(k)
def recw(name, secs, every=1):
    lab(op="rec",name=name,secs=secs,every=every); time.sleep(secs)
    while True:
        r=lab(op="rec_get",name=name)
        if r.get("done"): return r["data"]
        time.sleep(0.3)
def cost():                                      # the true mean µs per physics tick of ALL cloth scripts since the last reset
    return c({"cmd":"cloth"})["cloth"]["Flag"]["all_cloth_us_per_tick"]
# T5 FAN (the fan is still ON from C2): streaming angle + flutter frequency of the fly corner, 10 s
lab(op="cost_reset"); D=recw("Flag",14); tt=np.array(D["t"]); m=tt>4
json.dump(D,open("/data/projects/vr_iris/harness/run/raw/cloth_t5_last.json","w"))          # (bug pass 7) the fan record, for C5 forensics
ang=float(np.mean(np.array(D["angle"])[m])); cor=np.array(D["corner"])[m]
fd=np.array(F["fan_d"]); lat=np.cross(fd,[0,1,0]); lat=lat/np.linalg.norm(lat)
sig=(cor-cor.mean(0))@lat; sp=np.abs(np.fft.rfft(sig*np.hanning(len(sig)))); fr=np.fft.rfftfreq(len(sig),1/90.0); sp[0]=0; fq_argmax=float(fr[sp.argmax()])
# (bug pass 7) the flutter is BROADBAND (a chaotic flap: a flat hump ~1.2–2.2 Hz plus harmonics), and the argmax of ONE 10 s
# periodogram hops between bins — 0.90 / 3.60 / 1.80 / 1.20 / 1.50 / 1.40 Hz in 6 runs (0.70 once in pass 6 = the C5 flake).
# Welch's method (4 s Hann segments, 50 % overlap, averaged) + the POWER-WEIGHTED MEDIAN frequency is the standard low-variance
# estimate of where a flutter's energy sits (same runs: 1.25 / 2.00 / 1.75 / 1.25 Hz). Band unchanged.
_n=int(4*90); _P=None; _k=0
for _i in range(0, len(sig)-_n+1, _n//2):
    _x=sig[_i:_i+_n]-sig[_i:_i+_n].mean(); _p=np.abs(np.fft.rfft(_x*np.hanning(_n)))**2; _P=_p if _P is None else _P+_p; _k+=1
_fr=np.fft.rfftfreq(_n,1/90.0); _P[0]=0; _cs=np.cumsum(_P); fq=float(_fr[np.searchsorted(_cs,_cs[-1]/2)])
cost_fan=cost()
print("T5 fan flag: free part %.1f deg from straight down (jet tilted 45 deg up; band 45-75 is the research ESTIMATE), fly corner flaps at %.2f Hz (Welch median; single-periodogram argmax %.2f) (std %.3f m), cloth cost %.0f us/tick" % (ang, fq, fq_argmax, sig.std(), cost_fan))
R["C5 (T5) the fan flag flutters at 0.8-8 Hz in the jet (Taneda f*L/U 0.1-1; Welch median frequency)"]= 0.8 <= fq <= 8.0 and sig.std() > 0.005
R["C5b (T5) …streaming 45-75 deg from vertical"]= 45.0 <= ang <= 75.0
# fan OFF again
c({"cmd":"kick","prop":"ff_fan_lever","at":knob,"j":[-z[0]*4,0,-z[2]*4]}); time.sleep(2.5)
print("fan off:", not c({"cmd":"fields"})["fields"]["fan_on"])
# T4 BREEZE ALIVE: 60 s of the 0.8 m/s gusty breeze — the flag stirs, and never goes once round its pole
lab(op="cost_reset"); D=recw("Flag",60,every=3); mv=np.array(D["mean_v"]); yaw=np.unwrap(np.radians(D["yaw"]))
span=float(np.degrees(np.ptp(yaw))); cost_brz=cost()
print("T4 breeze 60 s: mean point speed %.3f m/s (slowest 1 s %.3f), yaw span about the pole %.0f deg, cloth cost %.0f us/tick" % (mv.mean(), min(mv[i:i+30].mean() for i in range(0,len(mv)-30,30)), span, cost_brz))
R["C6 (T4) the breeze keeps the flag alive (> 0.02 m/s) and it never goes round its pole (< 360 deg in 60 s)"]= mv.mean() > 0.02 and span < 360.0
# grab + release cycle (a hand-style grip on the flag, pulled 20 cm, let go)
pts=np.array(lab(op="points",name="Flag")["points"]); pc=pts.mean(0); fc=pts[np.argmax(((pts-pc)**2).sum(1))].tolist()   # (a real point: the fly corner)
g=lab(op="grab",name="Flag",at=fc,move=[0,-0.15,0.15]); time.sleep(1.5); lab(op="release",name="Flag"); time.sleep(1.0)
print("grab/release: held", g.get("held"), "points")
# T2 STILL-AIR SLAP: breeze off, slap the flag's face; settle, spin, no revolution
lab(op="still",name="Flag",on=True); time.sleep(5)
lab(op="slap",name="Flag",v=1.0,dir="normal",rows="fly")
D=recw("Flag",35,every=3); tt=np.array(D["t"]); mv=np.array(D["mean_v"]); lz=np.abs(np.array(D["lz"])); yaw=np.unwrap(np.radians(D["yaw"]))
json.dump(D,open("/data/projects/vr_iris/harness/run/raw/cloth_t2_last.json","w"))          # (bug pass 7) the slap's full record, for C7 forensics
st=next((tt[i] for i in range(len(mv)) if (mv[i:]<0.01).all()),None); l0=lz[:10].max(); l5=lz[(tt>4.9)&(tt<5.1)].mean(); ys=float(np.degrees(np.ptp(yaw[tt>=5])))
print("T2 still-air slap: settles (< 0.01 m/s) at %s s, |Lz| %.4f -> %.5f by 5 s (%.1f %% down), yaw span 5-35 s %.1f deg" % (st, l0, l5, 100*(1-l5/l0), ys))
R["C7 (T2) a slapped flag in still air settles within 5 s, |Lz| down >= 90 % by 5 s, and doesn't go round (< 90 deg over 30 s)"]= st is not None and st <= 5.0 and l5 <= 0.1*l0 and ys < 90.0
lab(op="still",name="Flag",on=False)
# T1 PINS NEVER MOVE: every world cloth's rail/pole pins after all of the above (boot, breeze, fan on/off, grab/release, slap)
C=c({"cmd":"cloth"})["cloth"]; W={k:x for k,x in C.items() if k in ("Flag","Curtain","Banner_-3","Banner_3")}
print("T1 pinned-point drift (m):", {k:round(x["pin_drift"],6) for k,x in W.items()}, " pinned late:", [k for k,x in W.items() if x["late_pin"]], " textiles:", {k:(x["textile"],round(x["mass"],3)) for k,x in W.items()})
R["C8a the grab/release cycle really held the flag"]= g.get("held",0) > 0
R["C8 (T1) no pinned point of any world cloth moved > 1 mm (breeze, fan on/off, grab/release, slap)"]= len(W)==4 and all(x["pin_drift"]<=0.001 and not x["late_pin"] for x in W.values())
R["C9 (T8) all four world sheets cost <= 0.5 ms per physics tick (script side, this machine)"]= max(cost_fan,cost_brz) <= 500.0
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

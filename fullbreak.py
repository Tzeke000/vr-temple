import socket,json,time
# FULL vs EMPTY glass (spec "full beaker fails to break"; research water_fracture §3.2: v_crit ∝ m^-1/2 ⇒ a full one breaks easier)
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
R={}
def liq(i): return [x for x in c({"cmd":"liquids"})["liquids"] if x["id"]==i][0]
def slam(pid, v):
    a=c({"cmd":"propat","prop":pid})["at"]
    c({"cmd":"place","prop":pid,"at":[a[0],a[1]+0.15,a[2]],"v":[0,-v,0]}); time.sleep(0.8)
    r=c({"cmd":"impacts"}); j=[x for x in r.get("judged",[]) if x.get("id")==pid]
    return pid in r["broken"], (max(x["eff"] for x in j) if j else None)
print("litres: empty", liq("water_glass_1")["litres"], "full", liq("water_juice")["litres"])
b_e, e_e = slam("water_glass_1", 2.3)
b_f, e_f = slam("water_juice", 2.3)
print("2.3 m/s down: empty broke %s (eff %s)  full broke %s (eff %s)" % (b_e, e_e, b_f, e_f))
# F1 SUPERSEDED 10-29 by Zeke's low-health glass ("if it doesn't break from the first bounce it definitely does from the
# second"): the empty glass's slam (eff 4.1 vs limit 4.6) now CRACKS it and its bounce breaks it — the empty/full contrast
# lives on as: the FULL one breaks on the FIRST impact (eff ≥ its lowered limit), the empty one needs a second hit.
R["F1 the EMPTY glass doesn't shatter on the first impact alone (eff below its limit: %s < 4.6)" % e_e]= e_e is not None and e_e < 4.6
R["F2 ...and the FULL one breaks (its water's mass loads the contact)"]= b_f
# (10-31, spec §3 P1 "log collision relative speed, impulse, material and break threshold per contact; check whether horizontal
# velocity contributes to impact severity") — the per-contact judgement log (Breaks.judged; IRIS_BREAK_LOG=1 prints it)
J=c({"cmd":"impacts","n":30}).get("judged",[])
keys=("v_in","v_in_h","dv","dv_h","dv_v","impulse_ns","mat","other_mat","hard","lim","eff","outcome")
full=[x for x in J if x.get("id")=="water_juice"]; emp=[x for x in J if x.get("id")=="water_glass_1"]
print("log full:", full[:2]); print("log empty:", emp[:2])
R["F3 every judged contact logs speed in, Δv (horizontal/vertical), impulse, both materials, limit, outcome — the full glass 'broke' at eff ≥ its limit, the empty one's first hit didn't"]= \
    bool(J) and all(all(k in x for k in keys) for x in J) and any(x["outcome"]=="broke" and x["eff"]>=x["lim"] for x in full) and bool(emp) and emp[0]["outcome"]!="broke"
# horizontal: a glass flying FLAT into the tub's wall (static, beside the bar) — its Δv is horizontal and it breaks
g0=c({"cmd":"propat","prop":"water_glass_0"})["at"]; j0=c({"cmd":"propat","prop":"water_juice"})["at"]
ax=[j0[0]-g0[0], 0.0, j0[2]-g0[2]]; L=(ax[0]**2+ax[2]**2)**0.5; ax=[ax[0]/L,0.0,ax[2]/L]; az=[-ax[2],0.0,ax[0]]   # bar +X; z = X × up
org=[g0[0]+0.1*ax[0]-0.12*az[0], 0.0, g0[2]+0.1*ax[2]-0.12*az[2]]                   # the bar's origin (glass_0 sits at local −0.1, 0.12)
def bar(x,y,z): return [org[0]+x*ax[0]+z*az[0], y, org[2]+x*ax[2]+z*az[2]]
# (bugpass3 11-02) the throw used to START at bar(1.0, 0.28, 0.1) — INSIDE the REFILL pedestal's collider (pedestal at bar (0.95, 0.3),
# 0.46 square ⇒ x 0.72–1.18, z 0.07–0.53; the glass is r 0.038). The depenetration kick was part of the break: eff 4.84 with the
# old pedestal, 4.56–4.58 after pedcap (dd16a13) shortened it. Now it starts clear of the pedestal, on the same line to the tub
FB_AT = [float(x) for x in __import__("os").environ.get("FB_F4_AT", "1.25,0.28,0.1").split(",")]
FB_V = float(__import__("os").environ.get("FB_F4_V", "6.0"))
c({"cmd":"place","prop":"water_glass_0","at":bar(*FB_AT),"v":[FB_V*ax[0],0.0,FB_V*ax[2]]}); time.sleep(1.0)
r=c({"cmd":"impacts","n":30}); jh=[x for x in r.get("judged",[]) if x.get("id")=="water_glass_0"]
print("flat throw into the tub wall from bar%s at %.2f m/s:" % (FB_AT, FB_V), jh[:2], "broken" if "water_glass_0" in r["broken"] else "whole")
print("F4 eff", max([x["eff"] for x in jh] or [-1]), "lim", (jh[0]["lim"] if jh else -1))
R["F4 horizontal speed COUNTS through Δv: a glass thrown flat (6 m/s) into the tub wall breaks on a mostly HORIZONTAL Δv (dv_h > |dv_v|)"]= \
    "water_glass_0" in r["broken"] and any(x["outcome"]=="broke" and x["dv_h"]>abs(x["dv_v"]) for x in jh)
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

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
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

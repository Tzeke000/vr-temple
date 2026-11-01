import socket,json,time,math,re
# PEDESTAL TOP (10-31): valespec 10-31 saw props "dropped ~13 cm off the REFILL button's centre fall past the pedestal top".
# vrbugs-1031's first probe was untrustworthy: its `place` lacked "unfreeze" (a docked glass stayed FROZEN at the drop height
# → the 1.250 m readings) and it read the rest height after a fixed 1.6 s. (vrleft 10-31) This one is an instrument first:
#   T0 the stone top's COLLIDER mapped from physics: a ray straight down at each drop point (bot `probe`, WORLD layer) —
#      what a prop dropped there can land on, measured, not assumed (the frame = WaterBar's real transform + the pedestal's
#      position in water_bar.gd, 0.95/0.3)
#   T1 controls: a drop at the very centre rests on the top; a drop 0.40 m out (past the 0.23 m half-width) does NOT
#   P1 every drop over the top (the ray says top there) rests ON it — unfrozen, at rest (asleep or < 1 cm/s) or 5 s
# Each drop logs its path (lowest point reached, where it ended) so a bounce-off reads differently from a fall-through.
# A drop starts 3 cm over the top of the raised button cap (low, so a GLASS doesn't SHATTER: the first version dropped it
# 25 cm onto the metal cap, it broke, and re-placing a broken = uncollidable prop dropped it through the world → the "−30 m"
# readings). A drop is INVALID (not counted either way) if the prop is broken; a broken one is respawned before the next.
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
F=c({"cmd":"nodexf","path":"WaterBar"}); O,X,Y,Z=F["o"],F["x"],F["y"],F["z"]
PX,PZ=0.95,0.3                                                       # the pedestal in the bar (water_bar.gd)
def W(x,y,z): return [O[i]+X[i]*(PX+x)+Y[i]*y+Z[i]*(PZ+z) for i in range(3)]
def L(p): d=[p[i]-O[i] for i in range(3)]; return [sum(d[i]*X[i] for i in range(3))-PX, sum(d[i]*Y[i] for i in range(3)), sum(d[i]*Z[i] for i in range(3))-PZ]
def ray_down(x,z):
    """what's under (x, z): the first WORLD surface a ray from 4 m above down to 2 cm over the floor meets → (name, local y)"""
    r=c({"cmd":"probe","at":W(x,0.02,z)})
    for ln in r.get("probe",[]):
        if ln.startswith("(0.0, 1.0, 0.0) in:"):
            m=re.match(r"\(0\.0, 1\.0, 0\.0\) in:(.*)@\(([-\d.e]+), ([-\d.e]+), ([-\d.e]+)\)",ln)
            if m: return m.group(1), round(L([float(m.group(2)),float(m.group(3)),float(m.group(4))])[1],3)
            return "-", None
    return "?", None
def broken(pid):
    r=c({"cmd":"call","prop":pid,"method":"get_meta","args":["broken",False]}); return bool(r.get("ret"))
def drop(pid,x,z,h=None):
    if h is None: h=TOP+0.065+HALF[pid]+0.03                      # 3 cm over the cap's top (cap top = pedestal top + 6.5 cm)
    c({"cmd":"place","prop":pid,"at":W(x,h,z),"v":[0,0,0],"rot":[0,0,0],"unfreeze":True})
    t0=time.time(); low=9.0; still=0; p=None
    while time.time()-t0<5.0:
        time.sleep(0.05); p=c({"cmd":"propat","prop":pid})
        y=L(p["at"])[1]; low=min(low,y)
        still=still+1 if (p["sleeping"] or p["v"]<0.01) else 0
        if still>=6 and time.time()-t0>0.5: break
    e=L(p["at"]); return {"end":[round(v,3) for v in e],"low":round(low,3),"frozen":p["freeze"],"t":round(time.time()-t0,2),"rest":still>=6,"broken":broken(pid)}
R={}
grid=[(0,0),(0.13,0),(-0.13,0),(0,0.13),(0,-0.13),(0.13,0.13),(-0.13,-0.13),(0.18,0),(0,-0.18),(0.09,0),(0,0.09),(0.40,0)]
under={}
for x,z in grid:
    under[(x,z)]=ray_down(x,z); print("under (%+.2f, %+.2f): %s" % (x,z,under[(x,z)]), flush=True)
top_y=under[(0,0)][1]
TOP=top_y if top_y is not None else 1.0
HALF={"water_glass_0":0.06,"float_steel_ball":0.035}
R["T0 the probe sees the stone top under the centre (a WORLD surface at local y 0.95-1.05)"]=top_y is not None and 0.95<=top_y<=1.05
ontop=[k for k in grid if under[k][1] is not None and top_y is not None and abs(under[k][1]-top_y)<0.03]
bad=[]; ctrl={}; invalid=[]
for pid in ("water_glass_0","float_steel_ball"):
    for x,z in grid:
        tw=time.time()
        while broken(pid) and time.time()-tw<20: time.sleep(0.5)        # Breaks respawns it whole at home after a while
        d=drop(pid,x,z)
        if d["broken"]:
            print("%-17s drop (%+.2f, %+.2f): BROKE on landing — invalid, not counted" % (pid,x,z), flush=True); invalid.append((pid,x,z)); continue
        on=top_y is not None and d["end"][1]>top_y-0.02 and math.hypot(d["end"][0],d["end"][2])<0.25
        print("%-17s drop (%+.2f, %+.2f): under=%s → end %s low %.3f rest=%s frozen=%s %.1fs → %s" % (pid,x,z,under[(x,z)],d["end"],d["low"],d["rest"],d["frozen"],d["t"],"ON TOP" if on else "off"), flush=True)
        if (x,z)==(0,0): ctrl.setdefault("centre",[]).append(on and d["rest"] and not d["frozen"])
        elif (x,z)==(0.40,0): ctrl.setdefault("out",[]).append(not on)
        elif (x,z) in ontop and not on: bad.append((pid,x,z,d["end"],d["low"]))
R["T1 controls: a centre drop rests on the top, unfrozen; a drop 0.40 m out doesn't"]=all(ctrl.get("centre",[False])) and all(ctrl.get("out",[False]))
print("invalid (broke):", invalid)
R["P0 the probe's drops are valid (nothing broke on landing): %s" % invalid]=not invalid
R["P1 every drop over the stone top (%d points the ray says are top) rests ON it (fell: %s)" % (len(ontop)-1,bad)]=not bad
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

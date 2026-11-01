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
# (pedcap 11-01, Zeke: "a flatter cap") main AND the flush cap: the cap top is read from the game (RefillPedestal.flush_cap →
# flush 0, else the old 6.5 cm). Two modes per point: DROP from the SAME absolute height on both (3 cm over the OLD cap top,
# as before) and PLACE (1 cm over whatever's under it — the cap or the stone: setting a thing down). Points on the cap's edge
# (r 0.05–0.10) added. P2/P3: the steel ball never leaves the top; no glass falls off or breaks.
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
    if h is None: h=TOP+0.065+HALF[pid]+0.03                      # 3 cm over the OLD cap's top (pedestal top + 6.5 cm), both builds
    c({"cmd":"place","prop":pid,"at":W(x,h,z),"v":[0,0,0],"rot":[0,0,0],"unfreeze":True})
    t0=time.time(); low=9.0; still=0; p=None
    while time.time()-t0<5.0:
        time.sleep(0.05); p=c({"cmd":"propat","prop":pid})
        y=L(p["at"])[1]; low=min(low,y)
        still=still+1 if (p["sleeping"] or p["v"]<0.01) else 0
        if still>=6 and time.time()-t0>0.5: break
    e=L(p["at"]); return {"end":[round(v,3) for v in e],"low":round(low,3),"frozen":p["freeze"],"t":round(time.time()-t0,2),"rest":still>=6,"broken":broken(pid)}
R={}
grid=[(0,0),(0.13,0),(-0.13,0),(0,0.13),(0,-0.13),(0.13,0.13),(-0.13,-0.13),(0.18,0),(0,-0.18),(0.09,0),(0,0.09),
      (0.05,0),(-0.05,0.0),(0.07,0),(0,-0.07),(-0.07,0),(0.05,0.05),(0.10,0),(0,-0.10),(-0.10,0),(0.40,0)]
fl=c({"cmd":"call","path":"WaterBar/RefillPedestal","method":"get","args":["flush_cap"]}).get("ret") is True
CAP=0.0 if fl else 0.065                                             # the cap's top over the stone (press_button.gd)
print("cap:", "FLUSH (top level with the stone)" if fl else "raised 6.5 cm (main)", flush=True)
under={}
for x,z in grid:
    under[(x,z)]=ray_down(x,z); print("under (%+.2f, %+.2f): %s" % (x,z,under[(x,z)]), flush=True)
top_y=under[(0.13,0.13)][1]                                          # off the cap (a flush cap's hole is under the centre)
TOP=top_y if top_y is not None else 1.0
HALF={"water_glass_0":0.06,"float_steel_ball":0.035}
R["T0 the probe sees the stone top (a WORLD surface at local y 0.95-1.05)"]=top_y is not None and 0.95<=top_y<=1.05
ontop=[k for k in grid if max(abs(k[0]),abs(k[1]))<0.2]               # over the 0.46 m top (stone or cap), 3 cm in
bad=[]; ctrl={}; invalid=[]; ball_off=[]; glass_off=[]; broke=[]
def cap_at(x,z): return math.hypot(x,z)<0.075                         # over the cap (r 7 cm)
for mode,pid in (("drop","water_glass_0"),("drop","float_steel_ball"),("place","water_glass_0"),("place","float_steel_ball")):
    for x,z in grid:
        tw=time.time()
        while broken(pid) and time.time()-tw<20: time.sleep(0.5)        # Breaks respawns it whole at home after a while
        d=drop(pid,x,z,None if mode=="drop" else TOP+(CAP if cap_at(x,z) else 0.0)+HALF[pid]+0.01)
        if d["broken"]:
            print("%-17s %s (%+.2f, %+.2f): BROKE on landing — invalid, not counted" % (pid,mode,x,z), flush=True); invalid.append((pid,mode,x,z)); continue
        on=top_y is not None and d["end"][1]>top_y-0.02 and max(abs(d["end"][0]),abs(d["end"][2]))<0.24
        print("%-17s %-5s (%+.2f, %+.2f): under=%s → end %s low %.3f rest=%s frozen=%s %.1fs → %s" % (pid,mode,x,z,under[(x,z)],d["end"],d["low"],d["rest"],d["frozen"],d["t"],"ON TOP" if on else "off"), flush=True)
        if (x,z) in ontop and not on: (ball_off if pid=="float_steel_ball" else glass_off).append((mode,x,z))
        if (x,z)==(0,0): ctrl.setdefault("centre",[]).append(on and d["rest"] and not d["frozen"])
        elif (x,z)==(0.40,0): ctrl.setdefault("out",[]).append(not on)
        elif (x,z) in ontop and not on: bad.append((pid,mode,x,z,d["end"],d["low"]))
R["T1 controls: a centre drop rests on the top, unfrozen; a drop 0.40 m out doesn't"]=all(ctrl.get("centre",[False])) and all(ctrl.get("out",[False]))
print("invalid (broke):", invalid)
R["P0 the probe's drops over the top are valid (nothing broke on landing): %s" % [i for i in invalid if (i[2],i[3]) in ontop]]=not [i for i in invalid if (i[2],i[3]) in ontop]
R["P1 every drop/place over the top (%d points × 2 props × 2 modes) rests ON it (fell: %s)" % (len(ontop)-1,bad)]=not bad
R["P2 the steel ball never rolls off the top (off: %s)" % ball_off]=not ball_off
R["P3 no glass falls off the top (off: %s) or breaks (%s)" % (glass_off,[i for i in invalid if i[0]=="water_glass_0" and (i[2],i[3]) in ontop])]=not glass_off and not [i for i in invalid if i[0]=="water_glass_0" and (i[2],i[3]) in ontop]
print("SUMMARY cap=%s ball_off=%d glass_off=%d broke=%d of %d drops+places per prop" % ("flush" if fl else "raised",len(ball_off),len(glass_off),len(invalid),2*len(grid)), flush=True)
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

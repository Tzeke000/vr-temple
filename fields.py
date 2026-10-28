import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def at(p): return c({"cmd":"propat","prop":p})["at"]
F=c({"cmd":"fields"})["fields"]; print(F)
R={}
m=F["moon"]
def fall(pos):
    c({"cmd":"place","prop":"pp_ball_foam","at":pos}); time.sleep(0.6); return pos[1]-at("pp_ball_foam")[1]
d_moon=fall([m[0],3.0,m[2]]); d_earth=fall([m[0]+3.0,3.0,m[2]+3.0]); print("fell in 0.6 s: moon",round(d_moon,2),"earth",round(d_earth,2))
R["F1 moon zone: a dropped ball falls ~1/6 as far"]= d_earth>1.2 and d_moon < d_earth*0.35
# (bug pass 3) things FALL and BOUNCE at lunar g: drop the bouncy ball from 1.6 m in the zone and outside — fall time √(2h/g),
# the rebound reaches the SAME fraction of the drop (e is the material's, not gravity's), the hop between bounces is √(9.81/1.62)
# = 2.46× longer (Apollo 15's hammer + feather: ~1.2–1.4 s down from hand height)
def drop_track(pos, secs, prop="pp_ball_bouncy"):
    c({"cmd":"place","prop":prop,"at":pos,"v":[0,0,0]}); t0=time.time(); tr=[]
    while time.time()-t0<secs: tr.append((time.time()-t0, c({"cmd":"propat","prop":prop})["at"][1])); time.sleep(0.004)
    imp=[i for i in range(1,len(tr)-1) if tr[i][1]<tr[i-1][1] and tr[i][1]<=tr[i+1][1] and tr[i][1]<0.3]
    imp=[i for k,i in enumerate(imp) if k==0 or tr[i][0]-tr[imp[k-1]][0]>0.15]
    if len(imp)<2: print("  (bounce track: %d impacts, %d samples, min y %.3f)" % (len(imp), len(tr), min(y for _,y in tr))); return None
    yc=tr[imp[0]][1]; apex=max(y for t,y in tr[imp[0]:imp[1]])
    return {"fall":tr[imp[0]][0], "h":tr[0][1]-yc, "rebound":(apex-yc)/(tr[0][1]-yc), "hop":tr[imp[1]][0]-tr[imp[0]][0]}
bm=drop_track([m[0],1.6,m[2]],5.0); be=drop_track([m[0]+3.0,1.6,m[2]+3.7],2.2); print("bounce moon",bm,"earth",be)   # (earth spot clear of F1's foam ball)
if bm and be:
    tf=math.sqrt(2*bm["h"]/1.62)
    R["F1b moon: a ball dropped from 1.6 m lands after √(2h/g) (±10 %%, %.2f s)" % tf]= abs(bm["fall"]-tf)<=0.1*tf
    R["F1c moon: it rebounds to the same fraction of its drop as on Earth (±15 %) — restitution is the material's"]= abs(bm["rebound"]-be["rebound"])<=0.15*be["rebound"]
    R["F1d moon: the hop between bounces is √(9.81/1.62) = 2.46× Earth's (±20 %)"]= abs(bm["hop"]/be["hop"]-2.46)<=0.2*2.46
else: R["F1b moon bounce tracked (two impacts each)"]=False
# fan: off first, a foam ball in the jet stays put; then lever ON and it gets blown
o=F["fan_o"]; d=F["fan_d"]; jet=[o[0]+d[0]*1.2, o[1]+d[1]*1.2, o[2]+d[2]*1.2]
c({"cmd":"place","prop":"pp_ball_foam","at":jet}); time.sleep(1.0); off_y=at("pp_ball_foam")[1]
z=F["z"]; L=F["lever"]; knob=[L[0],L[1]+0.5,L[2]]
c({"cmd":"kick","prop":"ff_fan_lever","at":knob,"j":[z[0]*4,0,z[2]*4]}); time.sleep(1.0)
F2=c({"cmd":"fields"})["fields"]; print("fan:", F2["fan_on"], F2["fan_lever_deg"])
R["F2 fan lever toward you -> fan on"]= F2["fan_on"]
c({"cmd":"place","prop":"pp_ball_foam","at":jet}); time.sleep(1.2); b=at("pp_ball_foam")
hd=[d[0],0,d[2]]; n=math.sqrt(hd[0]**2+hd[2]**2); hd=[hd[0]/n,0,hd[2]/n]
along=sum((b[i]-jet[i])*hd[i] for i in range(3)); print("foam ball blown downwind (horizontal)", round(along,2), "now", b)
R["F3 fan blows a foam ball down the jet"]= along > 0.8
c({"cmd":"place","prop":"pp_crate_5","at":jet}); time.sleep(1.2); cb=at("pp_crate_5"); along2=sum((cb[i]-jet[i])*hd[i] for i in range(3)); print("crate moved along", round(along2,2))
R["F4 a 13 kg crate barely notices the fan"]= along2 < along*0.4
# magnet: a can 0.8 m to the side of the tip gets pulled in; a wooden block doesn't
g=F["mag"]; x=F["x"]; spot=[g[0]-x[0]*0.8, g[1], g[2]-x[2]*0.8]
# (10-26 real magnets: poles at the tips ±0.18 m along x; a magnet's grab is SHORT-ranged)
pole=[g[0]+x[0]*0.18, g[1], g[2]+x[2]*0.18]
near=[pole[0], pole[1]+0.25, pole[2]]                 # 25 cm ABOVE a pole tip, falling onto it
c({"cmd":"place","prop":"pp_can_0","at":near}); time.sleep(1.5); cn=at("pp_can_0"); dp=math.dist(cn,pole); print("steel can dropped onto a pole -> %.3f m from it" % dp)
R["F5 a steel can dropped onto a pole tip STAYS on it (< 12 cm)"]= dp < 0.12
c({"cmd":"place","prop":"pp_can_0","at":spot}); time.sleep(1.5); cn=at("pp_can_0"); dm=math.dist(cn,g); print("can 0.8 m away -> %.2f m from the magnet" % dm)
R["F5b from 0.8 m it is NOT pulled in (real magnets are short-ranged)"]= dm > 0.5
c({"cmd":"place","prop":"pp_throw_0","at":spot}); time.sleep(1.5); rb=at("pp_throw_0"); print("rubber ball to magnet", round(math.dist(rb,g),2))
R["F6 magnet ignores rubber"]= math.dist(rb,g) > 0.5
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

import socket,json,time,math
# MAGNETS (10-26 real dipoles; Zeke+Vale: "attracts steel; repelling magnets desired")
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
def at(p): return c({"cmd":"propat","prop":p})["at"]
def P(i,arg): return c({"cmd":"call","prop":i,"method":"get","args":[arg]})["ret"]
def V(s_): return [float(x) for x in s_.strip("()").split(",")]
c({"cmd":"omniscient","on":True}); time.sleep(1)
a0=at("mag_bar_a"); b0=at("mag_bar_b"); print("bars at", a0, b0)
R={}
# bars: lie them on the table along the line a→b, 12 cm apart (centres), at rest
d=[b0[0]-a0[0],0,b0[2]-a0[2]]; L=math.hypot(d[0],d[2]); u=[d[0]/L,0,d[2]/L]
yaw=math.degrees(math.atan2(-u[2],u[0]))      # rotate so the bar's +X points along u
mid=[(a0[0]+b0[0])/2,a0[1]+0.02,(a0[2]+b0[2])/2]
def setup(flipb):
    c({"cmd":"place","prop":"mag_bar_a","at":[mid[0]-u[0]*0.06,mid[1],mid[2]-u[2]*0.06],"rot":[0,yaw,0]})
    c({"cmd":"place","prop":"mag_bar_b","at":[mid[0]+u[0]*0.06,mid[1],mid[2]+u[2]*0.06],"rot":[0,yaw+(180 if flipb else 0),0]})
    time.sleep(1.5)
    a=at("mag_bar_a"); b=at("mag_bar_b"); return math.dist([a[0],a[2]],[b[0],b[2]])
gap_rep=setup(True)       # N faces N
gap_att=setup(False)      # N faces S
print("12 cm apart -> like poles: %.3f m   unlike poles: %.3f m" % (gap_rep,gap_att))
R["M1 like poles facing REPEL (pushed apart until table friction holds them, > 12.8 cm)"]= gap_rep > 0.128
R["M2 unlike poles facing ATTRACT (snap together end to end: centres ≤ 10.3 cm = touching)"]= gap_att <= 0.103
# the horseshoe and a steel ball: pulled in from 10 cm, ~ignored from 45 cm (real magnets are short-ranged)
print("RESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

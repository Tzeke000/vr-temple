import socket,json,time
# THROW vs FLICK (field test 10-26 P1): a release that asks 15 m/s while the held thing itself is barely moving (a wrist
# flick) — a light can follows the hand and flies; a heavy 7 kg ball can't have been whipped that fast by a hand, so it leaves
# with about what it was really doing (strength-limited).
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
c({"cmd":"warp","to":[-8.4,1.6,-2.0]}); time.sleep(0.6)
R={}
for pid,lo,hi in (("pp_can_0",10.0,15.5),("pp_ball_metal",0.0,4.0)):
    a=c({"cmd":"propat","prop":pid})["at"]
    c({"cmd":"holdtest","prop":pid,"path":[[a[0],a[1]+0.5,a[2],0.6]],"throw":[0,0,-15.0]}); time.sleep(2.5)
    e=[x for x in c({"cmd":"events"})["events"] if x["type"]=="holdtest_throw"]
    got=e[-1]["got"] if e else None
    print(pid,"asked 15 ->",got)
    R["F %s flick: leaves at %.0f–%.1f m/s" % (pid,lo,hi)] = got is not None and lo<=got<=hi
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

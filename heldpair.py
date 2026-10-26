import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
R={}
c({"cmd":"warp","to":[-8.4,1.6,-2.0]}); time.sleep(0.6)
for a,b,minimum in (("pp_crate_0","pp_crate_1",0.25),("pp_can_0","pp_can_1",0.05)):
    print(c({"cmd":"heldpair","a":a,"b":b})); time.sleep(3.0)
    e=[x for x in c({"cmd":"events"})["events"] if x["type"]=="heldpair"]
    print("  ", e[-1] if e else None)
    R["HP two held %s/%s don't pass through (closest ≥ %.2f m), both still held" % (a,b,minimum)] = bool(e) and e[-1]["closest"]>=minimum and e[-1]["held_a"] and e[-1]["held_b"]
print("\nRESULTS"); [print(("PASS " if v else "FAIL ")+k) for k,v in R.items()]

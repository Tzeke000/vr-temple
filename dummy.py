import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
R={}
time.sleep(2); d=c({"cmd":"dummy"})["dummy"]; print("at boot:", d)
R["D1 it stands on its post"]= d["mounted"] and d["standing"]
time.sleep(3); d2=c({"cmd":"dummy"})["dummy"]; R["D2 it stays up (settled, not collapsing)"]= d2["standing"] and d2["awake"] <= 11
c({"cmd":"dummy","part":"chest","kick":[0,0,6]}); time.sleep(0.3); d=c({"cmd":"dummy"})["dummy"]; print("light shove:", d)
R["D3 a light shove doesn't knock it off"]= d["mounted"]
c({"cmd":"dummy","part":"chest","kick":[0,5,60]}); time.sleep(2.5); d=c({"cmd":"dummy"})["dummy"]; print("big hit:", d)
R["D4 a big hit knocks it down"]= (not d["mounted"]) and (not d["standing"])
c({"cmd":"action","name":"ragdoll_reset"}); time.sleep(1.5); d=c({"cmd":"dummy"})["dummy"]; print("stand up:", d)
R["D5 STAND UP re-mounts it"]= d["mounted"] and d["standing"]
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

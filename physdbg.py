import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=20); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
b=c({"cmd":"propat","prop":"pp_lane_ball_0"})["at"]
c({"cmd":"move","to":[b[0]+1.5,b[1],b[2]+2.0]}); time.sleep(1.5)
print(c({"cmd":"physdebug","on":True}))
c({"cmd":"action","name":"lanes_test"}); time.sleep(0.5)
st=c({"cmd":"physdebug","stats":True})["stats"]
print("vertices", st["line_vertices"]); print(st["text"])
off=c({"cmd":"physdebug","on":False}); time.sleep(0.3)
st2=c({"cmd":"physdebug","stats":True})["stats"]
R={"P1 overlay draws shapes+arrows near me": st["line_vertices"] > 200,
   "P2 readout has counters": "awake" in st["text"] and "props" in st["text"],
   "P3 turns off cleanly": off["on"] is False and st2["on"] is False}
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

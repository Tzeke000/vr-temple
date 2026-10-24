import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=30); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
b=c({"cmd":"propat","prop":"pp_lane_ball_0"})["at"]
print("ball0", b)
print(c({"cmd":"physdebug","on":True}))
c({"cmd":"action","name":"lanes_test"}); time.sleep(0.4)
print(c({"cmd":"camset","at":[b[0]+2.5,b[1]+1.6,b[2]+3.0],"look":[b[0],b[1],b[2]-1.0]}))
time.sleep(1.0)
print(c({"cmd":"camsave","path":"/tmp/iris_phys/shots/dbg1.jpg"}))
for i in range(120):
    import os
    if os.path.exists("/tmp/iris_phys/shots/dbg1.jpg"): print("saved after", i); break
    time.sleep(1)

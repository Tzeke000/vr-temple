import socket,json,time
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
c({"cmd":"place","prop":"pp_ball_metal","at":[6.3,0.07,9.5]}); time.sleep(2)
c({"cmd":"place","prop":"pp_ball_metal","at":[6.3,0.065,9.5],"v":[0.4,0,0],"w":[0,0,-0.4/0.06]})
vs=[]
for k in range(14):
    time.sleep(1); b=c({"cmd":"propat","prop":"pp_ball_metal"}); vs.append(b["v"] if not b["sleeping"] else 0)
print("v per s:", vs)

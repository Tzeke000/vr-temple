import socket,json,time,subprocess
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
c({"cmd":"warp","to":[0,1.6,-3]}); c({"cmd":"look","at":[0,1.6,-20]}); time.sleep(0.5)
print(c({"cmd":"action","name":"stage_on"})); time.sleep(1.5)
print("before", c({"cmd":"show","artnet":True})["show"]["artnet"])
subprocess.Popen(["python3","/tmp/iris_phys/artnet_send.py","100"]); time.sleep(1.5)
print("during", c({"cmd":"show"})["show"]["artnet"])
time.sleep(4); print("after stop", c({"cmd":"show"})["show"]["artnet"])

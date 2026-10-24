import socket,json,time,sys
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
a=c({"cmd":"allprops"})["props"]; time.sleep(6); b=c({"cmd":"allprops"})["props"]
awake=[k for k,v in b.items() if not v[3]]; moving=[k for k,v in b.items() if v[2]>0.02]
drift=[(k,a[k][0],b[k][0]) for k in b if abs(a[k][0]-b[k][0])>0.005]; tilted=[k for k,v in b.items() if v[1]<0.98 and not k.startswith("pp_ball")]
print(sys.argv[1] if len(sys.argv)>1 else "", "props", len(b), "awake", len(awake), awake[:6], "moving", moving[:6], "drift", drift[:6], "tilted", len(tilted), tilted[:10])

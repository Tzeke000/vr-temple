import socket,struct,math,time,sys
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
rate=48000; n=150; t=0; dur=float(sys.argv[1]) if len(sys.argv)>1 else 20
ident=b"iris_dj".ljust(32,b"\0")
t0=time.time(); k=0
while time.time()-t0<dur:
    L=[0.3*math.sin(2*math.pi*220*(k*n+i)/rate) for i in range(n)]
    R=[0.3*math.sin(2*math.pi*330*(k*n+i)/rate) for i in range(n)]
    audio=struct.pack("<%df"%n,*L)+struct.pack("<%df"%n,*R)
    pkt=b"MRSR"+struct.pack("<I",47+len(audio))+ident+struct.pack("<BIH",2,rate,len(audio))+audio
    s.sendto(pkt,("127.0.0.1",58710)); k+=1
    nxt=t0+k*n/rate; d=nxt-time.time()
    if d>0: time.sleep(d)

import socket,struct,sys,time
def frame(vals):
    d=bytes(vals)+bytes(512-len(vals))
    return b"Art-Net\x00"+struct.pack("<H",0x5000)+struct.pack(">H",14)+bytes([0,0,0,0])+struct.pack(">H",512)+d
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
vals=[0]*108
for i in range(10): vals[i*8:i*8+8]=[128,128,255,255,0,0,0,128]   # movers: centre, full, red
vals[80:86]=[255,64,0,255,0,128]   # laser 1: on, fan, green
vals[104:108]=[255,51,255,0]       # master full, wall mode 1, bright, engine off
for k in range(int(sys.argv[1]) if len(sys.argv)>1 else 50):
    s.sendto(frame(vals),("127.0.0.1",6454)); time.sleep(0.04)

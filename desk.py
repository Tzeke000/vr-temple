import socket,json,time,struct
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
u=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
def frame(vals):
    d=bytes(vals)+bytes(512-len(vals))
    return b"Art-Net\x00"+struct.pack("<H",0x5000)+struct.pack(">H",14)+bytes([0,0,0,0])+struct.pack(">H",512)+d
def send(st, n=25):
    vals=[0]*118; vals[104:118]=st
    for k in range(n): u.sendto(frame(vals),("127.0.0.1",6454)); time.sleep(0.04)
print(c({"cmd":"warp","to":[0,1.6,-3.0]})); print(c({"cmd":"action","name":"stage_on"})); time.sleep(1.5)
print(c({"cmd":"show","artnet":True})["show"]["artnet"])
R={}
# master,wall,bright,control, look,color,hue,strobe,laser,speed,dim,hit,drop,react
send([255,0,255,0, 113,140,0,0,108,200,128,0,0,0]); d=c({"cmd":"show"})["show"]; print(d["look"], d["desk"])
R["D1 desk look = fan (overrides auto)"]= d["desk"]["look"]==4 and d["look"]=="circles" or d["desk"]["look"]==4
R["D2 colour preset blue"]= d["desk"]["color"]==6
R["D3 laser pattern scan"]= d["desk"]["laser"]=="scan"
R["D4 speed > 1"]= d["desk"]["speed"]>1.5
R["D5 dimmer half"]= abs(d["desk"]["dim"]-0.5)<0.02
send([255,0,255,0, 0,0,128,90,0,0,255,255,0,200]); d=c({"cmd":"show"})["show"]; print(d["desk"])
R["D6 hue picker on, auto look"]= d["desk"]["hue"]>0.49 and d["desk"]["look"]==0
R["D7 strobe + hit + react"]= d["desk"]["strobe"]>0.3 and d["desk"]["hit"] and d["desk"]["react"]>1.5
l0=d["look"]; send([255,0,255,0, 0,0,0,0,0,0,255,0,255,0]); d=c({"cmd":"show"})["show"]; print("after DROP:", l0, "->", d["look"], d["lasers"])
R["D8 DROP button -> hype look"]= d["look"] in ("crossfire","ballyhoo","sweep") and d["lasers"]
send([255,0,255,200, 0,0,0,0,0,0,255,0,0,0]); d=c({"cmd":"show"})["show"]; print("control 200:", d["desk"], d["artnet"]["stage_105_118"])
R["D9 QLC+ manual mode: desk ignored"]= d["desk"]["dim"]==1.0 and d["desk"]["look"]==0
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

import socket,json,time,math
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
c({"cmd":"omniscient","on":True}); c({"cmd":"warp","to":[-8.0,1.5,11.5]}); time.sleep(0.5)
pp={p["id"]:p for p in c({"cmd":"state"})["props_near"]}
# tub centre: water bar (-9.5,0,10.8) rotated to face spawn; find it from the bar's props: place over tub via relative offset
ids=["float_boat","float_steel_ball","float_shell_ball","float_wood_block","water_glass_1"]
print({i:(pp[i]["at"],pp[i]["kg"]) for i in ids if i in pp})
cx,cz=-9.77,8.82; ax=(-0.186,-0.982)
for k,i in enumerate(ids):
    o=(k-2)*0.2
    print(i, c({"cmd":"place","prop":i,"at":[cx+ax[0]*o, 0.62, cz+ax[1]*o]}))
for t in range(8):
    time.sleep(0.6)
    pp={p["id"]:p for p in c({"cmd":"state"})["props_near"]}
    print(round((t+1)*0.6,1), {i:pp[i]["at"][1] for i in ids if i in pp})

import socket,json,time,subprocess,re,os
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); W=time.sleep
B="/tmp/iris_phys/mp"; IV=B+"/xs/godot/app_userdata/VR Iris/invites/listener/invite.txt"
me.c({"cmd":"move","to":[0,1.6,-3.0],"speed":5}); W(5); me.c({"cmd":"look","at":[0,1.6,-20]}); W(1)
me.c({"cmd":"action","name":"stage_on"}); W(2)
dk=me.c({"cmd":"dj","op":"decks","deck":0,"do":"next"})["decks"]
while dk["decks"][0]["track"]!="kick128.wav": dk=me.c({"cmd":"dj","op":"decks","deck":0,"do":"next"})["decks"]
me.c({"cmd":"dj","op":"decks","xfade":-1,"deck":0,"do":"play"}); W(2)
env=dict(os.environ, XDG_DATA_HOME=B+"/xl")
out=subprocess.run(["timeout","40","/home/iris/.local/bin/godot","--headless","--path","/data/projects/vr_iris/project","--","--desktop","--join=127.0.0.1:7801","--code="+open(IV).read().strip(),"--nettest=listen","--bus=Music","--at=0,0,-12","--yaw=0"],env=env,capture_output=True,text=True,cwd="/data/projects/vr_iris/project")
print(re.findall(r"VOICE RMS.*|\[nettest\] SHOW.*", out.stdout))

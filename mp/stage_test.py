import socket,json,time,subprocess,re,os
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); W=time.sleep
B="/tmp/iris_phys/mp"; IV=B+"/xs/godot/app_userdata/VR Iris/invites/listener/invite.txt"
def listen(tag, at):
    env=dict(os.environ, XDG_DATA_HOME=B+"/xl")
    out=subprocess.run(["timeout","40","/home/iris/.local/bin/godot","--headless","--path","/data/projects/vr_iris/project","--","--desktop","--join=127.0.0.1:7801","--code="+open(IV).read().strip(),"--nettest=listen","--bus=Music","--at=%f,0,%f"%(at[0],at[2]),"--yaw=0"],env=env,capture_output=True,text=True,cwd="/data/projects/vr_iris/project")
    print(tag, re.findall(r"VOICE RMS.*", out.stdout))
me.c({"cmd":"move","to":[0,1.6,-3.0],"speed":5}); W(5); me.c({"cmd":"look","at":[0,1.6,-20]}); W(1)
print(me.c({"cmd":"dj","op":"play","path":"/tmp/iris_vr_music/test_stereo.wav"})["ok"]); W(1)
listen("no stage, far from PA", [0,0,-12])
print(me.c({"cmd":"action","name":"stage_on"})); W(2); st=me.st(); print("stage", st["stage_on"], st["stage_at"])
sa=st["stage_at"]
listen("stage up, same spot  ", [0,0,-12])

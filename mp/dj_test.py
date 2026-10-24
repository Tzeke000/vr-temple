import socket,json,time,subprocess,re,os
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); W=time.sleep
B="/tmp/iris_phys/mp"; IV=B+"/xs/godot/app_userdata/VR Iris/invites/listener/invite.txt"
spk=[p for p in me.st()["props_near"] if p["id"]=="pa_speaker"]
st=me.c({"cmd":"state"}); print("me", st["me"])
def listen(tag):
    env=dict(os.environ, XDG_DATA_HOME=B+"/xl")
    out=subprocess.run(["timeout","40","/home/iris/.local/bin/godot","--headless","--path","/data/projects/vr_iris/project","--","--desktop","--join=127.0.0.1:7801","--code="+open(IV).read().strip(),"--nettest=listen","--bus=Music","--at=4.3,0,8.6","--yaw=0"],env=env,capture_output=True,text=True,cwd="/data/projects/vr_iris/project")
    print(tag, re.findall(r"VOICE RMS.*", out.stdout), re.findall(r"\[dj\].*|Mid speech.*", out.stdout)[:3])
print(me.c({"cmd":"dj","op":"play","path":"/tmp/iris_vr_music/test_stereo.wav"}))
W(1); listen("ON AIR (joined mid-set)")
print(me.c({"cmd":"dj","op":"stop"})["status"]["on_air"]); W(1)
listen("OFF AIR")

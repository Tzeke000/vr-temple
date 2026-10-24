import socket,json,time,subprocess,re,os
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); W=time.sleep
B="/tmp/iris_phys/mp"; IV=B+"/xs/godot/app_userdata/VR Iris/invites/listener/invite.txt"
print(me.c({"cmd":"dj","op":"reastream"})["ok"])
sender=subprocess.Popen(["python3","/tmp/iris_phys/rs_send.py","30"]); W(2)
print("status", {k:v for k,v in me.c({"cmd":"dj"})["status"].items() if k in ("reastream_seen","reastream_live","on_air","source")})
env=dict(os.environ, XDG_DATA_HOME=B+"/xl")
out=subprocess.run(["timeout","40","/home/iris/.local/bin/godot","--headless","--path","/data/projects/vr_iris/project","--","--desktop","--join=127.0.0.1:7801","--code="+open(IV).read().strip(),"--nettest=listen","--bus=Music","--at=4.3,0,8.6","--yaw=0"],env=env,capture_output=True,text=True,cwd="/data/projects/vr_iris/project")
print("listener at the PA speaker:", re.findall(r"VOICE RMS.*", out.stdout))
sender.kill()

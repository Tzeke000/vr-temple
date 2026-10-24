import socket,json,time,subprocess,threading,re,os
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
B="/tmp/iris_phys/mp"; IV=B+"/xs/godot/app_userdata/VR Iris/invites/listener/invite.txt"
pa=[p for p in me.st()["props_near"] if p["id"]=="pa_mic"]
t.c({"cmd":"move","to":[4.0,1.6,27.0],"speed":6})
me.c({"cmd":"move","to":[3.9,1.45,8.3]}); W(8)
mic=[p for p in me.st()["props_near"] if p["id"]=="pa_mic"][0]["at"]; spk=[p for p in me.st()["props_near"] if p["id"]=="pa_speaker"][0]["at"]
print("mic", mic, "speaker", spk)
print("grab mic", me.c({"cmd":"grab","side":"R","prop":"pa_mic"})); W(2.5)
print([e["type"] for e in me.ev() if "grab" in e["type"]])
def listen(tag):
    stop=[False]
    def talk():
        while not stop[0]:
            t.c({"cmd":"voice","path":"/tmp/iris_vr_voice/tone.wav"}); W(4.5)
    th=threading.Thread(target=talk); th.start()
    env=dict(os.environ, XDG_DATA_HOME=B+"/xl")
    out=subprocess.run(["timeout","40","/home/iris/.local/bin/godot","--headless","--path","/data/projects/vr_iris/project","--","--desktop","--join=127.0.0.1:7801","--code="+open(IV).read().strip(),"--nettest=listen","--at=%f,0,%f"%(spk[0],spk[2]+1.0),"--yaw=0"],env=env,capture_output=True,text=True,cwd="/data/projects/vr_iris/project")
    stop[0]=True; th.join()
    rms=re.findall(r"VOICE RMS.*", out.stdout); print(tag, rms, me.c({"cmd":"pa"})["pa"])
# 1) mic at Tester's mouth
me.c({"cmd":"move","to":[4.0,1.6,26.45],"close":True}); W(6)
th_=t.st()["me"]; me.c({"cmd":"hand","side":"R","to":[th_[0],th_[1]-0.07,th_[2]-0.08]}); W(1.5)
listen("MIC AT MOUTH ")
# 2) mic away (2 m off)
me.c({"cmd":"hand","side":"R","rest":True}); me.c({"cmd":"move","to":[6.0,1.6,26.0]}); W(3)
listen("MIC AWAY     ")

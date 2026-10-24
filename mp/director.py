import socket,json,time
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
me.c({"cmd":"move","to":[0,1.6,-3.0],"speed":5}); t.c({"cmd":"move","to":[1,1.6,-6.0],"speed":5}); W(5)
print(me.c({"cmd":"action","name":"stage_on"})); W(2)
print(me.c({"cmd":"dj","op":"play","path":"/tmp/iris_vr_music/sections.wav"})["ok"])
secs=[]; looks=[]
for i in range(84):
    W(0.5); a=me.c({"cmd":"show"})["show"]; b=t.c({"cmd":"show"})["show"]
    secs.append(a["section"]); looks.append(a["look"])
    if i%2==1: print(f"{(i+1)*0.5:5.1f}s ME {a['section']:6} look={a['look']:9} lasers={a['lasers']} bpm={a['bpm']} ef={a['energy_fast']} em={a['energy_main']} bass={a['bass_vs_main']} | TESTER look={b['look']:9} sec={b['section']}")
me.c({"cmd":"dj","op":"stop"})
seq=[s for k,s in enumerate(secs) if k==0 or secs[k-1]!=s]; print("section sequence:", seq)

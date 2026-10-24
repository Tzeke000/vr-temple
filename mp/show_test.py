import socket,json,time
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
me=Bot(7795); t=Bot(7796); W=time.sleep
me.c({"cmd":"move","to":[0,1.6,-3.0],"speed":5}); W(5); me.c({"cmd":"look","at":[0,1.6,-20]}); W(1)
print(me.c({"cmd":"action","name":"stage_on"})); W(2)
dk=me.c({"cmd":"dj","op":"decks","deck":0,"do":"next"})["decks"]
while dk["decks"][0]["track"]!="kick128.wav": dk=me.c({"cmd":"dj","op":"decks","deck":0,"do":"next"})["decks"]
print("deck A:", dk["decks"][0]["track"]); me.c({"cmd":"dj","op":"decks","xfade":-1,"deck":0,"do":"play"})
for i in range(8):
    W(2.5); a=me.c({"cmd":"show"})["show"]; b=t.c({"cmd":"show"})["show"]
    print(round((i+1)*2.5,1), "ME:", a["look"], a["bpm"], round(a["energy"],2), a["music"], "| TESTER:", b["look"], b["bpm"], round(b["energy"],2), b["music"])
print(me.c({"cmd":"show","look":5,"strobe":1.0})["show"]["look"]); W(1); print("tester after DJ picks look 5:", t.c({"cmd":"show"})["show"]["look"])

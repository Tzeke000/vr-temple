import socket,json,time,math,struct,wave,os
# MY VOICE TRAILS OFF WHEN I'M HUSHED (10-31, Zeke: "fade out over ~300-500 ms instead of a hard cut", VR + room).
# My real control socket: I start a 6 s line through Voice.speak_wav, then hush it —
#  V1 hush with no fade_ms = the old hard cut (feed gone at once)      V2 hush fade_ms=400 → still speaking ~0.2 s later
#  V3 …and silent by ~0.4 s + the 0.1 s footer (well before the 6 s line would have ended)
#  V4 the reply says how long the trail-off is (fading_s ≈ 0.4)        V5 hush with nothing playing = nothing to fade
s=socket.create_connection(("127.0.0.1",7795),timeout=8); f=s.makefile()
def c(d): s.sendall((json.dumps(d)+"\n").encode()); return json.loads(f.readline())
R={}
os.makedirs("/tmp/iris_vr_voice", exist_ok=True)
TONE="/tmp/iris_vr_voice/fade_tone.wav"
if not os.path.exists(TONE):
    with wave.open(TONE,"wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(48000)
        w.writeframes(b"".join(struct.pack("<h", int(9000*math.sin(2*math.pi*300*i/48000))) for i in range(48000*6)))
def spk(): return c({"cmd":"speaking"}).get("speaking")
print("voice", c({"cmd":"voice","path":TONE})); time.sleep(0.5)
a=spk(); h=c({"cmd":"hush"}); time.sleep(0.05); b=spk()
print("hard: before", a, "reply", h, "after", b)
R["V1 hush with no fade_ms = the old hard cut (speaking %s → %s)" % (a,b)] = a is True and b is False and h.get("fading_s",0)==0
print("voice", c({"cmd":"voice","path":TONE})); time.sleep(0.5)
t0=time.time(); h=c({"cmd":"hush","fade_ms":400}); seq=[]
while time.time()-t0 < 1.2: seq.append((round(time.time()-t0,2), spk())); time.sleep(0.05)
print("fade reply", h, "speaking over time", seq)
on_at_02=[v for t,v in seq if 0.15<=t<=0.25]; off_t=next((t for t,v in seq if not v), None)
R["V2 hush fade_ms=400: still trailing off ~0.2 s later"] = bool(on_at_02) and all(on_at_02)
R["V3 …and done by ~0.4-0.6 s (off at %s s), long before the 6 s line's end" % off_t] = off_t is not None and 0.3 <= off_t <= 0.7
R["V4 the reply says the trail-off length (fading_s %s)" % h.get("fading_s")] = abs(float(h.get("fading_s",0))-0.4) < 0.03
h=c({"cmd":"hush","fade_ms":400})
R["V5 hush with nothing playing: nothing to fade (fading_s %s)" % h.get("fading_s")] = h.get("fading_s")==0 and spk() is False
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k,v in R.items()]

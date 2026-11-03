"""mp/hearwhere.py — WHERE A VOICE CAME FROM + THE INTERCOM + I FACE WHO I ANSWER (Zeke 11-02: "this person spoke and they
were to the left … really close behind me … far behind me … through the intercom that me and you have — that way you know
where to turn"; 10-28 "face me while you talk — you're muffled, you turned away"). Local MP world (mp/up.sh: server :7801,
me = Iris :7795 with ears spooling to mp/hear_spool, Tester :7796). No STT: Tester plays a 2 s tone through the REAL voice
path and the checks read my ears' sidecar (what scripts/vr/vr_hear.py turns into the heard line).
  D1 front-left / D2 right / D3 close behind (1.2 m): dir + bearing sign + dist_now_m, relative to MY gaze (looking −Z)
  D4 I turn to look at them → the same spot is now "front" (it's my head that counts, not the world)
  I1 far (> 15 m), NOT on my intercom → dropped as far (unchanged ears)    I2 far, on my intercom → kept, via intercom,
     atten = the comm level (−14 dB), still has a direction         I3 on my intercom but near → via air (spatial level)
  F1 voice face=Tester → my eye turns to them: their next line is "front"   F2 face=<nobody> → faced "" and nothing breaks
"""
import json, math, os, struct, time, wave
B = "/tmp/iris_phys/mp"
exec(open(B + "/m.py").read().split("me=Bot(7795)")[0])
me = Bot(7795); t = Bot(7796); W = time.sleep; R = {}
SPOOL = B + "/hear_spool"
for f in os.listdir(SPOOL) if os.path.isdir(SPOOL) else []: os.remove(os.path.join(SPOOL, f))
TONE = "/tmp/iris_vr_voice/where_tone.wav"
os.makedirs("/tmp/iris_vr_voice", exist_ok=True)
if not os.path.exists(TONE):
    with wave.open(TONE, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(48000)
        w.writeframes(b"".join(struct.pack("<h", int(9000 * math.sin(2 * math.pi * 300 * i / 48000))) for i in range(int(48000 * 2.0))))

def goto(b, p, speed=8, tol=0.5, secs=25):
    b.c({"cmd": "move", "to": p, "speed": speed}); t0 = time.time()
    while time.time() - t0 < secs:
        if math.dist(b.st()["me"], p) < tol: return True
        W(0.3)
    print("goto: didn't reach", p, "— at", b.st()["me"]); return False

def line(tag):
    """Tester speaks (tone) → the line my ears closed + its sidecar (or {} if dropped)"""
    seq0 = me.c({"cmd": "hearing"})["stats"]
    n0 = seq0["written"] + seq0["dropped_far"] + seq0["dropped_short"]
    t.c({"cmd": "voice", "path": TONE})
    for _ in range(40):
        W(0.25); h = me.c({"cmd": "hearing"}); s = h["stats"]
        if s["written"] + s["dropped_far"] + s["dropped_short"] > n0: break
    last = h["last"]; side = {}
    if last.get("kept"):
        side = json.load(open(last["file"] + ".json"))
    print(tag, "last", last, "\n   side", {k: side.get(k) for k in ("dir", "bearing_deg", "elev_deg", "dist_now_m", "dist_m", "via", "atten_db", "at", "me")})
    return last, side

ME = [0, 1.6, 4.0]
goto(me, ME, 4); me.c({"cmd": "look", "at": [0, 1.6, -20]}); W(1.5)
print("ears", me.c({"cmd": "hearing"}))
print("intercom default", me.c({"cmd": "intercom"}))

goto(t, [-2.0, 1.6, 2.0]); W(0.5)
_, s = line("D1")
R["D1 front-left of my gaze → dir front-left, bearing < 0"] = s.get("dir") == "front-left" and -67.5 <= s.get("bearing_deg", 0) < -22.5 and s.get("via") == "air"
goto(t, [2.5, 1.6, 4.0]); W(0.5)
_, s = line("D2")
R["D2 off to my right → dir right, bearing ≈ +90"] = s.get("dir") == "right" and abs(s.get("bearing_deg", 0) - 90) < 15
goto(t, [0.0, 1.6, 5.2], speed=4, tol=0.3); W(0.5)
_, s = line("D3")
R["D3 close behind me → behind, dist_now_m ≤ 1.6"] = s.get("dir") == "behind" and s.get("dist_now_m", 99) <= 1.6

goto(t, [2.5, 1.6, 4.0]); me.c({"cmd": "look", "at": [2.5, 1.6, 4.0]}); W(1.5)
_, s = line("D4")
R["D4 I turn to them → the same spot is now front"] = s.get("dir") == "front" and abs(s.get("bearing_deg", 99)) < 15
me.c({"cmd": "look", "at": [0, 1.6, -20]}); W(1.0)

# the intercom
FAR = [4.0, 1.6, 27.0]
goto(t, FAR, speed=9, tol=1.0, secs=30); W(0.5)
d = math.dist(me.st()["me"], t.st()["me"]); print("far distance", round(d, 1))
far0 = me.c({"cmd": "hearing"})["stats"]["dropped_far"]
last, s = line("I1")
R["I1 far (>15 m), not on my intercom → dropped far"] = d > 15 and not last.get("kept") and last.get("drop") == "far" and me.c({"cmd": "hearing"})["stats"]["dropped_far"] == far0 + 1
print("intercom → tester", me.c({"cmd": "intercom", "to": ["Tester"]}))
last, s = line("I2")
R["I2 far, on my intercom → kept, via intercom, at the comm level (−14 dB)"] = last.get("kept") is True and s.get("via") == "intercom" and abs(s.get("atten_db", 0) + 14.0) < 0.15
R["I2 …and it still says where they are (behind, bearing ≈ +170, ~23 m)"] = s.get("dir") == "behind" and 160 <= s.get("bearing_deg", 0) <= 180 and s.get("dist_now_m", 0) > 15
goto(t, [-2.0, 1.6, 2.0], speed=9); W(0.5)
_, s = line("I3")
R["I3 on my intercom but near → via air, spatial level (> −14 dB)"] = s.get("via") == "air" and s.get("atten_db", -99) > -14.0
print("intercom → default", me.c({"cmd": "intercom", "to": ["zeke"]}))

# face who I answer
goto(t, [2.5, 1.6, 4.0]); me.c({"cmd": "look", "at": [0, 1.6, -20]}); W(1.5)
r = me.c({"cmd": "voice", "path": TONE, "face": "tester"}); print("F1 voice face", r)
W(2.5)
_, s = line("F1")
R["F1 voice face=Tester → faced Tester; their next line is front"] = r.get("ok") and r.get("faced") == "Tester" and s.get("dir") == "front"
r = me.c({"cmd": "voice", "path": TONE, "face": "nobody"}); print("F2", r)
R["F2 face=<nobody here> → faced '' and the line still plays"] = r.get("ok") and r.get("faced") == "" and r.get("seconds", 0) > 1.5
me.c({"cmd": "hush"})
print("spool left:", len(os.listdir(SPOOL)))
for f in os.listdir(SPOOL): os.remove(os.path.join(SPOOL, f))
for k, v in R.items(): print(("PASS " if v else "FAIL ") + k)

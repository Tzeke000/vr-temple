# MY EARS (Zeke 10-25): per-speaker speech-to-text in the temple. Needs mp/up.sh (vr.sh mp hear does it): server :7801,
# me (bot "Iris", ctl 7795, ears spool → mp/hear_spool), Tester (ctl 7796). This suite adds a 2nd talker (invite
# "listener", ctl 7797) and runs the transcriber (IRIS scripts/vr/vr_hear.py) on the TEST spool → a TEST heard.jsonl.
#  H1 a near sentence lands with the right speaker + times     H2 two people talking AT ONCE → two separate right lines
#  H3 a speaker beyond 15 m → nothing transcribed (bot drops it) H4 "Hey Iris, …" → addressed + attending; that speaker's
#     next line stays attending; someone else's line does not
#  H5 (11-02) the line says WHERE: I look −Z, Tester stands 2 m behind me → dir behind, where "close, behind me (2.0 m)", via air
#  IRIS_REPO=<an IRIS worktree> runs that worktree's vr_hear.py (default the live checkout)
import json, os, subprocess, time, difflib, re, urllib.request, socket
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
B = "/tmp/iris_phys/mp"; W = time.sleep
SPOOL = B + "/hear_spool"; OUT = B + "/hear_heard.jsonl"; ATT = B + "/hear_attention.json"
VOICE = "/tmp/iris_vr_voice"; os.makedirs(VOICE, exist_ok=True)
for f in (OUT, ATT):
    if os.path.exists(f): os.remove(f)
for f in os.listdir(SPOOL) if os.path.isdir(SPOOL) else []: os.remove(os.path.join(SPOOL, f))
R = {}

def synth(name, text):
    p = f"{VOICE}/hear_{name}.wav"
    if not os.path.exists(p) or os.path.getsize(p) < 1000:   # (10-29: a crash mid-synth cached a 0-byte wav forever → H1 silent)
        req = urllib.request.Request("http://127.0.0.1:8769/synth", data=json.dumps({"text": text, "rate": 48000}).encode(), headers={"Content-Type": "application/json"})
        data = urllib.request.urlopen(req, timeout=60).read()
        open(p + ".tmp", "wb").write(data); os.replace(p + ".tmp", p)
    return p
S = {"a": "The fountain in the courtyard is running again, and the water looks really blue today.",
     "b1": "Somebody left a wooden ladder leaning against the big stone archway.",
     "b2": "My favourite song tonight was the slow one with the piano at the end.",
     "c": "This sentence comes from very far away across the whole temple garden.",
     "d1": "Hey Iris, can you come over here and help me with the chess board?",
     "d2": "The white knight goes on the square right next to the bishop.",
     "e": "I think the lanterns look nicer when the sun goes down."}
WAV = {k: synth(k, v) for k, v in S.items()}

# the 2nd talker
IV = B + "/xs/godot/app_userdata/VR Iris/invites/listener/invite.txt"
lst = subprocess.Popen(["timeout", "300", "/home/iris/.local/bin/godot", "--headless", "--path", os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"), "--", "--bot",
                        "--join=127.0.0.1:7801", "--code=" + open(IV).read().strip(), "--ctl-port=7797"],
                       env=dict(os.environ, XDG_DATA_HOME=B + "/xl"), stdout=open(B + "/listener_bot.log", "w"), stderr=subprocess.STDOUT)
# the transcriber, on the test spool
stt = subprocess.Popen(["/home/iris/venvs/iris-v100/bin/python", os.environ.get("IRIS_REPO", "/home/iris/IRIS") + "/scripts/vr/vr_hear.py", "--spool", SPOOL, "--out", OUT, "--state", ATT],
                       stdout=open(B + "/hear_stt.log", "w"), stderr=subprocess.STDOUT)
for i in range(40):
    try: l = Bot(7797); break
    except OSError: W(1)
me = Bot(7795); t = Bot(7796)
me.c({"cmd": "move", "to": [0, 1.6, 4.0]}); me.c({"cmd": "look", "at": [0, 1.6, -20]}); t.c({"cmd": "move", "to": [0, 1.6, 6.0]}); l.c({"cmd": "move", "to": [1.6, 1.6, 5.0]}); W(7)
for b in (t, l): b.c({"cmd": "look", "at": me.st()["me"]})
W(1); print("people I see:", [(p["name"], p["dist_m"], p["facing_me"]) for p in me.st()["people"]])
print("ears:", me.c({"cmd": "hearing"}))
for i in range(60):
    if "ready" in open(B + "/hear_stt.log").read(): break
    W(1)
print("stt:", open(B + "/hear_stt.log").read().strip().splitlines()[-1:])

def lines():
    return [json.loads(x) for x in open(OUT)] if os.path.exists(OUT) else []
def wait_lines(n, secs=25):
    for _ in range(int(secs * 2)):
        if len(lines()) >= n: break
        W(0.5)
    W(1.0); return lines()
def words(s): return re.sub(r"[^a-z ]+", " ", s.lower()).split()
def sim(a, b): return difflib.SequenceMatcher(None, words(a), words(b)).ratio()
def say(bot, k):
    r = bot.c({"cmd": "voice", "path": WAV[k]}); return time.time(), r.get("seconds", 0)

# H1 a near sentence
t0, dur = say(t, "a"); L = wait_lines(1); x = L[0] if L else {}
print("H1", json.dumps(x)[:400])
R["H1 near line: right speaker"] = x.get("speaker") == "Tester"
R["H1 near line: right words (≥0.9)"] = sim(x.get("text", ""), S["a"]) >= 0.9
R["H1 times: start within 1 s of when they spoke"] = abs(x.get("ts", 0) - t0) < 1.0
R["H1 times: length ≈ the sentence (±1 s)"] = abs((x.get("ts_end", 0) - x.get("ts", 0)) - dur) < 1.0
R["H5 where: Tester 2 m behind me → behind, 'close, behind me (2.0 m)', via air"] = x.get("dir") == "behind" and x.get("where") == "close, behind me (2.0 m)" and x.get("via") == "air"
R["H1 not addressed / not attending"] = x.get("addressed") is False and x.get("attending") is False

# H2 two people at once
n0 = len(lines()); ta, da = say(t, "b1"); tb, db = say(l, "b2")
L = wait_lines(n0 + 2)[n0:]
print("H2", [(y["speaker"], y["text"], round(y["ts"] - ta, 2), round(y["ts_end"] - ta, 2)) for y in L])
by = {y["speaker"]: y for y in L}
R["H2 two separate lines"] = len(L) == 2 and set(by) == {"Tester", "Listener"}
R["H2 Tester's words right (≥0.9)"] = sim(by.get("Tester", {}).get("text", ""), S["b1"]) >= 0.9
R["H2 Listener's words right (≥0.9)"] = sim(by.get("Listener", {}).get("text", ""), S["b2"]) >= 0.9
R["H2 they really overlapped (≥2 s)"] = len(by) == 2 and min(by["Tester"]["ts_end"], by["Listener"]["ts_end"]) - max(by["Tester"]["ts"], by["Listener"]["ts"]) >= 2.0

# H3 far speaker (> 15 m)
far0 = me.c({"cmd": "hearing"})["stats"]["dropped_far"]
t.c({"cmd": "move", "to": [4.0, 1.6, 27.0], "speed": 8}); W(6)
d = [p["dist_m"] for p in me.st()["people"] if p["name"] == "Tester"]
print("H3 Tester distance", d)
n0 = len(lines()); say(t, "c"); W(9); L = wait_lines(n0 + 1, 6)[n0:]
far1 = me.c({"cmd": "hearing"})
print("H3 lines", L, "ears", far1["stats"], far1["last"])
R["H3 far speaker (>15 m) really far"] = bool(d) and d[0] > 15.0
R["H3 nothing transcribed"] = not any(sim(y["text"], S["c"]) > 0.3 for y in L)
R["H3 bot dropped it as far (not spooled)"] = far1["stats"]["dropped_far"] == far0 + 1 and far1["last"].get("drop") == "far"

# H4 attention
t.c({"cmd": "move", "to": [0, 1.6, 6.0], "speed": 8}); W(6); t.c({"cmd": "look", "at": me.st()["me"]}); W(1)
n0 = len(lines()); say(t, "d1"); L1 = wait_lines(n0 + 1)[n0:]
W(2); say(t, "d2"); L2 = wait_lines(n0 + 2)[n0 + 1:]
say(l, "e"); L3 = wait_lines(n0 + 3)[n0 + 2:]
print("H4", [(y["speaker"], y["text"], y["addressed"], y["attending"]) for y in L1 + L2 + L3])
y1 = L1[0] if L1 else {}; y2 = L2[0] if L2 else {}; y3 = L3[0] if L3 else {}
R["H4 'Hey Iris…' → addressed + attending"] = y1.get("speaker") == "Tester" and y1.get("addressed") is True and y1.get("attending") is True and sim(y1.get("text", ""), S["d1"]) >= 0.8
R["H4 same speaker's next line stays attending (not addressed)"] = y2.get("speaker") == "Tester" and y2.get("addressed") is False and y2.get("attending") is True
R["H4 someone else's line is NOT attending"] = y3.get("speaker") == "Listener" and y3.get("attending") is False
att = json.load(open(ATT)) if os.path.exists(ATT) else {}
R["H4 attention state names Tester only"] = att.get("attending_now") == ["Tester"]
print("attention", att)
print("spool left:", os.listdir(SPOOL))
R["spool cleaned up"] = os.listdir(SPOOL) == []

stt.terminate(); lst.terminate()
for k, v in R.items(): print(("PASS " if v else "FAIL ") + k)

# MY "MM-HM" IN THE TEMPLE (10-31, Zeke: the room's turn-taking must also work in VR). Local MP world (server :7801, me =
# Iris :7795 with ears → mp/vrbc_spool, Tester :7796). The transcriber (IRIS scripts/vr/vr_hear.py, VR_IRIS = the repo or a
# worktree) runs on the TEST spool with backchannels forced on (its own control file: vr_backchannel, any speaker) and
# talks to MY TEST BOT (:7795), never the real one.
#  B1 Tester says "Hey Iris …" for > 4 s, pauses mid-PHRASE (one synth line cut at a word gap ~5.8 s: smart-turn 0.54 there;
#     at the "courtyard," comma it reads 0.71 = done, rightly), then goes on → I play ONE backchannel clip in that pause
#  B2 …it played through my real voice path (my body was speaking during the pause)
#  B3 …and it never became their words: the heard lines are theirs only, and none of them is just "mm-hm"
#  B4 a short line (< 4 s) with a pause after it → no backchannel
import json, os, subprocess, time, re
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
B = "/tmp/iris_phys/mp"; W = time.sleep
IRIS = os.environ.get("VR_IRIS", "/home/iris/IRIS")
SPOOL = B + "/hear_spool"; OUT = B + "/vrbc_heard.jsonl"; ATT = B + "/vrbc_attention.json"
CTL = B + "/vrbc_control.json"; LOG = B + "/vrbc_stt.log"
VOICE = "/tmp/iris_vr_voice"; os.makedirs(VOICE, exist_ok=True)
for p in (OUT, ATT):
    if os.path.exists(p): os.remove(p)
for p in os.listdir(SPOOL) if os.path.isdir(SPOOL) else []: os.remove(os.path.join(SPOOL, p))
json.dump({"vr_backchannel": True, "backchannel_cfg": {"vr_speakers": "*"}}, open(CTL, "w"))
R = {}
def synth(name, text):
    p = f"{VOICE}/vrbc_{name}.wav"
    if not os.path.exists(p) or os.path.getsize(p) < 1000:
        req = urllib.request.Request("http://127.0.0.1:8769/synth", data=json.dumps({"text": text, "rate": 48000}).encode(), headers={"Content-Type": "application/json"})
        open(p + ".tmp", "wb").write(urllib.request.urlopen(req, timeout=60).read()); os.replace(p + ".tmp", p)
    return p
import urllib.request
S = {"a1": "Hey Iris, so I was thinking about the big stone tower that we built together yesterday afternoon, the one right next to the old fountain in the courtyard, and maybe the",
     "a2": "wooden bridge that goes across the river to the garden.",
     "s1": "Iris, look at that"}
S["long"] = ("Hey Iris, so I was thinking about the big stone tower that we built together yesterday afternoon, the one right "
             "next to the old fountain in the courtyard, and maybe tomorrow we could add a wooden bridge across the river.")
WAV = {k: synth(k, v) for k, v in S.items()}
# A synth call always ENDS like a finished sentence (falling pitch) - smart-turn rightly hears "done" there. A real
# mid-thought pause sits INSIDE the flow: cut ONE long line at a word gap near 7 s → a1 (mid-flow) + a2 (the rest).
import wave, struct
def cut_mid(src, at_s, a_out, b_out):
    with wave.open(src) as w:
        sr = w.getframerate(); x = w.readframes(w.getnframes())
    s16 = struct.unpack("<%dh" % (len(x) // 2), x); fr = int(sr * 0.02)
    lo, hi = int(at_s * sr) // fr, int((at_s + 1.2) * sr) // fr
    e = [sum(v * v for v in s16[i * fr:(i + 1) * fr]) for i in range(lo, hi)]
    k = (lo + min(range(len(e)), key=lambda i: e[i])) * fr
    for out, part in ((a_out, s16[:k]), (b_out, s16[k:])):
        with wave.open(out, "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr); w.writeframes(struct.pack("<%dh" % len(part), *part))
    return k / sr
print("cut the long line at %.2f s" % cut_mid(WAV["long"], 5.5, VOICE + "/vrbc_cut1.wav", VOICE + "/vrbc_cut2.wav"))
WAV["a1"], WAV["a2"] = VOICE + "/vrbc_cut1.wav", VOICE + "/vrbc_cut2.wav"
env = dict(os.environ, WREN_SMARTTURN_MODEL=os.environ.get("WREN_SMARTTURN_MODEL", "/home/iris/IRIS/state/smartturn/smart-turn-v3.2-cpu.onnx"), IRIS_VR_CONTROL=CTL, IRIS_VR_MY_SPEECH=B + "/vrbc_my_speech.json", IRIS_VR_CTL_PORT="7795",
           IRIS_VR_BACKCHANNEL="1")
stt = subprocess.Popen(["/home/iris/venvs/iris-v100/bin/python", IRIS + "/scripts/vr/vr_hear.py", "--spool", SPOOL, "--out", OUT,
                        "--state", ATT, "--gestures", ""] + (["--keep-wav", os.environ["VRBC_KEEP_WAV"]] if os.environ.get("VRBC_KEEP_WAV") else []), stdout=open(LOG, "w"), stderr=subprocess.STDOUT, env=env)
me = Bot(7795); t = Bot(7796)
me.c({"cmd": "move", "to": [0, 1.6, 4.0]}); t.c({"cmd": "move", "to": [0, 1.6, 6.0]}); W(7)
t.c({"cmd": "look", "at": me.st()["me"]}); W(1)
for i in range(90):
    if "ready" in open(LOG).read(): break
    W(1)
print("stt:", open(LOG).read().strip().splitlines()[-1:])
def log(): return open(LOG).read()
def played(): return len(re.findall(r"backchannel \S+: played", log()))
def speaking_during(secs):
    seen = False; t_end = time.time() + secs
    while time.time() < t_end:
        if me.c({"cmd": "speaking"}).get("speaking"): seen = True
        W(0.05)
    return seen

# prime the clip set first (the first pause only starts the render)
r = t.c({"cmd": "voice", "path": WAV["a1"]}); W(r.get("seconds", 5) + 0.3); W(6)
r = t.c({"cmd": "voice", "path": WAV["a2"]}); W(r.get("seconds", 3) + 3)
n0 = played(); print("warm-up:", [l for l in log().splitlines() if "backchannel" in l][-3:])
for _ in range(30):
    if os.path.exists(VOICE + "/bc_0.wav"): break
    W(1)
W(7)                                                    # the 6 s rate limit from any warm-up clip
r1 = t.c({"cmd": "voice", "path": WAV["a1"]}); W(r1.get("seconds", 5))
spoke = speaking_during(2.4)                            # the pause (0.3 s tail + ~0.7 s VOX close + transcribe/decide)
r2 = t.c({"cmd": "voice", "path": WAV["a2"]}); W(r2.get("seconds", 3) + 4)
n1 = played()
print("backchannel lines:", [l for l in log().splitlines() if "backchannel" in l][-4:])
R["B1 a > 4 s mid-thought pause → exactly ONE backchannel (%d)" % (n1 - n0)] = n1 - n0 == 1
R["B2 …played through my real voice path (I was speaking in the pause)"] = spoke
L = [json.loads(x) for x in open(OUT)] if os.path.exists(OUT) else []
print("heard:", [(x["speaker"], x["text"]) for x in L])
R["B3 my clip never became their words (all lines Tester's, none just a backchannel)"] = bool(L) and all(
    x["speaker"] == "Tester" and re.sub(r"[^a-z]", "", x["text"].lower()) not in ("mmhm", "mhm", "yeah", "right", "mm") for x in L)
W(7)
r = t.c({"cmd": "voice", "path": WAV["s1"]}); W(r.get("seconds", 1) + 3.5)
R["B4 a short line + pause → no backchannel"] = played() == n1
stt.terminate()
for k, v in R.items(): print(("PASS " if v else "FAIL ") + k)

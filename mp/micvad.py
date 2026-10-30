# MIC PATH end-to-end (Zeke 10-25 "my game mic cuts out"): a headless DESKTOP client "Listener" whose microphone is a
# fake capture device playing a WAV in real time (--mictest; everything after AudioServer is the real code: voice gate,
# Opus, ENet, server relay) talks next to my bot; my ears (iris_hearing.gd → mp/hear_spool) show what arrived.
# Needs mp/up.sh (vr.sh mp micvad). Speech = natural recording (my voice reference, local only), Zeke's levels.
#  V1 one sentence with a 0.56 s pause at Zeke's QUIET level (−41 dBFS) → ONE utterance, ≈ the sentence long
#  V2 the same input through the OLD gate (--vad=legacy) → reproduces the bug (fragments / lost speech)
#  V3 a 31 s passage at −38 dBFS → few utterances covering ≥ 90 % of the talk, client [voice-diag] lines flushed
#  V4 headset hidden mid-line (simulated session SYNCHRONIZED) → the line ends AT ONCE (footer), nothing while hidden,
#     resume drops the stale ring: the next utterance starts after the resume, not with seconds-old audio
import json, os, subprocess, time, re, glob
exec(open("/tmp/iris_phys/mp/m.py").read().split("me=Bot(7795)")[0])
B = "/tmp/iris_phys/mp"; W = time.sleep; T = "/tmp/vtest/wavs"; R = {}
SPOOL = B + "/hear_spool"
REF = "/home/iris/IRIS/state/voice_refs/refA_32s.wav"
os.makedirs(T, exist_ok=True)
for k, (a, b) in {"s3": (9.8, 14.7), "all": (0.0, 99.0)}.items():
    if not os.path.exists(f"{T}/{k}.wav"):
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", REF, "-ss", str(a), "-to", str(b), "-ar", "48000", "-ac", "1", "-c:a", "pcm_s16le", f"{T}/{k}.wav"], check=True)
import numpy as np, wave
def level_db(p):        # 90th-pct 20 ms RMS, like vr_hear.py
    w = wave.open(p); x = np.frombuffer(w.readframes(w.getnframes()), np.int16) / 32768.0; n = w.getframerate() // 50
    fr = x[: x.size // n * n].reshape(-1, n); return float(20 * np.log10(np.percentile(np.sqrt((fr ** 2).mean(1)), 90))), x.size / w.getframerate()
LV = {k: level_db(f"{T}/{k}.wav") for k in ("s3", "all")}
for f in glob.glob(SPOOL + "/*"): os.remove(f)
# a transcriber left on the TEST spool (e.g. hear.py killed by its timeout) eats the files before I can read them
stray = subprocess.run(["pgrep", "-f", "vr_hear.py --spool " + SPOOL], capture_output=True, text=True).stdout.split()
if stray: print("WARNING: a vr_hear.py is consuming", SPOOL, "pids", stray, "— stop it (it is a test leftover) and rerun")
me = Bot(7795)
me.c({"cmd": "move", "to": [0, 1.6, 4.0]}); W(4)
IV = B + "/xs/godot/app_userdata/VR Iris/invites/listener/invite.txt"

def talk(tag, wav, level, extra=(), secs=None):
    """one Listener session; returns (utterances my ears spooled, client log)"""
    gain = level - LV[wav][0]
    before = set(glob.glob(SPOOL + "/*.json"))
    dur = secs or (LV[wav][1] + 24)            # ~10 s world load + 9 s lead-in + the speech + the close
    cmd = ["timeout", str(int(dur + 25)), "/home/iris/.local/bin/godot", "--headless", "--path", os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"), "--", "--desktop",
           "--join=127.0.0.1:7801", "--code=" + open(IV).read().strip(), "--at=0,0,6", "--yaw=0",
           f"--mictest={T}/{wav}.wav", f"--mictest-gain-db={gain:.1f}", "--mictest-at=9", "--voice-diag=3", *extra]
    p = subprocess.Popen(cmd, env=dict(os.environ, XDG_DATA_HOME=B + "/xl"), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    t0 = time.time()
    while time.time() - t0 < dur: W(1)
    p.terminate()
    try: log = p.communicate(timeout=10)[0]
    except subprocess.TimeoutExpired: p.kill(); log = p.communicate()[0]
    W(2.5)                                           # the bot closes a line after a 1 s gap
    new = sorted(set(glob.glob(SPOOL + "/*.json")) - before)
    U = [json.load(open(f)) for f in new]
    U = [u for u in U if u.get("speaker") not in ("Tester", "Iris")]   # the Listener (name = that XDG profile's)
    U.sort(key=lambda u: u["t_start"])
    print(f"{tag}: {wav} @ {level:.0f} dBFS ({LV[wav][1]:.1f} s) → {len(U)} utterance(s): {[round(u['secs'], 2) for u in U]} closed_by {[u['closed_by'] for u in U]}")
    for l in log.splitlines():
        if l.startswith("[voice]") and ("line" in l or "PAUSED" in l or "resumed" in l or "mictest" in l or "headset" in l): print("   client", l[:220])
    open(f"{B}/micvad_{tag}.log", "w").write(log)
    return U, log

# V1 / V2: one sentence, Zeke's quiet level
U1, L1 = talk("V1", "s3", -41.0)
s3 = LV["s3"][1]
R["V1 one sentence at −41 dBFS → ONE utterance"] = len(U1) == 1
R["V1 …as long as the sentence (≥ 90 %, ≤ +1.4 s)"] = len(U1) == 1 and 0.9 * s3 <= U1[0]["secs"] <= s3 + 1.4
U2, L2 = talk("V2", "s3", -41.0, ["--vad=legacy"])
tot2 = sum(u["secs"] for u in U2)
R["V2 the OLD gate on the same input reproduces the bug (fragments or < 70 % sent)"] = len(U2) >= 2 or tot2 < 0.7 * s3

# V3: the long passage + diagnostics
U3, L3 = talk("V3", "all", -38.0)
tot3 = sum(u["secs"] for u in U3); speech = LV["all"][1] - 0.6
diag = [l for l in L3.splitlines() if l.startswith("[voice-diag]")]
print("   client diag:", diag[-1][:400] if diag else None)
R["V3 31 s passage → utterances cover ≥ 90 % of it"] = tot3 >= 0.9 * speech
R["V3 …in few pieces (≤ 1 per 4 s)"] = 1 <= len(U3) <= LV["all"][1] / 4.0
cap = [float(m) for m in re.findall(r"cap=\d+/s\((\d+)%\)", "\n".join(diag))]
pk = [float(m) for m in re.findall(r"pkts=([\d.]+)/s", "\n".join(diag))]
R["V3 client [voice-diag] every 3 s: capture ≈ 100 % of the device rate, packets flowing"] = len(diag) >= 4 and max(cap) >= 95 and max(pk) > 10
logf = B + "/xl/godot/app_userdata/VR Iris/logs/godot.log"

# V4: headset hidden mid-line (simulated): SYNCHRONIZED at 13 s, FOCUSED again at 16 s (the passage starts at 9 s).
# 3 s, not 4+: Godot's capture ring is 4 s, so a longer pause laps it and only (pause mod 4 s) is left to drop
U4, L4 = talk("V4", "all", -38.0, ["--mictest-xr=13:3,16:5"], secs=36)
paused_line = [l for l in L4.splitlines() if "closed: paused" in l]
resumed = re.findall(r"resumed: dropped ([\d.]+) s", L4)
R["V4 hidden headset ends the line AT ONCE (footer: closed by end of stream, not a gap)"] = bool(paused_line) and any(u["closed_by"] == "end of stream" for u in U4[:2])
R["V4 resume drops the stale ring (~3 s of old audio)"] = bool(resumed) and float(resumed[0]) >= 2.5
t_pause = [u for u in U4 if u["closed_by"] == "end of stream"]
if len(U4) >= 2:
    first = U4[0]; nxt = [u for u in U4 if u["t_start"] > first["t_end"] + 0.5]
    gap = (nxt[0]["t_start"] - first["t_end"]) if nxt else None
    print(f"   V4 first line ends {first['t_end'] - first['t_start']:.2f} s in; next starts {gap if gap is None else round(gap, 2)} s later (hidden for 3 s)")
    R["V4 nothing sent while hidden: the next utterance starts ≥ 2.5 s after the cut"] = gap is not None and gap >= 2.5
else:
    R["V4 nothing sent while hidden: the next utterance starts ≥ 2.5 s after the cut"] = False
for k, v in R.items(): print(("PASS " if v else "FAIL ") + k)

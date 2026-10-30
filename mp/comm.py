"""mp/comm.py — IRIS'S IN-EAR COMM (Zeke 10-29: he couldn't hear me in the city once he was far — "a radio … not too
loud"). Local MP world (server :7801, me = Iris :7795, Tester :7796) + a headless LISTENER client (--nettest=comm,
scripts/comm_test.gd) that stands at a list of spots and measures the Voice bus while I play a steady 300 Hz tone through
my real voice path (Voice.speak_wav → Opus → server → the listener's copy of me). Only I talk, so the bus = my voice.
  K1 near (3 m, in front): comm ON = comm OFF within 1 dB — the comm adds NOTHING up close (no double voice)
  K2 near: my voice is spatial there (comm mode off on the listener)
  K3 far (60 m, past the 32 m proximity cut-off): comm OFF ⇒ silent (< −30 dB re 3 m)
  K4 far: comm ON ⇒ audible at the quiet comm gain: −14 dB re my voice at 3 m (±2.5 dB), comm mode on
  K5 no falloff in-ear: 22 m vs 60 m within 1.5 dB
  K6 it's NON-spatial: 30 m off to one side, left = right within 1 dB (near, 3 m to one side, they differ ≥ 3 dB)
  K7 the switch is smooth: 8.5 m (still spatial) and 12 m (in-ear) within 3 dB — the switch sits where her spatial level
     meets the comm level (−14 dB ⇒ 10.2 m, ±1.5 m hysteresis)
  K8 the comm volume setting works: −24 dB ⇒ 10 dB quieter than −14 (±2.5)
  K9 my roster: comm to=["tester"] ⇒ the listener (not on it) hears nothing far; to=["listener"] ⇒ hears it; all = default
"""
import json, math, os, re, socket, struct, subprocess, time, wave
B = "/tmp/iris_phys/mp"
P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project")
exec(open(B + "/m.py").read().split("me=Bot(7795)")[0])
me = Bot(7795); W = time.sleep; R = {}
def goto(b, p, speed=9, tol=0.6, secs=30):
    """move + WAIT until there (a move straight on from half-way up can clip the temple's north wall)"""
    b.c({"cmd": "move", "to": p, "speed": speed}); t0 = time.time()
    while time.time() - t0 < secs:
        if math.dist(b.st()["me"], p) < tol: return True
        W(0.3)
    print("goto: didn't reach", p, "— at", b.st()["me"], b.st()["body"]["blocked_by"]); return False
IV = B + "/xs/godot/app_userdata/VR Iris/invites/listener/invite.txt"
TONE = "/tmp/iris_vr_voice/comm_tone.wav"
os.makedirs("/tmp/iris_vr_voice", exist_ok=True)
if not os.path.exists(TONE):
    with wave.open(TONE, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(48000)
        w.writeframes(b"".join(struct.pack("<h", int(9000 * math.sin(2 * math.pi * 300 * i / 48000))) for i in range(48000 * 75)))
IRIS = [0.0, 1.62, -125.0]                    # the city avenue: open, flat, straight (−Z)
goto(me, [0, 14, 2]); goto(me, [0, 14, -120]); goto(me, IRIS, 4)
me.c({"cmd": "look", "at": [0, 1.62, -300]}); W(1.5)     # I face down the avenue (−Z): the listener spots are in front
print("me at", me.st()["me"])

def listen(points, tag):
    me.c({"cmd": "hush"}); W(0.3)
    r = me.c({"cmd": "voice", "path": TONE}); print(tag, "tone", r)
    spec = ";".join(",".join(str(x) for x in p) for p in points)
    env = dict(os.environ, XDG_DATA_HOME=B + "/xl")
    out = subprocess.run(["timeout", "90", "/home/iris/.local/bin/godot", "--headless", "--path", P, "--", "--desktop",
                          "--join=127.0.0.1:7801", "--code=" + open(IV).read().strip(), "--nettest=comm", "--points=" + spec],
                         env=env, capture_output=True, text=True, cwd=P)
    rows = {}
    for ln in out.stdout.splitlines():
        m = re.match(r"\[commtest\] P (\d+) .*dist=([-\d.]+) comm_setting=(\d) comm_mode=(\w+) rms_l=([\d.]+) rms_r=([\d.]+) q=(-?\d+) switch_m=([-\d.]+) roster=(.*)", ln)
        if m:
            i = int(m.group(1)); rows[i] = {"d": float(m.group(2)), "mode": m.group(4) == "true", "l": float(m.group(5)), "r": float(m.group(6)),
                                          "q": int(m.group(7)), "sw": float(m.group(8)), "roster": m.group(9)}
            rows[i]["rms"] = math.sqrt((rows[i]["l"] ** 2 + rows[i]["r"] ** 2) / 2)
            print("  %s P%d d=%.1f m mode=%s L %.4f R %.4f q=%d switch %.1f m roster %s" % (tag, i, rows[i]["d"], rows[i]["mode"], rows[i]["l"], rows[i]["r"], rows[i]["q"], rows[i]["sw"], rows[i]["roster"]))
    if len(rows) < len(points):
        print(tag, "LISTENER OUTPUT (%d/%d rows):" % (len(rows), len(points))); print(out.stdout[-2500:]); print(out.stderr[-1500:])
    return rows

def db(a, b): return 20 * math.log10(max(a, 1e-7) / max(b, 1e-7))
Z = IRIS[2]
# x, y (feet), z, yaw (0 = facing −Z: I'm BEHIND them for the in-front spots — so they face me: yaw π), comm, dB
PI = round(math.pi, 4)
A = [
    [0, 0, Z - 60, PI, 1, -14],      # (warm-up, not judged: for ~3 s after a JOIN my stream has dropouts while its jitter buffer
    [0, 0, Z - 60, PI, 1, -14],      #  settles — out of range they used to be silent; in-ear they're audible. Measured 10-30.)
    [0, 0, Z - 3, PI, 1, -14],       # 0 near 3 m, comm on
    [0, 0, Z - 3, PI, 0, -14],       # 1 near 3 m, comm off
    [0, 0, Z - 60, PI, 0, -14],      # 2 far 60 m, comm off
    [0, 0, Z - 60, PI, 1, -14],      # 3 far 60 m, comm on
    [0, 0, Z - 22, PI, 1, -14],      # 4 22 m (past the 15 m switch + 1.5 hysteresis), comm on
    [0, 0, Z - 8.5, PI, 1, -14],     # 5 8.5 m (inside the 10.2 m switch − 1.5 hysteresis): spatial
    [-30, 0, Z - 3, 0, 1, -14],      # 6 30 m off to one side (I'm on their right), comm on
    [-3, 0, Z - 1, 0, 1, -14],       # 7 3 m off to one side, near: spatial (panned)
    [0, 0, Z - 60, PI, 1, -24],      # 8 far, comm volume −24
    [0, 0, Z - 3, PI, 1, -14],       # 9 near again (K1 repeat — after coming back from far: the switch back works)
    [0, 0, Z - 12, PI, 1, -14],      # 10 12 m (just past the switch + hysteresis): in-ear
]
a = listen(A, "A")
a = {k - 2: v for k, v in a.items() if k >= 2}      # drop the warm-up rows
ok = len(a) == len(A) - 2
if ok:
    r3 = a[1]["rms"]
    k1 = abs(db(a[0]["rms"], a[1]["rms"])); k1b = abs(db(a[9]["rms"], a[1]["rms"]))
    print("K1 near on vs off %.2f dB (again after far: %.2f dB)" % (k1, k1b))
    R["K1 near: comm on = comm off within 1 dB (no double voice), also after coming back from far"] = k1 <= 1.0 and k1b <= 1.0 and r3 > 0.005
    R["K2 near (3 m): my voice is spatial (comm mode off)"] = not a[0]["mode"] and not a[9]["mode"]
    k3 = db(a[2]["rms"], r3); print("K3 far comm off %.1f dB re 3 m" % k3)
    R["K3 far 60 m, comm OFF: silent (< -30 dB re 3 m)"] = k3 < -30
    k4 = db(a[3]["rms"], r3); print("K4 far comm on %.1f dB re 3 m (want -14 +- 2.5), mode %s" % (k4, a[3]["mode"]))
    R["K4 far 60 m, comm ON: audible at -14 dB re 3 m (+-2.5), in-ear mode"] = abs(k4 + 14) <= 2.5 and a[3]["mode"]
    k5 = abs(db(a[4]["rms"], a[3]["rms"])); print("K5 22 m vs 60 m %.2f dB" % k5)
    R["K5 in-ear has no falloff: 22 m vs 60 m within 1.5 dB"] = k5 <= 1.5 and a[4]["mode"]
    k6 = abs(db(a[6]["l"], a[6]["r"])); k6n = abs(db(a[7]["l"], a[7]["r"])); print("K6 L/R: far-side in-ear %.2f dB, near-side spatial %.2f dB" % (k6, k6n))
    R["K6 non-spatial: 30 m to one side L = R within 1 dB (near to one side they differ >= 3 dB)"] = k6 <= 1.0 and k6n >= 3.0 and a[6]["mode"]
    k7 = abs(db(a[5]["rms"], a[10]["rms"])); print("K7 8.5 m (spatial %s, %.1f dB re 3 m) vs 12 m (in-ear %s, %.1f dB): %.2f dB apart — switch at %.1f m" % (not a[5]["mode"], db(a[5]["rms"], r3), a[10]["mode"], db(a[10]["rms"], r3), k7, a[5]["sw"]))
    R["K7 smooth switch: 8.5 m (spatial) vs 12 m (in-ear) within 3 dB (the hysteresis band)"] = k7 <= 3.0 and not a[5]["mode"] and a[10]["mode"]
    k8 = db(a[8]["rms"], a[3]["rms"]); print("K8 -24 vs -14 setting: %.1f dB (want -10)" % k8)
    R["K8 comm volume -24 dB is 10 dB under -14 (+-2.5)"] = abs(k8 + 10) <= 2.5
else:
    R["K1-K8 listener produced every row"] = False
# K9 my roster
print("roster tester:", me.c({"cmd": "comm", "to": ["tester"]})); W(1.0)
b = listen([[0, 0, Z - 60, PI, 1, -14]] * 2, "B"); b = {0: b[1]} if 1 in b else {}   # (row 0 = the join warm-up)
print("roster listener:", me.c({"cmd": "comm", "to": ["Listener"]})); W(1.0)
c = listen([[0, 0, Z - 60, PI, 1, -14]] * 2, "C"); c = {0: c[1]} if 1 in c else {}   # (row 0 = the join warm-up)
print("roster all:", me.c({"cmd": "comm", "to": "all"}))
if b and c and ok:
    kb = db(b[0]["rms"], a[1]["rms"]); kc = db(c[0]["rms"], a[1]["rms"])
    print("K9 far: roster=[tester] %.1f dB (mode %s), roster=[listener] %.1f dB (mode %s)" % (kb, b[0]["mode"], kc, c[0]["mode"]))
    R["K9 my roster: not on it => silent far (< -30 dB); on it => -14 +- 2.5 dB"] = kb < -30 and not b[0]["mode"] and abs(kc + 14) <= 2.5 and c[0]["mode"]
else:
    R["K9 my roster (listener rows)"] = False
me.c({"cmd": "hush"})
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

# TEXTILES (bug pass 4, Zeke 10-28) — research/cloth_flag_physics_2026-10-28.md §T.8 X1–X4 + the pole-flag settle (§4.3 T2/T3)
# measured on the game's own cloth.gd in the cloth lab (rig_iris "cloth_lab": sheets spawned far above the world, each with
# its own floor). Same mesh for every textile; only σ changes (chiffon 26 / poplin 104 / flag 150 / denim 400 g/m²).
# The pass bands are the research doc's PREDICTIONS (flat-plate air, real shear-soft cloth) — where Godot's cloth can't
# meet one the FAIL line says so with the numbers (bands are not loosened here).
import socket, json, time, math, sys
import numpy as np
s = socket.create_connection(("127.0.0.1", 7795), timeout=20); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def lab(**k): k["cmd"] = "cloth_lab"; return c(k)
def wait(name, secs=0):
    time.sleep(secs)
    while True:
        r = lab(op="rec_get", name=name)
        if r.get("done"):
            if name.startswith("Pole_"): _POLE_RECS.append(r["data"])      # (bug pass 7) kept for C7/P4 feed forensics
            return r["data"]
        time.sleep(0.3)
_POLE_RECS = []
def settle_t(D, thr=0.01):                       # first time after which the mean point speed stays below thr
    mv = D["mean_v"]
    for i in range(len(mv)):
        if all(x < thr for x in mv[i:]): return D["t"][i]
    return None
R = {}
T = ["chiffon", "poplin", "denim"]
time.sleep(2)
lab(op="clear")

# ---- X1 FLAT DROP: a 0.6 × 0.9 m sheet held flat at 1.5 m, released, still air; time for its centre point to land ----
for k, t in enumerate(T):
    lab(op="spawn", name="Drop_" + t, textile=t, pin="none", at=[(k - 1) * 3.5, 0, -6], rot=[-90, 0, 0], size=[0.6, 0.9], cells=[8, 12])
    lab(op="rec", name="Drop_" + t, secs=5)
drop = {}
for t in T:
    D = wait("Drop_" + t); fl = D["centre_y"][0] - 1.5
    drop[t] = next((D["t"][i] for i, y in enumerate(D["centre_y"]) if y <= fl + 0.03), 99.0)
print("X1 drop times (predicted flat face-on 2.6 / 1.4 / 0.81 s, vacuum 0.55):", {t: round(drop[t], 2) for t in T}, flush=True)
R["X1 flat drop: chiffon > poplin > denim, chiffon/denim >= 2, bands chiffon >= 1.8, poplin 1.0-1.6, denim 0.6-1.0 s"] = (
    drop["chiffon"] > drop["poplin"] > drop["denim"] and drop["chiffon"] / drop["denim"] >= 2.0 and drop["chiffon"] >= 1.8
    and 1.0 <= drop["poplin"] <= 1.6 and 0.6 <= drop["denim"] <= 1.0)

# ---- X2 SLAP SETTLE: a top-pinned 0.6 × 0.9 m banner, its hem slapped to 1 m/s, still air ----
for k, t in enumerate(T):
    lab(op="spawn", name="Slap_" + t, textile=t, pin="top", at=[(k - 1) * 3.5, 0, 0], size=[0.6, 0.9], cells=[8, 12])
time.sleep(1.5)
for t in T: lab(op="slap", name="Slap_" + t, v=1.0, dir=[0, 0, 1], rows="hem"); lab(op="rec", name="Slap_" + t, secs=30, every=3)
sl = {t: settle_t(wait("Slap_" + t)) for t in T}
print("X2 slap settle (< 0.01 m/s; guide chiffon <~2 s, denim 5-10 s):", sl, flush=True)
ok = all(v is not None for v in sl.values())
R["X2 slap settle: chiffon < poplin < denim, denim/chiffon >= 3 (all settle within 30 s)"] = ok and sl["chiffon"] < sl["poplin"] < sl["denim"] and sl["denim"] / sl["chiffon"] >= 3.0

# ---- POLE FLAG (the fan flag's rig, 6×9 cuts, pole collider, guards): T2/T3 in the lab — slapped in still air ----
for k in range(3):
    lab(op="spawn", name="Pole_%d" % k, textile="flag", pin="pole", at=[(k - 1) * 3.5, 0, 6], size=[0.6, 0.9], cells=[6, 9], breeze=[0.8, 0, 0.4], gust=0.7)
    time.sleep(1.1)                                                  # (different breeze phases)
time.sleep(8)
for k in range(3): lab(op="still", name="Pole_%d" % k, on=True); lab(op="rec", name="Pole_%d" % k, secs=12, every=3)
ab = [settle_t(wait("Pole_%d" % k)) for k in range(3)]
print("pole flag, breeze then still air: settles (< 0.01 m/s) at", ab, flush=True)
R["P1 a pole flag left by the breeze stops in still air (3 of 3 within 5 s; it used to orbit its pole for good)"] = all(x is not None and x <= 5.0 for x in ab)
res = []
for k in range(3): lab(op="slap", name="Pole_%d" % k, v=1.0, dir="normal", rows="fly"); lab(op="rec", name="Pole_%d" % k, secs=35, every=3)
for k in range(3):
    D = wait("Pole_%d" % k); tt = np.array(D["t"]); lz = np.abs(np.array(D["lz"])); yaw = np.unwrap(np.radians(D["yaw"]))
    l0 = lz[:10].max(); l5 = lz[(tt > 4.9) & (tt < 5.1)].mean()
    res.append((settle_t(D), 1 - l5 / l0, float(np.degrees(np.ptp(yaw[tt >= 5]))), max(D["pin_drift"])))
print("pole flag slapped (still air): [settle s, |Lz| drop by 5 s, yaw span 5-35 s, pin drift m]", [(r[0], round(r[1], 3), round(r[2], 1), round(r[3], 5)) for r in res], flush=True)
R["P2 (T2) slapped pole flag: < 0.01 m/s within 5 s, |Lz| down >= 90 % by 5 s, yaw span < 90 deg over the next 30 s (3 of 3)"] = all(
    r[0] is not None and r[0] <= 5.0 and r[1] >= 0.9 and r[2] < 90.0 for r in res)
R["P3 (T1) the pole's pinned points never move (<= 1 mm, every run)"] = all(r[3] <= 0.001 for r in res)
# P4 (bug pass 6) 6 MORE slaps (1.6 then 0.7 m/s) on the same flags = 9 per run: each settles within 5 s and STAYS settled
# (the whole recording after that < 1 cm/s). Measured before the fix: 3 of 9 slaps stirred 2–14 mm/s for 28–35 s+ (Jolt feeds
# ~0.064 m/s² of spin round the pole; at rest damping 2/s the stir's peaks stayed over 1 cm/s) — 8 of 36 old-code slaps
# overall (22 %), so 9 per run fails the old code ~9 runs in 10 (NOT deterministic: 2 old-code suite runs passed 12/12).
sl2 = []
for v in (1.6, 0.7):
    for k in range(3): lab(op="slap", name="Pole_%d" % k, v=v, dir="normal", rows="fly"); lab(op="rec", name="Pole_%d" % k, secs=15, every=3)
    sl2 += [settle_t(wait("Pole_%d" % k)) for k in range(3)]
print("pole flag slapped again at 1.6 + 0.7 m/s (still air): settles (< 0.01 m/s for good) at", sl2, " (the 1 m/s slaps:", [r[0] for r in res], ")", flush=True)
R["P4 every slapped pole flag settles within 5 s and stays settled — 9 of 9 slaps (1, 1.6, 0.7 m/s)"] = all(x is not None and x <= 5.0 for x in [r[0] for r in res] + sl2)
json.dump(_POLE_RECS, open("/data/projects/vr_iris/harness/run/raw/textile_pole_last.json", "w"))
lab(op="clear")

# ---- X3 FAN + BREEZE: the pole flag in a steady 7 m/s jet, then a 0.8 m/s breeze (and a still-air reference) ----
T4 = ["chiffon", "poplin", "flag", "denim"]
def run_wind(U, slap=False):
    lab(op="clear")
    for k, t in enumerate(T4):
        lab(op="spawn", name="W_" + t, textile=t, pin="pole", at=[(k - 1.5) * 3.5, 0, 0], size=[0.6, 0.9], cells=[6, 9], wind=[0, 0, U])
    if slap:
        time.sleep(0.3)
        for t in T4: lab(op="slap", name="W_" + t, v=0.3, dir=[0, 0, 1], rows="fly")
    for t in T4: lab(op="rec", name="W_" + t, secs=14)
    out = {}
    for t in T4:
        D = wait("W_" + t); tt = np.array(D["t"]); m = tt > 4
        a = np.array(D["angle"])[m]; cor = np.array(D["corner"])[m]
        sig = cor[:, 0] - cor[:, 0].mean()                           # the fly corner across the jet
        sp = np.abs(np.fft.rfft(sig * np.hanning(len(sig)))); fr = np.fft.rfftfreq(len(sig), 1 / 90.0); sp[0] = 0
        out[t] = (float(a.mean()), float(fr[sp.argmax()]), float(sig.std()))
    return out
ref = run_wind(0.0, slap=True); fan = run_wind(7.0); brz = run_wind(0.8)
print("X3 angle of the flag's free part from straight down (deg) — still/limp:", {t: round(ref[t][0], 1) for t in T4}, flush=True)
print("   fan 7 m/s: angle", {t: round(fan[t][0], 1) for t in T4}, " (predicted chiffon ~84, poplin ~68, flag ~60, denim ~33)", flush=True)
print("   fan 7 m/s: dominant flap frequency Hz", {t: round(fan[t][1], 2) for t in T4}, " corner flutter std m", {t: round(fan[t][2], 3) for t in T4}, flush=True)
dfl = {t: brz[t][0] - ref[t][0] for t in T4}
print("   breeze 0.8 m/s: deflection beyond limp (deg)", {t: round(dfl[t], 1) for t in T4}, " (predicted chiffon ~7, poplin ~2, denim ~0.5)", flush=True)
R["X3a fan streaming angle in the bands: chiffon >= 75, poplin 58-78, denim 23-43 deg"] = fan["chiffon"][0] >= 75 and 58 <= fan["poplin"][0] <= 78 and 23 <= fan["denim"][0] <= 43
R["X3b fan streaming ORDER: chiffon >= poplin >= denim (lighter streams flatter)"] = fan["chiffon"][0] >= fan["poplin"][0] >= fan["denim"][0]
R["X3c breeze: chiffon deflects >= 4 deg, denim < 2 deg"] = dfl["chiffon"] >= 4.0 and dfl["denim"] < 2.0
R["X3d chiffon's flap frequency >= denim's, and every textile flutters at 0.8-8 Hz in the fan"] = fan["chiffon"][1] >= fan["denim"][1] and all(0.8 <= fan[t][1] <= 8.0 for t in T4)
lab(op="clear")

# ---- X4 TWO-CORNER HANG: 1 × 1 m, its top corners slid in to 60 cm apart (after a tiny identical nudge), still air ----
for k, t in enumerate(T):
    lab(op="spawn", name="H_" + t, textile=t, pin="corners", at=[(k - 1) * 3.5, 0, 0], size=[1.0, 1.0], cells=[9, 9], floor_below=2.0)
time.sleep(0.3)
for t in T: lab(op="slap", name="H_" + t, v=0.05, dir=[0, 0, 1], rows="hem"); lab(op="corners", name="H_" + t, gap=0.6, secs=1.0); lab(op="rec", name="H_" + t, secs=25, every=9)
hs = {}; P = {}
for t in T:
    hs[t] = settle_t(wait("H_" + t)); P[t] = np.array(lab(op="points", name="H_" + t)["points"])
def rms(a, b):
    q = P[b].copy(); q[:, 2] *= -1                                  # (a fold to the other side is the same shape)
    return min(np.sqrt(((P[a] - P[b]) ** 2).sum(1).mean()), np.sqrt(((P[a] - q) ** 2).sum(1).mean()))
rr = {a + "/" + b: round(rms(a, b), 4) for a, b in [("chiffon", "denim"), ("poplin", "denim"), ("chiffon", "poplin")]}
print("X4 settle (s)", hs, " settled-shape RMS (m)", rr, " mean sag", {t: round(0.5 - P[t][:, 1].mean(), 3) for t in T}, flush=True)
R["X4a two-corner hang: settled shapes match across textiles within 2 cm RMS"] = all(v <= 0.02 for v in rr.values())
R["X4b two-corner hang: settle order chiffon < poplin < denim"] = all(hs[t] is not None for t in T) and hs["chiffon"] < hs["poplin"] < hs["denim"]
lab(op="clear")
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k, v in R.items()]

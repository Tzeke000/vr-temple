# WEB SLINGING in multiplayer (10-25): local server :7801 (up.sh) + me (Iris :7795) + Tester (:7796) + a desktop client
# "Webby" (--nettest=webswing) who picks the web power (server confirms) and swings down the city avenue twice.
#   W1 the server grants Webby's pick, and Tester sees Webby has the web power
#   W2 Tester sees Webby's web line while he swings (anchored at the sky bridge), and it's gone after he lets go
#   W3 I (Iris) see Webby swing SMOOTHLY: long path, real speed, no teleport jumps, no stalls, bounded acceleration
#   W4 the server refuses a web to a point out of reach, and a web from someone without the power (cheating client)
import subprocess, os, shutil, time, threading, json
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
B = '/tmp/iris_phys/mp'; P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = os.path.expanduser('~/.local/bin/godot')
IV = B + '/xs/godot/app_userdata/VR Iris/invites'
if not os.path.exists(IV + '/webby/invite.txt'):
    subprocess.run([G, '--headless', '--path', P, '--', '--make-invite=Webby'], env=dict(os.environ, XDG_DATA_HOME=B + '/xs'), capture_output=True, timeout=90)
X = '/tmp/web_mp_webby'; shutil.rmtree(X, ignore_errors=True)
cfgd = X + '/godot/app_userdata/VR Iris'; os.makedirs(cfgd)
open(cfgd + '/settings.cfg', 'w').write('[profile]\n\navatar="kyle"\nheight_m=1.74\nname="Webby"\n')
code = open(IV + '/webby/invite.txt').read().strip()
proc = subprocess.Popen([G, '--headless', '--path', P, '--', '--join=127.0.0.1:7801', '--code=' + code, '--nettest=webswing'],
                        env=dict(os.environ, XDG_DATA_HOME=X, IRIS_WEB_TRUTH='1'), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
lines = []
def reader():
    for l in proc.stdout: lines.append(l.rstrip())
threading.Thread(target=reader, daemon=True).start()
def wait_for(tag, secs):
    t0 = time.time()
    while time.time() - t0 < secs:
        if any(tag in l for l in lines): return True
        time.sleep(0.05)
    return False
def webby(b):
    for p in b.st()["people"]:
        if p["name"] == "Webby": return p
    return None
R = {}
ok = wait_for('[webtest] READY', 90)
print("Webby ready:", ok)
W(0.5)
row = webby(t); print("Tester sees Webby:", row)
R["W1 Tester sees Webby has the web power"] = bool(row) and row.get("power") == "web"
seen = []; tracks = []
t0 = time.time()
def poll_until(tag, secs):
    t1 = time.time()
    while not any(tag in l for l in lines) and time.time() - t1 < secs:
        r = webby(t); seen.append((time.time() - t0, r.get("webs") if r else None, r.get("head") if r else None)); W(0.1)
for rep in range(2):     # each swing: track from just after its start (the scripted reset to the start point is a teleport)
    poll_until('[webtest] SWING_START %d' % rep, 40); W(0.35)
    me.c({"cmd": "track", "name": "Webby", "on": True})
    poll_until('[webtest] SWUNG %d' % rep, 30); W(0.6)
    tracks.append(me.c({"cmd": "track", "name": "Webby", "on": False, "dump": "/tmp/webmp_track_%d.txt" % rep})); print("Iris tracked swing %d:" % rep, tracks[-1])
poll_until('[webtest] DONE', 20)
tr = {"ok": all(x.get("ok") for x in tracks), "path_m": sum(x.get("path_m", 0) for x in tracks), "max_speed": max(x.get("max_speed", 0) for x in tracks),
      "max_step_m": max(x.get("max_step_m", 99) for x in tracks), "stalls_while_fast": sum(x.get("stalls_while_fast", 0) for x in tracks), "max_accel": max(x.get("max_accel", 999) for x in tracks),
      "swing_max_accel": max(x.get("swing_max_accel", 999) for x in tracks), "swing_max_speed": max(x.get("swing_max_speed", 0) for x in tracks),
      "web_frames": min(x.get("frames_with_web", 0) for x in tracks)}
with_web = [s for s in seen if s[1]]
print("Tester polls: %d, with a web: %d, first: %s" % (len(seen), len(with_web), with_web[:1]))
anc = with_web[0][1][0]["anchor"] if with_web else [0, 0, 0]
R["W2 Tester sees Webby's web line while he swings (at the sky bridge)"] = len(with_web) >= 5 and abs(anc[1] - 32.8) < 1.5 and abs(anc[2] - (-162.0)) < 3.0
R["W2b …and it's gone after he lets go"] = bool(seen) and not seen[-1][1]
R["W3 I see him swing a long way at speed (path ≥ 80 m, top speed ≥ 15 m/s)"] = tr.get("ok") and tr["path_m"] >= 80 and tr["max_speed"] >= 15
print("combined:", tr)
# (bugpass2 11-01) W3b/W3c/W3d are judged ON HIS CLOCK below (sim_view): "max step < 1.5 m per MY frame" / "≥ 30 of MY
# frames" / "vs truth on MY wall clock" measured this headless observer's own frame rate — under load (36 burners, load ~45)
# its frames reached 137 ms ⇒ 2.2 m steps + p95 0.84 m, while what it drew matched his truth at the drawn instant to 1 mm
R["W3b …smoothly ON HIS CLOCK: no jumps (no step between my frames longer than his true path + 5 cm), my playback clock never skips > 50 ms or stalls while he moves, no stalls while fast (both swings)"] = False
R["W3c both swings seen WITH their web line (≥ 1.0 s of his clock), and never without playback once tracking began"] = False
# GROUND TRUTH: Webby logged where he really was ([truth] lines, wall clock); what I saw must be the same path, a constant
# short delay behind (interpolation), within a few cm — that's "smooth" in the only sense that matters
def interp(T, t):
    lo, hi = 0, len(T) - 1
    if t <= T[0][0] or t >= T[-1][0]: return None
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if T[mid][0] <= t: lo = mid
        else: hi = mid
    a, b = T[lo], T[hi]
    if b[0] - a[0] > 0.1: return None               # a gap in his log (between swings / after landing): nothing to compare
    f = (t - a[0]) / max(b[0] - a[0], 1e-6)
    return [a[i] + (b[i] - a[i]) * f for i in (1, 2, 3)]
open('/tmp/webmp_truth.txt', 'w').write('\n'.join(l.split('[truth] ', 1)[1] for l in lines if '[truth] ' in l))
truth = [[float(x) for x in l.split()] for l in open('/tmp/webmp_truth.txt').read().split('\n') if l.strip()]
res = []
for rep in range(2):
    O = [[float(x) for x in l.split()] for l in open('/tmp/webmp_track_%d.txt' % rep).read().split('\n') if l.strip()]
    T = [x for x in truth if O and O[0][0] - 1.0 < x[0] < O[-1][0] + 1.0]
    best = None
    for k in range(0, 120):
        d = k * 0.005; errs = []
        for o in O:
            p = interp(T, o[0] - d)
            if p: errs.append(math.dist(p, o[1:4]))
        if len(errs) > 20 and (best is None or sum(errs) / len(errs) < best[1]):
            se = sorted(errs); best = (d, sum(errs) / len(errs), se[int(len(se) * 0.95)], max(errs), len(errs))
    lag = [o[5] for o in O if len(o) > 5]
    if lag: print("swing %d my playback lag behind his newest pose: min %.3f max %.3f s (DELAY 0.1)" % (rep, min(lag), max(lag)))
    res.append(best); print("swing %d vs truth: delay %.3f s, mean err %.3f m, p95 %.3f m, max %.3f m (%d samples)" % ((rep,) + best))
# (bugpass2 11-01) THE SAME COMPARISON ON HIS CLOCK: every sample I draw carries the sender time I'm drawing (my playback
# clock, col 7) and his truth carries his raw sim clock (col 5) ⇒ drawn vs truth at the SAME instant of his simulation, no
# wall clock anywhere (one constant offset fitted: which tick a pose / a truth line is taken in). A JUMP = a step between two
# of my frames longer than his true path over that stretch of his clock (+ 5 cm); a STALL = my clock stood still while
# frames went by and he was moving.
def sim_view(rep):
    O = [[float(x) for x in l.split()] for l in open('/tmp/webmp_track_%d.txt' % rep).read().split('\n') if l.strip()]
    T = [[x[4], x[1], x[2], x[3]] for x in truth if len(x) > 4]
    i0 = next((i for i, o in enumerate(O) if len(o) > 6 and o[6] > 0), len(O))
    gaps = sum(1 for o in O[i0:] if len(o) < 7 or o[6] <= 0 or o[5] < 0)    # no playback (a re-made avatar, an empty buffer)
    O = [o for o in O[i0:] if len(o) > 6 and o[6] > 0]
    if len(O) < 20 or len(T) < 20: return None
    T.sort()
    best = None
    for k in range(-20, 21):
        off = k * 0.0055; errs = []
        for o in O:
            p = interp(T, o[6] + off)
            if p: errs.append(math.dist(p, o[1:4]))
        if len(errs) > 20 and (best is None or sum(errs) / len(errs) < best[1]):
            se = sorted(errs); best = (off, sum(errs) / len(errs), se[int(len(se) * 0.95)], max(errs), len(errs))
    off = best[0]; jumps = 0; worst_extra = 0.0
    for a, b in zip(O, O[1:]):
        pa, pb = interp(T, a[6] + off), interp(T, b[6] + off)
        if not (pa and pb): continue
        true_path = 0.0; prev = pa
        for x in T:                                       # his true path between the two clock readings
            if a[6] + off < x[0] < b[6] + off: true_path += math.dist(prev, x[1:4]); prev = x[1:4]
        true_path += math.dist(prev, pb)
        extra = math.dist(a[1:4], b[1:4]) - true_path
        worst_extra = max(worst_extra, extra)
        if extra > 0.05: jumps += 1
    lag = [o[5] for o in O]
    # my playback clock vs MY FRAME CLOCK (Σ frame delta, col 8 — what it advances by; the wall stamps are taken mid-frame and
    # jitter by the frame's own work, the first try at this counted that as "skips"): a SKIP = > 50 ms more of his clock in one
    # frame than the frame lasted (a re-sync snap), a STALL = a frame that lasted > 20 ms with his clock not moving while he did
    fc = lambda o: o[7] if len(o) > 7 else o[0]
    skips = sum(1 for a, b in zip(O, O[1:]) if (b[6] - a[6]) - (fc(b) - fc(a)) > 0.05)
    stalls = sum(1 for a, b in zip(O, O[1:]) if fc(b) - fc(a) > 0.02 and b[6] - a[6] <= 0.0
                 and (lambda p, q: p and q and math.dist(p, q) > 0.05)(interp(T, a[6] + off), interp(T, a[6] + off + (fc(b) - fc(a)))))
    web_s = sum(b[6] - a[6] for a, b in zip(O, O[1:]) if a[4] > 0 and b[4] > 0)
    return {"skips": skips, "stalls": stalls, "web_s": web_s, "gaps": gaps,"off": off, "mean": best[1], "p95": best[2], "max": best[3], "n": best[4], "jumps": jumps, "worst_extra": worst_extra,
            "lag_max": max(lag), "wall_dt_max": max(b[0] - a[0] for a, b in zip(O, O[1:]))}
SV = []
for rep in range(2):
    sv = sim_view(rep); SV.append(sv)
    if sv: print("swing %d ON HIS CLOCK: offset %+.4f s, err mean %.3f p95 %.3f max %.3f m (%d), jumps %d (worst +%.3f m), clock skips %d / stalls %d, web %.2f s, no-playback samples %d, my lag max %.3f s, my longest frame %.3f s"
                 % (rep, sv["off"], sv["mean"], sv["p95"], sv["max"], sv["n"], sv["jumps"], sv["worst_extra"], sv["skips"], sv["stalls"], sv["web_s"], sv["gaps"], sv["lag_max"], sv["wall_dt_max"]))
# (single-frame outliers of ~0.4-0.6 m happen: this headless bot's sample clock (wall time, mid-frame) vs the frame clock the
#  interpolation runs on, × 20 m/s; under load (a full regress + a VR session on the GPU) p95 reached ~0.35 — hence p95 < 0.5:
#  25 ms of clock jitter, while any real hitch (a 100 ms stall = 2 m at swing speed) still fails it. Typical: mean 3-10 cm.)
print("(wall-clock view, for comparison — my frame times are in it):", ["delay %.3f mean %.3f p95 %.3f" % b[:3] if b else None for b in res])
R["W3b …smoothly ON HIS CLOCK: no jumps (no step between my frames longer than his true path + 5 cm), my playback clock never skips > 50 ms or stalls while he moves, no stalls while fast (both swings)"] = all(sv and sv["jumps"] == 0 and sv["skips"] == 0 and sv["stalls"] == 0 for sv in SV) and tr["stalls_while_fast"] == 0
R["W3c both swings seen WITH their web line (≥ 1.0 s of his clock), and never without playback once tracking began"] = all(sv and sv["web_s"] >= 1.0 and sv["gaps"] == 0 for sv in SV)
R["W3d what I saw = where he really was AT THE MOMENT OF HIS CLOCK I drew: mean error < 0.2 m, p95 < 0.5 m; my lag behind his newest pose < 0.25 s (both swings)"] = all(sv and sv["mean"] < 0.2 and sv["p95"] < 0.5 and sv["lag_max"] < 0.25 for sv in SV)
if not all(R[k] for k in ("W3b …smoothly ON HIS CLOCK: no jumps (no step between my frames longer than his true path + 5 cm), my playback clock never skips > 50 ms or stalls while he moves, no stalls while fast (both swings)", "W3c both swings seen WITH their web line (≥ 1.0 s of his clock), and never without playback once tracking began", "W3d what I saw = where he really was AT THE MOMENT OF HIS CLOCK I drew: mean error < 0.2 m, p95 < 0.5 m; my lag behind his newest pose < 0.25 s (both swings)")):      # keep the evidence (the 11-01 14:56 fail: Webby's avatar re-made mid-swing?)
    keep = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "run", "raw", "webmp_fail_%d" % int(time.time())); os.makedirs(keep, exist_ok=True)
    for f in [B + "/me.log", B + "/srv.log", B + "/tester.log", "/tmp/webmp_truth.txt", "/tmp/webmp_track_0.txt", "/tmp/webmp_track_1.txt"]:
        if os.path.exists(f): shutil.copy(f, keep)
    open(keep + "/webby.log", "w").write("\n".join(lines)); print("kept the logs:", keep)
# W3e (bug pass 6) the poses I RECEIVE carry his SIMULATION time: at swing speed the apparent speed between consecutive poses
# (Δpos ÷ Δstamp) changes by < 4.5 % (p90) — what's left is the swing's real acceleration. Measured, 8 swings each: sim-clock
# stamps 0.035–0.038 (idle and on 2 cores); the old wall-clock stamps 0.046–0.128 (catch-up ticks run back-to-back share a
# frame's start time) — every old-code run had a swing over 0.045.
jit = [x.get("push_speed_jitter_p90", -1) for x in tracks]; print("received-pose apparent-speed change p90:", jit, "pairs", [x.get("push_pairs") for x in tracks], "dropped", [x.get("pushes_dropped") for x in tracks], "lost", [x.get("pushes_missing") for x in tracks])
R["W3e the poses I receive are stamped on his simulation clock: apparent speed between poses steady (p90 change < 4.5 %, both swings)"] = all(0 <= j < 0.045 for j in jit) and all(x.get("push_pairs", 0) >= 20 for x in tracks)
ok1 = wait_for('[webtest] CHEAT_FAR', 20); W(1.0); far = webby(t)
print("after CHEAT_FAR:", far)
ok2 = wait_for('[webtest] CHEAT_NOPOWER', 20); W(1.0); nop = webby(t)
print("after CHEAT_NOPOWER:", nop)
R["W4 the server refuses a web out of reach"] = ok1 and far is not None and not far.get("webs")
R["W4b …and a web from someone with no power"] = ok2 and nop is not None and not nop.get("webs") and nop.get("power") is None
try: proc.wait(timeout=60)
except subprocess.TimeoutExpired: proc.kill()
for l in lines:
    if '[webtest] ' in l:
        x = l.split('[webtest] ', 1)[1]
        if x.startswith('info '): print('  Webby', x[5:])
        elif x.startswith('PASS') or x.startswith('FAIL'): R["(Webby) " + x[5:]] = x.startswith('PASS')
if any('SCRIPT ERROR' in l for l in lines): R["Webby had no script errors"] = False; print([l for l in lines if 'SCRIPT ERROR' in l][:3])
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

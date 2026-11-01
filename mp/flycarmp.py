# WEBBING A FLYING CAR in multiplayer (11-01, Zeke: "hitch a ride"): local server :7801 (up.sh) + me (Iris :7795) +
# Tester (:7796) + a desktop client "Webby" (--nettest=webflycar) who waits for a car parked on its pad (REAL shared clock),
# stands beside it, webs it and rides it off. The car's pose is computed from the clock on every peer + the server.
#   F1 Webby's web stuck to the parked car and held the whole ride (his own checks)
#   F2 Tester sees Webby's web the whole ride, and its anchor RIDES the car: it travels with it (≥ 30 m) and every anchor
#      Tester draws lies on the path Webby's own anchor took (≤ 0.75 m) — the server accepted "car:K" (checked against ITS
#      clock pose) and Tester computes the same car pose from the same clock
#   F3 the server refuses a web claimed to be on a car far out of reach: Tester's strand stays at the plain point
import subprocess, os, shutil, time, threading, math
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
B = '/tmp/iris_phys/mp'; P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = os.path.expanduser('~/.local/bin/godot')
IV = B + '/xs/godot/app_userdata/VR Iris/invites'
if not os.path.exists(IV + '/webby/invite.txt'):
    subprocess.run([G, '--headless', '--path', P, '--', '--make-invite=Webby'], env=dict(os.environ, XDG_DATA_HOME=B + '/xs'), capture_output=True, timeout=90)
X = '/tmp/flycar_mp_webby'; shutil.rmtree(X, ignore_errors=True)
cfgd = X + '/godot/app_userdata/VR Iris'; os.makedirs(cfgd)
open(cfgd + '/settings.cfg', 'w').write('[profile]\n\navatar="kyle"\nheight_m=1.74\nname="Webby"\n')
code = open(IV + '/webby/invite.txt').read().strip()
proc = subprocess.Popen([G, '--headless', '--path', P, '--', '--join=127.0.0.1:7801', '--code=' + code, '--nettest=webflycar'],
                        env=dict(os.environ, XDG_DATA_HOME=X), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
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
rdy = wait_for('[webtest] READY', 150)
print("Webby ready:", rdy)
if not rdy: print("Webby's last lines:\n  " + "\n  ".join([l for l in lines if 'voice' not in l][-25:]))
print("car webbed:", wait_for('[webtest] CAR_WEB', 150), [l for l in lines if 'CAR_WEB' in l][:1])
seen = []
while not any('[webtest] CAR_RIDDEN' in l for l in lines) and len(seen) < 400:
    r = webby(t)
    ws = (r or {}).get("webs") or []
    seen.append([w["anchor"] for w in ws if w.get("hand") == "R"])
    W(0.1)
truth = [[float(x) for x in l.split('[cartruth] ', 1)[1].split()] for l in lines if '[cartruth] ' in l]
path = [p[1:4] for p in truth]
def dist_to_path(a):
    best = 1e9
    for i in range(1, len(path)):
        p0, p1 = path[i - 1], path[i]
        d = [p1[j] - p0[j] for j in range(3)]; L2 = sum(x * x for x in d)
        f = 0.0 if L2 < 1e-9 else max(0.0, min(1.0, sum((a[j] - p0[j]) * d[j] for j in range(3)) / L2))
        best = min(best, math.dist(a, [p0[j] + d[j] * f for j in range(3)]))
    return best
anchors = [s[0] for s in seen if s]
errs = [dist_to_path(a) for a in anchors] if len(path) > 2 else []
travel = math.dist(anchors[0], anchors[-1]) if len(anchors) > 1 else 0.0
print("Tester polls %d, with Webby's web %d, anchor travelled %.1f m, Webby's truth samples %d, path %.1f m" % (len(seen), len(anchors), travel, len(path), math.dist(path[0], path[-1]) if path else 0))
if errs: se = sorted(errs); print("Tester's anchor vs Webby's anchor path: mean %.3f p95 %.3f max %.3f m" % (sum(errs) / len(errs), se[int(len(se) * 0.95)], max(errs)))
R["F2 Tester sees Webby's web on the car the whole ride (%d/%d polls)" % (len(anchors), len(seen))] = len(seen) >= 30 and len(anchors) >= len(seen) - 2
R["F2b …and its anchor RIDES the car (travelled %.0f m ≥ 30) on Webby's own anchor path (max %.2f m ≤ 0.75)" % (travel, max(errs) if errs else -1)] = \
    travel >= 30.0 and bool(errs) and max(errs) <= 0.75
ok = wait_for('[webtest] CHEAT_CAR', 30); W(0.4)
cheat = [l for l in lines if 'CHEAT_CAR' in l]
here = [float(x) for x in cheat[0].split()[-3:]] if cheat else [0, 0, 0]
a0 = (webby(t) or {}).get("webs") or []; W(2.0); a1 = (webby(t) or {}).get("webs") or []
print("after CHEAT_CAR (claimed point %s): %s → %s" % (here, a0, a1))
L0 = [w["anchor"] for w in a0 if w.get("hand") == "L"]; L1 = [w["anchor"] for w in a1 if w.get("hand") == "L"]
R["F3 the server refuses a web claimed on a car far out of reach (the strand stays at the plain point)"] = \
    ok and bool(L0) and bool(L1) and math.dist(L0[0], here) < 0.2 and math.dist(L1[0], here) < 0.2
try: proc.wait(timeout=60)
except subprocess.TimeoutExpired: proc.kill()
for l in lines:
    if '[webtest] ' in l:
        x = l.split('[webtest] ', 1)[1]
        if x.startswith('info '): print('  Webby', x[5:])
        elif x.startswith('PASS') or x.startswith('FAIL'): R["F1 (Webby) " + x[5:]] = x.startswith('PASS')
if any('SCRIPT ERROR' in l for l in lines): R["Webby had no script errors"] = False; print([l for l in lines if 'SCRIPT ERROR' in l][:3])
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

# WEBS + WEB BALLS + GLUE + THE CAR in multiplayer (10-25): local server :7801 (up.sh) + two desktop clients:
#   "Webby"   (--nettest=webglue_mp) picks the web power, shoots + holds a strand at the sky bridge, lets go, then presses
#             LIFT CAR (the server hoists the 1300 kg car up the tower wall) and glues it there with 14 web balls along
#             the roof seam from up in the air; tries to claim the glued car; RESET CAR.
#   "Watcher" (--nettest=webwatch) logs what it sees every 0.1 s: Webby's strand (flying / stuck / dissolving), balls in
#             flight, blobs (+ bonded), the car's position + owner.
#   "Late"    (--nettest=webwatch, joins after the balls) — a late joiner gets every blob that's on.
#   G1 the server grants Webby the power        G2 Watcher sees the strand FLY, then STICK, then DISSOLVE after he lets go
#   G3 Watcher sees Webby's web balls fly + the blobs appear and bond     G4 the car STAYS UP on the wall after the hoist —
#   Webby and Watcher see it at the same place (≤ 5 cm)     G5 the server refuses a client's claim on the glued car
#   G6 a late joiner gets the blobs        G7 RESET CAR: back home, blobs gone (both see it)
import subprocess, os, shutil, time, threading
B = '/tmp/iris_phys/mp'; P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = os.path.expanduser('~/.local/bin/godot')
IV = B + '/xs/godot/app_userdata/VR Iris/invites'


def client(name, mode, env_extra=None):
    key = name.lower()
    if not os.path.exists(IV + '/%s/invite.txt' % key):
        subprocess.run([G, '--headless', '--path', P, '--', '--make-invite=' + name], env=dict(os.environ, XDG_DATA_HOME=B + '/xs'),
                       capture_output=True, timeout=90)
    X = '/tmp/glue_mp_' + key; shutil.rmtree(X, ignore_errors=True)
    cfgd = X + '/godot/app_userdata/VR Iris'; os.makedirs(cfgd)
    open(cfgd + '/settings.cfg', 'w').write('[profile]\n\navatar="kyle"\nheight_m=1.74\nname="%s"\n' % name)
    code = open(IV + '/%s/invite.txt' % key).read().strip()
    env = dict(os.environ, XDG_DATA_HOME=X); env.update(env_extra or {})
    p = subprocess.Popen([G, '--headless', '--path', P, '--', '--join=127.0.0.1:7801', '--code=' + code, '--nettest=' + mode],
                         env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    lines = []
    threading.Thread(target=lambda: [lines.append(l.rstrip()) for l in p.stdout], daemon=True).start()
    return p, lines


def wait_for(lines, tag, secs):
    t0 = time.time()
    while time.time() - t0 < secs:
        for l in lines:
            if tag in l: return l
        time.sleep(0.05)
    return None


def tstamp(lines, tag):
    return time.time() if wait_for(lines, tag, 0.01) is None else None


R = {}
wp, wl = client("Watcher", "webwatch", {"WATCH_S": "90", "GLUE_DEBUG": "1"})
time.sleep(3)
bp, bl = client("Webby", "webglue_mp", {"GLUE_DEBUG": "1"})
marks = {}
for tag in ["READY", "FIRED", "STUCK", "RELEASED", "TIED", "UNTIED", "HOIST", "BALLS_DONE", "CAR_CHECK", "CLAIM", "DONE"]:
    l = wait_for(bl, '[webtest] ' + tag, 60)
    marks[tag] = time.time() if l else None
    print("Webby:", l, flush=True)
    if tag == "BALLS_DONE" and l:
        lp, ll = client("Late", "webwatch", {"WATCH_S": "8", "GLUE_DEBUG": "1"})
for p in (bp,):
    try: p.wait(timeout=30)
    except subprocess.TimeoutExpired: p.kill()
try: wp.wait(timeout=60)
except subprocess.TimeoutExpired: wp.kill()
try: lp.wait(timeout=30)
except Exception: pass


def rows(lines):
    out = []
    for l in lines:
        if l.startswith('[watch] ') and ' fly ' in l:
            f = l.split()
            out.append({"t": float(f[1]), "fly": int(f[3]), "on": int(f[5]), "fade": int(f[7]), "balls": int(f[9]), "blobs": int(f[11]),
                        "bonded": int(f[13]), "car": [float(f[15]), float(f[16]), float(f[17])], "owner": int(f[19]),
                        "loose": int(f[21]) if len(f) > 21 else 0, "built": int(f[23]) if len(f) > 23 else 0})
    return out


print("gluedbg watcher:", [l for l in wl if 'fire_down' in l][:3], "late:", [l for l in (ll if 'll' in dir() else []) if 'gluedbg' in l][:3], [l for l in (ll if 'll' in dir() else []) if 'SCRIPT' in l or 'webby' in l][:3])
print("watcher head:", [l for l in wl if l.startswith('[watch] webby') or 'SCRIPT ERROR' in l][:3])
print("webby errors:", [l for l in bl if 'SCRIPT ERROR' in l or 'ERROR' in l][:5])
W = rows(wl)
print("watcher rows:", len(W))
# wall-clock windows from Webby's markers (both run on this machine)
def between(a, b):
    ta, tb = marks.get(a), marks.get(b)
    if ta is None or tb is None: return []
    return [r for r in W if ta - 0.5 <= r["t"] <= tb + 0.5]
R["G1 the server grants Webby the web power"] = any('PASS N1' in l for l in bl)
fly = [r for r in between("FIRED", "STUCK") if r["fly"]]
on = [r for r in between("STUCK", "RELEASED") if r["on"]]
after = [r for r in W if marks.get("RELEASED") and marks["RELEASED"] <= r["t"] <= marks["RELEASED"] + 1.5]
print("strand: flying rows %d, stuck rows %d, after release: on %s loose %s" % (len(fly), len(on), [r["on"] for r in after][:6], [r["loose"] for r in after][:8]))
R["G2 Watcher sees Webby's strand FLY out, then STUCK; after he lets go it's off his hand and HANGING loose (10 s)"] = len(fly) >= 1 and len(on) >= 10 and bool(after) and after[-1]["on"] == 0 and any(r["loose"] >= 1 for r in after)
tied = between("TIED", "UNTIED"); untied = [r for r in W if marks.get("UNTIED") and marks["UNTIED"] <= r["t"] <= marks["UNTIED"] + 1.0]
print("tied strand: watcher built %s → after dissolve %s" % ([r["built"] for r in tied][:6], [r["built"] for r in untied][:4]))
R["G8 a strand Webby ties off (server builds it) is seen by Watcher; dissolving it removes it for everyone"] = any(r["built"] >= 1 for r in tied) and bool(untied) and untied[-1]["built"] == 0
bw = between("HOIST", "CAR_CHECK")
mb = max([r["balls"] for r in bw] or [0]); mbl = max([r["bonded"] for r in bw] or [0])
print("balls seen in flight at once: %d, bonded blobs: %d" % (mb, mbl))
R["G3 Watcher sees the web balls fly and the blobs appear + bond (≥ 12 bonded)"] = mb >= 1 and mbl >= 12
cc = wait_for(bl, '[webtest] CAR_CHECK', 0.1)
wy = float(cc.split()[3]) if cc else -1
wat = [r for r in W if marks.get("CAR_CHECK") and abs(r["t"] - marks["CAR_CHECK"]) < 0.3]
up = [r for r in W if marks.get("HOIST") and marks["HOIST"] + 3.0 <= r["t"] <= (marks.get("CAR_CHECK") or 0)]
print("car at CAR_CHECK: Webby y %.3f, Watcher %s; hoisted range Watcher y %.2f–%.2f" % (wy, [r["car"] for r in wat][:2],
      min([r["car"][1] for r in up] or [0]), max([r["car"][1] for r in up] or [0])))
R["G4 the glued car STAYS UP on the wall after the hoist lets go (≥ 2.2 m up for both)"] = cc is not None and wy > 2.2 and wat and wat[0]["car"][1] > 2.2
R["G4b …and both clients see it at the same place (≤ 5 cm)"] = bool(wat) and abs(wat[0]["car"][1] - wy) < 0.05
R["G5 the server refuses a client's claim on the glued car"] = any('PASS N3' in l for l in bl)
L = rows(ll) if 'll' in dir() else []
print("late joiner rows %d, blobs %s bonded %s" % (len(L), [r["blobs"] for r in L][:5], [r["bonded"] for r in L][:5]))
print("late bond dbg:", [l for l in (ll if 'll' in dir() else []) if 'blob_bond' in l][:3])
R["G6 a late joiner gets every blob that's on"] = bool(L) and max(r["bonded"] for r in L) >= 12
dn = [r for r in W if marks.get("DONE") and r["t"] >= marks["DONE"] - 0.3]
print("after RESET:", dn[:1])
R["G7 RESET CAR: the car is home and the glue is gone (Watcher)"] = bool(dn) and dn[0]["car"][1] < 0.5 and dn[0]["blobs"] == 0
for l in bl:
    if '[webtest] ' in l:
        x = l.split('[webtest] ', 1)[1]
        if x.startswith('info '): print('  Webby', x[5:])
        elif x.startswith('PASS') or x.startswith('FAIL'): R["(Webby) " + x[5:]] = x.startswith('PASS')
for nm, ls in (("Webby", bl), ("Watcher", wl)):
    if any('SCRIPT ERROR' in l for l in ls): R[nm + " had no script errors"] = False; print([l for l in ls if 'SCRIPT ERROR' in l][:3])
srv = open(B + '/srv.log').read()
if 'SCRIPT ERROR' in srv: R["server had no script errors"] = False; print(srv[srv.find('SCRIPT ERROR'):][:500])
if os.environ.get("IRIS_POSE_TRACE"):          # (bugpass2) keep the pose trace: Webby's sends + the server's arrivals
    keep = "/tmp/bp2_trace/gluemp_%d" % int(time.time()); os.makedirs(keep, exist_ok=True)
    open(keep + "/webby.log", "w").write("\n".join(bl)); open(keep + "/watcher.log", "w").write("\n".join(wl)); shutil.copy(B + "/srv.log", keep)
    print("pose trace kept:", keep)
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

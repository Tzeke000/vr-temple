# MY CABLE ARMS AS OTHERS SEE THEM (10-25, Zeke in VR: "your arms wiggle a lot").
# Local server :7801, me (Iris :7795), Tester (:7796) = the OBSERVER, run like a headset client: 72 fps + ~1 ms
# frame-time wobble. Tester samples MY copy's four cable chains every frame in my head's frame (irisprobe), so only
# the cables' own motion counts. Phases: IDLE (I hold still, hands resting), TURN (I look around slowly), REACH
# (my right hand goes out + back). Jitter = high-frequency residual (minus a 0.2 s centred mean) per node, mm RMS;
# also the frame-to-frame twist of the wire bundle's frame (how much the drawn wires spin), degrees.
#   env IRISARMS_TAG=before|after (file names), IRISARMS_FPS (default 72)
import socket, json, time, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
import irisarms_lib as L, subprocess, shutil
TAG = os.environ.get("IRISARMS_TAG", "run"); FPS = int(os.environ.get("IRISARMS_FPS", "72"))
B = "/tmp/iris_phys/mp"; P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = os.path.expanduser("~/.local/bin/godot")
IV = B + "/xs/godot/app_userdata/VR Iris/invites"
R = {}
me.c({"cmd": "move", "to": [-3.0, 1.75, 4.0]}); t.c({"cmd": "move", "to": [-6.0, 1.6, 6.0]}); W(7)
me.c({"cmd": "look", "at": [-3.0, 1.7, 2.0]})
# the OBSERVER: a real (drawing) desktop client, headless, run like a headset: FPS + 1 ms frame wobble
X = "/tmp/irisarms_viewer"; shutil.rmtree(X, ignore_errors=True)
cfgd = X + "/godot/app_userdata/VR Iris"; os.makedirs(cfgd)
open(cfgd + "/settings.cfg", "w").write('[profile]\n\navatar="kyle"\nheight_m=1.74\nname="Listener"\n')
DUMP = "/tmp/irisarms_%s_all.txt" % TAG
if os.path.exists(DUMP): os.remove(DUMP)
viewer = subprocess.Popen([G, "--headless", "--path", P, "--", "--desktop", "--join=127.0.0.1:7801", "--code=" + open(IV + "/listener/invite.txt").read().strip()],
    env=dict(os.environ, XDG_DATA_HOME=X, IRIS_NO_FPS_CAP="1", IRIS_ARMS_PROBE=DUMP, IRIS_ARMS_PROBE_FPS=str(FPS), IRIS_ARMS_PROBE_JITTER_MS="1.0"),
    stdout=open("/tmp/irisarms_viewer.log", "w"), stderr=subprocess.STDOUT)
for i in range(60):
    if os.path.exists(DUMP) and os.path.getsize(DUMP) > 10000: break
    W(0.5)
W(3.0)
res = {}; spans = {}
snaps = []
def phase(name, secs, action=None, dt=0.1):
    t0 = time.time()
    while time.time() - t0 < secs:
        if action: action(time.time() - t0)
        W(dt)
    spans[name] = (t0 + 0.5, time.time())
phase("idle", 8)
def turn(tt):
    a = 0.6 * math.sin(tt * 0.8)
    me.c({"cmd": "look", "at": [-3.0 + 2.0 * math.sin(a), 1.7, 4.0 - 2.0 * math.cos(a)]})
phase("turn", 8, turn, 1.0 / 30.0)          # a smooth turn (look updates at my pose rate)
me.c({"cmd": "look", "at": [-3.0, 1.7, 2.0]}); W(1.0)
_sn = {"k": -1}
def snap(tt):                                 # my head SNAPS ±40° every 2 s (one look command — how my runtime turns me)
    k = int(tt / 2.0)
    if k != _sn["k"]:
        _sn["k"] = k; a = math.radians(40.0 if k % 2 == 0 else -40.0)
        me.c({"cmd": "look", "at": [-3.0 + 2.0 * math.sin(a), 1.7, 4.0 - 2.0 * math.cos(a)]}); snaps.append(time.time())
phase("snap", 8, snap)
me.c({"cmd": "look", "at": [-3.0, 1.7, 2.0]}); W(1.0)
def reach(tt):
    if int(tt / 2.0) % 2 == 0: me.c({"cmd": "hand", "side": "R", "to": [-2.55, 1.6, 3.45]})
    else: me.c({"cmd": "hand", "side": "R", "rest": True})
phase("reach", 8, reach)
me.c({"cmd": "hand", "side": "R", "rest": True}); W(0.5)
viewer.kill(); viewer.wait()
lines = open(DUMP).read().splitlines()
for name, (a, b) in spans.items():
    path = "/tmp/irisarms_%s_%s.txt" % (TAG, name)
    open(path, "w").write("\n".join(l for l in lines if a <= float(l.split("|")[0]) <= b) + "\n")
    res[name] = L.analyse(path)
    if name == "snap": res[name]["summary"]["settle_s"] = L.settle(path, snaps)
    print(name, json.dumps(res[name]["summary"]), flush=True)
json.dump(res, open("/tmp/irisarms_%s.json" % TAG, "w"), indent=1)
idle = res["idle"]["summary"]
print("\nSUMMARY", TAG, json.dumps({k: v["summary"] for k, v in res.items()}, indent=1))
R["A1 observer sampled my four cables at ~%d fps" % FPS] = res["idle"]["fps"] > FPS * 0.8
if os.environ.get("IRISARMS_BOUNDS", "1") != "0":
    R["A2 idle: hands/cables steady — high-frequency jitter < 0.3 mm RMS on every node"] = idle["hf_max_mm"] < 0.3
    R["A3 idle: the wire bundles don't spin — hands' cables < 0.5 deg/frame, the swaying free ones p99 < 5"] = idle["twist_LR_max_deg"] < 0.5 and idle["twist_p99_deg"] < 5.0
    R["A4 turning / snapping / reaching: no buzz — a node flips back within 3 frames < 0.05 times per second"] = max(res[k]["summary"]["chatter_per_node_s"] for k in ("turn", "snap", "reach")) < 0.05
    R["A5 the hanging cables still sway (alive, not frozen): U/D idle range > 5 mm"] = idle["sway_ud_mm"] > 5.0
    R["A6 after a 40° head snap my cables swing gently and settle (< 0.5 mm/frame) within 1.6 s"] = 0 < res["snap"]["summary"]["settle_s"] < 1.6
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

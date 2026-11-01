# MY CABLES STAY OUT OF MY EYE'S VIEW (10-31, Zeke 10-29 on the top-cable fix: "the cable no longer passes through your body ✅
# — but SOMETIMES it still HANGS IN FRONT OF YOUR EYE" — it would block my camera). Same rig as irisarms.py: Tester's drawing
# client logs MY copy's four cables every frame in my head's frame. I look DOWN (the top cable falls forward over the eye),
# nod, look up, turn. Counted: frames where a FREE (U/D) cable node is inside my camera's view (110° × 70°, −Z forward,
# 6 cm–1.5 m out). E1: in < 2 % of frames (and never more than 3 frames in a row ≈ a flick past).
import socket, json, time, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
exec(open("/tmp/iris_phys/mp/m.py").read().split("# place")[0])
import irisarms_lib as L, subprocess, shutil
B = "/tmp/iris_phys/mp"; P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = os.path.expanduser("~/.local/bin/godot")
IV = B + "/xs/godot/app_userdata/VR Iris/invites"
R = {}
me.c({"cmd": "move", "to": [-3.0, 1.75, 4.0]}); t.c({"cmd": "move", "to": [-6.0, 1.6, 6.0]}); W(7)
me.c({"cmd": "look", "at": [-3.0, 1.7, 2.0]})
X = "/tmp/eyeclear_viewer"; shutil.rmtree(X, ignore_errors=True)
cfgd = X + "/godot/app_userdata/VR Iris"; os.makedirs(cfgd)
open(cfgd + "/settings.cfg", "w").write('[profile]\n\navatar="kyle"\nheight_m=1.74\nname="Listener"\n')
DUMP = "/tmp/eyeclear_all.txt"
if os.path.exists(DUMP): os.remove(DUMP)
viewer = subprocess.Popen([G, "--headless", "--path", P, "--", "--desktop", "--join=127.0.0.1:7801", "--code=" + open(IV + "/listener/invite.txt").read().strip()],
    env=dict(os.environ, XDG_DATA_HOME=X, IRIS_NO_FPS_CAP="1", IRIS_ARMS_PROBE=DUMP, IRIS_ARMS_PROBE_FPS="72"),
    stdout=open("/tmp/eyeclear_viewer.log", "w"), stderr=subprocess.STDOUT)
for i in range(60):
    if os.path.exists(DUMP) and os.path.getsize(DUMP) > 10000: break
    W(0.5)
W(3.0)
t_start = time.time()
def look(pitch_deg, yaw_deg=0.0):
    p = math.radians(pitch_deg); y = math.radians(yaw_deg)
    me.c({"cmd": "look", "at": [-3.0 + 2.0 * math.sin(y) * math.cos(p), 1.75 + 2.0 * math.sin(p), 4.0 - 2.0 * math.cos(y) * math.cos(p)]})
for pitch, yaw, hold in [(0, 0, 3), (-45, 0, 4), (0, 0, 2), (-30, 30, 3), (20, 0, 3), (-45, -30, 4), (0, 0, 2)]:
    look(pitch, yaw); W(hold)
for k in range(8):                                # nodding: down/up every 0.6 s
    look(-35 if k % 2 == 0 else 10); W(0.6)
look(0, 0); W(2.0)
viewer.kill(); viewer.wait()
F = [fr for fr in L.parse(DUMP) if fr["t"] >= t_start]
HX, HY = math.radians(55), math.radians(35)
def in_view(q):
    f = -q[2]
    if f < 0.06 or math.sqrt(q[0]**2 + q[1]**2 + q[2]**2) > 1.5: return False
    ax = math.atan2(abs(q[0]), f) / HX; ay = math.atan2(abs(q[1]), f) / HY
    return ax * ax + ay * ay < 1.0
bad = []; run = 0; worst_run = 0; worst_node = None
for fr in F:
    hit = [(k, i) for k in ("U", "D") for i, q in enumerate(fr.get(k, [])) if i >= 2 and in_view(q)]
    bad.append(bool(hit)); run = run + 1 if hit else 0; worst_run = max(worst_run, run)
    if hit and worst_node is None: worst_node = (hit[0], fr[hit[0][0]][hit[0][1]])
frac = sum(bad) / max(len(bad), 1)
print("frames %d · a free cable inside my view in %.1f %% of them · longest run %d frames · first %s" % (len(F), 100 * frac, worst_run, worst_node), flush=True)
R["E0 the viewer sampled my cables (> 500 frames)"] = len(F) > 500
R["E1 looking down / nodding / up / turning: a free (top/bottom) cable is in my eye's view in < 2 %% of frames, never > 3 in a row (%.1f %%, run %d)" % (100 * frac, worst_run)] = frac < 0.02 and worst_run <= 3
print("\nRESULTS"); [print(("PASS " if v else "FAIL ") + k) for k, v in R.items()]

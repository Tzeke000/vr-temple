# THE BIG CITY (Zeke 10-29: "about 8x bigger", varied shapes, the donut tower, cranes, the train, cars): runs the game's
# own --nettest=citybig (an offline desktop client in a throwaway user dir — project/scripts/city_big_test.gd) and turns
# its [citytest] lines into PASS/FAIL. Covers: districts + colliders, roof rays, the DONUT's clear hole, arches +
# keyholes, the MOVING crane's operator loop + a web riding its hook, a REACTIVE crane (weak vs hard swing, friction),
# the TRAIN on its loop (subway), rescue from the far edge, ground contact for every tower + car, the pose limit;
# (11-01) CB13 the PAD NETWORK: 7 flying cars / 7 models / 8 pads, every leg swept clear of colliders, poses = f(clock), cars
# park on every pad for 20 s, different pads, no double-booking; CB14 webbing a flying car (two rides: holds, no snap/jump).
# vr.sh: no-bot   (doesn't need the control-socket bot — vr.sh skips booting it)
import subprocess, os, shutil
P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = os.path.expanduser('~/.local/bin/godot')
X = '/tmp/citybig_test_user'
shutil.rmtree(X, ignore_errors=True); os.makedirs(X)
try:
    r = subprocess.run([G, '--headless', '--path', P, '--', '--nettest=citybig'], env=dict(os.environ, XDG_DATA_HOME=X),
                       capture_output=True, text=True, timeout=280)
    out = r.stdout + r.stderr
except subprocess.TimeoutExpired as e:
    out = ((e.stdout or b'').decode() if isinstance(e.stdout, bytes) else (e.stdout or '')) + '\n[citytest] FAIL citybig timed out'
open('/tmp/iris_phys/city_big_last.log', 'w').write(out)
lines = [l.split('[citytest] ', 1)[1] for l in out.splitlines() if '[citytest] ' in l]
for l in out.splitlines():
    if '[city] big city' in l: print(' ', l.strip())
for l in lines:
    if l.startswith('info '): print(' ', l[5:])
print('RESULTS')
for l in lines:
    if not l.startswith('info '): print(l)
if 'SCRIPT ERROR' in out: print('FAIL script error:', out[out.find('SCRIPT ERROR'):][:400])
if not any(l.startswith('PASS') or l.startswith('FAIL') for l in lines): print('FAIL the citybig nettest printed no results (crashed?)')

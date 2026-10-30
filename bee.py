# BEE WARRIOR avatar suite (10-24, Zeke's Meshy avatar for Bee): runs the game's own --nettest=bee (an offline desktop
# client in a throwaway user dir) and turns its [beetest] lines into PASS/FAIL. Covers: selectable by anyone + Bee's,
# loads with Godot humanoid bones, LEFT claw = exact mirror of the RIGHT (mesh data), first-person routing (body seen,
# head mirror-only), antenna/tail springs settle + bob, a grab pulls (root stays on, the drawn bone follows, the wearer
# never moves) + springs back, out of reach never stretches, tail grabbable, wings flutter in the air + fold on landing,
# avatar-room button, Bee's first visit wears it, desktop E grab, my own wings flutter when I jump.
# vr.sh: no-bot   (doesn't need the control-socket bot — vr.sh skips booting it)
import subprocess, os, shutil
P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = os.path.expanduser('~/.local/bin/godot')
X = '/tmp/bee_test_user'
shutil.rmtree(X, ignore_errors=True); os.makedirs(X)
r = subprocess.run([G, '--headless', '--path', P, '--', '--nettest=bee'], env=dict(os.environ, XDG_DATA_HOME=X),
                   capture_output=True, text=True, timeout=280)
out = r.stdout + r.stderr
lines = [l.split('[beetest] ', 1)[1] for l in out.splitlines() if '[beetest] ' in l]
for l in lines:
    if l.startswith('info '): print(' ', l[5:])
print('RESULTS')
for l in lines:
    if not l.startswith('info '): print(l)
if 'SCRIPT ERROR' in out: print('FAIL script error:', out[out.find('SCRIPT ERROR'):][:300])
if not any(l.startswith('PASS') or l.startswith('FAIL') for l in lines): print('FAIL the bee nettest printed no results (crashed?)')

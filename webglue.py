# POWERS: WEB BALLS + GLUE + THE CAR (10-25): runs the game's --nettest=webglue (an offline desktop client in a throwaway
# user dir) and turns its [webtest] lines into PASS/FAIL. One blob holds a crate on a wall, a second crate to the first,
# both let go at ~2 min; a real middle-mouse web ball glues a crate to the street; LIFT CAR hoists the 1300 kg car up the
# tower wall and (unglued) it drops; the STRENGTH table (how many roof-seam blobs hold the car → the threshold ≈ 12); a web
# on a light crate brings the crate to you but a web on the car pulls you to it; a swing line snaps past its strength.
# vr.sh: no-bot
import subprocess, os, shutil
P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = os.path.expanduser('~/.local/bin/godot')
X = '/tmp/web_glue_user'
shutil.rmtree(X, ignore_errors=True); os.makedirs(X)
try:
    r = subprocess.run([G, '--headless', '--path', P, '--', '--nettest=webglue'], env=dict(os.environ, XDG_DATA_HOME=X),
                       capture_output=True, text=True, timeout=400)
    out = r.stdout + r.stderr
except subprocess.TimeoutExpired as e:
    out = ((e.stdout or b'').decode() if isinstance(e.stdout, bytes) else (e.stdout or '')) + '\n[webtest] FAIL webglue timed out'
open('/tmp/iris_phys/webglue_last.log', 'w').write(out)
lines = [l.split('[webtest] ', 1)[1] for l in out.splitlines() if '[webtest] ' in l]
for l in lines:
    if l.startswith('info '): print(' ', l[5:])
print('RESULTS')
for l in lines:
    if not l.startswith('info '): print(l)
if 'SCRIPT ERROR' in out: print('FAIL script error:', out[out.find('SCRIPT ERROR'):][:400])
if not any(l.startswith('PASS') or l.startswith('FAIL') for l in lines): print('FAIL the webglue nettest printed no results (crashed?)')

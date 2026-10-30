# POWERS: WEB SLINGING + THE CITY (10-25): runs the game's own --nettest=web (an offline desktop client in a throwaway
# user dir) and turns its [webtest] lines into PASS/FAIL. Covers: the power gate (no power = no web; picking it in the
# menu's path gives it), the city (skyline size, every rooftop inside the pose limit, PosePack.MAX_RANGE), a real swing under a sky
# bridge (sticks, rope never stretches, energy kept, clears the street, release keeps speed + flings, lands further than
# a plain fall), aim assist (near miss caught, open sky = no web), reel in, slack rope, two webs, the right-mouse / Space
# input path, the CITY gate, the ring course timed with the real body; FLIGHT (jump + Space in the air, hover, up,
# cruise/boost speeds, double-tap stop, landing). Then --nettest=webvr: the REAL VR rig (rig_xr + XR Tools PlayerBody +
# power_web_vr) with posed controllers: trigger web, swing, release, grip reel, A-A flight, trigger thrust, hover.
# vr.sh: no-bot   (doesn't need the control-socket bot — vr.sh skips booting it)
import subprocess, os, shutil, sys
P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = os.path.expanduser('~/.local/bin/godot')
X = '/tmp/web_test_user'
shutil.rmtree(X, ignore_errors=True); os.makedirs(X)
out = ''
for mode in ('web', 'webvr'):        # webvr = the REAL VR rig (rig_xr + XR Tools PlayerBody + power_web_vr), no headset
    shutil.rmtree(X, ignore_errors=True); os.makedirs(X)
    try:
        r = subprocess.run([G, '--headless', '--path', P, '--', '--nettest=' + mode], env=dict(os.environ, XDG_DATA_HOME=X),
                           capture_output=True, text=True, timeout=280)
        out += r.stdout + r.stderr
    except subprocess.TimeoutExpired as e:
        out += ((e.stdout or b'').decode() if isinstance(e.stdout, bytes) else (e.stdout or '')) + '\n[webtest] FAIL %s timed out' % mode
open('/tmp/iris_phys/powers_last.log', 'w').write(out)
lines = [l.split('[webtest] ', 1)[1] for l in out.splitlines() if '[webtest] ' in l]
for l in lines:
    if l.startswith('info '): print(' ', l[5:])
print('RESULTS')
for l in lines:
    if not l.startswith('info '): print(l)
if 'SCRIPT ERROR' in out: print('FAIL script error:', out[out.find('SCRIPT ERROR'):][:400])
if not any(l.startswith('PASS') or l.startswith('FAIL') for l in lines): print('FAIL the web nettest printed no results (crashed?)')

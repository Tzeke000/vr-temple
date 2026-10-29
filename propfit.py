# PROP FIT (10-29, Zeke: "everything relating to the object is the same shape and size as the object"): every prop's
# visible shape vs its collision shape (--nettest=propfit). vr.sh: no-bot
import subprocess, os, shutil
P = '/data/projects/vr_iris/project'; G = os.path.expanduser('~/.local/bin/godot'); X = '/tmp/propfit_user'
shutil.rmtree(X, ignore_errors=True); os.makedirs(X)
r = subprocess.run([G, '--headless', '--path', P, '--', '--nettest=propfit'], env=dict(os.environ, XDG_DATA_HOME=X), capture_output=True, text=True, timeout=240)
lines = [l.split('[propfit] ', 1)[1] for l in (r.stdout + r.stderr).splitlines() if '[propfit] ' in l]
for l in lines:
    if l.startswith('MISFIT'): print(' ', l)
print('RESULTS')
for l in lines:
    if l.startswith('PASS') or l.startswith('FAIL'): print(l)

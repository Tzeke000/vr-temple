# BEE WARRIOR multiplayer (10-24): two extra desktop clients on the mp server (:7801, from up.sh) —
#   "Bee"  wears the bee (--nettest=beewear): his OWN antenna gets pulled by Grab (seen on his client), springs back,
#          the grab never moves him, then he jumps (wings out)
#   "Grab" (--nettest=beegrab): sees Bee as the bee, E on his antenna (server confirms), it follows Grab's hand,
#          springs back on release, then sees Bee's wings flutter when he jumps (synced through the server)
import subprocess, os, shutil, time
B = '/tmp/iris_phys/mp'; P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = os.path.expanduser('~/.local/bin/godot')
IV = B + '/xs/godot/app_userdata/VR Iris/invites'
for who in ('Bee', 'Grab'):
    if not os.path.exists('%s/%s/invite.txt' % (IV, who.lower())):
        subprocess.run([G, '--headless', '--path', P, '--', '--make-invite=' + who], env=dict(os.environ, XDG_DATA_HOME=B + '/xs'),
                       capture_output=True, timeout=90)
procs = {}
for who, test, avatar in (('Bee', 'beewear', 'bee_warrior'), ('Grab', 'beegrab', 'kyle')):
    X = '/tmp/bee_mp_' + who.lower()
    shutil.rmtree(X, ignore_errors=True)
    cfgd = X + '/godot/app_userdata/VR Iris'; os.makedirs(cfgd)
    open(cfgd + '/settings.cfg', 'w').write('[profile]\n\navatar="%s"\nheight_m=1.74\nname="%s"\n' % (avatar, who))
    code = open('%s/%s/invite.txt' % (IV, who.lower())).read().strip()
    procs[who] = subprocess.Popen([G, '--headless', '--path', P, '--', '--join=127.0.0.1:7801', '--code=' + code, '--nettest=' + test],
                                  env=dict(os.environ, XDG_DATA_HOME=X), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    time.sleep(1.5)
outs = {}
for who, p in procs.items():
    try: outs[who] = p.communicate(timeout=150)[0]
    except subprocess.TimeoutExpired: p.kill(); outs[who] = p.communicate()[0] + '\n[beetest] FAIL %s timed out' % who
res = []
for who, out in outs.items():
    for l in out.splitlines():
        if '[beetest] ' in l:
            l = l.split('[beetest] ', 1)[1]
            if l.startswith('info '): print(' ', who, l[5:])
            else: res.append(l)
    if 'SCRIPT ERROR' in out: res.append('FAIL %s script error: %s' % (who, out[out.find('SCRIPT ERROR'):][:200]))
    if not any('[beetest] PASS' in l or '[beetest] FAIL' in l for l in out.splitlines()): res.append('FAIL %s printed no results' % who)
print('RESULTS'); [print(l) for l in res]

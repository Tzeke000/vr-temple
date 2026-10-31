# (audit M3/L3/M2, 10-31) INVITES THROUGH THE AUTH STEP + LIVE REVOKE. Local server + me + Tester (vr.sh mp up).
# --make-invite refuses a hostile name and never prints a key; a fresh invite joins; a second copy of it is refused
# (one session per invite); a bad key is refused with its reason (no retry); --revoke-invite drops the live session
# within ~1 s and it stays out. The test server's server.cfg is backed up first and restored after.
import subprocess, time, os, re, shutil, glob
B = "/tmp/iris_phys/mp"; P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = "/home/iris/.local/bin/godot"
UD = B + "/xs/godot/app_userdata/VR Iris"; CFG = UD + "/server.cfg"; SRV = B + "/srv.log"; R = {}
def srv(): return open(SRV, errors="replace").read()
def env(x): e = dict(os.environ); e["XDG_DATA_HOME"] = B + "/" + x; return e
def cli(*a): return subprocess.run([G, "--headless", "--path", ".", "--"] + list(a), cwd=P, env=env("xs"), capture_output=True, text=True, timeout=120).stdout
def bot(code, port, log): return subprocess.Popen([G, "--headless", "--path", ".", "--", "--bot", "--join=127.0.0.1:7801", "--code=" + code, "--ctl-port=%d" % port],
                                                   cwd=P, env=env("xr%d" % port), stdout=open(B + "/" + log, "w"), stderr=subprocess.STDOUT)
def wait(fn, secs):
    t0 = time.time()
    while time.time() - t0 < secs:
        if fn(): return time.time() - t0
        time.sleep(0.1)
    return -1
def rd(f): return open(B + "/" + f, errors="replace").read() if os.path.exists(B + "/" + f) else ""
shutil.copy(CFG, CFG + ".revoke_bak"); procs = []
try:
    # L3: hostile names never become invites (no file, no config entry)
    out = cli("--make-invite=x'; touch /tmp/pwned_rv #")
    R["L1 --make-invite refuses a hostile name (no invite written)"] = "REFUSED" in out and not glob.glob(UD + "/invites/x*") and "pwned" not in open(CFG).read()
    out = cli("--make-invite=Revtest")
    key = open(UD + "/invites/revtest/invite.txt").read().strip(); mode = oct(os.stat(UD + "/invites/revtest/invite.txt").st_mode & 0o777)
    print("make-invite said:", [l for l in out.splitlines() if "invite for" in l], "file mode", mode)
    R["K1 --make-invite prints only the key's first 4 chars"] = key[:4] + "…" in out and key not in out
    R["K2 invite.txt is owner-only (0o600)"] = mode == "0o600"
    R["K3 invite keys come from 18 symbols of the no-confusion alphabet"] = re.fullmatch(r"[A-HJ-NP-Z2-9]{6}-[A-HJ-NP-Z2-9]{6}-[A-HJ-NP-Z2-9]{6}", key) is not None
    s0 = len(srv())
    procs.append(bot(key, 7797, "rv1.log"))
    t = wait(lambda: re.search(r"welcome \d+ = Revtest ", srv()[s0:]), 40); print("J1 Revtest welcomed after %.1f s" % t)
    R["J1 a fresh invite joins through the auth step"] = t > 0
    procs.append(bot(key, 7798, "rv2.log"))
    t = wait(lambda: "already in use" in rd("rv2.log"), 40); print("J2 second copy refused after %.1f s" % t)
    R["J2 a second copy of the same invite is refused (in use)"] = t > 0 and len(re.findall(r"welcome \d+ = Revtest", srv()[s0:])) == 1
    procs[-1].kill()
    procs.append(bot("ABCDEF-ABCDEF-ABCDEF", 7799, "rv3.log"))
    t = wait(lambda: "the server said no: invite not valid" in rd("rv3.log"), 40); time.sleep(6)
    R["J3 a bad key is refused WITH its reason (auth reply) and doesn't retry"] = t > 0 and rd("rv3.log").count("connecting to") <= 1 and "retrying" not in rd("rv3.log")
    procs[-1].kill()
    # M3: revoke while online → dropped within ~1 s, told why, stays out
    s1 = len(srv()); m0 = os.stat(CFG).st_mtime_ns
    cp = subprocess.Popen([G, "--headless", "--path", ".", "--", "--revoke-invite=Revtest"], cwd=P, env=env("xs"), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    t_cfg = t_drop = t_told = -1; t0 = time.time()
    while time.time() - t0 < 40 and (t_drop < 0 or t_told < 0 or cp.poll() is None):     # watch the file + both logs at 20 Hz
        now = time.time()
        if t_cfg < 0 and os.stat(CFG).st_mtime_ns != m0: t_cfg = now
        if t_drop < 0 and "revoked — dropping" in srv()[s1:]: t_drop = now
        if t_told < 0 and "the server said no: invite revoked" in rd("rv1.log"): t_told = now
        time.sleep(0.05)
    out = cp.communicate()[0]; lag = t_drop - t_cfg if t_cfg > 0 and t_drop > 0 else -1
    print("R server.cfg written → server dropped the session %.2f s later; client told %.2f s after the write" % (lag, t_told - t_cfg if t_told > 0 else -1))
    R["R1 --revoke-invite marks it revoked (1 invite)"] = "1 invite(s) revoked" in out
    R["R2 the running server drops the live session within 1.5 s of the revoke (server.cfg write)"] = 0 <= lag <= 1.5
    R["R3 …and the client is told 'invite revoked'"] = t_told > 0
    time.sleep(8)
    R["R4 …and stays out (no rejoin in 8 s)"] = not re.search(r"welcome \d+ = Revtest", srv()[s1:])
finally:
    for p_ in procs: p_.kill()
    shutil.copy(CFG + ".revoke_bak", CFG); os.remove(CFG + ".revoke_bak"); shutil.rmtree(UD + "/invites/revtest", ignore_errors=True)
for k, v in R.items(): print(("PASS " if v else "FAIL ") + k)

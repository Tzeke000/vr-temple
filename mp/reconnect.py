# (client-1031, Zeke 10-31 "timeouts + reconnect with state resync, safe fallback when the server drops") SERVER DROP.
# Local server + me (7795) + Tester (7796) (vr.sh mp up). The server is FROZEN (SIGSTOP: a hung server / a dead link — not
# one packet back; a plain SIGKILL on localhost is no test: the OS answers "port unreachable" and ENet drops at once), then
# killed and started again on the same port + data dir:
#   D1 the Tester notices the silent server within 9 s (ENet's default per-peer timeout is up to 30 s; client sets 3–8 s)
#   D2 …and stays in its own copy of the world (offline, standing on the temple floor — not falling into the void)
#   R1 both clients rejoin by themselves within 30 s of the server being back (backoff with jitter)
#   R2 RESYNC: after the rejoin each sees the other again (the roster + their avatars come back from the server)
#   R3 the drop is shown to the player: the in-world notice (net_notice.gd) said "lost the temple server", then "back online"
import socket, json, time, subprocess, os, signal, re
B = "/tmp/iris_phys/mp"; P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = "/home/iris/.local/bin/godot"
R = {}

def ctl(port, cmd):
    try:
        s = socket.create_connection(("127.0.0.1", port), timeout=5); f = s.makefile()
        s.sendall((json.dumps(cmd) + "\n").encode()); line = f.readline(); s.close()
        return json.loads(line) if line else {}
    except Exception as e:
        return {"err": str(e)}

def st(port): return ctl(port, {"cmd": "state"})
def names(port): return [p.get("name") for p in st(port).get("people", [])]
def rd(f): return open(B + "/" + f, errors="replace").read() if os.path.exists(B + "/" + f) else ""
def wait(fn, secs):
    t0 = time.time()
    while time.time() - t0 < secs:
        if fn(): return time.time() - t0
        time.sleep(0.2)
    return -1

def server_pids():
    out = []
    for pid in os.listdir("/proc"):
        if not pid.isdigit(): continue
        try: cl = open("/proc/%s/cmdline" % pid, "rb").read().replace(b"\0", b" ").decode(errors="replace")
        except Exception: continue
        if "--server" in cl and "--port=7801" in cl and ("godot" in cl or "VRIrisServer" in cl) and not cl.startswith("timeout"): out.append(int(pid))
    return out

srv2 = None
try:
    ok0 = wait(lambda: st(7795).get("online") and st(7796).get("online") and "Iris" in names(7796), 30)
    print("both online, Tester sees Iris:", ok0 >= 0, names(7796))
    t_log0 = len(rd("tester.log"))
    pids = server_pids(); print("freezing server", pids)
    for p in pids: os.kill(p, signal.SIGSTOP)
    t_kill = time.time()
    t_notice = wait(lambda: st(7796).get("online") is False and "disconnected from the server" in rd("tester.log")[t_log0:], 40)
    print("D1 Tester noticed the silent server after %.1f s" % t_notice)
    R["D1 a silent (hung / unreachable) server is noticed within 9 s (ENet's default: up to 30 s)"] = 0 <= t_notice <= 9.0
    for p in pids: os.kill(p, signal.SIGKILL)
    s = st(7796); me = s.get("me", [0, -99, 0])
    R["D2 …and the player stays in the world (offline, on the floor, not the void)"] = s.get("online") is False and me[1] > -1.0 and abs(me[0]) < 200
    print("Tester while offline:", me, "online", s.get("online"))
    time.sleep(3)
    SB = os.environ.get("MP_SERVER_BUILD", "")   # (srvexport-1104) mp/up.sh ran the server from an export ⇒ restart THAT
    srv2 = subprocess.Popen(["./VRIrisServer.x86_64", "--headless", "--", "--server", "--port=7801"] if SB else
                            [G, "--headless", "--path", ".", "--", "--server", "--port=7801"], cwd=SB or P,
                            env=dict(os.environ, XDG_DATA_HOME=B + "/xs"), stdout=open(B + "/srv_reconnect.log", "w"), stderr=subprocess.STDOUT)
    t_up = time.time()
    t_back = wait(lambda: st(7796).get("online") and st(7795).get("online"), 45)
    print("R1 both back online %.1f s after the server restarted (%.1f s after the kill)" % (t_back, time.time() - t_kill))
    R["R1 both clients rejoin by themselves within 30 s of the server being back"] = 0 <= t_back <= 30.0
    t_sync = wait(lambda: "Iris" in names(7796) and "Tester" in names(7795), 20)
    print("R2 roster resynced %.1f s after the rejoin: Tester sees %s, Iris sees %s" % (t_sync, names(7796), names(7795)))
    R["R2 RESYNC: each sees the other again after the rejoin"] = t_sync >= 0
    lg = rd("tester.log")[t_log0:]
    R["R3 the player is TOLD: 'lost the temple server' then 'back online' (in-world notice)"] = \
        "[notice] lost the temple server" in lg and "[notice] back online" in lg
    retries = re.findall(r"retrying in (\d+)s", lg); print("retry waits:", retries)
finally:
    if srv2: srv2.kill()
for k, v in R.items(): print(("PASS " if v else "FAIL ") + k)

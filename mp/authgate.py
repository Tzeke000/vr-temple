# (audit M2, 10-31) THE JOIN HANDSHAKE IS THE ENGINE'S AUTH STEP. Local server + me + Tester (vr.sh mp up). A cycling
# attacker keeps 20 DTLS+ENet connections open that never authenticate (authflood/flood.gd) while a REAL client joins;
# an old-protocol client that skips the auth step fires game RPCs at the server; every one is dropped by the engine.
import subprocess, time, os, re, json, socket
B = "/tmp/iris_phys/mp"; P = os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project"); G = "/home/iris/.local/bin/godot"
H = os.path.dirname(os.path.abspath(__file__))
IV = B + "/xs/godot/app_userdata/VR Iris/invites"
SRV = B + "/srv.log"; R = {}
def srv(): return open(SRV, errors="replace").read()
def env(x): e = dict(os.environ); e["XDG_DATA_HOME"] = B + "/" + x; return e
s0 = len(srv())
# A: 20 never-authenticating connections, cycled for 45 s
flood = subprocess.Popen([G, "--headless", "--path", H + "/authflood", "-s", "flood.gd", "--", "--n=20", "--port=7801", "--hold=45",
                          "--cert=" + P + "/net/temple_server.crt"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
time.sleep(5)
pend = srv()[s0:].count("connecting (authenticating")
print("A flood: %d authenticating peers seen in the first 5 s" % pend)
R["A1 the flood's 20 connections reach the server (>= 20 in auth)"] = pend >= 20
# B: a real client joins DURING the flood
late = subprocess.Popen([G, "--headless", "--path", ".", "--", "--bot", "--join=127.0.0.1:7801", "--code=" + open(IV + "/late/invite.txt").read().strip(),
                         "--ctl-port=7797"], cwd=P, env=env("xl"), stdout=open(B + "/late.log", "w"), stderr=subprocess.STDOUT)
t0 = time.time(); joined = -1
while time.time() - t0 < 35:
    if re.search(r"welcome \d+ = Late ", srv()[s0:]): joined = time.time() - t0; break
    time.sleep(0.5)
print("B real client 'Late' welcomed after %.1f s (during the flood)" % joined)
R["B1 a real client still joins while 20 half-open connections cycle"] = joined > 0
out = flood.communicate(timeout=90)[0]
fl = json.loads([l for l in out.splitlines() if l.startswith("FLOOD ")][0][6:]); print("A flood result", fl)
R["A2 every half-open connection is dropped by the server (none left at the end)"] = fl["connected"] >= 20 and fl["never_dropped"] == 0
R["A3 …within 4 s of connecting (auth timeout 3 s; max held %.2f s)" % fl["held_max"]] = 0 < fl["held_max"] <= 4.0
R["A4 the server logged a SECURITY drop for each (>= connected-ish)"] = srv()[s0:].count("SECURITY drop") >= fl["dropped"] * 0.9
R["A5 no flood connection was ever welcomed (only Late joined)"] = len(re.findall(r"\] welcome \d+ = ", srv()[s0:])) == 1
# C: an old/hostile client that never authenticates fires say_up / request_action / request_kick for 2.5 s
s1 = len(srv())


nap = subprocess.Popen([G, "--headless", "--path", ".", "--", "--nettest=noauth", "--bot", "--join=127.0.0.1:7801", "--ctl-port=7798"], cwd=P, env=env("xn"),
                       stdout=open(B + "/noauth.log", "w"), stderr=subprocess.STDOUT)
t0 = time.time(); sent = 0
while time.time() - t0 < 40:
    m = re.search(r"noauth: sent (\d+) rpcs", open(B + "/noauth.log", errors="replace").read())
    if m: sent = int(m.group(1)); break
    time.sleep(0.5)
time.sleep(2.0)
log = srv()[s1:]; nl = open(B + "/noauth.log", errors="replace").read()
print("C noauth client sent %d RPCs; server: %d auth-step refusals, welcomes %d, drops %d" % (sent, log.count("Continuing."), log.count("] welcome"), log.count("SECURITY drop")))
R["C1 the no-auth client really fired game RPCs at the server (> 10)"] = sent > 10
R["C2 the engine refused them before any handler (packets from a pending peer logged as dropped)"] = log.count("Continuing.") >= 1
R["C3 …so it was never welcomed and was dropped at the auth timeout"] = "] welcome" not in log and "SECURITY drop" in log
# its say_up never reached anyone: the Tester never saw a NOAUTH-PROBE bubble, and nobody new is on the roster
t = socket.create_connection(("127.0.0.1", 7796), timeout=8); f = t.makefile()
t.sendall(b'{"cmd":"state"}\n'); st = json.loads(f.readline())
names = [p["name"] for p in st.get("people", [])]
print("   Tester sees", names)
R["C4 nobody unauthenticated is on the roster (Tester sees only Iris + Late)"] = sorted(names) == ["Iris", "Late"]
R["C5 none of its chat got out (no NOAUTH-PROBE anywhere in the clients' logs)"] = all("NOAUTH-PROBE" not in open(B + "/" + x, errors="replace").read() for x in ["me.log", "tester.log", "late.log"])
for p_ in (late, nap): p_.kill()
for k, v in R.items(): print(("PASS " if v else "FAIL ") + k)

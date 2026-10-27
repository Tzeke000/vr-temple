# REAL-SHAPE COLLIDER AUDIT (10-26: the headphones were spawned 8 cm INTO the DJ table — fine for the old stand-in collider,
# stuck solid with the real one, so nobody could pick them up). Every prop at boot + after settling: is any of its collider
# deeper than 1 cm inside the world (tables, floors, walls)?
import socket, json, time
s = socket.create_connection(("127.0.0.1", 7795), timeout=15); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
time.sleep(1.0); a = c({"cmd": "embedded"})["embedded"]; time.sleep(6.0); b = c({"cmd": "embedded"})["embedded"]
print("at boot:", json.dumps(a)); print("after 6 s:", json.dumps(b))
# jointed parts that sit in their mounts by design (their own suites prove they move right: relics P*/lever, dummy D*)
JOINTED = {"relic_lever_arm", "train_dummy_post"}
b = {k: v for k, v in b.items() if k not in JOINTED}
print("RESULTS")
print("PASS" if not b else "FAIL", "E1 after settling, no prop's collider is > 1 cm inside the world (%d are: %s)" % (len(b), ", ".join(sorted(b))[:400]))

# vr.sh: no-bot
# PUDDLE LAG PROBE (10-31, Zeke 10-28/29: "pouring into a puddle lags the WHOLE game", "a FULL glass thrown + broken = SO MUCH
# lag"). Frame time + per-system cost (perf_probe.gd via the bot's "perfprobe") for:
#   idle · A1 the START of a pour onto the floor · A2 a sustained pour · A3 pouring INTO the puddle it made ·
#   B1..B3 a full glass thrown upside-down at the floor (pours in flight, shatters) · C leftovers 20 s / 70 s after
# Runs its OWN game (rendering on a private Xvfb :79, ctl :7897 — never the regress ports):
#   python3 puddlelag.py [PROJECT] [--headless] [--out FILE.json]
# Prints one row per window: frame ms p50/p95/p99/max, frames > 11.1 ms (90 Hz budget), the worst frame's systems.
import socket, json, time, sys, os, subprocess
ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
P = ARGS[0] if ARGS else os.environ.get("VR_PROJECT", "/data/projects/vr_iris/project")
HEADLESS = "--headless" in sys.argv
OUT = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else "/tmp/plag/last.json"
PORT = 7897
os.makedirs("/tmp/plag/data", exist_ok=True)

def kill():
    for pid in subprocess.run(["pgrep", "-x", "godot"], capture_output=True, text=True).stdout.split():
        try:
            if ("ctl-port=%d" % PORT) in open("/proc/%s/cmdline" % pid).read().replace("\0", " "): os.kill(int(pid), 15)
        except Exception: pass
kill(); time.sleep(0.5)
if not HEADLESS and subprocess.run(["pgrep", "-f", "Xvfb :79"], capture_output=True).returncode != 0:
    subprocess.Popen(["Xvfb", ":79", "-screen", "0", "1280x720x24", "-nolisten", "tcp"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); time.sleep(1)
R = ["--headless"] if HEADLESS else ["--rendering-driver", "vulkan", "--disable-vsync", "--resolution", "1280x720"]
env = dict(os.environ, DISPLAY=":79", XDG_DATA_HOME="/tmp/plag/data", IRIS_HEARD_PATH="/tmp/plag/heard.jsonl")
log = open("/tmp/plag/boot.log", "w")
subprocess.Popen(["timeout", "600", os.path.expanduser("~/.local/bin/godot")] + R + ["--path", P, "--", "--bot", "--ctl-port=%d" % PORT],
                 cwd=P, env=env, stdout=log, stderr=subprocess.STDOUT)
for i in range(90):
    time.sleep(1)
    if "listening on 127.0.0.1:%d" % PORT in open("/tmp/plag/boot.log").read(): break
else:
    print("BOT FAILED"); print(open("/tmp/plag/boot.log").read()[-2000:]); sys.exit(1)
time.sleep(3)
s = socket.create_connection(("127.0.0.1", PORT), timeout=60); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def liq(i): return [x for x in c({"cmd": "liquids"})["liquids"] if x["id"] == i][0]
RES = {}
def window(name, secs, act=None):
    c({"cmd": "perfprobe", "on": True})
    if act: act()
    time.sleep(secs)
    r = c({"cmd": "perfprobe", "on": False})["probe"]
    RES[name] = r
    w = r["worst"]; ws = {k: round(v / 1000.0, 2) for k, v in sorted(w.get("sys", {}).items(), key=lambda kv: -kv[1])[:5]}
    print("%-22s frames %4d  p50 %6.2f  p95 %6.2f  p99 %6.2f  max %7.2f ms  >11.1: %3d  >13.9: %3d  peak bodies %3d puddles %2d  ticks/frame ≤%d" % (
        name, r["frames"], r["p50"], r["p95"], r["p99"], r["max"], r["over_11ms"], r["over_14ms"], r["peak"]["bodies"], r["peak"]["puddles"], r["peak"]["ticks_per_frame"]))
    print("%-22s worst frame %.2f ms (render cpu %.2f gpu %.2f): %s  n %s" % ("", w.get("ms", 0), w.get("rcpu", 0), w.get("rgpu", 0), ws, w.get("n", {})))
    print("%-22s systems (total / max per frame ms): %s" % ("", {k: (v["total_ms"], v["max_ms"]) for k, v in r["sys"].items()}))
    print("%-22s counts: %s" % ("", {k: v["total"] for k, v in r["n"].items()}))
    return r

FLOOR = [-8.1, 0.0, 12.0]
c({"cmd": "omniscient", "on": True})
c({"cmd": "camset", "at": [-6.9, 1.7, 13.6], "look": FLOOR})
c({"cmd": "warp", "to": [-8.9, 1.5, 11.6]}); time.sleep(2.0)
c({"cmd": "puddles_clear"})
window("idle", 3.0)
# ── A: pour from the pitcher onto the floor ──
c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 1.8, "color": "#8cc7f280"})
c({"cmd": "grab", "side": "R", "prop": "water_pitcher"}); time.sleep(2.5)
c({"cmd": "hand", "side": "R", "to": [-8.5, 1.0, 11.9]}); time.sleep(1.5)
window("A1 pour start (1 s)", 1.0, lambda: c({"cmd": "tilt", "side": "R", "deg": 75, "toward": [-7.8, 0, 12.3]}))
window("A2 pour sustained", 3.0)
print("   puddles after A2:", len(c({"cmd": "puddles"})["puddles"]), "pitcher litres", liq("water_pitcher")["litres"])
c({"cmd": "tilt", "side": "R", "deg": 0}); time.sleep(1.0)
c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 1.8})
window("A3 pour into puddle", 3.0, lambda: c({"cmd": "tilt", "side": "R", "deg": 75, "toward": [-7.8, 0, 12.3]}))
c({"cmd": "tilt", "side": "R", "deg": 0}); time.sleep(0.5)
c({"cmd": "liquid_set", "id": "water_pitcher", "litres": 0.0})
c({"cmd": "release", "side": "R"}); time.sleep(0.5)
c({"cmd": "place", "prop": "water_pitcher", "at": [-9.376, 0.872, 11.184]}); time.sleep(0.5)
print("   puddles after A3:", len(c({"cmd": "puddles"})["puddles"]))
# ── B: a FULL glass thrown upside-down at the floor (pours in flight, shatters on landing) ──
c({"cmd": "puddles_clear"}); time.sleep(0.5)
for k, g in enumerate(["water_glass_0", "water_glass_1", "water_juice"]):
    cap = liq(g)["cap"]
    c({"cmd": "liquid_set", "id": g, "litres": cap * 0.97, "color": "#8cc7f280"})
    at = [FLOOR[0] - 0.25 * k, 1.3, FLOOR[2] + 0.3 * k]
    window("B%d full glass thrown" % (k + 1), 2.5, lambda: c({"cmd": "place", "prop": g, "at": at, "rot": [160, 0, 0], "v": [0.6, -5.5, 0.0]}))
    r = c({"cmd": "impacts"}); print("   broke:", g in r["broken"], "breaks", r["breaks"])
# ── C: what's left over ──
time.sleep(15.0)
window("C leftovers +20 s", 2.0)
st = c({"cmd": "perf"}); print("   perf:", {k: st[k] for k in ("active_bodies", "objects", "awake", "props")}, "puddles", len(c({"cmd": "puddles"})["puddles"]))
time.sleep(48.0)
window("C leftovers +70 s", 2.0)
st = c({"cmd": "perf"}); print("   perf:", {k: st[k] for k in ("active_bodies", "objects", "awake", "props")}, "puddles", len(c({"cmd": "puddles"})["puddles"]))
json.dump({"project": P, "headless": HEADLESS, "res": RES}, open(OUT, "w"), indent=1)
print("→", OUT)
kill()

"""xrlib.py — helpers for XR suites: bring up the simulated headset + game, read the game's probe, send commands.

    from xrlib import XR
    xr = XR(ctrl="touch", no_palm=True)     # Monado + game in VR (xr_up.sh); xr.r = Remote (controllers/head)
    s = xr.wait(lambda s: s["left"]["aim"], 60)
    with xr.r.edit(): xr.r.ctrl[0].stick = [0, 1]
    ...
    xr.close()
"""
import json
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from remote import Remote, quat_axis_angle, quat_mul  # noqa: E402

RESULTS = []
# (10-30) Quest Touch's AIM pose relative to its GRIP pose (XR Tools' measured table: grip rotation −60°, palm = aim +
# (∓0.02, −0.05, +0.10) m) — pass XR(aim_ofs=TOUCH_AIM) to simulate real controllers, where aim ≠ grip
TOUCH_AIM = "0.02,0.05,-0.10,-60"


def check(name, ok, detail=""):
    RESULTS.append((name, ok))
    print(("PASS " if ok else "FAIL ") + name + ("  — " + detail if detail else ""), flush=True)
    return ok


class XR:
    def __init__(self, ctrl="touch", no_palm=True, secs=300, probe=None, args="", boot_timeout=120, before_boot=None, aim_ofs=""):
        self.probe = probe or os.path.join(HERE, "run", "probe_%s.jsonl" % ctrl)
        env = dict(os.environ, XR_CTRL=ctrl, XR_NO_PALM="1" if no_palm else "0", XR_SECS=str(secs), XR_PROBE=self.probe,
                   XR_ARGS=args, XR_AIM_OFS=aim_ofs or os.environ.get("XR_AIM_OFS", ""))
        out = subprocess.run(["bash", os.path.join(HERE, "xr_up.sh")], env=env, capture_output=True, text=True)
        print(out.stdout.strip(), flush=True)
        if out.returncode != 0:
            print(out.stderr)
            raise SystemExit("xr_up failed")
        self.r = Remote()
        if before_boot: before_boot(self.r)          # (bug pass 7) controller state set BEFORE the game's first frame (e.g. one asleep)
        self._ofs = 0
        self.last = None
        self.marks = []
        self.events = []
        self.trace = None          # (bug pass 5) a list ⇒ poll() appends EVERY state line (not just the last) — see xr_mech jump
        t0 = time.time()
        while time.time() - t0 < boot_timeout:
            if self.poll():
                break
            time.sleep(0.5)
        if self.last is None:
            os.system("grep -n 'SCRIPT ERROR' -A3 %s/run/game.log | head -20" % HERE)
            raise SystemExit("game never produced a probe state line (see harness/xr/run/game.log)")
        # (night-1103) client-load-1102 builds the world UNDER THE LOADING COVER after the rig is up (~25 s in the sim): the
        # probe's state lines start before the world exists, so suites placed props / poked menus into a half-built world
        # (the integration regress: xr/body/mech/menu/web 22 fails). Wait for "[load] cover off" whenever the cover came up.
        self.load_wait_s = self.wait_world(boot_timeout)

    def wait_world(self, timeout=120):
        log = os.path.join(HERE, "run", "game.log"); t0 = time.time()
        while time.time() - t0 < timeout:
            try:
                txt = open(log, errors="replace").read()
            except OSError:
                txt = ""
            if "[load] loading screen up" not in txt and "[launch]" in txt:
                return 0.0                                   # no cover on this build (sync path): the world is up
            if "[load] cover off" in txt:
                self.poll(); return round(time.time() - t0, 1)
            self.poll(); time.sleep(0.25)
        raise SystemExit("the world never finished loading under the cover (no '[load] cover off' in harness/xr/run/game.log)")

    def poll(self):
        """read new probe lines; returns True if a state line arrived"""
        if not os.path.exists(self.probe):
            return False
        got = False
        with open(self.probe) as f:
            f.seek(self._ofs)
            data = f.read()
        nl = data.rfind("\n")
        if nl < 0:
            return False
        self._ofs += nl + 1
        for ln in data[:nl].split("\n"):
            try:
                d = json.loads(ln)
            except ValueError:
                continue
            if d.get("ev") == "state":
                self.last = d
                got = True
                if self.trace is not None: self.trace.append(d)
            elif d.get("ev") == "mark":
                self.marks.append(d)
            elif d.get("ev") == "input":
                self.events.append(d)
        return got

    def wait(self, pred, timeout=30.0, what=""):
        t0 = time.time()
        while time.time() - t0 < timeout:
            self.poll()
            if self.last is not None:
                try:
                    if pred(self.last):
                        return self.last
                except (KeyError, TypeError, IndexError):
                    pass
            time.sleep(0.05)
        return None

    def fresh(self, secs=0.4):
        """the first state line written at least `secs` from now (inputs had time to land)"""
        time.sleep(secs)
        self.poll()
        t = self.last["t"] if self.last else 0
        return self.wait(lambda s: s["t"] > t, 5)

    def cmd(self, **kw):
        with open(self.probe + ".cmd", "a") as f:
            f.write(json.dumps(kw) + "\n")

    def close(self):
        try:
            self.r.close()
        except Exception:
            pass
        subprocess.run(["bash", os.path.join(HERE, "xr_down.sh")])


def summary():
    p = sum(1 for _, ok in RESULTS if ok)
    print("%d pass, %d fail" % (p, len(RESULTS) - p))
    return len(RESULTS) - p

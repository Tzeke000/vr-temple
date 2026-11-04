#!/usr/bin/env python3
"""xr_setup.py — the FIRST-LAUNCH SETUP WIZARD in VR (friends-1103) against a simulated headset (Monado), a fresh player.

    python3 xr_setup.py [touch_steamvr|index]      (vr.sh xr setup)

Every press is the right controller's LASER + TRIGGER on the real panel (XR Tools pointer events), like a friend's first start.
Z1  the panel opens BY ITSELF after the loading cover, ~1 m in front of the head, facing it, wizard on Welcome
Z2  Back is off on Welcome; laser "Let's go" → Your name
Z3  Next is refused with no name (still on Your name)
Z4  laser the name field → the VR keyboard; type V,e,e (shift for the V) + Enter → field "Vee", keyboard gone, Next allowed
Z5  Next → Your avatar; laser "Anna" → profile avatar = anna (and what others see)
Z6  Next → Your height: "Measure my height" with the head at 1.70 m → height_m = 1.70/0.935 ≈ 1.82
Z7  Next → Comfort: laser "Smooth" → turning smooth (then Snap back)
Z8  Next → Controls (the Touch sheet: shown, no scroll needed to reach Next) → All set: laser Finish → panel closes,
    setup done (never again), the right stick turns again
Z9  Settings ▸ You ▸ "Run setup again" → wizard on Welcome; Skip setup → closes, tabs back next time
Z10 the Back button + Next stay in the same place on every page (laser targets measured in the world)
All assertions read the GAME's state (xr_probe.gd).
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402
from xr_menu import to_stage, quat_look  # noqa: E402

CFG = {"touch_steamvr": dict(ctrl="touch", no_palm=True), "index": dict(ctrl="index", no_palm=False)}


def run(name, cfg):
    print("=== %s" % name, flush=True)
    os.environ["IRIS_SETUP"] = "1"; os.environ["XR_SETUP_FRESH"] = "1"
    xr = XR(ctrl=cfg["ctrl"], no_palm=cfg["no_palm"], secs=420)
    R = xr.r
    s = xr.wait(lambda s: s["setup"]["on"] and s["menu"], 30)
    if not check(name + " Z1 the wizard opens by itself after the loading cover", s is not None and s["setup"]["step"] == "welcome",
                 "setup=%s menu=%s" % (xr.last.get("setup"), xr.last.get("menu"))):
        xr.close(); return

    def ui(**kw):
        n = len(xr.marks); xr.cmd(cmd="menu_ui", **kw)
        t0 = time.time()
        while time.time() - t0 < 5:
            xr.poll()
            mm = [m for m in xr.marks[n:] if m.get("name") == "menu_ui"]
            if mm: return mm[0]
            time.sleep(0.05)
        return {}

    def get(sec, key):
        n = len(xr.marks); xr.cmd(cmd="get", section=sec, key=key)
        t0 = time.time()
        while time.time() - t0 < 4:
            xr.poll()
            mm = [m for m in xr.marks[n:] if m.get("name") == "get"]
            if mm: return mm[0].get("value")
            time.sleep(0.05)
        return None

    def aim(T, n, dist=0.45):
        with R.edit():
            R.ctrl[1].rot = quat_look(to_stage([-x for x in n], xr.last["yaw"]))
        err = 9.0
        for _ in range(8):
            st = xr.fresh(0.25)
            lz = st["laser"]
            if lz.get("at") and lz["target"]:
                e = [T[k] - lz["at"][k] for k in range(3)]
            else:
                e = [T[k] + n[k] * dist - st["right"]["aim_pos"][k] for k in range(3)]
            err = math.sqrt(sum(x * x for x in e)) if lz.get("at") else 9.0
            if err < 0.003: break
            d = to_stage(e, st["yaw"])
            with R.edit():
                R.ctrl[1].pos = [R.ctrl[1].pos[k] + d[k] for k in range(3)]
        return err

    def trig(on):
        with R.edit():
            R.ctrl[1].trigger = 1.0 if on else 0.0; R.ctrl[1].b["trigger_touch"] = on; R.ctrl[1].b["trigger_click"] = on

    def click(T, n, hold=0.25):
        e = aim(T, n)
        trig(True); time.sleep(hold); trig(False); time.sleep(0.2)
        return e

    places = {}

    def press(widget, want_step=None, timeout=3.0):
        """laser + trigger on a wizard widget by name; → the state once the page is `want_step` (or after a moment)"""
        u = ui(names=[widget, "wiz_back", "wiz_next"])
        c = u.get("ctl", {}).get(widget)
        if not c or not c["vis"]:
            print("  (no visible %s: %s)" % (widget, str(u)[:200])); return None
        st0 = xr.last["setup"]["step"]
        if "wiz_back" in u.get("ctl", {}): places.setdefault(st0, (u["ctl"]["wiz_back"]["at"], u["ctl"]["wiz_next"]["at"]))   # (the first pass: Z9 re-opens it elsewhere)
        click(c["at"], u["n"])
        if want_step is None: return xr.fresh(0.4)
        return xr.wait(lambda s: s["setup"]["step"] == want_step or (want_step == "" and not s["setup"]["on"]), timeout)

    # Z1b where the panel is: ~1 m ahead of the head, facing it
    u0 = ui(names=["wiz_title"])
    head = xr.last["head"]; at = u0["ctl"]["wiz_title"]["at"]; nrm = u0["n"]
    dist = math.sqrt(sum((at[k] - head[k]) ** 2 for k in range(3)))
    to_head = [head[k] - at[k] for k in range(3)]
    facing = sum(to_head[k] * nrm[k] for k in range(3)) / max(1e-6, dist)
    check(name + " Z1b the panel is in front of my head (0.7–1.3 m) and faces me", 0.7 < dist < 1.3 and facing > 0.85, "dist %.2f m, facing %.2f" % (dist, facing))

    st = xr.last["setup"]
    check(name + " Z2 Back is off on Welcome", st["step"] == "welcome")
    s = press("wiz_next", "name")
    check(name + " Z2b laser 'Let's go' → Your name", s is not None, str(xr.last["setup"]))
    s = press("wiz_next")
    check(name + " Z3 Next refused with no name (still on Your name, Next off)", xr.last["setup"]["step"] == "name" and xr.last["setup"]["next_off"] is True, str(xr.last["setup"]))

    # Z4 the keyboard
    u = ui(names=["wiz_name"])
    click(u["ctl"]["wiz_name"]["at"], u["n"]); time.sleep(0.5)
    k1 = ui(names=["wiz_name"])
    kb = k1.get("kb", {})
    ok = check(name + " Z4 the name field brings up the VR keyboard", kb.get("shown") is True and k1.get("focus") == "wiz_name",
               "kb shown=%s focus=%r" % (kb.get("shown"), k1.get("focus")))
    if ok:
        def key(k):
            kbn = ui(names=[]).get("kb", {})
            kk = kbn["keys"].get(k) or kbn["keys"][k.upper()]      # (after Shift the letter keys are the capitals)
            click(kk["at"], kbn["n"]); time.sleep(0.15)
        for k in ["Shift", "v", "e", "e"]:
            key(k)
        typed = ui(names=["wiz_name"])["ctl"]["wiz_name"]["text"]
        key("Enter"); time.sleep(0.4)
        k2 = ui(names=["wiz_name"])
        s = xr.fresh(0.3)
        check(name + " Z4b typed 'Vee' on it; Enter closes it; Next allowed", typed == "Vee" and k2.get("kb", {}).get("shown") is False and s["setup"]["next_off"] is False,
              "typed %r kb shown=%s next_off=%s" % (typed, k2.get("kb", {}).get("shown"), s["setup"]["next_off"]))
    s = press("wiz_next", "avatar")
    check(name + " Z5 Next → Your avatar, name saved", s is not None and get("profile", "name") == "Vee", "name=%r" % get("profile", "name"))
    press("wiz_av_anna")
    check(name + " Z5b laser 'Anna' → I wear anna, others see anna", get("profile", "avatar") == "anna" and get("profile", "avatar_public") == "anna",
          "%s / %s" % (get("profile", "avatar"), get("profile", "avatar_public")))
    s = press("wiz_next", "body")
    with R.edit():
        R.head_pos = [R.head_pos[0], 1.70, R.head_pos[2]]
    time.sleep(0.6)
    press("wiz_measure"); time.sleep(0.5)
    h = get("profile", "height_m")
    check(name + " Z6 Your height: Measure with my eyes at 1.70 m → 1.82 m", s is not None and h is not None and abs(float(h) - 1.70 / 0.935) < 0.02, "height_m=%s" % h)
    with R.edit():
        R.head_pos = [R.head_pos[0], 1.62, R.head_pos[2]]
    s = press("wiz_next", "comfort")
    press("wiz_turn_smooth")
    tm = get("comfort", "turn_mode")
    press("wiz_turn_snap")
    check(name + " Z7 Comfort: laser 'Smooth' → smooth turning (then Snap back)", s is not None and tm == "smooth" and get("comfort", "turn_mode") == "snap", "turn %s → %s" % (tm, get("comfort", "turn_mode")))
    s = press("wiz_next", "controls")
    uc = ui(names=["wiz_controls", "wiz_next"])
    cc = uc.get("ctl", {})
    check(name + " Z8 Controls: the sheet is shown and Next is reachable", s is not None and cc.get("wiz_controls", {}).get("vis") and cc.get("wiz_next", {}).get("vis"), str(cc)[:200])
    # Z11 (perf-1104, Zeke 11-04) THE SHARING PAGE: Yes pre-picked on the first ask; laser No → off, laser Yes → on; Next keeps No
    s = press("wiz_next", "share")
    u = ui(names=["wiz_share_false", "wiz_share_true", "wiz_next"])
    c = u.get("ctl", {})
    check(name + " Z11 Sharing page in VR: 'Yes, share' + 'No thanks' shown, sharing ON (pre-picked) on the first ask", s is not None and c.get("wiz_share_false", {}).get("vis")
          and c.get("wiz_share_true", {}).get("vis") and get("privacy", "perf_reports") is True, "%s perf_reports=%r" % (str(c)[:160], get("privacy", "perf_reports")))
    press("wiz_share_false")
    press("wiz_share_true")
    on = get("privacy", "perf_reports")
    press("wiz_share_false")
    check(name + " Z11b laser 'Yes, share' → on, 'No thanks' → off again", on is True and get("privacy", "perf_reports") is False, "yes→%r no→%r" % (on, get("privacy", "perf_reports")))
    s = press("wiz_next", "done")
    s2 = press("wiz_next", "")
    s3 = xr.fresh(0.5)
    check(name + " Z8b All set → Finish: the panel closes, setup done", s is not None and s2 is not None and s3["menu"] is False and s3["setup"]["done"] is True and s3["setup"]["due"] is False,
          str(s3["setup"]) + " menu=%s" % s3["menu"])
    with R.edit():
        R.ctrl[1].stick = [0.9, 0.0]
    time.sleep(0.6)
    with R.edit():
        R.ctrl[1].stick = [0.0, 0.0]
    s4 = xr.fresh(0.5)
    check(name + " Z8c the right stick turns me again after the wizard", s4["turn"] is True and abs(s4["yaw"] - s3["yaw"]) > 0.3, "yaw %.2f → %.2f" % (s3["yaw"], s4["yaw"]))

    # Z9 re-run from Settings, then Skip setup
    xr.cmd(cmd="menu", on=True); xr.fresh(0.6)
    u = ui(names=["Tabs"], tab=0)
    aim(u["ctl"]["Tabs"]["at"], u["n"])                                 # it's at the END of the You page: scroll down to it
    with R.edit():
        R.ctrl[1].stick = [0.0, -0.9]
    time.sleep(1.5)
    with R.edit():
        R.ctrl[1].stick = [0.0, 0.0]
    u = ui(names=["RunSetup"])
    rsu = u.get("ctl", {}).get("RunSetup", {}); vw = u.get("view", [0, 0])
    if check(name + " Z9 Settings ▸ You ends with 'Run setup again' (scrolled into view)", rsu.get("vis") is True and vw[0] < rsu.get("y", -1) < vw[1], str(u)[:200]):
        click(u["ctl"]["RunSetup"]["at"], u["n"])
        s = xr.wait(lambda s: s["setup"]["on"] and s["setup"]["step"] == "welcome", 3)
        check(name + " Z9b … opens the wizard on Welcome", s is not None, str(xr.last["setup"]))
        s = press("wiz_skip_all", "")
        s5 = xr.fresh(0.4)
        check(name + " Z9c Skip setup closes it (still done)", s is not None and s5["menu"] is False and s5["setup"]["done"] is True, str(s5["setup"]))
    xr.cmd(cmd="menu", on=True); xr.fresh(0.6)
    u = ui(names=["Tabs", "RunSetup"], tab=0)
    check(name + " Z9d the menu opens on its tabs again", u.get("ctl", {}).get("Tabs", {}).get("vis") is True and not xr.last["setup"]["on"], str(u)[:160])
    xr.cmd(cmd="menu", on=False)

    # the shared XR settings back to the baseline every other suite expects (name / avatar — xr_up.sh pins the same)
    for sec, k, v in [("profile", "name", "Zeke"), ("profile", "avatar", "anna"), ("profile", "avatar_public", "base_male"), ("comfort", "turn_mode", "snap")]:
        xr.cmd(cmd="set", section=sec, key=k, value=v)
    xr.fresh(0.5)
    pts = {k: v for k, v in places.items()}
    def same(a, b):
        return max(abs(a[i] - b[i]) for i in range(3)) < 0.004
    ref = next(iter(pts.values())) if pts else None
    moved = [k for k, v in pts.items() if not (same(v[0], ref[0]) and same(v[1], ref[1]))] if ref else ["none"]
    check(name + " Z10 Back + Next at the same spot on every page (%d pages measured)" % len(pts), ref is not None and not moved and len(pts) >= 5, "moved on %s: %s" % (moved, {k: [[round(x, 3) for x in v[0]], [round(x, 3) for x in v[1]]] for k, v in pts.items()}))
    xr.close()


if __name__ == "__main__":
    which = sys.argv[1] if len(sys.argv) > 1 else "touch_steamvr"
    for nm in (CFG if which == "all" else [which]):
        run(nm, CFG[nm])
    sys.exit(1 if summary() else 0)

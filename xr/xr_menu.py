#!/usr/bin/env python3
"""xr_menu.py — the VR MENUS (Zeke 10-26: "couldn't open settings in VR") against a simulated headset (Monado).

    python3 xr_menu.py [touch_steamvr|touch_plus]   (default touch_steamvr = his Quest 3 over SteamVR)

M1 hold left X 3 s opens the full settings panel (not before ~2.9 s); hold again closes it
M2 a short X tap does NOT open it
M3 palm-down left hand: nothing · turn the inside of the wrist to the face: ONLY the flat MENU square (no panel, 10-29)
M8 LASER the square (right hand aimed at it, trigger) → the panel opens; laser a panel button (Web) → power = web
M4 poke "Flight" with the right fingertip → power = flight; poke "No power" → back to none
M5 poke "Menu" → full settings panel opens (and the wrist panel hides)
All assertions read the GAME's state (xr_probe.gd), not the simulator's.
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary, quat_axis_angle  # noqa: E402
from remote import quat_mul  # noqa: E402

CFG = {"touch_steamvr": dict(ctrl="touch", no_palm=True), "touch_plus": dict(ctrl="touch_plus", no_palm=False)}


def to_stage(v, yaw):
    """world-space delta -> stage-space delta (undo the rig's yaw about Y)"""
    c, s = math.cos(-yaw), math.sin(-yaw)
    return [c * v[0] + s * v[2], v[1], -s * v[0] + c * v[2]]


def norm(v):
    l = math.sqrt(sum(x * x for x in v)) or 1.0
    return [x / l for x in v]


def quat_look(d):
    """rotation taking (0,0,-1) to d (stage space), no roll"""
    d = norm(d)
    yaw = math.atan2(-d[0], -d[2]); pitch = math.asin(max(-1.0, min(1.0, d[1])))
    qy = (0.0, math.sin(yaw / 2), 0.0, math.cos(yaw / 2))
    qp = (math.sin(pitch / 2), 0.0, 0.0, math.cos(pitch / 2))
    return quat_mul(qy, qp)


def run(name, cfg):
    print("=== %s" % name, flush=True)
    xr = XR(ctrl=cfg["ctrl"], no_palm=cfg["no_palm"], secs=160)
    R = xr.r
    xr.cmd(cmd="set", section="powers", key="power", value="")
    s = xr.wait(lambda s: s["left"]["aim"] and s["right"]["aim"] and s["t"] > 4.0, 60)
    if not check(name + " M0 controllers tracked", s is not None):
        xr.close(); return

    # M6 the comfort vignette is drawn for MY eyes (in the headset camera's cull mask) and never in mirrors (not VIS_SELF 2)
    vl, cc = s["vignette_layers"], s["cam_cull"]
    check(name + " M6 vignette: seen by my eyes, not by mirrors", (vl & cc) != 0 and (vl & 2) == 0, "layers=%d cull=%d" % (vl, cc))

    # M7 TRIPLE-TAP right B = microphone on/off (Zeke 10-26; no power active), twice = back on; two taps alone do nothing
    def tap_b(n):
        for _ in range(n):
            with R.edit():
                R.ctrl[1].b["b_click"] = True
            time.sleep(0.07)
            with R.edit():
                R.ctrl[1].b["b_click"] = False
            time.sleep(0.09)
    m0 = xr.fresh(0.3)["mic_on"]
    tap_b(2); m2 = xr.fresh(1.2)["mic_on"]
    tap_b(3); m3 = xr.fresh(0.8)["mic_on"]
    tap_b(3); m4 = xr.fresh(0.8)["mic_on"]
    check(name + " M7 triple-tap B toggles the mic (2 taps don't)", m0 is True and m2 is True and m3 is False and m4 is True,
          "start %s, after 2 taps %s, 3 taps %s, 3 more %s" % (m0, m2, m3, m4))

    # M1 hold X 3 s
    with R.edit():
        R.ctrl[0].b["a_click"] = True
    early = xr.fresh(2.4)["menu"]
    opened = xr.wait(lambda s: s["menu"] is True, 3.0)
    with R.edit():
        R.ctrl[0].b["a_click"] = False
    check(name + " M1 hold left X opens the menu at ~3 s", early is False and opened is not None, "at 2.4 s menu=%s" % early)
    xr.fresh(0.3)
    with R.edit():
        R.ctrl[0].b["a_click"] = True
    closed = xr.wait(lambda s: s["menu"] is False, 4.5)
    with R.edit():
        R.ctrl[0].b["a_click"] = False
    check(name + " M1 hold X again closes it", closed is not None)

    # M2 tap
    xr.fresh(0.3)
    with R.edit():
        R.ctrl[0].b["a_click"] = True
    time.sleep(0.15)
    with R.edit():
        R.ctrl[0].b["a_click"] = False
    check(name + " M2 a short X tap leaves the menu shut", xr.fresh(0.8)["menu"] is False)

    # M3 palm down = hidden; turn the inside of the left wrist to the face = shown
    with R.edit():
        R.ctrl[0].pos = [-0.12, 1.25, -0.32]
        R.ctrl[0].rot = quat_axis_angle((0, 0, 1), -90)        # +X (palm) points DOWN
    hid = xr.fresh(0.8)["wrist"].get("shown")
    with R.edit():
        R.ctrl[0].rot = quat_axis_angle((0, 1, 0), -90)        # +X (palm) points back at the head
    sh = xr.wait(lambda s: s["wrist"].get("shown") is True, 3.0)
    check(name + " M3 wrist panel: hidden palm-down, shown when turned to the face", hid is False and sh is not None,
          "palm-down shown=%s" % hid)
    if sh is None:
        xr.close(); return

    check(name + " M3b only the MENU square shows (the panel stays shut until it's clicked)", sh["wrist"].get("expanded") is False and "square" in sh["wrist"]["buttons"],
          "expanded=%s" % sh["wrist"].get("expanded"))

    def laser(bid, nkey="normal", dist=0.32):
        """aim the right controller's laser at a wrist button from `dist` in front of it, pull + release the trigger"""
        for _ in range(4):
            st = xr.fresh(0.35)
            w = st["wrist"]; n = w[nkey]
            tgt = [w["buttons"][bid][k] + n[k] * dist for k in range(3)]
            d = to_stage([tgt[k] - w["tip"][k] for k in range(3)], st["yaw"])
            with R.edit():
                R.ctrl[1].pos = [R.ctrl[1].pos[k] + d[k] for k in range(3)]
                R.ctrl[1].rot = quat_look(to_stage([-x for x in n], st["yaw"]))
        on = xr.wait(lambda s: s["laser"]["target"] != "", 2.0) or xr.last
        tgtname = on["laser"]["target"]
        with R.edit():
            R.ctrl[1].trigger = 1.0; R.ctrl[1].b["trigger_touch"] = True; R.ctrl[1].b["trigger_click"] = True
        time.sleep(0.25)
        with R.edit():
            R.ctrl[1].trigger = 0.0; R.ctrl[1].b["trigger_touch"] = False; R.ctrl[1].b["trigger_click"] = False
        return tgtname, xr.fresh(0.5)

    tn, st = laser("square", "square_n")
    ex = xr.wait(lambda s: s["wrist"].get("expanded") is True, 1.5)
    check(name + " M8 laser + trigger on the MENU square opens the panel", ex is not None, "laser target=%r expanded=%s" % (tn, st["wrist"].get("expanded")))
    if ex is not None:
        tn2, st2 = laser("power:web")
        xr.cmd(cmd="get", section="powers", key="power")
        xr.fresh(0.6)
        pw = [m for m in xr.marks if m.get("name") == "get"]
        check(name + " M8b laser + trigger on the panel's Web button → power = web", bool(pw) and pw[-1].get("value") == "web", "target=%r power=%s" % (tn2, pw[-1].get("value") if pw else None))
    with R.edit():
        R.ctrl[1].rot = (0.0, 0.0, 0.0, 1.0)

    def poke(bid, nkey="normal"):
        """bring the right fingertip 4 cm in front of a button, then push 2.5 cm through its face"""
        for _ in range(4):                                       # aim (the collision hand can trail a little)
            st = xr.fresh(0.35)
            w = st["wrist"]
            tgt = [w["buttons"][bid][k] + w[nkey][k] * 0.04 for k in range(3)]
            d = to_stage([tgt[k] - w["tip"][k] for k in range(3)], st["yaw"])
            with R.edit():
                R.ctrl[1].pos = [R.ctrl[1].pos[k] + d[k] for k in range(3)]
        st = xr.fresh(0.3)
        w = st["wrist"]
        rel = [w["tip"][k] - w["buttons"][bid][k] for k in range(3)]
        dep = sum(rel[k] * w[nkey][k] for k in range(3))
        lat = math.sqrt(max(0.0, sum(r * r for r in rel) - dep * dep))
        print("  aim %s: depth %.3f lateral %.3f shown %s" % (bid, dep, lat, w["shown"]), flush=True)
        n = to_stage(w[nkey], st["yaw"])
        for k in range(14):                                      # slow push, ~0.45 m/s
            with R.edit():
                R.ctrl[1].pos = [R.ctrl[1].pos[j] - n[j] * 0.005 for j in range(3)]
            time.sleep(0.011)
        st = xr.fresh(0.25)
        w = st["wrist"]
        rel = [w["tip"][k] - w["buttons"][bid][k] for k in range(3)]
        dep = sum(rel[k] * w[nkey][k] for k in range(3))
        lat = math.sqrt(max(0.0, sum(r * r for r in rel) - dep * dep))
        print("  pushed %s: depth %.3f lateral %.3f shown %s" % (bid, dep, lat, w["shown"]), flush=True)
        with R.edit():                                           # back out
            R.ctrl[1].pos = [R.ctrl[1].pos[j] + n[j] * 0.07 for j in range(3)]
        return xr.fresh(0.5)

    with R.edit():
        R.ctrl[1].rot = quat_axis_angle((0, 1, 0), 60)          # right hand turned in toward the left wrist
    if xr.fresh(0.3)["wrist"].get("expanded") is not True:      # (laser failed above) open it with a poke on the square
        poke("square", "square_n")
    check(name + " M3c the panel is open for the pokes", xr.fresh(0.4)["wrist"].get("expanded") is True)
    st = poke("power:flight")
    xr.cmd(cmd="get", section="powers", key="power")
    st = xr.fresh(0.6)
    pw = [m for m in xr.marks if m.get("name") == "get"]
    check(name + " M4 poke Flight → power = flight", (pw and pw[-1].get("value") == "flight") or st.get("power") == "flight",
          "power=%s tip=%s" % (pw[-1].get("value") if pw else st.get("power"), st["wrist"].get("tip")))
    st = poke("power:")
    xr.cmd(cmd="get", section="powers", key="power")
    xr.fresh(0.6)
    pw = [m for m in xr.marks if m.get("name") == "get"]
    check(name + " M4 poke No power → none", bool(pw) and pw[-1].get("value") == "", "power=%s" % (pw[-1].get("value") if pw else None))

    st = poke("menu")
    m = xr.wait(lambda s: s["menu"] is True, 2.0)
    check(name + " M5 poke Menu opens the full settings panel", m is not None and m["wrist"].get("shown") is False)
    xr.close()


if __name__ == "__main__":
    which = sys.argv[1] if len(sys.argv) > 1 else "touch_steamvr"
    for n in (CFG if which == "all" else [which]):
        run(n, CFG[n])
    sys.exit(1 if summary() else 0)

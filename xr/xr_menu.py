#!/usr/bin/env python3
"""xr_menu.py — the VR MENUS (Zeke 10-26: "couldn't open settings in VR") against a simulated headset (Monado).

    python3 xr_menu.py [touch_steamvr|touch_plus]   (default touch_steamvr = his Quest 3 over SteamVR)

M1 hold left X 3 s opens the full settings panel (not before ~2.9 s); hold again closes it
M2 a short X tap does NOT open it
M3 palm-down left hand: nothing · turn the inside of the wrist to the face: ONLY the flat MENU square (no panel, 10-29)
M8 LASER the square (right hand aimed at it, trigger) → the panel opens; laser a panel button (Web) → power = web
M4 poke "Flight" with the right fingertip → power = flight; poke "No power" → back to none
M5 poke "Menu" → full settings panel opens (and the wrist panel hides)
── the full settings panel by LASER (Zeke 10-29 headset: dropdowns close on trigger release, long menus don't scroll, no keyboard)
M9  one trigger click opens a dropdown, still open 1 s after release (no popup window); a click on a choice picks it (setting
    changes, list closes); a click OUTSIDE an open list closes it and changes nothing
    (M9f: a long open list scrolls under the laser too)
M11 clicking a text field brings up the VR keyboard; the contextual laser shows on it (hides pointing away); keys lasered NEAR THEIR EDGES type exactly those keys; one-shot SHIFT,
    SHIFT+1 = !, double-tap = caps, ?123 symbols, space, caret ‹ ›, BKSP (+ held repeat), Enter = done, X closes
M10 right stick down with the laser on the panel scrolls the page and neither turns nor moves me; trigger-drag scrolls too and
    the checkbox the drag began on is NOT toggled; the Credits text scrolls under the laser; laser off → the stick turns me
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
    xr = XR(ctrl=cfg["ctrl"], no_palm=cfg["no_palm"], secs=480)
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
        # (10-30) 120 ms down / 120 ms up (was 70/90): the sim game runs ~15 fps on a loaded server and a 70 ms press can
        # fall between two OpenXR action syncs — a lost tap (M7 "3 more False"). Still ≤ rig_xr.B_GAP_S (0.4 s) apart.
        for _ in range(n):
            with R.edit():
                R.ctrl[1].b["b_click"] = True
            time.sleep(0.12)
            with R.edit():
                R.ctrl[1].b["b_click"] = False
            time.sleep(0.12)
    m0 = xr.fresh(0.3)["mic_on"]
    tap_b(2); m2 = xr.fresh(1.2)["mic_on"]
    tap_b(3); m3 = xr.fresh(0.8)["mic_on"]
    tap_b(3); m4 = xr.fresh(0.8)["mic_on"]
    check(name + " M7 triple-tap B toggles the mic (2 taps don't)", m0 is True and m2 is True and m3 is False and m4 is True,
          "start %s, after 2 taps %s, 3 taps %s, 3 more %s" % (m0, m2, m3, m4))

    # M1 hold X 3 s
    with R.edit():
        R.ctrl[0].b["a_click"] = True
    # (10-30) the 3 s hold is GAME time (wrist_menu._x_hold sums _process delta); on a loaded server (renders on the V100,
    # ~16 fps) Godot drops frame time and 3 s of game took 4.7 s of wall clock — the old 4.5 s close window then failed
    # M1 and cascaded M2/M3 with nothing wrong in the game. Windows are generous; "not before 2.4 s" still bounds it.
    t_on = time.time()
    early = xr.fresh(2.4)["menu"]
    opened = xr.wait(lambda s: s["menu"] is True, 6.0)
    t_open = time.time() - t_on
    with R.edit():
        R.ctrl[0].b["a_click"] = False
    check(name + " M1 hold left X opens the menu at ~3 s", early is False and opened is not None,
          "at 2.4 s menu=%s, open after %.1f s wall, fps %s" % (early, t_open, (opened or xr.last or {}).get("fps")))
    xr.fresh(0.3)
    with R.edit():
        R.ctrl[0].b["a_click"] = True
    t_on = time.time()
    closed = xr.wait(lambda s: s["menu"] is False, 8.0)
    with R.edit():
        R.ctrl[0].b["a_click"] = False
    check(name + " M1 hold X again closes it", closed is not None,
          "closed after %.1f s wall, fps %s" % (time.time() - t_on, (closed or xr.last or {}).get("fps")))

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
            # (10-30) from the controller's AIM point — the laser's origin. w["tip"] is the wrist menu's POKE point, which is
            # now the visible fingertip (no longer ≈ the aim origin), so aiming from it put the ray beside the square
            d = to_stage([tgt[k] - st["right"]["aim_pos"][k] for k in range(3)], st["yaw"])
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
    panel_checks(xr, name)
    xr.close()


def panel_checks(xr, name):
    """M9–M11: the settings panel driven by the right LASER + trigger (real XR Tools pointer events), stick, keyboard"""
    R = xr.r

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
        """point the right laser at world point T on a panel with normal n (iterate on the game's own laser hit point)"""
        with R.edit():
            R.ctrl[1].rot = quat_look(to_stage([-x for x in n], xr.last["yaw"]))
        err = 9.0
        for _ in range(7):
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
        trig(True); time.sleep(hold); trig(False); time.sleep(0.15)
        return e

    xr.cmd(cmd="menu", on=True)
    xr.fresh(0.6)
    u = ui(names=["dd_profile_units", "Title", "le_profile_name"], tab=0)
    if not check(name + " M9 settings panel up (units dropdown + name field found)", "dd_profile_units" in u.get("ctl", {}) and "le_profile_name" in u.get("ctl", {}), str(u)[:300]):
        return
    nrm = u["n"]
    # ---- M9 the dropdown: click opens + STAYS open; click a choice picks it; click outside closes
    units0 = get("profile", "units")
    e = click(u["ctl"]["dd_profile_units"]["at"], nrm, hold=0.6)         # (a held pull, like his — released after 0.6 s)
    time.sleep(1.0)
    u1 = ui(names=["dd_profile_units"])
    dd = u1["ctl"]["dd_profile_units"]
    check(name + " M9a one laser click opens the dropdown and it is still open 1 s after release", dd["open"] is True and not u1["popups"] and len(dd["items"]) == 2,
          "aim err %.4f open=%s items=%s popups=%s" % (e, dd["open"], [i["text"] for i in dd["items"]], u1["popups"]))
    want = "kg" if units0 == "lb" else "lb"
    it = [i for i in dd["items"] if i["text"] == want]
    if it:
        click(it[0]["at"], nrm)
        time.sleep(0.4)
        u2 = ui(names=["dd_profile_units"])
        check(name + " M9b a click on a choice picks it (setting changes, list closes)", get("profile", "units") == want and u2["ctl"]["dd_profile_units"]["open"] is False,
              "units %s → %s, open=%s" % (units0, get("profile", "units"), u2["ctl"]["dd_profile_units"]["open"]))
    else:
        check(name + " M9b a click on a choice picks it", False, "no '%s' item" % want)
    click(u["ctl"]["dd_profile_units"]["at"], nrm)
    time.sleep(0.4)
    op = ui(names=["dd_profile_units"])["ctl"]["dd_profile_units"]["open"]
    click(u["ctl"]["Title"]["at"], nrm)                                  # outside the list
    time.sleep(0.4)
    u3 = ui(names=["dd_profile_units"])
    check(name + " M9c a click outside the open list closes it and picks nothing", op is True and u3["ctl"]["dd_profile_units"]["open"] is False and get("profile", "units") == want,
          "reopened=%s after-outside open=%s units=%s" % (op, u3["ctl"]["dd_profile_units"]["open"], get("profile", "units")))
    xr.cmd(cmd="set", section="profile", key="units", value=units0)
    # the LONG list (avatars): opening it scrolls the page so the list shows but its own button stays in view; outside closes
    av0 = get("profile", "avatar")
    ua = ui(names=["dd_profile_avatar"])
    click(ua["ctl"]["dd_profile_avatar"]["at"], nrm)
    time.sleep(0.6)
    ub = ui(names=["dd_profile_avatar", "Title"])
    da = ub["ctl"]["dd_profile_avatar"]; vw = ub.get("view", [0, 0])
    shown = [i for i in da["items"] if vw[0] < i["y"] < vw[1]]
    check(name + " M9d the long avatar list opens with its button still in view and most choices showing", da["open"] is True and vw[0] < da["y"] < vw[1] and len(shown) >= 6,
          "open=%s head y %s view %s, %d/%d choices in view, scroll %s" % (da["open"], da["y"], vw, len(shown), len(da["items"]), ub.get("scroll")))
    # a long open LIST scrolls too: laser on one of its choices, stick down → its last choice comes into view
    last = da["items"][-1] if da["items"] else None
    if shown and last:
        aim(shown[len(shown) // 2]["at"], nrm)
        with R.edit():
            R.ctrl[1].stick = [0.0, -0.9]
        time.sleep(0.8)
        with R.edit():
            R.ctrl[1].stick = [0.0, 0.0]
        ud = ui(names=["dd_profile_avatar"])
        dl = ud["ctl"]["dd_profile_avatar"]; vw2 = ud.get("view", [0, 0])
        ly = dl["items"][-1]["y"] if dl["items"] else -1
        check(name + " M9f stick down on an open long list scrolls it: its last choice comes into view (and it stays open)", dl["open"] is True and vw2[0] < ly < vw2[1] and not (vw[0] < last["y"] < vw[1]),
              "last choice %r y %s → %s, view %s, open=%s" % (last["text"], last["y"], ly, vw2, dl["open"]))
    else:
        check(name + " M9f long list scroll", False, "no choices reported")
    click(ub["ctl"]["Title"]["at"], nrm)
    time.sleep(0.4)
    uc = ui(names=["dd_profile_avatar"])
    check(name + " M9e … and a click outside closes it with the avatar unchanged", uc["ctl"]["dd_profile_avatar"]["open"] is False and get("profile", "avatar") == av0,
          "open=%s avatar %s → %s" % (uc["ctl"]["dd_profile_avatar"]["open"], av0, get("profile", "avatar")))
    aim(ui(names=["Tabs"])["ctl"]["Tabs"]["at"], nrm)                   # laser on the page (the stick scrolls what's UNDER it)
    with R.edit():                                                       # back to the top of the page for the keyboard checks
        R.ctrl[1].stick = [0.0, 0.9]
    time.sleep(1.0)
    with R.edit():
        R.ctrl[1].stick = [0.0, 0.0]

    # ---- M11 the VR keyboard (vr_keyboard.gd)
    def field():
        return ui(names=["le_profile_name"])["ctl"]["le_profile_name"]["text"]

    def kbd():
        return ui(names=[]).get("kb", {})

    def key(k, fx=0.0, fy=0.0, kb=None, hold=0.25):
        """laser the key `k` at (fx, fy) of its half-size off its centre (0.42 = 42 % of the way to the neighbour), click"""
        kb = kb or kbd()
        kk = kb["keys"][k]
        T = [kk["at"][i] + kb["ux"][i] * fx * kk["w"] * 0.5 + kb["uy"][i] * fy * kk["h"] * 0.5 for i in range(3)]
        click(T, kb["n"], hold)
        time.sleep(0.15)

    k0 = ui(names=["le_profile_name"], tab=0)
    t0 = k0["ctl"]["le_profile_name"]["text"]
    click(k0["ctl"]["le_profile_name"]["at"], nrm)
    time.sleep(0.5)
    k1 = ui(names=["le_profile_name"])
    kb = k1.get("kb", {})
    need = ["1", "0", "q", "p", "a", "l", "z", ".", "Bksp", "X", "Enter", "Shift", "Sym", "Space", "Left", "Right", "@", ":"]
    ok = check(name + " M11a clicking the name field shows the VR keyboard (field focused; numbers, shift, bksp, space, enter, X…)",
               kb.get("shown") is True and k1["focus"] == "le_profile_name" and all(n in kb.get("keys", {}) for n in need),
               "kb shown=%s focus=%r missing=%s" % (kb.get("shown"), k1["focus"], [n for n in need if n not in kb.get("keys", {})]))
    if ok:
        # the CONTEXTUAL laser (same pointer + rule as the mirror buttons, xr_body L): aimed at the keyboard from ~0.6 m the
        # beam shows and is ON the keyboard; pointed away (at the floor) it's gone
        kk = kb["keys"]["g"]
        aim(kk["at"], kb["n"], dist=0.6)
        sl = xr.fresh(0.3); kl = kbd()
        with R.edit():
            R.ctrl[1].rot = quat_axis_angle((1, 0, 0), -80)
        sa = xr.fresh(0.5)
        check(name + " M11k the laser shows on the open keyboard (contextual, like the mirror buttons) and hides pointing away",
              sl["laser"]["visible"] is True and kl.get("laser_on") is True and sa["laser"]["visible"] is False and sa["laser"]["target"] == "",
              "on kb: visible=%s on_kb=%s dist=%s · away: visible=%s target=%r" % (sl["laser"]["visible"], kl.get("laser_on"), sl["laser"]["dist"], sa["laser"]["visible"], sa["laser"]["target"]))
        # EXACT hit areas: each key lasered 42 % of the way toward a neighbour (incl. p next to X, l next to Enter, 1 under-edge
        # toward q, q's top edge toward 1) must type THAT key
        plan = [("z", 0.84, 0), ("x", -0.84, 0), ("q", 0, -0.84), ("1", 0, 0.84), ("p", 0.84, 0), ("l", 0.84, 0), ("5", 0, 0), ("a", -0.84, 0.84)]
        typed = ""
        for k, fx, fy in plan:
            key(k, fx, fy, kb); typed += k
        txt = field()
        check(name + " M11b EXACT keys: 8 keys lasered near their edges type exactly those keys", txt == t0 + typed and kbd().get("shown") is True,
              "%r → %r (want %r)" % (t0, txt, t0 + typed))
        base = field()
        key("Shift"); key("J"); key("k")                                  # one-shot: J (keys relabel to capitals), then k
        key("Shift"); key("!")                                            # shift on the number row: the 1 key reads + types !
        txt = field()
        check(name + " M11c SHIFT = one capital (then lower again); SHIFT + 1 = '!'", txt == base + "Jk!", "%r" % txt[len(base):])
        base = txt
        kb2 = kbd(); sk = kb2["keys"]["Shift"]
        aim(sk["at"], kb2["n"])                                          # double-tap Shift quickly = CAPS LOCK
        for _ in range(2):
            trig(True); time.sleep(0.08); trig(False); time.sleep(0.12)
        time.sleep(0.2)
        lay = kbd().get("layer")
        key("A"); key("B"); key("Shift")
        txt = field()
        check(name + " M11d double-tap SHIFT = caps lock (two capitals in a row), Shift again = off", lay == 2 and txt == base + "AB" and kbd().get("layer") == 0,
              "layer after double tap %s, typed %r, layer now %s" % (lay, txt[len(base):], kbd().get("layer")))
        base = txt
        key("Sym"); key("-"); key("Sym"); key("Space")
        txt = field()
        check(name + " M11e ?123 symbols page ('-'), back to ABC, Space", txt == base + "- ", "%r" % txt[len(base):])
        base = txt
        key("Left"); key("m")                                            # caret one left, then type: m lands before the space
        txt = field()
        check(name + " M11f ‹ moves the caret (m typed before the last character)", txt == base[:-1] + "m" + base[-1:], "%r → %r" % (base, txt))
        base = txt
        key("Right"); key("Bksp")
        txt = field()
        check(name + " M11g BKSP deletes one character", txt == base[:-1], "%r → %r" % (base, txt))
        base = txt
        key("Bksp", hold=2.0)        # held: repeats (10-30: was 1.4 s — the repeat runs on GAME time, one per frame, and at the
        #                              loaded sim's ~15 fps 1.4 s of wall clock gave 4, not 5; a headset at 72+ fps gives ~13)
        txt = field()
        check(name + " M11h holding BKSP keeps deleting", len(base) - len(txt) >= 5 and base.startswith(txt), "%d deleted (%r → %r)" % (len(base) - len(txt), base, txt))
        key("Enter"); time.sleep(0.3)
        k5 = ui(names=["le_profile_name"]); saved = get("profile", "name")
        check(name + " M11i Enter = done: keyboard hidden, field unfocused, text saved", k5.get("kb", {}).get("shown") is False and k5["focus"] == "" and saved == txt,
              "kb shown=%s focus=%r saved=%r text=%r" % (k5.get("kb", {}).get("shown"), k5["focus"], saved, txt))
        click(k5["ctl"]["le_profile_name"]["at"], nrm); time.sleep(0.5)
        up = kbd().get("shown")
        key("X"); time.sleep(0.3)
        k6 = ui(names=["le_profile_name"])
        check(name + " M11j the X key closes the keyboard (and leaves the field)", up is True and k6.get("kb", {}).get("shown") is False and k6["focus"] == "",
              "shown before %s, after %s, focus %r" % (up, k6.get("kb", {}).get("shown"), k6["focus"]))
    xr.cmd(cmd="set", section="profile", key="name", value=t0)

    # ---- M10 scrolling: the Audio tab (the longest page)
    a0 = ui(names=["Tabs", "ck_audio_mic_on"], tab=3)
    check(name + " M10 the Audio page is longer than the panel (it needs a scroll)", a0.get("scroll_max", -1) > 50, "scroll %s max %s" % (a0.get("scroll"), a0.get("scroll_max")))
    aim(a0["ctl"]["Tabs"]["at"], nrm)
    s0 = xr.fresh(0.3)
    a1 = ui(names=[])
    with R.edit():
        R.ctrl[1].stick = [0.35, -0.9]                                   # down, a little off-axis like a real thumb
    time.sleep(1.0)
    s1 = xr.fresh(0.1)
    a2 = ui(names=[])
    with R.edit():
        R.ctrl[1].stick = [0.0, 0.0]
    dyaw = abs(s1["yaw"] - s0["yaw"])
    dpos = math.sqrt(sum((s1["body"]["pos"][k] - s0["body"]["pos"][k]) ** 2 for k in (0, 2)))
    check(name + " M10a stick down with the laser on the panel scrolls the page", a1.get("laser_on_menu") is True and a2["scroll"] - a1["scroll"] > 100,
          "laser on menu=%s scroll %s → %s" % (a1.get("laser_on_menu"), a1.get("scroll"), a2.get("scroll")))
    check(name + " M10b … and doesn't turn or move me", dyaw < 0.01 and dpos < 0.03 and s1["turn"] is False, "dyaw %.4f rad, moved %.3f m, turn enabled=%s" % (dyaw, dpos, s1["turn"]))
    with R.edit():                                                       # stick UP: back to the top
        R.ctrl[1].stick = [0.0, 0.9]
    time.sleep(1.3)
    with R.edit():
        R.ctrl[1].stick = [0.0, 0.0]
    a4 = ui(names=[])
    check(name + " M10b2 stick up scrolls back to the top", a4.get("scroll") == 0, "scroll %s" % a4.get("scroll"))
    # trigger-drag: start ON the 'Microphone on' checkbox, drag the laser up 7 cm → the page scrolls, the box isn't toggled
    xr.fresh(0.3)
    a3 = ui(names=["ck_audio_mic_on"])
    ck = a3["ctl"].get("ck_audio_mic_on")
    if ck and ck["vis"] and a3["view"][0] < ck["y"] < a3["view"][1]:
        mic0 = get("audio", "mic_on")
        aim(ck["at"], nrm)
        sc0 = ui(names=[])["scroll"]
        trig(True); time.sleep(0.15)
        up = to_stage([0, 0.007, 0], xr.last["yaw"])
        for _ in range(10):
            with R.edit():
                R.ctrl[1].pos = [R.ctrl[1].pos[k] + up[k] for k in range(3)]
            time.sleep(0.03)
        time.sleep(0.15)
        trig(False); time.sleep(0.3)
        sc1 = ui(names=[])["scroll"]
        mic1 = get("audio", "mic_on")
        check(name + " M10c trigger-drag up scrolls the page; the checkbox it began on is NOT toggled", sc1 - sc0 > 25 and mic1 == mic0,
              "scroll %s → %s, mic_on %s → %s" % (sc0, sc1, mic0, mic1))
    else:
        check(name + " M10c trigger-drag", False, "mic checkbox not in view: %s view %s" % (ck, a3.get("view")))
    # the Credits text (a RichTextLabel with its own scroll) scrolls under the laser too
    # (night-1103) by NAME, not a fixed index: client-load-1102 put a Debug tab before Credits (tab 7 → 8) and M10e scrolled
    # the Debug page's laser spot instead
    c0 = {}
    for ti in range(6, 12):
        c0 = ui(names=["CreditsText"], tab=ti)
        if c0.get("ctl", {}).get("CreditsText", {}).get("vis"): break
    ct = c0["ctl"].get("CreditsText")
    if ct and ct.get("sv_max", 0) > 20:
        aim(ct["at"], nrm)
        with R.edit():
            R.ctrl[1].stick = [0.0, -0.9]
        time.sleep(0.7)
        with R.edit():
            R.ctrl[1].stick = [0.0, 0.0]
        c1 = ui(names=["CreditsText"])["ctl"]["CreditsText"]
        check(name + " M10e the Credits text (its own scroll) scrolls with the stick under the laser", c1["sv"] - ct["sv"] > 50, "credits scroll %s → %s (max %s)" % (ct["sv"], c1["sv"], ct["sv_max"]))
    else:
        check(name + " M10e credits scroll", False, "credits not long enough / not found: %s" % ct)
    # laser OFF the panel: the right stick turns me again
    with R.edit():
        R.ctrl[1].rot = quat_axis_angle((1, 0, 0), -80)                 # pointing at the floor
    s2 = xr.fresh(0.5)
    with R.edit():
        R.ctrl[1].stick = [1.0, 0.0]
    time.sleep(0.5)
    with R.edit():
        R.ctrl[1].stick = [0.0, 0.0]
    s3 = xr.fresh(0.4)
    check(name + " M10d laser off the panel → the stick turns me again", s3["turn"] is True and abs(s3["yaw"] - s2["yaw"]) > 0.1,
          "laser target %r, yaw %.3f → %.3f" % (s2["laser"]["target"], s2["yaw"], s3["yaw"]))
    xr.cmd(cmd="menu", on=False)


if __name__ == "__main__":
    which = sys.argv[1] if len(sys.argv) > 1 else "touch_steamvr"
    for n in (CFG if which == "all" else [which]):
        run(n, CFG[n])
    sys.exit(1 if summary() else 0)

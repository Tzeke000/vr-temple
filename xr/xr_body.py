#!/usr/bin/env python3
"""xr_body.py — MY BODY + PLAYER AVATARS (Zeke+Vale field-test spec 10-26 §1/§2, group fixed 10-27), in VR against the
simulated headset (Monado + scripted Touch controllers; the game's own probe tells what it believes).

T  TOUCH GRADES on my eye ("light taps on Iris sound like heavy smacks"): a copy of me in front of the player; the right
   hand comes in at 0.4 m/s → a quiet TAP (tap sound, ≤ −14 dB, light buzz) — never the slap/smack; at 3 m/s → a slap,
   louder and harder than the tap
H  THRUSTER ("fires even when another player carries Iris"): my copy dragged around at ~5 m/s with no thrust of my own
   → no flame, no jet sound; my bot's thrust level 1 → flame + jet; 0 → off
E  EYE ("black lettering on black eye ring invisible; eye ring back invisible; eye flat"): bezel lettering is light,
   the GLB's double-sided materials stay double-sided, the cornea is Fresnel glass
C  CROUCH ("knees ~6 in too far forward, hips back, kicking props"; head + hands only): standing = feet under hips
   (no lean); crouched to 1.15 / 0.95 m eye height → knees ≤ 13 cm ahead of the eyes (were 21), feet flat on the floor,
   hips not behind the feet by more than 5 cm, eyes still on the headset
S  HEAD SHADOW ("player avatar head casts no shadow"): my own shadow seen through my eyes loses its head when the
   shadow-only casters are hidden (A/B render) — the casters exist and are drawn into the sun's shadow
L  LASER ("persistent red laser pointer from finger" → "only when hovering a DISTANT UI target"): hidden when pointing at
   nothing; shown at a mirror button 1.5 m away; hidden at the same button within poke reach (0.2 m)
M  MIRROR ("stand invisible from rear and pass-through"; "quality per-player"): the WORLD layer (hands/head/body) is
   solid at the glass from behind and in front; a quality pressed on the panel becomes MY saved setting, and my setting
   reaches the mirror live
"""
import math
import os
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary, quat_axis_angle  # noqa: E402


def mark(xr, name, timeout=20):
    t0 = time.time(); n0 = len(xr.marks)
    while time.time() - t0 < timeout:
        xr.poll()
        for m in xr.marks[n0:]:
            if m.get("name") == name:
                return m
        time.sleep(0.1)
    return None


def cmd_mark(xr, name, **kw):
    n0 = len(xr.marks)
    xr.cmd(**kw)
    t0 = time.time()
    while time.time() - t0 < 20:
        xr.poll()
        for m in xr.marks[n0:]:
            if m.get("name") == name:
                return m
        time.sleep(0.1)
    return None


def sweep(xr, i, a, b, speed, hz=120.0):
    """move controller i from stage point a to b in a straight line at `speed` m/s"""
    d = math.dist(a, b); n = max(1, int(d / speed * hz))
    for k in range(n + 1):
        f = k / n
        with xr.r.edit():
            xr.r.ctrl[i].pos = [a[j] + (b[j] - a[j]) * f for j in range(3)]
        time.sleep(1.0 / hz)


def xr_avatar():
    return os.environ.get("XR_AVATAR", "anna")      # xr_up.sh's baseline (same env, same default)


def set_avatar(xr, av, timeout=30):
    """switch MY body live (Settings profile/avatar → rig_xr rebuilds it) and wait until the probe reports it built"""
    f = xr.fresh(0.3)["fbt"]
    if f.get("avatar") == av or ("avatar" not in f and av == xr_avatar() and not set_avatar.moved):
        return True                                  # (an older game's probe doesn't say: xr_up.sh's baseline is on)
    xr.cmd(cmd="set", section="profile", key="avatar", value=av)
    set_avatar.moved = True
    if "avatar" not in f:                            # older game: the rebuild is ~1 frame + the async model load
        time.sleep(5.0)
        return xr.wait(lambda s: s["fbt"].get("Hips"), timeout) is not None
    s = xr.wait(lambda s: s["fbt"].get("avatar") == av and s["fbt"].get("Hips"), timeout)
    if s is None:
        return False
    xr.fresh(1.5)                                    # a few frames on the new skeleton (IK + yaw settle)
    return True


set_avatar.moved = False


def run():
    xr = XR(ctrl="touch", no_palm=True, secs=420)
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0 and s["fbt"].get("Hips"), 90)
    if not check("X0 rig + avatar up", s is not None):
        xr.close(); return
    xr.cmd(cmd="phase", value=0.2)
    # (night-1103) the hand I SEE follows the controller: the async build spawns the rig ~20 s into the XR session and a stale
    # palm sample kept the palm fallback off — the visible + physics hands stayed at their spawn while the laser moved
    p0 = xr.fresh(0.3)["palm_r_pos"]
    with xr.r.edit(): xr.r.ctrl[1].pos = [0.22, 1.25, -0.25]
    s1 = xr.wait(lambda s: math.dist(s["palm_r_pos"], p0) > 0.15, 4)
    check("X0b the visible hand follows the controller (moved 0.2 m → the palm moves ≥ 15 cm within 4 s)", s1 is not None,
          "palm %s → %s" % (p0, xr.last["palm_r_pos"]))
    with xr.r.edit(): xr.r.ctrl[1].pos = [0.22, 1.05, -0.25]
    xr.fresh(0.5)

    # ---------------- T: touch grades on my eye ----------------
    xr.cmd(cmd="iris", at=[0.25, 1.35, -0.78], face=[0.0, 1.5, 0.0]); time.sleep(1.5)
    st = xr.fresh(0.5)
    def touches(): return xr.fresh(0.2)["touch"]
    base = len(st["touch"])
    a, b = [0.25, 1.35, -0.25], [0.25, 1.35, -0.62]                   # my eye's surface is at ~−0.53
    with xr.r.edit(): xr.r.ctrl[1].pos = list(a)
    time.sleep(0.6)
    n0 = len(touches())
    sweep(xr, 1, a, b, 0.4); time.sleep(0.4)
    tl = touches(); new = tl[n0:] if len(tl) > n0 else []
    tap = new[0] if new else None
    check("T1 a light tap (0.4 m/s) on my eye = a quiet TAP (grade touch/tap/poke, tap sound or none, ≤ −14 dB, buzz ≤ 0.2)",
          tap is not None and tap["grade"] in ("touch", "tap", "poke") and tap["sound"] in ("tap", "") and tap["db"] <= -14 and tap["amp"] <= 0.2,
          str(new))
    check("T2 …and NOT the heavy sound (no slap/smack on a tap)", tap is not None and all(x["sound"] not in ("slap", "smack") for x in new), str(new))
    sweep(xr, 1, b, a, 0.3); time.sleep(0.5)                          # let go (the contact ends)
    n1 = len(touches())
    sweep(xr, 1, a, b, 3.0); time.sleep(0.4)
    tl = touches(); new2 = tl[n1:] if len(tl) > n1 else []
    hit = new2[0] if new2 else None
    check("T3 a 3 m/s slap = a slap: slap/smack sound, louder (+10 dB) and harder buzz than the tap",
          hit is not None and tap is not None and hit["grade"] in ("light_slap", "slap", "hit") and hit["sound"] in ("slap", "smack")
          and hit["db"] >= tap["db"] + 10 and hit["amp"] > tap["amp"], str(new2))
    sweep(xr, 1, b, a, 0.3)
    with xr.r.edit(): xr.r.ctrl[1].pos = [0.22, 1.05, -0.25]

    # ---------------- H: thruster only on my own propulsion ----------------
    xr.cmd(cmd="iris", at=[0.0, 1.5, -2.0], face=[0.0, 1.5, 0.0], thrust=0.0); time.sleep(1.0)
    lit = False; jet = False
    for k in range(24):                                              # dragged sideways 0.25 m per 50 ms = 5 m/s
        xr.cmd(cmd="iris", at=[-1.5 + 0.125 * k, 1.5, -2.0], face=[0.0, 1.5, 0.0])
        time.sleep(0.05); xr.poll()
        ir = xr.last.get("iris", {})
        lit = lit or bool(ir.get("flame")); jet = jet or bool(ir.get("jet"))
    check("H1 moved fast (5 m/s) but not under my own power → no flame, no jet sound", not lit and not jet, "flame %s jet %s" % (lit, jet))
    xr.cmd(cmd="iris", at=[0.0, 1.5, -2.0], face=[0.0, 1.5, 0.0], thrust=1.0)
    s1 = xr.wait(lambda s: s["iris"]["flame"] and s["iris"]["thrust"] > 0.5, 5)
    check("H2 my bot says thrust 1.0 → flame + jet sound", s1 is not None and s1["iris"].get("jet") is True, str(s1["iris"] if s1 else xr.last.get("iris")))
    xr.cmd(cmd="iris", at=[0.0, 1.5, -2.0], face=[0.0, 1.5, 0.0], thrust=0.0)
    s2 = xr.wait(lambda s: not s["iris"]["flame"], 5)
    check("H3 thrust 0 → flame + sound off again", s2 is not None and not s2["iris"].get("jet"), str(xr.last.get("iris")))

    # ---------------- E: eye materials ----------------
    m = (xr.last.get("iris") or {}).get("mats", {})
    check("E1 bezel lettering is light (luminance > 0.75) — readable on the dark gunmetal ring", m.get("etched_lum", 0) > 0.75, str(m))
    check("E2 the GLB's double-sided materials stay double-sided (bezel/collars + plates: cull disabled = 2)",
          m.get("gunmetal_cull") == 2 and m.get("ceramic_cull") == 2, str(m))
    check("E3 the cornea is Fresnel glass (a visible dome, clear head-on)", m.get("cornea_fresnel") is True, str(m))
    xr.cmd(cmd="iris", at=[0.0, 1.5, -40.0], face=[0.0, 1.5, 0.0])     # (out of the way)

    # ---------------- C: crouch pose (head + hands only) ----------------
    def pose(hy, pitch=0.0):
        with xr.r.edit():
            xr.r.head_pos = [0.0, hy, 0.0]; xr.r.head_rot = quat_axis_angle((1, 0, 0), pitch)
            xr.r.ctrl[0].pos = [-0.22, hy - 0.55, -0.30]; xr.r.ctrl[1].pos = [0.22, hy - 0.55, -0.30]
        s = xr.fresh(1.5); f = s["fbt"]; h = s["head"]; yaw = s["yaw"]
        fx, fz = -math.sin(yaw), -math.cos(yaw)
        fw = lambda p: (p[0] - h[0]) * fx + (p[2] - h[2]) * fz
        e = s["spine"]["eye_pos"]
        return {"hips": fw(f["Hips"]), "knee": max(fw(f["LeftLowerLeg"]), fw(f["RightLowerLeg"])), "foot": fw(f["LeftFoot"]),
                "foot_y": f["LeftFoot"][1] - s["origin"][1], "eye_err": math.dist(e, h), "crouch": f.get("crouch")}
    # (kylecrouch-1103) on TWO bodies: the baseline anna (xr_up.sh pins her) AND kyle — every new friend's default, long legs
    # on a short trunk. C passed only on anna for a week (her settings.cfg leftover) while kyle's knees sat 16–17 cm out front;
    # pinning anna for determinism must not hide that again. XR_BODY_AVATARS="anna kyle" (default) picks them.
    base_av = xr_avatar()
    avs = list(dict.fromkeys(os.environ.get("XR_BODY_AVATARS", "%s kyle" % base_av).split()))
    for av in avs:
        if not set_avatar(xr, av):
            check("C0 [%s] my body switched to %s" % (av, av), False, "fbt.avatar=%s" % xr.last["fbt"].get("avatar")); continue
        tag = "" if av == base_av else " [%s]" % av
        p0 = pose(1.62)
        check("C1%s standing: hips over the feet (no lean, ≤ 3 cm) and eyes on the headset (≤ 1 cm)" % tag,
              abs(p0["hips"] - p0["foot"]) <= 0.03 and p0["eye_err"] <= 0.01, "%s" % {k: round(v, 3) if isinstance(v, float) else v for k, v in p0.items()})
        for hy in (1.15, 0.95):
            p = pose(hy)
            r = {k: round(v, 3) if isinstance(v, float) else v for k, v in p.items()}
            check("C2%s crouched to %.2f m: knees ≤ 13 cm ahead of my eyes (was 21 cm at 1.15)" % (tag, hy), p["knee"] <= 0.13, str(r))
            check("C3%s crouched to %.2f m: feet on the floor (ankle 6–12.5 cm up), hips ≤ 5 cm behind the feet, eyes on the headset" % (tag, hy),
                  0.06 <= p["foot_y"] <= 0.125 and p["hips"] >= p["foot"] - 0.05 and p["eye_err"] <= 0.015, str(r))
        pose(1.62)
    if avs and avs[-1] != base_av and not set_avatar(xr, base_av):    # the rest of the suite (S, L, M) runs on the baseline
        check("C0 back on %s for the rest of the suite" % base_av, False)

    # ---------------- S: my head's shadow (through my eyes) ----------------
    shots = {}
    for tag, ns in (("A", False), ("B", True)):
        mk = cmd_mark(xr, "shot", cmd="shot", path="/tmp/iris_body_shadow_%s.png" % tag, at=[0.0, 4.5, 0.6], look=[0.0, 0.0, -0.4],
                      fov=70, size=[640, 640], fp=True, no_shadow=ns)
        shots[tag] = mk is not None
    darker = -1
    if shots["A"] and shots["B"]:
        try:
            from PIL import Image
            import numpy as np
            A = np.asarray(Image.open("/tmp/iris_body_shadow_A.png").convert("L")).astype(int)
            B = np.asarray(Image.open("/tmp/iris_body_shadow_B.png").convert("L")).astype(int)
            darker = int(((B - A) > 8).sum())
        except Exception as ex:          # noqa: BLE001
            print("shadow diff failed:", ex)
    check("S1 my own shadow (as my eyes see it) has my head: hiding the shadow-only casters lightens ≥ 300 px of it",
          darker >= 300, "%d px (A/B: /tmp/iris_body_shadow_[AB].png)" % darker)

    # ---------------- L: contextual laser ----------------
    with xr.r.edit(): xr.r.ctrl[1].rot = quat_axis_angle((1, 0, 0), 80)      # pointing at the sky
    sL = xr.fresh(0.6)
    check("L1 pointing at nothing → no laser", sL["laser"]["visible"] is False, str(sL["laser"]))
    pm = cmd_mark(xr, "panel", cmd="face_panel", dist=1.5)
    if pm and "btn_y" in pm:
        with xr.r.edit():
            xr.r.ctrl[1].rot = (0.0, 0.0, 0.0, 1.0); xr.r.ctrl[1].pos = [xr.r.ctrl[1].pos[0], pm["btn_y"], xr.r.ctrl[1].pos[2]]
        sL = xr.wait(lambda s: s["laser"]["target"] != "", 4) or xr.last
        check("L2 pointing at a mirror button 1.5 m away → the laser shows (on it)", sL["laser"]["visible"] is True and sL["laser"]["dist"] > 1.0, str(sL["laser"]))
        cmd_mark(xr, "panel", cmd="face_panel", dist=0.28)            # (outside XR Tools' 0.2 m suppress sphere: still ON the button)
        sL = xr.fresh(0.6)
        check("L3 the same button within poke reach (0.28 m) → still on it, but no beam out of the finger", sL["laser"]["visible"] is False and sL["laser"]["target"] != "", str(sL["laser"]))
        cmd_mark(xr, "panel", cmd="face_panel", dist=1.2)
        sL = xr.fresh(0.6)
        check("L4 back to 1.2 m on the same button → the beam is back", sL["laser"]["visible"] is True, str(sL["laser"]))
    else:
        check("L2 face the mirror panel", False, str(pm))
    with xr.r.edit(): xr.r.ctrl[1].pos = [0.22, 1.05, -0.25]

    # ---------------- M: mirror back + per-player quality ----------------
    mq = cmd_mark(xr, "mirror_q", cmd="mirror_q", press="LOW")
    if mq:
        bk = mq["back"]
        solid = all(v is not None and abs(v) <= 0.06 for v in bk["from_back"] + bk["from_front"])
        check("M1 the mirror is solid at the glass from BEHIND and in front (WORLD layer = hands/head/body), 3 heights", solid, str(bk))
        check("M2 pressing LOW on the panel = MY saved setting (mirror_quality=low, 512 px)", mq["setting"] == "low" and mq["quality"] == "low" and mq["vp_h"] == 512, str(mq))
        xr.cmd(cmd="set", section="graphics", key="mirror_quality", value="high"); time.sleep(0.5)
        mq2 = cmd_mark(xr, "mirror_q", cmd="mirror_q")
        check("M3 my settings menu's choice reaches a mirror that's already on (high = 1600 px)", mq2 is not None and mq2["quality"] == "high" and mq2["vp_h"] == 1600, str(mq2))
        xr.cmd(cmd="set", section="graphics", key="mirror_quality", value="medium")
    else:
        check("M1 mirror probe", False)
    xr.close()


if __name__ == "__main__":
    run()
    sys.exit(1 if summary() else 0)

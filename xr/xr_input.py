#!/usr/bin/env python3
"""xr_input.py — VR INPUT + LOCOMOTION + HANDS suite against a simulated headset (Monado), no headset needed.

    python3 xr_input.py [touch_steamvr|touch_plus|index|all]     (default all; ~70 s per config)

Configs (Monado remote driver, patched): what the controllers present + whether a palm (grip_surface) pose exists
  touch_steamvr  /interaction_profiles/oculus/touch_controller, NO palm pose   ← Zeke's Quest 3 over Air Link → SteamVR
  touch_plus     /interaction_profiles/meta/touch_plus_controller, palm pose   ← Quest 3 on an OpenXR 1.1 runtime (Meta Link)
  index          /interaction_profiles/valve/index_controller, palm pose
Every assertion reads the GAME's own state (scripts/xr_probe.gd JSON lines), not the simulator's.
"""
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary, quat_axis_angle  # noqa: E402

CONFIGS = {
    "touch_steamvr": dict(ctrl="touch", no_palm=True, profile="/interaction_profiles/oculus/touch_controller"),
    "touch_plus": dict(ctrl="touch_plus", no_palm=False, profile="/interaction_profiles/meta/touch_plus_controller"),
    "index": dict(ctrl="index", no_palm=False, profile="/interaction_profiles/valve/index_controller"),
}


def sub(a, b): return [a[i] - b[i] for i in range(3)]
def dist(a, b): return math.sqrt(sum((a[i] - b[i]) ** 2 for i in range(3)))
def norm(a):
    n = math.sqrt(sum(x * x for x in a)) or 1.0
    return [x / n for x in a]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
def rot_angle(b0, b1):
    """angle of the rotation taking basis b0 to b1 (column lists)"""
    tr = sum(dot(b0[k], b1[k]) for k in range(3))
    return math.degrees(math.acos(max(-1.0, min(1.0, (tr - 1.0) / 2.0))))
def ang(a, b): return math.degrees(math.acos(max(-1.0, min(1.0, dot(norm(a), norm(b))))))


def run(name, cfg):
    print("=== %s (%s, palm pose %s)" % (name, cfg["ctrl"], "absent" if cfg["no_palm"] else "present"), flush=True)
    xr = XR(ctrl=cfg["ctrl"], no_palm=cfg["no_palm"], secs=200)
    R = xr.r
    xr.cmd(cmd="set", section="powers", key="power", value="")   # (no superpower: a full trigger here must not shoot webs)
    # slight asymmetry: XR Tools' body-forward estimate divides by zero on perfectly mirrored hands
    with R.edit():
        R.ctrl[0].pos = [-0.21, 1.12, -0.30]       # hands in front at the waist, inside reach of every bundled avatar
        R.ctrl[1].pos = [0.23, 1.13, -0.29]
    s = xr.wait(lambda s: s["left"]["aim"] and s["right"]["aim"] and s["t"] > 4.0 and s["left"].get("bones"), 60)
    if not check(name + " T1 controllers tracked (aim pose)", s is not None):
        xr.close(); return
    time.sleep(2.5)                      # past the 2 s palm watch
    s = xr.fresh()
    check(name + " T1 profile", s["left"]["profile"] == cfg["profile"] and s["right"]["profile"] == cfg["profile"],
          "%s / %s" % (s["left"]["profile"], s["right"]["profile"]))
    check(name + " T2 palm source", s["palm_from_grip"] == cfg["no_palm"],
          "palm_from_grip=%s (palm pose %s)" % (s["palm_from_grip"], "absent" if cfg["no_palm"] else "present"))

    # T3 hands follow the controllers (avatar hand bone moves with the palm, and stays on it)
    for side, i in (("left", 0), ("right", 1)):
        s0 = xr.fresh(0.6)
        h0, p0 = s0[side]["bones"]["Hand"]["pos"], s0[side]["palm_pos"]
        off0 = dist(h0, p0)
        with R.edit():     # up + in toward the chest: inside every bundled avatar's reach (short-armed kyle included)
            R.ctrl[i].pos = [R.ctrl[i].pos[0] + (0.06 if i == 0 else -0.06), R.ctrl[i].pos[1] + 0.25, R.ctrl[i].pos[2] - 0.08]
        s1 = xr.fresh(0.8)
        h1, p1 = s1[side]["bones"]["Hand"]["pos"], s1[side]["palm_pos"]
        dp, dh = dist(p0, p1), dist(h0, h1)
        check(name + " T3 %s hand follows controller" % side, dp > 0.24 and abs(dh - dp) < 0.03 and abs(dist(h1, p1) - off0) < 0.02,
              "palm moved %.3f m, avatar hand moved %.3f m, hand↔palm %.3f→%.3f m (overreach %s)" % (dp, dh, off0, dist(h1, p1),
              s1[side].get("joints", {}).get("overreach")))
        # orientation: the avatar's fingers point along the palm pose's −Z (open hand) — within 35°
        b = s1[side]["bones"]
        fingers = sub(b["MiddleDistal"]["pos"], b["Hand"]["pos"])
        pz = [-c for c in s1[side]["palm_basis"][2]]
        check(name + " T3 %s fingers along palm −Z" % side, ang(fingers, pz) < 35.0, "%.1f°" % ang(fingers, pz))
        # rotate the controller 70° about its forward axis (pronation) — hand follows, joint health logged
        with R.edit():
            R.ctrl[i].rot = quat_axis_angle((0, 0, 1), 70 if i == 0 else -70)
        s2 = xr.fresh(0.8)
        b2 = s2[side]["bones"]
        ra = rot_angle(b["Hand"]["basis"], b2["Hand"]["basis"])
        check(name + " T3 %s hand rolls with controller (70°)" % side, abs(ra - 70.0) < 4.0, "hand bone turned %.1f°" % ra)
        with R.edit():
            R.ctrl[i].rot = (0.0, 0.0, 0.0, 1.0)
    if cfg["no_palm"]:
        # spec check of the fallback: palm = grip ∘ R_x(−60°) for Touch ⇒ palm −Z is the grip −Z turned 60° DOWN about X
        s = xr.fresh(0.5)
        pz = [-c for c in s["left"]["palm_basis"][2]]            # grip = identity here (sim controller points −Z)
        check(name + " T3 grip→palm rotation (Touch −60° about X)", abs(ang(pz, [0, 0, -1]) - 60.0) < 2.0 and pz[1] < 0,
              "palm −Z %s = %.1f° from grip −Z" % ([round(c, 3) for c in pz], ang(pz, [0, 0, -1])))

    # T4 every input arrives through rig_xr.input_state() (+ xr_input edges)
    bools = [("a_click", "ax"), ("a_touch", "ax_touch"), ("b_click", "by"), ("b_touch", "by_touch"),
             ("trigger_touch", "trigger_touch"), ("thumbstick_click", "stick_click"), ("thumbstick_touch", "stick_touch"),
             ("trackpad_touch", "thumbrest_touch")]
    if cfg["ctrl"] != "index":
        bools.append(("system_click", "menu"))        # left MENU (Index has none — its system button is the runtime's)
    for side, i in (("left", 0), ("right", 1)):
        for field, key in bools:
            if key == "menu" and side == "right":
                continue                               # right system button = reserved by the runtime
            if key == "by" and side == "right":
                continue                               # right B = jump (Zeke 10-26; tested in T6, moves the player)
            n_ev = len(xr.events)
            with R.edit():
                R.ctrl[i].b[field] = True
            on = xr.fresh(0.35)[side]["input"][key]
            with R.edit():
                R.ctrl[i].b[field] = False
            off = xr.fresh(0.35)[side]["input"][key]
            ev = [e for e in xr.events[n_ev:] if e["side"] == side and e["name"] == key]
            check(name + " T4 %s %s" % (side, key), on is True and off is False and [e["on"] for e in ev][:2] == [True, False],
                  "on=%s off=%s edges=%s" % (on, off, [e["on"] for e in ev]))
            if key == "menu":                          # that opened the settings panel: press again to close it
                with R.edit():
                    R.ctrl[i].b[field] = True
                xr.fresh(0.3)
                with R.edit():
                    R.ctrl[i].b[field] = False
                check(name + " T4 menu button toggles the settings panel", xr.fresh(0.3)["menu"] is False)
        with R.edit():
            R.ctrl[i].trigger = 0.62; R.ctrl[i].squeeze = 0.71
            R.ctrl[i].b["trigger_click"] = True        # Index has a separate trigger click; Touch reads value≥threshold
        st = xr.fresh(0.4)[side]["input"]
        check(name + " T4 %s trigger/grip values" % side, abs(st["trigger"] - 0.62) < 0.01 and abs(st["grip"] - 0.71) < 0.01,
              "trigger %.3f grip %.3f" % (st["trigger"], st["grip"]))
        with R.edit():
            R.ctrl[i].trigger = 1.0; R.ctrl[i].squeeze = 1.0
        st = xr.fresh(0.4)[side]["input"]
        check(name + " T4 %s trigger_click + grip_click at full pull" % side, st["trigger_click"] and st["grip_click"],
              "trigger_click %s grip_click %s" % (st["trigger_click"], st["grip_click"]))
        with R.edit():
            R.ctrl[i].trigger = 0.0; R.ctrl[i].squeeze = 0.0; R.ctrl[i].b["trigger_click"] = False
        xr.fresh(0.4)
    # T5 finger mirroring on my own avatar: index off the trigger = straight, resting on it = bent; thumb down on touch
    def index_bend(s, side):
        b = s[side]["bones"]
        return ang(b["IndexProximal"]["basis"][1], b["IndexDistal"]["basis"][1])
    def thumb_pos(s, side):
        return s[side]["bones"]["ThumbDistal"]["pos"]
    s_free = xr.fresh(0.5)
    with R.edit():
        R.ctrl[0].b["trigger_touch"] = True
    s_rest = xr.fresh(0.6)
    with R.edit():
        R.ctrl[0].trigger = 1.0
    s_pull = xr.fresh(0.6)
    with R.edit():
        R.ctrl[0].trigger = 0.0; R.ctrl[0].b["trigger_touch"] = False; R.ctrl[0].b["thumbstick_touch"] = True
    s_thumb = xr.fresh(0.6)
    with R.edit():
        R.ctrl[0].b["thumbstick_touch"] = False
    a0, a1, a2 = index_bend(s_free, "left"), index_bend(s_rest, "left"), index_bend(s_pull, "left")
    check(name + " T5 index finger: off < resting < pulling", a0 + 10 < a1 < a2 - 10, "bend %.1f° / %.1f° / %.1f°" % (a0, a1, a2))
    tm = dist(thumb_pos(s_free, "left"), thumb_pos(s_thumb, "left"))
    check(name + " T5 thumb goes down on a touch", tm > 0.015, "thumb tip moved %.3f m" % tm)

    # T6 locomotion
    s0 = xr.fresh(0.5)
    with R.edit():
        R.ctrl[0].stick = [0.0, 1.0]; R.ctrl[0].b["thumbstick_touch"] = True
    time.sleep(1.0)
    s1 = xr.fresh(0.0)
    d = sub(s1["origin"], s0["origin"])
    hf = s0["head_fwd"]
    fwd = d[0] * hf[0] + d[2] * hf[2]
    check(name + " T6 left stick forward walks forward", fwd > 2.0, "moved %.2f m along the head's forward in ~1 s (body vel %s)" % (fwd, s1["body"]["vel"]))
    with R.edit():
        R.ctrl[0].stick = [1.0, 0.0]
    s2 = xr.fresh(0.1); time.sleep(0.8); s3 = xr.fresh(0.0)
    d = sub(s3["origin"], s2["origin"])
    right_v = [-hf[2], 0, hf[0]]                     # head right = forward × up
    check(name + " T6 left stick right strafes right", d[0] * right_v[0] + d[2] * right_v[2] > 1.5, "moved %s" % [round(x, 2) for x in d])
    with R.edit():
        R.ctrl[0].stick = [0.0, 0.0]; R.ctrl[0].b["thumbstick_touch"] = False
    s4 = xr.fresh(0.6); time.sleep(0.5); s5 = xr.fresh(0.0)
    check(name + " T6 stick released = stop", dist(s4["origin"], s5["origin"]) < 0.05, "drift %.3f m" % dist(s4["origin"], s5["origin"]))
    y0 = s5["yaw"]
    with R.edit():
        R.ctrl[1].stick = [1.0, 0.0]
    time.sleep(0.15)                                 # a flick: XR Tools repeats the snap while the stick is held
    with R.edit():
        R.ctrl[1].stick = [0.0, 0.0]
    s7 = xr.fresh(0.6)
    dy = math.degrees((s7["yaw"] - y0 + math.pi) % (2 * math.pi) - math.pi)
    check(name + " T6 right stick snap-turns", abs(dy + 30.0) < 2.0, "yaw changed %.1f° (expected −30: one right snap)" % dy)
    # jump: right B (by_button — Zeke 10-26; right A = push-to-talk)
    sy = xr.fresh(0.3)["origin"][1]
    with R.edit():
        R.ctrl[1].b["b_click"] = True
    time.sleep(0.08)                                 # a TAP (spec 10-25 §8: the jump goes on RELEASE — hold = charge)
    with R.edit():
        R.ctrl[1].b["b_click"] = False
    peak = sy
    t0 = time.time()
    while time.time() - t0 < 0.8:
        xr.poll(); peak = max(peak, xr.last["origin"][1]); time.sleep(0.03)
    check(name + " T6 right B jumps", peak - sy > 0.15, "rose %.2f m" % (peak - sy))
    xr.close()


if __name__ == "__main__":
    which = sys.argv[1] if len(sys.argv) > 1 else "all"
    for n in (CONFIGS if which == "all" else [which]):
        run(n, CONFIGS[n])
    sys.exit(1 if summary() else 0)

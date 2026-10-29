#!/usr/bin/env python3
"""xr_mech.py — GRAB + MECHANISMS against a simulated headset (10-27, Zeke+Vale field-test spec §3/§6), real Touch input.

    python3 xr_mech.py            (~4 min)      vr.sh xr mech

  P  PUNCH ≠ GRAB (§3 "trigger held while punching auto-grabs any object"): a fist with the trigger ALREADY squeezed that
     arrives at a crate fast (punch) or slowly never grabs it; a fresh squeeze on it does (also a squeeze just before
     it arrives — sloppy timing still grabs)
  M  MOON GRAVITY moves the PLAYER too (§6; bug pass 3 real numbers): body gravity 1.62 inside / 9.81 outside (+ the
     boundary); the jump is a ballistic arc (apex g·t²/8) and its hang time 2v/g for the 3.0 m/s take-off (×6.06); grip is μ·g so you can't stop
     fast (1.2 m/s² on stone) and walk at ≤ 1.05 m/s (bug pass 7: the MEASURED slippery-floor pace by grip, Surfaces.WALK_FRAC)
  I  ICE (§6 "player walks identically on ice and stone"; bug pass 3 real numbers): full stick for 1 s on the STONE lane vs
     the ICE lane — stone gets to walking speed and stops dead; on ice (boots on wet ice μ 0.08) the walk is capped at the
     MEASURED slippery-floor pace 0.89 m/s (bug pass 7: Cappellini 2010 μ 0.06 → 0.58 of normal, Fong 2004 μ 0.14 → 0.79), you slide v²/2μg to a stop (1.25 m from a 1.4 m/s walk), and turning back takes v/μg
  S  SEESAW (§6 "rotates around unexpected axes when walked on"): stand on one end, walk across the fulcrum — the plank
     only ever turns about its hinge axis, its pivot stays put, it stays within its ±16° stops, the player isn't flung
  L  SLIME LOOK (§6 "linked spheres"): stills at rest and stretched — one smooth body (metaball skin), not beads
  F  FLAG (§6 "fan-driven flags can't be grabbed or struck"): a hand slapped at the (now reachable) fan flag's face meets it
     in the breeze; a slap THROWS cloth (a hanging banner, against a control drift); grip on the flag holds a bit of it (it
     follows the hand), let go = it falls free
"""
import math
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrlib import XR, check, summary  # noqa: E402
from xr_web import Web, city  # noqa: E402

D = math.dist


def sub(a, b): return [a[i] - b[i] for i in range(3)]
def add(a, b): return [a[i] + b[i] for i in range(3)]
def dot(a, b): return sum(a[i] * b[i] for i in range(3))


def main():
    for ext in (".web", ".web.cmd"):
        try: os.remove(os.path.join(os.path.dirname(os.path.abspath(__file__)), "run", "probe_touch.jsonl" + ext))
        except OSError: pass
    xr = XR(ctrl="touch", no_palm=True, secs=900)
    R = xr.r
    W = Web(xr)
    # (10-27) "up" = the palms are where the controllers are and the boot hitch is over. The game's first seconds run at
    # 1-9 fps and the SteamVR-like runtime has no palm pose: until the grip fallback engages (2 s of GAME time) both palms
    # read the XR origin at the player's feet. P used to start inside that window — punch() spawned the crate under that
    # phantom palm (at the body, not under the hand) and the "35 cm above" approach started ~12 cm over the crate, right
    # on the 12 cm grab-sphere edge, so P1/P2 passed or failed on whether the crate flickered into the grab area.
    def ready(s):
        return s["left"]["aim"] and s["t"] > 4.0 and s["fps"] >= 15 and all(
            D(s[h]["palm_pos"], s[h]["aim_pos"]) < 0.3 for h in ("left", "right"))
    off = []                                    # (bug pass 1) while booting: a tracked controller's palm must never sit elsewhere
    def ready_watch(s):
        if s["left"]["aim"]:
            off.append(max(D(s[h]["palm_pos"], s[h]["aim_pos"]) for h in ("left", "right")))
        return ready(s)
    if not check("X0 game up in VR (palms on the controllers, past the boot hitch)", xr.wait(ready_watch, 90) is not None):
        xr.close(); return
    check("X1 from the first tracked frame the palms ride the controllers (never left at the feet during the boot hitch)",
          off and max(off) < 0.3, "worst palm→controller %.2f m over %d boot samples" % (max(off) if off else -1, len(off)))
    # (bug pass 7) X2: a controller that LOSES tracking (asleep, battery, out of view) — its hand used to freeze in mid-air
    # wherever it was (and, never tracked at all, sat at the rig origin = my FEET, for me, the mirror and everyone else).
    # Now: it holds its last pose 0.3 s (a blink doesn't jump), then rests beside the body (palm ≈ 0.52 × eye height below
    # the eyes, ≈ 0.115 × out to the side — Drillis & Contini stature ratios), and snaps back when tracking returns.
    with R.edit(): R.ctrl[0].pos = [-0.2, 1.35, -0.4]
    s = xr.fresh(0.8); p_last = s["left"]["palm_pos"]
    with R.edit(): R.ctrl[0].b["active"] = False
    s1 = xr.fresh(0.12); s2 = xr.fresh(1.3)
    with R.edit(): R.ctrl[0].b["active"] = True
    s3 = xr.fresh(0.6)
    eye = s2["head"][1] - s2["origin"][1]; pp = s2["left"]["palm_pos"]; hh = pp[1] - s2["origin"][1]
    side = D([pp[0], 0, pp[2]], [s2["head"][0], 0, s2["head"][2]])
    print("  X2 lost hand: hold %.3f m from last, rest h %.2f (eye %.2f) side %.2f m, back %.3f m" % (
        D(s1["left"]["palm_pos"], p_last), hh, eye, side, D(s3["left"]["palm_pos"], s3["left"]["aim_pos"])), flush=True)
    check("X2 a hand that loses tracking holds its pose a moment, then RESTS at my side (not frozen mid-air), and comes back",
          not s1["left"]["aim"] and D(s1["left"]["palm_pos"], p_last) < 0.03 and not s2["left"]["aim"]
          and abs(hh - 0.48 * eye) < 0.12 and 0.10 <= side <= 0.32 and D(s3["left"]["palm_pos"], s3["left"]["aim_pos"]) < 0.05,
          "hold %.3f m, rest %.2f m up (want %.2f), %.2f m out, back %.3f m" % (D(s1["left"]["palm_pos"], p_last), hh, 0.48 * eye, side,
                                                                            D(s3["left"]["palm_pos"], s3["left"]["aim_pos"])))

    def mark(mk, timeout=5.0, **kw):
        n = len(xr.marks); xr.cmd(**kw); t0 = time.time()
        while time.time() - t0 < timeout:
            xr.poll()
            for m in xr.marks[n:]:
                if m.get("name") == mk: return m
            time.sleep(0.03)
        return None

    def node_pt(node, local): return mark("node_pt", cmd="node_pt", node=node, local=local)
    def pose(pid): return mark("pose", cmd="pose", prop=pid)

    def origin(pos, yaw=0.0, settle=1.5):
        xr.cmd(cmd="origin", pos=pos, yaw=yaw); return xr.fresh(settle)

    def palm_to(i, target, it=3):          # put the (tracked) palm at a world point: nudge the controller by the error
        for _ in range(it):
            s = W.fresh(0.15); p = s["hands"][i]["palm"]; e = sub(target, p)
            y = xr.fresh(0.0)["yaw"]; cy, sy = math.cos(y), math.sin(y)           # world error → stage (the rig is turned by yaw)
            es = [cy * e[0] - sy * e[2], e[1], sy * e[0] + cy * e[2]]
            with R.edit(): R.ctrl[i].pos = add(R.ctrl[i].pos, es)
        return W.fresh(0.15)["hands"][i]["palm"]

    def trig(i, v):
        with R.edit():
            R.ctrl[i].trigger = v; R.ctrl[i].b["trigger_touch"] = v > 0.02; R.ctrl[i].b["trigger_click"] = v >= 0.9

    def tap_a(hold=0.08):
        with R.edit(): R.ctrl[1].b["a_click"] = True
        time.sleep(hold)
        with R.edit(): R.ctrl[1].b["a_click"] = False

    def rest_hands():
        with R.edit():
            R.ctrl[0].pos = [-0.21, 1.12, -0.30]; R.ctrl[1].pos = [0.23, 1.13, -0.29]
            for c in R.ctrl: c.trigger = 0.0; c.squeeze = 0.0; c.stick = [0.0, 0.0]

    def punch():
        W.cmd(cmd="body", pos=city(0, 0.05, 40), yaw=0.0, vel=[0, 0, 0]); time.sleep(1.0)
        with R.edit(): R.ctrl[1].pos = [0.23, 0.22, -0.40]
        s = W.fresh(0.6); palm = s["hands"][1]["palm"]; crate = [palm[0], 0.1, palm[2]]
        hit_at = [palm[0], palm[1] - 0.01, palm[2]]          # the palm where it touches the crate top

        def crate_reset():
            W.cmd(cmd="prop_to", id="xt_crate", at=crate); time.sleep(0.8)

        W.cmd(cmd="prop", id="xt_crate", at=crate, size=[0.18, 0.18, 0.18], mat="wood"); time.sleep(1.2)

        def approach(v_mps, trig_v=None, squeeze_before=None):
            """hand from 35 cm above the crate down to touching it at v_mps (trigger already held unless squeeze_before)"""
            palm_to(1, add(hit_at, [0, 0.35, 0]))
            if trig_v is not None: trig(1, trig_v); time.sleep(0.6)            # the fist closed long before
            steps = max(3, int(0.35 / v_mps / 0.011)); y0 = R.ctrl[1].pos[1]
            n = W.mark(); t_sq = None
            for k in range(steps + 1):
                with R.edit(): R.ctrl[1].pos = [R.ctrl[1].pos[0], y0 - 0.36 * k / steps, R.ctrl[1].pos[2]]
                if squeeze_before is not None and t_sq is None and (steps - k) * 0.011 <= squeeze_before: trig(1, 0.85); t_sq = k
                time.sleep(0.011)
            st = W.fresh(0.5)
            return st, W.since(n)

        s, ev = approach(2.2, trig_v=0.85)
        check("P1 a PUNCH (trigger already squeezed, 2.2 m/s) into a crate does NOT grab it",
              not s["hands"][1]["holding"], "holding %s, events %s" % (s["hands"][1]["held"], [e["ev"] for e in ev][:6]))
        trig(1, 0.0); W.fresh(0.3); crate_reset()
        s, ev = approach(0.3, trig_v=0.85)
        check("P2 a closed fist laid on it SLOWLY (trigger squeezed long before) doesn't grab either — a grab is a fresh squeeze",
              not s["hands"][1]["holding"], "holding %s, events %s" % (s["hands"][1]["held"], [e["ev"] for e in ev][:6]))
        trig(1, 0.0); W.fresh(0.3); crate_reset()
        palm_to(1, add(hit_at, [0, 0.01, 0])); time.sleep(0.4)
        trig(1, 0.85); s = W.fresh(0.5)
        check("P3 a fresh trigger squeeze ON the crate grabs it (grab still wins over webs)", s["hands"][1]["holding"] and s["hands"][1]["held"] == "xt_crate",
              "holding %s" % s["hands"][1]["held"])
        trig(1, 0.0); W.fresh(0.4); crate_reset()
        s, ev = approach(0.6, squeeze_before=0.15)
        check("P4 squeezing just before arriving (0.15 s early, reaching at 0.6 m/s) still grabs — sloppy timing is a grab",
              s["hands"][1]["holding"], "holding %s, events %s" % (s["hands"][1]["held"], [e["ev"] for e in ev][:6]))
        trig(1, 0.0); W.fresh(0.4)
        rest_hands()


    def moon():
        # (bug pass 5) AIR TIME from the game's own clock, fitted: the probe writes one state every 6 physics ticks (15 Hz)
        # and this used to time take-off/landing with Python's wall clock at those samples — ±67 ms per edge, so the SAME
        # 0.40–0.41 m Earth hop read 0.50–0.70 s of air (M2/M4 failed 2 of 5 runs). Now every airborne sample (> 3 cm up) is
        # put on the physics-frame clock (frame / the game's tick rate — xr_session sets it to the HEADSET's refresh, 72 Hz
        # in the sim, not the project's 90: frame/90 gave g_fit = 1.5625·g = (90/72)² on both zones) and a parabola y = a + b·t + c·t² fitted through them: air time =
        # its two roots at the take-off height, g_fit = −2c (printed — a drag-free arc has g_fit = the zone's g).
        def jump_peak(secs):
            s0 = xr.fresh(0.3); y0 = s0["origin"][1]; xr.trace = []; tap_a(); peak = y0; t0 = time.time(); t_land = None; v0 = 0.0
            while time.time() - t0 < secs:
                xr.poll(); b = xr.last["body"]; y = xr.last["origin"][1]; peak = max(peak, y)
                if b["vel"][1] > v0: v0 = b["vel"][1]
                if t_land is None and time.time() - t0 > 0.3 and y <= y0 + 0.02 and b["on_ground"]: t_land = time.time() - t0
                time.sleep(0.01)
            tr = xr.trace; xr.trace = None
            pts = [(d["frame"] / float(d.get("hz", 90)), d["origin"][1] - y0) for d in tr if d["origin"][1] > y0 + 0.03]
            for d in tr: peak = max(peak, d["origin"][1])
            air = None; gfit = None
            if len(pts) >= 4:
                t_m = pts[0][0]; P = [(t - t_m, y) for t, y in pts]
                S = [sum(t ** k for t, _ in P) for k in range(5)]; Y = [sum(y * t ** k for t, y in P) for k in range(3)]
                M = [[S[0], S[1], S[2]], [S[1], S[2], S[3]], [S[2], S[3], S[4]]]
                def det(m): return (m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) - m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0])
                                    + m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]))
                dm = det(M)
                if abs(dm) > 1e-12:
                    a, bb, cc = [det([[Y[r] if k == j else M[r][k] for k in range(3)] for r in range(3)]) / dm for j in range(3)]
                    disc = bb * bb - 4 * cc * a
                    if cc < 0 and disc > 0: air = math.sqrt(disc) / -cc; gfit = -2 * cc
            print("   jump fit (%s Hz ticks): %d airborne samples, g_fit %s, air %s s (wall-clock landing %s s)" % (tr[-1].get("hz") if tr else "?", len(pts), round(gfit, 3) if gfit else None, round(air, 3) if air else None, t_land), flush=True)
            return peak - y0, t_land, v0, air
        out_p = node_pt("ForceFields", [-3.0, 0.0, 3.2])["at"]; in_p = node_pt("ForceFields", [-3.0, 0.0, 0.0])["at"]
        s = origin([out_p[0], 0.0, out_p[2]]); g_out = s["grav"]
        h_out, t_out, v_out, air_out = jump_peak(1.6)
        s = origin([in_p[0], 0.0, in_p[2]], settle=2.0); g_in = s["grav"]
        h_in, t_in, v_in, air_in = jump_peak(8.0)
        print("moon: gravity outside %.2f inside %.2f; tap jump %.2f m (%.2f s, take-off %.2f m/s, air %s s) outside vs %.2f m (%s s, take-off %.2f m/s, air %s s) inside"
              % (g_out, g_in, h_out, t_out or -1, v_out, air_out, h_in, t_in, v_in, air_in), flush=True)
        check("M1 the PLAYER's gravity is the Moon's inside the zone (1.62 ± 0.05) and Earth's outside (9.81 ± 0.1)",
              abs(g_in - 1.62) < 0.05 and abs(g_out - 9.81) < 0.1, "in %.3f out %.3f" % (g_in, g_out))
        # the take-off speed is XR Tools' jump_velocity 3.0 m/s on both (the same legs; whether real take-off speed rises in low g
        # is UNSURE — physics says the same push nets more, parabolic-flight jumps measured LESS take-off energy)
        JV = 3.0
        aph_in = 1.62 * air_in ** 2 / 8 if air_in else 0; aph_out = 9.81 * air_out ** 2 / 8 if air_out else 0
        check("M2 the jump is a true ballistic arc: apex = g·t²/8 for its own air time, Moon and Earth (±12 %%): %.2f / %.2f m" % (aph_in, aph_out),
              h_out > 0.15 and aph_in > 0 and abs(h_in - aph_in) <= 0.12 * aph_in and abs(h_out - aph_out) <= 0.12 * aph_out + 0.02,
              "Moon %.2f m vs %.2f, Earth %.2f m vs %.2f (apex by v²/2g at 3.0 m/s: %.2f / %.2f)" % (h_in, aph_in, h_out, aph_out, JV ** 2 / 3.24, JV ** 2 / 19.62))
        check("M4 HANG TIME is 2v/g (±12 %%): Moon %.2f s, Earth %.2f s for the 3.0 m/s take-off — ×6.06 (Young's Apollo 16 salute: 1.17 m/s → 1.45 s)" % (2 * JV / 1.62, 2 * JV / 9.81),
              air_in is not None and air_out is not None and abs(air_in - 2 * JV / 1.62) <= 0.12 * 2 * JV / 1.62 and abs(air_out - 2 * JV / 9.81) <= 0.12 * 2 * JV / 9.81 + 0.03,
              "air Moon %s s, Earth %s s" % (air_in, air_out))
        edge_in = node_pt("ForceFields", [-3.0, 0.0, 1.0])["at"]; edge_out = node_pt("ForceFields", [-3.0, 0.0, 2.3])["at"]
        g1 = origin([edge_in[0], 0.0, edge_in[2]], settle=1.0)["grav"]; g2 = origin([edge_out[0], 0.0, edge_out[2]], settle=1.0)["grav"]
        check("M3 the boundary is the zone's edge: 1.0 m from the centre = Moon, 2.3 m (body clear of the 1.6 m wall) = Earth",
              abs(g1 - 1.62) < 0.05 and abs(g2 - 9.81) < 0.1, "1.0 m: %.2f, 2.3 m: %.2f" % (g1, g2))
        # M5: momentum is hard to stop — grip is μ·g (stone 0.75 × 1.62 = 1.2 m/s²): walk from the zone's edge across it, let go
        def walk_stop(start_local, toward_local, secs):
            a = node_pt("ForceFields", start_local)["at"]; b = node_pt("ForceFields", toward_local)["at"]
            d = sub(b, a); n = math.sqrt(dot(d, d)); d = [c / n for c in d]
            origin([a[0], 0.0, a[2]], yaw=math.atan2(-d[0], -d[2]), settle=2.0)
            with R.edit(): R.ctrl[0].stick = [0.0, 1.0]; R.ctrl[0].b["thumbstick_touch"] = True
            time.sleep(secs)
            s = xr.fresh(0.0); v1 = math.hypot(s["body"]["vel"][0], s["body"]["vel"][2]); p1 = s["body"]["pos"]; g = s["grav"]
            with R.edit(): R.ctrl[0].stick = [0.0, 0.0]; R.ctrl[0].b["thumbstick_touch"] = False
            t0 = time.time()
            while time.time() - t0 < 3.0: s = xr.fresh(0.05)
            slide = dot(sub(s["body"]["pos"], p1), d)
            return v1, slide, g
        vm, sm, gm = walk_stop([-3.0, 0.0, 1.25], [-3.0, 0.0, -1.0], 1.0)
        ve, se, ge = walk_stop([-3.0, 0.0, 3.4], [-3.0, 0.0, 6.0], 1.0)
        dm = vm ** 2 / (2 * max(sm, 1e-3)); de = ve ** 2 / (2 * max(se, 1e-3))
        print("moon walk: %.2f m/s, slid %.2f m (decel %.2f m/s², g %.2f) | earth: %.2f m/s, slid %.2f m (decel %.2f)" % (vm, sm, dm, gm, ve, se, de), flush=True)
        check("M5 on the Moon you can't stop fast: grip is μ·g = 0.75·1.62 = 1.2 m/s² (±35 %), vs ≥ 4 m/s² on Earth's stone",
              abs(dm - 1.215) <= 0.35 * 1.215 and de >= 4.0 and gm < 2.0, "Moon %.2f, Earth %.2f m/s²" % (dm, de))
        check("M6 …and you walk at the slippery-floor pace for that grip (μ_eq 0.122 ⇒ 1.05 m/s) at most, not Earth's 3 m/s",
              0.8 <= vm <= 1.15, "%.2f m/s after 1 s of full stick" % vm)


    def ice():
        MU, G = 0.08, 9.81                                   # Surfaces "ice" walk μ (Hsu et al. 2016: boots on WET ice avg 0.08)
        VCAP = 1.4 * (0.58 + (MU - 0.06) / 0.08 * 0.21)     # (bug pass 7) MEASURED pace by μ (Surfaces.WALK_FRAC) = 0.89 m/s
        def lane(i, z0=0.6):
            x = -5.2 + i * -0.8
            a = node_pt("PhysicsPlayground", [x, 0.03, -2.0 + z0])
            b = node_pt("PhysicsPlayground", [x, 0.03, -2.0 + 4.6])["at"]
            d = sub(b, a["at"]); n = math.sqrt(dot(d, d)); d = [c / n for c in d]
            return a["at"], d, math.atan2(-d[0], -d[2])
        def along(s, d): return dot(s["body"]["vel"], d)
        def stick(y):
            with R.edit(): R.ctrl[0].stick = [0.0, y]; R.ctrl[0].b["thumbstick_touch"] = y != 0.0
        def coast(d, p1, secs=4.0):
            t0 = time.time(); t_stop = None
            while time.time() - t0 < secs:
                s = xr.fresh(0.05)
                if t_stop is None and math.hypot(s["body"]["vel"][0], s["body"]["vel"][2]) < 0.05: t_stop = time.time() - t0
            return dot(sub(s["body"]["pos"], p1), d), t_stop
        def lane_run(i, secs=1.0):
            a, d, yaw = lane(i)
            s = origin([a[0], 0.05, a[2]], yaw=yaw, settle=2.0)
            ground = s["ground"]; p0 = s["body"]["pos"]
            stick(1.0); time.sleep(secs)
            s = xr.fresh(0.0); v1 = math.hypot(s["body"]["vel"][0], s["body"]["vel"][2]); p1 = s["body"]["pos"]
            stick(0.0)
            slide, t_stop = coast(d, p1)
            return {"ground": ground, "v1": v1, "slide": slide, "t_stop": t_stop, "walked": dot(sub(p1, p0), d)}
        st = lane_run(0); ic = lane_run(1, secs=2.0)        # (bug pass 7) 2 s: at μ·g = 0.78 m/s² the 0.89 cap takes 1.1 s to reach
        print("lanes: stone %s | ice %s" % (st, ic), flush=True)
        check("I0 the lanes report their surfaces under the player (stone, ice)", st["ground"] == "stone" and ic["ground"] == "ice",
              "%s / %s" % (st["ground"], ic["ground"]))
        dec = lambda r: r["v1"] ** 2 / (2 * max(r["slide"], 1e-3))
        check("I1 stone walks as before: full speed within 1 s (≥ 2.0 m/s), stops ≥ 4× harder than ice (XR Tools' drag)",
              st["v1"] >= 2.0 and dec(st) >= 4 * dec(ic), "v %.2f m/s, slide %.2f m, decel %.1f vs ice %.2f m/s²" % (st["v1"], st["slide"], dec(st), dec(ic)))
        check("I2 ice: a full stick walks only at the MEASURED slippery-floor pace %.2f m/s (0.75–1.0 after 2 s; Earth stone 3 m/s)" % VCAP,
              0.75 <= ic["v1"] <= 1.0, "v %.2f m/s" % ic["v1"])
        exp = ic["v1"] ** 2 / (2 * MU * G)
        check("I3 ice: let go and you SLIDE to a stop over v²/2μg (±30 %% + 3 cm; %.2f m expected)" % exp, abs(ic["slide"] - exp) <= 0.3 * exp + 0.03,
              "slide %.2f m (v²/2μg = %.2f), stopped after %s s" % (ic["slide"], exp, ic["t_stop"]))
        # I4: you WALKED onto the ice at a normal pace (1.4 m/s) and stop trying: the real stopping distance for μ 0.08
        a, d, yaw = lane(1, z0=0.4)
        origin([a[0], 0.05, a[2]], yaw=yaw, settle=1.5)
        p1 = xr.fresh(0.1)["body"]["pos"]
        W.cmd(cmd="body", pos=[p1[0], p1[1] + 0.02, p1[2]], yaw=yaw, vel=[c * 1.4 for c in d]); time.sleep(0.05)
        p1 = xr.fresh(0.0)["body"]["pos"]
        slide4, t4 = coast(d, p1, secs=5.0)
        exp4 = 1.4 ** 2 / (2 * MU * G)
        check("I4 walking onto the ice at 1.4 m/s you slide %.2f m to a stop (v²/2μg, μ = 0.08 wet ice) ±20 %%" % exp4, abs(slide4 - exp4) <= 0.2 * exp4,
              "slid %.2f m in %s s (theory %.2f m in %.2f s)" % (slide4, t4, exp4, 1.4 / (MU * G)))
        # I5: turning back — full stick forward 3 s, then full stick BACK: the reversal is friction-limited (stone: near instant)
        # (bug pass 5) the ice time is the BRAKING time on the game's physics clock: v0 / the slope of a line fitted through the
        # samples on the braking ramp (0.9·v0 > v > 0.05). The wall-clock time from "stick back" to the first probe line
        # showing v ≤ 0 also counted the sim's input latency + the 15 Hz probe spacing: 0.87 vs 0.97 s for the same ramp
        # (band 0.96 — I5 failed 1 in 5). Wall-clock kept for stone (it stops within a sample or two) and printed for ice.
        def reverse(i):
            a, d, yaw = lane(i, z0=1.2)
            origin([a[0], 0.05, a[2]], yaw=yaw, settle=1.5)
            stick(1.0); time.sleep(3.0 if i == 1 else 1.0)
            v0 = along(xr.fresh(0.0), d); xr.trace = []; stick(-1.0); t0 = time.time(); t_zero = None
            while time.time() - t0 < 3.0:
                s = xr.fresh(0.02)
                if along(s, d) <= 0.0: t_zero = time.time() - t0; break
            stick(0.0); xr.fresh(1.5)
            tr = xr.trace; xr.trace = None
            ramp = [(q["frame"] / float(q.get("hz", 90)), along(q, d)) for q in tr]
            ramp = [(t, v) for t, v in ramp if 0.05 < v < 0.9 * v0]
            t_brake = None
            if len(ramp) >= 3:
                n_ = len(ramp); mt = sum(t for t, _ in ramp) / n_; mv = sum(v for _, v in ramp) / n_
                sl = sum((t - mt) * (v - mv) for t, v in ramp) / max(sum((t - mt) ** 2 for t, _ in ramp), 1e-12)
                if sl < 0: t_brake = v0 / -sl
            return v0, t_zero, t_brake, len(ramp)
        v0s, ts, _, _ = reverse(0); v0i, ti, tbi, nri = reverse(1)
        exp5 = v0i / (MU * G)
        check("I5 turning round on ice takes v/μg to even stop going forward (%.2f s ±35 %%); on stone ≤ 0.35 s" % exp5,
              tbi is not None and abs(tbi - exp5) <= 0.35 * exp5 and ts is not None and ts <= 0.35,
              "ice %.2f m/s → 0: braking %s s on the game clock (%d ramp samples; wall-clock incl. input lag %s s) · stone %.2f m/s → 0 in %s s" % (
                  v0i, round(tbi, 3) if tbi else None, nri, ti, v0s, ts))


    def seesaw():
        gx = node_pt("JointGarden", [0, 0, 0])["basis"][0]
        end = node_pt("JointGarden", [1.6, 0.62, 0.6 + 1.0])["at"]; far = node_pt("JointGarden", [1.6, 0.62, 0.6 - 1.0])["at"]
        p0 = pose("jg_seesaw")
        d = sub(far, end); n = math.sqrt(dot(d, d)); d = [c / n for c in d]
        origin([end[0], end[1] + 0.05, end[2]], yaw=math.atan2(-d[0], -d[2]), settle=0.2)
        worst_axis = 0.0; worst_piv = 0.0; tilts = []; vmax = 0.0; tr = []

        def sample(secs):
            nonlocal worst_axis, worst_piv, vmax
            t0 = time.time()
            while time.time() - t0 < secs:
                pp = pose("jg_seesaw")
                if pp is None: continue
                ax = pp["basis"][0]
                worst_axis = max(worst_axis, math.degrees(math.acos(max(-1.0, min(1.0, abs(dot(ax, gx)))))))
                worst_piv = max(worst_piv, D(pp["at"], p0["at"]))
                zc = pp["basis"][2]; tilts.append(math.degrees(math.asin(max(-1.0, min(1.0, zc[1])))))
                s = xr.last; vmax = max(vmax, abs(s["body"]["vel"][1])); tr.append(s["body"]["pos"])
                if len(tilts) % 6 == 1:
                    print("   seesaw t+%.1f tilt %.1f° axis %.2f° pivot %.3f m freeze %s wc %s | me %s on_ground %s" % (
                        time.time() - t0, tilts[-1], math.degrees(math.acos(max(-1.0, min(1.0, abs(dot(ax, gx)))))), D(pp["at"], p0["at"]),
                        pp.get("freeze"), pp.get("wc"), [round(x, 2) for x in s["body"]["pos"]], s["body"]["on_ground"]), flush=True)
        sample(2.5)
        n1 = len(tr)
        tilt_end = tilts[-1] if tilts else 0.0
        with R.edit(): R.ctrl[0].stick = [0.0, 0.45]; R.ctrl[0].b["thumbstick_touch"] = True
        sample(1.3)
        with R.edit(): R.ctrl[0].stick = [0.0, 0.0]; R.ctrl[0].b["thumbstick_touch"] = False
        n2 = len(tr)
        sample(2.5)
        # (bug pass 1 #6) standing still on the tilted plank I stay put: the second half of each standing window
        def hdrift(a, b): return math.hypot(tr[b - 1][0] - tr[a][0], tr[b - 1][2] - tr[a][2]) if b - 1 > a else 0.0
        d1 = hdrift(n1 // 2, n1); d2 = hdrift(n2 + (len(tr) - n2) // 2, len(tr))
        print("seesaw: hinge-axis error ≤ %.2f°, pivot drift ≤ %.3f m, tilt on the near end %.1f° → after crossing %.1f° (range %.1f..%.1f), |v_y| ≤ %.2f" % (
            worst_axis, worst_piv, tilt_end, tilts[-1] if tilts else 0, min(tilts or [0]), max(tilts or [0]), vmax), flush=True)
        check("S1 standing on one end tips it (≥ 10°)", abs(tilt_end) >= 10.0, "%.1f°" % tilt_end)
        check("S2 walking across: the plank turns ONLY about its hinge axis (its X stays the garden's X, ≤ 2°)", worst_axis <= 2.0, "%.2f°" % worst_axis)
        check("S3 …its pivot stays on the fulcrum (≤ 2 cm) and it stays within its stops (|tilt| ≤ 17°)",
              worst_piv <= 0.02 and max(abs(t) for t in tilts) <= 17.0, "%.3f m, %.1f°" % (worst_piv, max(abs(t) for t in tilts)))
        check("S5 standing still on the tilted (16°) plank I don't creep (≤ 3 cm over ~1.2 s, both ends)", max(d1, d2) <= 0.03,
              "near end %.3f m, far end %.3f m" % (d1, d2))
        check("S4 …it tips the other way once I'm across, and doesn't fling me (|v_y| ≤ 1.5 m/s)",
              tilts and (tilts[-1] * tilt_end < 0) and vmax <= 1.5, "end %.1f° vs start %.1f°, v_y %.2f" % (tilts[-1] if tilts else 0, tilt_end, vmax))


    def flag():
        rest_hands()
        stand = node_pt("ForceFields", [0.15 + 0.5, 0.0, 0.75 + 0.75])["at"]
        flag_c = node_pt("ForceFields", [0.15 + 0.6, 2.0, 0.75])["at"]
        fwd = sub(node_pt("ForceFields", [0.65, 0, 0.75])["at"], stand); n = math.hypot(fwd[0], fwd[2]); fwd = [fwd[0] / n, 0, fwd[2] / n]
        origin([stand[0], 0.0, stand[2]], yaw=math.atan2(-fwd[0], -fwd[2]), settle=2.0)
        c0 = mark("cloth", cmd="cloth", name="Flag", near=flag_c)
        tgt = c0["nearest"]
        print("flag: centre", c0["centre"], "nearest point to", flag_c, "is", tgt, "(y %.2f m — reachable ≤ ~2.2)" % tgt[1], flush=True)
        check("F0 the flag has a point a standing adult can reach (≤ 2.2 m)", tgt[1] <= 2.2, "lowest reachable near point y %.2f" % tgt[1])
        # strike (bug pass 2 #3, 10-27). The flag swings round its pole: its face pointed along the old FIXED strike line in
        # one run (normal·dir 0.95) and edge-on in the next (0.03), and it never stops circling (≈ 0.33 m/s, still ~0.14 m/s
        # with the breeze, the blower AND cloth.gd all off — an open engine-side bug), so its centre moved 8–16 cm in 0.4 s
        # by itself: the old "centre moved ≥ 3 cm" passed in 6 of 6 runs where the hand never touched it (0 points pushed)
        # and only the push count decided. The sweep also added a WORLD direction to the STAGE controller (40° off: the
        # hand grazed or missed). Now: F1 = a slap aimed at the flag's FACE (its current normal) through its centre meets it
        # in the breeze; F1b = "a slap THROWS cloth" measured where it can be: a hanging BANNER (at rest to ≤ 4 mm / 0.4 s,
        # measured) — the points in the hand's path move ≥ 3 cm along the slap and ≥ 3× what they drift in 0.4 s without a hand
        # (5 runs: 10–13 cm vs 0.3–1.6 cm).
        def strike(name, cen, nd, track=False):
            palm_to(1, sub(cen, [nd[0] * 0.3, 0, nd[2] * 0.3])); time.sleep(0.3)
            pa = W.fresh(0.0)["hands"][1]["palm"]; pb = add(pa, [nd[0] * 0.6, 0, nd[2] * 0.6])
            m0 = mark("cloth", cmd="cloth", name=name, seg=[pa, pb], seg_r=0.10)
            hit = m0.get("seg_idx", [])
            drift = 0.0
            if track:                                                     # control: the same points, no hand, 0.4 s
                ca = mark("cloth", cmd="cloth", name=name, track=hit); time.sleep(0.4); cb = mark("cloth", cmd="cloth", name=name, track=hit)
                drift = D(ca["track_mean"], cb["track_mean"])
            t0 = mark("cloth", cmd="cloth", name=name, track=hit)
            y = xr.fresh(0.0)["yaw"]; cy, sy = math.cos(y), math.sin(y)
            ns = [cy * nd[0] - sy * nd[2], 0.0, sy * nd[0] + cy * nd[2]]
            steps = 22; base = list(R.ctrl[1].pos)
            for k in range(steps + 1):
                with R.edit(): R.ctrl[1].pos = [base[0] + ns[0] * 0.6 * k / steps, base[1], base[2] + ns[2] * 0.6 * k / steps]
                time.sleep(0.011)
            pe = W.fresh(0.0)["hands"][1]["palm"]
            time.sleep(0.15)
            m1 = mark("cloth", cmd="cloth", name=name, track=hit)
            d_hit = dot(sub(m1["track_mean"], t0["track_mean"]), nd)
            print("   %s strike: palm went %.2f m along the slap (%.2f off); %d points in its path moved %.3f m along it (control drift %.3f); %d pushes" % (
                name, dot(sub(pe, pa), nd), D(sub(pe, pa), [dot(sub(pe, pa), nd) * nd[0], 0, dot(sub(pe, pa), nd) * nd[2]]), len(hit), d_hit, drift,
                m1["touched"] - m0["touched"]), flush=True)
            palm_to(1, sub(cen, [nd[0] * 0.5, 0, nd[2] * 0.5]), it=1)        # the hand comes back out
            return d_hit, drift, m1["touched"] - m0["touched"], len(hit)
        cm = mark("cloth", cmd="cloth", name="Flag", normal=True)
        nrm = cm["normal"]; nd = [nrm[0], 0.0, nrm[2]]; nl = math.hypot(nd[0], nd[2])
        nd = [nd[0] / nl, 0.0, nd[2] / nl] if nl > 0.2 else list(fwd)
        if dot(nd, fwd) < 0: nd = [-nd[0], 0.0, -nd[2]]                     # away from me
        print("   flag face · my old fixed strike line %.2f" % abs(dot(nrm, fwd)), flush=True)
        _, _, pushed, _ = strike("Flag", cm["centre"], nd)
        check("F1 a hand slapped at the fan flag's face in the breeze (2.5 m/s) meets it: points were pushed", pushed > 0, "points pushed %d" % pushed)
        # F1b on a hanging banner (PhysicsPlayground Banner_-3: 0.85 × 1.7 m, bottom edge 1.9 m — slap its lower part)
        rest_hands()
        bc = node_pt("PhysicsPlayground", [-3.0, 2.05, -3.75])["at"]; bst = node_pt("PhysicsPlayground", [-3.0, 0.0, -3.05])["at"]
        fb = [bc[0] - bst[0], 0.0, bc[2] - bst[2]]; nb = math.hypot(fb[0], fb[2]); fb = [fb[0] / nb, 0.0, fb[2] / nb]
        origin([bst[0], 0.0, bst[2]], yaw=math.atan2(-fb[0], -fb[2]), settle=2.5)
        d_hit, drift, pushed, nh = strike("Banner_-3", bc, fb, track=True)
        check("F1b …and a slap THROWS cloth (a hanging banner: the points in the hand's path move ≥ 3 cm along the slap, ≥ 3× their drift without a hand)",
              d_hit >= 0.03 and d_hit >= 3.0 * drift and pushed > 0 and nh > 0, "%.3f m along the slap (%d points), control drift %.3f m / 0.4 s, %d pushes" % (d_hit, nh, drift, pushed))
        rest_hands(); origin([stand[0], 0.0, stand[2]], yaw=math.atan2(-fwd[0], -fwd[2]), settle=2.0)
        rest_hands(); time.sleep(2.5)
        # grip INTO the sheet: the palm at its centre (it flutters ±10 cm in the breeze — a single point darts away from a
        # hand aimed at it; the middle of the sheet is always on it, the way a real hand closes on a flapping flag)
        c2 = mark("cloth", cmd="cloth", name="Flag"); tgt = c2["centre"]
        palm_to(1, tgt, it=2)
        cn = mark("cloth", cmd="cloth", name="Flag", near=W.fresh(0.0)["hands"][1]["palm"])
        print("   flag grip: palm → nearest cloth point %.3f m at the squeeze" % cn["nearest_d"], flush=True)
        n_in = len(xr.events)
        with R.edit(): R.ctrl[1].squeeze = 1.0
        time.sleep(0.4)
        xr.poll(); print("   inputs:", [(e["side"], e["name"], e["on"]) for e in xr.events[n_in:]][:6], flush=True)
        g1 = mark("cloth", cmd="cloth", name="Flag", near=tgt)
        check("F2 grip on the flag holds a bit of it", g1["held"] > 0, "held points %s" % g1["held"])
        pulled = add(tgt, [-fwd[0] * 0.25, -0.2, -fwd[2] * 0.25]); palm_to(1, pulled, it=2); time.sleep(0.5)
        g2 = mark("cloth", cmd="cloth", name="Flag", near=W.fresh(0.1)["hands"][1]["palm"])
        check("F3 …and it follows the hand (pulled 32 cm: the cloth is still in my hand, ≤ 6 cm)", g2["held"] > 0 and g2["nearest_d"] <= 0.06,
              "nearest cloth point %.3f m from the palm" % g2["nearest_d"])
        with R.edit(): R.ctrl[1].squeeze = 0.0
        time.sleep(0.5)
        g3 = mark("cloth", cmd="cloth", name="Flag", near=tgt)
        check("F4 let go = it's free again (no held points)", g3["held"] == 0, "held %s" % g3["held"])

    def look():
        """L  SLIME LOOK (§6 "linked spheres rather than cohesive dripping viscous material"): a still of the runny slime
        at rest and pulled 16 cm by a closed hand — the slime-green pixels must be ONE body (a necking strand), not beads"""
        rest_hands()
        bl = mark("slime", cmd="slime")["blobs"]; c = bl.get("slime_runny")
        if not check("L0 the runny slime is in the world", c is not None, str(bl)):
            return
        origin([c[0], 0.0, c[2] + 0.55], yaw=0.0, settle=2.0)
        s = W.fresh(0.2)

        def shot(path):
            st = xr.fresh(0.1); o = [st["head"][0], st["origin"][1], st["head"][2]]
            cc = mark("slime", cmd="slime")["blobs"]["slime_runny"]
            m = mark("shot", timeout=15, cmd="shot", path=path, at=sub(add(cc, [0.0, 0.22, 0.32]), o), look=sub(cc, o), size=[480, 360], fov=40)
            return m is not None and os.path.exists(path)

        def blobs(path):
            from PIL import Image
            im = Image.open(path).convert("RGB"); W_, H_ = im.size; px = im.load()
            green = set()
            for y in range(H_):
                for x in range(W_):
                    r, g, b = px[x, y]
                    if g > 110 and g > 1.35 * r and g > 1.25 * b: green.add((x, y))
            comps = []; seen = set()
            for p0 in green:
                if p0 in seen: continue
                stack = [p0]; seen.add(p0); n = 0
                while stack:
                    x, y = stack.pop(); n += 1
                    for q in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                        if q in green and q not in seen: seen.add(q); stack.append(q)
                comps.append(n)
            comps.sort(reverse=True)
            return len(green), comps[:5]
        run = os.path.join(os.path.dirname(os.path.abspath(__file__)), "run")
        ok1 = shot(run + "/slime_rest.png"); n1, c1 = blobs(run + "/slime_rest.png") if ok1 else (0, [])
        # grab it with the right hand and pull 16 cm up + out
        palm_to(1, add(c, [0.0, 0.01, 0.0])); time.sleep(0.2)
        with R.edit(): R.ctrl[1].squeeze = 1.0
        time.sleep(0.4)
        palm_to(1, add(c, [0.06, 0.16, 0.04]), it=2); time.sleep(0.5)
        ok2 = shot(run + "/slime_pulled.png"); n2, c2 = blobs(run + "/slime_pulled.png") if ok2 else (0, [])
        with R.edit(): R.ctrl[1].squeeze = 0.0
        print("slime stills: rest %d green px, components %s | pulled %d px, components %s (run/slime_*.png)" % (n1, c1, n2, c2), flush=True)
        check("L1 at rest the slime renders as ONE glossy body (largest green region ≥ 90 % of the slime pixels)",
              n1 > 300 and c1 and c1[0] >= 0.9 * n1, "%d px, regions %s" % (n1, c1))
        check("L2 pulled by a hand it STRETCHES as one body (a strand, not a row of beads: largest region ≥ 85 %)",
              n2 > 300 and c2 and c2[0] >= 0.85 * n2, "%d px, regions %s" % (n2, c2))

    ONLY = os.environ.get("XRMECH_ONLY", "PMISFL")
    # ================================================================ P: PUNCH ≠ GRAB
    rest_hands()
    if "P" in ONLY: punch()
    if "M" in ONLY: moon()
    if "I" in ONLY: ice()
    if "S" in ONLY: seesaw()
    if "F" in ONLY: flag()
    if "L" in ONLY: look()
    xr.close()


if __name__ == "__main__":
    try:
        main()
    finally:
        os.system("bash %s/xr_down.sh" % os.path.dirname(os.path.abspath(__file__)))
    sys.exit(1 if summary() else 0)

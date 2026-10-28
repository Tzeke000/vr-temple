#!/usr/bin/env python3
"""xr_mech.py — GRAB + MECHANISMS against a simulated headset (10-27, Zeke+Vale field-test spec §3/§6), real Touch input.

    python3 xr_mech.py            (~4 min)      vr.sh xr mech

  P  PUNCH ≠ GRAB (§3 "trigger held while punching auto-grabs any object"): a fist with the trigger ALREADY squeezed that
     arrives at a crate fast (punch) or slowly never grabs it; a fresh squeeze on it does (also a squeeze just before
     it arrives — sloppy timing still grabs)
  M  MOON GRAVITY moves the PLAYER too (§6): body gravity 1.62 inside / 9.81 outside (+ the boundary), a tap jump goes
     ~6× higher inside (same take-off speed, h = v²/2g)
  I  ICE (§6 "player walks identically on ice and stone"): full stick for 1 s on the STONE lane vs the ICE lane —
     stone gets to walking speed and stops dead; ice is traction-limited (≤ μ·g) and slides to a stop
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
        def jump_peak(secs):
            s0 = xr.fresh(0.3); y0 = s0["origin"][1]; tap_a(); peak = y0; t0 = time.time(); t_land = None
            while time.time() - t0 < secs:
                xr.poll(); y = xr.last["origin"][1]; peak = max(peak, y)
                if t_land is None and time.time() - t0 > 0.3 and y <= y0 + 0.02 and xr.last["body"]["on_ground"]: t_land = time.time() - t0
                time.sleep(0.02)
            return peak - y0, t_land
        out_p = node_pt("ForceFields", [-3.0, 0.0, 3.2])["at"]; in_p = node_pt("ForceFields", [-3.0, 0.0, 0.0])["at"]
        s = origin([out_p[0], 0.0, out_p[2]]); g_out = s["grav"]
        h_out, t_out = jump_peak(1.6)
        s = origin([in_p[0], 0.0, in_p[2]], settle=2.0); g_in = s["grav"]
        h_in, t_in = jump_peak(5.5)
        print("moon: gravity outside %.2f inside %.2f; tap jump %.2f m (%.2f s) outside vs %.2f m (%s s) inside" % (g_out, g_in, h_out, t_out or -1, h_in, t_in), flush=True)
        check("M1 the PLAYER's gravity is the Moon's inside the zone (1.62 ± 0.05) and Earth's outside (9.81 ± 0.1)",
              abs(g_in - 1.62) < 0.05 and abs(g_out - 9.81) < 0.1, "in %.3f out %.3f" % (g_in, g_out))
        check("M2 the same tap jump goes ~6× higher on the Moon (ratio 4.5–7.5; h = v²/2g, 9.81/1.62 = 6.06)",
              h_out > 0.15 and 4.5 <= h_in / max(h_out, 1e-3) <= 7.5, "%.2f m vs %.2f m (×%.1f)" % (h_in, h_out, h_in / max(h_out, 1e-3)))
        edge_in = node_pt("ForceFields", [-3.0, 0.0, 1.0])["at"]; edge_out = node_pt("ForceFields", [-3.0, 0.0, 2.3])["at"]
        g1 = origin([edge_in[0], 0.0, edge_in[2]], settle=1.0)["grav"]; g2 = origin([edge_out[0], 0.0, edge_out[2]], settle=1.0)["grav"]
        check("M3 the boundary is the zone's edge: 1.0 m from the centre = Moon, 2.3 m (body clear of the 1.6 m wall) = Earth",
              abs(g1 - 1.62) < 0.05 and abs(g2 - 9.81) < 0.1, "1.0 m: %.2f, 2.3 m: %.2f" % (g1, g2))


    def ice():
        def lane_run(i):
            x = -5.2 + i * -0.8
            a = node_pt("PhysicsPlayground", [x, 0.03, -2.0 + 0.6])
            b = node_pt("PhysicsPlayground", [x, 0.03, -2.0 + 4.6])["at"]
            d = sub(b, a["at"]); n = math.sqrt(dot(d, d)); d = [c / n for c in d]
            yaw = math.atan2(-d[0], -d[2])
            s = origin([a["at"][0], 0.05, a["at"][2]], yaw=yaw, settle=2.0)
            ground = s["ground"]; p0 = s["body"]["pos"]
            with R.edit(): R.ctrl[0].stick = [0.0, 1.0]; R.ctrl[0].b["thumbstick_touch"] = True
            time.sleep(1.0)
            s = xr.fresh(0.0); v1 = math.hypot(s["body"]["vel"][0], s["body"]["vel"][2]); p1 = s["body"]["pos"]
            with R.edit(): R.ctrl[0].stick = [0.0, 0.0]; R.ctrl[0].b["thumbstick_touch"] = False
            t0 = time.time(); t_stop = None
            while time.time() - t0 < 4.0:
                s = xr.fresh(0.05)
                if t_stop is None and math.hypot(s["body"]["vel"][0], s["body"]["vel"][2]) < 0.05: t_stop = time.time() - t0
            slide = dot(sub(s["body"]["pos"], p1), d)
            return {"ground": ground, "v1": v1, "slide": slide, "t_stop": t_stop, "walked": dot(sub(p1, p0), d)}
        st = lane_run(0); ic = lane_run(1)
        print("lanes: stone %s | ice %s" % (st, ic), flush=True)
        check("I0 the lanes report their surfaces under the player (stone, ice)", st["ground"] == "stone" and ic["ground"] == "ice",
              "%s / %s" % (st["ground"], ic["ground"]))
        dec = lambda r: r["v1"] ** 2 / (2 * max(r["slide"], 1e-3))
        check("I1 stone walks as before: full speed within 1 s (≥ 2.0 m/s), stops ≥ 4× harder than ice (XR Tools' drag)",
              st["v1"] >= 2.0 and dec(st) >= 4 * dec(ic), "v %.2f m/s, slide %.2f m, decel %.1f vs ice %.2f m/s²" % (st["v1"], st["slide"], dec(st), dec(ic)))
        check("I2 ice: traction-limited start — after 1 s of full stick ≤ μ·g·t + slack (0.08·9.81 → ≤ 1.0 m/s, > 0.4)",
              0.4 < ic["v1"] <= 1.0, "v %.2f m/s" % ic["v1"])
        check("I3 ice: you SLIDE to a stop (≥ 0.25 m, ≈ v²/2μg) instead of stopping dead", ic["slide"] >= 0.25,
              "slide %.2f m (v²/2μg = %.2f), stopped after %s s" % (ic["slide"], ic["v1"] ** 2 / (2 * 0.08 * 9.81), ic["t_stop"]))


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

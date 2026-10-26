#!/usr/bin/env python3
"""xr_ik.py [--stress] [--csv F] — ARM / WRIST JOINT SWEEP on my real avatar IK, in VR against the simulated headset (Monado).

Both controllers are walked through 10 positions × 6 orientations (60 poses, mirrored left/right) around a standing
player; for every pose the game reports (avatar_body.joint_report, from the FINAL skeleton pose) elbow flex, elbow
hinge error, forearm roll, wrist twist, wrist flex/deviation, where the elbow points, and the hand↔palm gap.
Asserts anatomical limits over the whole sweep (see LIMITS) and prints the worst poses.  `python3 xr_ik.py [--csv F]`
Config: Touch controllers WITHOUT a palm pose (= Zeke's SteamVR path: palms from the grip pose).
"""
import json
import math
import sys
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
from xrlib import XR, check, summary, quat_axis_angle, quat_mul  # noqa: E402

# right-hand positions RELATIVE TO THE RIGHT SHOULDER (≈ 0.17, 1.43, +0.05 in stage space for a 1.74 m player),
# then scaled by K so they sit inside this avatar's reach (my bundled avatars reach ~0.5 m shoulder→palm; a 1.74 m
# human ~0.6 m — poses beyond reach are a PROPORTION mismatch, reported separately as `overreach`); left mirrors x
SHOULDER = (0.17, 1.40, 0.05)       # (head at 1.62 = a 1.74 m player)
K = 0.80
REL = {"rest_low": (0.06, -0.48, -0.20), "chest": (0.03, -0.13, -0.38), "reach_fwd": (0.03, -0.03, -0.58),
       "overhead": (0.08, 0.55, -0.12), "side_out": (0.52, -0.03, -0.08), "across": (-0.32, -0.13, -0.36),
       "face": (-0.07, 0.17, -0.30), "low_side": (0.18, -0.50, -0.06), "holster": (0.10, -0.45, 0.02),
       "high_fwd": (0.03, 0.37, -0.45)}
POS = {k: (SHOULDER[0] + v[0] * K, SHOULDER[1] + v[1] * K, SHOULDER[2] + v[2] * K) for k, v in REL.items()}
# controller orientations (right hand; the left mirrors): roll = about the controller's forward (−Z) axis
ORI = {"neutral": [], "pronate80": [((0, 0, 1), 80)], "supinate80": [((0, 0, 1), -80)],
       "pitch_up45": [((1, 0, 0), 45)], "pitch_down45": [((1, 0, 0), -45)], "yaw_in45": [((0, 1, 0), 45)]}
LIMITS = {  # metric: (lo, hi) degrees / unit — anatomy + skinning tolerance
    "wrist_twist": (-60, 60), "forearm_roll": (-80, 80), "elbow_hinge_err": (0, 25), "elbow_flex": (0, 150),
    "wrist_flex": (-75, 80), "elbow_in": (-1, 0.6)}
# the hand must MATCH the controller, so where a pose is beyond this avatar's wrist the bend shows — those two are judged
# on the 95th percentile (regression guards; measured 10-25: old chain bend 76.5 / dev 65.8, new 81 / 73 incl. eye solve)
P95 = {"wrist_bend": 85.0, "wrist_dev": 76.0}


BASE = [((1, 0, 0), 60)]     # Touch grip pose of a relaxed hand: handle 60° up ⇒ palm pose level, fingers forward


def mat_to_quat(m):  # m = 3x3 rows
    tr = m[0][0] + m[1][1] + m[2][2]
    if tr > 0:
        S = math.sqrt(tr + 1.0) * 2
        return ((m[2][1] - m[1][2]) / S, (m[0][2] - m[2][0]) / S, (m[1][0] - m[0][1]) / S, 0.25 * S)
    if m[0][0] > m[1][1] and m[0][0] > m[2][2]:
        S = math.sqrt(1.0 + m[0][0] - m[1][1] - m[2][2]) * 2
        return (0.25 * S, (m[0][1] + m[1][0]) / S, (m[0][2] + m[2][0]) / S, (m[2][1] - m[1][2]) / S)
    if m[1][1] > m[2][2]:
        S = math.sqrt(1.0 + m[1][1] - m[0][0] - m[2][2]) * 2
        return ((m[0][1] + m[1][0]) / S, 0.25 * S, (m[1][2] + m[2][1]) / S, (m[0][2] - m[2][0]) / S)
    S = math.sqrt(1.0 + m[2][2] - m[0][0] - m[1][1]) * 2
    return ((m[0][2] + m[2][0]) / S, (m[1][2] + m[2][1]) / S, 0.25 * S, (m[1][0] - m[0][1]) / S)


def natural_q(side, p):
    """HUMAN-PLAUSIBLE relaxed grip at position p: fingers (palm −Z) halfway between 'along the arm' and 'forward',
    thumb up (palm X ≈ +X for both hands per the OpenXR convention), as a GRIP pose (palm = grip ∘ R_x(−60°))"""
    sh = (SHOULDER[0] * (1 if side == 1 else -1), SHOULDER[1], SHOULDER[2])
    d = [p[i] - sh[i] for i in range(3)]
    n = math.sqrt(sum(x * x for x in d)) or 1.0
    d = [x / n for x in d]
    f = [0.5 * d[0], 0.5 * d[1], 0.5 * d[2] - 0.5]
    n = math.sqrt(sum(x * x for x in f)) or 1.0
    f = [x / n for x in f]
    z = [-x for x in f]
    xw = [1.0, 0.0, 0.0]
    k = sum(xw[i] * z[i] for i in range(3))
    x = [xw[i] - z[i] * k for i in range(3)]
    n = math.sqrt(sum(v * v for v in x)) or 1.0
    x = [v / n for v in x]
    y = [z[1] * x[2] - z[2] * x[1], z[2] * x[0] - z[0] * x[2], z[0] * x[1] - z[1] * x[0]]
    m = [[x[0], y[0], z[0]], [x[1], y[1], z[1]], [x[2], y[2], z[2]]]     # columns x, y, z
    return quat_mul(mat_to_quat(m), quat_axis_angle((1, 0, 0), 60))      # palm → grip


def quat_for(side, ops, p=None):
    if p is not None:           # natural: start from the human-plausible grip at p, variations in the palm's frame
        q = natural_q(side, p)
        q = quat_mul(q, quat_axis_angle((1, 0, 0), -60))                # into the palm frame
        for axis, deg in ops:
            ax = list(axis)
            if side == 0 and ax[0] == 0:
                deg = -deg
            q = quat_mul(q, quat_axis_angle(ax, deg))
        return quat_mul(q, quat_axis_angle((1, 0, 0), 60))              # back to grip
    q = (0.0, 0.0, 0.0, 1.0)
    for axis, deg in BASE + ops:
        ax = list(axis)
        if side == 0:                      # mirror across the YZ plane: axes flip x, angles of y/z rotations flip
            if ax[0] == 0:
                deg = -deg
        q = quat_mul(q, quat_axis_angle(ax, deg))
    return q


def qrot(q, v):
    x, y, z, w = q
    vq = quat_mul(quat_mul(q, (v[0], v[1], v[2], 0.0)), (-x, -y, -z, w))
    return vq[:3]


def nlerp(a, b, t):
    if sum(a[i] * b[i] for i in range(4)) < 0:
        b = tuple(-x for x in b)
    q = [a[i] + (b[i] - a[i]) * t for i in range(4)]
    n = math.sqrt(sum(x * x for x in q)) or 1.0
    return tuple(x / n for x in q)


MODE = "natural"


def main():
    global MODE
    MODE = "stress" if "--stress" in sys.argv else "natural"
    print("pose set: %s" % ("STRESS (fingers forward everywhere — twist/hinge only; wrist bend is inherent)" if MODE == "stress"
                            else "NATURAL (fingers along the arm, thumb up, then ±45/80° variations)"), flush=True)
    csv = sys.argv[sys.argv.index("--csv") + 1] if "--csv" in sys.argv else None
    xr = XR(ctrl="touch", no_palm=True, secs=300)
    R = xr.r
    s = xr.wait(lambda s: s["left"]["aim"] and s["t"] > 4.0 and s["left"].get("joints"), 60)
    if not check("IK sweep: game up with my avatar", s is not None):
        xr.close(); return
    time.sleep(2.5)
    rows = []

    def move_to(pos_r, q_r, q_l, secs=0.45, steps=9):
        """a HUMAN move: controllers glide there (nlerp), not teleport — the IK keeps continuity like it will in play"""
        p0r, p0l = list(R.ctrl[1].pos), list(R.ctrl[0].pos)
        q0r, q0l = R.ctrl[1].rot, R.ctrl[0].rot
        for k in range(1, steps + 1):
            t = k / steps
            with R.edit():
                R.ctrl[1].pos = [p0r[i] + (pos_r[i] - p0r[i]) * t for i in range(3)]
                R.ctrl[0].pos = [p0l[i] + ((-pos_r[0] if i == 0 else pos_r[i]) - p0l[i]) * t for i in range(3)]
                R.ctrl[1].rot = nlerp(q0r, q_r, t)
                R.ctrl[0].rot = nlerp(q0l, q_l, t)
            time.sleep(secs / steps)

    for pn, p in POS.items():
        for on, ops in ORI.items():
            pr = (p[0] + 0.01, p[1], p[2])
            pl = (-p[0], p[1], p[2])
            nat = MODE == "natural"
            move_to(pr, quat_for(1, [], pr if nat else None), quat_for(0, [], pl if nat else None))   # via the relaxed grip
            move_to(pr, quat_for(1, ops, pr if nat else None), quat_for(0, ops, pl if nat else None))
            st = xr.fresh(0.35)
            for side in ("left", "right"):
                j = dict(st[side].get("joints", {}))
                b = st[side]["bones"]
                j["gap"] = round(math.dist(b["Hand"]["pos"], st[side]["palm_pos"]), 4)
                rows.append(dict(pose=pn, ori=on, side=side, **j))
    # HEAD → NECK → SPINE: look around with the hands resting; no single joint should take most of the look, and the
    # avatar's head must stay on the headset (others see my head where my voice is)
    move_to((0.20, 1.10, -0.30), quat_for(1, [], (0.21, 1.10, -0.30)), quat_for(0, [], (-0.20, 1.10, -0.30)))
    looks = {"ahead": [], "yaw_l30": [((0, 1, 0), 30)], "yaw_r30": [((0, 1, 0), -30)], "down60": [((1, 0, 0), -60)],
             "up30": [((1, 0, 0), 30)], "tilt20": [((0, 0, 1), 20)], "down45_yaw30": [((0, 1, 0), 30), ((1, 0, 0), -45)]}
    heads = []
    for ln, ops in looks.items():
        q = (0.0, 0.0, 0.0, 1.0)
        for axis, deg in ops:
            q = quat_mul(q, quat_axis_angle(axis, deg))
        # a real head turns about the NECK, so the headset moves too: eyes 10 cm above + 8 cm in front of the pivot
        eo = (0.0, 0.10, -0.08)
        piv = (0.0, 1.62 - eo[1], 0.0 - eo[2])
        with R.edit():
            R.head_rot = q
            R.head_pos = [piv[i] + qrot(q, eo)[i] for i in range(3)]
        st = xr.fresh(0.8)
        sp = st.get("spine", {})
        if not sp:
            continue
        off = [sp["eye_pos"][i] - st["head"][i] for i in range(3)]
        joints = {k: v for k, v in sp.items() if k != "eye_pos"}
        heads.append((ln, joints, off))
        print("  look %-13s joints %s  avatar eyes − headset %s" % (ln, joints, [round(x, 3) for x in off]), flush=True)
    with R.edit():
        R.head_rot = (0.0, 0.0, 0.0, 1.0); R.head_pos = [0.0, 1.62, 0.0]
    xr.close()
    if heads:
        worst = max((max(j.values()), ln) for ln, j, _ in heads)
        total = {ln: sum(j.values()) for ln, j, _ in heads}
        check("SPINE: no single joint takes > 60%% of a look (worst %s %.1f°)" % (worst[1], worst[0]),
              all(max(j.values()) <= 0.6 * max(sum(j.values()), 1e-3) + 2.0 for ln, j, _ in heads if ln != "ahead"),
              "; ".join("%s max %.0f of %.0f" % (ln, max(j.values()), total[ln]) for ln, j, _ in heads))
        hz = max(math.hypot(o[0], o[2]) for _, _, o in heads)
        above = max(o[1] for _, _, o in heads)
        check("SPINE: avatar EYES on the headset horizontally while looking around (≤ 1 cm)", hz <= 0.01, "max %.3f m" % hz)
        low = min(o[1] for _, _, o in heads)
        check("SPINE: eyes never above the headset, ≤ 12 cm below it (old chain: 23 cm looking down 60°)", above <= 0.01 and low >= -0.12,
              "vertical eyes−headset per look %s (a gap only where staying standing caps the hips)" % [round(o[1], 3) for _, _, o in heads])
    if csv:
        keys = ["pose", "ori", "side"] + list(LIMITS) + ["elbow_up", "gap", "overreach"]
        with open(csv, "w") as f:
            f.write(",".join(keys) + "\n")
            for r in rows:
                f.write(",".join(str(r.get(k, "")) for k in keys) + "\n")
    # the hand stays on the palm (IK reaches) except where the target is out of reach
    gaps = [r["gap"] for r in rows]
    g0 = sorted(gaps)[len(gaps) // 2]
    off = [r for r in rows if abs(r["gap"] - g0) > 0.03 and r.get("overreach", 0) <= 0.01]
    check("IK sweep: hand stays on the controller (gap within 3 cm of median %.3f m)" % g0, len(off) <= 4,
          "%d/%d poses off: %s" % (len(off), len(rows), [(r["pose"], r["ori"], r["side"], r["gap"]) for r in off][:6]))
    over = [r for r in rows if r.get("overreach", 0) > 0.01]
    print("poses beyond this avatar's reach (excluded from joint limits): %d of %d %s" % (len(over), len(rows), sorted({r["pose"] for r in over})))
    for m, (lo, hi) in LIMITS.items():
        if MODE == "stress" and m.startswith("wrist_") and m != "wrist_twist":
            continue
        vals = [(r.get(m, 0.0), r) for r in rows if m in r and r.get("overreach", 0) <= 0.01]
        bad = [(v, r) for v, r in vals if v < lo or v > hi]
        mx = max(vals, key=lambda x: abs(x[0])) if vals else (0, {})
        check("IK sweep: %s within [%s, %s]" % (m, lo, hi), not bad,
              "worst %.1f at %s/%s/%s; %d of %d outside" % (mx[0], mx[1].get("pose"), mx[1].get("ori"), mx[1].get("side"), len(bad), len(vals)))
    for m, lim in P95.items():
        if MODE == "stress":
            continue
        v = sorted(abs(r.get(m, 0.0)) for r in rows if r.get("overreach", 0) <= 0.01)
        p95 = v[int(len(v) * 0.95)] if v else 0.0
        check("IK sweep: %s p95 ≤ %.0f°" % (m, lim), p95 <= lim, "p95 %.1f°, max %.1f°" % (p95, v[-1] if v else 0))
    # chicken wings: with the hand BELOW the shoulder the elbow must not point up
    low = [r for r in rows if r["pose"] not in ("overhead", "high_fwd", "face") and "elbow_up" in r]
    wings = [r for r in low if r["elbow_up"] > 0.5]
    check("IK sweep: no elbow-up 'chicken wing' with hands below the shoulder (elbow_up ≤ 0.5)", not wings,
          "%d of %d: %s" % (len(wings), len(low), [(r["pose"], r["ori"], r["side"], r["elbow_up"]) for r in wings][:6]))
    # symmetry: left vs right of the same pose should mirror (twist signs may flip, magnitudes match)
    by = {}
    for r in rows:
        by.setdefault((r["pose"], r["ori"]), {})[r["side"]] = r
    asym = max(abs(abs(v["left"].get("wrist_twist", 0)) - abs(v["right"].get("wrist_twist", 0))) for v in by.values())
    check("IK sweep: left/right mirror (|wrist twist| differs ≤ 8°)", asym <= 8.0, "max diff %.1f°" % asym)
    print("\nper-metric p50 / p95 / max |value|:")
    for m in list(LIMITS) + list(P95):
        v = sorted(abs(r.get(m, 0.0)) for r in rows if r.get("overreach", 0) <= 0.01) or [0.0]
        print("  %-16s %6.1f %6.1f %6.1f" % (m, v[len(v) // 2], v[int(len(v) * 0.95)], v[-1]))
    v = sorted(r.get("elbow_up", 0.0) for r in rows)
    print("  elbow_up (signed, +1 = straight up)  p50 %.2f  p95 %.2f  max %.2f" % (v[len(v) // 2], v[int(len(v) * 0.95)], v[-1]))
    summary()


if __name__ == "__main__":
    main()

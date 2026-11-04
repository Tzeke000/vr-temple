# analysis for irisarms.py: a probe dump (one line per observer frame) → jitter numbers
import math

def _v(a): return [float(x) for x in a]
def sub(a, b): return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
def add(a, b): return [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
def mul(a, k): return [a[0] * k, a[1] * k, a[2] * k]
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
def norm(a): return math.sqrt(dot(a, a))
def unit(a):
    n = norm(a); return [a[0] / n, a[1] / n, a[2] / n] if n > 1e-9 else [0.0, 0.0, 0.0]
def lerp(a, b, f): return [a[i] + (b[i] - a[i]) * f for i in range(3)]

def parse(path):
    F = []
    for ln in open(path):
        if not ln.endswith("\n"): break           # (bootspam-1104) the viewer is KILLED mid-write: its last frame can be cut off
        parts = [p.strip() for p in ln.split("|")]  #   ("… | U 0.0 0.23") → a 2-number point crashed eyeclear E1 (IndexError)
        fr = {"t": float(parts[0]), "o": _v(parts[1].split())}
        for p in parts[2:]:
            tok = p.split()
            if tok[0] == "B":
                b = _v(tok[1:]); fr["B"] = [b[0:3], b[3:6], b[6:9]]         # basis columns x, y, z
            else:
                xs = _v(tok[1:]); fr[tok[0]] = [xs[i:i + 3] for i in range(0, len(xs), 3)] if tok[0] != "T" else [xs]
        F.append(fr)
    return F

def to_world(fr, q):
    B = fr["B"]; return add(fr["o"], add(add(mul(B[0], q[0]), mul(B[1], q[1])), mul(B[2], q[2])))
def to_local(fr, w):
    B = fr["B"]; return [dot(B[0], w), dot(B[1], w), dot(B[2], w)]

def old_sides(pts_world, samples=26):
    """the frame the OLD _draw built (world UP reference, flips at |t·UP| = 0.95), per sample"""
    seg = [norm(sub(pts_world[i + 1], pts_world[i])) for i in range(len(pts_world) - 1)]
    L = sum(seg)
    def at(s):
        s = max(0.0, min(L, s))
        for i, d in enumerate(seg):
            if s <= d or i == len(seg) - 1: return lerp(pts_world[i], pts_world[i + 1], s / d if d > 1e-9 else 0.0)
            s -= d
    out = []; prev = None
    for k in range(samples):
        u = k / (samples - 1)
        c = at(u * L); c2 = at(min(u * L + 0.01, L))
        t = unit(sub(c2, c)) if norm(sub(c2, c)) > 1e-5 else [0, 0, -1]
        side = cross(t, [0, 1, 0]) if abs(t[1]) < 0.95 else cross(t, [1, 0, 0])
        if prev is not None: side = unit(lerp(unit(sub(side, mul(t, dot(side, t)))), prev, 0.7))
        else: side = unit(side)
        prev = side; out.append(side)
    return out

def _ang(a, b): return math.degrees(math.acos(max(-1.0, min(1.0, dot(unit(a), unit(b))))))

def analyse(path):
    F = parse(path)
    if len(F) < 20: return {"fps": 0, "summary": {"frames": len(F)}}
    dur = F[-1]["t"] - F[0]["t"]; fps = (len(F) - 1) / dur if dur > 0 else 0
    w = max(3, int(round(0.2 * fps)) | 1); h = w // 2
    arms = {}; twists = []
    for k in "LRUD":
        n = len(F[0][k])
        hf = []; d2 = []; ext = 0.0; rev = 0; mov = 0; chat = 0
        for i in range(1, n):
            xs = [fr[k][i] for fr in F]
            res = []
            for j in range(h, len(xs) - h):
                m = [sum(xs[jj][c] for jj in range(j - h, j + h + 1)) / w for c in range(3)]
                res.append(norm(sub(xs[j], m)))
            hf.append(math.sqrt(sum(r * r for r in res) / len(res)) * 1000.0)
            dd = [norm(add(sub(xs[j + 1], mul(xs[j], 2.0)), xs[j - 1])) for j in range(1, len(xs) - 1)]
            d2.append(math.sqrt(sum(x * x for x in dd) / len(dd)) * 1000.0)
            last_rev = -99
            for j in range(1, len(xs) - 1):                  # BUZZ: a moving node that reverses direction frame to frame
                a1 = sub(xs[j], xs[j - 1]); a2 = sub(xs[j + 1], xs[j])
                if norm(a1) > 0.0005 and norm(a2) > 0.0005:
                    mov += 1
                    if dot(a1, a2) < -0.5 * norm(a1) * norm(a2):
                        rev += 1
                        # CHATTER: back again within 3 frames = a buzz, not a swing (the tip node is the network hand
                        # pose itself — its ~1 mm chord-vs-arc zigzag between 30 Hz snapshots isn't the cable's)
                        if j - last_rev <= 3 and i < n - 1: chat += 1
                        last_rev = j
            lo = [min(x[c] for x in xs) for c in range(3)]; hi = [max(x[c] for x in xs) for c in range(3)]
            ext = max(ext, norm(sub(hi, lo)) * 1000.0)
        # the drawn wire bundle's frame, frame to frame (head frame) — new code dumps it ("S"+k), old code: rebuilt here
        tw = []
        prev = None
        for fr in F:
            if ("S" + k) in fr: sides = fr["S" + k]
            else: sides = [to_local(fr, s) for s in old_sides([to_world(fr, q) for q in fr[k]])]
            if prev is not None: tw += [_ang(a, b) for a, b in zip(sides, prev)]
            prev = sides
        twists += tw; tw.sort()
        arms[k] = {"hf_rms_mm_max": round(max(hf), 3), "hf_rms_mm_mean": round(sum(hf) / len(hf), 3),
                   "d2_rms_mm": round(max(d2), 3), "range_mm": round(ext, 1),
                   "moving_pct": round(100.0 * mov / max(1, (len(F) - 2) * (n - 1)), 1), "reversal_pct": round(100.0 * rev / max(1, mov), 2),
                   "reversals_per_node_s": round(rev / max(1e-6, (n - 1) * dur), 3), "chatter_per_node_s": round(chat / max(1e-6, (n - 1) * dur), 3),
                   "twist_p99_deg": round(tw[int(len(tw) * 0.99)], 3), "twist_max_deg": round(tw[-1], 2)}
    twists.sort()
    us = sorted(fr["T"][0][0] for fr in F if "T" in fr) if any("T" in fr for fr in F) else [0]
    summ = {"frames": len(F), "fps": round(fps, 1), "drive_us_median": us[len(us) // 2], "drive_us_p95": us[int(len(us) * 0.95)],
            "hf_max_mm": max(a["hf_rms_mm_max"] for a in arms.values()),
            "hf_LR_mm": max(arms["L"]["hf_rms_mm_max"], arms["R"]["hf_rms_mm_max"]),
            "hf_UD_mm": max(arms["U"]["hf_rms_mm_max"], arms["D"]["hf_rms_mm_max"]),
            "d2_max_mm": max(a["d2_rms_mm"] for a in arms.values()),
            "twist_p99_deg": round(twists[int(len(twists) * 0.99)], 3), "twist_max_deg": round(twists[-1], 2),
            "sway_ud_mm": max(arms["U"]["range_mm"], arms["D"]["range_mm"]),
            "LR_moving_pct": max(arms["L"]["moving_pct"], arms["R"]["moving_pct"]),
            "reversal_pct_max": max(a["reversal_pct"] for a in arms.values()),
            "reversals_per_node_s": max(a["reversals_per_node_s"] for a in arms.values()),
            "chatter_per_node_s": max(a["chatter_per_node_s"] for a in arms.values()),
            "twist_LR_max_deg": max(arms["L"]["twist_max_deg"], arms["R"]["twist_max_deg"])}
    return {"fps": fps, "arms": arms, "summary": summ}

def settle(path, snaps):
    """after each head snap: seconds until every L/R node moves < 0.5 mm/frame (head frame) for 5 frames; the worst"""
    F = parse(path); worst = 0.0
    for ts in snaps:
        fr = [f for f in F if ts <= f["t"] <= ts + 1.9]
        if len(fr) < 10: continue
        quiet = 0; t_set = None
        for j in range(1, len(fr)):
            mv = max(norm(sub(fr[j][k][i], fr[j - 1][k][i])) for k in "LR" for i in range(len(fr[j][k])))
            if mv < 0.0005:
                quiet += 1
                if quiet >= 5 and t_set is None: t_set = fr[j - 4]["t"] - ts
            else: quiet = 0; t_set = None
        worst = max(worst, t_set if t_set is not None else 9.9)
    return round(worst, 3)

if __name__ == "__main__":
    import sys, json
    print(json.dumps(analyse(sys.argv[1]), indent=1))

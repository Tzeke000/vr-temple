# THE IRON-STRAPPED CHEST (10-31, Zeke 10-29 00:36: "sword stab into the wood+metal chest sticks ✅ — but the SOUNDS are wrong:
# they don't match wood vs metal; metal = a glancing clang"). Its body was ONE "wood" surface. A held dagger stabbed square
# into the chest's front: K1 on an IRON strap → glances with a metal clang/scrape and does NOT go in; K2 on bare OAK → sticks,
# wood_stab. Points come from props/chest/chest_metal.json's triangles: where a head-on ray's first surface is iron / oak over the
# blade's whole 3 cm footprint.
import socket, json, time, math, os
s = socket.create_connection(("127.0.0.1", 7795), timeout=10); f = s.makefile()
def c(d): s.sendall((json.dumps(d) + "\n").encode()); return json.loads(f.readline())
def at(p): return c({"cmd": "propat", "prop": p})
def dot(a, b): return sum(a[i] * b[i] for i in range(3))
def cross(a, b): return [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]
def norm(a): n = math.sqrt(dot(a, a)); return [x / n for x in a]
def add(a, b, k=1.0): return [a[i] + b[i] * k for i in range(3)]
def euler_yxz(bx, by, bz):
    m12 = bz[1]
    if abs(m12) < 0.9999: return [math.degrees(math.asin(-m12)), math.degrees(math.atan2(bz[0], bz[2])), math.degrees(math.atan2(bx[1], by[1]))]
    if m12 <= -0.9999: return [90.0, math.degrees(math.atan2(by[0], bx[0])), 0.0]
    return [-90.0, -math.degrees(math.atan2(by[0], bx[0])), 0.0]
def rot_pointing(d):
    by = [-x for x in norm(d)]; side = [0, 1, 0] if abs(by[1]) < 0.9 else [1, 0, 0]
    bx = norm(add(side, by, -dot(side, by))); bz = cross(bx, by); return euler_yxz(bx, by, bz)
time.sleep(1.0)
T = {}
F = c({"cmd": "nodexf", "path": "Relics/ChestBody"}); O, X, Y, Z = F["o"], F["x"], F["y"], F["z"]
def W(p): return [O[i] + X[i] * p[0] + Y[i] * p[1] + Z[i] * p[2] for i in range(3)]
# (the map is test DATA here — the project before the fix has none, so look in the other checkouts too)
_cands = [os.environ.get("VR_PROJECT", ""), "/data/projects/vr_iris/project", "/data/projects/vr_iris/wt_vrleft_project", "/data/projects/vr_iris/wt_vrbugs_project"]
_map = json.load(open(next(os.path.join(d, "props/chest/chest_metal.json") for d in _cands if d and os.path.exists(os.path.join(d, "props/chest/chest_metal.json")) and '"tri"' in open(os.path.join(d, "props/chest/chest_metal.json")).read())))
# (vrleft 10-31) points by what you SEE head-on, not by triangle centroids: a ray straight in (−Z) hits the frontmost
# triangle; a point counts only if the blade's whole 3 cm footprint (centre + 4 rays 1.5 cm out) meets the same material.
# The centroid pick chose an "oak" triangle at x −0.036 that lies 5 cm BEHIND the centre strap's edge (the strap is what
# you'd hit there).
import numpy as np
_T = np.array([t[:9] for t in _map["tri"]], dtype=float).reshape(-1, 3, 3); _F = np.array([t[9] for t in _map["tri"]])
_A = _T[:, 0]; _E1 = _T[:, 1] - _A; _E2 = _T[:, 2] - _A
def first_hit(x, y):
    o = np.array([x, y, 0.6]); d = np.array([0.0, 0.0, -1.0])
    P = np.cross(d, _E2); det = (_E1 * P).sum(1); ok = np.abs(det) > 1e-12; inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    S = o - _A; u = (S * P).sum(1) * inv; Q = np.cross(S, _E1); v = (Q * d).sum(1) * inv; t = (_E2 * Q).sum(1) * inv
    m = ok & (u >= 0) & (u <= 1) & (v >= 0) & (u + v <= 1) & (t > 0)
    if not m.any(): return None
    i = np.where(m)[0][np.argmin(t[m])]; return 0.6 - t[i], int(_F[i])
def pick(flag):
    best = None
    for y in np.arange(0.22, 0.34, 0.01):                         # (above the stone plinth in front)
        for x in np.arange(-0.30, 0.301, 0.01):
            hs = [first_hit(x + dx, y + dy) for dx, dy in [(0, 0), (0.015, 0), (-0.015, 0), (0, 0.015), (0, -0.015)]]
            if all(h is not None and h[1] == flag for h in hs) and (best is None or abs(x) < abs(best[0]) - 1e-9):
                best = [round(float(x), 3), round(float(y), 3), round(float(hs[0][0]), 3), flag]
    return best
iron = pick(1); oak = pick(0)
print("front-face points (seen head-on): iron", iron, "oak", oak, flush=True)
INTO = [-z for z in Z]
def stab(p, v=8.0):
    tgt = W([p[0], p[1], p[2]]); frm = add(tgt, Z, 0.55)
    n0 = c({"cmd": "blade_sfx", "n": 12})["count"]
    c({"cmd": "place", "prop": "train_dagger", "at": frm, "rot": rot_pointing(INTO), "v": [0, 0, 0], "hands": 1, "unfreeze": True}); time.sleep(0.05)
    c({"cmd": "place", "prop": "train_dagger", "at": frm, "rot": rot_pointing(INTO), "v": [x * v for x in INTO], "hands": 1, "unfreeze": True})
    time.sleep(0.7)
    r = at("train_dagger").get("pierce", {}); h = c({"cmd": "blade_sfx", "n": 12})
    new = [e["cat"] for e in h["heard"][-(h["count"] - n0):]] if h["count"] > n0 else []
    ev = [(e.get("type"), e.get("mat")) for e in r.get("events", [])][-3:]
    c({"cmd": "kick", "prop": "train_dagger", "at": at("train_dagger")["at"], "j": [x * 40 for x in Z]}); time.sleep(0.6)
    return r, new, ev
if iron and oak:
    r1, s1, e1 = stab(iron); print("stab on IRON →", r1.get("stuck"), r1.get("mat"), s1, e1, flush=True)
    r2, s2, e2 = stab(oak); print("stab on OAK  →", r2.get("stuck"), r2.get("mat"), s2, e2, flush=True)
    T["K1 a stab on the chest's IRON strap doesn't go in and sounds like METAL (metal_clang/scrape, not wood)"] = not r1.get("stuck") and any(x.startswith("metal_") for x in s1) and not any(x.startswith("wood_") for x in s1)
    T["K2 a stab on the bare OAK still sticks, wood_stab"] = bool(r2.get("stuck")) and "wood_stab" in s2
else:
    T["K0 found an iron + an oak point on the chest front"] = False
print("RESULTS"); [print("PASS" if v else "FAIL", k) for k, v in T.items()]

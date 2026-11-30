"""THE SOLID CORE OF EACH STREET CAR (carhole-1105). build_cars_hd.py's collider is a SKIN: the car solidified 4 cm inward
and voxel-remeshed, i.e. a hollow shell, open wherever the source model is open (under the car). It fits what you see
(unit/car_fit_unit.gd) but nothing inside it is solid: a body that ends up inside a car (a teleport, a respawn, a web pull
through the glass) drops straight through to the street, and the hole audit's floor ray from any surface you can see
through the glass (the cabin floor of the SUV / pickup at ~1.15 m) finds no collider under it (vr.sh test holes H2, 11-05:
70 sink clusters on SUVs + pickups). The old box was a convex solid and had neither problem.

This fits axis-aligned BOXES strictly INSIDE the skin (≥ MARGIN from it on every side) — per 0.4 m slice along the car the
biggest one that fits — and writes them into <m>.col.json as "core": [{"c": [x, y, z], "size": [x, y, z]}, …] (Godot
coords). city_cars.gd CarLOD.core(model) makes them BoxShape3Ds next to the skin: the skin still decides where you touch the car (the core never reaches it), the core makes
the inside solid (Jolt pushes a body out of a convex shape, as it did out of the old box).
A point is INSIDE the car when it lies inside the skin seen along x, y AND z (air under the body or in a wheel arch fails
one); then every point of an 8 cm lattice through the box is re-checked: no ray along ±x ±y ±z from it escapes the car.
  tools_venv/bin/python tools/city_cars/car_core.py props/city_cars/hd [model ...]
"""
import json, os, sys
import numpy as np
import trimesh

MARGIN = 0.05        # m — the core stays this far inside the skin
GRID = 0.03          # m — envelope sampling


def load(path):
    d = json.load(open(path))
    a = np.array(d["faces"], float).reshape(-1, 3)
    return d, trimesh.Trimesh(vertices=a, faces=np.arange(len(a)).reshape(-1, 3), process=False)


def first_hits(mesh, O, d):
    """distance along d to the first skin hit from each origin (inf = none)"""
    D = np.tile(d, (len(O), 1))
    loc, ri, _ = mesh.ray.intersects_location(O, D, multiple_hits=False)
    t = np.full(len(O), np.inf); t[ri] = np.einsum("ij,ij->i", loc - O[ri], D[ri])
    return t


def envelope(mesh):
    """for each axis k, on a GRID lattice over the other two axes: [near, far] = where the skin starts seen from either
    side along k, pulled in by MARGIN (inf / -inf where a line misses the car). A point is INSIDE the car when it lies in
    that span along all three axes — air under the body or in a wheel arch fails one of them"""
    lo, hi = mesh.bounds[0] - 0.05, mesh.bounds[1] + 0.05
    ax = [np.arange(lo[i], hi[i] + GRID, GRID) for i in range(3)]
    span = {}
    for k in range(3):
        i, j = [a for a in range(3) if a != k]
        A, B = np.meshgrid(ax[i], ax[j], indexing="ij")
        O = np.zeros((A.size, 3)); O[:, i] = A.ravel(); O[:, j] = B.ravel()
        d = np.zeros(3); d[k] = 1.0
        O0 = O.copy(); O0[:, k] = lo[k]
        O1 = O.copy(); O1[:, k] = hi[k]
        span[k] = ((lo[k] + first_hits(mesh, O0, d)).reshape(A.shape) + MARGIN,
                   (hi[k] - first_hits(mesh, O1, -d)).reshape(A.shape) - MARGIN)
    return ax, span


def runs(ok):
    """[start, end) of the longest run of True"""
    best = (0, 0); s = None
    for i, v in enumerate(list(ok) + [False]):
        if v and s is None:
            s = i
        elif not v and s is not None:
            if i - s > best[1] - best[0]:
                best = (s, i)
            s = None
    return best


SLICE = 0.4          # m — one box per slice along the car's length: together they follow its profile


def fit(mesh):
    """per SLICE along z: the biggest box, centred in x (the cars are symmetric), that lies INSIDE along all three axes
    for every line through it → [(b0, b1)] (slices nothing fits in are skipped)"""
    ax, span = envelope(mesh)
    X, Y, Z = ax
    lo, hi = mesh.bounds
    cx = (lo[0] + hi[0]) * 0.5
    ny, fy = span[1]            # over (x, z)
    nx, fx = span[0]            # over (y, z)
    nz, fz = span[2]            # over (x, y)
    halfw = np.minimum(cx - nx, fx - cx)                       # (y, z): the widest centred half-width that fits
    out = []
    n = max(1, int(round((hi[2] - lo[2]) / SLICE)))
    edges = np.linspace(lo[2], hi[2], n + 1)
    for zs0, zs1 in zip(edges[:-1], edges[1:]):
        rz = (Z >= zs0 - GRID) & (Z <= zs1 + GRID)
        best = None
        for a in range(len(Y)):
            for b in range(a + 4, len(Y)):
                y0, y1 = Y[a], Y[b]
                ry = (Y >= y0 - GRID) & (Y <= y1 + GRID)
                hmax = halfw[np.ix_(ry, rz)].min()
                if hmax < 0.15:
                    break                                      # (taller only gets worse)
                for h in np.arange(hmax, 0.149, -0.03):
                    rx = (X >= cx - h - GRID) & (X <= cx + h + GRID)
                    if (ny[np.ix_(rx, rz)].max() <= y0 and fy[np.ix_(rx, rz)].min() >= y1
                            and nz[np.ix_(rx, ry)].max() <= zs0 and fz[np.ix_(rx, ry)].min() >= zs1):
                        v = 2 * h * (y1 - y0)
                        if best is None or v > best[0]:
                            best = (v, np.array([cx - h, y0, zs0]), np.array([cx + h, y1, zs1]))
                        break
        if best:
            out.append((best[1], best[2]))
    return out


def verify(mesh, b0, b1, step=0.08):
    """every point of a lattice through the box is enclosed: rays along ±x ±y ±z from it all hit the skin (none escapes to
    open air — the envelope already keeps the box MARGIN inside the OUTER surface; seats and the dash, which are part of
    the skin, may come closer from inside)"""
    g = [np.unique(np.append(np.arange(b0[i], b1[i], step), b1[i])) for i in range(3)]
    P = np.stack(np.meshgrid(*g, indexing="ij"), -1).reshape(-1, 3)
    ok = np.ones(len(P), bool)
    for d in np.vstack([np.eye(3), -np.eye(3)]):
        ok &= np.isfinite(first_hits(mesh, P, d))
    return int((~ok).sum()), len(P)


def main():
    out = sys.argv[1]
    names = sys.argv[2:] or sorted(f[:-9] for f in os.listdir(out) if f.endswith(".col.json"))
    for m in names:
        p = os.path.join(out, m + ".col.json")
        d, mesh = load(p)
        boxes = fit(mesh)
        if not boxes:
            print("[carcore] %s: NO core fits" % m); d.pop("core", None)
        else:
            for b0, b1 in boxes:
                nbad, n = verify(mesh, b0, b1)
                if nbad:
                    print("[carcore] %s: FAIL %d of %d lattice points of a core box are not inside the skin" % (m, nbad, n)); sys.exit(1)
            d["core"] = [{"c": [round(float(x), 4) for x in (b0 + b1) * 0.5], "size": [round(float(x), 4) for x in b1 - b0]} for b0, b1 in boxes]
            vol = sum(float(np.prod(b1 - b0)) for b0, b1 in boxes)
            print("[carcore] %s: %d core boxes, %.2f m³ (widths %s, y %s)" % (m, len(boxes), vol,
                  [round(float(b1[0] - b0[0]), 2) for b0, b1 in boxes], [(round(float(b0[1]), 2), round(float(b1[1]), 2)) for b0, b1 in boxes]))
        json.dump(d, open(p, "w"))


if __name__ == "__main__":
    main()

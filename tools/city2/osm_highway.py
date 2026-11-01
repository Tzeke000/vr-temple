"""INTERSTATE — a REAL interchange from OpenStreetMap → one compact JSON scripts/highway.gd builds from.
Map data © OpenStreetMap contributors, ODbL 1.0 (https://www.openstreetmap.org/copyright) — credited in CREDITS.txt.

  venv/bin/python -I osm_highway.py OSM.json OUT.json --lat LAT --lon LON [--size 800] [--name "…"] [--id ID]

Input: an Overpass dump from osm_fetch.py "majorroads" (motorway/trunk/primary… + links, `out body geom`: node ids AND
coordinates). Raw dumps stay OUTSIDE the repo (research/city2_osm/); only the derived JSON is committed.
Frame (same as osm_district.py): metres, x = east, z = SOUTH, origin = the square's centre, y = up (ground = 0).

WIDTHS (real, US): lanes × 3.66 m (12 ft); a 1-lane ramp is 4.9 m (16 ft, AASHTO: room to pass a stalled car);
shoulders motorway/trunk 3.0 m right + 1.2 m left, ramps 2.4 m + 1.2 m, streets 0.6 m gutters.
HEIGHTS (OSM has no elevations — only `layer` + `bridge`), solved on a graph of every way's nodes (OSM nodes + extra
nodes every ≤ 4 m) so two ways that share a node share its height:
  1. floor: a bridge way's nodes ≥ max(layer, 1) × 7.5 m (1.8 m deck + 5.7 m under it: US min clearance is 4.9 m/16 ft)
  2. crossings in plan (no shared node) between different (layer, bridge): the upper way's nodes over the lower one's
     footprint ≥ the lower deck + 7.5 m (so 3 stacked levels come out 0 / 7.5 / 15 m — layer × 7.5)
  3. grade cone: h(n) ≥ h(m) − g × |nm| along every edge — g = 4 % mainline (AASHTO interstate max on flat terrain),
     6 % ramps — this grows the approach embankments out of each bridge end
  4. smoothing (vertical curves instead of kinks), the floors re-applied, the cone again
  5. ties: two ramps splitting from / merging into each other share a height where they still overlap;
     2 → 5 repeated until nothing rises
Then each way is clipped to the square (± size/2 − 10 m) and gets:
  pts   [x, z, y, …] the deck's top at the centreline (y = h + 0.06: the asphalt stands 6 cm proud of the grass)
  f     a hex digit per point: 1 = left edge inside another ribbon (a gore/merge: no barrier, no edge line), 2 = right
        edge likewise, 4 = the centreline is under a higher-ranked ribbon (the start of a ramp lying on the mainline):
        sunk out of sight (no paint) so the two asphalt ribbons don't z-fight, 8 = still a little sunk (the sink fades
        out at 0.8 %), painted
piers       [[x, z, y_top, dx, dz, length]] every ~30 m where the deck is ≥ 4 m up, nudged off anything below
gantries    [{x, z, y, dx, dz, span, signs: [{off, w, text}]}] — overhead signs from the ramps' `destination` (a few)
crossings   [[x, z, upper way, lower way]] (indices into ways) for the clearance check
pad         [x, z] a ground spot ≥ 8 m off every ribbon + pier with the most elevated deck in view"""
import argparse, heapq, json, math
from collections import defaultdict
from shapely.geometry import LineString, Point, Polygon
from shapely.ops import unary_union
from shapely.strtree import STRtree

ap = argparse.ArgumentParser()
ap.add_argument("osm"); ap.add_argument("out")
ap.add_argument("--lat", type=float, required=True); ap.add_argument("--lon", type=float, required=True)
ap.add_argument("--size", type=float, default=800.0); ap.add_argument("--name", default="interchange")
ap.add_argument("--id", default="")
A = ap.parse_args()
KX = 111320.0 * math.cos(math.radians(A.lat)); KY = 110574.0
HALF = A.size * 0.5
CLIP = HALF - 10.0                  # centrelines end 10 m inside the square (a 25 m deck's edge still fits)
SOLVE = HALF + 400.0                # heights are solved over a wider area: a ramp leaving the square keeps its grade
STEP = 4.0                          # graph / output point spacing (m)
LANE = 3.66
DECK = 1.8                          # deck + girders
CLR = 7.5                           # deck top to deck top at a crossing (5.7 m clear under a 1.8 m deck)
LIFT = 0.06                         # asphalt above the grass
CF = 0.015                          # crossfall (scripts/highway.gd uses the same): needed to size the gore sink
CLS = {"motorway": "motorway", "trunk": "trunk", "motorway_link": "link", "trunk_link": "link",
       "primary": "street", "secondary": "street", "tertiary": "street"}
GRADE = {"motorway": 0.04, "trunk": 0.04, "link": 0.06, "street": 0.06}
RANK = {"motorway": 2, "trunk": 2, "link": 1, "street": 0}


def xz(p): return ((p["lon"] - A.lon) * KX, -(p["lat"] - A.lat) * KY)


def num(v, d=None):
    try: return float(str(v).split(";")[0].strip().split()[0])
    except Exception: return d


# ------------------------------------------------------------------ ways → graph (OSM nodes + ≤ 4 m sub-nodes)
osm = json.load(open(A.osm))
ways = []
pos = {}                             # node id → (x, z)
nid = -1
for e in osm["elements"]:
    t = e.get("tags", {}); cls = CLS.get(t.get("highway"))
    if cls is None or t.get("tunnel") in ("yes", "culvert") or t.get("area") == "yes": continue
    g = [xz(p) for p in e["geometry"]]
    if not any(abs(x) < SOLVE and abs(z) < SOLVE for x, z in g): continue
    nodes = list(e["nodes"])
    ow = t.get("oneway", "yes" if cls in ("motorway", "link") else "no")
    if ow == "-1": nodes.reverse(); g.reverse()
    oneway = ow in ("yes", "-1", "true", "1")
    lanes = int(num(t.get("lanes"), 0) or 0) or {"motorway": 2, "trunk": 2, "link": 1, "street": 2}[cls]
    if cls == "link":
        lw = 4.9 if lanes == 1 else lanes * LANE; sl, sr = 1.2, 2.4
    elif cls == "street":
        lw = lanes * LANE; sl = sr = 0.6
    else:
        lw = lanes * LANE; sl, sr = (1.2, 3.0) if oneway else (3.0, 3.0)
    seq = []
    for i, n in enumerate(nodes):
        pos[n] = g[i]
        if i:
            (ax, az), (bx, bz) = g[i - 1], g[i]
            k = max(1, math.ceil(math.hypot(bx - ax, bz - az) / STEP))
            for j in range(1, k):
                pos[nid] = (ax + (bx - ax) * j / k, az + (bz - az) * j / k); seq.append(nid); nid -= 1
        seq.append(n)
    try: layer = int(num(t.get("layer"), 0))
    except Exception: layer = 0
    ways.append({"id": e["id"], "cls": cls, "t": t, "seq": seq, "lanes": lanes, "oneway": oneway, "layer": layer,
                 "bridge": t.get("bridge") not in (None, "no"), "w": round(lw + sl + sr, 2), "sl": sl, "sr": sr})

adj = defaultdict(list)              # node → [(other, length, grade)]
for w in ways:
    s = w["seq"]; g = GRADE[w["cls"]]
    for a, b in zip(s, s[1:]):
        L = math.dist(pos[a], pos[b])
        adj[a].append((b, L, g)); adj[b].append((a, L, g))
lines = [LineString([pos[n] for n in w["seq"]]) for w in ways]
for w, ln in zip(ways, lines):        # arc length of each node along its way
    acc = [0.0]
    for a, b in zip(w["seq"], w["seq"][1:]): acc.append(acc[-1] + math.dist(pos[a], pos[b]))
    w["s"] = acc

# ------------------------------------------------------------------ crossings in plan (no shared node there)
crossings = []
tree = STRtree(lines)
for i, li in enumerate(lines):
    for j in tree.query(li):
        j = int(j)
        if j <= i: continue
        wi, wj = ways[i], ways[j]
        ki, kj = (wi["layer"], wi["bridge"]), (wj["layer"], wj["bridge"])
        if ki == kj: continue                                         # same level: an at-grade crossing / a merge
        inter = li.intersection(lines[j])
        if inter.is_empty: continue
        pts = [inter] if inter.geom_type == "Point" else [g for g in getattr(inter, "geoms", []) if g.geom_type == "Point"]
        shared = [pos[n] for n in set(wi["seq"]) & set(wj["seq"])]
        for p in pts:
            if any(math.dist((p.x, p.y), q) < 30.0 for q in shared): continue   # a ramp's own junction, not a crossing
            up, lo = (i, j) if ki > kj else (j, i)
            ta = lines[up].interpolate(lines[up].project(p) + 1.0); tb = lines[up].interpolate(max(0.0, lines[up].project(p) - 1.0))
            ua = lines[lo].interpolate(lines[lo].project(p) + 1.0); ub = lines[lo].interpolate(max(0.0, lines[lo].project(p) - 1.0))
            du = (ta.x - tb.x, ta.y - tb.y); dl = (ua.x - ub.x, ua.y - ub.y)
            sin = abs(du[0] * dl[1] - du[1] * dl[0]) / max(1e-6, math.hypot(*du) * math.hypot(*dl))
            crossings.append({"p": (p.x, p.y), "up": up, "lo": lo, "su": lines[up].project(p), "sl": lines[lo].project(p),
                              "half": min(60.0, (ways[lo]["w"] * 0.5 + ways[up]["w"] * 0.5 + 2.0) / max(sin, 0.25))})

# ------------------------------------------------------------------ heights: floors → cone → smooth → repeat
floor = defaultdict(float)
for w in ways:
    if w["bridge"]:
        for n in w["seq"]: floor[n] = max(floor[n], max(w["layer"], 1) * CLR)
h = {n: 0.0 for n in pos}


def cone():
    """raise every node to at least (a neighbour − grade × distance): Dijkstra on the max height"""
    q = [(-h[n], n) for n in h if h[n] > 0.0]
    heapq.heapify(q)
    while q:
        hn, n = heapq.heappop(q); hn = -hn
        if hn < h[n] - 1e-9: continue
        for m, L, g in adj[n]:
            v = hn - g * L
            if v > h[m] + 1e-6: h[m] = v; heapq.heappush(q, (-v, m))


def h_at(wi, s):
    w = ways[wi]; S = w["s"]; seq = w["seq"]
    lo, hi = 0, len(S) - 1
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if S[mid] <= s: lo = mid
        else: hi = mid
    t = 0.0 if S[hi] == S[lo] else min(1.0, max(0.0, (s - S[lo]) / (S[hi] - S[lo])))
    return h[seq[lo]] * (1 - t) + h[seq[hi]] * t


# ties: two ramps splitting from / merging into each other overlap for their first metres — there they
# must share a height, or one climbs out of the other's lanes on its retaining walls (a 1 m wall across a lane)
ties = []
crossed = {(c["up"], c["lo"]) for c in crossings} | {(c["lo"], c["up"]) for c in crossings}
node_ways = defaultdict(set)
for wi, w in enumerate(ways):
    for n in w["seq"]: node_ways[n].add(wi)
for wi, w in enumerate(ways):
    ends = {w["seq"][0], w["seq"][-1]}
    for e in ends:
        for wj in node_ways[e]:
            if wj == wi or w["cls"] != "link" or ways[wj]["cls"] != "link": continue
            if (wi, wj) in crossed: continue                           # (a loop over its own parent: tying them = a ratchet)
            lj = lines[wj]; half = ways[wj]["w"] * 0.5
            for n in w["seq"]:
                p = Point(pos[n])
                if p.distance(Point(pos[e])) > 80.0: continue
                if lj.distance(p) < half:
                    sj = lj.project(p); seq = ways[wj]["seq"]; S = ways[wj]["s"]
                    k = min(range(len(S)), key=lambda i: abs(S[i] - sj))
                    if seq[k] != n: ties.append((n, seq[k]))
print("ties", len(ties))

for it in range(40):
    for n in h: h[n] = max(h[n], floor[n])
    cone()
    for _ in range(25):                                               # vertical curves: relax, keep the floors
        nh = {}
        for n, nb in adj.items():
            if len(nb) < 2: continue
            avg = sum(h[m] for m, _, _ in nb) / len(nb)
            nh[n] = max(floor[n], 0.5 * h[n] + 0.5 * avg)
        h.update(nh)
    cone()
    raised = 0.0
    for c in crossings:
        lo_h = max(h_at(c["lo"], c["sl"] + d) for d in (-12, -6, 0, 6, 12))
        need = lo_h + CLR
        w = ways[c["up"]]
        for n, s in zip(w["seq"], w["s"]):
            if abs(s - c["su"]) <= c["half"] and floor[n] < need - 1e-3:
                raised = max(raised, need - floor[n]); floor[n] = need
    for a, b in (ties if it < 3 else []):                             # (then frozen: a tie + a crossing further along can
        top = max(h[a], h[b])                                         # form a cycle that would ratchet both up for ever)
        for n in (a, b):
            if floor[n] < top - 0.05: raised = max(raised, top - floor[n]); floor[n] = top
    print(f"height pass {it}: crossings + ties raised up to {raised:.2f} m")
    if raised < 0.05: break
for n in h: h[n] = max(h[n], floor[n])
cone()

# ------------------------------------------------------------------ ribbons (2D footprints) for gores / piers / pad
ribs = []
for w, ln in zip(ways, lines):
    ribs.append(ln.buffer(w["w"] * 0.5, cap_style="flat"))
rtree = STRtree(ribs)


def way_h(wi, x, z):
    return h_at(wi, lines[wi].project(Point(x, z)))


def inside_other(wi, x, z, y, dh, rank_min=None, through=False):
    """is (x, z) on another way's ribbon whose deck there is within dh of y (and ranked ≥ rank_min)?"""
    p = Point(x, z)
    for j in rtree.query(p):
        j = int(j)
        if j == wi: continue
        if rank_min is not None:
            rj, ri = RANK[ways[j]["cls"]], RANK[ways[wi]["cls"]]
            if rj < ri or (rj == ri and ways[j]["id"] >= ways[wi]["id"]): continue
        if not ribs[j].contains(p) or abs(way_h(j, x, z) - y) >= dh: continue
        if through:                                                    # j must run on past here (a mainline a ramp lies on),
            s = lines[j].project(p)                                    # not start/end right here (a feeder's last point)
            if s < 1.0 or s > lines[j].length - 1.0: continue
        return j
    return -1


def clip_runs(pts):
    """split a point list at the square's edge (|x|, |z| ≤ CLIP), interpolating the crossing point"""
    runs, cur = [], []
    ins = lambda p: abs(p[0]) <= CLIP and abs(p[1]) <= CLIP
    for i, p in enumerate(pts):
        if ins(p):
            if not cur and i and not ins(pts[i - 1]): cur.append(_edge(pts[i - 1], p))
            cur.append(p)
        elif cur:
            cur.append(_edge(p, cur[-1])); runs.append(cur); cur = []
    if cur: runs.append(cur)
    return [r for r in runs if len(r) >= 2]


def _edge(o, i):
    """the point between o (outside) and i (inside) on the square's edge"""
    t = 1.0
    for k in (0, 1):
        if abs(o[k]) > CLIP: t = min(t, (math.copysign(CLIP, o[k]) - i[k]) / (o[k] - i[k]))
    return tuple(i[k] + (o[k] - i[k]) * t for k in range(len(i)))


out_ways = []
for wi, w in enumerate(ways):
    pts = [(pos[n][0], pos[n][1], h[n], s) for n, s in zip(w["seq"], w["s"])]
    for run in clip_runs(pts):
        flags, ys = [], []
        for x, z, y, s in run:
            ang = lines[wi].interpolate(min(lines[wi].length, s + 1.0)); bng = lines[wi].interpolate(max(0.0, s - 1.0))
            d = (ang.x - bng.x, ang.y - bng.y); L = math.hypot(*d) or 1.0; r = (-d[1] / L, d[0] / L)   # right of travel
            f = 0
            hw = w["w"] * 0.5 + 0.3
            for side, bit in ((-1.0, 1), (1.0, 2)):                     # just outside the edge, or where its barrier stands
                for o in (hw, w["w"] * 0.5 - 0.3):
                    if inside_other(wi, x + side * r[0] * o, z + side * r[1] * o, y, 1.0) >= 0: f |= bit; break
            j = inside_other(wi, x, z, y, 1.5, rank_min=True, through=True)
            sink = 0.0
            if j >= 0:
                f |= 4; sink = 0.03 + CF * (ways[j]["w"] * 0.5 + w["w"] * 0.5) + max(0.0, y - way_h(j, x, z))
            flags.append(f); ys.append([y, sink])
        # the sink fades back up at 0.8 % (over ~30 m) after the ramp leaves the mainline's ribbon (both directions along the run)
        sk = [s for _, s in ys]
        for rng in (range(1, len(sk)), range(len(sk) - 2, -1, -1)):
            for i in rng:
                prev = i - 1 if rng.step == 1 else i + 1
                sk[i] = max(sk[i], sk[prev] - 0.008 * STEP)
        flat = []
        for k, ((x, z, _, _), (y, _), s) in enumerate(zip(run, ys, sk)):
            flat += [round(x, 2), round(z, 2), round(y + LIFT - s, 2)]
            if s > 0.005 and not flags[k] & 4: flags[k] |= 8
        t = w["t"]
        ow = {"id": w["id"], "cls": w["cls"], "lanes": w["lanes"], "oneway": w["oneway"], "layer": w["layer"],
              "bridge": w["bridge"], "w": w["w"], "sl": w["sl"], "sr": w["sr"], "pts": flat, "f": "".join("%x" % v for v in flags), "_wi": wi}
        for k_out, k in (("ref", "ref"), ("name", "name"), ("dest", "destination"), ("dest_ref", "destination:ref"), ("maxspeed", "maxspeed")):
            if t.get(k): ow[k_out] = t[k]
        out_ways.append(ow)
print("ways out", len(out_ways))

# ------------------------------------------------------------------ piers: every ~30 m where the deck is ≥ 4 m up
piers = []
pier_pts = []
for ow in out_ways:
    wi = ow["_wi"]; P = ow["pts"]; n = len(P) // 3; W = ow["w"]
    acc = 0.0; nxt = 15.0
    for i in range(1, n):
        x0, z0, y0 = P[3 * i - 3:3 * i]; x1, z1, y1 = P[3 * i:3 * i + 3]
        acc += math.hypot(x1 - x0, z1 - z0)
        if acc < nxt: continue
        if y1 < 4.0 or int(ow["f"][i], 16) & 4: nxt = acc + 4.0; continue
        dx, dz = x1 - x0, z1 - z0; L = math.hypot(dx, dz) or 1.0; dx /= L; dz /= L
        placed = False
        for shift in (0, 4, -4, 8, -8, 12, -12):                      # nudge the pier off any road below
            j = max(1, min(n - 1, i + int(shift / STEP)))
            px, pz, py = P[3 * j:3 * j + 3]
            ok = True                                                  # the whole cap (+ 1.5 m) clear of anything below:
            hl = W * 0.5 - 0.5                                         # a column would pierce it, a cap would eat its clearance
            c = LineString([(px + dz * hl, pz - dx * hl), (px - dz * hl, pz + dx * hl)]).buffer(1.5)
            for k in rtree.query(c):
                k = int(k)
                if k != wi and ribs[k].intersects(c):
                    q = ribs[k].intersection(c).representative_point()
                    if way_h(k, q.x, q.y) + LIFT < py - 0.5: ok = False; break
            if ok:
                piers.append([round(px, 2), round(pz, 2), round(py - DECK + 0.1, 2), round(dx, 3), round(dz, 3), round(W - 1.0, 2)])
                pier_pts.append((px, pz, W)); placed = True; break
        nxt = acc + (30.0 if placed else 8.0)

# ------------------------------------------------------------------ crossings (for the clearance test), output indices
idx_of = defaultdict(list)
for k, ow in enumerate(out_ways): idx_of[ow["_wi"]].append(k)


def out_index(wi, x, z):
    best, bd = -1, 1e9
    for k in idx_of[wi]:
        P = out_ways[k]["pts"]
        d = min(math.hypot(P[3 * i] - x, P[3 * i + 1] - z) for i in range(len(P) // 3))
        if d < bd: best, bd = k, d
    return best if bd < 6.0 else -1


xs = []
for c in crossings:
    x, z = c["p"]
    if abs(x) > CLIP - 5 or abs(z) > CLIP - 5: continue
    u, l = out_index(c["up"], x, z), out_index(c["lo"], x, z)
    if u >= 0 and l >= 0: xs.append([round(x, 2), round(z, 2), u, l])

# ------------------------------------------------------------------ gantries: overhead signs from the ramps' destination
by_node = defaultdict(list)
for wi, w in enumerate(ways): by_node[w["seq"][0]].append(wi)
cands = []
for wi, w in enumerate(ways):
    if w["cls"] != "link" or not w["t"].get("destination"): continue
    start = w["seq"][0]
    for pj, pw in enumerate(ways):
        if pj == wi or pw["cls"] not in ("motorway", "trunk", "link") or start not in pw["seq"][1:]: continue
        k = pw["seq"].index(start)
        s = pw["s"][k] - 90.0                                          # ~90 m before the gore (the "EXIT" sign bridge)
        if s < 0: continue
        p = lines[pj].interpolate(s); q = lines[pj].interpolate(s + 2.0)
        if abs(p.x) > CLIP - 30 or abs(p.y) > CLIP - 30: continue
        dx, dz = q.x - p.x, q.y - p.y; L = math.hypot(dx, dz) or 1.0
        t = w["t"]
        txt = "\n".join(([t["destination:ref"].replace(";", " / ")] if t.get("destination:ref") else []) + t["destination"].split(";")[:2])
        main = pw["t"].get("destination") or pw["t"].get("ref", "").replace(";", " / ")
        signs = [{"off": round(pw["w"] * 0.5 - pw["sr"] - 2.5, 2), "w": 4.6, "text": txt.upper() + "\nEXIT ONLY"}]
        if main and pw["cls"] != "link" and pw["lanes"] >= 2:
            signs.append({"off": round(-pw["w"] * 0.5 + pw["sl"] + 3.0, 2), "w": 4.6, "text": main.replace(";", "\n").upper()})
        y = h_at(pj, s) + LIFT
        cands.append({"x": round(p.x, 2), "z": round(p.y, 2), "y": round(y, 2), "dx": round(dx / L, 3), "dz": round(dz / L, 3),
                      "span": round(pw["w"] + 2.0, 2), "signs": signs, "_r": math.hypot(p.x, p.y)})
cands.sort(key=lambda c: c["_r"])
gantries = []
for c in cands:                                                        # a few, ≥ 120 m apart
    if len(gantries) >= 8: break
    if all(math.hypot(c["x"] - g["x"], c["z"] - g["z"]) > 120.0 for g in gantries):
        c.pop("_r"); gantries.append(c)

# ------------------------------------------------------------------ the return pad: on the ground, a view of the stack
foot = unary_union([Polygon() if r.is_empty else r for r in ribs]).buffer(8.0)
pier_zone = unary_union([Point(px, pz).buffer(W * 0.5 + 8.0) for px, pz, W in pier_pts]) if pier_pts else Polygon()
elev = []
for ow in out_ways:
    P = ow["pts"]
    for i in range(0, len(P), 3 * 4):
        if P[i + 2] >= 6.0: elev.append((P[i], P[i + 1], P[i + 2]))
best, bs = (0.0, 0.0), -1.0
for gx in range(-int(HALF) + 60, int(HALF) - 59, 5):
    for gz in range(-int(HALF) + 60, int(HALF) - 59, 5):
        p = Point(gx, gz)
        if foot.contains(p) or pier_zone.contains(p): continue
        sc = sum(y for x, z, y in elev if 25.0 < math.hypot(x - gx, z - gz) < 140.0)
        if sc > bs: best, bs = (gx, gz), sc
print("pad", best, "score", round(bs))

for ow in out_ways: ow.pop("_wi")
lanes_km = sum(ow["lanes"] * sum(math.hypot(ow["pts"][3 * i + 3] - ow["pts"][3 * i], ow["pts"][3 * i + 4] - ow["pts"][3 * i + 1])
                                 for i in range(len(ow["pts"]) // 3 - 1)) for ow in out_ways) / 1000.0
res = {"id": A.id, "name": A.name, "credit": "Map data © OpenStreetMap contributors, ODbL", "size": A.size,
       "center": [A.lat, A.lon], "frame": "metres, +x east, +z south, origin = centre, y = up (ground 0)",
       "buildings": [], "ways": out_ways, "piers": piers, "gantries": gantries, "crossings": xs, "pad": [best[0], best[1]],
       "stats": {"ways": len(out_ways), "osm_ways": len({o["id"] for o in out_ways}), "lane_km": round(lanes_km, 2),
                 "bridges": len({o["id"] for o in out_ways if o["bridge"]}), "piers": len(piers), "gantries": len(gantries),
                 "crossings": len(xs), "max_deck": round(max(max(o["pts"][2::3]) for o in out_ways), 2)}}
json.dump(res, open(A.out, "w"), separators=(",", ":"), ensure_ascii=False)
print(json.dumps(res["stats"]))

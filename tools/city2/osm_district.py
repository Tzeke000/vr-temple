"""CITY v2 — a REAL district from OpenStreetMap → one compact JSON the game builds from (scripts/city2_*.gd).
Map data © OpenStreetMap contributors, ODbL 1.0 (https://www.openstreetmap.org/copyright) — credited in CREDITS.txt.

  venv/bin/python -I osm_district.py OSM.json OUT.json --lat LAT --lon LON [--size 600] [--scale 1.0] [--hcap 260]
                                     [--name "Midtown Manhattan"]

Input: an Overpass dump (osm_fetch.py "all": building + building:part + highway ways, `out body geom`) — raw dumps are
cached OUTSIDE the repo (research/city2_osm/); only the derived JSON is committed. Needs shapely ≥ 2.1 (a venv).
Output frame: metres, x = east, z = SOUTH (Godot: −Z is north), origin = the square's centre; × scale.
  buildings  [{id, p: [[x,z]..] (CCW seen from above), h, min_h, levels, kind, mat?, col?}] — building:part replaces the
             outline it sits in (Simple 3D Buildings); height from height → building:levels × 3.2 + 1.5 → a fallback by area
  roads      [{id, cls, w (kerb to kerb), lanes, oneway, name, pts}] — width from width → lanes × 3.3 → class default
  blocks     [{tris: [x,z,…], rings: [[[x,z]..]..]}] — everything inside the square that is NOT roadway (the raised
             sidewalk level; the rings are the kerbs). Roadway = union of the road ribbons, kept ≥ 2.5 m off every building.
  marks      [[x, z, dx, dz, length, width, colour]] — lane lines / centre lines / stop lines / zebra crossings, trimmed
             out of the intersections
  grass      [[x,z,…] tris] parks (leisure=park/garden) on the sidewalk level · trees [[x, z, size]] (parks + side
             streets) · lamps [[x, z, dx, dz]] (every ~33 m along each kerb; d = toward the road)"""
import argparse, json, math, re, sys
import shapely
from shapely.geometry import Polygon, LineString, MultiPolygon, box, Point
from shapely.ops import unary_union

ap = argparse.ArgumentParser()
ap.add_argument("osm"); ap.add_argument("out")
ap.add_argument("--lat", type=float, required=True); ap.add_argument("--lon", type=float, required=True)
ap.add_argument("--size", type=float, default=600.0); ap.add_argument("--scale", type=float, default=1.0)
ap.add_argument("--hcap", type=float, default=260.0); ap.add_argument("--name", default="district")
ap.add_argument("--region", default="nyc", help="the generator's per-city flavour: nyc | chicago | gulf | japan (city2_gen.gd REGIONS)")
A = ap.parse_args()
KX = 111320.0 * math.cos(math.radians(A.lat)); KY = 110574.0
HALF = A.size * 0.5


def xz(p): return ((p["lon"] - A.lon) * KX, -(p["lat"] - A.lat) * KY)


def num(v):
    if v is None: return None
    s = str(v).strip().lower().replace(",", ".")
    m = re.match(r"^([0-9.]+)\s*(m|ft|')?", s)
    if not m: return None
    try: x = float(m.group(1))
    except ValueError: return None
    return x * 0.3048 if m.group(2) in ("ft", "'") else x


LOW = {"garage", "garages", "shed", "kiosk", "carport", "hut", "toilets", "service", "roof", "construction"}
# kind = what the facade generator dresses it as (scripts/city2_gen.gd): office · residential · commercial · industrial ·
# civic · house (small, wood)
KIND = {"office": "office", "commercial": "commercial", "retail": "commercial", "hotel": "commercial", "supermarket": "commercial",
        "apartments": "residential", "residential": "residential", "dormitory": "residential", "terrace": "residential",
        "house": "house", "detached": "house", "semidetached_house": "house", "bungalow": "house", "cabin": "house",
        "shed": "house", "hut": "house", "garage": "house", "garages": "industrial",
        "industrial": "industrial", "warehouse": "industrial", "factory": "industrial", "parking": "industrial",
        "church": "civic", "cathedral": "civic", "public": "civic", "civic": "civic", "government": "civic", "library": "civic",
        "school": "civic", "university": "civic", "college": "civic", "train_station": "civic", "museum": "civic", "hospital": "civic"}


def kind_of(t, h, area):
    k = KIND.get(t.get("building") or t.get("building:part") or "")
    if k: return k
    if "office" in t: return "office"
    if "shop" in t or t.get("amenity") in ("restaurant", "cafe", "bank", "fast_food", "pub", "bar"): return "commercial"
    if t.get("tourism") == "hotel": return "commercial"
    if t.get("amenity") in ("place_of_worship", "library", "school", "townhall", "courthouse"): return "civic"
    # untagged (most of OSM): by massing — towers are offices, mid-rise residential, low + big footprint commercial
    if h >= 70: return "office"
    if h >= 14: return "residential" if area < 1500 else "commercial"
    return "commercial" if area > 400 else "residential"


els = json.load(open(A.osm))["elements"]
sq = box(-HALF, -HALF, HALF, HALF)
outl, parts, ways, parks = [], [], [], []
for e in els:
    if e.get("type") != "way" or not e.get("geometry"): continue
    t = e.get("tags", {})
    pts = [xz(p) for p in e["geometry"]]
    if "highway" in t:
        if t.get("tunnel") in ("yes", "building_passage") or t.get("bridge") == "yes" and t.get("layer", "0") not in ("0",): continue
        ways.append((e, t, pts, e.get("nodes", [])))
        continue
    if t.get("leisure") in ("park", "garden") or t.get("landuse") in ("grass",):
        try: parks.append(Polygon(pts).buffer(0))
        except Exception: pass
        continue
    isb = "building" in t; isp = "building:part" in t
    if not (isb or isp) or len(pts) < 4: continue
    if t.get("building") == "roof" or t.get("building:part") == "roof": continue      # canopies (no walls)
    try:
        poly = Polygon(pts).buffer(0)
    except Exception: continue
    if poly.is_empty or poly.area < 0.3 or poly.area < 20.0 and (num(t.get("height")) or 0.0) < 300.0: continue   # (slim: only a supertall's spire)
    if poly.geom_type == "MultiPolygon": poly = max(poly.geoms, key=lambda g: g.area)
    if not sq.contains(poly.centroid): continue
    (parts if isp and not isb else outl).append((e["id"], t, poly))

# Simple 3D Buildings: an outline whose area is mostly covered by its parts is drawn AS the parts
pidx = shapely.STRtree([p[2] for p in parts]) if parts else None
blds = []
for bid, t, poly in outl:
    if pidx is not None:
        cov = sum(parts[i][2].intersection(poly).area for i in pidx.query(poly) if parts[i][2].intersects(poly))
        if cov > 0.5 * poly.area: continue
    blds.append((bid, t, poly))
blds += parts


def height(t, area):
    h = num(t.get("height")); lv = num(t.get("building:levels"))
    if h is None and lv: h = lv * 3.2 + 1.5
    if h is None:
        b = t.get("building", "")
        h = 6.0 if b in LOW else (12.0 if area < 150 else 22.0 if area < 600 else 34.0 if area < 2500 else 45.0)
    mh = num(t.get("min_height"))
    if mh is None and num(t.get("building:min_level")): mh = num(t["building:min_level"]) * 3.2 + 1.5
    return min(h, A.hcap), min(mh or 0.0, max(0.0, min(h, A.hcap) - 3.0)), lv


out_b = []; foot = []; polys = []
for bid, t, poly in blds:
    if poly.area > 20.0: poly = poly.simplify(0.35, preserve_topology=True)     # (a slim spire would collapse)
    if poly.is_empty or poly.geom_type != "Polygon" or poly.area < 0.3: continue
    poly = shapely.geometry.polygon.orient(poly, 1.0)
    h, mh, lv = height(t, poly.area)
    if poly.area < 20.0 and h < 300.0: continue          # (sheds, kiosks + slivers out; a supertall's slim spire sections — the Burj's — in)
    if h - mh < 2.5: continue
    ring = [[round(x * A.scale, 2), round(z * A.scale, 2)] for x, z in list(poly.exterior.coords)[:-1]]
    d = {"id": bid, "p": ring, "h": round(h * A.scale, 1), "min_h": round(mh * A.scale, 1), "kind": kind_of(t, h, poly.area)}
    if lv: d["levels"] = lv
    if t.get("building:material"): d["mat"] = t["building:material"]
    if t.get("building:colour"): d["col"] = t["building:colour"]
    if t.get("roof:shape"): d["roof"] = t["roof:shape"]
    if t.get("name"): d["name"] = t["name"]
    out_b.append(d); polys.append((poly, h, mh))
    if mh < 3.0: foot.append(poly)                                   # ground-touching footprints (sidewalk keep-off)

# ---- roads
DEF_W = {"motorway": 22, "trunk": 18, "primary": 15, "secondary": 13, "tertiary": 11, "residential": 9.5,
         "unclassified": 8.5, "service": 5.0, "living_street": 6.0}
node_use = {}
for e, t, pts, nodes in ways:
    for n in nodes: node_use[n] = node_use.get(n, 0) + 1
roads = []; ribbons = []
for e, t, pts, nodes in ways:
    cls = t["highway"]
    if cls not in DEF_W: continue
    ln = LineString(pts)
    if not ln.intersects(sq.buffer(30)): continue
    lanes = num(t.get("lanes"))
    w = num(t.get("width")) or (lanes * 3.3 + (2.5 if cls in ("residential", "secondary", "tertiary") else 0) if lanes else DEF_W[cls])
    w = max(4.0, min(w, 30.0))
    ow = t.get("oneway") in ("yes", "1", "true")
    if not lanes: lanes = max(1, round((w - (2.5 if cls in ("residential", "secondary", "tertiary") else 0)) / 3.3))
    roads.append({"id": e["id"], "cls": cls, "w": round(w * A.scale, 2), "lanes": int(lanes), "oneway": ow,
                  "name": t.get("name", ""), "pts": [[round(x * A.scale, 2), round(z * A.scale, 2)] for x, z in pts],
                  "_ln": ln, "_nodes": nodes})
    ribbons.append(ln.buffer(w * 0.5, cap_style="flat", join_style="round"))
# intersections: way nodes shared by 2+ road ways — round them off (kerb radius) so the corners aren't notched
inter = {}
for r in roads:
    for i, n in enumerate(r["_nodes"]):
        if node_use.get(n, 0) >= 2:
            inter.setdefault(n, {"p": r["_ln"].coords[i], "w": []})["w"].append(r["w"] / A.scale)
road = unary_union(ribbons)
keep = unary_union([f.buffer(2.5, join_style="mitre") for f in foot]) if foot else None
if keep is not None: road = road.difference(keep)
road = road.intersection(sq)
blocks_geom = sq.difference(road).buffer(-3.0, join_style="round").buffer(3.0, join_style="round")   # 3 m kerb radius at the corners
blocks = []
for g in (blocks_geom.geoms if blocks_geom.geom_type == "MultiPolygon" else [blocks_geom]):
    if g.area < 4.0: continue
    g = g.simplify(0.15, preserve_topology=True)
    tris = shapely.constrained_delaunay_triangles(g)
    flat = []
    for tr in tris.geoms:
        c = list(tr.exterior.coords)[:3]
        for x, z in c: flat += [round(x * A.scale, 2), round(z * A.scale, 2)]
    rings = [[[round(x * A.scale, 2), round(z * A.scale, 2)] for x, z in list(r.coords)[:-1]] for r in [g.exterior] + list(g.interiors)]
    blocks.append({"tris": flat, "rings": rings})

# ---- drop a footprint that sits (≥ 85 %) inside a taller-or-equal one from the same base (S3DB parts often duplicate
#      the outline or each other — coplanar walls with different window grids z-fight)
ptree0 = shapely.STRtree([q[0] for q in polys]); drop = set()
for i, (poly, h, mh) in enumerate(polys):
    for j in ptree0.query(poly):
        if j == i or j in drop: continue
        pj, hj, mhj = polys[j]
        if (hj > h or (hj == h and out_b[j]["id"] > out_b[i]["id"])) and mhj <= mh + 0.5 and pj.intersection(poly).area > 0.85 * poly.area:
            drop.add(i); break
out_b = [d for i, d in enumerate(out_b) if i not in drop]; polys = [q for i, q in enumerate(polys) if i not in drop]
print("dropped %d contained parts" % len(drop))

# ---- per footprint EDGE: how high a neighbour covers it (party wall → no windows below; blank above) + street-facing?
#      e: [[nb_h, street], …] one per edge (edge i = p[i] → p[i+1])
#      (holes-1105) A wall is only dropped where a neighbour really TOUCHES it (or overlaps it) along its WHOLE length:
#      the samples sit 5 cm outside the edge (they used to sit 0.8 m out — buildings 0.15–0.8 m apart each "found" the
#      other and BOTH facing walls went: a see-through slot into two hollow shells, 194 edges in Midtown, 292 in
#      Shinjuku), and two of them 0.3 m in from the ends (3 samples at ¼ ½ ¾ left a partly-covered edge's ends open).
EDGE_OUT = 0.05; END_IN = 0.3
def edge_samples(L):
    if L <= 2.0 * END_IN: return [0.5]
    return [END_IN / L, 0.25, 0.5, 0.75, 1.0 - END_IN / L]
ptree = shapely.STRtree([q[0] for q in polys])
for d, (poly, h, mh) in zip(out_b, polys):
    cs = list(poly.exterior.coords); e = []
    for (x0, z0), (x1, z1) in zip(cs, cs[1:]):
        L = math.hypot(x1 - x0, z1 - z0) or 1.0
        ox, oz = (z1 - z0) / L, -(x1 - x0) / L                     # outward normal of a CCW ring (x east, z south)
        if poly.contains(Point((x0 + x1) / 2 + ox * 0.5, (z0 + z1) / 2 + oz * 0.5)): ox, oz = -ox, -oz
        nb = None
        for f in edge_samples(L):                                  # covered = EVERY sample inside a neighbour: the lowest one
            q = Point(x0 + (x1 - x0) * f + ox * EDGE_OUT, z0 + (z1 - z0) * f + oz * EDGE_OUT)
            hs = [polys[i][1] for i in ptree.query(q) if polys[i][0] is not poly and polys[i][2] < 3.0 and polys[i][0].contains(q)]
            c = max(hs) if hs else 0.0
            nb = c if nb is None else min(nb, c)
        nb = nb or 0.0
        cop = None
        # coplanar with / inside a taller footprint (a podium edge under its tower's wall): hidden up to that height
        for f in edge_samples(L):
            q = Point(x0 + (x1 - x0) * f - ox * EDGE_OUT, z0 + (z1 - z0) * f - oz * EDGE_OUT)   # (was 0.3 in / ≤ 0.6 off its wall:
            c = 0.0                                                                            #  a wall 0.15 m OUTSIDE a tower went)
            for i in ptree.query(q):
                po, ho, mho = polys[i]
                if po is poly or mho > mh + 0.5 or not po.contains(q) or po.exterior.distance(q) > 0.15: continue
                if ho > h or (ho == h and out_b[i]["id"] > d["id"]): c = max(c, min(ho, h))
            cop = c if cop is None else min(cop, c)
        nb = max(nb, cop or 0.0)
        mid = Point((x0 + x1) / 2 + ox * 3.0, (z0 + z1) / 2 + oz * 3.0)
        street = 1 if road.distance(mid) < 9.0 and nb < 1.0 else 0
        e.append([round(nb * A.scale, 1), street])
    d["e"] = e

# ---- parks (grass on the sidewalk level) + trees in them; street trees + lamps along the kerbs
rng = __import__("random").Random(1031)
allfoot = unary_union([q[0] for q in polys]) if polys else None
park_geom = unary_union(parks).intersection(blocks_geom) if parks else None
if park_geom is not None and allfoot is not None: park_geom = park_geom.difference(allfoot.buffer(1.0))
grass = []; trees = []; lamps = []
if park_geom is not None and not park_geom.is_empty:
    for g in (park_geom.geoms if hasattr(park_geom, "geoms") else [park_geom]):
        if g.geom_type != "Polygon" or g.area < 30: continue
        flat = []
        for tr in shapely.constrained_delaunay_triangles(g.simplify(0.3)).geoms:
            for x, z in list(tr.exterior.coords)[:3]: flat += [round(x * A.scale, 2), round(z * A.scale, 2)]
        grass.append(flat)
        minx, minz, maxx, maxz = g.bounds
        for _ in range(int(g.area / 90)):
            p = Point(rng.uniform(minx, maxx), rng.uniform(minz, maxz))
            if g.buffer(-2.5).contains(p): trees.append([round(p.x * A.scale, 2), round(p.y * A.scale, 2), round(rng.uniform(0.8, 1.25), 2)])
foot_keep = allfoot.buffer(2.0) if allfoot is not None else None
for r in roads:
    if r["cls"] == "service": continue
    ln = r["_ln"]; w = r["w"] / A.scale
    for sd in (1, -1):
        off = ln.offset_curve(sd * (w * 0.5 + 0.9))
        if off.is_empty or off.geom_type != "LineString": continue
        d = 6.0; k = 0
        while d < off.length - 6.0:
            p = off.interpolate(d); q = off.interpolate(min(d + 1.0, off.length))
            ok = blocks_geom.contains(p) and (foot_keep is None or not foot_keep.contains(p)) and abs(p.x) < HALF - 2 and abs(p.y) < HALF - 2
            if ok and road.distance(p) < 1.6:
                dx, dz = q.x - p.x, q.y - p.y; L = math.hypot(dx, dz) or 1.0
                nx, nz = -dz / L * sd, dx / L * sd                       # toward the road
                c = road.boundary.interpolate(road.boundary.project(p))
                tow = (c.x - p.x, c.y - p.y); tl = math.hypot(*tow) or 1.0
                if k % 3 == 0: lamps.append([round(p.x * A.scale, 2), round(p.y * A.scale, 2), round(tow[0] / tl, 3), round(tow[1] / tl, 3)])
                elif r["cls"] in ("residential", "tertiary", "unclassified") and rng.random() < 0.75:
                    trees.append([round(p.x * A.scale, 2), round(p.y * A.scale, 2), round(rng.uniform(0.7, 1.0), 2)])
            d += 11.0; k += 1

# ---- markings: per road, the stretch between its intersections, trimmed back out of each junction
marks = []
WH, YE = 0, 1


def seg_marks(a, b, r):
    """lane lines along a → b (unscaled metres)"""
    d = (b[0] - a[0], b[1] - a[1]); L = math.hypot(*d)
    if L < 4: return
    u = (d[0] / L, d[1] / L); nrm = (-u[1], u[0]); w = r["w"] / A.scale; n = r["lanes"]
    def line(off, dash, col, wd=0.15):
        if dash:
            s = 1.5
            while s + 3.0 < L - 1.0:
                c = (a[0] + u[0] * (s + 1.5) + nrm[0] * off, a[1] + u[1] * (s + 1.5) + nrm[1] * off)
                marks.append([c[0], c[1], u[0], u[1], 3.0, wd, col]); s += 9.0
        else:
            c = ((a[0] + b[0]) * 0.5 + nrm[0] * off, (a[1] + b[1]) * 0.5 + nrm[1] * off)
            marks.append([c[0], c[1], u[0], u[1], L, wd, col])
    if r["cls"] == "service" or w < 6.0: return
    lw = w / max(n, 1)
    if r["oneway"]:
        for k in range(1, n): line(-w * 0.5 + k * lw, True, WH)
    else:
        line(-0.15, False, YE); line(0.15, False, YE)                       # double yellow centre line
        half = max(1, n // 2)
        for k in range(1, half):
            line(k * (w * 0.5 / half), True, WH); line(-k * (w * 0.5 / half), True, WH)


for r in roads:
    if r["cls"] == "service": continue
    cs = list(r["_ln"].coords); nodes = r["_nodes"]; w = r["w"] / A.scale
    cut = [i for i, n in enumerate(nodes) if n in inter and len(inter[n]["w"]) >= 2]
    cut = sorted(set([0] + cut + [len(cs) - 1]))
    for i0, i1 in zip(cut, cut[1:]):
        sub = LineString(cs[i0:i1 + 1]); L = sub.length
        t0 = (max(inter[nodes[i0]]["w"]) * 0.5 + 2.0) if i0 in cut and nodes[i0] in inter and len(inter[nodes[i0]]["w"]) >= 2 else 0.0
        t1 = (max(inter[nodes[i1]]["w"]) * 0.5 + 2.0) if nodes[i1] in inter and len(inter[nodes[i1]]["w"]) >= 2 else 0.0
        if L - t0 - t1 < 6.0: continue
        cut_ln = shapely.ops.substring(sub, t0 + 4.0 if t0 else 0.0, L - (t1 + 4.0) if t1 else L)
        pc = list(cut_ln.coords)
        for a, b in zip(pc, pc[1:]): seg_marks(a, b, r)
        # zebra crossing + stop line at each junction end
        for end, tt, sgn in ((0.0, t0, 1), (L, t1, -1)):
            if not tt: continue
            pa = sub.interpolate(end + sgn * (tt + 1.5)); pb = sub.interpolate(end + sgn * (tt + 1.6))
            d = (pb.x - pa.x, pb.y - pa.y); dl = math.hypot(*d) or 1.0; u = (d[0] / dl * sgn, d[1] / dl * sgn); nrm = (-u[1], u[0])
            k = -w * 0.5 + 0.6
            while k < w * 0.5 - 0.4:                                   # zebra bars: 0.6 m wide, 1.2 m pitch, 3 m long
                marks.append([pa.x + nrm[0] * k, pa.y + nrm[1] * k, u[0], u[1], 3.0, 0.6, WH]); k += 1.2
            ps = sub.interpolate(end + sgn * (tt + 3.6))                # stop line on the incoming lanes
            if r["oneway"] and sgn == -1:
                marks.append([ps.x, ps.y, nrm[0], nrm[1], w - 0.6, 0.4, WH])
            elif not r["oneway"]:
                off = w * 0.25 * (-1 if sgn == 1 else 1)
                marks.append([ps.x + nrm[0] * off, ps.y + nrm[1] * off, nrm[0], nrm[1], w * 0.5 - 0.4, 0.4, WH])
marks = [[round(m[0] * A.scale, 2), round(m[1] * A.scale, 2), round(m[2], 4), round(m[3], 4), round(m[4] * A.scale, 2),
          round(m[5] * A.scale, 2), m[6]] for m in marks if abs(m[0]) < HALF - 1 and abs(m[1]) < HALF - 1
]
# a mark under a sidewalk (junction geometry the simple trim missed) is dropped
bidx = shapely.STRtree([g for g in (blocks_geom.geoms if blocks_geom.geom_type == "MultiPolygon" else [blocks_geom])])
bl = list(bidx.geometries)
marks = [m for m in marks if not any(bl[i].contains(Point(m[0] / A.scale, m[1] / A.scale)) for i in bidx.query(Point(m[0] / A.scale, m[1] / A.scale)))]
for r in roads: r.pop("_ln"); r.pop("_nodes")
kinds = {}
for b in out_b: kinds[b["kind"]] = kinds.get(b["kind"], 0) + 1
res = {"name": A.name, "centre": [A.lat, A.lon], "size": A.size * A.scale, "scale": A.scale, "hcap": A.hcap, "region": A.region,
       "credit": "Map data © OpenStreetMap contributors (ODbL 1.0) — https://www.openstreetmap.org/copyright",
       "buildings": out_b, "roads": roads, "blocks": blocks, "marks": marks, "grass": grass, "trees": trees, "lamps": lamps}
json.dump(res, open(A.out, "w"), separators=(",", ":"))
print("buildings %d (%s) tallest %.0f m · roads %d · blocks %d (%d tris) · marks %d · parks %d · trees %d · lamps %d" % (
    len(out_b), kinds, max(b["h"] for b in out_b), len(roads), len(blocks), sum(len(b["tris"]) // 6 for b in blocks), len(marks),
    len(grass), len(trees), len(lamps)))

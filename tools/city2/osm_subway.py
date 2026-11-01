"""CITIES v4 (11-01): the ROW LINE's stations from OpenStreetMap → data/subway/row_line.json (scripts/subway.gd builds it).
Map data © OpenStreetMap contributors, ODbL 1.0 — credited in CREDITS.txt (as the districts).

  venv/bin/python -I osm_subway.py OUT.json CACHE_DIR DATA_CITY2_DIR

Per city (STATIONS below: the district id, its centre lat/lon — data/city2/SOURCES.md — and the real station's name):
  station   the station node (railway=station, station=subway) → city-local x/z (same frame as osm_district.py: x east,
            z SOUTH, origin = the district's centre); `level` (OSM; the platform depth is ours, see subway.gd)
  axis      the bearing of the nearest railway=subway track within 80 m (radians in the local frame: atan2(dz, dx)) —
            the platform runs the way the real line does
  lift      where the street LIFT kiosk goes: the real subway_entrance nearest the station whose 3.4 m square sits on a
            sidewalk block, ≥ 0.6 m from every building and kerb (the city's own sidewalk data); else the nearest such
            spot to the station on a 4 m spiral. `entrance` = that OSM entrance's description/ref when there is one.
  stairs    (subway2 11-01, Zeke: "some subways can have BOTH") the STAIR down from the sidewalk: the nearest OTHER real
            subway_entrance (not the lift's) where a STAIR_W × STAIR_L opening, run ALONG the sidewalk (parallel to the
            nearest kerb), sits on free sidewalk ≥ 0.4 m from every building + kerb, ≥ 1 m from trees/lamps and ≥ 3 m from
            the lift kiosk; it descends toward the station. {x, z (the opening's centre), dir [dx, dz] (down the stairs),
            entrance}. No such entrance (Dubai: none in OSM on a sidewalk) → the nearest free spot to the station.
  layout    the platform arrangement, from the OSM platform ways at each station (see STATIONS): "island" (one platform
            between the two tracks) or "side" (a platform on each side).
Raw dumps: osm_fetch.py S W N E <cache>/subway_<id> subway (cached OUTSIDE the repo)."""
import json, math, os, sys
from shapely.geometry import Polygon, Point, box
from shapely.ops import unary_union
from shapely import affinity

OUT, CACHE, C2 = sys.argv[1:4]
STAIR_W, STAIR_L = 2.3, 6.9          # the opening incl. its walls + railing posts (subway.gd: 1.7 m clear + 2 × 0.3)
STATIONS = [  # west → east = the order along the row (destinations.gd slots)
    {"city": "loop_chicago", "lat": 41.8807, "lon": -87.6298, "name": "Monroe", "pick": (41.8807318, -87.6293863),
     "label": "MONROE\nBlue Line", "style": "cta", "layout": "island"},          # OSM: one platform way (822094328) on the axis
    {"city": "dubai_downtown", "lat": 25.2000, "lon": 55.2725, "name": "Burj Khalifa / Dubai Mall", "pick": None,
     "label": "BURJ KHALIFA / DUBAI MALL\nبرج خليفة / دبي مول", "style": "rta", "layout": "side"},   # 700932973 + 700932974 either side
    {"city": "midtown_nyc", "lat": 40.7536, "lon": -73.9832, "name": "42nd Street–Bryant Park", "pick": None,
     "label": "42 St–Bryant Park\nB D F M", "style": "mta", "layout": "island"},  # 2 islands / 4 tracks real: we run 2
    {"city": "shinjuku_tokyo", "lat": 35.6900, "lon": 139.6945, "name": "Tochomae", "pick": None,
     "label": "都庁前  Tochōmae\nE  Ōedo Line", "style": "toei", "layout": "island"},  # platforms 1/2 + 3/4: islands
]


def frame(lat0, lon0):
    kx = 111320.0 * math.cos(math.radians(lat0)); ky = 110574.0
    return lambda lat, lon: ((lon - lon0) * kx, -(lat - lat0) * ky)


out = {"credit": "Map data © OpenStreetMap contributors (ODbL 1.0) — https://www.openstreetmap.org/copyright", "stations": []}
for S in STATIONS:
    osm = json.load(open(os.path.join(CACHE, "subway_" + S["city"], "osm.json")))["elements"]
    dist = json.load(open(os.path.join(C2, S["city"] + ".json")))
    xz = frame(S["lat"], S["lon"])
    st = None
    for e in osm:
        t = e.get("tags", {})
        if e["type"] != "node" or t.get("railway") != "station": continue
        nm = (t.get("name:en") or t.get("name") or "")
        if S["pick"] and abs(e["lat"] - S["pick"][0]) < 1e-5 and abs(e["lon"] - S["pick"][1]) < 1e-5: st = e; break
        if not S["pick"] and (S["name"] in nm or nm in S["name"]) and nm:
            if st is None or abs(e["lat"] - S["lat"]) + abs(e["lon"] - S["lon"]) < abs(st["lat"] - S["lat"]) + abs(st["lon"] - S["lon"]): st = e
    assert st, "no station %s" % S["name"]
    sx, sz = xz(st["lat"], st["lon"])
    # the track bearing: nearest railway=subway segment
    best = (1e9, 0.0)
    for e in osm:
        if e["type"] != "way" or e.get("tags", {}).get("railway") != "subway": continue
        g = [xz(p["lat"], p["lon"]) for p in e["geometry"]]
        for a, b in zip(g, g[1:]):
            dx, dz = b[0] - a[0], b[1] - a[1]; L2 = dx * dx + dz * dz
            if L2 < 1: continue
            u = max(0.0, min(1.0, ((sx - a[0]) * dx + (sz - a[1]) * dz) / L2))
            d = math.hypot(a[0] + u * dx - sx, a[1] + u * dz - sz)
            if d < best[0]: best = (d, math.atan2(dz, dx))
    axis = best[1] if best[0] < 80 else 0.0
    if math.cos(axis) < -1e-6 or (abs(math.cos(axis)) <= 1e-6 and math.sin(axis) < 0): axis += math.pi   # (point east-ish)
    axis = math.atan2(math.sin(axis), math.cos(axis))
    # the lift kiosk: on a sidewalk, clear of buildings + kerbs
    blocks = []
    for blk in dist["blocks"]:
        rings = [Polygon(r) for r in blk["rings"]]
        poly = rings[0]
        for h in rings[1:]: poly = poly.difference(h)
        blocks.append(poly.buffer(0))
    walk = unary_union(blocks).buffer(-0.6)
    bld = unary_union([Polygon(b["p"]).buffer(0) for b in dist["buildings"] if b.get("min_h", 0) < 3.0]).buffer(0.6)
    free = walk.difference(bld)
    ok = lambda x, z: free.contains(box(x - 1.7, z - 1.7, x + 1.7, z + 1.7))
    ents = []
    for e in osm:
        t = e.get("tags", {})
        if e["type"] == "node" and t.get("railway") == "subway_entrance":
            ex, ez = xz(e["lat"], e["lon"])
            if math.hypot(ex - sx, ez - sz) < 220: ents.append((math.hypot(ex - sx, ez - sz), ex, ez, dict(t, _id=e["id"])))
    lift = None; why = ""
    for d, ex, ez, t in sorted(ents):
        for k in range(0, 40):                      # (the entrance node sits on the stair: nudge ≤ 6 m to free sidewalk)
            a = k * 2.399963; r = 0.0 if k == 0 else 0.15 * k
            px, pz = ex + r * math.cos(a), ez + r * math.sin(a)
            if ok(px, pz): lift = (px, pz); why = t.get("description") or t.get("ref") or t.get("name") or "OSM subway_entrance %s" % e.get("id", ""); break
        if lift: break
    if lift is None:
        for k in range(1, 4000):
            a = k * 2.399963; r = 1.2 * math.sqrt(k)
            px, pz = sx + r * math.cos(a), sz + r * math.sin(a)
            if ok(px, pz): lift = (px, pz); why = "(no OSM entrance on a sidewalk here: the nearest free sidewalk)"; break
    # the STAIR (subway2): an oriented opening along the sidewalk at a real entrance
    clear = unary_union(blocks).buffer(-0.4).difference(unary_union([Polygon(b["p"]).buffer(0) for b in dist["buildings"] if b.get("min_h", 0) < 3.0]).buffer(0.4))
    furn = unary_union([Point(t[0], t[1]).buffer(1.0 + 0.5 * t[2]) for t in dist.get("trees", [])] + [Point(l[0], l[1]).buffer(1.0) for l in dist.get("lamps", [])] +
                       [box(lift[0] - 4.7, lift[1] - 4.7, lift[0] + 4.7, lift[1] + 4.7)])
    def stair_at(px, pz):
        # the kerb's direction there: the block ring's segment nearest the point
        best_d, kd = 1e9, (1.0, 0.0)
        for blk in dist["blocks"]:
            r = blk["rings"][0]
            for a, b in zip(r, r[1:] + r[:1]):
                ax, az, bx, bz = a[0], a[1], b[0], b[1]
                dx, dz = bx - ax, bz - az; L2 = dx * dx + dz * dz
                if L2 < 1: continue
                u = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / L2))
                d = math.hypot(ax + u * dx - px, az + u * dz - pz)
                if d < best_d: best_d, kd = d, (dx / math.sqrt(L2), dz / math.sqrt(L2))
        if (sx - px) * kd[0] + (sz - pz) * kd[1] < 0: kd = (-kd[0], -kd[1])     # descend toward the station
        rect = affinity.rotate(box(-STAIR_L / 2, -STAIR_W / 2, STAIR_L / 2, STAIR_W / 2), math.atan2(kd[1], kd[0]), use_radians=True, origin=(0, 0))
        rect = affinity.translate(rect, px, pz)
        return kd if clear.contains(rect) and not rect.intersects(furn) else None
    stair = None
    for d, ex, ez, t in sorted(ents):
        if lift and math.hypot(ex - lift[0], ez - lift[1]) < 6.0: continue        # (the lift's own entrance)
        for k in range(0, 60):
            a = k * 2.399963; r = 0.0 if k == 0 else 0.15 * k
            px, pz = ex + r * math.cos(a), ez + r * math.sin(a)
            kd = stair_at(px, pz)
            if kd: stair = {"x": round(px, 2), "z": round(pz, 2), "dir": [round(kd[0], 4), round(kd[1], 4)],
                            "entrance": "OSM subway_entrance %d%s" % (t.get("_id", 0), (" (" + (t.get("ref") or t.get("description") or "") + ")") if (t.get("ref") or t.get("description")) else "")}; break
        if stair: break
    if stair is None:
        for k in range(1, 6000):
            a = k * 2.399963; r = 1.2 * math.sqrt(k)
            px, pz = sx + r * math.cos(a), sz + r * math.sin(a)
            kd = stair_at(px, pz)
            if kd: stair = {"x": round(px, 2), "z": round(pz, 2), "dir": [round(kd[0], 4), round(kd[1], 4)], "entrance": "(no OSM entrance on a sidewalk here: the nearest free sidewalk)"}; break
    rec = {"city": S["city"], "name": S["name"], "label": S["label"], "style": S["style"], "osm_node": st["id"],
           "x": round(sx, 2), "z": round(sz, 2), "axis": round(axis, 4), "level": st.get("tags", {}).get("level"),
           "track_dist": round(best[0], 1), "lift": [round(lift[0], 2), round(lift[1], 2)], "entrance": why,
           "entrances_near": len(ents), "layout": S["layout"], "stairs": [stair]}
    print(rec)
    out["stations"].append(rec)
json.dump(out, open(OUT, "w"), indent=1, ensure_ascii=False)

"""perf_ab.py BEFORE.txt AFTER.txt — two `vr.sh xr cityperf` raw outputs (run/raw/xr_cityperf.txt) → a markdown table per
vantage: GPU ms, draws, triangles (before → after) + the worst CITY view (temple_spawn / north_high_back look at the temple)."""
import re, sys
def rd(f):
    o = {}
    for l in open(f):
        m = re.match(r'info (\S+)\s+fps.*gpu\s+([\d.]+)/.*draws\s+(\d+).*prims\s+(\d+)', l)
        if m: o[m[1]] = (float(m[2]), int(m[3]), int(m[4]))
    return o
a, b = rd(sys.argv[1]), rd(sys.argv[2])
print("| vantage | GPU ms | draws | triangles |\n|---|---|---|---|")
for k in a:
    if k in b: print("| %s | %.2f → %.2f | %d → %d | %dk → %dk |" % (k, a[k][0], b[k][0], a[k][1], b[k][1], a[k][2] // 1000, b[k][2] // 1000))
city = lambda d: {k: v for k, v in d.items() if k not in ("temple_spawn", "north_high_back")}
for nm, d in (("before", city(a)), ("after", city(b))):
    print("worst city view %s: GPU %.2f ms (%s) · draws %d (%s) · triangles %dk (%s)" % (nm,
        max(v[0] for v in d.values()), max(d, key=lambda k: d[k][0]), max(v[1] for v in d.values()), max(d, key=lambda k: d[k][1]),
        max(v[2] for v in d.values()) // 1000, max(d, key=lambda k: d[k][2])))

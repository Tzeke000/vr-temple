#!/usr/bin/env python3
"""LUMEN Sky Code (DK-65, skyrules-1111): the clearance check + the two diagrams for
research/sky_traffic_rules_2026-11-11.md.

  python3 sky_traffic_rules_2026-11-11_figs.py OUT_DIR [PLAN_DUMP.json]

OUT_DIR gets topdown.png, elevation.png and clearance.txt. PLAN_DUMP (optional) is a sky-plan dump made by the
harness probe (probes_c1_plan.gd style: {towers, legs, bridges, ...}); with it the figures also show TODAY's legs
and helix (dashed) and the clearance check takes every tower in the dump. Without it only the constants below are used.

Every number here is copied from the game (City-local metres, +X east, -Z north): stage_tower.gd (AT, TIERS, ROOF_Y,
HELIPADS), city_big.gd (SKYLINE, AURELION_* rects, NX/NZ), city_skylanes.gd (INTERSTATES, levels, CAR_R, HOP), the
skywalk-1111 branch (5 skywalk boxes). The SHAFT geometry is the PROPOSAL in the doc, not game code.
"""
import json, math, sys, os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle, Circle, Polygon

OUT = sys.argv[1]
DUMP = json.load(open(sys.argv[2])) if len(sys.argv) > 2 else None
os.makedirs(OUT, exist_ok=True)

CAR_R = 3.0
HOP = 8.0
LEVELS = {"N": 130.0, "E": 140.0, "S": 150.0, "W": 160.0}       # fitted at build today (sky plan dump, 11-11)
CODE_Y = 190.0                                                   # proposed emergency (Code) band
COL = {"N": "#4de6ff", "E": "#66ff80", "S": "#ffbf4d", "W": "#ff59e6", "code": "#ff4040"}   # = DIR_COLS in city_skylanes.gd
AT = (18.75, -244.0)                                             # Aurelion's base centre
ROOF_Y = 855.0
TOP_Y = 1035.0
TIERS = [(-12.5, 12.5, -12.5, 12.5, 0.0, 300.0), (-10.0, 12.5, -11.25, 11.25, 300.0, 520.0),
         (-7.0, 12.5, -9.75, 9.75, 520.0, 700.0), (-4.0, 12.5, -8.25, 8.25, 700.0, ROOF_Y)]
HELIPADS = {"W": (-23.0, 0.0), "N": (-5.0, -23.0), "S": (-5.0, 23.0)}
HELI_R = 6.0
KEEPOUT = (-24.75, -287.5, 87.0, 87.0)        # AURELION_KEEPOUT (x, z, w, d)
FUTURE_BASE = (-18.75, -281.5, 75.0, 75.0)    # AURELION_FUTURE_BASE
INTERSTATES = [("Skyway 1", "ns", -37.5, 45.0, -310.0), ("Skyway 3", "ns", 37.5, 45.0, -310.0), ("Skyway 5", "ns", 75.0, 45.0, -310.0),
               ("Crosstown 11", "ew", -112.5, -95.0, 125.0), ("Crosstown 15", "ew", -151.0, -95.0, 125.0),
               ("Crosstown 26", "ew", -262.5, -95.0, 125.0), ("Skyway 2", "ns", 0.0, 45.0, -310.0), ("Crosstown 22", "ew", -225.0, -95.0, 125.0)]
# SKYLINE: (centre x, z, footprint, tip) — body to 0.93·tip, spire above (the sky planner's box reaches the tip)
SKYLINE = [(-50.75, -244.0, 14.0, 818.0), (58.25, -172.0, 18.0, 724.0), (93.75, -207.0, 22.0, 724.0), (93.75, -281.0, 22.0, 724.0),
           (93.75, -170.0, 22.0, 683.0), (18.75, -94.0, 20.0, 631.0), (56.25, -96.0, 22.0, 631.0), (93.75, -96.0, 22.0, 631.0)]
# the two SKY-AIR lots made tall (the skywalk-1111 probe heights; footprints = today's buildings there)
SKY_AIR = [("sky air E (18.75, -170)", 18.75, -170.0, 21.45, 19.40, 760.0), ("sky air W (-56.25, -170)", -56.25, -170.0, 22.0, 22.0, 683.0)]
# skywalks (skywalk-1111): (x, z, sx, sz, deck y) — the box runs deck-0.3 … deck+3.55
SKYWALKS = [("E1", 93.75, -244.0, 4.4, 52.0, 201.6), ("E2", 93.75, -188.5, 4.4, 15.0, 168.0), ("N1", 75.0, -171.0, 15.5, 4.4, 218.4),
            ("S1", 37.0, -95.0, 16.5, 4.4, 210.0), ("S2", 75.0, -96.0, 15.5, 4.4, 235.2)]

# ---------------------------------------------------------------- the PROPOSAL: Aurelion's two lift shafts
SHAFT_UP = (-22.0, -251.0)     # climbs from the E level (arriving east on Crosstown 26) to the roof
SHAFT_DN = (-22.0, -237.0)     # descends to the E level (leaving east on Crosstown 22)
ARRIVE_Y = ROOF_Y + HOP        # 863: the level transfer from the up-shaft's top onto the pad
DEPART_Y = ROOF_Y + HOP + 10.0 # 873: the transfer off the pad to the down-shaft (10 m over the arrivals: never meet)
PAD_W = (AT[0] + HELIPADS["W"][0], AT[1] + HELIPADS["W"][1])     # (-4.25, -244)


def seg(a, b, step=1.0):
    n = max(1, int(math.ceil(math.dist(a, b) / step)))
    return [tuple(a[i] + (b[i] - a[i]) * k / n for i in range(3)) for k in range(n + 1)]


def path(corners):
    out = []
    for a, b in zip(corners, corners[1:]):
        s = seg(a, b)
        out.extend(s if not out else s[1:])
    return out


E = LEVELS["E"]
UP = path([(-60.0, E, -262.5), (SHAFT_UP[0], E, -262.5), (SHAFT_UP[0], E, SHAFT_UP[1]), (SHAFT_UP[0], ARRIVE_Y, SHAFT_UP[1]),
           (PAD_W[0], ARRIVE_Y, PAD_W[1]), (PAD_W[0], ROOF_Y, PAD_W[1])])
DN = path([(PAD_W[0], ROOF_Y, PAD_W[1]), (PAD_W[0], DEPART_Y, PAD_W[1]), (SHAFT_DN[0], DEPART_Y, SHAFT_DN[1]),
           (SHAFT_DN[0], E, SHAFT_DN[1]), (SHAFT_DN[0], E, -225.0), (60.0, E, -225.0)])


# ---------------------------------------------------------------- obstacles (AABBs: x0, x1, y0, y1, z0, z1, label, kind)
def box_c(x, z, sx, sz, y0, y1, label, kind):
    return (x - sx / 2, x + sx / 2, y0, y1, z - sz / 2, z + sz / 2, label, kind)


obs = []
for t in TIERS:
    obs.append((AT[0] + t[0], AT[0] + t[1], t[4], t[5], AT[1] + t[2], AT[1] + t[3], "Aurelion tier %d–%d m" % (t[4], t[5]), "aurelion"))
obs.append(box_c(AT[0], AT[1], 6.0, 6.0, ROOF_Y, TOP_Y, "Aurelion spire", "aurelion"))
obs.append(box_c(AT[0], AT[1], 28.0, 28.0, ROOF_Y - 2.5, ROOF_Y + 1.25, "Aurelion roof deck + parapet", "aurelion"))
for k in ("N", "S"):
    hx, hz = AT[0] + HELIPADS[k][0], AT[1] + HELIPADS[k][1]
    obs.append(box_c(hx, hz, 2 * HELI_R + 2, 2 * HELI_R + 2, ROOF_Y - 1.0, ROOF_Y + 2.0, "helipad %s deck" % k, "pad"))
for x, z, w, tip in SKYLINE:
    obs.append(box_c(x, z, w, w, 0.0, tip + 2.0, "supertall %d m (%.2f, %.0f)" % (tip, x, z), "skyline"))
for lab, x, z, sx, sz, tip in SKY_AIR:
    obs.append(box_c(x, z, sx, sz, 0.0, tip + 2.0, lab + " %d m" % tip, "skyair"))
for lab, x, z, sx, sz, y in SKYWALKS:
    obs.append(box_c(x, z, sx, sz, y - 0.3, y + 3.55, "skywalk %s %.0f m" % (lab, y), "skywalk"))
if DUMP:
    for t in DUMP["towers"]:
        (x, z), (sx, sy, sz) = t["c"], t["s"]
        if abs(x - AT[0]) > 220 or abs(z - AT[1]) > 220 or t.get("shape") == "supertall":
            continue
        if any(abs(x - s[1]) < 1 and abs(z - s[2]) < 1 for s in SKY_AIR):
            continue           # replaced by the tall version above
        extra = 2.0 + (14.5 if t.get("shape") == "stepped" else 0.0)
        obs.append(box_c(x, z, sx, sz, 0.0, sy + extra, "%s %.0f m (%.2f, %.0f)" % (t.get("shape", "box"), sy, x, z), "tower"))


def gap(p, b):
    """distance from point p to box b (0 inside)"""
    dx = max(b[0] - p[0], 0.0, p[0] - b[1]); dy = max(b[2] - p[1], 0.0, p[1] - b[3]); dz = max(b[4] - p[2], 0.0, p[2] - b[5])
    return math.sqrt(dx * dx + dy * dy + dz * dz)


lines = ["LUMEN Sky Code — Aurelion lift shafts: clearance of the car's %.0f m sphere (surface) to every obstacle" % CAR_R,
         "shafts: UP %s, DOWN %s; transfer to the W pad %s at %.0f / %.0f m" % (SHAFT_UP, SHAFT_DN, PAD_W, ARRIVE_Y, DEPART_Y),
         "obstacles checked: %d (plan dump: %s)" % (len(obs), "yes" if DUMP else "no — constants only"), ""]
worst_all = INF = float("inf")
for name, P in (("UP (arrive)", UP), ("DOWN (depart)", DN)):
    best = {}
    for p in P:
        for b in obs:
            g = gap(p, b) - CAR_R
            if g < best.get(b[6], (INF,))[0]:
                best[b[6]] = (g, p, b[7])
    lines.append("%s: %d samples" % (name, len(P)))
    for lab, (g, p, kind) in sorted(best.items(), key=lambda kv: kv[1][0])[:8]:
        lines.append("   %6.1f m  %-44s at (%.1f, %.0f, %.1f)" % (g, lab, p[0], p[1], p[2]))
    worst_all = min(worst_all, min(v[0] for v in best.values()))
    for kind in ("skyair", "skywalk", "skyline", "aurelion"):
        ks = [v[0] for v in best.values() if v[2] == kind]
        if ks:
            lines.append("   nearest %-9s %.1f m" % (kind, min(ks)))
# the pad's own airspace: the shaft cars' spheres vs the W pad deck circle, while still in the shafts
pad_gap = min(math.hypot(s[0] - PAD_W[0], s[1] - PAD_W[1]) for s in (SHAFT_UP, SHAFT_DN)) - HELI_R - CAR_R
fb = FUTURE_BASE
fut_gap = min(abs(s[0] - fb[0]) for s in (SHAFT_UP, SHAFT_DN)) - CAR_R
lane_gap = {nm: min(abs((s[0] if ax == "ns" else s[1]) - at) for s in (SHAFT_UP, SHAFT_DN)) for nm, ax, at, a, b in INTERSTATES
            if (ax == "ns" and abs(at - SHAFT_UP[0]) < 40) or (ax == "ew" and abs(at - SHAFT_UP[1]) < 40)}
lines += ["", "shaft column → W pad deck edge: %.1f m (car surface)" % pad_gap,
          "shaft column → future-base footprint edge (x −18.75): %.1f m (car surface; the shafts stand in the 6 m plaza ring)" % fut_gap,
          "shaft centre → nearby interstate centrelines (lateral m; _band_cross needs ≥ CAR_R + 4 = 7): %s" % {k: round(v, 1) for k, v in lane_gap.items()},
          "shaft UP ↔ DOWN centres: %.1f m (≥ 2·CAR_R + 8 = 14, SPIRAL_SEP's rule)" % math.dist(SHAFT_UP, SHAFT_DN),
          "WORST clearance on both shaft legs: %.1f m (≥ 2 m wanted = CAR_R + 2 as CB13b/SW4)" % worst_all]
# skywalks vs the bands: vertical room under each walk on every lane it spans
lines += ["", "skywalks vs each band (m between the car sphere and the walk: under = to the deck underside, over = above its roof):"]
for lab, x, z, sx, sz, y in SKYWALKS:
    over = [nm for nm, ax, at, a, b in INTERSTATES if (ax == "ns" and x - sx / 2 < at < x + sx / 2) or (ax == "ew" and z - sz / 2 < at < z + sz / 2)]
    room = []
    for k, v in list(LEVELS.items()) + [("code", CODE_Y)]:
        g = (y - 0.3) - (v + CAR_R) if v < y else (v - CAR_R) - (y + 3.55)     # under the deck / over the roof
        room.append("%s %s %.1f" % (k, "under" if v < y else "over", g) if g < 40 else "%s ok" % k)
    lines.append("   %s %.1f m over %s: %s" % (lab, y, over or "no interstate (a plain street)", ", ".join(room)))
open(os.path.join(OUT, "clearance.txt"), "w").write("\n".join(lines) + "\n")
print("\n".join(lines))

# ---------------------------------------------------------------- figure 1: top-down
plt.rcParams.update({"font.size": 7})
cm = plt.get_cmap("magma")
fig, ax = plt.subplots(figsize=(9, 9), dpi=100)
fig.patch.set_facecolor("#1b1c20"); ax.set_facecolor("#25262c")
ax.add_patch(Rectangle(KEEPOUT[:2], KEEPOUT[2], KEEPOUT[3], fill=False, ec="#ffcc55", lw=0.8, ls=":", zorder=4))
ax.add_patch(Rectangle(FUTURE_BASE[:2], FUTURE_BASE[2], FUTURE_BASE[3], fc="#ffcc5512", ec="#ffcc5580", lw=0.6, zorder=3))
ax.text(FUTURE_BASE[0] + 2, FUTURE_BASE[1] + 4, "Aurelion future base (keep-out dotted)", color="#ffcc55", fontsize=6, zorder=9)
for nm, axis, at, a, b in INTERSTATES:
    if axis == "ns":
        ax.plot([at, at], [a, b], color="#9aa0aa", lw=6, alpha=0.18, solid_capstyle="butt", zorder=1)
        ax.annotate("", xy=(at - 2.5, b + 10), xytext=(at - 2.5, b + 40), arrowprops=dict(arrowstyle="-|>", color=COL["N"], lw=1.0), zorder=7)
        ax.annotate("", xy=(at + 2.5, a - 10), xytext=(at + 2.5, a - 40), arrowprops=dict(arrowstyle="-|>", color=COL["S"], lw=1.0), zorder=7)
        ax.text(at + 4, -68, nm, color="#cccccc", fontsize=5.5, ha="left", rotation=90, va="bottom", clip_on=True)
    else:
        ax.plot([a, b], [at, at], color="#9aa0aa", lw=6, alpha=0.18, solid_capstyle="butt", zorder=1)
        ax.annotate("", xy=(b - 10, at + 2.5), xytext=(b - 40, at + 2.5), arrowprops=dict(arrowstyle="-|>", color=COL["E"], lw=1.0), zorder=7)
        ax.annotate("", xy=(a + 10, at - 2.5), xytext=(a + 40, at - 2.5), arrowprops=dict(arrowstyle="-|>", color=COL["W"], lw=1.0), zorder=7)
        ax.text(b + 3, at, nm, color="#cccccc", fontsize=5.5, va="center")
if DUMP:
    for t in DUMP["towers"]:
        (x, z), (w, h, d) = t["c"], t["s"]
        if any(abs(x - s[1]) < 1 and abs(z - s[2]) < 1 for s in SKY_AIR):
            continue
        ax.add_patch(Rectangle((x - w / 2, z - d / 2), w, d, fc=cm(min(1.0, h / 900.0) * 0.85 + 0.1), ec="#00000080", lw=0.3, zorder=3))
    for lg in DUMP["legs"]:
        P = lg["pts"]; hi = max(p[1] for p in P) > 300
        ax.plot([p[0] for p in P], [p[2] for p in P], color="#8899aa" if hi else "#5fd0ff", lw=0.6 if hi else 0.5, ls="--" if hi else "-",
                alpha=0.55, zorder=2)
for x, z, w, tip in SKYLINE:
    ax.add_patch(Rectangle((x - w / 2, z - w / 2), w, w, fc=cm(min(1.0, tip / 1000.0) * 0.85 + 0.1), ec="white", lw=0.4, zorder=4))
    ax.text(x, z + w / 2 + 5, "%d" % tip, color="white", fontsize=5.5, ha="center", zorder=9)
for lab, x, z, sx, sz, tip in SKY_AIR:
    ax.add_patch(Rectangle((x - sx / 2, z - sz / 2), sx, sz, fc=cm(min(1.0, tip / 1000.0) * 0.85 + 0.1), ec="#7fff7f", lw=1.6, zorder=5))
    ax.text(x, z - sz / 2 - 4, "SKY AIR → %d m" % tip, color="#7fff7f", fontsize=6.5, ha="center", va="top", weight="bold", zorder=9)
ax.add_patch(Rectangle((AT[0] - 12.5, AT[1] - 12.5), 25, 25, fc="#ffd36a", ec="white", lw=1.2, zorder=6))
ax.text(AT[0], AT[1], "AURELION\n1035", color="black", fontsize=6, ha="center", va="center", weight="bold", zorder=7)
for k, (dx, dz) in HELIPADS.items():
    ax.add_patch(Circle((AT[0] + dx, AT[1] + dz), HELI_R, fc="#2a2d33", ec="#3cff6e" if k == "W" else "#888888", lw=1.0, zorder=7))
for (sx, sz), c, lab, dy in ((SHAFT_UP, "#3cff6e", "LIFT UP", -7), (SHAFT_DN, "#ffb347", "LIFT DOWN", 7)):
    ax.add_patch(Circle((sx, sz), CAR_R + 1, fc=c, ec="white", lw=0.8, zorder=8))
    ax.text(sx + 2, sz + dy, lab, color=c, fontsize=6.5, ha="left", va="center", weight="bold", zorder=9,
            bbox=dict(fc="#1b1c20", ec="none", alpha=0.7, pad=0.5))
for P, c in ((UP, "#3cff6e"), (DN, "#ffb347")):
    ax.plot([p[0] for p in P], [p[2] for p in P], color=c, lw=1.6, zorder=8)
for lab, x, z, sx, sz, y in SKYWALKS:
    ax.add_patch(Rectangle((x - sx / 2, z - sz / 2), sx, sz, fc="#30f0ff", ec="white", lw=0.6, zorder=8))
    ax.text(x + 4, z - 4, "%s %.0f" % (lab, y), color="#30f0ff", fontsize=5.5, zorder=9)
ax.set_xlim(-140, 160); ax.set_ylim(-330, -60); ax.set_aspect("equal")
ax.invert_yaxis()   # north (−Z) at the top of the page
ax.tick_params(colors="#aaaaaa", labelsize=6)
for sp in ax.spines.values(): sp.set_color("#555")
ax.set_xlabel("x (m, east →)", color="#aaaaaa"); ax.set_ylabel("z (m, north ↑ = −z)", color="#aaaaaa")
ax.set_title("LUMEN SKY CODE (DK-65 proposal) — top-down, City-local m, north up\n"
             "green/orange = Aurelion LIFT shafts + their legs (arrive east on Crosstown 26, leave east on Crosstown 22)\n"
             "dashed grey = TODAY's helix legs (retired) · arrows = level colour of each direction (N cyan, E green, S amber, W magenta)\n"
             "green-outlined = the two sky-air lots made tall (≥ 518 m) · cyan = skywalks (deck m)", color="white", fontsize=7.5)
plt.tight_layout()
fig.savefig(os.path.join(OUT, "topdown.png"), facecolor=fig.get_facecolor(), dpi=100)
plt.close(fig)

# ---------------------------------------------------------------- figure 2: side elevation (looking north: x across, y up)
fig, ax = plt.subplots(figsize=(9, 9), dpi=100)
fig.patch.set_facecolor("#1b1c20"); ax.set_facecolor("#14161c")
x0, x1 = -110, 130
for k, y in LEVELS.items():
    ax.axhspan(y - CAR_R, y + CAR_R, color=COL[k], alpha=0.25, zorder=1)
    left = k in ("N", "S")
    ax.text(x0 + 2 if left else x1 - 2, y, "%s %d" % (k, y), color=COL[k], fontsize=6.5, ha="left" if left else "right", va="center",
            zorder=9, bbox=dict(fc="#14161c", ec="none", alpha=0.8, pad=0.3))
ax.axhspan(CODE_Y - CAR_R, CODE_Y + CAR_R, color=COL["code"], alpha=0.25, zorder=1)
ax.text(x1 - 2, CODE_Y, "CODE %d (police/fire)" % CODE_Y, color=COL["code"], fontsize=6.5, ha="right", va="center", zorder=9)
ax.axhspan(0, 125, color="#ffffff", alpha=0.03, zorder=0)
ax.text(x0 + 2, 40, "roofs (pads 79–122 m)\nno cruising below the bands", color="#888888", fontsize=6)
for t in TIERS:
    ax.add_patch(Rectangle((AT[0] + t[0], t[4]), t[1] - t[0], t[5] - t[4], fc="#ffd36a", ec="#00000060", lw=0.4, zorder=3))
ax.add_patch(Rectangle((AT[0] - 3, ROOF_Y), 6, TOP_Y - ROOF_Y, fc="#ffd36a", zorder=3))
ax.add_patch(Rectangle((AT[0] - 14, ROOF_Y - 2.5), 28, 3.75, fc="#e0c060", zorder=3))
ax.plot([PAD_W[0] - HELI_R, PAD_W[0] + HELI_R], [ROOF_Y, ROOF_Y], color="#3cff6e", lw=3, zorder=6)
ax.text(PAD_W[0], ROOF_Y + 18, "W helipad 855", color="#3cff6e", fontsize=6.5, ha="center", zorder=9)
ax.text(AT[0] + 16, 450, "AURELION", color="#ffd36a", fontsize=8, rotation=90, va="center", weight="bold")
# buildings in the section band z −290 … −150, drawn by x (nearer = more opaque)
for x, z, w, tip in SKYLINE:
    if -300 < z < -150:
        ax.add_patch(Rectangle((x - w / 2, 0), w, tip, fc="#7a5ca8", ec="#00000080", lw=0.4, alpha=0.75 if abs(z + 244) < 40 else 0.4, zorder=2))
        ax.text(x, tip + 8, "%d" % tip, color="#bbb", fontsize=5.5, ha="center")
for lab, x, z, sx, sz, tip in SKY_AIR:
    ax.add_patch(Rectangle((x - sx / 2, 0), sx, tip, fc="#3f8f4f", ec="#7fff7f", lw=1.2, alpha=0.45, zorder=2))
    ax.text(x, tip + 8, "sky air %d" % tip, color="#7fff7f", fontsize=6, ha="center", weight="bold")
for lab, x, z, sx, sz, y in SKYWALKS:
    if -300 < z < -150:
        ax.add_patch(Rectangle((x - sx / 2, y - 0.3), sx, 3.85, fc="#30f0ff", zorder=6))
        ax.text(x + sx / 2 + 1, y, lab, color="#30f0ff", fontsize=5.5, va="center")
if DUMP:
    for lg in DUMP["legs"]:
        P = lg["pts"]
        if max(p[1] for p in P) > 300:
            ax.plot([p[0] for p in P], [p[1] for p in P], color="#8899aa", lw=0.4, ls="--", alpha=0.6, zorder=2)
for P, c in ((UP, "#3cff6e"), (DN, "#ffb347")):
    ax.plot([p[0] for p in P], [p[1] for p in P], color=c, lw=1.6, zorder=7)
for (sx, sz), c in ((SHAFT_UP, "#3cff6e"), (SHAFT_DN, "#ffb347")):
    for y in range(int(LEVELS["N"]), int(ROOF_Y), 40):
        ax.plot([sx - 4, sx + 4], [y, y], color=c, lw=0.8, alpha=0.6, zorder=6)
ax.text(SHAFT_UP[0] - 6, 520, "LIFT shafts\n(holo rings every 20 m)\nUP z −251 · DOWN z −237\n6–12 m/s vertical", color="#dddddd",
        fontsize=6.5, ha="right", va="center", zorder=9)
ax.set_xlim(x0, x1); ax.set_ylim(0, 1060)
ax.tick_params(colors="#aaaaaa", labelsize=6)
for sp in ax.spines.values(): sp.set_color("#555")
ax.set_xlabel("x (m, east →) — buildings from the strip z −300 … −150 (Aurelion's row brighter)", color="#aaaaaa")
ax.set_ylabel("height (m)", color="#aaaaaa")
ax.set_title("LUMEN SKY CODE — side elevation looking north\n"
             "bands: N 130 · E 140 · S 150 · W 160 (cruise) · CODE 190 · skywalks 168–235 above · lifts up to 863 / 873\n"
             "dashed grey = TODAY's helix (retired)", color="white", fontsize=7.5)
plt.tight_layout()
fig.savefig(os.path.join(OUT, "elevation.png"), facecolor=fig.get_facecolor(), dpi=100)
plt.close(fig)

# keep each picture < 150 KB (Iris's image guard): palette-quantise if needed
try:
    from PIL import Image
    for nm in ("topdown.png", "elevation.png"):
        p = os.path.join(OUT, nm)
        if os.path.getsize(p) > 145_000:
            Image.open(p).convert("RGB").quantize(colors=96).save(p, optimize=True)
        print(nm, os.path.getsize(p), "bytes", Image.open(p).size)
except ImportError:
    pass

#!/usr/bin/env python3
"""THE LUMEN SKY CODE AS BUILT (skycode-1111, DK-65): a top-down + a side elevation of the BUILT plan.
  OUT=/tmp/sc.json godot --headless --path <project> -s <harness>/probes/skycode_dump.gd
  python3 research/sky_code_built_figs.py /tmp/sc.json OUT_DIR        (matplotlib; 900 px PNGs)
"""
import json, os, sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle, Circle

D = json.load(open(sys.argv[1])); OUT = sys.argv[2]; os.makedirs(OUT, exist_ok=True)
LV = D["levels"]; TIERS = D["tiers"]
DIRC = ["#4de6ff", "#66ff80", "#ffbf4d", "#ff59e6"]           # N E S W (the game's DIR_COLS)
TIERC = ["#333333", "#1f77b4", "#9467bd", "#d62728"]
SKY_AIR = [(18.75, -170.0), (-56.25, -170.0)]

def lvl_col(y):
    for t in TIERS:
        for q in range(4):
            if abs(y - t[q]) < 0.6: return DIRC[q]
    return None

# ---- top-down
fig, ax = plt.subplots(figsize=(9, 9), dpi=100)
for t in D["towers"]:
    cx, cz = t["c"]; sx, sy, sz = t["s"]
    if cx < -120 or cx > 140 or cz < -340 or cz > 70: continue
    h = max(t["top"], sy)
    col = "#555" if h > 500 else ("#999" if h > 150 else "#ccc")
    air = any(abs(cx - a) < 3 and abs(cz - b) < 3 for a, b in SKY_AIR)
    ax.add_patch(Rectangle((cx - sx / 2, cz - sz / 2), sx, sz, fc="#e8a33d" if air else col, ec="none", alpha=0.9, zorder=1))
    if h > 500: ax.text(cx, cz, "%d" % h, fontsize=6, ha="center", va="center", color="white", zorder=2)
for ln in D["lanes"]:
    name, axis, at, a, b = ln
    if axis == "ns": ax.plot([at, at], [a, b], color="#bbb", lw=0.6, ls=":", zorder=0)
    else: ax.plot([a, b], [at, at], color="#bbb", lw=0.6, ls=":", zorder=0)
for sh in D["shuttles"]:
    P = sh["pts"]
    ax.plot([p[0] for p in P], [p[2] for p in P], color=TIERC[sh["tier"]], lw=0.8, alpha=0.5, zorder=3)
for lg in D["legs"]:
    P = lg["pts"]
    for i in range(1, len(P)):
        c = lvl_col(P[i][1]) or "#000"
        ax.plot([P[i-1][0], P[i][0]], [P[i-1][2], P[i][2]], color=c, lw=2.0 if c != "#000" else 1.0, zorder=4)
for c in D["turn_cols"]: ax.add_patch(Circle(tuple(c), 9, fc="none", ec="white", lw=1.2, zorder=5)); ax.add_patch(Circle(tuple(c), 9, fc="none", ec="k", lw=0.5, ls="--", zorder=5))
for c in D["uturn_cols"]: ax.add_patch(Circle(tuple(c), 5, fc="none", ec="#888", lw=0.8, zorder=5))
for s in D["shafts"]:
    ax.add_patch(Circle(tuple(s["up"]), 5.5, fc="#4dff73", ec="k", lw=0.6, zorder=6)); ax.text(s["up"][0] - 8, s["up"][1] - 3, "UP", fontsize=7, ha="right")
    ax.add_patch(Circle(tuple(s["down"]), 5.5, fc="#ffb840", ec="k", lw=0.6, zorder=6)); ax.text(s["down"][0] - 8, s["down"][1] + 6, "DOWN", fontsize=7, ha="right")
for w in D["skywalks"]: ax.plot([w["a"][0], w["b"][0]], [w["a"][1], w["b"][1]], color="#00a0a0", lw=3, zorder=6)
for p in D["pads"]: ax.add_patch(Circle((p[0], p[2]), 6, fc="#3dff66", ec="k", lw=0.6, zorder=7))
g = [m for m in D["markers"] if m[3] == "gate"]
ax.scatter([m[0] for m in g], [m[2] for m in g], s=2, c="k", zorder=8)
ax.set_xlim(-125, 140); ax.set_ylim(70, -345); ax.set_aspect("equal")
ax.set_title("LUMEN SKY CODE as built (skycode-1111): top-down, north up · lap %.0f s · conflicts %d" % (D["lap"], len(D["conflicts"])), fontsize=9)
ax.text(-122, 66, "pad legs coloured by their level (N cyan · E green · S amber · W magenta; black = column / hop)\n"
        "shuttles by tier: grey street · blue 400 m · purple 600 m · red 800 m · teal = skywalks · circles = turn columns\n"
        "orange lots = the two SKY AIR supertalls (760 / 683 m) · UP / DOWN = Aurelion's lift shafts · green = pads",
        fontsize=7, va="bottom")
ax.set_xlabel("x (m, east →)"); ax.set_ylabel("z (m, north ↑ = −z)")
fig.tight_layout(); fig.savefig(os.path.join(OUT, "skycode_topdown.png"), dpi=100); plt.close(fig)

# ---- side elevation looking north (x vs y)
fig, ax = plt.subplots(figsize=(9, 9), dpi=100)
for t in D["towers"]:
    cx, cz = t["c"]; sx, sy, sz = t["s"]
    if cx < -120 or cx > 140 or cz < -300 or cz > -90: continue
    h = max(t["top"], sy)
    air = any(abs(cx - a) < 3 and abs(cz - b) < 3 for a, b in SKY_AIR)
    ax.add_patch(Rectangle((cx - sx / 2, 0), sx, h, fc="#e8a33d" if air else ("#666" if h > 500 else "#aaa"), ec="none", alpha=0.35 if not air else 0.6, zorder=1))
for ti, t in enumerate(TIERS):
    for q in range(4): ax.axhline(t[q], color=DIRC[q], lw=0.6, alpha=0.8, zorder=2)
    ax.text(137, t[0] - 4, ["street", "400", "600", "800"][ti] + " tier", fontsize=7, ha="right", va="top")
ax.axhline(D["code"], color="red", lw=0.8, ls="--", zorder=2); ax.text(137, D["code"] + 3, "CODE %d" % D["code"], fontsize=7, ha="right", color="red")
for sh in D["shuttles"]:
    P = sh["pts"]; ax.plot([p[0] for p in P], [p[1] for p in P], color=TIERC[sh["tier"]], lw=0.8, alpha=0.6, zorder=3)
for lg in D["legs"]:
    P = lg["pts"]; ax.plot([p[0] for p in P], [p[1] for p in P], color="k", lw=1.0, zorder=4)
for s in D["shafts"]:
    ax.plot([s["up"][0] - 1.5] * 2, [LV[0], 863], color="#2ecc55", lw=3, zorder=5); ax.plot([s["down"][0] + 1.5] * 2, [LV[0], 873], color="#ff9f1a", lw=3, zorder=5)
    ax.text(s["up"][0] - 4, 500, "LIFT ▲ / ▼", rotation=90, fontsize=8, ha="right")
for w in D["skywalks"]: ax.plot([w["a"][0], w["b"][0]], [w["y"], w["y"]], color="#00a0a0", lw=4, zorder=6)
for p in D["pads"]: ax.plot(p[0], p[1], "s", color="#3dff66", mec="k", ms=5, zorder=7)
ax.set_xlim(-125, 140); ax.set_ylim(0, 900)
ax.set_title("LUMEN SKY CODE as built: side elevation looking north (x vs height) · bands 10 m apart per tier", fontsize=9)
ax.set_xlabel("x (m)"); ax.set_ylabel("height (m)")
fig.tight_layout(); fig.savefig(os.path.join(OUT, "skycode_elevation.png"), dpi=100); plt.close(fig)
print("wrote", OUT)

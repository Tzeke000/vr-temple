#!/bin/bash
# city2shots.sh — CITY v2 (branch city2-1031): stills + render cost of a district ALONE (scenes/city2_test.tscn) on a
# private Xvfb :83 + Vulkan (the V100), no bot ports, no lock needed. Same probe for the CURRENT City (--old) = A/B.
#   city2shots.sh OUTDIR [district=midtown_nyc] [extra args: --old --day --seed=N --vantages=a,b]
#   → OUTDIR/<vantage>.png (1280×720), OUTDIR/perf[_old].json, OUTDIR/sheet[_old].jpg (≤ 900 px wide — LOOK at that)
HERE=$(dirname "$(readlink -f "$0")")
P=${VR_PROJECT:-/data/projects/vr_iris/wt_city2_project}
OUT=${1:?outdir}; D=${2:-midtown_nyc}; shift 2 2>/dev/null; mkdir -p "$OUT"
xdpyinfo -display :83 >/dev/null 2>&1 || { Xvfb :83 -screen 0 1280x720x24 -nolisten tcp >/dev/null 2>&1 & sleep 1; }
TAG=""; [[ " $* " == *" --old "* ]] && TAG=_old
cd "$P" && DISPLAY=:83 timeout ${C2_SECS:-600} ~/.local/bin/godot --path . --rendering-driver vulkan --resolution 1280x720 \
  res://scenes/city2_test.tscn -- --city2="$D" --shots="$OUT" --perf="$OUT/perf$TAG.json" "$@" 2>&1 | grep -E "CITY2|VANTAGE|ERROR|error" | head -40
python3 -I "$HERE/city2_sheet.py" "$OUT" "$OUT/sheet$TAG.jpg" "$TAG"

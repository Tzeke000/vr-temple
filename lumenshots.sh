#!/bin/bash
# lumenshots.sh OUTDIR [spots]   (11-01, branch lumen-1101) — stills of LUMEN's "younger cyberpunk" districts (shot.gd spots
# lumen_*: street / swing height / rooftop + landing pad / night / market / a flying car / noon vs dusk windows) on the V100
# under Xvfb :79, desktop renderer, 1280x720 → OUTDIR/sheet.jpg (≤ 900 px wide, via city2_sheet.py). env VR_PROJECT=<worktree>.
O=${1:?outdir}; S=${2:-lumen_street,lumen_swing,lumen_holo,lumen_garden,lumen_rooftop,lumen_car,lumen_market,lumen_night,lumen_noon,lumen_dusk_high}
P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=$HOME/.local/bin/godot; H=$(dirname "$(readlink -f "$0")")
mkdir -p "$O"
xdpyinfo -display :79 >/dev/null 2>&1 || { Xvfb :79 -screen 0 1600x1200x24 -nolisten tcp </dev/null >/tmp/xvfb79.log 2>&1 & sleep 1; }
X=/tmp/lumenshots_xdg_$$; rm -rf $X; mkdir -p "$X/godot/app_userdata/VR Iris"
cd $P && DISPLAY=:79 XDG_DATA_HOME=$X SHOT_SPOTS=$S SHOT_DIR="$O" timeout 420 $G --path . --rendering-driver vulkan --resolution 1280x720 -- --desktop --shot > "$O/shot.log" 2>&1
rm -rf $X
echo "saved: $(grep -c 'SHOT SAVED' "$O/shot.log")"; grep "SCRIPT ERROR" -A3 "$O/shot.log" | head
python3 -I "$H/city2_sheet.py" "$O" "$O/sheet.jpg"

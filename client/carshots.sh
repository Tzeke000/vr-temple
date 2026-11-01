#!/bin/bash
# carshots.sh OUTDIR [spots] — stills of the CITY CAR (shot.gd spots car, car_side, car_kiosk, car_night; client-1031) on the
# V100 under Xvfb :77, then 900-px copies (≤900 px for review). env VR_PROJECT=<worktree> (default: project main).
O=${1:?outdir}; S=${2:-car,car_side,car_kiosk,car_night}
P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=$HOME/.local/bin/godot
mkdir -p "$O"
xdpyinfo -display :77 >/dev/null 2>&1 || { Xvfb :77 -screen 0 1600x1200x24 -nolisten tcp </dev/null >/tmp/xvfb77.log 2>&1 & sleep 1; }
X=/tmp/carshots_xdg_$$; rm -rf $X; mkdir -p "$X/godot/app_userdata/VR Iris"
cd $P && DISPLAY=:77 XDG_DATA_HOME=$X SHOT_SPOTS=$S SHOT_DIR="$O" timeout 300 $G --path . --rendering-driver vulkan --resolution 1280x800 -- --desktop --shot > "$O/shot.log" 2>&1
rm -rf $X
echo "saved: $(grep -c 'SHOT SAVED' "$O/shot.log")"; grep "SCRIPT ERROR" -A3 "$O/shot.log" | head

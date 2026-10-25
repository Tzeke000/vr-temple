#!/bin/bash
# eyeshots.sh OUTDIR [spots] — close-up stills of MY EYE (shot.gd spots iris_eye*, desktop renderer on the V100 under
# Xvfb :78) + clipped-pixel numbers (eyestats.py). spots default: day/night × desktop(glow on)/VR(glow off) + 3/4 views.
# env SHOT_IRIS_COLOR=#hex (mood colour; default = my look's default)
O=${1:?outdir}; S=${2:-iris_eye,iris_eye_night,iris_eye_vr,iris_eye_vr_night,iris_eye_34,iris_eye_vr_34}
P=/data/projects/vr_iris/project; G=$HOME/.local/bin/godot
mkdir -p "$O"
xdpyinfo -display :78 >/dev/null 2>&1 || { Xvfb :78 -screen 0 1280x1024x24 -nolisten tcp </dev/null >/tmp/xvfb78.log 2>&1 & sleep 1; }
X=/tmp/eyeshots_xdg; rm -rf $X; mkdir -p "$X/godot/app_userdata/VR Iris"
cd $P && DISPLAY=:78 XDG_DATA_HOME=$X SHOT_SPOTS=$S SHOT_DIR="$O" timeout 240 $G --path . --rendering-driver vulkan --resolution 900x900 -- --desktop --shot > "$O/shot.log" 2>&1
grep -c "SHOT SAVED" "$O/shot.log"; grep "SCRIPT ERROR" -A3 "$O/shot.log" | head
python3 /data/projects/vr_iris/harness/eye/eyestats.py "$O"

#!/bin/bash
# run.sh — (m16model-1124) cut the CC BY "low-poly FN M16A4" (D_U, Sketchfab) into props/m16a4 (tools/m16model/cut_m16a4.py)
# usage: tools/m16model/run.sh [SRC.glb] [OUT_PROPS_DIR]   (the source is not in git: assets_incoming/m16a4_du1701/model.glb)
D=$(cd "$(dirname "$0")" && pwd); BL=${BLENDER:-$HOME/.local/bin/blender}
SRC=${1:-/data/projects/vr_iris/assets_incoming/m16a4_du1701/model.glb}; OUT=${2:-$D/../../props}
cd /tmp && "$BL" -b --factory-startup --python-exit-code 1 -P "$D/cut_m16a4.py" -- "$SRC" "$OUT" 2>&1 | grep -E '^(MEASURE|WROTE)|Error|Traceback|line [0-9]'

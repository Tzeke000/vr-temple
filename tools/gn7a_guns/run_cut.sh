#!/bin/bash
# run_cut.sh KIND [prep] — cut assets_in/sf_guns_1116/<src>/model.glb with cuts.json into OUT (default: props/<KIND>/ of this worktree)
D=$(cd "$(dirname "$0")" && pwd); K=$1; MODE=$2
SRC=$(python3 -c "import json;print(json.load(open('$D/cuts.json'))['$K']['src'])")
A=${GN7A_ASSETS:-/data/projects/vr_iris/assets_in/sf_guns_1116}
OUT=${GN7A_OUT:-$D/../../props/$K}
mkdir -p "$OUT"
BL=${BLENDER:-$HOME/.local/bin/blender}
"$BL" -b --factory-startup --python-exit-code 1 -P "$D/cut.py" -- "$D/cuts.json" "$K" "$A/$SRC/model.glb" "$OUT" $MODE 2>&1 | grep -E '^(PART|MAGCENTRE|PIVOT|ALL|PIECES|PC|EMPTY)|Error|Traceback|rror:'

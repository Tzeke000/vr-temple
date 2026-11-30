#!/bin/bash
# run.sh — (b9rails-1123) build props/att_* (the M16A4: tools/m16model/run.sh) (headless Blender, our own geometry: tools/b9rails/build.py)
D=$(cd "$(dirname "$0")" && pwd); BL=${BLENDER:-$HOME/.local/bin/blender}
"$BL" -b --factory-startup --python-exit-code 1 -P "$D/build.py" -- "$D/../../props" 2>&1 | grep -E '^WROTE|Error|Traceback|line [0-9]'

#!/bin/bash
# run.sh [KEY…] — (attach9b-1124, DK-9B attachments) prep the downloaded CC-BY rail attachments into props/<id>/<id>.glb
#   (the sources are NOT in git: /data/projects/vr_iris/assets_incoming/attach9b/<key>/model.glb + SOURCE.json); LOOK=dir → 3 views each
D=$(cd "$(dirname "$0")" && pwd); A=${ATT_ASSETS:-/data/projects/vr_iris/assets_incoming/attach9b}; BL=${BLENDER:-$HOME/.local/bin/blender}
OUTR=${ATT_OUT:-$D/../../props}
for k in ${@:-acog_goldberg scope_leupold peq15_du1701 light_m952v m203_du1701}; do
  id=$(python3 -I -c "import json,sys;print(json.load(open(sys.argv[1]))[sys.argv[2]]['id'])" "$D/attach.json" "$k")
  o=$OUTR/$id; mkdir -p "$o"
  ( cd /tmp && "$BL" -b --factory-startup --python-exit-code 1 -P "$D/prep.py" -- "$D/attach.json" "$k" "$A/$k/model.glb" "$o/$id.glb" ${LOOK:+look $LOOK} 2>&1 ) \
    | grep -E '^(LENS|GLASS|EMIT|FIT|PARTS|FRONT|BOUNDS|FACES|MATS|SURFACES|WROTE|BLANK)|Error|Traceback|line [0-9]' | sed "s|^|$k |"
done

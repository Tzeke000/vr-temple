#!/bin/bash
# run.sh [KEY…] — (attach9c-1124, DK-9B round 2) prep the downloaded CC-BY attachments into props/<id>/<id>.glb (tools/attach9c/prep.py =
#   attach9b's + keep / head_scale / add_mount); sources NOT in git: /data/projects/vr_iris/assets_incoming/attach9c/<src|key>/model.glb + SOURCE.json
#   LOOK=dir → 3 views each
D=$(cd "$(dirname "$0")" && pwd); A=${ATT_ASSETS:-/data/projects/vr_iris/assets_incoming/attach9c}; BL=${BLENDER:-$HOME/.local/bin/blender}
OUTR=${ATT_OUT:-$D/../../props}
J() { python3 -I -c "import json,sys;d=json.load(open(sys.argv[1]))[sys.argv[2]];print(d.get(sys.argv[3], sys.argv[4]))" "$D/attach.json" "$1" "$2" "$3"; }
for k in ${@:-$(python3 -I -c "import json,sys;print(' '.join(k for k in json.load(open(sys.argv[1])) if not k.startswith('_')))" "$D/attach.json")}; do
  id=$(J "$k" id x); src=$(J "$k" src "$k"); o=$OUTR/$id; mkdir -p "$o"; case $src in /*) S=$src;; *) S=$A/$src;; esac
  ( cd /tmp && nice -n 10 "$BL" -b --factory-startup --python-exit-code 1 -P "$D/prep.py" -- "$D/attach.json" "$k" "$S/model.glb" "$o/$id.glb" ${LOOK:+look $LOOK} 2>&1 ) \
    | grep -E '^(LENS|GLASS|EMIT|FIT|PARTS|FRONT|BOUNDS|FACES|MATS|SURFACES|WROTE|BLANK|HEAD|MOUNT|ALIGN|KEEPMATS|SCIFI|CLAMPORG|ALIGNCLAMP)|Error|Traceback|line [0-9]' | sed "s|^|$k |"
done

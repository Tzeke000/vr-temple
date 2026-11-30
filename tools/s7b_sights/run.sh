#!/bin/bash
# run.sh [KIND…] — (s7b-1116, list 7B) prep every downloaded sight into props/<prop id>/<prop id>.glb (+ looks in scratch if LOOK=dir)
D=$(cd "$(dirname "$0")" && pwd); A=${S7B_ASSETS:-/data/projects/vr_iris/assets_in/sf_sights_7b}; BL=${BLENDER:-$HOME/.local/bin/blender}
declare -A ID=([red_dot_generic]=sight_red_dot [holo_exps3]=sight_holo [reflex_romeo3]=sight_reflex_r3 [reflex_mro]=sight_reflex_mro)
for k in ${@:-red_dot_generic holo_exps3 reflex_romeo3 reflex_mro}; do
  o=$D/../../props/${ID[$k]}; mkdir -p "$o"
  "$BL" -b --factory-startup --python-exit-code 1 -P "$D/prep.py" -- "$D/sights.json" "$k" "$A/$k/model.glb" "$o/${ID[$k]}.glb" ${LOOK:+look $LOOK} 2>&1 \
    | grep -E '^(LENS|BOUNDS|FACES|WROTE|BLANKMISS)|Error|Traceback' | sed "s|^|$k |"
done

#!/bin/sh
# THE ARMORY weapons (armory-1108): Sketchfab downloads (CC0 / CC-BY, see props/ASSET_SOURCES.md §ARMORY) → normalised GLBs in
# props/armory/<name>/<name>.glb: junk dropped, joined, turned (blades/hafts: tip +Y; guns: muzzle −Z, up +Y; shield: face +Z),
# scaled to the real size, ORIGIN = THE GRIP (shield: back rim centre), ≤ 15k tris, textures ≤ 1024 px JPEG q88.
# usage: build_armory.sh SRC_DIR (each model in SRC_DIR/<name>/model.glb, fetched by the harness tools/sketchfab/sf_fetch.py NAME UID — untrusted data)
set -e
SRC=${1:-/data/projects/vr_iris/assets_incoming/armory_1108}
HERE=$(cd "$(dirname "$0")" && pwd); OUT=$HERE/../../props/armory
run() { n=$1; shift; mkdir -p "$OUT/$n"
  blender -b --factory-startup --python-exit-code 1 --python "$HERE/normalize.py" -- "$SRC/$n/model.glb" "$OUT/$n/$n.glb" "/tmp/armory_$n.json" "$@" name=$n >/tmp/armory_$n.log 2>&1 \
    && echo "$n $(cat /tmp/armory_$n.json | cut -c1-160)" || { echo "$n FAILED (log /tmp/armory_$n.log)"; return 1; }; }
run sword blade 0.95 tip=-y &
run dagger blade 0.50 tip=-x gripfrac=0.12 &
run axe head 0.85 tip=+x &
run mace head 0.68 &
run shield shield 0.70 &
run pistol gun 0.216 &
run revolver gun 0.33 &
run rifle gun 0.85 &
run smg gun 0.62 &
run shotgun gun 1.00 'drop=^(Cube|Icosphere)$|\.001$' &
run laser_pistol gun 0.27 &
run laser_rifle gun 0.90 &
run railgun gun 1.20 &
run heavy_cannon gun 1.40 &
wait
mkdir -p "$OUT/sonic_cannon"
blender -b --factory-startup --python-exit-code 1 --python "$HERE/sonic_cannon.py" -- "$OUT/sonic_cannon/sonic_cannon.glb" 2>&1 | grep TRIS

#!/bin/bash
# bootprobe.sh OUT.json [desktop|xr] — BOOT + FIRST-VIEW HITCHES (client-1031): the game boots with IRIS_BOOT_PROBE (scripts/
# boot_probe.gd), tours the areas (IRIS_BOOT_TOUR=1) and writes per-phase frame times + pipeline compiles, then quits.
# desktop = the flat renderer under Xvfb :76 on the V100 (same Mobile pipelines); xr = see client/xr_boot.py (Monado sim).
# A fresh user dir every run (no cached settings); the engine's SHADER cache is kept unless CLEAN_CACHE=1 (a first boot
# after an update = CLEAN_CACHE=1). env VR_PROJECT=<worktree>, EXTRA_ENV="K=V ..." passed through.
O=${1:?out.json}; MODE=${2:-desktop}
P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=$HOME/.local/bin/godot
xdpyinfo -display :76 >/dev/null 2>&1 || { Xvfb :76 -screen 0 1600x1200x24 -nolisten tcp </dev/null >/tmp/xvfb76.log 2>&1 & sleep 1; }
X=/tmp/bootprobe_xdg_$$; rm -rf $X; mkdir -p "$X/godot/app_userdata/VR Iris"
[ "$CLEAN_CACHE" = 1 ] && rm -rf "$P/.godot/shader_cache"
cd $P && env DISPLAY=:76 XDG_DATA_HOME=$X IRIS_BOOT_PROBE="$O" IRIS_BOOT_TOUR=${TOUR:-1} IRIS_BOOT_PROBE_QUIT=1 $EXTRA_ENV \
  timeout 200 $G --path . --rendering-driver vulkan --resolution 1440x1600 -- --desktop > "${O%.json}.log" 2>&1
rm -rf $X
python3 - "$O" <<'PY'
import json,sys
d=json.load(open(sys.argv[1])); print("build %d ms (first frame at %d ms after engine start)" % (d["boot_build_ms"], d["first_frame_ms"]))
for k,e in d["phases"].items():
    print("%-18s frames %4d  max %7.1f ms  >50ms %3d  >100ms %3d  compiles %s" % (k, e["frames"], e["max_ms"], e["over_50"], e["over_100"], e["compiles"]))
PY

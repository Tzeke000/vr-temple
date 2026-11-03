#!/bin/bash
# BUILD ORDER on a PLAYER (night-1103 bug pass): a player's world builds across frames under the loading cover
# (client-load-1102), and world._process ran from the first frame — the REFILL pedestal was placed into an empty world before
# the sky/temple. One desktop boot on a private Xvfb (no ports, own user data), --verbose for the "[build]" lines:
#   B1 the pedestal is placed by the build (after the "crystal" step), never before the first step
#   bash client/build_order.sh   (VR_PROJECT=<worktree>)
P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=${GODOT:-$HOME/.local/bin/godot}; D=${BO_DISPLAY:-:86}
T=$(mktemp -d /tmp/iris_build_order.XXXX)
xdpyinfo -display $D >/dev/null 2>&1 || { Xvfb $D -screen 0 1280x720x24 -nolisten tcp </dev/null >/dev/null 2>&1 & XP=$!; sleep 1; }
( cd $P && DISPLAY=$D XDG_DATA_HOME=$T timeout ${BO_SECS:-60} $G --path . --verbose -- --desktop ) </dev/null > $T/log.txt 2>&1
[ -n "$XP" ] && kill $XP 2>/dev/null
line=$(grep -m1 '\[build\] pedestal placed after' $T/log.txt)
steps=$(grep -c '\[build\] step ' $T/log.txt)
after=${line##*after }
if [ -n "$line" ] && [ "$after" != "nothing" ] && [ "$steps" -gt 3 ]; then echo "PASS B1 the pedestal is placed by the build — after '$after' ($steps build steps logged)"
else echo "FAIL B1 the pedestal is placed by the build — '${line:-no pedestal line}' ($steps build steps logged; log $T/log.txt)"; fi

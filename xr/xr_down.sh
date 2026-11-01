#!/bin/bash
# stop the simulated-headset game + Monado (only OUR processes: matched by the harness XDG_DATA_HOME / pidfile)
X=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   # (cities4) this harness copy (a worktree's probe lives here)
for pid in $(pgrep -x godot); do tr '\0' '\n' < /proc/$pid/environ 2>/dev/null | grep -q "^XDG_DATA_HOME=$X/data$" && kill $pid; done
[ -f $X/run/monado.pid ] && kill $(cat $X/run/monado.pid) 2>/dev/null
sleep 0.5; true

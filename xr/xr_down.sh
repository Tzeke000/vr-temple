#!/bin/bash
# stop the simulated-headset game + Monado (only OUR processes: matched by the harness XDG_DATA_HOME / pidfile)
X=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   # (cities4) this harness copy (a worktree's probe lives here)
pids=""
for pid in $(pgrep -x godot); do tr '\0' '\n' < /proc/$pid/environ 2>/dev/null | grep -q "^XDG_DATA_HOME=$X/data$" && pids="$pids $pid"; done
[ -f $X/run/monado.pid ] && pids="$pids $(cat $X/run/monado.pid)"
for pid in $(pgrep -x monado-service); do tr '\0' '\n' < /proc/$pid/environ 2>/dev/null | grep -q "^XDG_RUNTIME_DIR=$X/run$" && pids="$pids $pid"; done
[ -n "$pids" ] && kill $pids 2>/dev/null
# (night-1103) WAIT for them to be gone (≤ 8 s, then -9): a Monado still shutting down kept 127.0.0.1:4242, the next xr_up's
# port check passed on the OLD listener, the harness's controller feed connected to the dying one and every controller stayed
# at its rest pose for the whole suite (integration regress: xr/body T1–T3 "[]", grabs/pokes/cloth slaps never arriving)
for i in $(seq 1 32); do
  alive=""; for pid in $pids; do kill -0 $pid 2>/dev/null && alive="$alive $pid"; done
  [ -z "$alive" ] && break; sleep 0.25
done
[ -n "$alive" ] && kill -9 $alive 2>/dev/null
for i in $(seq 1 20); do ss -ltn | grep -q "127.0.0.1:4242 " || break; sleep 0.25; done
true

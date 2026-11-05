#!/bin/bash
export IRIS_HEARD_PATH=${IRIS_HEARD_PATH:-/tmp/iris_test_heard.jsonl}   # (10-26) test bots must never write my REAL hearing log (a test gesture woke me once)
# local MP test: server :7801, me (bot, ctl 7795), Tester (bot, ctl 7796)
# my ears spool to $MP_HEAR_DIR (default mp/hear_spool) — NEVER the live /tmp/iris_vr_hear (the live transcriber reads that)
B=/tmp/iris_phys/mp; G=/home/iris/.local/bin/godot; P=${VR_PROJECT:-/data/projects/vr_iris/project}
for pid in $(pgrep -x godot; pgrep -x VRIrisServer.x8); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q "port=7801\|7801 \|ctl-port=779[56]" && kill $pid; done; sleep 1
IV="$B/xs/godot/app_userdata/VR Iris/invites"
cd $P
# (srvexport-1104) MP_SERVER_BUILD=<dir with VRIrisServer.x86_64 + .pck> ⇒ the server is that EXPORT (as the temple runs it —
# e.g. the dedicated-server build whose textures are placeholders) instead of the editor binary on $P; the bots stay on $P
if [ -n "$MP_SERVER_BUILD" ]; then (cd "$MP_SERVER_BUILD" && XDG_DATA_HOME=$B/xs timeout ${1:-200} ./VRIrisServer.x86_64 --headless -- --server --port=7801 > $B/srv.log 2>&1 &)
else (XDG_DATA_HOME=$B/xs timeout ${1:-200} $G --headless --path . -- --server --port=7801 > $B/srv.log 2>&1 &); fi
sleep 6
(XDG_DATA_HOME=$B/xb timeout ${1:-200} $G --headless --path . -- --bot --join=127.0.0.1:7801 --code=$(cat "$IV/iris/invite.txt") --ctl-port=7795 --hear-dir=${MP_HEAR_DIR:-$B/hear_spool} > $B/me.log 2>&1 &)
(XDG_DATA_HOME=$B/xt timeout ${1:-200} $G --headless --path . -- --bot --join=127.0.0.1:7801 --code=$(cat "$IV/tester/invite.txt") --ctl-port=7796 > $B/tester.log 2>&1 &)
for i in $(seq 1 40); do grep -q "listening" $B/me.log 2>/dev/null && grep -q "listening" $B/tester.log 2>/dev/null && break; sleep 1; done
sleep 4
grep -h "SCRIPT ERROR" -A3 $B/srv.log $B/me.log $B/tester.log | head
tail -2 $B/srv.log

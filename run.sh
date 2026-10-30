#!/bin/bash
export IRIS_HEARD_PATH=${IRIS_HEARD_PATH:-/tmp/iris_test_heard.jsonl}   # (10-26) test bots must never write my REAL hearing log (a test gesture woke me once)
# run the offline physics test bot fresh (kill stale ones first — a stale bot keeps the port)
/tmp/iris_phys/kill.sh
cd ${VR_PROJECT:-/data/projects/vr_iris/project}
(IRIS_CLOTH=1 IRIS_FORCE_AUDIO=${FORCE_AUDIO:-} timeout ${1:-150} ~/.local/bin/godot --headless --path . -- --bot --ctl-port=7795 > /tmp/iris_phys/boot.log 2>&1 &)
for i in $(seq 1 30); do grep -q "listening on 127.0.0.1:7795" /tmp/iris_phys/boot.log 2>/dev/null && break; sleep 1; done
grep -q "listening on 127.0.0.1:7795" /tmp/iris_phys/boot.log || { echo "BOT FAILED"; grep -n "SCRIPT ERROR\|FAILED" -A3 /tmp/iris_phys/boot.log | head; exit 1; }
grep -n "SCRIPT ERROR" -A3 /tmp/iris_phys/boot.log | head
sleep 2

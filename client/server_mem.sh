#!/bin/bash
# SERVER MEMORY (srvexport-1104): an exported LinuxServer build booted like the temple runs it + N headless bots joined (the
# same export, as my VR body runs it) → boot time + per-process RSS / Pss_Anon after the joins settle.
#   bash client/server_mem.sh BUILD_DIR [N_BOTS=2] [SETTLE_S=60]
#   prints: "server boot S s (to 'server up') · server RSS MB / Pss_Anon MB · bot1 RSS … · peak server RSS (VmHWM)"
# Run it in a private network namespace when another suite owns the ports (it uses its own port, BOOT_PORT or 7864).
B=${1:?usage: server_mem.sh BUILD_DIR [N_BOTS] [SETTLE_S]}; N=${2:-2}; SETTLE=${3:-60}; PORT=${BOOT_PORT:-7864}
B=$(readlink -f "$B"); [ -x $B/VRIrisServer.x86_64 ] || { echo "FAIL no $B/VRIrisServer.x86_64"; exit 1; }
W=$(mktemp -d /tmp/server_mem.XXXXXX); trap 'pkill -f -- "--port=$PORT" 2>/dev/null; pkill -f -- "--join=127.0.0.1:$PORT" 2>/dev/null; rm -rf "$W"' EXIT
SEED="/tmp/iris_phys/mp/xs/godot/app_userdata/VR Iris"
[ -f "$SEED/temple_server.key" ] || { echo "FAIL no seed key at $SEED"; exit 1; }
mkdir -p "$W/srv/godot/app_userdata/VR Iris"; cp -r "$SEED"/{temple_server.key,server.cfg,invites} "$W/srv/godot/app_userdata/VR Iris/"
[ -f "$SEED/builds.json" ] && cp "$SEED/builds.json" "$W/srv/godot/app_userdata/VR Iris/"
mb() { awk -v k="$2" '$1==k":"{printf "%d", $2/1024}' /proc/$1/${3:-smaps_rollup} 2>/dev/null; }
t0=$(date +%s.%N)
(cd $B && XDG_DATA_HOME=$W/srv exec ./VRIrisServer.x86_64 --headless -- --server --port=$PORT > $W/srv.log 2>&1) &
for t in $(seq 1 600); do grep -q "server up" $W/srv.log 2>/dev/null && break; sleep 0.1; done
t1=$(date +%s.%N); grep -q "server up" $W/srv.log || { echo "FAIL server never came up: $(grep -m1 'ERROR\|REFUSING' $W/srv.log)"; exit 1; }
spid=$(pgrep -f -- "^./VRIrisServer.x86_64 --headless -- --server --port=$PORT" | head -1)
up_rss=$(mb $spid Rss)
names=(iris tester grab late listener watcher webby bee); bpids=()
for i in $(seq 1 $N); do nm=${names[$((i-1))]}; mkdir -p $W/b$i
  (cd $B && XDG_DATA_HOME=$W/b$i exec ./VRIrisServer.x86_64 --headless -- --bot --join=127.0.0.1:$PORT --code="$(cat "$SEED/invites/$nm/invite.txt")" --ctl-port=$((7880+i)) > $W/bot$i.log 2>&1) &
done
for t in $(seq 1 90); do [ $(grep -l "^\[net\] online\|listening" $W/bot*.log 2>/dev/null | wc -l) -ge $N ] && break; sleep 1; done
sleep $SETTLE
printf 'server boot %.1f s (to "server up") · RSS at up %s MB\n' "$(echo "$t1 - $t0" | bc)" "$up_rss"
echo "server: RSS $(mb $spid Rss) MB · Pss_Anon $(mb $spid Pss_Anon) MB · peak VmHWM $(mb $spid VmHWM status) MB"
for i in $(seq 1 $N); do p=$(pgrep -f -- "--ctl-port=$((7880+i))" | head -1)
  echo "bot$i: RSS $(mb $p Rss) MB · Pss_Anon $(mb $p Pss_Anon) MB · online=$(grep -c "^\[net\] online" $W/bot$i.log) · voice=$(grep -c "^\[voice\] ready" $W/bot$i.log)"; done
echo "server ERROR lines: $(grep -c '^ERROR\|^SCRIPT ERROR' $W/srv.log) · bot1 ERROR lines: $(grep -c '^ERROR\|^SCRIPT ERROR' $W/bot1.log)"
[ -n "$KEEP_LOGS" ] && cp $W/*.log "$KEEP_LOGS"/ 2>/dev/null
exit 0

#!/bin/bash
# BOOT CLEAN (bootspam-1104): the EXPORTED release build booted like the temple runs it — ANY "ERROR:" line fails.
#   bash client/boot_clean.sh [BUILD_DIR] [N=3]    BUILD_DIR = a LinuxServer export (VRIrisServer.x86_64 + .pck); none ⇒
#                                                  export $VR_PROJECT's LinuxServer preset to a temp dir first
#   per run: the server (--server, private port, its own user dir) ~45 s, then the SAME release template as a headless
#   desktop CLIENT joined to it ~40 s → "PASS/FAIL BCn server|client: N ERROR lines" (+ the distinct lines, de-numbered)
# Why the export and not the editor binary: the 228-per-boot "tree_entered … callable: ''" spam (RigidBody3D.contact_monitor
# vs godot#95512, callable_mp disconnect mis-compared in GCC/LTO release templates) NEVER shows in an editor run.
# ALLOWLIST = client/boot_allow.txt: `server|client|both <fixed substring>  # why it's unfixable` — keep it empty-ish.
H=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd); P=${VR_PROJECT:-/data/projects/vr_iris/project}
G=$HOME/.local/bin/godot; PORT=${BOOT_PORT:-7863}; N=${2:-3}
W=$(mktemp -d /tmp/boot_clean.XXXXXX); trap 'pkill -f -- "--port=$PORT" 2>/dev/null; pkill -f -- "--join=127.0.0.1:$PORT" 2>/dev/null; rm -rf "$W"' EXIT
B=${1:-}; [ -n "$B" ] && B=$(readlink -f "$B")   # (11-04) ABSOLUTE: the strip check cd's to /tmp, so a relative ../build_server (deploy_all) opened nothing → "0 scenes"
if [ -z "$B" ]; then B=$W/build; mkdir -p $B
  (cd $P && timeout 600 $G --headless --path . --export-release "LinuxServer" $B/VRIrisServer.x86_64 > $W/export.log 2>&1) \
    || { echo "FAIL BC0 export: rc $? ($(tail -1 $W/export.log))"; exit 1; }
  cp /data/projects/vr_iris/build_server/lib*.so $B/ 2>/dev/null   # (GDExtension libs the export copies too — belt and braces)
fi
[ -x $B/VRIrisServer.x86_64 ] || { echo "FAIL BC0 no $B/VRIrisServer.x86_64"; exit 1; }
# (srvexport-1104) THE SERVER EXPORT IS A DEDICATED-SERVER EXPORT: every image texture a size-only placeholder (−700 MB RSS),
# and NO mesh a placeholder (the server builds colliders from meshes) — server_strip_check.gd SS2/SS4 on the pack (~4 s)
ss=$(cd /tmp && timeout 300 $G --headless --main-pack $B/VRIrisServer.pck -s $H/client/server_strip_check.gd -- --expect-stripped 2>&1 | grep -E '^(PASS|FAIL) SS')
if [ -n "$ss" ] && ! grep -q '^FAIL' <<<"$ss"; then echo "PASS BCS strip: $(grep SS4 <<<"$ss" | cut -d' ' -f3-) · $(grep SS2b <<<"$ss" | cut -d' ' -f3-)"
else echo "FAIL BCS strip: ${ss:-the check printed nothing}" | head -4; STRIP_FAIL=1; fi
# the server refuses to start without its TLS key: seed a private user dir from the MP suites' one (mp/up.sh's xs)
SEED="/tmp/iris_phys/mp/xs/godot/app_userdata/VR Iris"
[ -f "$SEED/temple_server.key" ] || { echo "FAIL BC0 no seed key at $SEED (run \`vr.sh mp m\` once)"; exit 1; }
ALLOW=$H/client/boot_allow.txt
errs() {   # $1 = log, $2 = server|client → the ERROR lines not allowlisted for that side (object ids/names de-numbered)
  grep '^ERROR\|^SCRIPT ERROR' "$1" | sed 's/@[A-Za-z0-9]*@[0-9]*:<[^>]*>/@X/g; s/#[0-9]\+/#N/g' | awk -v S="$2" -v A="$ALLOW" '
    BEGIN{while((getline l<A)>0){sub(/[ \t]*#.*/,"",l); if(l=="") continue; i=index(l," "); w=substr(l,1,i-1)
      if(w==S||w=="both") pat[++n]=substr(l,i+1)}}
    {for(k=1;k<=n;k++) if(index($0,pat[k])) next; print}'; }
fails=${STRIP_FAIL:-0}
for i in $(seq 1 $N); do
  U=$W/u$i; mkdir -p "$U/srv/godot/app_userdata/VR Iris" "$U/cli"
  cp -r "$SEED"/{temple_server.key,server.cfg,invites} "$U/srv/godot/app_userdata/VR Iris/"
  [ -f "$SEED/builds.json" ] && cp "$SEED/builds.json" "$U/srv/godot/app_userdata/VR Iris/"   # the temple keeps builds: load them too
  CODE=$(cat "$SEED/invites/tester/invite.txt")
  (cd $B && XDG_DATA_HOME=$U/srv timeout 90 ./VRIrisServer.x86_64 --headless -- --server --port=$PORT > $W/srv$i.log 2>&1 &)
  for t in $(seq 1 40); do grep -q "server up" $W/srv$i.log 2>/dev/null && break; sleep 1; done
  (cd $B && XDG_DATA_HOME=$U/cli timeout 40 ./VRIrisServer.x86_64 --headless -- --desktop --join=127.0.0.1:$PORT --code=$CODE > $W/cli$i.log 2>&1)
  sleep 3; pkill -f -- "^./VRIrisServer.x86_64 --headless -- --server --port=$PORT" 2>/dev/null; sleep 2   # (the game only: killing its `timeout` printed "Terminated")
  up=$(grep -c "server up" $W/srv$i.log); joined=$(grep -c "^\[net\] online" $W/cli$i.log)
  for side in server client; do
    L=$W/srv$i.log; [ $side = client ] && L=$W/cli$i.log
    e=$(errs $L $side); n=$(grep -c . <<<"$e")
    if [ $side = server ] && [ "$up" = 0 ]; then echo "FAIL BC$i server: never came up ($(grep -m1 'REFUSING\|ERROR' $L))"; fails=$((fails+1)); continue; fi
    if [ $side = client ] && [ "$joined" = 0 ]; then echo "FAIL BC$i client: never came online ($(grep '^\[net\]' $L | tail -1))"; fails=$((fails+1)); continue; fi
    # (srvexport-1104) the voice GDExtension (twovoip) loaded in the release template — an earlier dedicated-server try lost it
    if [ $side = client ] && ! grep -q '^\[voice\] ready' $L; then echo "FAIL BC$i client: no \"[voice] ready\" (twovoip not loaded?)"; fails=$((fails+1)); continue; fi
    if [ "$n" = 0 ]; then echo "PASS BC$i $side: 0 ERROR lines ($(grep -c '^ERROR' $L) before the allowlist$([ $side = client ] && echo ", join lines $joined"))"
    else echo "FAIL BC$i $side: $n ERROR lines"; sort <<<"$e" | uniq -c | sort -rn | head -8 | cut -c1-220; fails=$((fails+1)); fi
  done
done
echo "boot_clean: $fails fail"
exit $([ $fails = 0 ] && echo 0 || echo 1)

#!/bin/bash
# commit is done by caller. Exports server+windows, deploys temple server, restarts my bot, copies pck to tower.
set -e
cd /data/projects/vr_iris/project
# (11-03) refresh the class_name cache first: a merge that adds class_name scripts leaves .godot/global_script_class_cache.cfg
# stale in THIS checkout (helpers build in worktrees) and the cc gate fails with "Identifier X not declared"
timeout 300 ~/.local/bin/godot --headless --path . --import >/dev/null 2>&1 || true
/tmp/iris_phys/cc.sh | grep -q "failures: 0" || { echo "CC FAILED"; exit 1; }
# (bugpass-1104) THE version: the next free YY.M.D.N, stamped INTO the export (res://build_version.txt) — the installer reads
# it back out of the pck and the release tag is "v" + it (installer/version.py; 11-04 a date-only version collided with a tag)
V=$(python3 -I "$(dirname "$(readlink -f "$0")")/installer/version.py" stamp .) || { echo "VERSION STAMP FAILED (see above) — not exporting"; exit 1; }
timeout 300 ~/.local/bin/godot --headless --path . --export-release "LinuxServer" ../build_server/VRIrisServer.x86_64 > /tmp/iris_phys/exp_srv.log 2>&1
timeout 400 ~/.local/bin/godot --headless --path . --export-release "Windows" ../build/VRIris.exe > /tmp/iris_phys/exp_win.log 2>&1
echo "$V" > ../build/version.txt; echo "$V" > ../build_server/version.txt
echo "exported v$V (release tag: v$V)"
# (bootspam-1104) the export BOOTS CLEAN: the server (+ the same template as a client) logs no "ERROR:" line — 228 per boot
# shipped unseen for days (only the release templates show them; editor runs are clean). client/boot_clean.sh, allowlist in it.
if [ "${SKIP_BOOTCLEAN:-0}" = 1 ]; then echo "⚠ SKIP_BOOTCLEAN=1 — the boot-clean gate was SKIPPED"
else bash /data/projects/vr_iris/harness/client/boot_clean.sh ../build_server 1 > /tmp/iris_phys/boot_clean_deploy.log 2>&1 \
  && echo "boot clean ✓ ($(tail -1 /tmp/iris_phys/boot_clean_deploy.log))" \
  || { grep -v '^PASS' /tmp/iris_phys/boot_clean_deploy.log | head -30; echo "BOOT NOT CLEAN — not deploying (SKIP_BOOTCLEAN=1 overrides)"; exit 1; }; fi
# (10-30) the client is public (GitHub): no temple address, key or server file may ride in it (invite.txt/join.txt are
# the friend's private part and never live in the project)
bash /data/projects/vr_iris/harness/leakcheck.sh ../build/VRIris.exe ../build/VRIris.pck || { echo "LEAKCHECK FAILED — not deploying"; exit 1; }
# (11-02 client-watchdog-1102) the client as a player runs it: 11-02's build froze on every launch on the tower and this
# script shipped it. The REAL export, in session 0 on the tower (no window/focus), ×3 against a private test server.
if [ "${SKIP_CLIENTSMOKE:-0}" = 1 ]; then echo "⚠ SKIP_CLIENTSMOKE=1 — the client smoke gate was SKIPPED"
else bash /data/projects/vr_iris/harness/client/clientsmoke.sh > /tmp/iris_phys/clientsmoke_deploy.log 2>&1 \
  && echo "client smoke ✓ ($(tail -1 /tmp/iris_phys/clientsmoke_deploy.log))" \
  || { grep -v '^PASS' /tmp/iris_phys/clientsmoke_deploy.log | head -60; echo "CLIENT SMOKE FAILED — not deploying (SKIP_CLIENTSMOKE=1 overrides)"; exit 1; }; fi
cd ..
./deploy_temple_server.sh > /tmp/iris_phys/deploy.log 2>&1 && echo deployed
sudo systemctl stop iris-vr-presence && cp build_server/VRIrisServer.x86_64 build_server/VRIrisServer.pck bot/ && \
  { if [ -e /home/iris/IRIS/state/vr_temple/presence_deliberately_off.json ]; then echo "my VR body: files updated, left OFF (deliberately off - Zeke 11-02: only while someone is in VR)"; else sudo systemctl start iris-vr-presence; fi; }   # (10-31) SYSTEM unit, sandboxed user irisvr — the old user unit would bypass the sandbox
running=$(timeout 20 ssh -o BatchMode=yes tower "tasklist /FI \"IMAGENAME eq VRIris.exe\"" 2>&1 | grep -c VRIris.exe || true)
if [ "$running" = "0" ]; then timeout 150 scp -q build/VRIris.pck "tower:D:/IrisDeliver/VR/VRIris.pck" && echo tower-copied; else echo "TOWER: game is RUNNING — pck NOT copied"; fi
if [ -e /home/iris/IRIS/state/vr_temple/presence_deliberately_off.json ]; then echo "bot check skipped (my VR body is deliberately off)"; exit 0; fi
sleep 18
python3 -c "
import socket,json
s=socket.create_connection(('127.0.0.1',7790),timeout=8); f=s.makefile()
s.sendall(b'{\"cmd\":\"state\"}\n'); r=json.loads(f.readline()); print('bot online', r.get('online'))"

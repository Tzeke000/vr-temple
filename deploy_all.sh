#!/bin/bash
# commit is done by caller. Exports server+windows, deploys temple server, restarts my bot, copies pck to tower.
set -e
cd /data/projects/vr_iris/project
/tmp/iris_phys/cc.sh | grep -q "failures: 0" || { echo "CC FAILED"; exit 1; }
timeout 300 ~/.local/bin/godot --headless --path . --export-release "LinuxServer" ../build_server/VRIrisServer.x86_64 > /tmp/iris_phys/exp_srv.log 2>&1
timeout 400 ~/.local/bin/godot --headless --path . --export-release "Windows" ../build/VRIris.exe > /tmp/iris_phys/exp_win.log 2>&1
echo exported
# (10-30) the client is public (GitHub): no temple address, key or server file may ride in it (invite.txt/join.txt are
# the friend's private part and never live in the project)
bash /data/projects/vr_iris/harness/leakcheck.sh ../build/VRIris.exe ../build/VRIris.pck || { echo "LEAKCHECK FAILED — not deploying"; exit 1; }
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

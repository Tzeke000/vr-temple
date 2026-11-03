#!/bin/bash
# vr.sh clienthang [host=tower] [pid] — the DEBUGGER for a frozen client (client-watchdog-1102): a running VRIris.exe on the
# Windows box (the newest, or PID) → a full-memory minidump (dbghelp via dump.ps1: nothing installed, no window, the game
# isn't stopped — dumping only suspends it for a few seconds) → copied here → every thread's native stack with the Godot
# frames named (smoke/hangstacks.py) + its watchdog hang report if one was written. The dump (≈ the game's RAM, can hold
# anything that was on screen/in memory) is deleted on both sides after reading unless CLIENTHANG_KEEP=1.
# CLIENTHANG_EXE = the exe the client runs (default ../build/VRIris.exe — the deployed one; names need the same binary).
set -u
H=$(cd "$(dirname "$0")/.." && pwd); SM=$H/client/smoke
HOST=${1:-tower}; PID=${2:-}; EXE=${CLIENTHANG_EXE:-/data/projects/vr_iris/build/VRIris.exe}
PY=${CLIENTSMOKE_PY:-/data/projects/vr_iris/tools_venv/bin/python}; RPS=/home/iris/IRIS/scripts/server/remote_ps.sh
B=/tmp/iris_phys/clienthang; mkdir -p $B
scp -q "$SM/dump.ps1" "$HOST:iris_smoke_dump.ps1" || { echo "FAIL $HOST unreachable"; exit 1; }
out=$(printf '%s\n' '$p = Get-Process VRIris -EA SilentlyContinue | Sort StartTime | Select -Last 1' \
  "if ('$PID' -ne '') { \$p = Get-Process -Id $PID }" \
  'if (-not $p) { "NONE"; exit 0 }' \
  'New-Item -ItemType Directory D:\iris_smoke -Force | Out-Null' \
  '"PROC {0} session {1} started {2} cpu {3:N1}s path {4}" -f $p.Id, $p.SessionId, $p.StartTime, $p.TotalProcessorTime.TotalSeconds, $p.Path' \
  '$c0 = $p.TotalProcessorTime.TotalSeconds; Start-Sleep 3; $p.Refresh(); "CPU over 3 s: {0:N2}s" -f ($p.TotalProcessorTime.TotalSeconds - $c0)' \
  '& "$env:USERPROFILE\iris_smoke_dump.ps1" $p.Id D:\iris_smoke\clienthang.dmp' \
  '$ud = if ($p.SessionId -eq 0) { $null } else { "$env:APPDATA\Godot\app_userdata\VR Iris" }' \
  'if ($ud) { Get-ChildItem "$ud\hang_reports" -Filter hang_*.txt -EA SilentlyContinue | Sort LastWriteTime | Select -Last 1 | % { "=== HANG REPORT $($_.Name)"; Get-Content $_.FullName | Select -First 50 } }' \
  | bash $RPS "$HOST" - 2>&1 | tr -d '\r')
grep -q '^NONE' <<<"$out" && { echo "no VRIris.exe running on $HOST"; exit 1; }
echo "$out"
grep -q '^dump ok=True' <<<"$out" || { timeout 30 ssh "$HOST" 'del D:\iris_smoke\clienthang.dmp' >/dev/null 2>&1; echo "FAIL the dump didn't complete (did the process exit meanwhile?)"; exit 1; }
scp -q "$HOST:D:/iris_smoke/clienthang.dmp" $B/clienthang.dmp && timeout 30 ssh "$HOST" 'del D:\iris_smoke\clienthang.dmp' >/dev/null 2>&1
[ -s $B/clienthang.dmp ] || { echo "FAIL no dump came back"; exit 1; }
"$PY" -I $SM/hangstacks.py $B/clienthang.dmp "$EXE" | tee $B/clienthang.stacks.txt | head -${CLIENTHANG_LINES:-60}
echo "(all threads: $B/clienthang.stacks.txt; --all for system threads too)"
[ "${CLIENTHANG_KEEP:-0}" = 1 ] || rm -f $B/clienthang.dmp

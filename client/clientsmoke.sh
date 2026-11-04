#!/bin/bash
# CLIENT SMOKE TEST (client-watchdog-1102, Zeke 11-02: "we need a test and debugger for if you were a client so that this
# can't happen again"). 11-02 every launch of the deployed client on the tower froze on its first frame (an engine
# deadlock — research/client_hang_1102.md) and nothing in the deploy noticed. This runs the REAL exported Windows build
# like a player: on the Windows box, in the ssh session (session 0 — no window on anyone's screen, no focus taken; it
# reproduced the tower's hang there), with its own user data + a player-like settings fixture, joining a private test
# server started here (never the temple). Per run: PASS = first frame drawn + online (welcomed by the test server) + no
# hang report + (client-load-1102) the loading screen drawn BEFORE the world build (its log line ahead of "[launch]"). A hang ⇒ the watchdog's report + (CLIENTSMOKE_DUMP=1) the named native stacks of every thread.
#   vr.sh clientsmoke [tower|win101]      (deploy runs it as a gate: SKIP_CLIENTSMOKE=1 skips)
# env: CLIENTSMOKE_BUILD=dir (default ../build), CLIENTSMOKE_RUNS=3 (the hang was a race: 3 runs caught a ~50 % hang
#      ~90 % of the time), CLIENTSMOKE_TIMEOUT=150 s/run, CLIENTSMOKE_PORT=7811, CLIENTSMOKE_DUMP=1,
#      CLIENTSMOKE_ARGS="…" extra engine args (win101 has no GPU: default --rendering-driver opengl3 there)
#      (friends2-1103) CLIENTSMOKE_ARGS="--perfstats --smoke-hold=60" = stay 60 s online printing [perf] every 5 s; the
#      [gpu] (GPU, preset, CPU, threads, RAM) + [perf] lines land under "=== GPU+PERF" in $B/run*.txt
set -u
H=$(cd "$(dirname "$0")/.." && pwd); SM=$H/client/smoke
P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=${GODOT:-/home/iris/.local/bin/godot}
BUILD=${CLIENTSMOKE_BUILD:-/data/projects/vr_iris/build}
HOST=${1:-${CLIENTSMOKE_HOST:-tower}}; RUNS=${CLIENTSMOKE_RUNS:-3}
# (bugpass-1104) win101 renders in SOFTWARE (no GPU): its first start takes minutes (the installer's I3 needs ~2–4), 150 s timed out
LIMIT=${CLIENTSMOKE_TIMEOUT:-$([ "$HOST" = win101 ] && echo 600 || echo 150)}
PORT=${CLIENTSMOKE_PORT:-7811}; DUMP=${CLIENTSMOKE_DUMP:-1}
PY=${CLIENTSMOKE_PY:-/data/projects/vr_iris/tools_venv/bin/python}
RPS=/home/iris/IRIS/scripts/server/remote_ps.sh
B=/tmp/iris_phys/clientsmoke; XS=$B/xs; UD="$XS/godot/app_userdata/VR Iris"
mkdir -p $B
EXTRA=${CLIENTSMOKE_ARGS-}
[ "$HOST" = win101 ] && [ -z "${CLIENTSMOKE_ARGS+x}" ] && EXTRA="--rendering-driver opengl3"
# (bugpass-1104) the smoke folder on the box: win101 has no D: drive (every win101 run died at S0 "copying VRIris.exe")
WSD=${CLIENTSMOKE_DIR:-$([ "$HOST" = win101 ] && echo 'F:\iris_smoke' || echo 'D:\iris_smoke')}; WSF=${WSD//\\//}
fail() { echo "FAIL $*"; exit 1; }
for f in VRIris.exe VRIris.pck; do [ -f "$BUILD/$f" ] || fail "S0 no exported client at $BUILD/$f"; done

# ---- the Windows box: reachable, and nobody playing there (a session-0 copy would share their GPU)
timeout 15 ssh -o BatchMode=yes -o ConnectTimeout=8 "$HOST" "echo ok" >/dev/null 2>&1 || fail "S0 $HOST unreachable over ssh"
playing=$(timeout 20 ssh "$HOST" 'tasklist /FI "IMAGENAME eq VRIris.exe" /FI "SESSION ne 0" /FO CSV /NH' 2>/dev/null | grep -ci '"VRIris.exe"')
[ "$playing" != 0 ] && fail "S0 the game is running on $HOST (someone is playing) — not smoke-testing over them; try later or CLIENTSMOKE_HOST=win101"
echo 'Get-Process VRIris -EA SilentlyContinue | ? { $_.Path -like "'"$WSD"'\*" } | Stop-Process -Force' | bash $RPS "$HOST" - >/dev/null 2>&1

# ---- the private test server, here (its own data dir + port; same project as the build)
for pid in $(pgrep -x godot); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q -- "--port=$PORT" && kill $pid; done
# the server's key must match the cert every client pins (res://net/temple_server.crt) — the MP harness's local server key.
# NEVER --make-cert here: it rewrites that cert in the project (it did once, 11-02 — reverted before any export).
MPKEY="/tmp/iris_phys/mp/xs/godot/app_userdata/VR Iris/temple_server.key"
if [ ! -f "$UD/temple_server.key" ]; then
  [ -f "$MPKEY" ] || fail "S0 no server key for the test server (the MP harness's $MPKEY — run \`vr.sh mp\` once)"
  mkdir -p "$UD"; install -m 600 "$MPKEY" "$UD/temple_server.key"
fi
if [ ! -f "$UD/invites/smoketester/invite.txt" ]; then XDG_DATA_HOME=$XS timeout 90 $G --headless --path $P -- --make-invite=SmokeTester > $B/invite.log 2>&1; fi
CODE=$(cat "$UD/invites/smoketester/invite.txt" 2>/dev/null) ; [ -n "$CODE" ] || fail "S0 couldn't make the test server's invite ($B/invite.log)"
(cd $P && XDG_DATA_HOME=$XS timeout $(( RUNS * (LIMIT + 60) + 120 )) $G --headless --path . -- --server --port=$PORT > $B/srv.log 2>&1 &)
for i in $(seq 1 60); do grep -q "server up on UDP" $B/srv.log 2>/dev/null && break; sleep 1; done
grep -q "server up on UDP" $B/srv.log || fail "S0 the test server didn't start ($B/srv.log)"
TIP=$(ssh -G "$HOST" | awk '/^hostname /{print $2}')
MYIP=$(ip -4 route get "$TIP" 2>/dev/null | grep -oP 'src \K[\d.]+')
[ -n "$MYIP" ] || fail "S0 no route to $HOST"

# ---- the build onto the box (only files that changed), the fixture + the dumper
lsum=$(cd "$BUILD" && md5sum VRIris.exe VRIris.pck *.dll | awk '{print $1" "$2}')
rsum=$(printf '%s\n' "New-Item -ItemType Directory $WSD\\bin -Force | Out-Null" \
  "Get-ChildItem $WSD\\bin -File"'  | % { "{0} {1}" -f (Get-FileHash $_.FullName -Algorithm MD5).Hash.ToLower(), $_.Name }' | bash $RPS "$HOST" - 2>/dev/null | tr -d '\r')
while read -r sum name; do
  grep -qx "$sum $name" <<<"$rsum" || { scp -q "$BUILD/$name" "$HOST:$WSF/bin/$name" || fail "S0 copying $name to $HOST"; echo "  (copied $name)"; }
done <<<"$lsum"
[ "$HOST" = win101 ] && { scp -q "$SM/smoke_run.ps1" "$H/installer/win/run_interactive.ps1" "$HOST:$WSF/" || fail "S0 copying the runner to $HOST"; }
scp -q "$SM/smoke_settings.cfg" "$HOST:$WSF/smoke_settings.cfg" && scp -q "$SM/dump.ps1" "$HOST:iris_smoke_dump.ps1" || fail "S0 copying the fixture to $HOST"
echo "client smoke: $(basename "$BUILD") build on $HOST ($([ "$HOST" = win101 ] && echo "the VM's desktop session" || echo "session 0")), test server $MYIP:$PORT here, $RUNS run(s) ${EXTRA:+[$EXTRA]}"

# ---- the runs
bad=0; w0=$(grep -c "\[net\] welcome" $B/srv.log)
for r in $(seq 1 $RUNS); do
  if [ "$HOST" = win101 ]; then
    # (bugpass-1104) win101 can't open a game window in session 0 (no OpenGL 3.3 there — the client hung before its first log
    # line, 3/3): the run goes to the VM's own DESKTOP session (installer/win/run_interactive.ps1: a one-off interactive task
    # as the logged-on user). win101 only — never the tower, where the desktop session is Zeke's screen.
    out=$(timeout $((LIMIT + 120)) ssh "$HOST" "powershell -NoProfile -ExecutionPolicy Bypass -File $WSD\\run_interactive.ps1 $WSD\\run_out.txt $((LIMIT + 60)) $WSD\\smoke_run.ps1 run$r $WSD\\bin $MYIP:$PORT $CODE $LIMIT $DUMP $EXTRA" 2>&1 | tr -d '\r')
  else
  out=$(bash $RPS "$HOST" "$SM/smoke_run.ps1" run$r "$WSD\\bin" "$MYIP:$PORT" "$CODE" $LIMIT $DUMP $EXTRA 2>&1 | tr -d '\r')
  fi
  printf '%s\n' "$out" > $B/run$r.txt
  js=$(grep -a -m1 '^SMOKE ' <<<"$out" | cut -c7-)
  w1=$(grep -c "\[net\] welcome" $B/srv.log); welcomed=$(( w1 > w0 )); w0=$w1
  line=$("$PY" -I -c '
import json, sys
j = json.loads(sys.argv[1] or "{}"); w = sys.argv[2] == "1"
ok = j.get("verdict") == "OK" and j.get("first_frame_s", -1) >= 0 and j.get("online_s", -1) >= 0 and not j.get("hang_reports") and w \
  and j.get("screen_before_world") is True
print(("PASS" if ok else "FAIL") + " S%s run %s: %s — loading screen %s s (%s), first frame %s s, online %s s, world in %s s, server welcome %s%s%s" % (sys.argv[3], sys.argv[3],
  j.get("verdict", "NO RESULT"), j.get("screen_s"), "before the world" if j.get("screen_before_world") else "NOT before the world",
  j.get("first_frame_s"), j.get("online_s"), j.get("cover_off_s"), "yes" if w else "NO",
  (", a long stall (came back)" if j.get("stall_recovered") else ", watchdog STALL") if j.get("watchdog_stall") else "", ", hang report" if j.get("hang_reports") else ""))' "$js" "$welcomed" "$r" 2>&1)
  echo "$line"
  if [[ "$line" != PASS* ]]; then
    bad=$((bad + 1))
    sed -n '/^=== HANG REPORT/,/^=== LOG TAIL/p' <<<"$out" | grep -av '^args:' | head -45
    sed -n '/^=== LOG TAIL/,$p' <<<"$out" | tail -12
    dmp=$("$PY" -I -c 'import json,sys; print(json.loads(sys.argv[1] or "{}").get("dump",""))' "$js" 2>/dev/null)
    if [ -n "$dmp" ]; then
      echo "  native stacks of the hung client (hangstacks.py):"
      scp -q "$HOST:${dmp//\\//}" $B/hang_run$r.dmp; timeout 30 ssh "$HOST" "del ${dmp}" >/dev/null 2>&1   # (4 GB each)
      if [ -s $B/hang_run$r.dmp ]; then
        "$PY" -I $SM/hangstacks.py $B/hang_run$r.dmp "$BUILD/VRIris.exe" > $B/hang_run$r.stacks.txt 2>&1
        head -40 $B/hang_run$r.stacks.txt | sed 's/^/  /'; echo "  (all: $B/hang_run$r.stacks.txt)"
        [ "${CLIENTSMOKE_KEEP_DUMP:-0}" = 1 ] || rm -f $B/hang_run$r.dmp
      fi
    fi
  fi
done
for pid in $(pgrep -x godot); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q -- "--port=$PORT" && kill $pid; done
echo "client smoke: $((RUNS - bad))/$RUNS runs OK (logs $B/run*.txt, server $B/srv.log)"
[ $bad = 0 ]

#!/bin/bash
# OPT-IN PERFORMANCE REPORTS, END TO END (perf-1104): a private test server (own port + user dir, nothing shared with the
# vr.sh mp suites) + three headless desktop clients joined to it at once, each under its own invite:
#   YES  settings.cfg privacy/perf_reports=true   → ONE report lands in the server's perf_reports.jsonl
#   NO   perf_reports=false (said no)             → nothing sent ("[perf] report NOT sent")
#   NEW  no settings.cfg at all (the default)     → nothing sent
# (headless clients only measure with IRIS_PERF_BOT=1; IRIS_PERF_SAMPLE_S shortens the window). PASS lines:
#   PM1 the consenting client's report is stored, exactly one line, from a desktop client
#   PM2 the stored line has only whitelisted keys (+ day) — none of the forbidden ones, no name/key/IP/path in it
#   PM3 the server saw report RPCs from that client only (one "[perf] report from peer" line)
#   PM4 the client that said no sent nothing      PM5 the fresh install (default) sent nothing
#   PM6 the consenting client sent exactly once (still once at the end of its run)
#   bash client/perfmp.sh          (env VR_PROJECT=<worktree>, PERFMP_PORT=7871)
set -u
H=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd); P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=$HOME/.local/bin/godot
PORT=${PERFMP_PORT:-7871}
W=$(mktemp -d /tmp/perfmp.XXXXXX); trap 'pkill -f -- "--port=$PORT" 2>/dev/null; pkill -f -- "--join=127.0.0.1:$PORT" 2>/dev/null; rm -rf "$W"' EXIT
pass() { echo "PASS $*"; }; fail() { echo "FAIL $*"; }
SEED="/tmp/iris_phys/mp/xs/godot/app_userdata/VR Iris"
[ -f "$SEED/temple_server.key" ] || { fail "PM0 no seed TLS key at $SEED (run \`vr.sh mp m\` once)"; exit 1; }
SU="$W/srv/godot/app_userdata/VR Iris"; mkdir -p "$SU"; install -m 600 "$SEED/temple_server.key" "$SU/"
for who in PerfYes PerfNo PerfNew; do
  (cd $P && XDG_DATA_HOME=$W/srv timeout 90 $G --headless --path . -- --make-invite=$who > $W/inv_$who.log 2>&1)
done
code() { cat "$SU/invites/$(tr A-Z a-z <<<"$1")/invite.txt" 2>/dev/null; }
for who in PerfYes PerfNo PerfNew; do [ -n "$(code $who)" ] || { fail "PM0 no invite for $who ($(tail -1 $W/inv_$who.log))"; exit 1; }; done
(cd $P && XDG_DATA_HOME=$W/srv timeout 240 $G --headless --path . -- --server --port=$PORT > $W/srv.log 2>&1 &)
for i in $(seq 1 60); do grep -q "server up on UDP" $W/srv.log 2>/dev/null && break; sleep 1; done
grep -q "server up on UDP" $W/srv.log || { fail "PM0 test server didn't start ($(tail -2 $W/srv.log | tr '\n' ' '))"; exit 1; }
cfgdir() { echo "$W/$1/godot/app_userdata/VR Iris"; }
mkdir -p "$(cfgdir yes)" "$(cfgdir no)" "$W/new"
printf '[privacy]\n\nperf_reports=true\n' > "$(cfgdir yes)/settings.cfg"
printf '[privacy]\n\nperf_reports=false\n' > "$(cfgdir no)/settings.cfg"
for c in yes:PerfYes no:PerfNo new:PerfNew; do
  (cd $P && XDG_DATA_HOME=$W/${c%%:*} IRIS_PERF_BOT=1 IRIS_PERF_SAMPLE_S=6 timeout 75 $G --headless --path . -- --desktop \
     --join=127.0.0.1:$PORT --code=$(code ${c#*:}) > $W/cli_${c%%:*}.log 2>&1 &)
done
sleep 5
for i in $(seq 1 80); do [ "$(pgrep -fc -- "--join=127.0.0.1:$PORT")" = 0 ] && break; sleep 1; done
J="$SU/perf_reports.jsonl"
n=$(grep -c . "$J" 2>/dev/null || echo 0)
on() { grep -c "^\[net\] online" $W/cli_$1.log; }
echo "online: yes=$(on yes) no=$(on no) new=$(on new); server lines: $(grep -c '\[perf\] report from peer' $W/srv.log)"
[ "$n" = 1 ] && grep -q '"mode":"desktop"' "$J" && grep -q '"fps_avg"' "$J" && pass "PM1 the consenting client's report is stored: 1 line ($(head -c 160 "$J"))" \
  || fail "PM1 jsonl lines=$n: $(head -c 300 "$J" 2>/dev/null) | server: $(grep '\[perf\]' $W/srv.log | tr '\n' ' ')"
python3 -I - "$J" "$P/scripts/perf_report.gd" "$(code PerfYes)" <<'PY' && pass "PM2 only whitelisted keys (+ day), no forbidden key, no name/invite key/IP/path in the stored line" || fail "PM2 (above)"
import json, re, sys
path, gd, key = sys.argv[1], sys.argv[2], sys.argv[3]
block = re.search(r"const KEYS := \{(.*?)\n\}", open(gd).read(), re.S).group(1)       # THE WHITELIST, from the game's own source
keys = set(re.findall(r'"([a-z_0-9]+)": \[', block)) | {"day"}
forbid = {"name", "username", "user", "ip", "address", "host", "port", "path", "serial", "key", "invite", "join_code", "code", "nick"}
try: lines = [l for l in open(path) if l.strip()]
except OSError: print("  no file"); sys.exit(1)
bad = []
for l in lines:
    d = json.loads(l)
    bad += [k for k in d if k not in keys or k in forbid]
    for s in ["PerfYes", "perfyes", key, key.replace("-", ""), "127.0.0.1", "/", "\\"]:
        if s and s in l: bad.append("value has " + ("the invite key" if s.startswith(key[:4]) else repr(s)))
print("  keys:", sorted(json.loads(lines[0]).keys()) if lines else None, "bad:", bad)
sys.exit(1 if bad or not lines or len(keys) < 15 else 0)
PY
[ "$(grep -c '\[perf\] report from peer' $W/srv.log)" = 1 ] && pass "PM3 the server got exactly one report RPC: $(grep '\[perf\] report from peer' $W/srv.log)" \
  || fail "PM3 server perf lines: $(grep '\[perf\]' $W/srv.log | tr '\n' ' ')"
[ "$(on no)" -ge 1 ] && grep -q "\[perf\] report NOT sent" $W/cli_no.log && ! grep -q "\[perf\] report sent" $W/cli_no.log \
  && pass "PM4 the client that said NO: online, sent nothing" || fail "PM4 no: online=$(on no) $(grep '\[perf\]' $W/cli_no.log | tr '\n' ' ')"
[ "$(on new)" -ge 1 ] && grep -q "\[perf\] report NOT sent" $W/cli_new.log && ! grep -q "\[perf\] report sent" $W/cli_new.log \
  && pass "PM5 a fresh install (default = no): online, sent nothing" || fail "PM5 new: online=$(on new) $(grep '\[perf\]' $W/cli_new.log | tr '\n' ' ')"
[ "$(grep -c '\[perf\] report sent' $W/cli_yes.log)" = 1 ] && pass "PM6 the consenting client sent once: $(grep '\[perf\] report sent' $W/cli_yes.log | cut -c1-60)…" \
  || fail "PM6 yes: $(grep '\[perf\]\|^\[net\]' $W/cli_yes.log | tr '\n' ' ' | cut -c1-300)"
mkdir -p $H/run; cp $W/srv.log $H/run/perfmp_srv_last.log; cp $W/cli_yes.log $H/run/perfmp_yes_last.log 2>/dev/null; true

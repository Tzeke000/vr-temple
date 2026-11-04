#!/bin/bash
# FIRST-LAUNCH SETUP, DESKTOP, END TO END (friends-1103): a friend's first start like the installer leaves it — a fresh
# user dir, join.txt-style auto join to a private test server here, IRIS_SETUP=1 (an exported build does it on its own) —
# under Xvfb (no screen, no focus). The wizard is driven through its REAL buttons (IRIS_SETUP_AUTO) and every page is
# saved (IRIS_SETUP_SHOTS). PASS lines:
#   SF1 the wizard opens after the loading cover    SF2 the join WAITS for it (no "[net] online" before it ends)
#   SF3 every page in order, finished               SF4 online after it, and the server shows the picked name
#   SF5 a second start: no wizard, joins at once    SF6 Skip setup on a fresh start: ends + joins
#   SF7 (desktop-1103) every page says the join waits for it ("Finish setup (or Skip setup) to join")
#   vr.sh setupflat            (env VR_PROJECT=<worktree>; stills → /tmp/iris_phys/setupflat/shots/*.png)
set -u
H=$(cd "$(dirname "$0")/.." && pwd)
P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=${GODOT:-/home/iris/.local/bin/godot}
B=/tmp/iris_phys/setupflat; XS=$B/xs; UD="$XS/godot/app_userdata/VR Iris"; PORT=${SETUPFLAT_PORT:-7813}; DSP=:88
mkdir -p $B; rm -rf $B/shots $B/xc
pass() { echo "PASS $*"; }; fail() { echo "FAIL $*"; }
xdpyinfo -display $DSP >/dev/null 2>&1 || { Xvfb $DSP -screen 0 1280x800x24 -nolisten tcp </dev/null >/tmp/xvfb88.log 2>&1 & sleep 1; }
for pid in $(pgrep -x godot); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q -- "--port=$PORT" && kill $pid; done
MPKEY="/tmp/iris_phys/mp/xs/godot/app_userdata/VR Iris/temple_server.key"
[ -f "$UD/temple_server.key" ] || { [ -f "$MPKEY" ] || { fail "SF0 no test server key (run \`vr.sh mp\` once)"; exit 1; }; mkdir -p "$UD"; install -m 600 "$MPKEY" "$UD/temple_server.key"; }
[ -f "$UD/invites/flatfriend/invite.txt" ] || XDG_DATA_HOME=$XS timeout 90 $G --headless --path $P -- --make-invite=FlatFriend > $B/invite.log 2>&1
CODE=$(cat "$UD/invites/flatfriend/invite.txt" 2>/dev/null); [ -n "$CODE" ] || { fail "SF0 no invite ($B/invite.log)"; exit 1; }
(cd $P && XDG_DATA_HOME=$XS timeout 600 $G --headless --path . -- --server --port=$PORT > $B/srv.log 2>&1 &)
for i in $(seq 1 60); do grep -q "server up on UDP" $B/srv.log 2>/dev/null && break; sleep 1; done
grep -q "server up on UDP" $B/srv.log || { fail "SF0 test server didn't start"; exit 1; }

# one client start: $1 tag, $2 IRIS_SETUP_AUTO spec ("" = none), $3 seconds
client() {
  (cd $P && DISPLAY=$DSP XDG_DATA_HOME=$B/xc IRIS_MODE=desktop IRIS_SETUP=1 IRIS_SETUP_AUTO="$2" IRIS_SETUP_SHOTS=${4:-} \
    timeout $3 $G --path . --rendering-driver vulkan --resolution 1280x800 -- --join=127.0.0.1:$PORT --code="$CODE" > $B/$1.log 2>&1)
}
first_line() { grep -n -m1 -F "$2" $B/$1.log | cut -d: -f1; }

# ---- run 1: a fresh friend, the wizard walked through
client run1 "name=Tess Flat;avatar=anna;height=1.81" 180 $B/shots
L=run1
ws=$(first_line $L "[setup] wizard shown"); co=$(first_line $L "[load] cover off"); jw=$(first_line $L "[setup] the join waits")
fin=$(first_line $L "[setup] wizard finished"); on=$(first_line $L "[net] online")
[ -n "$ws" ] && { [ -z "$co" ] || [ "$ws" -gt "$co" ]; } && pass "SF1 the wizard opens (after the loading cover: line $ws > $co)" || fail "SF1 wizard shown=$ws cover off=$co"
[ -n "$jw" ] && [ -n "$fin" ] && { [ -z "$on" ] || [ "$on" -gt "$fin" ]; } && pass "SF2 the join waited for it (online at line $on, finished at $fin)" || fail "SF2 waits=$jw finished=$fin online=$on"
pages=$(grep -o "\[setup\] page [a-z]*" $B/$L.log | awk '{print $3}' | uniq | tr '\n' ' ')
[ "$pages" = "welcome name avatar body comfort controls share done " ] && [ -n "$fin" ] && pass "SF3 every page in order: $pages" || fail "SF3 pages: $pages"
hp=$(grep -o "\[setup\] page [a-z]* (join hint)" $B/$L.log | awk '{print $3}' | uniq | tr '\n' ' ')
[ "$hp" = "$pages" ] && [ -n "$hp" ] && pass "SF7 'Finish setup (or Skip setup) to join' shown on every page: $hp" || fail "SF7 join line on: '$hp' (pages: $pages)"
grep -q 'shown as "Tess Flat"' $B/srv.log && [ -n "$on" ] && pass "SF4 online, the server shows \"Tess Flat\" (identity FlatFriend)" || fail "SF4 online=$on server: $(grep 'welcome' $B/srv.log | tail -1)"
S="$B/xc/godot/app_userdata/VR Iris/settings.cfg"
grep -q '^name="Tess Flat"' "$S" && grep -q '^avatar="anna"' "$S" && grep -q '^height_m=1.81' "$S" && grep -A3 '^\[setup\]' "$S" | grep -q 'done=true' \
  && pass "SF4b saved: name, avatar, height, setup done" || fail "SF4b settings: $(grep -E '^(name|avatar|height_m|done)=' "$S" | tr '\n' ' ')"
# ---- run 2: the same install again — no wizard, joins at once
client run2 "" 120
[ -z "$(first_line run2 '[setup] wizard shown')" ] && [ -n "$(first_line run2 '[net] online')" ] && pass "SF5 second start: no wizard, online" || fail "SF5 second start: $(grep -c 'wizard shown' $B/run2.log) wizard, online=$(first_line run2 '[net] online')"
# ---- run 3: a fresh friend who skips it
rm -rf $B/xc
client run3 "skip" 120
[ -n "$(first_line run3 '[setup] wizard skipped')" ] && [ -n "$(first_line run3 '[net] online')" ] && pass "SF6 Skip setup: ends, joins" || fail "SF6 skipped=$(first_line run3 '[setup] wizard skipped') online=$(first_line run3 '[net] online')"
for pid in $(pgrep -x godot); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q -- "--port=$PORT" && kill $pid; done
echo "setupflat: logs $B/run*.log, server $B/srv.log, stills $B/shots/"

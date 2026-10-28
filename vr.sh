#!/bin/bash
# vr.sh — ONE entry point for the VR temple physics/game work (Iris, 10-24). Everything that took many tool calls today.
#   vr.sh cc                      compile EVERY game script (bots/server never load rig_xr/player_flat — parse errors hide)
#   vr.sh up [secs]               offline test bot on ctl :7795 (cloth on); `vr.sh kill` to stop
#   vr.sh test NAME [NAME..]      run offline suite(s) (harness/NAME.py) on a fresh bot each → PASS/FAIL summary
#                                 (a suite marked "# vr.sh: no-bot" runs its own game process — e.g. bee.py)
#   vr.sh test all                every offline suite (~15 min)
#   vr.sh mp NAME [NAME..]        multiplayer suite(s) (harness/mp/NAME.py): local server :7801 + me :7795 + Tester :7796
#   vr.sh mp all                  every MP suite with a PASS/FAIL line
#   vr.sh regress                 cc + all offline + all MP — run BEFORE any deploy that touched physics/net
#   vr.sh deploy                  cc gate → export LinuxServer+Windows → temple server → my body → tower pck (if game closed)
#   vr.sh probe FILE.gd           run a SceneTree script in a BARE Jolt project (repro engine behaviour away from the game)
#   vr.sh perf [secs]             CPU% of the offline bot over N s (A/B with env, e.g. IRIS_NO_CLOTH=1 vr.sh perf)
#   vr.sh cmd '{"cmd":"state"}'   one control-socket command to the offline bot (any rig_iris.gd command)
#   vr.sh xr [touch_steamvr|touch_plus|index|all]   VR INPUT suite vs a SIMULATED HEADSET (Monado, null compositor,
#                                 scripted Touch/Touch Plus/Index controllers; game renders on the V100) — harness/xr/
#   vr.sh xr ik                   arm/wrist/neck joint sweep (twist + limits) on the real IK, in VR against the sim
#   vr.sh xr web                  SUPERPOWER controls (webs: grab wins, fire/stick/let go, pull→fling table, web balls +
#                                 glue, wall cling; flight: fists) with real Touch input against the sim (~4 min)
#   vr.sh xr touch                MY BODY vs a real VR hand/head (VR client JOINED to a local MP world with my bot): touch onset
#                                 gap, head approach, hand through my cable, pushing my clamp, holding + shaking my hand (~4 min)
#   vr.sh xr body                 MY BODY + AVATARS (10-27, spec §1/§2): tap vs slap on my eye, thruster only on my own power,
#                                 eye lettering/sides/glass, crouch knees+hips, own head shadow, contextual laser, mirror back +
#                                 per-player quality (~3 min; in regress)
#   vr.sh xr mech                 GRAB + MECHANISMS (10-27, spec §3/§6; bug pass 3 real numbers): punch ≠ grab, Moon jump arc/hang
#                                 time/μ·g grip, ice (wet-ice μ 0.08 shuffle, v²/2μg slide, v/μg turn),
#                                 walking friction, seesaw single axis, flag strike + grab, slime look stills (~5 min; in regress)
#   vr.sh test textile            TEXTILES + FLAG (bug pass 4): cloth lab — flat drop / slap settle / fan + breeze / two-corner
#                                 hang per textile (chiffon 26, poplin 104, flag 150, denim 400 g/m²), pole flag stops + pins hold (~4 min)
#   vr.sh test mech               the DOOR: a slam keeps its speed to the jamb stop, hinge friction glide (in test all)
#   vr.sh test water              WATER (10-27, spec §5): beaker fills by immersion (mouth-up floods, mouth-down traps air), weir
#                                 pour rate, stream into another vessel, puddles (film, edge run-off, 10 s idle → shrink), dye
#                                 mixing (Beer–Lambert), toy boat floats/rights/floods, yellow foam ball no springboard (~4 min)
#   vr.sh test stations           STATIONS (10-27, spec §7/§4): scale footprint + lb, 10-can pyramid + ball reset, acrylic dice,
#                                 sword/dagger mass model + hilt grab, HATCHET bite, mic rigid in its clip + docked=off + PA
#                                 self-monitor, precise chess grabs, easel canvas prop, potion in its bulb, lantern weight (~3 min)
#   vr.sh mp stationsmp           the dummy + heavy bag claimed by a nearby hand (no punch lag), the mic carried with its stand
#                                 on every peer (in mp all)
#   vr.sh unit                    GDScript unit suites (harness/unit/*.gd: touch grades, avatar head-shadow + eye point)
#   vr.sh xr hold                 HELD THINGS (bug pass 2): two hands don't overlap; two held cans don't pass through each other
#                                 (Jolt contact pairs); an empty hand stops at a held can (~1.5 min; in regress)
#   vr.sh xr up|down              just bring the sim + game up (probe: harness/xr/run/probe.jsonl) / tear down
#                                 (any xr run that FAILS keeps its log as xr/run/fail_<suite>_<date>.txt)
# Lives in /data/projects/vr_iris/harness; /tmp/iris_phys is a SYMLINK to it (recreated here if a reboot wiped /tmp).
H=/data/projects/vr_iris/harness
export IRIS_HEARD_PATH=${IRIS_HEARD_PATH:-/tmp/iris_test_heard.jsonl}   # (10-26) test bots' gesture matches must never wake the REAL me
P=/data/projects/vr_iris/project
G=$HOME/.local/bin/godot
[ -e /tmp/iris_phys ] || ln -s $H /tmp/iris_phys
[ -e /tmp/iris_vr_music ] || ln -s $H/assets /tmp/iris_vr_music      # test music (kick128.wav, sections.wav) for the DJ/director suites
cd $H

summary() {   # $1 = name, $2 = output → one line + the FAIL lines
  local p f; p=$(grep -c '^PASS' <<<"$2"); f=$(grep -c '^FAIL' <<<"$2")
  if grep -q 'Traceback' <<<"$2"; then echo "✗ $1: CRASHED"; grep -A3 Traceback <<<"$2" | tail -3
  elif [ "$p$f" = "00" ]; then echo "· $1: (no PASS/FAIL lines — informational)"; tail -2 <<<"$2"
  else echo "$([ $f = 0 ] && echo ✓ || echo ✗) $1: $p pass, $f fail"; grep '^FAIL' <<<"$2"; fi
}
mpkill() { for pid in $(pgrep -x godot); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q "7801\|ctl-port=779" && kill $pid; done; true; }

case "$1" in
  cc) bash $H/cc.sh ;;
  parse) (cd $H/../project && timeout 300 ~/.local/bin/godot --headless --path . res://tools/parse_all.tscn 2>&1 | grep -E "PARSE FAIL|parse_all\]|Parse Error") ;;   # every script compiles (10-26: --quit misses unbooted scripts)
  up) bash $H/run.sh ${2:-600} && echo "bot up on :7795" ;;
  kill) bash $H/kill.sh; mpkill; echo killed ;;
  test)
    shift; names="$*"
    [ "$names" = all ] && names="breaktest impact lanes aero inertia joints fields dummy rope push grips cloth physdbg mugs settle rolltest relics training playcorner bee round3a round3b powers webglue irisgun voice_unit pa_range fullbreak embedded pierce bowphys mech water float2 stations textile"
    for n in $names; do
      if ! grep -q "^# vr.sh: no-bot" $H/$n.py; then bash $H/run.sh 300 >/dev/null || { echo "✗ $n: BOT FAILED TO BOOT"; continue; }; fi
      summary $n "$(timeout 300 python3 $H/$n.py 2>&1)"; done; bash $H/kill.sh ;;
  mp)
    shift; names="$*"
    [ "$names" = all ] && names="m breakmp mugmp carry claim bowsync soak relicsmp beemp round3mp hear webmp gluemp gunmp handshake micvad gesteach stationsmp"
    for n in $names; do bash $H/mp/up.sh 400 >/dev/null 2>&1; summary "mp/$n" "$(cd $H/mp && timeout 330 python3 $n.py 2>&1)"; done; mpkill ;;
  regress) "$0" cc | grep "CC "; "$0" test all; "$0" mp all; "$0" unit; "$0" xr body; "$0" xr mech; "$0" xr hold ;;
  unit)
    for f in $H/unit/*.gd; do summary "unit/$(basename $f .gd)" "$(cd $H/../project && timeout 200 $G --headless --path . -s $f 2>&1)"; done ;;
  deploy) bash $H/deploy_all.sh ;;
  probe)
    [ -f "$2" ] || { echo "usage: vr.sh probe file.gd  (extends SceneTree; quit() at the end)"; exit 1; }
    B=/tmp/godot_bare; mkdir -p $B
    printf 'config_version=5\n[physics]\n3d/physics_engine="Jolt Physics"\n[threading]\nworker_pool/max_threads=4\n' > $B/project.godot
    cp "$2" $B/_probe.gd; timeout ${3:-120} $G --headless --path $B -s _probe.gd 2>&1 | grep -v "^Godot Engine\|^$" ;;
  perf)
    bash $H/run.sh $(( ${2:-10} + 60 )) >/dev/null; sleep 8
    pid=$(pgrep -f "ctl-port=7795" | while read p; do [ "$(cat /proc/$p/comm)" = godot ] && echo $p; done | head -1)
    t1=$(awk '{print $14+$15}' /proc/$pid/stat); sleep ${2:-10}; t2=$(awk '{print $14+$15}' /proc/$pid/stat)
    echo "offline bot CPU: $(( (t2 - t1) / ${2:-10} ))% of one core"; bash $H/kill.sh ;;
  cmd) python3 -c "
import socket,json,sys
s=socket.create_connection(('127.0.0.1',7795),timeout=20); f=s.makefile()
s.sendall((sys.argv[1]+'\n').encode()); print(f.readline().strip())" "$2" ;;
  xr)
    case "$2" in
      up) bash $H/xr/xr_up.sh ;;
      down) bash $H/xr/xr_down.sh; echo "xr down" ;;
      ik) summary xr/ik "$(timeout 600 python3 $H/xr/xr_ik.py 2>&1 | tee $H/xr/run/last_ik.txt)" ;;
      web) summary xr/web "$(timeout 1200 python3 $H/xr/xr_web.py 2>&1 | tee $H/xr/run/last_web.txt)" ;;
      touch) summary xr/touch "$(XRTOUCH_STRICT=1 XRTOUCH_TAG=${XRTOUCH_TAG:-run} timeout 900 python3 $H/xr/xr_iris_touch.py 2>&1 | tee $H/xr/run/last_touch.txt)" ;;
      *) if [ -f $H/xr/xr_$2.py ]; then summary xr/$2 "$(timeout 900 python3 $H/xr/xr_$2.py 2>&1 | tee $H/xr/run/last_$2.txt)"; else summary xr/input "$(timeout 1200 python3 $H/xr/xr_input.py ${2:-all} 2>&1 | tee $H/xr/run/last_input.txt)"; fi ;;
    esac
    # (bug pass 2) a failing run's full log is KEPT (the next run overwrites last_*.txt — pass 1's one W16 flake was lost that way)
    lf=$H/xr/run/last_${2:-input}.txt; [ "$2" = "" ] || [ -f $H/xr/xr_$2.py ] || lf=$H/xr/run/last_input.txt
    [ -f "$lf" ] && grep -q '^FAIL' "$lf" && cp "$lf" "$H/xr/run/fail_$(basename $lf .txt | sed 's/^last_//')_$(date +%m%d_%H%M%S).txt" ;;
  *) sed -n '2,21p' "$0" ;;
esac

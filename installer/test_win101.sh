#!/bin/bash
# vr.sh installer test [SETUP.exe] — the friend installer END TO END on win101 (friends-1103), like a friend: never the tower.
# A private test server here (its own data dir + port, the MP harness key — never the temple), an invite for "WinFriend" and
# its .irisinvite bundle (server = this box), then on win101:
#   I1 silent installs that must be REFUSED: empty/short key, 0/O in a key, symbols, no/bad server, bad port, not an invite file
#      (exit 2, nothing installed); a messy-but-right key (lower case, spaces) is accepted and saved normalised
#   I2 install from the bundle: per-user folder, no admin, game files, invite.txt/join.txt = the bundle, user-only invite,
#      desktop shortcut → VRIris.exe, Start menu (game, desktop mode, avatars folder, uninstall), Apps & features entry
#   I3 the FIRST START the way the desktop shortcut starts it (no args — join.txt + invite.txt do it), a brand-new user dir:
#      the setup wizard opens (an exported build: no IRIS_SETUP), the join waits, every page, online, the server shows the
#      picked name for WinFriend
#   I4 the GUI: every page in the VM's desktop session (stills), a wrong key refused with a message, the right key typed messily,
#      Finish starts the game → its first-launch wizard (still)
#   I5 uninstall: files, shortcuts, registry gone
#   I6 (WIN_WG=1) the WireGuard stage with a THROWAWAY tunnel (fresh keys made here, a TEST-NET endpoint): WireGuard installed
#      silently, signer WireGuard LLC, tunnel service running, config readable by SYSTEM/Administrators only, routes only the
#      server's /32; a full-tunnel (0.0.0.0/0) bundle is refused; then the tunnel + WireGuard are removed again
#   I0b (friends2-1103) the tunnel ADDRESS rule in PowerShell (wg_setup.ps1 -AddrOf) = the Python reference (wg_addr.py) — the
#      same vectors as the server's wg_add_pubkey.sh
#   I7 (WIN_WG=1, friends2-1103) a FORMAT-2 bundle (wg-gate's public key + a TEST-NET endpoint — a throwaway, nothing real):
#      the keypair is made ON THE PC, the conf = derived address + the server peer + AllowedIPs the temple only, the desktop code
#      file = the conf's public key, the private key nowhere else; Setup again keeps the key (an approval isn't undone); the
#      game joining through that never-handshaking tunnel says "waiting for Zeke to approve your key"; the GUI's "Send this code
#      to Zeke" page + its Copy button (clipboard = the key)
#   I8 (WIN_WG=1, wgfix-1103) the WireGuard step from a NON-ELEVATED Setup in the desktop session - a UAC-split admin, the
#      way a friend's PC runs it (every other WireGuard case runs elevated: ssh / RunLevel Highest, so the UAC branch was never
#      exercised - Zeke's laptop 11-03: "the administrator step didn't run", no prompt, because runas can't resolve sysnative).
#      ConsentPromptBehaviorAdmin=0 around it (elevate without a click; the old value is restored, also on an abort). Must end
#      with WireGuard + the tunnel running via UAC. WIN_ONLY=uac runs just this case (+ uninstall): e.g. against an old Setup.
#   WIN_ONLY=tail (bugpass-1104) runs just I10 + I5
#   I4e (invitepage-1104) the invite page OFFERS an invite found in the friend's Downloads folder (Setup in a folder without
#      one, nothing installed): "Found winfriend.irisinvite in your Downloads folder - use it?" + Use it (a newer non-invite
#      .irisinvite there is skipped); Use it fills the key + hides the button. WIN_ONLY=dl runs just this case
#   I9 (bugpass-1104) SETUP AGAIN, the way Zeke told friends ("rerun Setup, invite and key stay"): the same Setup run again
#      with NO invite file / key / server — a repair: rc 0, invite.txt + join.txt kept, the friend's tunnel.txt + public key
#      + an avatar of their own survive, no VRIris.exe.old left. I9b the UPGRADE: WIN_OLD_SETUP (an older release's Setup)
#      from the bundle, then this Setup with nothing: the same, + the pck replaced and Apps & features shows this version
#      (= the version inside the build's pck, VRIris-Setup.exe.version). I4d the same in the GUI: Setup again from a folder
#      without the invite → the invite page already holds the key, Next goes on (no "No key" box)
#   I10 (bugpass-1104) a STANDARD user (not an admin) whose profile path has a space, an apostrophe and a non-ASCII letter
#      ("Zoë O'Brien Test", a throwaway local user, deleted after): silent install from the bundle → per-user folder under that
#      path, invite/join, shortcuts, uninstall entry; then uninstall leaves nothing
#   I11 (bugpass-1104) the game RUNNING: Setup again refuses (exit 4) and doesn't touch the pck or leave VRIris.exe.old (it
#      used a Rename test, and Windows renames a running exe); uninstall refuses too (exit 4, nothing half-deleted); closed ⇒
#      Setup again goes through
#   I5 + the desktop "send this code" file and %ProgramData%\VR Iris are gone too; the game's settings stay (as Setup says)
# Stills → /tmp/iris_phys/win_inst/shots (≤150 KB JPEGs).
set -u
H=$(cd "$(dirname "$0")/.." && pwd); I=$H/installer
P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=${GODOT:-/home/iris/.local/bin/godot}
SETUP=${1:-${INSTALLER_OUT:-/data/projects/vr_iris/installer_out}/VRIris-Setup.exe}
HOST=win101; RPS=/home/iris/IRIS/scripts/server/remote_ps.sh; WD='F:\iris_inst'; WDF=F:/iris_inst
B=/tmp/iris_phys/win_inst; XS=$B/xs; UD="$XS/godot/app_userdata/VR Iris"; PORT=${WIN_PORT:-7815}
PY=/data/projects/vr_iris/tools_venv/bin/python
mkdir -p $B $B/shots; rm -f $B/shots/*
pass() { echo "PASS $*"; }; fail() { echo "FAIL $*"; }
[ -f "$SETUP" ] || { fail "I0 no $SETUP (vr.sh installer)"; exit 1; }
timeout 15 ssh -o BatchMode=yes -o ConnectTimeout=8 $HOST "echo ok" >/dev/null 2>&1 || { fail "I0 $HOST unreachable"; exit 1; }

# ---- the test server + the friend's invite + bundle (server = this box)
for pid in $(pgrep -x godot); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q -- "--port=$PORT" && kill $pid; done
MPKEY="/tmp/iris_phys/mp/xs/godot/app_userdata/VR Iris/temple_server.key"
[ -f "$UD/temple_server.key" ] || { mkdir -p "$UD"; install -m 600 "$MPKEY" "$UD/temple_server.key" || { fail "I0 no server key"; exit 1; }; }
[ -f "$UD/invites/winfriend/invite.txt" ] || XDG_DATA_HOME=$XS timeout 90 $G --headless --path $P -- --make-invite=WinFriend > $B/invite.log 2>&1
(cd $P && XDG_DATA_HOME=$XS timeout 1800 $G --headless --path . -- --server --port=$PORT > $B/srv.log 2>&1 &)
for i in $(seq 1 60); do grep -q "server up on UDP" $B/srv.log 2>/dev/null && break; sleep 1; done
grep -q "server up on UDP" $B/srv.log || { fail "I0 test server didn't start"; exit 1; }
TIP=$(ssh -G $HOST | awk '/^hostname /{print $2}'); MYIP=$(ip -4 route get "$TIP" 2>/dev/null | grep -oP 'src \K[\d.]+')
rm -rf $B/bundle; bash $I/make_bundle.sh WinFriend --key-file "$UD/invites/winfriend/invite.txt" --join "$MYIP:$PORT" --out $B/bundle >/dev/null || { fail "I0 bundle"; exit 1; }
printf '; not an invite\n[stuff]\nx=1\n' > $B/bad.irisinvite
head -1 "$UD/invites/winfriend/invite.txt" | tr -d '\r\n ' > $B/goodkey.txt; chmod 600 $B/goodkey.txt

# ---- files onto the VM (Setup.exe only when it changed)
# (cmd: everything after '&' in an "if … cmd" line belongs to the if — so plain mkdirs, errors hidden)
ssh $HOST "mkdir $WD 2>nul & mkdir $WD\\gui 2>nul & mkdir $WD\\b 2>nul & del /q $WD\\*.irisinvite 2>nul & echo ok" >/dev/null
lsum=$(md5sum "$SETUP" | cut -c1-32)
rsum=$(echo "if (Test-Path $WD\\VRIris-Setup.exe) { (Get-FileHash $WD\\VRIris-Setup.exe -Algorithm MD5).Hash.ToLower() }" | bash $RPS $HOST - 2>/dev/null | tr -d '\r')
[ "$lsum" = "$rsum" ] || { scp -q "$SETUP" "$HOST:$WDF/VRIris-Setup.exe" && echo "  (copied Setup.exe)"; ssh $HOST "copy /Y $WD\\VRIris-Setup.exe $WD\\gui\\VRIris-Setup.exe" >/dev/null; }
scp -q $I/win/inst_check.ps1 $I/win/run_interactive.ps1 $I/wg_setup.ps1 "$HOST:$WDF/"
scp -q $B/bundle/winfriend.irisinvite $B/bad.irisinvite "$HOST:$WDF/b/"      # (not next to Setup.exe: the silent cases pick no bundle up)
scp -q $B/bundle/winfriend.irisinvite $B/goodkey.txt $I/win/gui_walk.ps1 $I/win/gui_downloads.ps1 "$HOST:$WDF/gui/"
CHK() { ssh $HOST "powershell -NoProfile -ExecutionPolicy Bypass -File $WD\\inst_check.ps1 $*" 2>&1 | tr -d '\r'; }
# in the VM's DESKTOP session (win101 can't open a game window in session 0 over ssh): $1 = timeout s, then the script + args
DESK() { local lim=$1; shift; timeout $((lim + 60)) ssh $HOST "powershell -NoProfile -ExecutionPolicy Bypass -File $WD\\run_interactive.ps1 $WD\\desk_out.txt $lim $*" 2>&1 | tr -d '\r'; }
js() { grep -a -m1 "^$1 " <<<"$2" | cut -d' ' -f2-; }
echo "installer test: $(basename "$SETUP") ($(du -m "$SETUP" | cut -f1) MB) on $HOST, test server $MYIP:$PORT here"
CHK uninstall >/dev/null                              # (a leftover from a run that died)

# ---- I8 the UAC path (wgfix-1103): a function, so WIN_ONLY=uac can run it alone
UACK='HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
uac_restore() { [ -n "${UAC_OLD:-}" ] && ssh $HOST "reg add $UACK /v ConsentPromptBehaviorAdmin /t REG_DWORD /d $UAC_OLD /f" >/dev/null 2>&1 && echo "  (ConsentPromptBehaviorAdmin restored to $UAC_OLD)"; UAC_OLD=""; }
uac_case() {
  local spub tep o r
  spub=$("$PY" -I $I/win/wg_testconf.py --server-pub); tep=$(echo 192 0 2 1 | tr ' ' .):51820       # (a throwaway: TEST-NET-1)
  rm -rf $B/bundle_u; bash $I/make_bundle.sh WinFriend --key-file "$UD/invites/winfriend/invite.txt" --wg-server "$spub" --wg-endpoint "$tep" --tunnel iristest --out $B/bundle_u >/dev/null || { fail "I8 bundle"; return; }
  scp -q $B/bundle_u/winfriend.irisinvite "$HOST:$WDF/b/u.irisinvite"
  scp -q /data/projects/vr_iris/tools/wireguard/$(awk '{print $2}' $I/wireguard.sha256) "$HOST:$WDF/wireguard-amd64.msi"
  CHK uninstall >/dev/null; CHK wgclean "$WD\\wireguard-amd64.msi" iristest "$WD\\wg_setup.ps1" >/dev/null      # (a PC without WireGuard)
  UAC_OLD=$(ssh $HOST "reg query $UACK /v ConsentPromptBehaviorAdmin" 2>/dev/null | tr -d '\r' | awk '/ConsentPromptBehaviorAdmin/{print strtonum($3)}')
  [ -n "$UAC_OLD" ] || { fail "I8 couldn't read ConsentPromptBehaviorAdmin"; return; }
  trap 'uac_restore; exit 130' INT TERM; trap uac_restore EXIT
  ssh $HOST "reg add $UACK /v ConsentPromptBehaviorAdmin /t REG_DWORD /d 0 /f" >/dev/null
  o=$(DESK 900 "$WD\\inst_check.ps1" uacwg "$WD\\VRIris-Setup.exe" "$WD\\b\\u.irisinvite" iristest); printf '%s\n' "$o" > $B/uacwg.txt
  uac_restore; trap - INT TERM EXIT
  r=$(js UACWG "$o"); echo "$r" > $B/uacwg.json
  "$PY" -I -c '
import json,sys; r=json.loads(sys.argv[1] or "{}"); res=r.get("result") or ""
ok=r.get("elevated_before") is False and r.get("admin_group") and r.get("rc")==0 and res.startswith("OK") and "via UAC" in res and r.get("service")=="Running" and r.get("wireguard") and r.get("code_file")
print(("PASS" if ok else "FAIL")+" I8 a NON-elevated Setup (UAC-split admin, filtered token: elevated %s, in Administrators %s) runs the WireGuard step through UAC: rc %s, WireGuard %s, tunnel %s, code file %s; %s"%(r.get("elevated_before"),r.get("admin_group"),r.get("rc"),r.get("wireguard"),r.get("service"),r.get("code_file"),res.replace("\r","").replace("\n"," | ")))' "$r"
  CHK wgclean "$WD\\wireguard-amd64.msi" iristest "$WD\\wg_setup.ps1" >/dev/null
}
if [ "${WIN_ONLY:-}" = uac ]; then
  uac_case
  o=$(CHK uninstall); r=$(js UNINST "$o"); echo "  (uninstalled: $r)"
  for pid in $(pgrep -x godot); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q -- "--port=$PORT" && kill $pid; done
  exit 0
fi

# ---- I4e the Downloads offer (invitepage-1104): a function, so WIN_ONLY=dl can run it alone; on a PC with nothing installed
dl_case() {
  local gl
  CHK uninstall >/dev/null
  DESK 300 "$WD\\gui\\gui_downloads.ps1" "$WD\\gui" > $B/gui_dl_task.txt
  gl=$(ssh $HOST "type $WD\\gui\\gui_dl.log 2>nul" | tr -d '\r'); printf '%s\n' "$gl" > $B/gui_dl.log
  for f in 3c_downloads_offer 3d_downloads_used; do scp -q "$HOST:$WDF/gui/shots/$f.png" $B/shots/gui_$f.png 2>/dev/null; done
  grep -q "offer names the valid file: True" <<<"$gl" && grep -q "use it button shown: True" <<<"$gl" && grep -q "key box empty before: True" <<<"$gl" \
    && pass "I4e an invite in Downloads is OFFERED: '$(grep -o 'offer label: .*' <<<"$gl" | cut -c15- | head -1)' + Use it (the newer non-invite file skipped)" \
    || fail "I4e Downloads offer: $(grep -E 'offer|use it|key box|FAIL' <<<"$gl" | tr '\n' ' ')"
  grep -q "after use it: label loaded: True, key filled: True, button hidden: True" <<<"$gl" \
    && pass "I4f Use it loads the invite: key filled, 'Invite file loaded: winfriend.irisinvite', button hidden" \
    || fail "I4f Use it: $(grep -o 'after use it.*' <<<"$gl" || echo 'never clicked')"
  grep -q "cleaned: True" <<<"$gl" || fail "I4e the test files are still in the VM's Downloads ($(grep -o 'downloads: .*' <<<"$gl"))"
}
if [ "${WIN_ONLY:-}" = dl ]; then
  dl_case
  for pid in $(pgrep -x godot); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q -- "--port=$PORT" && kill $pid; done
  exit 0
fi

if [ "${WIN_ONLY:-}" != tail ]; then   # (bugpass-1104) WIN_ONLY=tail = just I10 + I5
# ---- I0 the installer's key + server checks (keycheck.nsh) as a tiny NSIS test exe: 23 cases
NS=/data/projects/vr_iris/tools/nsis_pkg/root
(cd $I/test && NSISDIR=$NS/usr/share/nsis $NS/usr/bin/makensis -V1 -DOUT=$B/keycheck_test.exe "-X!addincludedir .." keycheck_test.nsi) \
  && scp -q $B/keycheck_test.exe "$HOST:$WDF/keycheck_test.exe" \
  && kc=$(ssh $HOST "del $WD\\keycheck_out.txt 2>nul & $WD\\keycheck_test.exe /S & ping -n 3 127.0.0.1 >nul & type $WD\\keycheck_out.txt" 2>/dev/null | tr -d '\r')
kp=$(grep -c '^PASS' <<<"${kc:-}"); kf=$(grep -c '^FAIL' <<<"${kc:-}")
[ "$kp" -ge 23 ] && [ "$kf" = 0 ] && pass "I0 the installer's key/server checks: $kp cases (lower case, spaces, quotes, 0/O/1/I, ports…)" || { fail "I0 key/server checks: $kp pass, $kf fail"; grep '^FAIL' <<<"${kc:-}"; }

# ---- I0b the tunnel address rule: PowerShell (what the installer runs) = the Python reference (= the server's rule)
vec=$(python3 -I $I/wg_addr.py --vectors)
o=$(CHK addr "$WD\\wg_setup.ps1" $(awk '{print $1}' <<<"$vec"))
bad=0; n=0
while read -r k a; do n=$((n + 1)); grep -qxF "ADDR $k $a" <<<"$o" || { bad=$((bad + 1)); echo "  want $k → $a, got: $(grep -F "ADDR $k" <<<"$o")"; }; done <<<"$vec"
[ $n -ge 5 ] && [ $bad = 0 ] && pass "I0b the tunnel address from a public key: PowerShell = Python reference on $n vectors (e.g. $(head -1 <<<"$vec" | cut -c1-8)… → $(head -1 <<<"$vec" | awk '{print $2}'))" || fail "I0b address rule: $bad of $n differ"

# ---- I1 refusals
o=$(CHK refuse "$WD\\VRIris-Setup.exe" "$WD\\b\\bad.irisinvite"); r=$(js REFUSE "$o")
"$PY" -I -c '
import json,sys; r=json.loads(sys.argv[1] or "{}")
bad=[k for k,v in r.items() if k not in ("installed anyway","messy but good key","messy key saved as") and v!=2]
print(("PASS" if r and not bad and r.get("installed anyway") is False else "FAIL")+" I1 silent installs with a bad key / server / bundle are refused (exit 2, nothing installed): "+", ".join("%s=%s"%(k,v) for k,v in r.items() if k not in ("messy but good key","messy key saved as")))
print(("PASS" if r.get("messy but good key")==0 and r.get("messy key saved as")=="normalised" else "FAIL")+" I1b a messy but right key (lower case, no dashes) is accepted and saved normalised: rc=%s, %s"%(r.get("messy but good key"),r.get("messy key saved as")))' "$r"

# ---- I2 install from the bundle
o=$(CHK install "$WD\\VRIris-Setup.exe" "$WD\\b\\winfriend.irisinvite"); r=$(js INST "$o"); echo "$r" > $B/inst.json
"$PY" -I -c '
import json,sys; r=json.loads(sys.argv[1] or "{}")
d=r.get("desktop") or {}; dm=r.get("desktop_mode") or {}; sm=r.get("start_menu") or []
ok=r.get("rc")==0 and not r.get("missing") and r.get("dlls",0)>=2 and "\\AppData\\Local\\Programs\\VR Iris" in r.get("dir","")
print(("PASS" if ok else "FAIL")+" I2 installed per-user (no admin) in %.0f s: %s, files %s, %s DLLs"%(r.get("secs",-1),r.get("dir"),"all there" if not r.get("missing") else "MISSING %s"%r.get("missing"),r.get("dlls")))
print(("PASS" if r.get("invite_ok") and r.get("join_ok") else "FAIL")+" I2b invite.txt + join.txt = the bundle (key + server)")
rd=[x for x in (r.get("invite_readers") or []) if not any(k in x for k in ("SYSTEM","Administrators","\\Iris"))]
print(("PASS" if not rd else "FAIL")+" I2c the key file is readable by this user (+ SYSTEM/admins) only: %s"%r.get("invite_readers"))
print(("PASS" if d.get("target","").endswith("\\VR Iris\\VRIris.exe") and d.get("dir","").endswith("\\VR Iris") and not d.get("args") else "FAIL")+" I2d desktop shortcut → %s (in %s)"%(d.get("target"),d.get("dir")))
need={"VR Iris.lnk","VR Iris (desktop mode, no headset).lnk","My avatars folder.lnk","Uninstall VR Iris.lnk"}
print(("PASS" if need<=set(sm) and dm.get("args")=="--desktop" else "FAIL")+" I2e Start menu: %s (desktop mode args %r)"%(sorted(sm),dm.get("args")))
print(("PASS" if r.get("uninstall_entry") and r.get("display")=="VR Iris" and r.get("myavatars") else "FAIL")+" I2f Apps & features entry (%s %s, %s KB) + MyAvatars folder"%(r.get("display"),r.get("version"),r.get("size_kb")))' "$r"

# ---- I3 the first start, as the shortcut starts it
w0=$(grep -c "\[net\] welcome" $B/srv.log)
o=$(DESK 1300 "$WD\\inst_check.ps1" launch 600 "$WD\\friend_appdata" "$WD\\friend_shots" '"name=Win Friend;avatar=jennifer;height=1.66"'); printf '%s\n' "$o" > $B/launch.txt
r=$(js LAUNCH "$o")
pages=$(grep -ao "\[setup\] page [a-z]*" <<<"$o" | awk '{print $3}' | uniq | tr '\n' ' ')
ws=$(grep -an -m1 "\[setup\] wizard shown" <<<"$o" | cut -d: -f1); fin=$(grep -an -m1 "\[setup\] wizard finished" <<<"$o" | cut -d: -f1); on=$(grep -an -m1 "\[net\] online" <<<"$o" | cut -d: -f1)
sc=$(grep -ao '"start_crashes":\[[^]]*\]' <<<"$r"); [ -n "$sc" ] && [ "$sc" != '"start_crashes":[]' ] && echo "  (note: the game died at start and was retried: $sc)"
[ -n "$ws" ] && grep -aq "\[setup\] the join waits" <<<"$o" && pass "I3 first start from the desktop shortcut (no args, exported build): the setup wizard opens, the join waits for it" || fail "I3 wizard shown=$ws; $(grep -a '\[setup\]\|\[net\]' <<<"$o" | head -5 | tr '\n' ' ')"
[ "$pages" = "welcome name avatar body comfort controls share done " ] && [ -n "$fin" ] && pass "I3b every page, finished: $pages" || fail "I3b pages: $pages finished=$fin"
[ -n "$on" ] && [ -n "$fin" ] && [ "$on" -gt "$fin" ] && grep -q 'WinFriend.*shown as "Win Friend"' $B/srv.log && pass "I3c then online via join.txt + invite.txt: the server welcomed WinFriend shown as \"Win Friend\"" \
  || fail "I3c online=$on finished=$fin server: $(grep 'welcome' $B/srv.log | tail -1)"
for f in $(grep -ao '"[0-9]_[a-z]*\.png"' <<<"$r" | tr -d '"'); do scp -q "$HOST:$WDF/friend_shots/$f" $B/shots/win_game_$f 2>/dev/null; done

# ---- I4 the GUI in the VM's desktop session (a one-off scheduled task) — on a clean PC: I2's copy goes first
dl_case
CHK uninstall >/dev/null
DESK 700 "$WD\\gui\\gui_walk.ps1" "$WD\\gui" > $B/gui_task.txt
gl=$(ssh $HOST "type $WD\\gui\\gui.log 2>nul" | tr -d '\r'); printf '%s\n' "$gl" > $B/gui.log
for f in 1_welcome 2_folder 3_invite 4_bad_key 5_invite_typed 6_finish 7_first_launch; do scp -q "$HOST:$WDF/gui/shots/$f.png" $B/shots/gui_$f.png 2>/dev/null; done
n=$(ls $B/shots/gui_*.png 2>/dev/null | wc -l)
grep -q "installed: True, invite: True" <<<"$gl" && pass "I4 GUI install: welcome → folder → invite (filled from the bundle) → install → finish ($n stills)" || fail "I4 GUI: $(tail -4 <<<"$gl" | tr '\n' ' ')"
grep -q "after bad key: a message box: True" <<<"$gl" && [ -f $B/shots/gui_4_bad_key.png ] && pass "I4b a wrong key is refused with a message box" || fail "I4b no bad-key box ($(grep -o 'after bad key.*' <<<"$gl"))"
grep -q "game started by Finish: True" <<<"$gl" && pass "I4c Finish starts the game ($(grep -o 'wizard up after [0-9]* s' <<<"$gl" || echo 'wizard not seen in time'))" || fail "I4c Finish didn't start the game"
grep -q "setup again: invite page went on without a message box: True" <<<"$gl" && grep -q "setup again: installed, invite kept: True" <<<"$gl" \
  && pass "I4d GUI: Setup again from a folder WITHOUT the invite file → the invite page holds the installed key, Next installs, key kept" \
  || fail "I4d GUI Setup again: $(grep -o 'setup again.*' <<<"$gl" | tr '\n' ' ')"
for f in 8_again_invite 8b_again_box 9_again_finish; do scp -q "$HOST:$WDF/gui/shots/$f.png" $B/shots/gui_$f.png 2>/dev/null; done
echo 'Remove-Item "$env:APPDATA\Godot\app_userdata\VR Iris" -Recurse -Force -EA SilentlyContinue' | bash $RPS $HOST - >/dev/null 2>&1   # (the GUI run's player data: the VM had none)

# ---- I9 Setup again / the upgrade (bugpass-1104)
NEWV=$(tr -d '[:space:]' < "$SETUP.version" 2>/dev/null)
reinst() {   # $1 = label, $2 = the OLD Setup (Windows path)
  local o r; CHK uninstall >/dev/null
  o=$(CHK reinstall "$2" "$WD\\VRIris-Setup.exe" "$WD\\b\\winfriend.irisinvite" "${NEWV:-?}"); r=$(js REINST "$o"); echo "$r" > $B/reinst_$1.json
  "$PY" -I -c '
import json,sys; r=json.loads(sys.argv[1] or "{}"); lab=sys.argv[2]; up=lab=="I9b"
kept=[k for k in ("invite_kept","join_kept","tunnel_kept","pub_kept","avatar_kept") if not r.get(k)]
ok=r.get("rc_old")==0 and r.get("rc_new")==0 and not kept and not r.get("old_exe_left") and r.get("desktop")
vok=(r.get("version_new")==r.get("version_want")) if r.get("version_want") not in ("?","",None) else True
if up: ok=ok and r.get("pck_replaced") and vok
print(("PASS" if ok and vok else "FAIL")+" %s %s: rc %s → %s, lost: %s, Apps & features %s → %s (want %s)%s"%(lab,"the UPGRADE (an older release, then this Setup with nothing)" if up else "Setup AGAIN with no invite file / key / server (a repair)",
  r.get("rc_old"),r.get("rc_new"),kept or "nothing",r.get("version_old"),r.get("version_new"),r.get("version_want"),", pck replaced %s"%r.get("pck_replaced") if up else ""))' "$r" "$1"
}
reinst I9 "$WD\\VRIris-Setup.exe"
if [ -n "${WIN_OLD_SETUP:-}" ] && [ -f "$WIN_OLD_SETUP" ]; then
  ssh $HOST "mkdir $WD\\old 2>nul" >/dev/null 2>&1
  ol=$(md5sum "$WIN_OLD_SETUP" | cut -c1-32); orr=$(echo "if (Test-Path $WD\\old\\VRIris-Setup.exe) { (Get-FileHash $WD\\old\\VRIris-Setup.exe -Algorithm MD5).Hash.ToLower() }" | bash $RPS $HOST - 2>/dev/null | tr -d '\r')
  [ "$ol" = "$orr" ] || scp -q "$WIN_OLD_SETUP" "$HOST:$WDF/old/VRIris-Setup.exe"
  reinst I9b "$WD\\old\\VRIris-Setup.exe"
else echo "  (I9b skipped: WIN_OLD_SETUP=<an older release's VRIris-Setup.exe> runs the upgrade case)"; fi

fi
# ---- I10 a standard user with an unusual profile path (bugpass-1104)
CHK uninstall >/dev/null
UNAME=$(python3 -I -c "print('.'.join(str(ord(c)) for c in 'Zo\u00eb O\'Brien Test'))")
o=$(timeout 1500 ssh $HOST "powershell -NoProfile -ExecutionPolicy Bypass -File $WD\\inst_check.ps1 asuser $UNAME $WD\\VRIris-Setup.exe $WD\\b\\winfriend.irisinvite" 2>&1 | tr -d '\r'); r=$(js ASUSER "$o"); echo "$r" > $B/asuser.json
"$PY" -I -c '
import json,sys; r=json.loads(sys.argv[1] or "{}"); w=r.get("whoami") or {}; i=r.get("install") or {}; u=r.get("uninstall") or {}
if not isinstance(w,dict): w={}
if not isinstance(i,dict): i={}
if not isinstance(u,dict): u={}
la=w.get("localappdata","")
print(("PASS" if w and not w.get("admin") and not w.get("in_admins") and w.get("space") and w.get("apostrophe") and w.get("nonascii") and w.get("profile_is_name") else "FAIL")+" I10 a STANDARD user (admin %s, in Administrators %s), profile = its name with a space %s + apostrophe %s + non-ASCII %s (as Windows reports it — Windows may add .PC / .000 to a reused name; the console mangles it here: %s), throwaway profiles left after: %s"%(w.get("admin"),w.get("in_admins"),w.get("space"),w.get("apostrophe"),w.get("nonascii"),la.encode("ascii","backslashreplace").decode(),r.get("profiles_left")))
ok=i.get("rc")==0 and not i.get("missing") and i.get("invite_ok") and i.get("join_ok") and (i.get("desktop") or {}).get("target","").startswith(la) and i.get("uninstall_entry") and len(i.get("start_menu") or [])>=4
print(("PASS" if ok else "FAIL")+" I10b … installs silently with no admin into %s: rc %s, invite %s, join %s, shortcuts %s, Apps entry %s"%((i.get("dir") or "").encode("ascii","backslashreplace").decode(),i.get("rc"),i.get("invite_ok"),i.get("join_ok"),len(i.get("start_menu") or []),i.get("uninstall_entry")))
left=[k for k in ("folder_left","desktop_left","start_menu_left","reg_left","reg2_left") if u.get(k)]
print(("PASS" if u.get("rc")==0 and not left else "FAIL")+" I10c … and uninstalls leaving nothing (left: %s)"%(left or "nothing"))' "$r"

if [ "${WIN_ONLY:-}" != tail ]; then
# ---- I11 the game running (bugpass-1104)
CHK uninstall >/dev/null
o=$(CHK running "$WD\\VRIris-Setup.exe" "$WD\\b\\winfriend.irisinvite"); r=$(js RUNNING "$o"); echo "$r" > $B/running.json
"$PY" -I -c '
import json,sys; r=json.loads(sys.argv[1] or "{}"); a=r.get("after_uninstall") or {}
print(("PASS" if r.get("game_up") and r.get("rc_setup_running")==4 and not r.get("pck_touched") and not r.get("old_exe_left") else "FAIL")+" I11 Setup while the game runs: exit %s (want 4), pck touched %s, VRIris.exe.old left %s (game up %s)"%(r.get("rc_setup_running"),r.get("pck_touched"),r.get("old_exe_left"),r.get("game_up")))
print(("PASS" if r.get("rc_uninstall_running")==4 and all(a.values()) and r.get("game_survived") else "FAIL")+" I11b uninstall while it runs: exit %s (want 4), everything still there %s, game survived %s"%(r.get("rc_uninstall_running"),a,r.get("game_survived")))
print(("PASS" if r.get("rc_setup_closed")==0 and not r.get("old_exe_after") else "FAIL")+" I11c closed ⇒ Setup again goes through: exit %s"%r.get("rc_setup_closed"))' "$r"

# ---- I6 WireGuard (opt-in: installs WireGuard on the VM, removes it after)
if [ "${WIN_WG:-0}" = 1 ]; then
  "$PY" -I $I/win/wg_testconf.py $B/wg_ok.conf $B/wg_full.conf
  bash $I/make_bundle.sh WinFriend --key-file "$UD/invites/winfriend/invite.txt" --join "$MYIP:$PORT" --wg $B/wg_ok.conf --tunnel iristest --out $B/bundle_wg >/dev/null || fail "I6 bundle"
  # a full-tunnel bundle: make_bundle refuses it, so build that one by hand (the installer must refuse it too)
  { sed -n '1,/^join=/p' $B/bundle/winfriend.irisinvite; echo "[wireguard]"; echo "tunnel=iristest"; echo "conf=$(base64 -w0 $B/wg_full.conf)"; } > $B/full.irisinvite
  scp -q $B/bundle_wg/winfriend.irisinvite "$HOST:$WDF/b/wg.irisinvite"; scp -q $B/full.irisinvite "$HOST:$WDF/b/full.irisinvite"
  scp -q /data/projects/vr_iris/tools/wireguard/$(awk '{print $2}' $I/wireguard.sha256) "$HOST:$WDF/wireguard-amd64.msi"     # (for the clean-up's msiexec /x)
  o=$(CHK wg "$WD\\VRIris-Setup.exe" "$WD\\b\\full.irisinvite" iristest); r=$(js WG "$o")
  "$PY" -I -c 'import json,sys; r=json.loads(sys.argv[1] or "{}"); print(("PASS" if r.get("rc")==3 and r.get("service")=="none" and not r.get("wireguard") else "FAIL")+" I6a a full-tunnel bundle (AllowedIPs 0.0.0.0/0) is refused before anything is installed: rc %s, WireGuard installed %s"%(r.get("rc"),r.get("wireguard")))' "$r"
  o=$(CHK wg "$WD\\VRIris-Setup.exe" "$WD\\b\\wg.irisinvite" iristest); r=$(js WG "$o"); echo "$r" > $B/wg.json
  "$PY" -I -c '
import json,sys; r=json.loads(sys.argv[1] or "{}")
print(("PASS" if r.get("rc")==0 and r.get("wireguard") and r.get("sig")=="Valid" and "WireGuard LLC" in r.get("signer","") else "FAIL")+" I6 WireGuard installed silently (signer %r, %s)"%(r.get("signer"),r.get("sig")))
print(("PASS" if r.get("service")=="Running" and r.get("reg_tunnel")=="iristest" else "FAIL")+" I6b the tunnel service is running (%s; installer said: %s)"%(r.get("service"),(r.get("result") or "").strip()))
rd=[x for x in (r.get("conf_readers") or []) if "SYSTEM" not in x and "Administrators" not in x]
print(("PASS" if r.get("conf_readers") and not rd else "FAIL")+" I6c the tunnel config (private key) is readable by SYSTEM + Administrators only: %s"%r.get("conf_readers"))
rt=[x for x in (r.get("routes") or []) if not x.startswith("10.") and not x.startswith("ff") and not x.startswith("fe80") and x not in ("224.0.0.0/4","255.255.255.255/32")]
print(("PASS" if not rt else "FAIL")+" I6d it routes only the private server address, not the internet: %s"%r.get("routes"))' "$r"
  # ---- I7 the format-2 bundle: keys made on the PC (friends2-1103)
  SPUB=$("$PY" -I $I/win/wg_testconf.py --server-pub)
  TEP=$(echo 192 0 2 1 | tr ' ' .):51820                       # TEST-NET-1 (RFC 5737): never routed, built here
  CHK uninstall >/dev/null
  ssh $HOST "powershell -NoProfile -ExecutionPolicy Bypass -File $WD\\wg_setup.ps1 -Remove -Tunnel iristest" >/dev/null 2>&1   # (I6's tunnel + its conf: a fresh PC for the key)
  bash $I/make_bundle.sh WinFriend --key-file "$UD/invites/winfriend/invite.txt" --wg-server "$SPUB" --wg-endpoint "$TEP" --tunnel iristest --out $B/bundle_k >/dev/null || fail "I7 bundle"
  grep -q '^format=2' $B/bundle_k/winfriend.irisinvite && grep -q '^join=10\.66\.0\.1:7777$' $B/bundle_k/winfriend.irisinvite && ! grep -qi 'privatekey\|^conf=' $B/bundle_k/winfriend.irisinvite \
    && pass "I7a format-2 bundle: wg-gate's public key + endpoint, join = the temple inside the tunnel, NO private key in it" || fail "I7a bundle: $(grep -v '^key=' $B/bundle_k/winfriend.irisinvite | tr '\n' ' ')"
  scp -q $B/bundle_k/winfriend.irisinvite "$HOST:$WDF/b/k.irisinvite"
  o=$(CHK wgkey "$WD\\VRIris-Setup.exe" "$WD\\b\\k.irisinvite" iristest); r=$(js WGKEY "$o"); echo "$r" > $B/wgkey.json
  "$PY" -I -c '
import json,sys; r=json.loads(sys.argv[1] or "{}")
print(("PASS" if r.get("rc")==0 and r.get("service")=="Running" and r.get("has_private") and "new key made on this PC" in r.get("result","") else "FAIL")+" I7 the keypair is made ON THE PC, tunnel service running (%s; %s)"%(r.get("service"),r.get("result")))
print(("PASS" if r.get("address_ok") and r.get("peer_ok") and r.get("endpoint_ok") and r.get("allowed")=="10.66.0.1/32" and r.get("keepalive") else "FAIL")+" I7b the conf: Address = derived from its public key (%s), Peer = the bundle'"'"'s server key + endpoint, AllowedIPs %s, keepalive 25"%(r.get("address"),r.get("allowed")))
print(("PASS" if r.get("pub_matches_desktop") and r.get("pub_matches_tools") and r.get("pub_in_tunnel_txt") else "FAIL")+" I7c the code on the desktop (+ tools\\my_public_key.txt, tunnel.txt) = the conf'"'"'s public key (%s…)"%r.get("pub_head"))
rd=[x for x in (r.get("conf_readers") or []) if "SYSTEM" not in x and "Administrators" not in x]
print(("PASS" if not r.get("leaks") and r.get("conf_readers") and not rd else "FAIL")+" I7d the private key is only in the conf, readable by SYSTEM + Administrators (leaks: %s; readers %s)"%(r.get("leaks") or "none",r.get("conf_readers")))' "$r"
  head1=$("$PY" -I -c 'import json,sys; print(json.loads(sys.argv[1] or "{}").get("pub_head",""))' "$r")
  o=$(CHK wgkey "$WD\\VRIris-Setup.exe" "$WD\\b\\k.irisinvite" iristest); r=$(js WGKEY "$o")
  "$PY" -I -c '
import json,sys; r=json.loads(sys.argv[1] or "{}")
print(("PASS" if r.get("rc")==0 and r.get("pub_head")==sys.argv[2] and "your key kept" in r.get("result","") and r.get("service")=="Running" else "FAIL")+" I7e Setup run again keeps the same key (%s… = %s…; %s) — an approval is not undone"%(r.get("pub_head"),sys.argv[2],r.get("result")))' "$r" "$head1"
  o=$(DESK 700 "$WD\\inst_check.ps1" waitkey 480 "$WD\\friend_appdata"); printf '%s\n' "$o" > $B/waitkey.txt; r=$(js WAITKEY "$o")
  "$PY" -I -c '
import json,sys; r=json.loads(sys.argv[1] or "{}")
sc=r.get("start_crashes") or []
print(("PASS" if r.get("waiting") and r.get("through_tunnel") and not r.get("online") else "FAIL")+" I7f the game, joining through the not-yet-approved tunnel, says \"waiting for Zeke to approve your key\" (after %s s%s)"%(r.get("secs"),", retried a start crash" if sc else ""))' "$r"
  grep -a "waiting for Zeke" $B/waitkey.txt | head -1 | sed 's/^/  /'
  # the GUI: the "Send this code to Zeke" page + Copy (elevated desktop task: the WireGuard step without a UAC click)
  CHK uninstall >/dev/null
  ssh $HOST "mkdir $WD\\guiwg 2>nul & copy /Y $WD\\VRIris-Setup.exe $WD\\guiwg\\VRIris-Setup.exe >nul & copy /Y $WD\\b\\k.irisinvite $WD\\guiwg\\k.irisinvite >nul" >/dev/null 2>&1
  scp -q $I/win/gui_walk_wg.ps1 "$HOST:$WDF/guiwg/"
  DESK 900 "!$WD\\guiwg\\gui_walk_wg.ps1" "$WD\\guiwg" > $B/guiwg_task.txt
  gl=$(ssh $HOST "type $WD\\guiwg\\gui_wg.log 2>nul" | tr -d '\r'); printf '%s\n' "$gl" > $B/gui_wg.log
  for f in 1_invite_wg 2_private_network 3_send_code 4_copied 5_finish; do scp -q "$HOST:$WDF/guiwg/shots_wg/$f.png" $B/shots/guiwg_$f.png 2>/dev/null; done
  grep -q "clipboard = the public key: True" <<<"$gl" && [ -f $B/shots/guiwg_3_send_code.png ] && pass "I7g GUI: private-network page → install → \"Send this code to Zeke\" page; Copy puts exactly the public key on the clipboard" \
    || fail "I7g GUI code page: $(grep -a 'wg step\|copy button\|clipboard\|FAIL' <<<"$gl" | tr '\n' ' ')"
  ssh $HOST "rmdir /s /q $WD\\guiwg 2>nul" >/dev/null 2>&1
  uac_case                                              # I8 (it leaves the game installed + WireGuard removed)
  o=$(CHK wgclean "$WD\\wireguard-amd64.msi" iristest); r=$(js WGCLEAN "$o")
  "$PY" -I -c 'import json,sys; r=json.loads(sys.argv[1] or "{}"); print(("PASS" if not r.get("service_left") and not r.get("wireguard_left") else "FAIL")+" I6e tunnel + WireGuard removed again (%s)"%r)' "$r"
fi

fi
# ---- I5 uninstall (a fresh copy from the bundle)
CHK uninstall >/dev/null; CHK install "$WD\\VRIris-Setup.exe" "$WD\\b\\winfriend.irisinvite" >/dev/null
o=$(CHK uninstall); r=$(js UNINST "$o")
"$PY" -I -c 'import json,sys; r=json.loads(sys.argv[1] or "{}"); left=[k for k in ("folder_left","desktop_left","start_menu_left","reg_left","reg2_left","code_file_left","programdata_left") if r.get(k)]
print(("PASS" if r.get("rc")==0 and not left else "FAIL")+" I5 uninstall: game, invite, shortcuts, registry, code file gone (left: %s %s)"%(left or "nothing", r.get("files_left") or ""))' "$r"
ssh $HOST "rmdir /s /q $WD\\friend_appdata $WD\\friend_shots $WD\\b 2>nul & del $WD\\*.irisinvite $WD\\gui\\*.irisinvite $WD\\gui\\goodkey.txt 2>nul" >/dev/null 2>&1

# stills: ≤ 900 px, JPEG ≤ 150 KB
for f in $B/shots/*.png; do [ -f "$f" ] || continue
  python3 -I -c '
import sys; from PIL import Image
im=Image.open(sys.argv[1]).convert("RGB"); im.thumbnail((900,900)); q=85
while True:
    im.save(sys.argv[2],quality=q)
    import os
    if os.path.getsize(sys.argv[2])<=150*1024 or q<=40: break
    q-=10' "$f" "${f%.png}.jpg" && rm -f "$f"; done
for pid in $(pgrep -x godot); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q -- "--port=$PORT" && kill $pid; done
echo "installer test: stills $B/shots/, logs $B/{launch.txt,gui.log,srv.log}"

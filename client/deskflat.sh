#!/bin/bash
# DESKTOP CONTROLS, END TO END, WITH THE REAL MOUSE + KEYBOARD (desktop-1103, Zeke's first friend-style run 11-03: WASD
# walked but the mouse never turned him, on the touchpad or after clicking in/out; the menu was tiny on his 1080p laptop;
# Esc didn't open it). The game runs like a fresh friend's install under Xvfb (no screen, no focus taken from anyone) and
# is driven ONLY through X input (xdotool → XTEST: the same events a mouse/touchpad/keyboard makes), never by calling the
# game. IRIS_FLAT_TRACE=1 makes player_flat.gd print what it sees ([flat] yaw/pitch/mouse mode/menu rect…, [flat-ui] where
# the menu's controls are on screen so they can be clicked). PASS lines:
#   D1 after the setup wizard (fresh install): the mouse is CAPTURED, the menu shut       D2 mouse motion → the view turns
#      (yaw by the expected 0.0024 rad/px × sens, pitch too)                              D3 every motion event reaches the game
#   D4 Esc opens the menu (mouse freed) · Esc closes it (captured, turning again)        D5 Tab still does both
#   D6 arrow keys turn smoothly (→ held 1 s ≈ 120°/s) + ↑ looks up                     D7 the menu at 1366×768: 66–96 % of
#      the window's height, inside it (was 480 px = 62 %)                                D8 the REAL menu, clicked: Graphics ▸
#      Window mode ▸ Borderless / Exclusive / Windowed — each applied live, saved          D9 F frees the mouse, a click catches it
#   D10 focus lost while W is held: no walking on, the game says it released          D11 2nd start: the window mode is
#      remembered (borderless)                                                          D12 menu at 1920×1080 (66–96 %, the old
#      one was 44 %), the key line's font scaled                                        D13 snap turning: ← once = +45°
#   D14 push-to-talk (V) held through that alt-tab is released                              D15 back to Windowed from the menu:
#      applied + saved, the menu still fits
#   D16 (bugpass-1104) the window resized live (menu open) 3×: the menu re-fits every time, the mouse turns after
#   D17 (bugpass-1104) the log's first lines name the build ("[version] VR Iris v26.11.4.3" / "(dev build)")
# (no window manager on Xvfb ⇒ a fullscreen mode doesn't RESIZE the window here: D8/D11 judge the mode the engine is put in)
#   vr.sh deskflat     (env VR_PROJECT=<worktree>; logs /tmp/iris_phys/deskflat/)
set -u
H=$(cd "$(dirname "$0")/.." && pwd)
P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=${GODOT:-/home/iris/.local/bin/godot}
B=/tmp/iris_phys/deskflat; DSP=${DESKFLAT_DISPLAY:-:87}
mkdir -p $B; rm -rf $B/xc $B/*.log
pass() { echo "PASS $*"; }; fail() { echo "FAIL $*"; }
xdpyinfo -display $DSP >/dev/null 2>&1 || { Xvfb $DSP -screen 0 1920x1080x24 -nolisten tcp </dev/null >/tmp/xvfb${DSP#:}.log 2>&1 & sleep 1; }
export DISPLAY=$DSP
GPID=""
start() {   # $1 tag, $2 resolution, $3 IRIS_SETUP_AUTO ("" = none)
  LOG=$B/$1.log
  (cd $P && XDG_DATA_HOME=$B/xc IRIS_MODE=desktop IRIS_SETUP=$([ -n "$3" ] && echo 1 || echo 0) IRIS_SETUP_AUTO="$3" IRIS_FLAT_TRACE=1 \
    exec timeout 300 $G --path . --rendering-driver vulkan --resolution $2 > $LOG 2>&1) &
  GPID=$!
}
stop() { [ -n "$GPID" ] && { pkill -P $GPID 2>/dev/null; kill $GPID 2>/dev/null; wait $GPID 2>/dev/null; }; GPID=""; }
trap stop EXIT
waitfor() { local i; for i in $(seq 1 ${2:-150}); do grep -q -- "$1" $LOG 2>/dev/null && return 0; sleep 1; done; return 1; }
tick() { local n; n=$(grep -c '^\[flat\] ' $LOG); local i; for i in $(seq 1 40); do [ $(grep -c '^\[flat\] ' $LOG) -ge $((n + ${1:-2})) ] && return; sleep 0.1; done; }
v() { grep '^\[flat\] ' $LOG | tail -1 | grep -o " $1=[^ ]*" | head -1 | cut -d= -f2; }
ui() { grep '^\[flat-ui\] ' $LOG | tail -1 | cut -c11-; }
win() { xdotool search --name "VR Iris" 2>/dev/null | head -1; }
# window-relative point → a real click there (the window's own position on the Xvfb screen added)
click_at() { local W=$(win); eval $(xdotool getwindowgeometry --shell $W); xdotool mousemove $((X + $1)) $((Y + $2)); sleep 0.15; xdotool click 1; sleep 0.5; }
# click a control the menu reported: $1 = name (dd_graphics_window_mode, dd_graphics_window_mode/item1, Close); or tab:NAME
click_ui() {
  local xy; tick 2
  xy=$(ui | python3 -c "
import json,sys; d=json.load(sys.stdin); k=sys.argv[1]
if k.startswith('tab:'):
    t=[t for t in d['tabs'] if t[0]==k[4:]]; print('%d %d'%(t[0][1],t[0][2]) if t else '')
else:
    c=d['ctl'].get(k); print('%d %d'%(c[0],c[1]) if c else '')" "$1")
  [ -n "$xy" ] || { echo "  (no $1 on screen)"; return 1; }
  click_at $xy
}
# another app takes the keyboard (alt-tab): an xmessage window, focused for real (checked) — prints its pid
# (no window manager: the X server's focus is PointerRoot until a window is focused explicitly — the game is, at start)
steal_focus() {
  xmessage -geometry 200x60+0+0 "another app" >/dev/null 2>&1 & local pid=$! xw="" i
  for i in $(seq 1 30); do xw=$(xdotool search --class xmessage 2>/dev/null | tail -1); [ -n "$xw" ] && break; sleep 0.1; done
  for i in $(seq 1 10); do xdotool windowfocus --sync $xw 2>/dev/null; [ "$(xdotool getwindowfocus 2>/dev/null)" = "$xw" ] && break; sleep 0.1; done
  echo $pid
}
near() { python3 -c "import sys; a,b,t=map(float,sys.argv[1:]); sys.exit(0 if abs(a-b)<=t else 1)" "$@"; }
fx() { python3 -c "print(eval(' '.join(__import__('sys').argv[1:])))" "$@"; }
rect_ok() {  # $1 menu_rect x,y,w,h  $2 vp WxH → "ok frac" if inside the window and 66–96 % of its height
  python3 -c "
import sys; x,y,w,h=map(int,sys.argv[1].split(',')); W,H=map(int,sys.argv[2].split('x')); f=h/H
print(('ok' if x>=0 and y>=0 and x+w<=W and y+h<=H and 0.66<=f<=0.96 else 'bad')+' %.2f'%f)" "$1" "$2"; }
S="$B/xc/godot/app_userdata/VR Iris/settings.cfg"

# ================= run 1: a fresh friend at 1366×768 — the wizard, then the controls =================
start run1 1366x768 "name=Dee Desk;finish"
waitfor "wizard finished" 180 || { fail "D0 the wizard never finished ($LOG)"; exit 1; }
sleep 1.5; xdotool windowfocus --sync $(win) 2>/dev/null; tick 2
[ "$(v mode)" = 2 ] && [ "$(v captured)" = true ] && [ "$(v menu)" = false ] && pass "D1 after the wizard: mouse captured, menu shut" \
  || fail "D1 mode=$(v mode) captured=$(v captured) menu=$(v menu)"
y0=$(v yaw); p0=$(v pitch); m0=$(v mm_in)
for k in $(seq 10); do xdotool mousemove_relative -- 20 0; sleep 0.03; done
for k in $(seq 10); do xdotool mousemove_relative -- 0 15; sleep 0.03; done
tick 3; y1=$(v yaw); p1=$(v pitch)
dy=$(fx "$y1 - $y0"); dp=$(fx "$p1 - $p0")
near "$dy" -0.48 0.12 && near "$dp" -0.36 0.09 && pass "D2 the mouse turns the view: 200 px right → yaw $dy (want −0.48), 150 px down → pitch $dp (want −0.36)" \
  || fail "D2 yaw $y0 → $y1 (Δ$dy), pitch $p0 → $p1 (Δ$dp); hover=$(v hover)"
[ "$(v mm_in)" = "$(v mm_game)" ] && [ "$(v mm_in)" -gt "$m0" ] && pass "D3 every motion event reached the game ($(v mm_game)/$(v mm_in)) — nothing on screen eats it (hover=$(v hover))" \
  || fail "D3 motion: in=$(v mm_in) game=$(v mm_game) hover=$(v hover)"
xdotool key Escape; tick 2; o1="$(v menu)/$(v mode)"
xdotool key Escape; tick 2; o2="$(v menu)/$(v mode)"
y2=$(v yaw); for k in $(seq 5); do xdotool mousemove_relative -- -20 0; sleep 0.03; done; tick 3; y3=$(v yaw)
[ "$o1" = "true/0" ] && [ "$o2" = "false/2" ] && near "$(fx "$y3 - $y2")" 0.24 0.06 && pass "D4 Esc opens the menu (mouse free), Esc closes it (captured; turning again Δ$(fx "$y3 - $y2"))" \
  || fail "D4 Esc → $o1, Esc → $o2 (want true/0, false/2); yaw after Δ$(fx "$y3 - $y2")"
xdotool key Tab; tick 2; t1="$(v menu)/$(v mode)"; xdotool key Tab; tick 2; t2="$(v menu)/$(v mode)"
[ "$t1" = "true/0" ] && [ "$t2" = "false/2" ] && pass "D5 Tab opens + closes it too" || fail "D5 Tab → $t1, Tab → $t2"
y4=$(v yaw); xdotool keydown Right; sleep 1.0; xdotool keyup Right; tick 2; y5=$(v yaw)
p4=$(v pitch); xdotool keydown Up; sleep 0.5; xdotool keyup Up; tick 2; p5=$(v pitch)
near "$(fx "$y5 - $y4")" -2.09 0.6 && python3 -c "import sys; sys.exit(0 if float(sys.argv[1])>0.2 else 1)" "$(fx "$p5 - $p4")" \
  && pass "D6 arrow keys: → held 1 s turned $(fx "$y5 - $y4") rad (≈ −2.09 = 120°/s), ↑ 0.5 s looked up $(fx "$p5 - $p4")" \
  || fail "D6 → 1 s: Δyaw $(fx "$y5 - $y4") (want ≈ −2.09), ↑: Δpitch $(fx "$p5 - $p4")"
xdotool key Escape; tick 3
r=$(rect_ok "$(v menu_rect)" "$(v vp)")
[ "${r%% *}" = ok ] && pass "D7 menu at $(v vp): $(v menu_rect) = ${r#* } of the height, inside the window (×$(v ui))" || fail "D7 menu at $(v vp): rect $(v menu_rect) ${r#* } (×$(v ui))"
# ---- D8 the real menu, clicked like a player: Graphics ▸ Window mode
modes=""
click_ui tab:Graphics; tick 2
for it in 1 2 0; do
  click_ui dd_graphics_window_mode; tick 2
  click_ui dd_graphics_window_mode/item$it; sleep 1.0; tick 3
  modes="$modes$(v win):$(v vp) "
done
grep -q '^window_mode="windowed"' "$S" && sv1=ok || sv1=bad
click_ui dd_graphics_window_mode; tick 2; click_ui dd_graphics_window_mode/item1; sleep 1.0; tick 3   # leave it borderless for run 2
grep -q '^window_mode="borderless"' "$S" && sv2=ok || sv2=bad
set -- $modes
[ "${1%%:*}" = 3 ] && [ "${2%%:*}" = 4 ] && [ "${3%%:*}" = 0 ] && [ "$sv1$sv2" = okok ] && ! grep -q '^fullscreen=' "$S" \
  && pass "D8 Graphics ▸ Window mode clicked: borderless → $1, exclusive → $2, windowed → $3 (mode:viewport), saved each time" \
  || fail "D8 window modes (want 3, 4, 0): $modes saved=$sv1/$sv2 cfg: $(grep -E '^(window_mode|fullscreen)=' "$S" | tr '\n' ' ')"
click_ui Close; tick 2
[ "$(v menu)" = false ] && [ "$(v mode)" = 2 ] || echo "  (Close: menu=$(v menu) mode=$(v mode))"
xdotool key f; tick 2; f1=$(v mode)
W=$(win); eval $(xdotool getwindowgeometry --shell $W); click_at $((WIDTH / 3)) $((HEIGHT / 3)); tick 2; f2=$(v mode)
y6=$(v yaw); for k in $(seq 5); do xdotool mousemove_relative -- 20 0; sleep 0.03; done; tick 3; y7=$(v yaw)
[ "$f1" = 0 ] && [ "$f2" = 2 ] && near "$(fx "$y7 - $y6")" -0.24 0.06 && pass "D9 F frees the mouse, a click in the window catches it again, and it turns (Δ$(fx "$y7 - $y6"))" \
  || fail "D9 F → mode $f1, click → $f2, Δyaw $(fx "$y7 - $y6")"
# ---- D10 alt-tab with W held
W=$(win); xdotool windowfocus --sync $W 2>/dev/null; fl0=$(grep -c "focus lost: held inputs released" $LOG)
xdotool keydown w; xdotool keydown v; sleep 0.8; tick 1; a=$(v pos); q1=$(v ptt)
XM=$(steal_focus); sleep 0.3; tick 2; b=$(v pos); q2=$(v ptt); fo=$(v focus)
sleep 1.0; tick 2; c=$(v pos); xdotool keyup w; xdotool keyup v       # (W + V still DOWN on the keyboard all this time)
mv=$(python3 -c "import sys; a,b,c=[list(map(float,x.split(','))) for x in sys.argv[1:]]; d=lambda p,q: ((p[0]-q[0])**2+(p[2]-q[2])**2)**.5; print('%.2f %.2f' % (d(a,b), d(b,c)))" "$a" "$b" "$c")
fl=$(( $(grep -c "focus lost: held inputs released" $LOG) - fl0 ))
[ "$fo" = false ] && [ "$fl" = 1 ] && python3 -c "import sys; sys.exit(0 if float(sys.argv[2])<0.05 else 1)" $mv && pass "D10 alt-tab with W held: the game saw the focus go, stopped walking (${mv#* } m in the next second, W still down), released once" \
  || fail "D10 focus-out: focus=$fo released lines=$fl, walked $mv (m: before the steal / the second after)"
kill $XM 2>/dev/null; xdotool windowfocus --sync $W 2>/dev/null; sleep 0.3
[ "$q1" = true ] && [ "$q2" = false ] && pass "D14 push-to-talk (V) held through the same alt-tab is released (held=$q1 → $q2)" || fail "D14 ptt held=$q1 after focus-out=$q2"
stop

# ================= run 2: the same install again, at 1920×1080 (snap turning) =================
python3 - "$S" <<'EOF'
import sys,re; p=sys.argv[1]; s=open(p).read()
def put(sec,k,v):
    global s
    if re.search(r'(?m)^%s=' % k, s): s=re.sub(r'(?m)^%s=.*$' % k, '%s=%s' % (k,v), s)
    else: s=s.replace('[%s]\n' % sec, '[%s]\n\n%s=%s\n' % (sec,k,v), 1)
put('input','key_turn','"snap"')
open(p,'w').write(s)
EOF
start run2 1920x1080 ""
waitfor "^\[flat\] " 150 || { fail "D11 2nd start never came up ($LOG)"; exit 1; }
sleep 3; xdotool windowfocus --sync $(win) 2>/dev/null; tick 2
# (Xvfb has no window manager, and X11 drops a fullscreen state no WM confirms a moment later — so what's judged is the
#  game APPLYING the remembered mode at start: Settings' own line, the engine's mode right after the call)
ws=$(grep -m1 "^\[settings\] window mode" $LOG)
[ "$ws" = "[settings] window mode borderless (0 → 3)" ] && pass "D11 2nd start: the remembered mode applied at start — \"$ws\"" || fail "D11 2nd start: '$ws' (want borderless 0 → 3)"
xdotool key Escape; tick 3
r=$(rect_ok "$(v menu_rect)" "$(v vp)"); fnt=$(v font)
[ "${r%% *}" = ok ] && [ "$fnt" -ge 19 ] && pass "D12 menu at $(v vp): $(v menu_rect) = ${r#* } of the height (×$(v ui)); key line font $fnt px" \
  || fail "D12 menu at $(v vp): $(v menu_rect) ${r#* } (×$(v ui)), key line font $fnt"
# ---- D15 back to windowed from fullscreen: a ¾ window, the menu re-fits
click_ui tab:Graphics; tick 2; click_ui dd_graphics_window_mode; tick 2; click_ui dd_graphics_window_mode/item0; sleep 1.0; tick 3
r=$(rect_ok "$(v menu_rect)" "$(v vp)")
[ "$(v win)" = 0 ] && [ "${r%% *}" = ok ] && grep -q '^window_mode="windowed"' "$S" && pass "D15 Windowed again (mode $(v win), $(v vp)), saved; the menu fits $(v menu_rect) (${r#* })" \
  || fail "D15 windowed: mode $(v win) vp $(v vp), menu $(v menu_rect) ${r#* }, cfg $(grep '^window_mode=' "$S")"
xdotool key Escape; tick 2
y0=$(v yaw); xdotool key Left; tick 2; y1=$(v yaw); xdotool key Left; tick 2; y2=$(v yaw)
near "$(fx "$y1 - $y0")" 0.785 0.01 && near "$(fx "$y2 - $y1")" 0.785 0.01 && pass "D13 snap turning: ← twice = +$(fx "$y1 - $y0"), +$(fx "$y2 - $y1") rad (45°)" \
  || fail "D13 snap: yaw $y0 → $y1 → $y2"
# ---- D16 (bugpass-1104) the window RESIZED by the player (dragging its edge), the menu open: it re-fits each time, live
xdotool key Escape; tick 2; W=$(win); res=""; okn=0
for sz in "1280 720" "1600 900" "1024 640"; do
  xdotool windowsize --sync $W $sz 2>/dev/null || xdotool windowsize $W $sz; sleep 1.0; tick 3
  r=$(rect_ok "$(v menu_rect)" "$(v vp)"); res="$res$(v vp):${r#* } "; [ "${r%% *}" = ok ] && [ "$(v vp)" = "${sz/ /x}" ] && okn=$((okn + 1))
done
xdotool key Escape; tick 2; y0=$(v yaw); for k in $(seq 5); do xdotool mousemove_relative -- 20 0; sleep 0.03; done; tick 3; y1=$(v yaw)
[ $okn = 3 ] && near "$(fx "$y1 - $y0")" -0.24 0.06 && pass "D16 the window resized live with the menu open (1280×720 → 1600×900 → 1024×640): the menu re-fits each time ($res), then the mouse still turns (Δ$(fx "$y1 - $y0"))" \
  || fail "D16 live resize: $res ($okn/3 fit at the new size), turn after Δ$(fx "$y1 - $y0")"
# ---- D17 (bugpass-1104) the version this is, first thing in the log (Settings shows the same on its title row)
vl=$(grep -m1 '^\[version\] ' $LOG)
[ -n "$vl" ] && pass "D17 the log names the build: \"$vl\"" || fail "D17 no [version] line in the log"
stop
echo "deskflat: logs $B/run1.log $B/run2.log"

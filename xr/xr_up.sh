#!/bin/bash
export IRIS_HEARD_PATH=${IRIS_HEARD_PATH:-/tmp/iris_test_heard.jsonl}   # (10-26) test bots must never write my REAL hearing log (a test gesture woke me once)
# xr_up.sh — bring up a SIMULATED HEADSET on this server and launch the game in VR against it.
#   Xvfb :77 (window only; the game renders with Vulkan on the V100) → Monado (null compositor, REMOTE driver patched to
#   present Oculus Touch / Meta Touch Plus / Index controllers, optionally without a palm pose like SteamVR) → godot --vr
# env: XR_CTRL=touch|touch_plus|index (default touch)  XR_NO_PALM=1|0 (default 1 = SteamVR-like)  XR_SECS (default 240)
#      XR_FPS (null compositor rate, default 72 = Quest 3)  XR_ARGS (extra game args)
#      XR_AIM_OFS="x,y,z,deg" (10-30) real-hardware AIM pose = grip × (rotX(deg), rotX(deg)·(±x,y,z)); unset = aim == grip
#        (the stock remote driver). Quest Touch per XR Tools' table: "0.02,0.05,-0.10,-60" (xrlib.TOUCH_AIM)
# Probe output: the game writes JSON lines to $XR_PROBE (rig_xr.gd, env IRIS_XR_PROBE) and reads one-line JSON
# commands from $XR_PROBE.cmd. Stop everything with xr_down.sh.
X=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   # (cities4) this harness copy (a worktree's probe lives here)
M=/data/projects/vr_iris/tools/monado-inst
P=${VR_PROJECT:-/data/projects/vr_iris/project}
G=$HOME/.local/bin/godot
mkdir -p $X/run $X/data; chmod 700 $X/run
bash $X/xr_down.sh
# 1) a display for the game window (the XR views go to Monado, not here)
if ! xdpyinfo -display :77 >/dev/null 2>&1; then
  Xvfb :77 -screen 0 1280x720x24 -nolisten tcp < /dev/null > $X/run/xvfb.log 2>&1 &
  sleep 1
fi
# 2) Monado: null compositor, remote driver on 127.0.0.1:4242
rm -f $X/run/monado_comp_ipc
( cd $X && exec env XRT_NO_STDIN=1 XDG_CONFIG_HOME=$X/cfg XDG_RUNTIME_DIR=$X/run XRT_COMPOSITOR_NULL=1 XRT_COMPOSITOR_NULL_FPS=${XR_FPS:-72} \
  REMOTE_CONTROLLER=${XR_CTRL:-touch} REMOTE_NO_PALM=${XR_NO_PALM:-1} REMOTE_AIM_OFS=${XR_AIM_OFS:-} XRT_LOG=${XRT_LOG:-info} \
  $M/bin/monado-service ) < /dev/null > $X/run/monado.log 2>&1 &
MPID=$!
# (night-1103) the controller port must be THIS Monado's (an old one still holding it = frozen controllers, see xr_down.sh)
for i in $(seq 1 40); do ss -ltnp 2>/dev/null | grep "127.0.0.1:4242 " | grep -q "pid=$MPID," && [ -S $X/run/monado_comp_ipc ] && break; sleep 0.25; done
[ -S $X/run/monado_comp_ipc ] || { echo "MONADO FAILED"; tail -20 $X/run/monado.log; exit 1; }
ss -ltnp 2>/dev/null | grep "127.0.0.1:4242 " | grep -q "pid=$MPID," || { echo "MONADO FAILED: 127.0.0.1:4242 isn't the new Monado's ($(ss -ltnp 2>/dev/null | grep '127.0.0.1:4242 ' | grep -o 'pid=[0-9]*'))"; exit 1; }
# 3) the game, in VR (isolated user:// so tests never touch real settings; no --join ⇒ offline)
# 10-30: suites share this isolated settings.cfg, so a test that fails mid-toggle (W14d: triple-tap mic) used to
# leave mic_on=false and break the NEXT suite (M7). Every launch starts from the baseline mic_on=true.
SCFG="$X/data/godot/app_userdata/VR Iris/settings.cfg"
[ -f "$SCFG" ] && sed -i 's/^mic_on=false$/mic_on=true/' "$SCFG"
# 10-30: same for the BODY baseline — a calib run killed before its cleanup left height_m=1.8 here and xr/body C3 (the
# 0.95 m crouch, measured for a 1.74 m player) failed in the next regress with byte-identical numbers (reproduced).
[ -f "$SCFG" ] && sed -i -e 's/^height_m=.*/height_m=1.74/' -e 's/^arm_scale=.*/arm_scale=1.0/' -e 's/^floor_offset_m=.*/floor_offset_m=0.0/' -e 's/^wingspan_m=.*/wingspan_m=0.0/' "$SCFG"
# 10-31: …and the per-player calibration STORE (9075508). xr/calib saves "zeke" = floor −0.12 / arms ×1.15 there, and every
# later suite's boot RESTORED it over the baseline above (xr/web W11–W11c "tie to the wall at my hand" tied to the torso
# from then on — the 'pre-existing on main' W11). Every launch starts with no saved calibration.
rm -f "$X/data/godot/app_userdata/VR Iris/calibration.cfg"
# (friends2-1103) …and the AVATAR. Nothing pinned it: `XR_AVATAR=anna vr.sh xr shots` left avatar="anna" here (≥ 10-29) and
# every suite since was tuned on her — then xr/setup's cleanup put back the DEFAULT "kyle" and xr/body C2 (knees 17/16 cm
# ahead of the eyes crouched) + xr/mech L2 (the rope in 5 regions) failed on main's code too, byte-identical. A fresh
# harness checkout (no settings.cfg yet) gets the same baseline instead of the game's default.
# (kylecrouch-1103) XR_AVATAR=<id> picks a different baseline body for one run (default anna); xr/body runs its crouch on
# kyle too either way, so the pin can't hide the default avatar again.
XAV=${XR_AVATAR:-anna}; case "$XAV" in *[!A-Za-z0-9_:.-]*) echo "bad XR_AVATAR '$XAV'"; exit 1;; esac
[ -f "$SCFG" ] || { mkdir -p "$(dirname "$SCFG")"; printf '[profile]\n\navatar="%s"\navatar_public="base_male"\n\n[graphics]\n\npreset="custom"\n' "$XAV" > "$SCFG"; }
sed -i '/^\[profile\]$/,/^\[/{s/^name=.*/name="Zeke"/;s/^avatar=.*/avatar="'"$XAV"'"/;s/^avatar_public=.*/avatar_public="base_male"/}' "$SCFG"
# (friends-1103) the first-launch SETUP WIZARD: every suite is a returning player ([setup] done) — except xr/setup, which
# asks for a fresh one (XR_SETUP_FRESH=1 + IRIS_SETUP=1 in its env: the wizard opens by itself once the cover is off)
if [ -f "$SCFG" ]; then
  sed -i '/^\[setup\]$/,/^\[/{/^done=/d;/^version=/d}' "$SCFG"
  grep -q '^\[setup\]$' "$SCFG" || printf '\n[setup]\n\n' >> "$SCFG"
  if [ "${XR_SETUP_FRESH:-0}" = 1 ]; then sed -i -e 's/^\[setup\]$/[setup]\ndone=false\nversion=0/' -e 's/^name=.*/name="Zeke"/' -e 's/^avatar=.*/avatar="kyle"/' -e 's/^avatar_public=.*/avatar_public="base_male"/' "$SCFG"
  else sed -i 's/^\[setup\]$/[setup]\ndone=true\nversion=1/' "$SCFG"; fi
fi
rm -f "${XR_PROBE:-$X/run/probe.jsonl}" "${XR_PROBE:-$X/run/probe.jsonl}.cmd"
( cd $P && exec env DISPLAY=:77 XDG_DATA_HOME=$X/data XR_RUNTIME_JSON=$M/share/openxr/1/openxr_monado.json XDG_RUNTIME_DIR=$X/run \
  IRIS_XR_PROBE=${XR_PROBE:-$X/run/probe.jsonl} timeout ${XR_SECS:-240} $G --path . --rendering-driver vulkan -- --vr $XR_ARGS \
 ) < /dev/null > $X/run/game.log 2>&1 &
echo "xr up: monado ($(cat $X/run/monado.pid 2>/dev/null)), game log $X/run/game.log, probe ${XR_PROBE:-$X/run/probe.jsonl}"

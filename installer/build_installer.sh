#!/bin/bash
# vr.sh installer [BUILD_DIR] — build VRIris-Setup.exe (NSIS, headless on Linux) from an exported Windows build (friends-1103).
#   BUILD_DIR   default /data/projects/vr_iris/build (VRIris.exe + VRIris.pck + *.dll, from `vr.sh deploy`'s export)
#   → $INSTALLER_OUT (default /data/projects/vr_iris/installer_out)/VRIris-Setup.exe  (+ .sha256)
# The server address friends join (pre-set, so they only type their key): INSTALLER_JOIN=host:port, else the first line of
# ~/.config/vr_iris/installer_join (owner-only, NOT in git). Neither ⇒ no preset: every friend's .irisinvite must carry it.
# Tools (fetched once into /data/projects/vr_iris/tools, no root): makensis 3.08 (Ubuntu's nsis .deb, unpacked) and the
# official WireGuard for Windows MSI (pinned by installer/wireguard.sha256; its Authenticode signer is checked again on the
# friend's PC before it runs, wg_setup.ps1).
set -euo pipefail
H=$(cd "$(dirname "$0")/.." && pwd); I=$H/installer
P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=${GODOT:-/home/iris/.local/bin/godot}
BUILD=$(cd "${1:-/data/projects/vr_iris/build}" && pwd)
OUT=${INSTALLER_OUT:-/data/projects/vr_iris/installer_out}
T=/data/projects/vr_iris/tools; NS=$T/nsis_pkg/root
for f in VRIris.exe VRIris.pck; do [ -f "$BUILD/$f" ] || { echo "✗ no $BUILD/$f — export the Windows build first"; exit 1; }; done
ls "$BUILD"/*.dll >/dev/null 2>&1 || { echo "✗ no DLLs in $BUILD"; exit 1; }

# (11-03) every .ps1 shipped/used on Windows must be ASCII: PowerShell 5.1 reads a BOM-less file as ANSI and a UTF-8 dash
# turns into a quote character — a parse error far from the dash (it broke wg_setup.ps1 + the win101 GUI walk once each)
if grep -lP '[^\x00-\x7F]' $I/*.ps1 $I/win/*.ps1 2>/dev/null; then echo "✗ the .ps1 files above have non-ASCII characters"; exit 1; fi

# makensis
if [ ! -x $NS/usr/bin/makensis ]; then
  mkdir -p $T/nsis_pkg && (cd $T/nsis_pkg && apt-get download nsis nsis-common >/dev/null && for d in nsis*.deb; do dpkg -x "$d" root; done)
fi
MAKENSIS() { NSISDIR=$NS/usr/share/nsis $NS/usr/bin/makensis "$@"; }

# WireGuard MSI (pinned)
WGF=$(awk '{print $2}' $I/wireguard.sha256); WG=$T/wireguard/$WGF
[ -f "$WG" ] || { mkdir -p $T/wireguard; curl -sfL -o "$WG" "https://download.wireguard.com/windows-client/$WGF"; }
(cd $T/wireguard && sha256sum -c --quiet $I/wireguard.sha256) || { echo "✗ $WGF doesn't match installer/wireguard.sha256"; exit 1; }

# the preset server (never printed)
JOIN=${INSTALLER_JOIN:-}
[ -z "$JOIN" ] && [ -f ~/.config/vr_iris/installer_join ] && JOIN=$(head -1 ~/.config/vr_iris/installer_join | tr -d '[:space:]')
if [ -n "$JOIN" ] && ! [[ "$JOIN" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}(:[0-9]{1,5})?$ ]]; then echo "✗ the preset server isn't host[:port]"; exit 1; fi

# the icon: the game's icon.svg → PNG (Godot) → ICO (PIL)
W=$(mktemp -d /tmp/iris_installer.XXXX); trap 'rm -rf $W' EXIT
cat > $W/ico.gd <<'EOF'
extends SceneTree
func _init() -> void:
	var img := Image.new()
	img.load_svg_from_string(FileAccess.get_file_as_string("res://icon.svg"), 256.0 / 128.0)
	img.resize(256, 256, Image.INTERPOLATE_LANCZOS)
	img.save_png(OS.get_cmdline_user_args()[0]); quit()
EOF
ICON=""
if (cd $P && timeout 60 $G --headless --path . -s $W/ico.gd -- $W/icon.png >/dev/null 2>&1) && [ -s $W/icon.png ] \
  && python3 -I -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2], sizes=[(16,16),(32,32),(48,48),(64,64),(128,128),(256,256)])' $W/icon.png $W/icon.ico 2>/dev/null; then
  ICON=$W/icon.ico
fi

VERSION=${INSTALLER_VERSION:-$(date +%-y.%-m.%-d)}
mkdir -p "$OUT"
cp $I/iris_setup.nsi $I/keycheck.nsh $I/wg_setup.ps1 $W/
ARGS=(-V2 -DBUILD_DIR="$BUILD" -DWG_MSI="$WG" -DOUT_FILE="$OUT/VRIris-Setup.exe" -DVERSION="$VERSION")
[ -n "$JOIN" ] && ARGS+=(-DDEFAULT_JOIN="$JOIN")
[ -n "$ICON" ] && ARGS+=(-DICON="$ICON")
(cd $W && MAKENSIS "${ARGS[@]}" iris_setup.nsi) || { echo "✗ makensis failed"; exit 1; }
(cd "$OUT" && sha256sum VRIris-Setup.exe > VRIris-Setup.exe.sha256)
echo "✓ $OUT/VRIris-Setup.exe ($(du -m "$OUT/VRIris-Setup.exe" | cut -f1) MB, v$VERSION, server preset: $([ -n "$JOIN" ] && echo yes || echo 'NO — bundles must carry join='), icon: $([ -n "$ICON" ] && echo yes || echo default), WireGuard $WGF)"

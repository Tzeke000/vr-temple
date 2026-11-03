#!/bin/bash
# make_bundle.sh NAME [--join HOST:PORT] [--wg-server PUBKEY --wg-endpoint HOST[:PORT] | --wg PATH.conf] [--tunnel NAME]
#                     [--key-file PATH] [--out DIR]
# ONE friend's invite bundle (friends-1103) → <out>/<name>.irisinvite (owner-only), for Iris to send PRIVATELY with Setup.exe.
#   the key:   --key-file, else /tmp/temple_invites/NAME/invite.txt (what `deploy_temple_server.sh invite NAME` leaves)
#   the server: --join, else ~/.config/vr_iris/installer_join (the same preset the installer may carry); none ⇒ refused
#              (with WireGuard this is the server's address INSIDE the tunnel)
#   --wg-server/--wg-endpoint (friends2-1103, THE normal way): wg-gate's PUBLIC key + its public endpoint. The friend's keypair
#              is made by the installer ON THEIR PC; they send back only their public key → `wg_add_pubkey.sh NAME PUBKEY` on
#              wg-gate. --join defaults to the temple inside the tunnel (10.66.0.1:7777). Bundle format 2.
#   --wg:      (old, format 1) the friend's WireGuard client config (their [Interface] PrivateKey + Address, our [Peer] PublicKey + Endpoint +
#              AllowedIPs = the game server only). Optional: without it the installer skips the private-network page.
# Never prints the key, the address or the config. Format: installer/README.md.
set -euo pipefail
NAME=${1:-}; shift || true
JOIN=""; WGC=""; TUN="iris"; KF=""; OUT=""; WGS=""; WGE=""
while [ $# -gt 0 ]; do case "$1" in
  --join) JOIN=$2; shift 2 ;; --wg) WGC=$2; shift 2 ;; --wg-server) WGS=$2; shift 2 ;; --wg-endpoint) WGE=$2; shift 2 ;; --tunnel) TUN=$2; shift 2 ;; --key-file) KF=$2; shift 2 ;; --out) OUT=$2; shift 2 ;;
  *) echo "✗ unknown option $1"; exit 2 ;; esac; done
[[ "$NAME" =~ ^[A-Za-z0-9\ _-]{1,24}$ ]] || { echo "✗ usage: make_bundle.sh NAME (= the invite's name: letters, digits, space _ -)"; exit 2; }
DIRNAME=$(tr '[:upper:] ' '[:lower:]_' <<<"$NAME")
KF=${KF:-/tmp/temple_invites/$DIRNAME/invite.txt}; OUT=${OUT:-/tmp/temple_invites/$DIRNAME}
[ -f "$KF" ] || KF=/tmp/temple_invites/$NAME/invite.txt
[ -f "$KF" ] || { echo "✗ no invite key file — run deploy_temple_server.sh invite '$NAME' first (or --key-file)"; exit 1; }
KEY=$(head -1 "$KF" | tr -d '[:space:]')
[[ "$KEY" =~ ^[A-HJ-NP-Z2-9]{6}-[A-HJ-NP-Z2-9]{6}-[A-HJ-NP-Z2-9]{6}$ ]] || { echo "✗ $KF doesn't hold an invite key (ABCDEF-GHJKLM-NPQRST)"; exit 1; }
if [ -n "$WGS$WGE" ]; then
  [ -n "$WGS" ] && [ -n "$WGE" ] || { echo "✗ --wg-server and --wg-endpoint go together"; exit 2; }
  [ -z "$WGC" ] || { echo "✗ --wg (a whole config) or --wg-server/--wg-endpoint (keys made on the friend's PC), not both"; exit 2; }
  [[ "$WGS" =~ ^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$ ]] || { echo "✗ --wg-server isn't a WireGuard public key (44 chars of base64)"; exit 1; }
  [[ "$WGE" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}(:[0-9]{1,5})?$ ]] || { echo "✗ --wg-endpoint must be host[:port]"; exit 1; }
  [[ "$WGE" == *:* ]] || WGE="$WGE:51820"
  JOIN=${JOIN:-10.66.0.1:7777}                 # the temple, inside the tunnel (wg-gate's AllowedIPs for every friend)
fi
[ -z "$JOIN" ] && [ -f ~/.config/vr_iris/installer_join ] && JOIN=$(head -1 ~/.config/vr_iris/installer_join | tr -d '[:space:]')
[ -n "$JOIN" ] || { echo "✗ no server: --join HOST:PORT or ~/.config/vr_iris/installer_join"; exit 1; }
[[ "$JOIN" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}(:[0-9]{1,5})?$ ]] || { echo "✗ --join must be host[:port]"; exit 1; }
[[ "$TUN" =~ ^[A-Za-z0-9_=+.-]{1,32}$ ]] || { echo "✗ bad --tunnel name"; exit 1; }
WGB=""
if [ -n "$WGC" ]; then
  [ -f "$WGC" ] || { echo "✗ no $WGC"; exit 1; }
  for need in '^\[Interface\]' '^PrivateKey *=' '^Address *=' '^\[Peer\]' '^PublicKey *=' '^Endpoint *=' '^AllowedIPs *='; do
    grep -Eq "$need" "$WGC" || { echo "✗ $WGC: missing ${need//\\/} (a WireGuard client config)"; exit 1; }; done
  if grep -E '^AllowedIPs' "$WGC" | grep -Eq '0\.0\.0\.0/0|::/0'; then echo "✗ AllowedIPs must be the game server only, not 0.0.0.0/0 (the friend's whole internet)"; exit 1; fi
  WGB=$(base64 -w0 "$WGC")
fi
umask 077; mkdir -p "$OUT"
F="$OUT/$DIRNAME.irisinvite"
{ echo "; VR Iris invite for $NAME — PRIVATE: it holds your key$([ -n "$WGB" ] && echo ' and your private-network key'). Put it next to VRIris-Setup.exe."
  echo "[invite]"; echo "format=$([ -n "$WGS" ] && echo 2 || echo 1)"; echo "name=$NAME"; echo "key=$KEY"; echo "join=$JOIN"
  if [ -n "$WGB" ]; then echo "[wireguard]"; echo "tunnel=$TUN"; echo "conf=$WGB"; fi
  if [ -n "$WGS" ]; then echo "[wireguard]"; echo "tunnel=$TUN"; echo "server_pub=$WGS"; echo "endpoint=$WGE"; fi; } > "$F"
chmod 600 "$F"
echo "✓ $F (key ${KEY:0:4}…, server preset, WireGuard tunnel: $([ -n "$WGB$WGS" ] && echo "$TUN$([ -n "$WGS" ] && echo ', key made on their PC')" || echo none)) — send it privately with VRIris-Setup.exe"

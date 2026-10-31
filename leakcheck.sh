#!/bin/bash
# leakcheck.sh — a PUBLIC client must carry no temple address and no key (Zeke 10-30: the client goes on GitHub; friends
# get invite.txt + join.txt privately). Scans files / dirs / .zip members, EXCEPT files named invite.txt or join.txt
# (those are the private part by design), for:
#   · the real temple / Proxmox hosts (TEMPLE_HOST, PVE_HOST from ~/.iris_private.env — matched literally, never printed)
#   · any invite-key shaped string (XXXXXX-XXXXXX-XXXXXX) · any RFC1918 IPv4 address · a PEM private key with a body
#   · a server-side file (server.cfg, temple_server.key, invites/)
# Usage: leakcheck.sh PATH.. → "✓ clean" (rc 0) or "✗ <file>: <what>" lines (rc 1). Values are never echoed.
set -u
declare -a LIT=()
if [ -r ~/.iris_private.env ]; then
  while IFS='=' read -r k v; do v=${v%\"}; v=${v#\"}; [ -n "$v" ] && LIT+=("$v"); done < <(grep -E '^(TEMPLE_HOST|PVE_HOST)=' ~/.iris_private.env)
fi
KEYRX='[A-HJ-NP-Z2-9]{6}-[A-HJ-NP-Z2-9]{6}-[A-HJ-NP-Z2-9]{6}'
IPRX='(^|[^0-9.])(10\.[0-9]{1,3}|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]{1,3}\.[0-9]{1,3}([^0-9.]|$)'
bad=0
scan() {   # $1 = label, stdin = bytes
  local t; t=$(mktemp); cat > "$t"
  for v in "${LIT[@]}"; do LC_ALL=C grep -aqF -- "$v" "$t" && { echo "✗ $1: contains a private host from ~/.iris_private.env"; bad=1; }; done
  LC_ALL=C grep -aqE "$KEYRX" "$t" && { echo "✗ $1: an invite-key shaped string"; bad=1; }
  LC_ALL=C grep -aqE "$IPRX" "$t" && { echo "✗ $1: a private (RFC1918) IPv4 address"; bad=1; }
  LC_ALL=C grep -aqE -- "-----BEGIN [A-Z ]*PRIVATE KEY-----[A-Za-z0-9+/=]{16}" "$t" && { echo "✗ $1: a PEM private key"; bad=1; }
  rm -f "$t"; }
private_name() { case "${1##*/}" in invite.txt|join.txt) return 0;; esac; return 1; }
serverish() { case "$1" in *server.cfg|*temple_server.key|*/invites/*) echo "✗ $1: a server-side file in a client package"; bad=1;; esac; }
for p in "$@"; do
  if [ -d "$p" ]; then
    while IFS= read -r -d '' f; do private_name "$f" && continue; serverish "$f"; scan "$f" < "$f"; done < <(find "$p" -type f -print0)
  elif [[ $p == *.zip ]]; then
    while IFS= read -r m; do [ -z "$m" ] || [[ $m == */ ]] && continue; private_name "$m" && continue; serverish "$p:$m"; unzip -p "$p" "$m" | scan "$p:$m"; done < <(zipinfo -1 "$p")
  elif [ -f "$p" ]; then private_name "$p" || { serverish "$p"; scan "$p" < "$p"; }
  else echo "✗ $p: not found"; bad=1; fi
done
[ $bad = 0 ] && echo "✓ clean: no temple address, key or server file (outside invite.txt/join.txt)"
exit $bad

#!/bin/bash
# Deploy the temple game server to its OWN BOX: Proxmox CT 110 "temple" (Debian 12, unprivileged LXC),
# reached with ~/.ssh/id_ed25519_temple (root, key-only). Host/IP in ~/.iris_private.env (TEMPLE_HOST).
# In the box: user vrtemple runs the exported LinuxServer build from /srv/vrtemple/app (root-owned RO),
# data/secrets in /srv/vrtemple/home (TLS key, server.cfg, invites). systemd vr-temple.service is
# sandboxed; nftables: in = UDP 7777 + SSH from iris-home only; out = vrtemple may only REPLY,
# root may not touch the home LAN (gateway DNS + internet updates only).
# Usage: export LinuxServer first, then: deploy_temple_server.sh
#        deploy_temple_server.sh invite NAME [--admin]   → invite.txt (owner-only) in /tmp/temple_invites/NAME/;
#                                                          prints the path + the key's first 4 chars, NEVER the key
#        deploy_temple_server.sh revoke NAME             → every invite of NAME revoked in the CT's server.cfg; the
#                                                          running server drops a live session on it within ~1 s
#        deploy_temple_server.sh rollback               → (11-03, audit #7) put back the build that ran BEFORE the last
#                                                          deploy (/srv/vrtemple/app.prev, kept by every deploy) + restart
# (the canonical copy lives in the harness repo: harness/ct/deploy_temple_server.sh — /data/projects/vr_iris/ is a copy)
# NAME must match ^[A-Za-z0-9 _-]{1,24}$ (audit L3: it goes into a root ssh command line and a file path).
# Tests: TEMPLE_T="<cmd>" replaces the ssh command (harness/ct/test_deploy_names.sh).
set -euo pipefail
NAME_RE='^[A-Za-z0-9 _-]{1,24}$'
if [ "${1:-}" = invite ] || [ "${1:-}" = revoke ]; then
  NAME="${2:-}"
  if ! [[ "$NAME" =~ $NAME_RE ]] || [ -z "${NAME// /}" ]; then
    echo "✗ bad invite name (must match $NAME_RE)" >&2; exit 2; fi
  case "${3:-}" in ""|--admin) ;; *) echo "✗ unknown option: ${3}" >&2; exit 2 ;; esac
  [ "$1" = revoke ] && [ -n "${3:-}" ] && { echo "✗ revoke takes only NAME" >&2; exit 2; }
fi
if [ -z "${TEMPLE_T:-}" ]; then
  source <(grep -E '^TEMPLE_HOST=' ~/.iris_private.env)
  T="ssh -i $HOME/.ssh/id_ed25519_temple -o IdentitiesOnly=yes -o BatchMode=yes root@$TEMPLE_HOST"
else T=$TEMPLE_T; fi
RUN_AS="setpriv --reuid=vrtemple --regid=vrtemple --clear-groups env HOME=/srv/vrtemple/home /srv/vrtemple/app/VRIrisServer.x86_64 --headless --"
if [ "${1:-}" = invite ]; then
  ADM="${3:-}"; DIRNAME=$(echo "$NAME" | tr 'A-Z ' 'a-z_')
  $T "$RUN_AS --make-invite='$NAME' $ADM 2>/dev/null | grep -E 'invite for|REFUSED'"
  umask 077; mkdir -p "/tmp/temple_invites/$NAME"; chmod 700 /tmp/temple_invites "/tmp/temple_invites/$NAME"
  $T "cat \"/srv/vrtemple/home/.local/share/godot/app_userdata/VR Iris/invites/$DIRNAME/invite.txt\"" > "/tmp/temple_invites/$NAME/invite.txt"
  chmod 600 "/tmp/temple_invites/$NAME/invite.txt"
  echo "invite.txt -> /tmp/temple_invites/$NAME/invite.txt (key $(head -c 4 "/tmp/temple_invites/$NAME/invite.txt")…, owner-only)"; exit 0
fi
if [ "${1:-}" = revoke ]; then
  $T "$RUN_AS --revoke-invite='$NAME' 2>/dev/null | grep -E 'revoke|REFUSED'"
  sleep 2   # the running server re-reads server.cfg every 0.5 s and drops the session
  $T "journalctl -u vr-temple --since '-15s' --no-pager -o cat 2>/dev/null | grep -F 'revoked — dropping' || echo '(no live session on that invite)'"
  exit 0
fi
if [ "${1:-}" = rollback ]; then
  $T 'test -x /srv/vrtemple/app.prev/VRIrisServer.x86_64 || { echo "no previous build kept (app.prev) - nothing to roll back to"; exit 3; }
      systemctl stop vr-temple; rm -rf /srv/vrtemple/app.rollback && mv /srv/vrtemple/app /srv/vrtemple/app.rollback &&
      mv /srv/vrtemple/app.prev /srv/vrtemple/app && mv /srv/vrtemple/app.rollback /srv/vrtemple/app.prev &&
      systemctl start vr-temple && sleep 4 && systemctl is-active vr-temple && md5sum /srv/vrtemple/app/VRIrisServer.pck'
  echo "rolled back (the build you rolled away from is now app.prev - run rollback again to undo)"; exit 0
fi
SRC=/data/projects/vr_iris/build_server
# (11-03, audit #7) keep the running build as app.prev BEFORE overwriting it, so `rollback` has something to restore
$T 'rm -rf /srv/vrtemple/app.prev && cp -a /srv/vrtemple/app /srv/vrtemple/app.prev'
(cd "$SRC" && tar cf - VRIrisServer.x86_64 VRIrisServer.pck *.so) | $T 'systemctl stop vr-temple; tar xf - -C /srv/vrtemple/app && chown -R root:root /srv/vrtemple/app && chmod 755 /srv/vrtemple/app/VRIrisServer.x86_64 && chmod 644 /srv/vrtemple/app/*.pck /srv/vrtemple/app/*.so && systemctl start vr-temple && sleep 4 && systemctl is-active vr-temple'

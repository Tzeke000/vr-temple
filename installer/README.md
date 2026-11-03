# VR Iris — the friend installer (friends-1103)

Friends get **two files, privately**: `VRIris-Setup.exe` (the same for everyone — no address, no key inside unless you
build a private one with a preset server) and **their own** `<name>.irisinvite`. They put both in one folder and run
Setup: Welcome → Folder → **Your invite** (filled in from the file; or they paste the key) → **Private network** (only when
the file carries a WireGuard tunnel) → Install → Finish ("Start VR Iris now"). The first start then runs the in-game setup
wizard (name, avatar, height, comfort, controls) and joins the temple.

| | |
|---|---|
| Installer | NSIS 3.08, built headless here (`makensis` from Ubuntu's .deb, unpacked under `/data/projects/vr_iris/tools/nsis_pkg`) |
| Install | per-user, **no admin**: `%LOCALAPPDATA%\Programs\VR Iris` · desktop shortcut · Start menu (game, desktop mode, My avatars folder, Uninstall) · Apps & features entry (HKCU) |
| The invite | `invite.txt` + `join.txt` next to `VRIris.exe` — exactly what `net.gd` already reads (never copied into settings) |
| Admin | only the WireGuard step (one UAC prompt): `wg_setup.ps1` installs the official MSI silently (signer checked: WireGuard LLC) + a tunnel **service** |
| Uninstall | removes the game, invite, shortcuts, registry; asks before deleting the player's settings and before removing the tunnel (WireGuard itself stays) |
| Silent | `VRIris-Setup.exe /S [/BUNDLE=x.irisinvite] [/KEY=…] [/JOIN=host:port] [/NOWG] [/D=dir]` → exit 0 ok · 2 bad key/server/bundle · 3 installed but WireGuard failed · 4 the game is running |

## The bundle: `<name>.irisinvite`

Plain ASCII INI (NSIS reads it with `ReadINIStr`). **Private** — it holds the invite key and, with a tunnel, the friend's
WireGuard private key. Owner-only (0600) where it's made; send it 1:1, never in a public place.

```ini
; VR Iris invite for <name> — PRIVATE …
[invite]
format=1                       ; bump only with an installer that understands the new format
name=<the invite's name>       ; shown on the invite page ("for: …") — identity is still the server's, from the key
key=XXXXXX-XXXXXX-XXXXXX       ; net.gd make_invite(): 3 × 6 from ABCDEFGHJKLMNPQRSTUVWXYZ23456789
join=<host>:<port>             ; the temple as the friend reaches it (with WireGuard: its address INSIDE the tunnel)
[wireguard]                    ; optional — no section ⇒ no "Private network" page, no admin prompt
tunnel=iris                    ; the tunnel / service name (WireGuardTunnel$iris)
conf=<base64 of a standard WireGuard client .conf>
```

The `conf` is a normal WireGuard client config: `[Interface] PrivateKey, Address` (the friend's) + `[Peer] PublicKey,
Endpoint, AllowedIPs` (wg-gate's). `AllowedIPs` must be **the game server only** (e.g. its tunnel address `/32`) — a
`0.0.0.0/0` full tunnel is refused by both `make_bundle.sh` and `wg_setup.ps1` (it would send the friend's whole internet
through us). On the friend's PC the config lands in `%ProgramData%\VR Iris\wg\<tunnel>.conf`, readable by SYSTEM +
Administrators only.

## What Iris does

**Every friend** (no WireGuard yet):
1. `deploy_temple_server.sh invite NAME` → `/tmp/temple_invites/NAME/invite.txt` (owner-only; prints 4 chars of the key)
2. `vr.sh bundle NAME --join HOST:PORT` (or put the address once in `~/.config/vr_iris/installer_join`, chmod 600, never in
   git) → `/tmp/temple_invites/<name>/<name>.irisinvite`
3. Send `VRIris-Setup.exe` + that file privately. Revoking later = `deploy_temple_server.sh revoke NAME` as before.

**A release** (Iris, after a deploy — not done by this branch):
1. `vr.sh installer` (after `vr.sh deploy` exported `../build`) → `installer_out/VRIris-Setup.exe` + `.sha256`
   (`INSTALLER_JOIN=host:port vr.sh installer` bakes a preset server in: then only a key is needed, but that exe is no longer
   address-free — keep it in the private release)
2. `vr.sh installer test` — end to end on win101 (`WIN_WG=1` adds the WireGuard stage with a throwaway tunnel)
3. Upload `VRIris-Setup.exe` to the private GitHub release; bundles are NEVER uploaded there.

**Once wg-gate is set up** (Zeke's router forward + WireGuard on CT 103 — not configured by this branch):
1. On wg-gate, per friend: a keypair (`wg genkey | tee priv | wg pubkey`), a tunnel address, and a `[Peer]` for them in
   wg-gate's config that may only reach the temple's port (nft on wg-gate).
2. The friend's client config (their private key + tunnel address, wg-gate's public key + `Endpoint = <public address>:<port>`,
   `AllowedIPs = <the temple's tunnel address>/32`, `PersistentKeepalive = 25`) → a 0600 file, then
   `vr.sh bundle NAME --join <temple tunnel address>:<port> --wg friend.conf` and delete the loose config + private key.
3. The temple's `[access] home_nets` etc. are unchanged — the invite still decides who someone is; the tunnel only decides
   who can reach the port at all.

## Files
- `iris_setup.nsi` — the installer (pages, key/server checks, shortcuts, uninstaller, silent mode)
- `wg_setup.ps1` — the admin step (install/update WireGuard, the tunnel service; `-Remove` for the uninstaller)
- `build_installer.sh` — `vr.sh installer` (fetches + pins the tools: `wireguard.sha256`)
- `make_bundle.sh` — `vr.sh bundle`
- `test_win101.sh` + `win/` — `vr.sh installer test` (win101 only; the GUI + first game start run in the VM's desktop session)

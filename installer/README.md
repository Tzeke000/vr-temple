# VR Iris — the friend installer (friends-1103, keys made on the friend's PC since friends2-1103)

The player-facing README (install steps, specs, troubleshooting) is `release/README.md` — that's the one for the release page.

Friends get **two files, privately**: `VRIris-Setup.exe` (the same for everyone — no address, no key inside unless you
build a private one with a preset server) and **their own** `<name>.irisinvite`. They put both in one folder and run
Setup: Welcome → Folder → **Your invite** (filled in from the file next to Setup; else a valid invite in their Downloads
folder is OFFERED — "Found NAME.irisinvite in your Downloads folder — use it?" + Use it; or Browse; or they paste the key) → **Private network** (only when
the file carries a WireGuard tunnel) → Install → **Send this code to Zeke** (the friend's WireGuard PUBLIC key, made on their
PC; Copy button + a desktop text file) → Finish ("Start VR Iris now"; it also says which OpenXR runtime the PC has). The first start then runs the in-game setup
wizard (name, avatar, height, comfort, controls) and joins the temple.

| | |
|---|---|
| Installer | NSIS 3.08, built headless here (`makensis` from Ubuntu's .deb, unpacked under `/data/projects/vr_iris/tools/nsis_pkg`) |
| Install | per-user, **no admin**: `%LOCALAPPDATA%\Programs\VR Iris` · desktop shortcut · Start menu (game, desktop mode, My avatars folder, Uninstall) · Apps & features entry (HKCU) |
| The invite | `invite.txt` + `join.txt` next to `VRIris.exe` — exactly what `net.gd` already reads (never copied into settings) |
| Admin | only the WireGuard step (one UAC prompt): `wg_setup.ps1` installs the official MSI silently (signer checked: WireGuard LLC) + a tunnel **service**. Launched through `ShellExecuteExW` "runas" on the real `System32` PowerShell with WOW64 redirection off — **never `sysnative`** (wgfix-1103: the 64-bit AppInfo service can't resolve it ⇒ no prompt, "didn't run"). `tools\wg_last.txt` = the result + how it ran, its exit code and the Windows error (1223 = declined) |
| Uninstall | removes the game, invite, shortcuts, registry; asks before deleting the player's settings and before removing the tunnel (WireGuard itself stays) |
| Silent | `VRIris-Setup.exe /S [/BUNDLE=x.irisinvite] [/KEY=…] [/JOIN=host:port] [/NOWG] [/D=dir]` → exit 0 ok · 2 bad key/server/bundle · 3 installed but WireGuard failed · 4 the game is running |

## The bundle: `<name>.irisinvite`

Plain ASCII INI (NSIS reads it with `ReadINIStr`). **Private** — it holds the invite key. Owner-only (0600) where it's made;
send it 1:1, never in a public place.

**Format 2 (friends2-1103 — the normal one): no private key travels.** The installer makes the friend's keypair on their PC
(`wg.exe genkey | wg.exe pubkey`, after the WireGuard MSI), shows the PUBLIC key ("Send this code to Zeke"), and Iris enrolls
it on wg-gate with `wg_add_pubkey.sh NAME PUBKEY`. Until then the tunnel can't handshake and the game says "waiting for Zeke
to approve your key" (net.gd, from `tunnel.txt` next to the exe; after one welcome through that key it says "the temple
isn't answering" instead). Running Setup again **keeps** a key it made (an approval isn't undone); uninstalling with "remove
the tunnel" deletes it.

```ini
[invite]
format=2
name=<the invite's name>
key=XXXXXX-XXXXXX-XXXXXX
join=10.66.0.1:7777            ; the temple INSIDE the tunnel (make_bundle's default with --wg-server)
[wireguard]
tunnel=iris
server_pub=<wg-gate's PUBLIC key>
endpoint=<wg-gate's public host>:51820   ; never in git — Iris passes it to `vr.sh bundle`
```

The client config the installer writes (`%ProgramData%\VR Iris\wg\<tunnel>.conf`, SYSTEM + Administrators only):
`[Interface] PrivateKey` (made there), `Address = 10.66.(1 + h[0] % 250).(2 + h[1] % 250)/32` with h = SHA-256 of the
base64 public-key string (ASCII) — **the same rule as wg-gate's `wg_add_pubkey.sh`** (Python reference: `wg_addr.py`;
`vr.sh installer test` checks the PowerShell copy against it) — and `[Peer] PublicKey = server_pub, Endpoint, AllowedIPs =
10.66.0.1/32, PersistentKeepalive = 25`. `python3 installer/wg_addr.py PUBKEY` prints a friend's address.

**Format 1 (the old way, still accepted):** the whole client config travels in the bundle (`[wireguard] conf=<base64>`) —
the friend's private key was made elsewhere.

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

**Every friend, with the private network (format 2):**
1. `deploy_temple_server.sh invite NAME`
2. `vr.sh bundle NAME --wg-server <wg-gate PUBLIC key> --wg-endpoint <public host>[:51820]` (join defaults to 10.66.0.1:7777)
3. Send `VRIris-Setup.exe` + the bundle privately. The friend sends back the code from their desktop
   (`VR Iris - send this code to Zeke.txt`) → on wg-gate: `wg_add_pubkey.sh NAME <that code>`. Done — their game connects
   on its own (it retries every ≤15 s).

**Every friend** (no WireGuard):
1. `deploy_temple_server.sh invite NAME` → `/tmp/temple_invites/NAME/invite.txt` (owner-only; prints 4 chars of the key)
2. `vr.sh bundle NAME --join HOST:PORT` (or put the address once in `~/.config/vr_iris/installer_join`, chmod 600, never in
   git) → `/tmp/temple_invites/<name>/<name>.irisinvite`
3. Send `VRIris-Setup.exe` + that file privately. Revoking later = `deploy_temple_server.sh revoke NAME` as before.

**A release** (Iris, after a deploy — not done by this branch):
1. `vr.sh installer` (after `vr.sh deploy` exported `../build`) → `installer_out/VRIris-Setup.exe` + `.sha256`
   (`INSTALLER_JOIN=host:port vr.sh installer` bakes a preset server in: then only a key is needed, but that exe is no longer
   address-free — keep it in the private release)
2. `vr.sh installer test` — end to end on win101 (`WIN_WG=1` adds the WireGuard stage with a throwaway tunnel, incl. **I8: a NON-elevated
   Setup through UAC** — the only case that exercises the friend's path; `WIN_ONLY=uac` runs it alone)
3. Upload `VRIris-Setup.exe` to the private GitHub release; bundles are NEVER uploaded there.
   **The tag = `vr.sh version tag ../build`** (bugpass-1104: "v" + the version stamped into that build's pck, also
   `installer_out/VRIris-Setup.exe.version`) — never a hand-picked or date-only tag. It refuses a version that's already a tag.

**The version (bugpass-1104)** — ONE source: `YY.M.D.N` = the export date + a build counter (`installer/version.py`).
`vr.sh deploy` stamps the next free one into `project/build_version.txt` (git-ignored) before exporting, so it rides INSIDE the
pck, plus `build/version.txt`. The game shows it (Settings title row, F9 panel, the log's `[version]` line); `vr.sh installer`
reads it back OUT of the pck (`pck_version.gd`), uses it for Apps & features + the exe's file version, and refuses an
unstamped build (`INSTALLER_ALLOW_DEV=1` = a v0.0.0.0 test installer, never a release) or a version that is already a release
tag. "Free" = not a tag on GitHub (release repo `ls-remote`) or locally, and not stamped before (`versions_used.txt`, so two
exports on one night never share a number). Before 11-04 it was the build date and the tag was picked by hand: the build that
said 26.11.3 went out as v26.11.4, the next had to be v26.11.4.2 (and said 26.11.4).

**Setup run again** (an update, or a repair) starts from the copy already installed: the key + server from its `invite.txt` /
`join.txt` (a bundle next to Setup, `/KEY=` or `/JOIN=` still override), the tunnel files and `MyAvatars` untouched — a
silent `Setup.exe /S` with nothing else works (before 11-04 it refused with 2 and the GUI's key field was empty). With the
game RUNNING, Setup and the uninstaller say so and stop (exit 4) — they used to overwrite / half-delete under it.

**The old format-1 way** (a whole client config made on wg-gate — superseded by format 2 above):
1. On wg-gate, per friend: a keypair (`wg genkey | tee priv | wg pubkey`), a tunnel address, and a `[Peer]` for them in
   wg-gate's config that may only reach the temple's port (nft on wg-gate).
2. The friend's client config (their private key + tunnel address, wg-gate's public key + `Endpoint = <public address>:<port>`,
   `AllowedIPs = <the temple's tunnel address>/32`, `PersistentKeepalive = 25`) → a 0600 file, then
   `vr.sh bundle NAME --join <temple tunnel address>:<port> --wg friend.conf` and delete the loose config + private key.
3. The temple's `[access] home_nets` etc. are unchanged — the invite still decides who someone is; the tunnel only decides
   who can reach the port at all.

## Files
- `iris_setup.nsi` — the installer (pages, key/server checks, shortcuts, uninstaller, silent mode)
- `wg_setup.ps1` — the admin step (install/update WireGuard, the keypair (format 2), the tunnel service; `-Remove` for the
  uninstaller; `-AddrOf KEY` = the address rule only)
- `wg_addr.py` — the tunnel address rule (Python reference = wg-gate's)
- `build_installer.sh` — `vr.sh installer` (fetches + pins the tools: `wireguard.sha256`)
- `make_bundle.sh` — `vr.sh bundle`
- `test_win101.sh` + `win/` — `vr.sh installer test` (win101 only; the GUI + first game start run in the VM's desktop session)

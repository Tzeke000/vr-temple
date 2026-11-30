## THE UPDATER'S TRUSTED PUBLIC KEYS (updater-1107) — the ONE file. Every release manifest must be signed (ECDSA P-256 /
## SHA-256) by one of these; anything else is refused before it's parsed. RELEASE = Iris's signing key on iris-home
## (~/.config/lumen_sign/release.pem, never on CT 110); RECOVERY = Zeke's offline key, used only to rotate RELEASE.
## Written by harness tools/lumen_update/cli.py keysfile — never by hand. STATUS "placeholder"/"test" ⇒ the export and
## publish gate (cli.py gate, vr.sh publish, build_installer.sh) refuse to ship this build to friends.
extends RefCounted

const STATUS := "release"
const RELEASE_PEM := "-----BEGIN PUBLIC KEY-----\nMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEfcSry7dW+xaINpQtNZ0Hr121sP0g\nBYEA3eOS82PKtrHb96t7MDIvExM5N7mIDzoFcLx8WydVfemvrkglLKdZQw==\n-----END PUBLIC KEY-----"
const RECOVERY_PEM := "-----BEGIN PUBLIC KEY-----\nMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEYesd58Hn6ONRfgYgeaAz2aZKCuZ+\neUYTlfwPR+gBnTx0IpsNF6w1l8keyKIKeA3STgWJcoUEu0RoAKm7BIvt6A==\n-----END PUBLIC KEY-----"

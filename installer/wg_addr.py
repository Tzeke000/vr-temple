#!/usr/bin/env python3
"""wg_addr.py PUBKEY... — a friend's WireGuard tunnel address from their PUBLIC key (friends2-1103).
The SAME rule as the server's `wg_add_pubkey.sh` (wg-gate) and the installer's wg_setup.ps1 (Get-IrisWgAddress):
    h = SHA-256 of the base64 public-key string (its ASCII bytes)
    address = 10.66.(1 + h[0] % 250).(2 + h[1] % 250)/32
`wg_addr.py --vectors` prints the test vectors the win101 test checks the PowerShell copy against (installer/test_win101.sh).
"""
import base64
import hashlib
import sys

PREFIX = (10, 66)


def address(pub: str) -> str:
    pub = pub.strip()
    if len(base64.b64decode(pub, validate=True)) != 32:
        raise ValueError("not a WireGuard public key (base64 of 32 bytes)")
    h = hashlib.sha256(pub.encode("ascii")).digest()
    return "%d.%d.%d.%d/32" % (PREFIX[0], PREFIX[1], 1 + h[0] % 250, 2 + h[1] % 250)


def vectors():
    """deterministic, obviously-fake keys (base64 of fixed byte patterns) → their addresses"""
    out = []
    for seed in (b"\x00", b"\x01", b"\x7f", b"\xff", b"iris"):
        pub = base64.b64encode((seed * 32)[:32]).decode()
        out.append((pub, address(pub)))
    return out


if __name__ == "__main__":
    if sys.argv[1:] == ["--vectors"]:
        for pub, addr in vectors(): print(pub, addr)
    else:
        for p in sys.argv[1:]: print(address(p))

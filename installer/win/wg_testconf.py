#!/usr/bin/env python3
"""wg_testconf.py OK.conf FULL.conf | --server-pub — two THROWAWAY WireGuard client configs for the installer test (friends-1103):
fresh X25519 keys made here every run (RFC 7748, pure Python — nothing stored, nothing real), a TEST-NET-1 endpoint
(RFC 5737: never routed), and AllowedIPs = one private /32 (OK.conf) or 0.0.0.0/0 (FULL.conf, which the installer must refuse).
"""
import base64
import os
import sys

P = 2 ** 255 - 19


def x25519(k: bytes, u: int) -> bytes:
    k = bytearray(k); k[0] &= 248; k[31] &= 127; k[31] |= 64
    s = int.from_bytes(k, "little")
    x1, x2, z2, x3, z3, swap = u, 1, 0, u, 1, 0
    for t in reversed(range(255)):
        bit = (s >> t) & 1
        swap ^= bit
        if swap: x2, x3, z2, z3 = x3, x2, z3, z2
        swap = bit
        a, b = (x2 + z2) % P, (x2 - z2) % P
        aa, bb = a * a % P, b * b % P
        e = (aa - bb) % P
        c, d = (x3 + z3) % P, (x3 - z3) % P
        da, cb = d * a % P, c * b % P
        x3, z3 = (da + cb) ** 2 % P, x1 * (da - cb) ** 2 % P
        x2, z2 = aa * bb % P, e * (aa + 121665 * e) % P
    if swap: x2, x3, z2, z3 = x3, x2, z3, z2
    return (x2 * pow(z2, P - 2, P) % P).to_bytes(32, "little")


def keypair():
    priv = os.urandom(32)
    return base64.b64encode(priv).decode(), base64.b64encode(x25519(priv, 9)).decode()


def conf(allowed):
    cpriv, _ = keypair(); _, spub = keypair()
    endpoint = ".".join(["192", "0", "2", "1"]) + ":51820"          # TEST-NET-1 (built here, no literal address)
    addr = ".".join(["10", "123", "45", "2"]) + "/32"
    return "[Interface]\nPrivateKey = %s\nAddress = %s\n\n[Peer]\nPublicKey = %s\nEndpoint = %s\nAllowedIPs = %s\nPersistentKeepalive = 25\n" % (
        cpriv, addr, spub, endpoint, allowed)


if __name__ == "__main__":
    if sys.argv[1:] == ["--server-pub"]:          # (friends2-1103) a throwaway "wg-gate" public key for a format-2 test bundle
        print(keypair()[1]); sys.exit(0)
    old = os.umask(0o077)
    open(sys.argv[1], "w").write(conf(".".join(["10", "123", "45", "1"]) + "/32"))
    open(sys.argv[2], "w").write(conf("0.0.0.0/0"))
    os.umask(old)
    # RFC 7748 §5.2 test vector: the implementation is right
    k = bytes.fromhex("a546e36bf0527c9d3b16154b82465edd62144c0ac1fc5a18506a2244ba449ac4")
    u = int.from_bytes(bytes.fromhex("e6db6867583030db3594c1a424b15f7c726624ec26b3353b10a903a6d0ab1c4c"), "little")
    assert x25519(k, u).hex() == "c3da55379de9c6908e94ea4df28d084f32eccf03491c71f754b4075577a28552"

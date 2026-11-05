#!/usr/bin/env python3
"""client/players.py — player counters for the temple (Zeke 11-03): downloads / whitelisted / online / last seen.

  vr.sh players            short human summary (also writes the JSON)
  vr.sh players --json     the JSON on stdout
  vr.sh players selftest   parser tests on built-in fixtures (no network)

Sources (ALL read-only — nothing is restarted or written on the temple or the gate):
  invites      temple server.cfg [invites]: name / admin / revoked / made   (the section KEYS are the invite codes —
               they never leave the temple: a small python on the CT prints only the fields above)
  online       temple journal since vr-temple last started: '[net] welcome ID = NAME (kind)' minus '[net] NAME left'
  last seen    the same journal over its whole retention (journald cap 30 days): newest welcome/left per invite; a
               welcome is tied to its invite by the 4-char key prefix ON THE CT and the prefix is dropped there
  tunnel       wg-gate `wg show wg0 dump` + the '# NAME' labels in /etc/wireguard/wg0.conf: peers by name, latest
               handshake, bytes — public keys / endpoints / tunnel addresses are dropped ON THE GATE
  downloads    BLOCKED — needs a GitHub token for the private friends repo (none on this box yet); stub says so

Never prints invite codes, keys, key prefixes or IP addresses. JSON → $PLAYERS_OUT or ~/IRIS/state/vr_temple/players.json.
Temple host: $TEMPLE_HOST → ~/.iris_private.env → the gate's own DNAT target for :7777 (where friends actually land).
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HOME = Path.home()
SSH = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8"]
TEMPLE_KEY = HOME / ".ssh/id_ed25519_temple"
OUT = Path(os.environ.get("PLAYERS_OUT", HOME / "IRIS/state/vr_temple/players.json"))
TUNNEL_LIVE_S = 180   # WireGuard re-handshakes every ~2 min while traffic flows ⇒ newer than this = tunnel up now

# ── runs ON THE TEMPLE (stdin of `python3 -`): prints {"invites": [...], "since": unix, "events": [...]} ───────────
TEMPLE_PY = r'''
import json, re, subprocess
U = "/srv/vrtemple/home/.local/share/godot/app_userdata/VR Iris/server.cfg"
inv, cur, sect = {}, None, ""
for ln in open(U, encoding="utf-8"):
    s = ln.strip()
    if s.startswith("[") and s.endswith("]"): sect = s[1:-1]; cur = None; continue
    if sect != "invites": continue
    m = re.match(r'^([^=\s]+)\s*=\s*\{', s)
    if m: cur = {"pfx": m.group(1)[:4]}; inv[m.group(1)] = cur; continue
    m = re.match(r'^"(name|admin|revoked|made)"\s*:\s*(.+?),?$', s)
    if m and cur is not None:
        v = m.group(2).strip()
        cur[m.group(1)] = v.strip('"') if v.startswith('"') else (v == "true")
pfx = {}
for c in inv.values():
    pfx.setdefault(c.pop("pfx"), []).append(c.get("name", "?"))
def sh(a):
    return subprocess.run(a, capture_output=True, text=True).stdout
st = sh(["systemctl", "show", "vr-temple", "-p", "ActiveState", "-p", "ActiveEnterTimestamp"])
kv = dict(l.split("=", 1) for l in st.splitlines() if "=" in l)
start = 0.0
try: start = float(sh(["date", "-d", kv.get("ActiveEnterTimestamp", ""), "+%s"]).strip() or 0) if kv.get("ActiveEnterTimestamp") else 0.0
except ValueError: pass
ev = []
for ln in sh(["journalctl", "-u", "vr-temple", "--no-pager", "-o", "short-unix"]).splitlines():
    m = re.match(r"^(\d+(?:\.\d+)?) \S+ [^:]+: (\[net\] (?:welcome \d+ = .*|.* left))$", ln)
    if not m: continue
    t, msg = float(m.group(1)), m.group(2)
    k = re.search(r" key (\w{4})…", msg)
    who = None
    if k:
        names = pfx.get(k.group(1), [])
        who = names[0] if len(names) == 1 else None
        msg = msg.replace(k.group(0), "")
    msg = re.sub(r"\d+(\.\d+){3}", "<ip>", msg)               # (never: but a log_owner_ip line must not leak)
    ev.append({"t": t, "msg": msg, "invite": who})
print(json.dumps({"invites": list(inv.values()), "since": start,
                  "active": kv.get("ActiveState", "?"), "events": ev}))
'''

# ── runs ON WG-GATE: prints [{"name", "handshake", "rx", "tx"}] — no keys, endpoints or addresses ────────────────────
GATE_PY = r'''
import json, re, subprocess, glob, os
lab, name = {}, None
for ln in open("/etc/wireguard/wg0.conf"):
    s = ln.strip()
    if s.startswith("#") and not s.startswith("# peers"): name = s[1:].strip(); continue
    m = re.match(r"PublicKey\s*=\s*(\S+)", s)
    if m and name: lab[m.group(1)] = name; name = None
rows = subprocess.run(["wg", "show", "wg0", "dump"], capture_output=True, text=True).stdout.splitlines()[1:]
out = []
for r in rows:
    f = r.split("\t")
    if len(f) >= 7: out.append({"name": lab.get(f[0]), "handshake": int(f[4]), "rx": int(f[5]), "tx": int(f[6])})
rev = sorted(os.path.basename(p)[:-len(".conf.revoked")] for p in glob.glob("/root/peers/*.conf.revoked"))
print(json.dumps({"peers": out, "revoked": rev}))
'''


def _run(cmd: list[str], stdin: str = "", timeout: float = 40) -> str:
    try:
        return subprocess.run(cmd, input=stdin, capture_output=True, text=True, timeout=timeout).stdout
    except Exception:  # noqa: BLE001
        return ""


def _json(s: str):
    try:
        return json.loads(s)
    except ValueError:
        return None


def temple_host() -> str:
    if os.environ.get("TEMPLE_HOST"):
        return os.environ["TEMPLE_HOST"]
    try:
        for ln in (HOME / ".iris_private.env").read_text().splitlines():
            if ln.startswith("TEMPLE_HOST="):
                return ln.split("=", 1)[1].strip().strip('"')
    except OSError:
        pass
    m = re.search(r"dnat to (\d+(?:\.\d+){3}):7777", _run(SSH + ["wg-gate", "nft list ruleset"], timeout=20))
    return m.group(1) if m else ""


def downloads() -> dict:
    return {"status": "blocked", "total": None,
            "why": "no GitHub API token for the private friends repo on this box (release download_count needs one)"}


def parse_temple(d: dict, now: float) -> tuple[dict, dict]:
    """→ (whitelist part, online part) from the CT's redacted dump."""
    invites = sorted(d.get("invites", []), key=lambda c: str(c.get("name", "")).lower())
    since = float(d.get("since") or 0)
    last: dict[str, dict] = {}
    here: dict[str, dict] = {}
    for e in d.get("events", []):
        msg, t = e["msg"], float(e["t"])
        m = re.match(r"\[net\] welcome \d+ = (.+?) \((\w+)\)( \[admin\])?(?: shown as \"(.*)\")?$", msg)
        if m:
            name, kind, nick = m.group(1), m.group(2), m.group(4)
            inv = e.get("invite") or re.sub(r" \((remote|\d+)\)$", "", name)
            last[inv] = {"t": t, "what": "joined", "kind": kind}
            if t >= since:
                here[name] = {"invite": inv, "kind": kind, "since": t, **({"shown_as": nick} if nick else {})}
            continue
        m = re.match(r"\[net\] (.+) left$", msg)
        if m:
            p = here.pop(m.group(1), None) if t >= since else None
            inv = p["invite"] if p else re.sub(r" \((remote|\d+)\)$", "", m.group(1))
            last[inv] = {"t": t, "what": "left", **({"kind": last[inv]["kind"]} if inv in last and "kind" in last[inv] else {})}
    rows = []
    for c in invites:
        n = str(c.get("name", "?"))
        ls = last.get(n)
        rows.append({"name": n, "admin": bool(c.get("admin")), "revoked": bool(c.get("revoked")), "made": c.get("made"),
                     "last_seen": iso(ls["t"]) if ls else None, "last_seen_ago": ago(now - ls["t"]) if ls else None,
                     "last_event": ls["what"] if ls else None, "last_kind": (ls or {}).get("kind")})
    live = [r for r in rows if not r["revoked"]]
    players = [{"name": k, **v, "since": iso(v["since"])} for k, v in here.items() if v["kind"] != "bot"]
    bots = sorted(k for k, v in here.items() if v["kind"] == "bot")
    wl = {"invites_total": len(live), "invites_revoked": len(rows) - len(live), "invites": rows}
    on = {"count": len(players), "players": players, "bots": bots,
          "server_up_since": iso(since) if since else None, "server_state": d.get("active")}
    return wl, on


def parse_gate(d: dict, now: float) -> dict:
    peers = []
    for p in d.get("peers", []):
        hs = int(p.get("handshake") or 0)
        peers.append({"name": p.get("name") or "(unlabelled)", "last_handshake": iso(hs) if hs else None,
                      "last_handshake_ago": ago(now - hs) if hs else "never",
                      "tunnel_up": bool(hs) and now - hs < TUNNEL_LIVE_S, "rx_bytes": p.get("rx", 0), "tx_bytes": p.get("tx", 0)})
    peers.sort(key=lambda p: p["name"].lower())
    return {"approved": len(peers), "up_now": sum(p["tunnel_up"] for p in peers), "peers": peers,
            "revoked": d.get("revoked", [])}


def iso(t: float) -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(t))


def ago(s: float) -> str:
    s = max(0, int(s))
    return f"{s}s" if s < 120 else f"{s // 60}m" if s < 7200 else f"{s // 3600}h" if s < 172800 else f"{s // 86400}d"


def collect() -> dict:
    now = time.time()
    th = temple_host()
    out: dict = {"at": iso(now), "downloads": downloads()}
    t = _json(_run(SSH + ["-i", str(TEMPLE_KEY), "-o", "IdentitiesOnly=yes", f"root@{th}", "python3 -"], TEMPLE_PY)) if th else None
    if t is None:
        out["whitelisted"], out["online"] = {"error": "temple unreachable" if th else "no temple host"}, {"error": "temple unreachable"}
    else:
        out["whitelisted"], out["online"] = parse_temple(t, now)
    g = _json(_run(SSH + ["wg-gate", "python3 -"], GATE_PY))
    out["tunnel"] = parse_gate(g, now) if g is not None else {"error": "wg-gate unreachable"}
    return out


def summary(d: dict) -> str:
    wl, on, tu, dl = d["whitelisted"], d["online"], d["tunnel"], d["downloads"]
    L = [f"players @ {d['at']}",
         f"  downloads   : {dl['status'].upper()} — {dl['why']}" if dl.get("status") == "blocked" else f"  downloads   : {dl.get('total')}"]
    if "error" in wl:
        L.append(f"  invites     : ? ({wl['error']})")
    else:
        L.append(f"  invites     : {wl['invites_total']} active" + (f" (+{wl['invites_revoked']} revoked)" if wl["invites_revoked"] else ""))
        for r in wl["invites"]:
            seen = f"last {r['last_event']} {r['last_seen_ago']} ago ({r['last_kind']})" if r["last_seen"] else "not seen in the log"
            L.append(f"      {r['name']:<14}{' admin' if r['admin'] else '      '}{' REVOKED' if r['revoked'] else ''}  {seen}")
    if "error" in tu:
        L.append(f"  tunnel      : ? ({tu['error']})")
    else:
        L.append(f"  tunnel      : {tu['approved']} approved peer(s), {tu['up_now']} up now"
                 + (f" · revoked: {', '.join(tu['revoked'])}" if tu["revoked"] else ""))
        for p in tu["peers"]:
            L.append(f"      {p['name']:<14} handshake {p['last_handshake_ago']}{' ago' if p['last_handshake'] else ''}"
                     f"{'  ← UP' if p['tunnel_up'] else ''}")
    if "error" in on:
        L.append(f"  online now  : ? ({on['error']})")
    else:
        who = ", ".join(f"{p['name']} ({p['kind']})" for p in on["players"]) or "nobody"
        L.append(f"  online now  : {on['count']} — {who}" + (f" · bots: {', '.join(on['bots'])}" if on["bots"] else "")
                 + f"  [server {on['server_state']} since {on['server_up_since']}]")
    return "\n".join(L)


def selftest() -> int:
    now = 1_800_000_000.0
    ok = True

    def t(name: str, cond: bool, info: str = "") -> None:
        nonlocal ok
        ok &= cond
        print(f"{'PASS' if cond else 'FAIL'} {name}{'' if cond else '  ' + info}")
    dump = {"since": now - 3600, "active": "active",
            "invites": [{"name": "Iris", "admin": True, "revoked": False, "made": "2026-10-23T11:12:10"},
                        {"name": "Bee", "admin": False, "revoked": False, "made": "2026-11-01T00:00:00"},
                        {"name": "Old", "admin": False, "revoked": True, "made": "2026-10-25T00:00:00"}],
            "events": [{"t": now - 9000, "msg": "[net] welcome 5 = Bee (vr)", "invite": "Bee"},
                       {"t": now - 8000, "msg": "[net] Bee left", "invite": None},
                       {"t": now - 600, "msg": "[net] welcome 7 = Iris (bot) [admin]", "invite": "Iris"},
                       {"t": now - 500, "msg": "[net] welcome 9 = Zeke (remote) (desktop) shown as \"zz\"", "invite": "Zeke"},
                       {"t": now - 400, "msg": "[net] welcome 11 = Bee (vr)", "invite": "Bee"},
                       {"t": now - 100, "msg": "[net] Bee left", "invite": None}]}
    wl, on = parse_temple(dump, now)
    t("P1 revoked invites are counted apart", wl["invites_total"] == 2 and wl["invites_revoked"] == 1, str(wl))
    t("P2 online = welcomed since start minus left, bots apart",
      on["count"] == 1 and on["players"][0]["name"] == "Zeke (remote)" and on["bots"] == ["Iris"], str(on))
    t("P3 nickname kept, invite mapped", on["players"][0].get("shown_as") == "zz" and on["players"][0]["invite"] == "Zeke", str(on))
    bee = next(r for r in wl["invites"] if r["name"] == "Bee")
    t("P4 last seen = newest event per invite", bee["last_event"] == "left" and bee["last_seen_ago"] == "100s", str(bee))
    old = next(r for r in wl["invites"] if r["name"] == "Old")
    t("P5 never-seen invite says so", old["last_seen"] is None, str(old))
    g = parse_gate({"peers": [{"name": "Bee", "handshake": int(now - 30), "rx": 1, "tx": 2},
                              {"name": None, "handshake": 0, "rx": 0, "tx": 0}], "revoked": ["iris-test"]}, now)
    t("P6 tunnel: up-now from handshake age, unlabelled + never shown",
      g["approved"] == 2 and g["up_now"] == 1 and g["peers"][0]["name"] == "(unlabelled)"
      and g["peers"][0]["last_handshake_ago"] == "never", str(g))
    s = summary({"at": iso(now), "downloads": downloads(), "whitelisted": wl, "online": on, "tunnel": g})
    t("P7 summary has no IP- or code-shaped text",
      not re.search(r"\d+(\.\d+){3}|[A-Z0-9]{6}-[A-Z0-9]{6}", s), s)
    t("P8 temple-side redaction drops the key prefix and addresses", _redact_check(), "")
    return 0 if ok else 1


def _redact_check() -> bool:
    """Run the CT snippet's event regex locally on a synthetic line (built at runtime, no literal code shapes)."""
    pfx = "".join(["Q", "7", "R", "2"])
    line = f"[net] welcome 3 = Bee (vr) key {pfx}…"
    k = re.search(r" key (\w{4})…", line)
    red = line.replace(k.group(0), "") if k else line
    return pfx not in red and red == "[net] welcome 3 = Bee (vr)"


def main(argv: list[str]) -> int:
    if argv[:1] == ["selftest"]:
        return selftest()
    d = collect()
    try:
        OUT.parent.mkdir(parents=True, exist_ok=True)
        tmp = OUT.with_suffix(".tmp")
        tmp.write_text(json.dumps(d, indent=1))
        tmp.replace(OUT)
    except OSError as e:
        print(f"(could not write {OUT}: {type(e).__name__})", file=sys.stderr)
    print(json.dumps(d, indent=1) if "--json" in argv else summary(d) + f"\n  json        : {OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

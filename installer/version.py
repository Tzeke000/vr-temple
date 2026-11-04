#!/usr/bin/env python3
"""THE VR Iris version — one source of truth (bugpass-1104).

The 11-04 release: the app version was the build DATE (26.11.4), the release tag was picked by hand, and they collided — the
build that said "26.11.3" went out as v26.11.4, so the next one had to be tagged v26.11.4.2. Now:

  version = YY.M.D.N   the export date + a build counter (N ≥ 1, the next free one for that day)
  stamp   writes it to <project>/build_version.txt (git-ignored) right before an export — it rides INSIDE the .pck (the
          *.txt include filter); the game shows it (Settings, the F9 panel, diagnostics, the log's "[version]" line), the
          installer reads it back OUT of the .pck (build_installer.sh), and the release tag is "v" + it
  refuses a version that is already a tag (the release repo's tags on GitHub + local tags) or was already stamped once
  (the local record: two exports on one night never share a number even before either is tagged)

  version.py next [--date YYYY-MM-DD]       the next free version (prints it, records nothing)
  version.py stamp PROJECT [--date …]       next → PROJECT/build_version.txt + the record; prints it
  version.py check VERSION                  exit 0 = a well-formed version that is NOT a tag yet; 1 = taken / malformed
  version.py tag BUILD_DIR                  the release tag for an exported build ("v" + BUILD_DIR/version.txt), checked
  version.py taken                          every version already used (tags + record), one per line

env: VR_RELEASE_REPO (default /data/projects/vr_iris/release_repo) · VR_VERSION_RECORD (default
     /data/projects/vr_iris/versions_used.txt) · VR_VERSION_TAGS="v1 v2 …" replaces the git lookup (tests) ·
     VR_VERSION_OFFLINE=1 = use local tags only when GitHub can't be reached (else that is an error: a guess could collide)
"""
import datetime
import os
import re
import subprocess
import sys

RE = re.compile(r"^(\d{1,2})\.(\d{1,2})\.(\d{1,2})\.(\d{1,4})$")          # YY.M.D.N — also a valid Windows file version
REPO = os.environ.get("VR_RELEASE_REPO", "/data/projects/vr_iris/release_repo")
RECORD = os.environ.get("VR_VERSION_RECORD", "/data/projects/vr_iris/versions_used.txt")


class Err(Exception):
    pass


def norm(tag):
    """'v26.11.4' / '26.11.4.2' → a 4-tuple. A 3-part (date-only, pre-1104) tag counts as build 1 of its day."""
    t = tag.strip()
    t = t[1:] if t[:1] in "vV" else t
    p = t.split(".")
    if not all(x.isdigit() for x in p) or len(p) not in (3, 4):
        return None
    n = [int(x) for x in p]
    return tuple(n) if len(n) == 4 else tuple(n + [1])


def fmt(t):
    return "%d.%d.%d.%d" % t


def tags():
    if "VR_VERSION_TAGS" in os.environ:
        return os.environ["VR_VERSION_TAGS"].split()
    out = []
    try:
        r = subprocess.run(["git", "-C", REPO, "ls-remote", "--tags", "origin"], capture_output=True, text=True, timeout=30)
        ok = r.returncode == 0
        if ok:
            out += [l.split("refs/tags/", 1)[1].removesuffix("^{}") for l in r.stdout.splitlines() if "refs/tags/" in l]
    except (OSError, subprocess.TimeoutExpired):
        ok = False
    if not ok and os.environ.get("VR_VERSION_OFFLINE") != "1":
        raise Err("can't read the release tags from GitHub (git -C %s ls-remote) — VR_VERSION_OFFLINE=1 to use local tags only" % REPO)
    try:
        r = subprocess.run(["git", "-C", REPO, "tag", "-l"], capture_output=True, text=True, timeout=10)
        out += r.stdout.split()
    except OSError:
        pass
    return out


def recorded():
    try:
        with open(RECORD) as f:
            return [l.split()[0] for l in f if l.strip() and not l.startswith("#")]
    except FileNotFoundError:
        return []


def taken(with_record=True):
    s = {norm(t) for t in tags()}
    if with_record:
        s |= {norm(t) for t in recorded()}
    s.discard(None)
    return s


def next_version(day=None):
    d = day or datetime.date.today()
    base = (d.year % 100, d.month, d.day)
    used = [t[3] for t in taken() if t[:3] == base]
    return fmt(base + (max(used, default=0) + 1,))


def check(v):
    """'' = fine, else why not"""
    if not RE.match(v.strip()):
        return "%r isn't a version (YY.M.D.N, e.g. 26.11.4.3)" % v
    if norm(v) in taken(with_record=False):
        return "v%s is already a release tag — export again (vr.sh deploy stamps the next number)" % v.strip()
    return ""


def main(a):
    day = None
    if "--date" in a:
        i = a.index("--date")
        day = datetime.date.fromisoformat(a[i + 1])
        a = a[:i] + a[i + 2:]
    cmd = a[0] if a else ""
    if cmd == "next":
        print(next_version(day))
    elif cmd == "stamp" and len(a) == 2:
        v = next_version(day)
        why = check(v)
        if why:
            raise Err(why)
        with open(os.path.join(a[1], "build_version.txt"), "w") as f:
            f.write(v + "\n")
        os.makedirs(os.path.dirname(RECORD) or ".", exist_ok=True)
        with open(RECORD, "a") as f:
            f.write("%s\t%s\t%s\n" % (v, datetime.datetime.now().isoformat(timespec="seconds"), os.path.abspath(a[1])))
        print(v)
    elif cmd == "check" and len(a) == 2:
        why = check(a[1])
        if why:
            print("✗ " + why)
            return 1
        print("✓ %s is free" % a[1])
    elif cmd == "tag" and len(a) == 2:
        try:
            v = open(os.path.join(a[1], "version.txt")).read().strip()
        except FileNotFoundError:
            raise Err("no %s/version.txt — this build wasn't exported by vr.sh deploy (version.py stamp)" % a[1])
        why = check(v)
        if why:
            raise Err(why)
        print("v" + v)
    elif cmd == "taken":
        for t in sorted(taken()):
            print(fmt(t))
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Err as e:
        print("✗ " + str(e), file=sys.stderr)
        sys.exit(1)

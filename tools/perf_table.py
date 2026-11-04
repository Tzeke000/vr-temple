#!/usr/bin/env python3
"""HOW IT RUNS ON WHAT (perf-1104) — the temple server's opt-in performance reports → a markdown table.
  python3 tools/perf_table.py FILE [FILE ...]        (perf_reports.jsonl, + perf_reports.1.jsonl for the older half)
  python3 tools/perf_table.py --selftest             (vr.sh unit runs this)
FILE = what project/scripts/perf_report.gd appends on the server (user://perf_reports.jsonl in the temple's user dir; pulling
it off the temple CT is Iris's job, not this script's). One line per report, whitelisted keys only + "day".
Prints, grouped by GPU × preset (most reports first): n, VR share, avg FPS (mean of the reports), 1 %-low FPS (median),
world-ready load time (median s), first frame (median s), crash/hang rate (how the PREVIOUS session ended), auto-quality
steps (mean of the lowest level reached). A second table by renderer + OS family. Bad lines are counted, never fatal."""
import json, sys, statistics
from collections import defaultdict

def load(paths):
    rows, bad = [], 0
    for p in paths:
        try:
            fh = open(p, encoding="utf-8")
        except OSError as e:
            print(f"(can't read {p}: {e.strerror})", file=sys.stderr); continue
        with fh:
            for line in fh:
                line = line.strip()
                if not line: continue
                try:
                    d = json.loads(line)
                except ValueError:
                    bad += 1; continue
                if isinstance(d, dict) and int(d.get("v", 0) or 0) >= 1: rows.append(d)
                else: bad += 1
    return rows, bad

def _num(rows, k, ok=lambda x: True):
    out = []
    for r in rows:
        v = r.get(k)
        if isinstance(v, (int, float)) and not isinstance(v, bool) and ok(v): out.append(float(v))
    return out

def _fmt(x, nd=0, unit=""):
    return "—" if x is None else (f"{x:.{nd}f}{unit}")

def _med(xs): return statistics.median(xs) if xs else None
def _mean(xs): return statistics.fmean(xs) if xs else None

def _cell(s):   # a markdown-safe cell
    return str(s).replace("|", "/").strip() or "?"

def summarise(rows, key):
    groups = defaultdict(list)
    for r in rows: groups[key(r)].append(r)
    out = []
    for g, rs in groups.items():
        fps = _num(rs, "fps_avg", lambda v: v > 0); p1 = _num(rs, "fps_p1", lambda v: v > 0)
        ready = _num(rs, "world_ready_s", lambda v: v >= 0); first = _num(rs, "first_frame_s", lambda v: v >= 0)
        ends = [str(r.get("last_session", "ok")) for r in rs]
        crash = sum(e == "crash" for e in ends); hang = sum(e == "hang" for e in ends)
        vr = sum(bool(r.get("headset")) for r in rs)
        q = _num(rs, "quality_level_max")
        out.append({"group": g, "n": len(rs), "vr": vr, "fps": _mean(fps), "p1": _med(p1), "ready": _med(ready), "first": _med(first),
                    "crash": crash, "hang": hang, "q": _mean(q)})
    out.sort(key=lambda d: (-d["n"], str(d["group"])))
    return out

def table(rows):
    if not rows: return "_no reports yet_\n"
    L = ["### How it runs on what — by GPU × preset", "",
         "| GPU | preset | n | VR | avg FPS | 1 % low | world ready (s) | first frame (s) | crash / hang | auto-quality steps |",
         "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|"]
    for d in summarise(rows, lambda r: (_cell(r.get("gpu") or "unknown GPU"), _cell(r.get("preset") or "?"))):
        gpu, preset = d["group"]
        cr = f"{(d['crash'] + d['hang']) / d['n'] * 100:.0f} % ({d['crash']}/{d['hang']})"
        L.append(f"| {gpu} | {preset} | {d['n']} | {d['vr']} | {_fmt(d['fps'])} | {_fmt(d['p1'])} | {_fmt(d['ready'], 1)} | {_fmt(d['first'], 1)} | {cr} | {_fmt(d['q'], 1)} |")
    L += ["", "### By renderer × OS", "", "| renderer | OS | n | avg FPS | 1 % low | world ready (s) | crash / hang |", "|---|---|---:|---:|---:|---:|---:|"]
    for d in summarise(rows, lambda r: (_cell(r.get("renderer") or "?"), _cell(str(r.get("os") or "?").split(" ")[0]))):
        ren, osf = d["group"]
        L.append(f"| {ren} | {osf} | {d['n']} | {_fmt(d['fps'])} | {_fmt(d['p1'])} | {_fmt(d['ready'], 1)} | {d['crash']}/{d['hang']} |")
    days = sorted(str(r.get("day")) for r in rows if r.get("day"))
    L += ["", f"{len(rows)} reports" + (f", {days[0]} … {days[-1]}" if days else "") + "."]
    return "\n".join(L) + "\n"

def selftest():
    import tempfile, os
    fails = 0
    def t(name, ok, d=""):
        nonlocal fails
        print(("PASS " if ok else "FAIL ") + name + (f"  — {d}" if d else "")); fails += 0 if ok else 1
    reps = [
        {"v": 1, "gpu": "NVIDIA GeForce RTX 3060", "preset": "high", "fps_avg": 90.0, "fps_p1": 70.0, "world_ready_s": 14.0, "first_frame_s": 2.0, "headset": True, "last_session": "ok", "quality_level_max": 0, "renderer": "vulkan", "os": "Windows 10.0.22631", "day": "2026-11-04"},
        {"v": 1, "gpu": "NVIDIA GeForce RTX 3060", "preset": "high", "fps_avg": 80.0, "fps_p1": 50.0, "world_ready_s": 16.0, "first_frame_s": 3.0, "headset": True, "last_session": "crash", "quality_level_max": 2, "renderer": "vulkan", "os": "Windows 10.0.22631", "day": "2026-11-05"},
        {"v": 1, "gpu": "AMD Radeon RX 6600", "preset": "medium", "fps_avg": 60.0, "fps_p1": 40.0, "world_ready_s": 20.0, "headset": False, "last_session": "hang", "renderer": "d3d12", "os": "Windows 10.0.19045", "day": "2026-11-05"},
        {"v": 1, "gpu": "Intel(R) UHD | Graphics", "preset": "low", "fps_avg": 25.0, "headset": False, "renderer": "vulkan", "os": "Windows 10.0.19045"},
    ]
    with tempfile.TemporaryDirectory() as d:
        a, b = os.path.join(d, "perf_reports.jsonl"), os.path.join(d, "perf_reports.1.jsonl")
        with open(a, "w") as f:
            for r in reps[:3]: f.write(json.dumps(r) + "\n")
            f.write("not json\n{\"v\": 0}\n\n")
        with open(b, "w") as f: f.write(json.dumps(reps[3]) + "\n")
        rows, bad = load([a, b, os.path.join(d, "missing.jsonl")])
        t("T1 reads both files (current + rotated), skips bad lines + a missing file", len(rows) == 4 and bad == 2, f"{len(rows)} rows, {bad} bad")
        md = table(rows)
        line = next((l for l in md.splitlines() if l.startswith("| NVIDIA GeForce RTX 3060 | high |")), "")
        cells = [c.strip() for c in line.strip("|").split("|")]
        t("T2 one row per GPU × preset, n counted, most reports first", md.index("RTX 3060") < md.index("RX 6600") and cells[2:4] == ["2", "2"], line)
        t("T3 avg FPS = mean (85), 1 % low = median (60), load = median (15.0 s), first frame 2.5", cells[4:8] == ["85", "60", "15.0", "2.5"], str(cells))
        t("T4 crash/hang rate from last_session (1 of 2 = 50 %), auto-quality steps mean 1.0", cells[8] == "50 % (1/0)" and cells[9] == "1.0", str(cells[8:]))
        rx = next((l for l in md.splitlines() if "RX 6600" in l), "")
        t("T5 a hang counts (RX 6600: 100 % (0/1)), missing fields print —", "100 % (0/1)" in rx and "| — |" in md, rx)
        t("T6 a '|' in a GPU name can't break the table", "Intel(R) UHD / Graphics" in md)
        t("T7 renderer × OS table + the day span", "| vulkan | Windows | 3 |" in md and "| d3d12 | Windows | 1 |" in md and "2026-11-04 … 2026-11-05" in md)
        t("T8 no reports → says so", table([]).startswith("_no reports"))
    print("perf_table selftest: %d fail(s)" % fails)
    return fails

if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]: sys.exit(1 if selftest() else 0)
    if len(sys.argv) < 2: print(__doc__); sys.exit(2)
    rows, bad = load(sys.argv[1:])
    sys.stdout.write(table(rows))
    if bad: print(f"\n({bad} unreadable line(s) skipped)")

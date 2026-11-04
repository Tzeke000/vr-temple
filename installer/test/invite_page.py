#!/usr/bin/env python3
"""THE INVITE PAGE says where the invite comes from (perf-1104, Zeke's hotspot test) — a text + layout check of
iris_setup.nsi's InvitePage (no Windows needed; `vr.sh installer test` on win101 takes the real stills).
  python3 installer/test/invite_page.py [iris_setup.nsi]
PASS lines: IP1 says who sends the file + its name + where to put it · IP2 Browse is a full-width button ABOVE the key box ·
IP3 controls don't overlap and fit the 140-dialog-unit page · IP4 the key box keeps the focus (Enter = Next, never Browse) ·
IP5 with no file found the page says so and points at Browse."""
import re, sys, os
nsi = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "iris_setup.nsi")
src = open(nsi, encoding="utf-8").read()
fn = re.search(r"^Function InvitePage\n(.*?)^FunctionEnd", src, re.S | re.M).group(1)
show = re.search(r"^Function ShowBundle\n(.*?)^FunctionEnd", src, re.S | re.M).group(1)
ok = lambda c, name, d="": print(("PASS " if c else "FAIL ") + name + (f"  — {d}" if d else ""))
ctl = []   # (kind, x, y, w, h, text, order)
for i, m in enumerate(re.finditer(r'\$\{NSD_Create(\w+)} (\S+) (\d+)u? (\S+) (\d+)u "([^"]*)"', fn)):
    ctl.append((m.group(1), m.group(2), int(m.group(3)), m.group(4), int(m.group(5)), m.group(6), i))
first = ctl[0][5] if ctl else ""
ok("Zeke sends you" in first and ".irisinvite" in first and "same folder as this Setup" in first and "Browse" in first,
   "IP1 the first line says who sends the invite file, its name and where to put it", first[:120])
btn = [c for c in ctl if c[0] == "Button"]; keybox = [c for c in ctl if c[0] == "Text" and "$Key" in c[5]]
ok(len(btn) == 1 and btn[0][1] == "0" and btn[0][3] == "100%" and btn[0][4] >= 18 and "Browse" in btn[0][5] and keybox and btn[0][2] < keybox[0][2],
   "IP2 Browse = one full-width, tall button, above the key box", str(btn))
spans = sorted((c[2], c[2] + c[4], c[0], c[5][:20]) for c in ctl)
over = [(a, b) for a, b in zip(spans, spans[1:]) if b[0] < a[1]]
ok(not over and spans[-1][1] <= 140, "IP3 no overlapping rows, all inside the page (bottom %du ≤ 140u)" % spans[-1][1], str(over))
ok("${NSD_SetFocus} $KeyField" in fn and "OnLoadBundle" in fn, "IP4 focus stays on the key box (Enter = Next; Browse is a click)")
ok(re.search(r'\$\{Else\}\s*\$\{NSD_SetText\} \$BundleLabel "No invite file found next to Setup[^"]*Browse', show) is not None,
   "IP5 no file found ⇒ the page says so and points at Browse")

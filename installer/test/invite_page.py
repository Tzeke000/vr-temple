#!/usr/bin/env python3
"""THE INVITE PAGE says where the invite comes from (perf-1104, Zeke's hotspot test) — a text + layout check of
iris_setup.nsi's InvitePage (no Windows needed; `vr.sh installer test` on win101 takes the real stills).
  python3 installer/test/invite_page.py [iris_setup.nsi]
PASS lines: IP1 says who sends the file + its name + where to put it · IP2 Browse is a full-width button ABOVE the key box ·
IP3 controls don't overlap and fit the 140-dialog-unit page · IP4 the key box keeps the focus (Enter = Next, never Browse) ·
IP5 with no file found the page says so and points at Browse · IP6 (invitepage-1104) a valid invite in Downloads is offered
("Found NAME.irisinvite in your Downloads folder — use it?" + a Use it button beside it) · IP7 no tracked name in the friend-facing
invite text (the welcome + invite page say "the person who invited you")."""
import re, sys, os
nsi = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "iris_setup.nsi")
src = open(nsi, encoding="utf-8").read()
fn = re.search(r"^Function InvitePage\n(.*?)^FunctionEnd", src, re.S | re.M).group(1)
show = re.search(r"^Function ShowBundle\n(.*?)^FunctionEnd", src, re.S | re.M).group(1)
ok = lambda c, name, d="": print(("PASS " if c else "FAIL ") + name + (f"  — {d}" if d else ""))
ctl = []   # (kind, x, y, w, h, text, order)
for i, m in enumerate(re.finditer(r'\$\{NSD_Create(\w+)} (\S+) (\d+)u? (\S+) (\d+)u "([^"]*)"', fn)):
    pre = fn[:m.start()]   # which branch of an ${If}/${Else} it's in ("" = always drawn): the branches never draw together
    br = "else" if pre.rfind("${Else}") > max(pre.rfind("${If}"), pre.rfind("${EndIf}")) else \
         "if" if pre.rfind("${If}") > pre.rfind("${EndIf}") else ""
    ctl.append((m.group(1), m.group(2), int(m.group(3)), m.group(4), int(m.group(5)), m.group(6), i, br))
first = ctl[0][5] if ctl else ""
ok("the person who invited you" in first and "Zeke" not in first and ".irisinvite" in first and "same folder as this Setup" in first and "Browse" in first,
   "IP1 the first line says who sends the invite file, its name and where to put it", first[:120])
btn = [c for c in ctl if c[0] == "Button" and "Browse" in c[5]]; keybox = [c for c in ctl if c[0] == "Text" and "$Key" in c[5]]
ok(len(btn) == 1 and btn[0][1] == "0" and btn[0][3] == "100%" and btn[0][4] >= 18 and "Browse" in btn[0][5] and keybox and btn[0][2] < keybox[0][2],
   "IP2 Browse = one full-width, tall button, above the key box", str(btn))
pct = lambda v: float(v.rstrip("%u")) if v.endswith("%") else None
def xs(c):   # x span in % of the page (every control on this page is placed in %, or at 0)
    x = pct(c[1]) if c[1].endswith("%") else 0.0
    return x, x + pct(c[3])
spans = sorted((c[2], c[2] + c[4], c[0], c[5][:20], xs(c), c[7]) for c in ctl)
over = [(a[:4], b[:4]) for a in spans for b in spans if a < b and b[0] < a[1] and a[0] < b[1]
        and b[4][0] < a[4][1] and a[4][0] < b[4][1]
        and {a[5], b[5]} != {"if", "else"}]
ok(not over and spans[-1][1] <= 140, "IP3 no overlapping rows, all inside the page (bottom %du ≤ 140u)" % spans[-1][1], str(over))
ok("${NSD_SetFocus} $KeyField" in fn and "OnLoadBundle" in fn, "IP4 focus stays on the key box (Enter = Next; Browse is a click)")
ok(re.search(r'\$\{Else\}\s*\$\{NSD_SetText\} \$BundleLabel "No invite file found next to Setup[^"]*Browse', show) is not None,
   "IP5 no file found ⇒ the page says so and points at Browse")
off = [c for c in ctl if c[0] == "Button" and c[5] == "Use it"]
offer_lbl = re.search(r'\$\{ElseIf\} \$Offer != ""\s*\$\{GetFileName\} \$Offer \$0\s*\$\{NSD_SetText\} \$BundleLabel "Found \$0 in your Downloads folder — use it\?"', show)
dl = re.search(r"^Function FindDownloadsBundle\n(.*?)^FunctionEnd", src, re.S | re.M)
dl = dl.group(1) if dl else ""
ok(len(off) == 1 and offer_lbl is not None and "{374DE290-123F-4565-9164-39C4925E467B}" in dl and "$PROFILE\\Downloads" in dl
   and '"invite" "format"' in dl and "GetFileTime" in dl and "$Kept == 1" in dl and "OnUseOffer" in fn,
   "IP6 Downloads: the shell's Downloads folder (or %USERPROFILE%\\Downloads), newest VALID invite, not over a loaded/kept one, "
   "offered with a Use it button", str(off))
welcome = re.search(r'MUI_WELCOMEPAGE_TEXT "([^"]*)"', src).group(1)
ok("the person who invited you" in welcome and "Zeke" not in welcome and "ZEKE" not in welcome and "Zeke" not in first,
   "IP7 the welcome + invite page name no one: 'the person who invited you'")

# LUMEN game icon (lumen-rename-1107)

**Source:** `gose-core-mark.svg` — copied byte-for-byte from Zeke's own repo
github.com/Tzeke000/GOSE-gaming-operating-system-emulator, `gui/mockup/assets/brand/gose-core-mark.svg`
(last changed in commit 4ee451e8b48cd61a989dea54a5d340b9a48b44d6). Zeke 11-05: use the exact GOSE Core icon as the game icon.
**Licence:** that repo has NO licence file (GitHub reports none) — it is Zeke's own work, all rights his; used here at
his direction in his own game. Don't redistribute the mark separately from the game without asking him.
(The repo's `gose-core-mark.png` is a DIFFERENT painted artwork — not used; the SVG is the one he named.)

**Renders** (`lumen_<N>.png` 16…1024, `lumen.ico` = 16/24/32/48/64/128/256, `../lumen_icon.png` = 256 for
project.godot `config/icon` / the window + Linux icon): Godot's SVG rasterizer (ThorVG) draws the shapes, but it
over-blurs the SVG's `feGaussianBlur` glow, so the glow is composited exactly per the SVG filter instead
(blur σ = 2.2 user units, then feMerge(blur, source)) from three filter-free layers:

    python3 -I layers.py gose-core-mark.svg OUT          # 3 layer SVGs without the filter
    godot --headless --script render_layers.gd -- OUT    # each layer → 2048 px PNG
    python3 -I compose.py OUT                            # glow + composite → master + sizes + .ico (Pillow)

This folder has a `.gdignore`: Godot doesn't import it; the Windows exporter reads `lumen.ico` straight from disk
(export_presets.cfg `application/icon`).

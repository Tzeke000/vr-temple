# props/att_scope_lpvo — rail attachment: the 1-6x LPVO ("SCOPE 1-6x LPVO", kind scope_lpvo) (attach9b-1124, DK-9B attachments)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the 1-6x LPVO (kind scope_lpvo) | `att_scope_lpvo.glb` | "SIG Sauer TANGO6T 1-6x24mm Scope (Low-Poly)" by GoldbergR | https://sketchfab.com/3d-models/sig-sauer-tango6t-1-6x24mm-scope-low-poly-38a1982c0ee54bb2af5fb5430b623b37 | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | By Iris 2026-11-24 (downloaded, licence checked) + an attach9b helper: scaled to 26.0 cm (a TANGO6T 1-6x24's real length, 10.24 in), glass removed (the game draws its own zoomed lens there), 5 colour materials merged to 3 (nearest colour), 2,801 faces. Nothing else edited. |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9b/run.sh scope_tango6t`
  (headless Blender, config `tools/attach9b/attach.json`; the source GLB is not in git: assets_incoming/attach9b/scope_tango6t/).
- Every number the game uses (lens / obj, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd KINDS_B9).

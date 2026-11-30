# props/att_scope_long — rail attachment: the 8x slot ("SCOPE 8x LONG", kind scope_long) (attach9b-1124, DK-9B attachments)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the 8x slot ("SCOPE 8x LONG", kind scope_long) | `att_scope_long.glb` | "Leupold Mark 4 Scope (Low-Poly)" by GoldbergR | https://sketchfab.com/3d-models/leupold-mark-4-scope-low-poly-f49c7d0b9613492ca19e327528d8fad0 | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | By Iris 2026-11-24 (downloaded, licence checked) + an attach9b helper: turned so its axis is −Z, scaled to 33.3 cm (a Mark 4 LR/T-class scope's real length), glass removed (the game draws its lens), 1,232 faces, 2 materials. Nothing else edited. |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9b/run.sh scope_leupold`
  (headless Blender, config `tools/attach9b/attach.json`; the source GLB is not in git: assets_incoming/attach9b/scope_leupold/).
- Every number the game uses (lens / emitter / muzzle, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd KINDS_B9).

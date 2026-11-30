# props/att_peq — rail attachment: the IR laser ("IR LASER (PEQ)", kind peq) (attach9b-1124, DK-9B attachments)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the IR laser ("IR LASER (PEQ)", kind peq) | `att_peq.glb` | "low-poly AN/PEQ 15" by D_U | https://sketchfab.com/3d-models/low-poly-anpeq-15-522f6a04c34946dbb168022187645c1a | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | By Iris 2026-11-24 (downloaded, licence checked) + an attach9b helper: turned so its emitters face −Z, scaled to 120 mm long (the real AN/PEQ-15: 120 × 71 × 41 mm, L3Harris spec sheet), decimated 3,552 → 3,000 faces, 2 materials. Nothing else edited. |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9b/run.sh peq15_du1701`
  (headless Blender, config `tools/attach9b/attach.json`; the source GLB is not in git: assets_incoming/attach9b/peq15_du1701/).
- Every number the game uses (lens / emitter / muzzle, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd KINDS_B9).

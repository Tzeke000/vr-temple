# props/sight_holo_xps — rail attachment: the holographic sight "HOLO-2" (kind holo_xps) (attach9c-1124, DK-9B attachments round 2)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the holographic sight "HOLO-2" (kind holo_xps) | `sight_holo_xps.glb` | "EOTech XPS2-1 holographic scope" by 3DGunsmith (https://sketchfab.com/3DGunsmith) | https://sketchfab.com/3d-models/eotech-xps2-1-holographic-scope-85bafd78f4ca4b8c85d8cc63637cd37d | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | Downloaded by Iris 2026-11-24 (licence checked: SOURCE.json) + the attach9c helper: the lens-cap cord dropped, scaled to 96.5 mm long (the real XPS2: 3.8 in), the glass removed (the game draws its own reticle), decimated 6,535 → 3,000 faces, the maker's logo on the left side painted over. |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9c/run.sh`
  (headless Blender, config `tools/attach9c/attach.json`; the source GLB is not in git).
- Every number the game uses (lens / emitter, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd).

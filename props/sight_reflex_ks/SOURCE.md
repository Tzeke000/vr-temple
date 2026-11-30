# props/sight_reflex_ks — rail attachment: the reflex sight "REFLEX KS" (kind reflex_ks) (attach9c-1124, DK-9B attachments round 2)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the reflex sight "REFLEX KS" (kind reflex_ks) | `sight_reflex_ks.glb` | "Swampfox Optics Kingslayer Reflex Sight" by eNse7en (https://sketchfab.com/ense7en) | https://sketchfab.com/3d-models/swampfox-optics-kingslayer-reflex-sight-9db967daeeff464eb8cac9d1f62012a4 | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | Downloaded by Iris 2026-11-24 (licence checked: SOURCE.json) + the attach9c helper: the file holds two copies — one kept; squared to the rail (it sat 7.4° yawed: prep align_clamp); the maker's name on its left side painted over; turned so the optical axis is −Z, scaled to 44 mm long (a Kingslayer-class mini reflex ≈ 44 mm), the glass removed (the game draws its own reticle glass). |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9c/run.sh`
  (headless Blender, config `tools/attach9c/attach.json`; the source GLB is not in git).
- Every number the game uses (lens / emitter, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd).

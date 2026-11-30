# props/att_peq2 — rail attachment: the aiming laser "AIM LASER (PEQ-2)" (kind peq2) (attach9c-1124, DK-9B attachments round 2)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the aiming laser "AIM LASER (PEQ-2)" (kind peq2) | `att_peq2.glb` | "low-poly AN/PEQ 2" by D_U (https://sketchfab.com/DU1701) | https://sketchfab.com/3d-models/low-poly-anpeq-2-820ee672677a4f8daab617f1723820a2 | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | Downloaded by Iris 2026-11-24 (licence checked: SOURCE.json) + the attach9c helper: turned so its emitters face −Z and it sits flat on a top rail, scaled to 165 mm (the real AN/PEQ-2A: 6.5 in), its origin moved onto its rail clamp (prep clamp_origin). The beam colour is OUR game setting (the real one is infrared). |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9c/run.sh`
  (headless Blender, config `tools/attach9c/attach.json`; the source GLB is not in git).
- Every number the game uses (lens / emitter, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd).

# props/att_light_good — rail attachment: the GOOD weapon light "PRO LIGHT" (kind light_good) (attach9c-1124, DK-9B attachments round 2)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the GOOD weapon light "PRO LIGHT" (kind light_good) | `att_light_good.glb` | "SureFire M600DF Game Ready Flashlight" by mbvisuals1 (https://sketchfab.com/mbvisuals1) | https://sketchfab.com/3d-models/surefire-m600df-game-ready-flashlight-c04c7a9b2f8346bd90c3938b0af8024a | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | Downloaded by Iris 2026-11-24 (licence checked: SOURCE.json) + the attach9c helper: turned so its lens faces −Z, at the file's own scale (141 mm), its origin moved onto its rail clamp (prep clamp_origin), decimated 12,146 → 3,000 faces, its small textured parts (switch, screws) merged into the body material (6 → 2 draws). |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9c/run.sh`
  (headless Blender, config `tools/attach9c/attach.json`; the source GLB is not in git).
- Every number the game uses (lens / emitter, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd).

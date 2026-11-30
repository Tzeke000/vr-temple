# props/att_light_cheap — rail attachment: the CHEAP weapon light "CHEAP LIGHT" (kind light_cheap) (attach9c-1124, DK-9B attachments round 2)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the CHEAP weapon light "CHEAP LIGHT" (kind light_cheap) | `att_light_cheap.glb` | "Tactical Flashlight" by Blender3D (https://sketchfab.com/Blender3D) | https://sketchfab.com/3d-models/tactical-flashlight-dfb9ec2ec4f846438eab24f32ec8c656 | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | Downloaded by Iris 2026-11-24 (licence checked: SOURCE.json) + the attach9c helper: a HANDHELD torch: turned so its lens faces −Z, scaled to 130 mm, decimated 11,516 → 3,000 faces, + a plain black rail clamp block under it that is OUR OWN geometry (the model has no mount). |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9c/run.sh`
  (headless Blender, config `tools/attach9c/attach.json`; the source GLB is not in git).
- Every number the game uses (lens / emitter, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd).

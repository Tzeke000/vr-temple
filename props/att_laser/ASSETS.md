# props/att_laser — rail attachment: the laser module "LASER MODULE" (kinds laser / laser_green / laser_blue — one model, three beam colours) (attach9c-1124, DK-9B attachments round 2)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the laser module "LASER MODULE" (kinds laser / laser_green / laser_blue — one model, three beam colours) | `att_laser.glb` | "Low-Poly LS321" by Skye (https://sketchfab.com/Unknown1760) | https://sketchfab.com/3d-models/low-poly-ls321-1b4c7fc1aba44d90a7f38eeb8acdb2bb | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | Downloaded by Iris 2026-11-24 (licence checked: SOURCE.json) + the attach9c helper: the file holds it YAWED 45°: turned about its vertical axis so its front aperture faces −Z and its clamp lies along the rail (prep align_emit), at the file's own scale (88 mm), 8 materials merged to 3 (by colour), decimated 3,397 → 3,000 faces. The beam starts at the centre of its front aperture. Replaces our procedural laser box (b9rails-1123). |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9c/run.sh`
  (headless Blender, config `tools/attach9c/attach.json`; the source GLB is not in git).
- Every number the game uses (lens / emitter, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd).

# props/sight_scifi_holo — rail attachment: the SCI-FI holographic sight "PULSE HOLO" (kind holo_scifi) (attach9c-1124, DK-9B attachments round 2)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the SCI-FI holographic sight "PULSE HOLO" (kind holo_scifi) | `sight_scifi_holo.glb` | "EoTech EXPS3-0 Holographic Weapon Sight Lowpoly" by valterjherson1 (https://sketchfab.com/valterjherson1) | https://sketchfab.com/3d-models/eotech-exps3-0-holographic-weapon-sight-lowpoly-45e4fcdfb1b34756ab9e866564a12f66 | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | Downloaded by Iris 2026-11-24 (licence checked: SOURCE.json) + the attach9c helper: the 7B HOLO-3 model RESTYLED by us: a white-polymer shell, a gunmetal clamp (2 flat materials; fix9cguns dropped the emissive trim band — Zeke saw its side panels as broken PINK), the maker's logos painted over; the glass removed (the game draws its own reticle — violet to match). |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9c/run.sh`
  (headless Blender, config `tools/attach9c/attach.json`; the source GLB is not in git).
- Every number the game uses (lens / emitter, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd).

# props/att_flashlight — rail attachment: the weapon light ("WEAPON LIGHT", kind flashlight) (attach9b-1124, DK-9B attachments)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the weapon light ("WEAPON LIGHT", kind flashlight) | `att_flashlight.glb` | "Surefire M952V Weapon Light" by RedRogueXIII | https://sketchfab.com/3d-models/surefire-m952v-weapon-light-208f42ab474b40f08453ee8df016a8e6 | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | By Iris 2026-11-24 (downloaded, licence checked) + an attach9b helper: scaled to 13.7 cm with its QD mount (an M952V-class light's length), origin = the mount's rail face, 2,850 faces, 1 material, textures ≤ 1024 px JPEG. Nothing else edited. |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9b/run.sh light_m952v`
  (headless Blender, config `tools/attach9b/attach.json`; the source GLB is not in git: assets_incoming/attach9b/light_m952v/).
- Every number the game uses (lens / emitter / muzzle, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd KINDS_B9).

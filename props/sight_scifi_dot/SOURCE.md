# props/sight_scifi_dot — rail attachment: the SCI-FI red dot "NEON DOT" (kind red_dot_scifi) (attach9c-1124, DK-9B attachments round 2)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the SCI-FI red dot "NEON DOT" (kind red_dot_scifi) | `sight_scifi_dot.glb` | "Generic Red Dot Scope / Rifle Attachment Lowpoly" by valterjherson1 (https://sketchfab.com/valterjherson1) | https://sketchfab.com/3d-models/generic-red-dot-scope-rifle-attachment-lowpoly-8bf2794c30d04fa0aed1e3df92cd8a9e | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | Downloaded by Iris 2026-11-24 (licence checked: SOURCE.json) + the attach9c helper: the 7B RED DOT model RESTYLED by us: every texture replaced by a white-polymer shell, a gunmetal clamp (2 flat materials; fix9cguns dropped the emissive trim band — Zeke saw it as broken "blue lines"); the glass removed (the game draws its own reticle — cyan to match). |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9c/run.sh`
  (headless Blender, config `tools/attach9c/attach.json`; the source GLB is not in git).
- Every number the game uses (lens / emitter, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd).

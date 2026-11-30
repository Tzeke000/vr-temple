# props/att_scope_short — rail attachment: the 3x short-scope slot "PRISM 3x" (kind scope_short) (attach9c-1124, DK-9B attachments round 2)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the 3x short-scope slot "PRISM 3x" (kind scope_short) | `att_scope_short.glb` | "Vortex Optics Spitfire 3x Prism" by dries.puype (https://sketchfab.com/dries.puype) | https://sketchfab.com/3d-models/vortex-optics-spitfire-3x-prism-dd953cb17e2d4c8bad2c7af561c4dbce | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | Downloaded by Iris 2026-11-24 (licence checked: SOURCE.json) + the attach9c helper: the flip-up dust cap dropped, turned so the objective faces −Z, scaled to 112 mm (the real Spitfire 3x: 4.4 in), the glass removed (the game draws its own zoomed lens), decimated 12,929 → 3,000 faces. |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9c/run.sh`
  (headless Blender, config `tools/attach9c/attach.json`; the source GLB is not in git).
- Every number the game uses (lens / emitter, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd).

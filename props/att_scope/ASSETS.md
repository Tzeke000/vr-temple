# props/att_scope — rail attachment: the 4x slot ("SCOPE 3.5x", kind scope4) (attach9b-1124, DK-9B attachments)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the 4x slot ("SCOPE 3.5x", kind scope4) | `att_scope.glb` | "Trijicon ACOG 3.5x35 Riflescope (Low-Poly)" by GoldbergR | https://sketchfab.com/3d-models/trijicon-acog-35x35-riflescope-low-poly-374bd6e3054b47cdbeb2eeb7817613d1 | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | By Iris 2026-11-24 (downloaded, licence checked) + an attach9b helper: turned 180° (it faced backwards), scaled to 14.7 cm (an ACOG's real length, TA31-class 5.8 in), glass + reticle objects removed (the game draws its own zoomed lens there), 5 colour materials merged to 3 (nearest colour), 2,924 faces. Nothing else edited. |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9b/run.sh acog_goldberg`
  (headless Blender, config `tools/attach9b/attach.json`; the source GLB is not in git: assets_incoming/attach9b/acog_goldberg/).
- Every number the game uses (lens / emitter / muzzle, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd KINDS_B9).

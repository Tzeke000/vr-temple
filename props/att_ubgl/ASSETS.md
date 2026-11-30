# props/att_ubgl — rail attachment: the 40 mm under-barrel launcher ("40MM UNDER-BARREL", kind ubgl) (attach9b-1124, DK-9B attachments)

| Piece | File | Title / author | Source | Licence | Prepared |
|---|---|---|---|---|---|
| the 40 mm under-barrel launcher ("40MM UNDER-BARREL", kind ubgl) | `att_ubgl.glb` | "low-poly M203" by D_U | https://sketchfab.com/3d-models/low-poly-m203-894134d730054740b82e11482dbeb30b | CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) | By Iris 2026-11-24 (downloaded, licence checked) + an attach9b helper: its two loose grenades/shells removed (the game has its own 40 mm rounds), turned muzzle −Z and mount side to the rail (+Y = away from the rail), scaled to 380 mm (the real M203's length), 3,660 faces, materials merged to 3. Nothing else edited. |

- In game it has a GENERIC name; no maker's trademark is used for the item. Credited in CREDITS.txt.
- Frame (every rail attachment): origin = the bottom of the rail clamp, +Y away from the rail, −Z forward. Made by `tools/attach9b/run.sh m203_du1701`
  (headless Blender, config `tools/attach9b/attach.json`; the source GLB is not in git: assets_incoming/attach9b/m203_du1701/).
- Every number the game uses (lens / emitter / muzzle, footprint "fit", "parts") is MEASURED on this mesh (scripts/gun_sight.gd KINDS_B9).

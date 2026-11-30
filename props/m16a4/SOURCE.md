# props/m16a4 — the M16A4 SERVICE RIFLE (m16model-1124, list DK-9-3, Deploy 9B)
- **Source:** "low-poly FN M16A4" by **D_U** — Sketchfab, https://sketchfab.com/3d-models/low-poly-fn-m16a4-941339d67df44dbe95dff3af046ae566
- **Licence:** CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/) — credited in CREDITS.txt. Downloaded by Iris 2026-11-24 (licence checked).
- **Changes** (tools/m16model/cut_m16a4.py, headless Blender; rerun: tools/m16model/run.sh SRC.glb):
  - uniformly scaled ×0.100449 so the gun is 1,003 mm overall (the M16A4's real length), turned muzzle −Z, origin under the trigger pin, bore axis at y 0.045;
  - every fixed part joined into `Frame`; the charging handle split out as `Bolt` (the moving part, firearm.gd L.part);
  - the model's two magazines + its loose cartridges removed from the gun; its INSERTED magazine became `m16a4_mag.glb` (`Mag` = it + one of
    the model's 5.56 cartridges laid in the feed lips, `MagEmpty` = it) — kind `m16_30`, platform `stanag_556` (any STANAG fits the rifle);
  - no geometry, material or texture edited otherwise (the model's own `h-190` / `polymer` / `brass` / `copper` materials).
- Every LAYOUT point (sights, rails + their slots, grips, magazine seat) is MEASURED on this mesh by the cut script — firearm.gd LAYOUT m16a4.
- Replaced the b9rails-1123 primitive stand-in (tools/b9rails/build.py now builds only the rail attachments).

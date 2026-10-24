# Recurve bow — Zeke's Meshy prop (round 3)
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/RTCA/Meshy_AI_recurve_bow_*.blend` (Zeke's notes: notes.txt in that folder).
Turned into a VR game asset by Iris on 2026-10-24 with `build_bow.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless in the capped render slice — `../_tools/build.sh bow <key>` (one at a time).
- 144k → 6,000 tris, 1024 textures; Meshy's string DELETED (bow.gd draws its animated string); 1.31 m, origin = grip, string side Godot +Z, arrows fly −Z. The NEW LOOK of the existing bow (bow.gd: TIP_Y 0.63, TIP_Z 0.135, STRING_Z 0.14; 1.0 kg; COL = 5 slabs).
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

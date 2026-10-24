# Heavy punching bag — Zeke's Meshy prop (round 2)
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/LIHP/Meshy_AI_heavy_punching_bag_*.blend`.  Zeke's notes: LIHP/notes.txt.
Turned into a VR game prop by Iris on 2026-10-24 with `build_punching_bag.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless in the capped render slice — `../_tools/build.sh punching_bag <key>` (one at a time).
- 821k → 8,000 tris; textures 1024; 0.35 m wide, 1.23 m incl. chains; origin = the hook; COL = the bag body hull (no chain collision). Game: 45 kg on a 6-DOF hook joint (X/Z ±45°, twist ±8°), angular 1.5 + linear 0.5 damping.
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

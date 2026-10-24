# Medieval arming sword — Zeke's Meshy prop
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/Meshy_AI_medieval_arming_sword_*.blend`.
Turned into a VR game prop by Iris on 2026-10-24 with `build_sword.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless inside the capped render slice — `../_tools/build.sh sword <key>` (one at a time).
- 84k → 6,000 tris; base/ORM/normal baked to 1024; 0.95 m long; origin = balance point 12 cm down the blade from the guard; COL_sword_* = 6 slab hulls.
- Game: `relics.gd` — metal, 1.2 kg, centre of mass at the origin, grip on the hilt (0, 0.22, 0).
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

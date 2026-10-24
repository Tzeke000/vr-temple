# Fantasy potion flask — Zeke's Meshy prop
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/Meshy_AI_fantasy_potion_flask_*.blend`.
Turned into a VR game prop by Iris on 2026-10-24 with `build_potion_flask.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless inside the capped render slice — `../_tools/build.sh potion_flask <key>` (one at a time).
- 620k → 8,000 tris; textures 1024; 0.20 m tall; origin = base centre; red GLASS texels get alpha 0.5 (straps/brass/cork opaque); COL_flask_* = bulb + neck hulls.
- Game: glass (breaks.gd), sealed liquid.gd cylinder inside (0.26 L red potion), 0.3 kg shell.
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

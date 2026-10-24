# Physics dice — Zeke's Meshy prop (round 2)
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/LIHP/Meshy_AI_physics_dice_*.blend`.  Zeke's notes: LIHP/notes.txt.
Turned into a VR game prop by Iris on 2026-10-24 with `build_dice.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless in the capped render slice — `../_tools/build.sh dice <key>` (one at a time).
- two dice in one mesh → kept one; the LOW is a clean bevelled cube (188 tris; decimating the pips turned them into spikes) with colour + normal baked from the high at 512; 30 mm; origin = centre. Game: 3 dice, 32 g, BOX collider with 3 mm convex radius (the bevel), bounce 0.35.
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

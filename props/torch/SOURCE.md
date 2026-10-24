# Medieval dungeon torch — Zeke's Meshy prop
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/Meshy_AI_medieval_dungeon_torc_*.blend`.
Turned into a VR game prop by Iris on 2026-10-24 with `build_torch.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless inside the capped render slice — `../_tools/build.sh torch <key>` (one at a time).
- 832k → 8,000 tris; base/ORM/normal + EMISSIVE embers (red texels above the basket floor, via a height-mask bake) at 1024; 0.60 m; origin = bottom of the handle; COL_torch_* = 5 slab hulls.
- Game: wood, 0.9 kg, grip (0, 0.2, 0), plug (0, 0.30, 0) for the wall-bracket sockets, torch_fire.gd flame + flickering shadowless light at (0, 0.55, 0).
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

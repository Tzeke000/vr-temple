# Temple tiered water fountain — Zeke's Meshy prop (round 3)
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/TTTT/Meshy_AI_temple_water_fountain_*.blend` (Zeke's notes: notes.txt in that folder).
Turned into a VR game asset by Iris on 2026-10-24 with `build_water_fountain.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless in the capped render slice — `../_tools/build.sh water_fountain <key>` (one at a time).
- 2.34M → 15,000 tris, 1024 + emissive conduits; 2.4 m across. fountain.gd: animated water shader, drop + splash particles, buoyant basin (fountain_water.gd = water_tub.gd in a circle).
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

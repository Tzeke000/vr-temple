# Compact robot laser — Zeke's Meshy prop (round 3)
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/RTCA/Meshy_AI_compact_robot_laser_*.blend` (Zeke's notes: notes.txt in that folder).
Turned into a VR game asset by Iris on 2026-10-24 with `build_laser_gun.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless in the capped render slice — `../_tools/build.sh laser_gun <key>` (one at a time).
- 800k → 8,000 tris, 1024 + emissive cyan; 0.42 m, muzzle −Z; rail plug (0, −0.126, 0.035). laser_gun.gd: trigger → ShootingRange.laser_shot beam + spark; mount socket tag 'mount'.
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

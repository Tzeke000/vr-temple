# Inflatable beach ball — Zeke's Meshy prop (round 2)
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/LIHP/Meshy_AI_inflatable_beach_ball_*.blend`.  Zeke's notes: LIHP/notes.txt.
Turned into a VR game prop by Iris on 2026-10-24 with `build_beach_ball.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless in the capped render slice — `../_tools/build.sh beach_ball <key>` (one at a time).
- 465k → 3,000 tris; textures 1024; 0.50 m; origin = ball centre. Game: primitive SPHERE collider, 0.05 kg, bounce 0.8, shell inertia, real quadratic drag + Magnus (prop._air) → falls at ~3 m/s.
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

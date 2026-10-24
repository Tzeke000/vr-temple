# Wooden training dummy — Zeke's Meshy prop (round 2)
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/WTWC/Meshy_AI_wooden_training_dummy_*.blend`.  Zeke's notes: WTWC/notes.txt.
Turned into a VR game prop by Iris on 2026-10-24 with `build_training_dummy.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless in the capped render slice — `../_tools/build.sh training_dummy <key>` (one at a time).
- 551k → 10,000 tris split at the stem under the coil: base 2,669 (static feet) / post 7,330 (coil + post + pegs); textures 1024; 1.65 m; post origin = pivot 0.288 m. Game: 25 kg post on a 6-DOF joint (tilt ±25°, no twist) + scripted angular spring k 1500 / c 60.
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

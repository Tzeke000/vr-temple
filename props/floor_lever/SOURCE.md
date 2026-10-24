# Conduit floor lever — Zeke's Meshy prop (round 2)
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/Meshy_AI_conduit_floor_lever_*.blend`.
Turned into a VR game prop by Iris on 2026-10-24 with `build_floor_lever.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless in the capped render slice — `../_tools/build.sh floor_lever <key>` (one at a time).
- 632k → 12,000 tris, split into base 8,728 / arm 2,100 / piston 1,170 (measured on a gridded side view: hinge hub at source (y .30, z −.14), piston ring (0, −.22) → arm pin (−.25, .58)); textures 1024 + emissive; 1.0 m tall.
- Game (floor_lever.gd): base static; arm = 3 kg jointed prop on a hinge, 0 (OFF, leaning away) → 60° (ON, the modelled pose), over-centre detent spring 7 N·m + end-stop clunks; the piston re-aims + stretches between its anchors every frame.
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

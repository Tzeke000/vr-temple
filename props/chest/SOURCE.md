# Medieval dungeon chest — Zeke's Meshy prop
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/Meshy_AI_medieval_dungeon_ches_*.blend`.
Turned into a VR game prop by Iris on 2026-10-24 with `build_chest.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless inside the capped render slice — `../_tools/build.sh chest <key>` (one at a time).
- 572k → 7,000 tris, then cut at the lid seam and solidified inward 2.5 cm: body 8.9k + lid 6.5k tris; textures 1024; 0.75 × 0.71 × 0.66 m.
- Body origin = floor centre, collision COL_body_* = floor + 4 walls (open inside). Lid origin = hinge line (0, 0.398, −0.332), COL_lid_0 = hull.
- Game: static body + hinged 6 kg lid (0..105°).
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

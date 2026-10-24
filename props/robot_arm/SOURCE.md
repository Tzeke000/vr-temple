# Articulated robot arm with claw — Zeke's Meshy prop (round 3)
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/RTCA/Meshy_AI_robot_arm_claw_*.blend` (Zeke's notes: notes.txt in that folder).
Turned into a VR game asset by Iris on 2026-10-24 with `build_robot_arm.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless in the capped render slice — `../_tools/build.sh robot_arm <key>` (one at a time).
- 2.27M → 30k tris (staged) split base 3.0k / turret 6.0k / lower 11.7k / upper 3.2k / claw 1.6k / 3 fingers 1.5k each (fingers sorted by azimuth, k-means on the unit circle); 1024 atlas; 1.6 m. robot_arm.gd: hinged, weightless, friction-damped segments + claw button.
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

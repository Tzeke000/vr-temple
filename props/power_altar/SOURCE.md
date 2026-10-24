# Temple power altar — Zeke's Meshy prop (round 2)
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/Meshy_AI_temple_power_altar_*.blend`.
Turned into a VR game prop by Iris on 2026-10-24 with `build_power_altar.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless in the capped render slice — `../_tools/build.sh power_altar <key>` (one at a time).
- 1.22M → 12,000 tris; base/ORM/normal + emissive blue channels at 1024; 0.90 m tall; origin = floor centre.
- Game (relics.gd): static, collider = a cylinder up to the receptacle ledge; socket.gd seat at 0.735 m (collar top 0.90, ledge 0.78, pit 0.72). Powered = cell seated AND floor lever ON → glow ×4, blue light, generated 55 Hz hum, gyroscope core spins up.
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

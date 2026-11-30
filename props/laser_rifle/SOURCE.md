# props/laser_rifle — the armory's laser rifle, cut into a WORKING gun (x7a-1115, list 7A)

- **Source model:** "Sci Fi Assault rifle laser blaster" by Artem.Goyko (Artem Goyko) — Sketchfab, https://sketchfab.com/3d-models/sci-fi-assault-rifle-laser-blaster-f730872e1ee843e9a3934e9e3f6719c0 — **CC BY 4.0** (https://creativecommons.org/licenses/by/4.0/). Already credited in
  CREDITS.txt + props/ASSET_SOURCES.md (the static exhibit at props/armory/laser_rifle/ is the same model).
- **Changes (licence: changes must be indicated):** turned 180° about up (the source's muzzle pointed +Z) and the origin moved to the pistol grip (was the magazine).
- Made by `tools/x7a_guns/cut_guns.py laser_rifle` (headless Blender 5.2). Textures downscaled to ≤ 1024 px. No collision meshes in the
  GLB — the game builds ≤ 4 authored boxes (scripts/firearm.gd LAYOUT["laser_rifle"].prims).

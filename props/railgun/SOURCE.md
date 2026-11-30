# props/railgun — the armory's rail gun, cut into a WORKING gun (x7a-1115, list 7A)

- **Source model:** "Sci-fi rifle M13-Gaus" by irons (DigitalTales) — Sketchfab, https://sketchfab.com/3d-models/sci-fi-rifle-m13-gaus-648847589fec4ecc9b91d7cdcc9c4d84 — **CC BY 4.0** (https://creativecommons.org/licenses/by/4.0/). Already credited in
  CREDITS.txt + props/ASSET_SOURCES.md (the static exhibit at props/armory/railgun/ is the same model).
- **Changes (licence: changes must be indicated):** turned 180° about the side axis (the source was upside down: scope under the gun) and the origin moved to the pistol grip.
- Made by `tools/x7a_guns/cut_guns.py railgun` (headless Blender 5.2). Textures downscaled to ≤ 1024 px. No collision meshes in the
  GLB — the game builds ≤ 4 authored boxes (scripts/firearm.gd LAYOUT["railgun"].prims).

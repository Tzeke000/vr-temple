# props/smg — the armory's SMG, cut into a WORKING gun (x7a-1115, list 7A)

- **Source model:** "SMG-M32" by Frostoise — Sketchfab, https://sketchfab.com/3d-models/smg-m32-3a5f98f75e804e5888379cbe640cc883 — **CC BY 4.0** (https://creativecommons.org/licenses/by/4.0/). Already credited in
  CREDITS.txt + props/ASSET_SOURCES.md (the static exhibit at props/armory/smg/ is the same model).
- **Changes (licence: changes must be indicated):** the magazine (its 'Cartridge' material) cut out into its own GLB `smg_mag.glb` (origin at its bounds centre); the right-side charging knob cut out as the moving part `Bolt`; frame kept in the armory's frame (muzzle −Z).
- Made by `tools/x7a_guns/cut_guns.py smg` (headless Blender 5.2). Textures downscaled to ≤ 1024 px. No collision meshes in the
  GLB — the game builds ≤ 4 authored boxes (scripts/firearm.gd LAYOUT["smg"].prims).

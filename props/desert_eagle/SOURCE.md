# props/desert_eagle — a working gun cut from a Sketchfab model (gn7a-1116, list 7A)

- **Source model:** "Desert Eagle" by ELIZION (https://sketchfab.com/ELIZION) — Sketchfab, https://sketchfab.com/3d-models/desert-eagle-cabde59f5cf24effaf80536e35d04e95 — **CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)**. Downloaded 2026-11-16 (licence read from the model's page / API record).
- **Changes (licence: changes must be indicated):** the loose display bullet + case removed; scaled cm → m, turned 180°; the slide + its bolt/rear sight/safety separated (`Slide`), the trigger (`Trigger`) and the magazine (props/desert_eagle/desert_eagle_mag.glb); origin moved to the grip.
- Made by `tools/gn7a_guns/run_cut.sh desert_eagle` (headless Blender 5.2; config `tools/gn7a_guns/cuts.json`, points `tools/gn7a_guns/spec.py`). Textures ≤ 1024 px. No collision meshes in the GLB — the game builds ≤ 4 authored boxes (scripts/firearm.gd LAYOUT["desert_eagle"].prims).

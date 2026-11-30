# props/heavy_cannon — a working gun cut from a Sketchfab model (gn7a-1116, list 7A)

- **Source model:** "Plasma Rifle" by Manny Ruiz (https://sketchfab.com/MannyRuiz) — Sketchfab, https://sketchfab.com/3d-models/plasma-rifle-bf439e8a1f8e41888d7e94592c352807 — **CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)**. Downloaded 2026-11-16 (licence read from the model's page / API record).
- **Changes (licence: changes must be indicated):** scaled to 0.95 m, turned 180°; origin moved to the pistol grip. Used as the body of the game's HEAVY ARMS energy cannon (replaces the 'Railgun Energy Cannon' turret body, which stays credited for the static exhibit).
- Made by `tools/gn7a_guns/run_cut.sh heavy_cannon` (headless Blender 5.2; config `tools/gn7a_guns/cuts.json`, points `tools/gn7a_guns/spec.py`). Textures ≤ 1024 px. No collision meshes in the GLB — the game builds ≤ 4 authored boxes (scripts/firearm.gd LAYOUT["heavy_cannon"].prims).

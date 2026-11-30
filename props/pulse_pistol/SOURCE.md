# props/pulse_pistol — a working gun cut from a Sketchfab model (gn7a-1116, list 7A)

- **Source model:** "sci-fi pistol" by Korneev Nikita Kirillovich (https://sketchfab.com/nikitakorneev89) — Sketchfab, https://sketchfab.com/3d-models/sci-fi-pistol-e5756366246c4704bdece8786feb2fcb — **CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)**. Downloaded 2026-11-16 (licence read from the model's page / API record).
- **Changes (licence: changes must be indicated):** scaled to 0.30 m, turned 180°, decimated to 60 % of its faces, textures downscaled to 512 px; origin moved to the rear grip. Used as the game's AURELION pulse pistol (an energy weapon).
- Made by `tools/gn7a_guns/run_cut.sh pulse_pistol` (headless Blender 5.2; config `tools/gn7a_guns/cuts.json`, points `tools/gn7a_guns/spec.py`). Textures ≤ 1024 px. No collision meshes in the GLB — the game builds ≤ 4 authored boxes (scripts/firearm.gd LAYOUT["pulse_pistol"].prims).

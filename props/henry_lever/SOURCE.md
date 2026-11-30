# props/henry_lever — a working gun cut from a Sketchfab model (gn7a-1116, list 7A)

- **Source model:** "Henry Lever-Action Rifle" by Zverev Kirill (https://sketchfab.com/Zverev) — Sketchfab, https://sketchfab.com/3d-models/henry-lever-action-rifle-98000c9642354a65b3203f76403128db — **CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)**. Downloaded 2026-11-16 (licence read from the model's page / API record).
- **Changes (licence: changes must be indicated):** scaled cm → m, turned 180°; the LEVER separated as the moving part `Lever` (it swings down to work the action); origin moved to the stock's wrist. (Used as a lever rifle in .357/.38 — the label says LEVER RIFLE.)
- Made by `tools/gn7a_guns/run_cut.sh henry_lever` (headless Blender 5.2; config `tools/gn7a_guns/cuts.json`, points `tools/gn7a_guns/spec.py`). Textures ≤ 1024 px. No collision meshes in the GLB — the game builds ≤ 4 authored boxes (scripts/firearm.gd LAYOUT["henry_lever"].prims).

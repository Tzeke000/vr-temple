# props/ak47 — a working gun cut from a Sketchfab model (gn7a-1116, list 7A)

- **Source model:** "AK 47 PBR" by ErhanMatur (https://sketchfab.com/erhanmatur) — Sketchfab, https://sketchfab.com/3d-models/ak-47-pbr-16f2058586d643818871bfb1a90f47a1 — **CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)**. Downloaded 2026-11-16 (licence read from the model's page / API record).
- **Changes (licence: changes must be indicated):** the loose display cartridge removed; scaled cm → m, turned 180°; the bolt carrier separated (`Bolt`, the charging handle), the trigger (`Trigger`, pivot at its top) and the magazine (props/ak47/ak47_mag.glb); origin moved to the pistol grip.
- Made by `tools/gn7a_guns/run_cut.sh ak47` (headless Blender 5.2; config `tools/gn7a_guns/cuts.json`, points `tools/gn7a_guns/spec.py`). Textures ≤ 1024 px. No collision meshes in the GLB — the game builds ≤ 4 authored boxes (scripts/firearm.gd LAYOUT["ak47"].prims).

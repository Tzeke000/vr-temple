# Ancient futuristic gyroscope — Zeke's Meshy prop
Made by **Zeke** with **Meshy AI** (image-to-3D, textured), 2026-10-24. Source: `world_objects/incoming/Meshy_AI_ancient_gyroscopic_or_*.blend`.
Turned into a VR game prop by Iris on 2026-10-24 with `build_gyroscope.py` (this folder; shared pipeline `../_tools/vrprop.py`):
Blender 5.2 headless inside the capped render slice — `../_tools/build.sh gyroscope <key>` (one at a time).
- 2.09M → 40k tris, split by distance from the centre into 4 nested shells (Meshy fused all rings into one cage): outer 17.5k, middle 9.8k, inner 9.5k, core 3.3k; one shared 1024 atlas + emissive core; 0.53 m; every part's origin = the centre; COL_<ring>_* = 16/14/12/1 k-means convex chunks.
- Game: gyroscope.gd — nested hinges outer(Y) → middle(X) → inner(Z) → core(Y), symmetric inertia, 0.04/s damping.
Licence: depends on Zeke's Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy) — credited in CREDITS.txt; Zeke to confirm before any public release.

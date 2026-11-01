# assets/city_trees — sources + licences (checked 2026-11-01)
All four are **CC0 1.0** (public domain; credit given anyway — CREDITS.txt, shown in-game under Settings → Credits).
Licence source: Poly Haven's licence page (https://polyhaven.com/license — "all assets are CC0") + each asset's
api.polyhaven.com/info record (cached next to the download in /data/projects/vr_iris/downloads/trees_polyhaven_<id>/_info.json).

| file prefix | source asset | authors | source polys | game LOD0 / LOD1 tris |
|---|---|---|---|---|
| tree_broadleaf | Tree Small 02 — https://polyhaven.com/a/tree_small_02 | Rico Cilliers | 4.65 M | see tree_broadleaf.json |
| tree_gnarled | Island Tree 01 — https://polyhaven.com/a/island_tree_01 | Rob Tuytel, Rico Cilliers | 3.73 M | see tree_gnarled.json |
| tree_twisted | Island Tree 02 — https://polyhaven.com/a/island_tree_02 | Rob Tuytel, Rico Cilliers | 1.76 M | see tree_twisted.json |
| tree_jacaranda | Jacaranda Tree — https://polyhaven.com/a/jacaranda_tree | Rob Tuytel, Rico Cilliers | 3.86 M (polys) | see tree_jacaranda.json |

How they were made (research/city3_trees/scripts/build_tree.py, Blender headless, ONE AT A TIME — a scan needs 2.6–8 GB):
scaled to a street-tree height; bark decimated (loose twigs inside the crown dropped); the leaves replaced by alpha-scissor
CARDS cut from a 2×2 clump atlas rendered from the real leaves (1024 px); a 4-view impostor atlas (4 × 256 px) for far.
Textures capped at 1024 px.

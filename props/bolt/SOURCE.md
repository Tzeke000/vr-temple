# Crossbow bolt — derived from Zeke's Meshy target arrow (lb7a-1116, list 7A)
Source: `props/arrow/arrow.glb` (made by **Zeke** with **Meshy AI**, 2026-10-24 — see `props/arrow/SOURCE.md` for its licence note:
Meshy free tier = CC BY 4.0, credit Meshy; Zeke to confirm before any public release). Same textures.
Made by Iris, 2026-11-16, headless Blender 5.2: `tools/lb7a_bolt/make_bolt.py props/arrow/arrow.glb props/bolt/bolt.glb`.
Changes: the arrow's vertices remapped along the shaft — the head (bodkin, 13 cm) kept as-is; the shaft compressed 45 → 15 cm and
thickened ×1.3 (5 → 6.5 mm; the 8 mm nock kept); the fletching compressed 20 → 10 cm, the vanes' reach past the shaft ×0.45 and FLATTENED to lie left/right (none reaches below the shaft into the crossbow's stock). 0.38 m overall,
centred (nock +Y 0.19, tip −Y 0.19). Used by arrow_item.gd `as_bolt()` (the FRONTIER bin's bolts), arrow.gd (a bolt's flight)
and crossbow.gd (the bolt on the rail). Colliders: 3 capsules (arrow_item.gd BOLT_PRIMS).

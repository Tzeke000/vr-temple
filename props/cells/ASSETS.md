# props/cells — AURELION power cells + their charging docks (props-1108, VR-223)
- **Models by Zeke (Meshy)** — Tzeke000, made with Meshy AI 2026-11-08 ("Model generated with Meshy (meshy.ai)"; licence
  follows his Meshy plan — free-plan output is CC BY 4.0, credit either way). Sources: assets_in/cells_docks/Aurelion_{Small_Cell_G,
  Medium_Cell_,Large_Cell_G,XL_Cell_Godo}.glb + the matching *_Dock_* (each normalised by Meshy to ~1.9 m, 5–15k tris, 2×4K).
- Prepared by Iris (scratch tool prepcell.py, Blender 5.2 headless): transforms applied, **rescaled to the PROVISIONAL real
  sizes** (cell heights small 0.14 / medium 0.20 / large 0.28 / XL 0.38 m — the ONE table is data/sonic/cells.json, Zeke sets
  them), cells origin-centred, docks origin bottom-centre and scaled so their socket's rim opening = 1.06 × their cell's body
  diameter (measured from the mesh), textures 4096² → 1024² JPEG. Geometry and UVs otherwise unchanged.
- Measured after prep (m): small cell Ø 0.10 × 0.14 (5.1k tris), medium Ø 0.09–0.10 × 0.20 (5.1k), large Ø 0.10–0.11 × 0.28 (6.1k),
  XL 0.42 × 0.31 × 0.38 incl. its handle (7.1k); docks: small 0.27 × 0.24 × 0.18 h (11.8k), medium 0.32 × 0.25 × 0.25 (11.9k),
  large 0.41 × 0.34 × 0.35 (13.6k), XL 0.73 × 0.61 × 0.49 (15.1k).

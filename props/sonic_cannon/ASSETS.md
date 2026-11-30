# sonic_cannon.glb — AURELION SONIC-1 "Quiet Thunder"
- Made by Zeke (Tzeke000) with Meshy AI, 2026-11-08 (source: Meshy_AI_Aurelion_Sonic_Cannon_1108170701_texture.glb, 20k tris, 2×4K).
- Licence depends on Zeke's Meshy plan (free-plan output is CC BY 4.0) — credit either way: "Model generated with Meshy (meshy.ai)".
- Prepared by Iris (sonic-1110, DK-49): re-prepped from the ORIGINAL file at PISTOL size — 0.40 × 0.30 × 0.20 m (the grip a
  real pistol grip: 32 mm wide, ~110 mm long), NO decimation (all 20,373 tris: the old 50 % decimate opened 336 hole loops),
  origin bottom-centre, barrel along X (dish at −X), textures 2048² JPEG q92 (the 1024² ones made the lettering illegible).
  (Was: decimated 50 %, 0.95 m, 1024² — 11-08.) Script: Blender 5.2 headless, scale + translate only.
- SONIC-1 sounds (sonic_gun_1108): the charging whine, the release BOOM + deep energy pulse, the detonation thud and the
  empty-cell click are all SYNTHESIZED in code at load time (`scripts/sonic_sfx.gd`) — no recorded asset, nothing to licence.
- The working gun's dish emitter ring, shockwave ball (screen-space air distortion) and the magazine's 10 charge hoops are
  built from Godot primitives in `scripts/sonic_gun.gd` / `sonic_station.gd`. The loose POWER CELLS and their DOCKS are Zeke's
  own models (props-1108) — see `props/cells/ASSETS.md`; their glass windows + energy cores are `scripts/sonic_cells.gd`.
